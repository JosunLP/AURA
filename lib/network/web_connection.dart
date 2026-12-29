import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'remote_folder.dart';

/// Whether [address] is that of the files in a Nextcloud or ownCloud.
bool isCloudAddress(Uri address) => address.scheme.startsWith('http') && address.pathSegments.contains('remote.php');

/// Speaks HTTP with one server the user has set up, and with no other.
final class WebConnection {
  /// With [basic], user and password are sent without waiting to be asked. ownCloud Infinite Scale needs that, as it
  /// asks for something else first, and [HttpClient] only looks at the first.
  WebConnection(Uri address, {this._user = '', this._password = '', String? fingerprint, bool basic = false})
    : _root = address.replace(pathSegments: [...address.pathSegments.where((part) => part.isNotEmpty), '']),
      _authorization = basic && _user.isNotEmpty ? 'Basic ${base64Encode(utf8.encode('$_user:$_password'))}' : null {
    _client
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = 'AURA'
      ..badCertificateCallback = (certificate, _, _) {
        _unknown = sha256.convert(certificate.der).toString();
        return _unknown == fingerprint;
      }
      ..authenticate = (url, scheme, realm) async {
        // Asking again means that this was wrong.
        if (_authorization != null || _user.isEmpty || !_asked.add('$scheme $realm')) return false;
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
  final String? _authorization;
  final HttpClient _client = HttpClient();
  final _asked = <String>{};
  String? _unknown;

  /// The address of [path] on this server.
  Uri url(String path, {bool folder = false, Map<String, String>? query}) => _root.replace(
    pathSegments: [
      ..._root.pathSegments.where((part) => part.isNotEmpty),
      ...path.split('/').where((part) => part.isNotEmpty),
      if (folder) '',
    ],
    queryParameters: query,
  );

  Future<HttpClientResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
    Duration patience = const Duration(seconds: 30),
  }) async {
    try {
      final request = await _client.openUrl(method, url);
      // Another address might lead anywhere, and take the password along.
      request.followRedirects = false;
      if (_authorization case final authorization?) {
        request.headers.set(HttpHeaders.authorizationHeader, authorization);
      }
      headers.forEach(request.headers.set);
      if (body != null) {
        request.contentLength = body.length;
        request.add(body);
      }
      final response = await request.close().timeout(patience);
      final problem = switch (response.statusCode) {
        >= 200 && < 300 => null,
        401 || 403 => RemoteProblem.refused,
        404 || 409 => RemoteProblem.notFound,
        412 => RemoteProblem.conflict,
        423 || 429 || 502 || 503 || 504 => RemoteProblem.busy,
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
    } on StateError catch (error) {
      // Somebody else has closed the connection in the meantime.
      throw RemoteException(RemoteProblem.unreachable, '$error');
    }
  }

  /// To be called before something is stored: if the server only then asks who is there, [HttpClient] repeats the request
  /// without its content, which would leave an empty file.
  Future<void> introduce() async {
    if (_authorization != null || _user.isEmpty) return;
    await (await send('PROPFIND', _root, headers: {'Depth': '0'})).drain<void>();
  }

  static Future<Uint8List> collect(HttpClientResponse response) async {
    final bytes = BytesBuilder(copy: false);
    try {
      await for (final part in response.timeout(const Duration(seconds: 30))) {
        bytes.add(part);
        if (bytes.length > maxSmallFile) throw const RemoteException(RemoteProblem.unexpected, 'too long');
      }
    } on IOException catch (error) {
      throw RemoteException(RemoteProblem.unreachable, '$error');
    } on TimeoutException {
      throw const RemoteException(RemoteProblem.unreachable);
    }
    return bytes.takeBytes();
  }

  void close() => _client.close(force: true);
}
