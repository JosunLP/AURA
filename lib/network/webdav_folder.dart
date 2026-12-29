import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'remote_folder.dart';
import 'web_connection.dart';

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
    final XmlDocument document;
    try {
      document = XmlDocument.parse(utf8.decode(await WebConnection.collect(response), allowMalformed: true));
    } on XmlException {
      throw const RemoteException(RemoteProblem.unexpected, 'no WebDAV');
    }
    final depth = url.pathSegments.where((part) => part.isNotEmpty).length;
    final entries = <RemoteEntry>[];
    for (final item in document.findAllElements('response', namespaceUri: 'DAV:')) {
      final href = item.findElements('href', namespaceUri: 'DAV:').firstOrNull?.innerText.trim();
      final List<String> parts;
      try {
        parts = [...Uri.parse(href ?? '').pathSegments.where((part) => part.isNotEmpty)];
      } on FormatException {
        continue;
      }
      // The folder itself is listed, too.
      if (parts.length != depth + 1 || !isPlainName(parts.last)) continue;
      final size = item.findAllElements('getcontentlength', namespaceUri: 'DAV:').firstOrNull?.innerText.trim();
      entries.add((
        name: parts.last,
        path: path.isEmpty ? parts.last : '$path/${parts.last}',
        isFolder: item.findAllElements('collection', namespaceUri: 'DAV:').isNotEmpty,
        size: int.tryParse(size ?? '') ?? 0,
        modified: _date(item.findAllElements('getlastmodified', namespaceUri: 'DAV:').firstOrNull?.innerText.trim()),
      ));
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
