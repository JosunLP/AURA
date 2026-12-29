import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'remote_folder.dart';
import 'web_connection.dart';

typedef CloudAccount = ({String user, String password});

/// A sign-in that goes on in the browser, at [page]. [account] is `null` for as long as it has not been finished.
typedef BrowserSignIn = ({Uri page, Future<CloudAccount?> Function() account});

/// A Nextcloud or ownCloud, which only needs its address as the browser shows it. Whatever it sends is untrusted.
abstract interface class Cloud {
  /// Throws a [RemoteException] with [RemoteProblem.unexpected] if this cloud wants an app password instead.
  Future<BrowserSignIn> signIn();

  /// Where the files of [account] are.
  Future<Uri> filesOf(CloudAccount account);

  void close();
}

/// Finds the cloud at an address. Replaced in tests.
final findCloudProvider = Provider<Future<Cloud> Function(Uri address, {String? fingerprint})>((ref) => WebCloud.find);

final class WebCloud implements Cloud {
  WebCloud._(this._root, this._fingerprint, this._web);

  final Uri _root;
  final String? _fingerprint;
  final WebConnection _web;

  /// What comes after the address of the cloud itself in one copied from the browser.
  static const _inside = {
    'index.php',
    'remote.php',
    'status.php',
    'public.php',
    'ocs',
    'apps',
    'login',
    'settings',
    'files',
    'f',
  };

  static Future<Cloud> find(Uri address, {String? fingerprint}) async {
    final base = [
      ...address.pathSegments.where((part) => part.isNotEmpty).takeWhile((part) => !_inside.contains(part)),
    ];
    // Many share their address with a website.
    final places = [
      base,
      if (base.isEmpty) ...[
        ['nextcloud'],
        ['owncloud'],
      ],
    ];
    RemoteException? first;
    for (final place in places) {
      final root = Uri(
        scheme: address.scheme,
        host: address.host,
        port: address.hasPort ? address.port : null,
        pathSegments: place,
      );
      final web = WebConnection(root, fingerprint: fingerprint);
      try {
        final status = await _json(web, 'GET', web.url('status.php'));
        if (status['installed'] != true) throw const RemoteException(RemoteProblem.unexpected, 'no cloud');
        return WebCloud._(root, fingerprint, web);
      } on RemoteException catch (error) {
        web.close();
        first ??= error;
        // Without a connection, the other places are no better.
        if (error.problem == RemoteProblem.unreachable || error.problem == RemoteProblem.untrusted) rethrow;
      }
    }
    throw first!;
  }

  static Future<Map<String, Object?>> _json(
    WebConnection web,
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
  }) async {
    final answer = await WebConnection.collect(await web.send(method, url, headers: headers, body: body));
    try {
      return jsonDecode(utf8.decode(answer)) as Map<String, Object?>;
    } on Object {
      throw const RemoteException(RemoteProblem.unexpected, 'no answer in JSON');
    }
  }

  /// Behind a proxy, clouds are often wrong about their own address. Whatever they say, the sign-in stays with the
  /// server the user has entered.
  Uri _here(Object? address) {
    final uri = address is String ? Uri.tryParse(address) : null;
    if (uri == null || !uri.path.startsWith('/')) {
      throw const RemoteException(RemoteProblem.unexpected, 'no address');
    }
    return Uri(
      scheme: _root.scheme,
      host: _root.host,
      port: _root.hasPort ? _root.port : null,
      path: uri.path,
      query: uri.hasQuery ? uri.query : null,
    );
  }

  /// Login flow v2 of Nextcloud. It ends with a password for this app only, also for accounts with a second factor.
  @override
  Future<BrowserSignIn> signIn() async {
    final Map<String, Object?> flow;
    try {
      flow = await _json(_web, 'POST', _web.url('index.php/login/v2'), body: const []);
    } on RemoteException catch (error) {
      if (error.problem == RemoteProblem.unreachable || error.problem == RemoteProblem.untrusted) rethrow;
      throw RemoteException(RemoteProblem.unexpected, 'no sign-in: ${error.detail}');
    }
    final poll = flow['poll'];
    final token = poll is Map ? poll['token'] : null;
    if (poll is! Map || token is! String) throw const RemoteException(RemoteProblem.unexpected, 'no sign-in');
    final endpoint = _here(poll['endpoint']);
    return (
      page: _here(flow['login']),
      account: () async {
        final Map<String, Object?> answer;
        try {
          answer = await _json(
            _web,
            'POST',
            endpoint,
            headers: {'Content-Type': 'application/x-www-form-urlencoded'},
            body: utf8.encode(Uri(queryParameters: {'token': token}).query),
          );
        } on RemoteException catch (error) {
          // "Not yet", or no network while the browser is in front.
          if (error.problem == RemoteProblem.notFound || error.problem == RemoteProblem.unreachable) return null;
          rethrow;
        }
        final (user, password) = (answer['loginName'], answer['appPassword']);
        if (user is! String || password is! String) {
          throw const RemoteException(RemoteProblem.unexpected, 'no account');
        }
        return (user: user, password: password);
      },
    );
  }

  @override
  Future<Uri> filesOf(CloudAccount account) async {
    final web = WebConnection(
      _root,
      user: account.user,
      password: account.password,
      fingerprint: _fingerprint,
      basic: true,
    );
    try {
      // People may sign in with their mail address, but their folder is named differently.
      final answer = await _json(
        web,
        'GET',
        web.url('ocs/v1.php/cloud/user', query: {'format': 'json'}),
        headers: {'OCS-APIRequest': 'true'},
      );
      final id = switch (answer) {
        {'ocs': {'data': {'id': final String id}}} when isPlainName(id) => id,
        // ownCloud 10 says so with an answer that is otherwise fine.
        {'ocs': {'meta': {'statuscode': 997}}} => throw const RemoteException(RemoteProblem.refused, '997'),
        _ => throw const RemoteException(RemoteProblem.unexpected, 'no user'),
      };
      return _root.replace(
        pathSegments: [..._root.pathSegments.where((part) => part.isNotEmpty), 'remote.php', 'dav', 'files', id],
      );
    } finally {
      web.close();
    }
  }

  @override
  void close() => _web.close();
}
