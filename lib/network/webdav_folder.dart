import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';

import 'remote_folder.dart';

/// A folder on a WebDAV server such as Nextcloud.
final class WebDavFolder implements RemoteFolder {
  /// A certificate that nobody known vouches for is accepted if the user has confirmed its [fingerprint].
  WebDavFolder(Uri address, {this._user = '', this._password = '', String? fingerprint})
    : _root = address.replace(pathSegments: [...address.pathSegments.where((part) => part.isNotEmpty), '']) {
    _client
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = 'AURA'
      ..badCertificateCallback = (certificate, _, _) {
        _unknown = sha256.convert(certificate.der).toString();
        return _unknown == fingerprint;
      }
      ..authenticate = (url, scheme, realm) async {
        // Asking again means that this was wrong.
        if (_user.isEmpty || !_asked.add('$scheme $realm')) return false;
        _client.addCredentials(
          _root,
          realm ?? '',
          scheme.toLowerCase() == 'digest'
              ? HttpClientDigestCredentials(_user, _password)
              : HttpClientBasicCredentials(_user, _password),
        );
        return true;
      };
  }

  final Uri _root;
  final String _user;
  final String _password;
  final HttpClient _client = HttpClient();
  final _asked = <String>{};
  String? _unknown;

  Uri _url(String path, {bool folder = false}) => _root.replace(
    pathSegments: [
      ..._root.pathSegments.where((part) => part.isNotEmpty),
      ...path.split('/').where((part) => part.isNotEmpty),
      if (folder) '',
    ],
  );

  Future<HttpClientResponse> _send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
  }) async {
    try {
      final request = await _client.openUrl(method, url);
      // Another address might lead anywhere, and take the password along.
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      if (body != null) {
        request.contentLength = body.length;
        request.add(body);
      }
      final response = await request.close().timeout(const Duration(seconds: 30));
      final problem = switch (response.statusCode) {
        >= 200 && < 300 => null,
        401 || 403 => RemoteProblem.refused,
        404 || 409 => RemoteProblem.notFound,
        412 => RemoteProblem.conflict,
        _ => RemoteProblem.unexpected,
      };
      if (problem == null) return response;
      await response.listen(null).cancel();
      throw RemoteException(problem, '${response.statusCode}');
    } on HandshakeException {
      throw RemoteException(_unknown == null ? RemoteProblem.unreachable : RemoteProblem.untrusted, _unknown ?? '');
    } on IOException catch (error) {
      throw RemoteException(RemoteProblem.unreachable, '$error');
    } on TimeoutException {
      throw const RemoteException(RemoteProblem.unreachable);
    }
  }

  static Future<Uint8List> _collect(HttpClientResponse response) async {
    final bytes = BytesBuilder(copy: false);
    await for (final part in response.timeout(const Duration(seconds: 30))) {
      bytes.add(part);
      if (bytes.length > maxSmallFile) throw const RemoteException(RemoteProblem.unexpected, 'too long');
    }
    return bytes.takeBytes();
  }

  @override
  Future<List<RemoteEntry>> list(String path) async {
    final url = _url(path, folder: true);
    final response = await _send(
      'PROPFIND',
      url,
      headers: {'Depth': '1', 'Content-Type': 'application/xml; charset=utf-8'},
      body: utf8.encode(
        '<?xml version="1.0" encoding="utf-8"?>'
        '<propfind xmlns="DAV:"><prop><resourcetype/><getcontentlength/></prop></propfind>',
      ),
    );
    final XmlDocument document;
    try {
      document = XmlDocument.parse(utf8.decode(await _collect(response), allowMalformed: true));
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
      ));
    }
    return entries;
  }

  @override
  Stream<List<int>> read(String path, int start, int end) async* {
    final response = await _send('GET', _url(path), headers: {'Range': 'bytes=$start-${end - 1}'});
    // Not every server can begin anywhere.
    var skip = response.statusCode == HttpStatus.partialContent ? 0 : start;
    var left = end - start;
    await for (final part in response) {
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
  }

  @override
  Future<({Uint8List content, String version})?> load(String path) async {
    try {
      final response = await _send('GET', _url(path));
      final content = await _collect(response);
      return (content: content, version: response.headers.value(HttpHeaders.etagHeader) ?? '');
    } on RemoteException catch (error) {
      if (error.problem == RemoteProblem.notFound) return null;
      rethrow;
    }
  }

  @override
  Future<void> store(String path, Uint8List content, {required String? version}) async {
    final slash = path.lastIndexOf('/');
    if (version == null && slash > 0) {
      try {
        await (await _send('MKCOL', _url(path.substring(0, slash), folder: true))).drain<void>();
      } on RemoteException catch (error) {
        // 405 says that the folder exists.
        if (error.detail != '405') rethrow;
      }
    }
    final response = await _send(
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
  Future<void> close() async => _client.close(force: true);
}
