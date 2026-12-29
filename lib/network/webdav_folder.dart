import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:xml/xml.dart';

import 'remote_folder.dart';
import 'web_connection.dart';

/// The parts of the path on the server, and what is known about it.
typedef _Listed = (List<String> parts, ({bool isFolder, bool isExternal, int size, int modified}) entry);

/// A folder on a WebDAV server such as Nextcloud.
final class WebDavFolder implements RemoteFolder {
  /// A certificate that nobody known vouches for is accepted if the user has confirmed its [fingerprint].
  ///
  /// If a connection breaks while reading, it is tried again for as long as [patience]. Where there was none to begin
  /// with, a third of it has to do, as whoever plays music without a network should not wait long for each song.
  WebDavFolder(
    Uri address, {
    String user = '',
    String password = '',
    String? fingerprint,
    this.patience = const Duration(seconds: 45),
  }) : _web = WebConnection(
         address,
         user: user,
         password: password,
         fingerprint: fingerprint,
         basic: isCloudAddress(address),
       );

  final Duration patience;

  final WebConnection _web;

  Uri _url(String path, {bool folder = false}) => _web.url(path, folder: folder);

  @override
  Future<List<RemoteEntry>> list(String path) async {
    final url = _url(path, folder: true);
    final response = await _web.send(
      'PROPFIND',
      url,
      headers: {'Depth': '1', 'Content-Type': 'application/xml; charset=utf-8'},
      body: utf8.encode(
        '<?xml version="1.0" encoding="utf-8"?>'
        '<propfind xmlns="DAV:"><prop><resourcetype/><getcontentlength/><getlastmodified/></prop></propfind>',
      ),
    );
    final content = await WebConnection.collect(response);
    return [
      for (final (parts, entry) in _parse(content))
        // The folder itself is listed, too.
        if (parts.length == _depthOf(url) + 1 && isPlainName(parts.last))
          (
            name: parts.last,
            path: path.isEmpty ? parts.last : '$path/${parts.last}',
            isFolder: entry.isFolder,
            size: entry.size,
            modified: entry.modified,
          ),
    ];
  }

  /// More would be too much for one answer.
  static const _mostFound = 50000;

  /// Nextcloud knows all files. Asking it for them takes one request instead of one for each folder, of which there may
  /// be thousands. ownCloud cannot do this.
  @override
  Future<({List<RemoteEntry> files, List<String> unsure})?> find(String path) async {
    final top = _url(path, folder: true);
    final segments = [...top.pathSegments.where((part) => part.isNotEmpty)];
    final dav = segments.indexOf('remote.php') + 1;
    if (dav == 0 || segments.length < dav + 3 || segments[dav] != 'dav' || segments[dav + 1] != 'files') return null;
    // Not as in an address: Nextcloud takes every character for itself.
    final scope = segments.skip(dav + 1).join('/');
    try {
      final (:external, :inside) = await _external(top, path);
      if (external) return null;
      final response = await _web.send(
        'SEARCH',
        top.replace(pathSegments: [...segments.take(dav + 1), '']),
        headers: {'Content-Type': 'text/xml; charset=utf-8'},
        body: utf8.encode(
          '<?xml version="1.0" encoding="utf-8"?><d:searchrequest xmlns:d="DAV:"><d:basicsearch>'
          '<d:select><d:prop><d:getcontentlength/><d:getlastmodified/></d:prop></d:select>'
          '<d:from><d:scope><d:href>/${const HtmlEscape(HtmlEscapeMode.element).convert(scope)}</d:href><d:depth>infinity</d:depth></d:scope></d:from>'
          '<d:where><d:or>'
          '${[
            for (final type in ['audio', 'video']) '<d:like><d:prop><d:getcontenttype/></d:prop><d:literal>$type/%</d:literal></d:like>',
          ].join()}'
          '</d:or></d:where>'
          '<d:limit><d:nresults>$_mostFound</d:nresults></d:limit></d:basicsearch></d:searchrequest>',
        ),
        patience: const Duration(minutes: 2),
      );
      final content = await WebConnection.collect(response);
      final depth = segments.length;
      final found = await _parseAside(content);
      if (found.length >= _mostFound) return null;
      final files = <RemoteEntry>[];
      for (final (parts, entry) in found) {
        final below = parts.skip(depth);
        if (below.isEmpty ||
            !below.every(isPlainName) ||
            !const ListEquality<String>().equals(parts.sublist(0, depth), segments)) {
          continue;
        }
        files.add((
          name: parts.last,
          path: [if (path.isNotEmpty) path, ...below].join('/'),
          isFolder: false,
          size: entry.size,
          modified: entry.modified,
        ));
      }
      return (files: files, unsure: inside);
    } on RemoteException {
      // Whatever it is, looking into the folders tells, too.
      return null;
    }
  }

  /// Whether the folder [path] at [url] lies on another storage that was added to the cloud, and which folders inside
  /// do. The cloud only knows files there once somebody has looked.
  Future<({bool external, List<String> inside})> _external(Uri url, String path) async {
    final response = await _web.send(
      'PROPFIND',
      url,
      headers: {'Depth': '1', 'Content-Type': 'application/xml; charset=utf-8'},
      body: utf8.encode(
        '<?xml version="1.0" encoding="utf-8"?>'
        '<propfind xmlns="DAV:" xmlns:nc="http://nextcloud.org/ns"><prop><nc:mount-type/><resourcetype/></prop></propfind>',
      ),
    );
    var external = false;
    final inside = <String>[];
    for (final (parts, entry) in _parse(await WebConnection.collect(response))) {
      if (!entry.isExternal || !entry.isFolder) continue;
      if (parts.length == _depthOf(url)) external = true;
      if (parts.length == _depthOf(url) + 1 && isPlainName(parts.last)) {
        inside.add(path.isEmpty ? parts.last : '$path/${parts.last}');
      }
    }
    return (external: external, inside: inside);
  }

  /// Long answers would hold up everything else.
  static Future<List<_Listed>> _parseAside(Uint8List content) => Isolate.run(() => _parse(content));

  static int _depthOf(Uri url) => url.pathSegments.where((part) => part.isNotEmpty).length;

  /// What an answer lists, with the parts of each path on the server.
  static List<_Listed> _parse(Uint8List content) {
    final XmlDocument document;
    try {
      document = XmlDocument.parse(utf8.decode(content, allowMalformed: true));
    } on XmlException {
      throw const RemoteException(RemoteProblem.unexpected, 'no WebDAV');
    }
    final entries = <_Listed>[];
    for (final item in document.findAllElements('response', namespaceUri: 'DAV:')) {
      String? text(String name, [String namespace = 'DAV:']) =>
          item.findAllElements(name, namespaceUri: namespace).firstOrNull?.innerText.trim();
      try {
        entries.add((
          [...Uri.parse(text('href') ?? '').pathSegments.where((part) => part.isNotEmpty)],
          (
            isFolder: item.findAllElements('collection', namespaceUri: 'DAV:').isNotEmpty,
            isExternal: text('mount-type', 'http://nextcloud.org/ns') == 'external',
            size: int.tryParse(text('getcontentlength') ?? '') ?? 0,
            modified: _date(text('getlastmodified')),
          ),
        ));
      } on FormatException {
        continue;
      }
    }
    return entries;
  }

  static int _date(String? text) {
    try {
      return HttpDate.parse(text ?? '').millisecondsSinceEpoch;
    } on Exception {
      return 0;
    }
  }

  /// Goes on where it was if the connection breaks, as it does on the way or after a long pause.
  @override
  Stream<List<int>> read(String path, int start, int end) async* {
    var position = start;
    final waiting = Stopwatch()..start();
    var limit = patience ~/ 3;
    for (var failures = 0; position < end;) {
      try {
        await for (final part in _readOnce(path, position, end)) {
          failures = 0;
          limit = patience;
          position += part.length;
          yield part;
          // The player may have taken its time.
          waiting.reset();
        }
        if (position < end) throw const RemoteException(RemoteProblem.unreachable, 'incomplete');
      } on RemoteException catch (error) {
        final passes = error.problem == RemoteProblem.unreachable || error.problem == RemoteProblem.busy;
        if (!passes || waiting.elapsed > limit) rethrow;
        failures++;
        await Future<void>.delayed(Duration(milliseconds: 300 * failures.clamp(1, 10)));
      }
    }
  }

  Stream<List<int>> _readOnce(String path, int start, int end) async* {
    final response = await _web.send('GET', _url(path), headers: {'Range': 'bytes=$start-${end - 1}'});
    // Not every server can begin anywhere.
    var skip = response.statusCode == HttpStatus.partialContent ? 0 : start;
    var left = end - start;
    try {
      await for (final part in response.timeout(const Duration(seconds: 30))) {
        if (skip >= part.length) {
          skip -= part.length;
          continue;
        }
        final wanted = part.sublist(skip, left < part.length - skip ? skip + left : part.length);
        skip = 0;
        left -= wanted.length;
        yield wanted;
        if (left == 0) return;
      }
    } on IOException catch (error) {
      throw RemoteException(RemoteProblem.unreachable, '$error');
    } on TimeoutException {
      throw const RemoteException(RemoteProblem.unreachable);
    }
  }

  @override
  Future<({Uint8List content, String version})?> load(String path) async {
    try {
      // Servers that compress a file on the way change its version, and then do not know it any more.
      final response = await _web.send('GET', _url(path), headers: {HttpHeaders.acceptEncodingHeader: 'identity'});
      final content = await WebConnection.collect(response);
      return (content: content, version: _versionOf(response.headers));
    } on RemoteException catch (error) {
      if (error.problem == RemoteProblem.notFound) return null;
      rethrow;
    }
  }

  /// Some compress all the same. Nextcloud and ownCloud then tell the real version as well.
  static String _versionOf(HttpHeaders headers) {
    final version = headers.value('oc-etag') ?? headers.value(HttpHeaders.etagHeader) ?? '';
    return version.replaceFirst(RegExp('^W/'), '').replaceFirst(RegExp(r'[-;](gzip|br|deflate|zstd)"$'), '"');
  }

  @override
  Future<void> store(String path, Uint8List content, {required String? version}) async {
    final slash = path.lastIndexOf('/');
    if (version == null && slash > 0) {
      try {
        await (await _web.send('MKCOL', _url(path.substring(0, slash), folder: true))).drain<void>();
      } on RemoteException catch (error) {
        // 405 says that the folder exists.
        if (error.detail != '405') rethrow;
      }
    }
    await _web.introduce();
    final response = await _web.send(
      'PUT',
      _url(path),
      headers: {
        'Content-Type': 'application/json',
        if (version == null) 'If-None-Match': '*' else if (version.isNotEmpty) 'If-Match': version,
      },
      body: content,
    );
    await response.drain<void>();
  }

  @override
  Future<void> close() async => _web.close();
}
