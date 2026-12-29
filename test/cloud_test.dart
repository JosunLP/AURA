import 'dart:convert';
import 'dart:io';

import 'package:aura/network/cloud.dart';
import 'package:aura/network/remote_folder.dart';
import 'package:aura/network/web_connection.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers as Nextcloud 35, ownCloud 10 and ownCloud Infinite Scale do, as far as AURA asks them anything.
final class _Server {
  _Server({this.place = ''});

  /// Below which path the cloud is.
  final String place;
  bool browser = true;
  bool finished = false;

  /// What the cloud believes its address to be.
  String own = 'http://falsch.example';
  final requests = <String>[];
  late final HttpServer _server;
  Uri get address => Uri.parse('http://127.0.0.1:${_server.port}');

  Future<void> start() async {
    _server = await HttpServer.bind('127.0.0.1', 0);
    _server.listen(_answer);
  }

  Future<void> stop() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final body = await utf8.decodeStream(request);
    final path = request.uri.path;
    requests.add('${request.method} $path');
    final response = request.response;
    void json(Object value) => response.write(jsonEncode(value));
    if (path == '$place/status.php') {
      json({'installed': true, 'productname': 'Wolke'});
    } else if (path == '$place/index.php/login/v2' && browser) {
      json({
        'poll': {'token': 'to+ken', 'endpoint': '$own$place/login/v2/poll'},
        'login': '$own$place/login/v2/flow/abc',
      });
    } else if (path == '$place/login/v2/poll' && finished && body == 'token=to%2Bken') {
      json({'server': own, 'loginName': 'ich@example.org', 'appPassword': 'nur-für-aura'});
    } else if (path == '$place/ocs/v1.php/cloud/user') {
      final right = 'Basic ${base64Encode(utf8.encode('ich@example.org:nur-für-aura'))}';
      if (request.headers.value('authorization') == right && request.headers.value('ocs-apirequest') == 'true') {
        json({
          'ocs': {
            'data': {'id': 'ich & du'},
          },
        });
      } else {
        json({
          'ocs': {
            'meta': {'statuscode': 997},
            'data': <Object>[],
          },
        });
      }
    } else {
      response.statusCode = 404;
    }
    await response.close();
  }
}

void main() {
  Matcher problem(RemoteProblem problem) =>
      throwsA(isA<RemoteException>().having((e) => e.problem, 'problem', problem));
  const account = (user: 'ich@example.org', password: 'nur-für-aura');

  Future<_Server> serve({String place = ''}) async {
    final server = _Server(place: place);
    await server.start();
    addTearDown(server.stop);
    return server;
  }

  Future<Cloud> find(Uri address) async {
    final cloud = await WebCloud.find(address);
    addTearDown(cloud.close);
    return cloud;
  }

  test('is found from whatever address the browser shows', () async {
    for (final (place, entered) in [
      ('', ''),
      ('', '/index.php/apps/files/files/12'),
      ('', '/files/spaces/personal'),
      ('/nextcloud', ''),
      ('/privat/wolke', '/privat/wolke/login'),
    ]) {
      final server = await serve(place: place);
      final cloud = await find(server.address.replace(path: entered));
      expect('${await cloud.filesOf(account)}', '${server.address}$place/remote.php/dav/files/ich%20&%20du');
    }
  });

  test('is not found where there is something else', () async {
    final server = await serve(place: '/ganz/woanders');
    await expectLater(WebCloud.find(server.address), problem(RemoteProblem.notFound));
    await expectLater(WebCloud.find(Uri.parse('http://127.0.0.1:1')), problem(RemoteProblem.unreachable));
  });

  test('signs in with the browser, and only with the server that was entered', () async {
    final server = await serve();
    final cloud = await find(server.address);
    final signIn = await cloud.signIn();
    expect('${signIn.page}', '${server.address}/login/v2/flow/abc');
    expect(await signIn.account(), isNull);
    server.finished = true;
    expect(await signIn.account(), account);

    server.browser = false;
    await expectLater(cloud.signIn(), problem(RemoteProblem.unexpected));
    await expectLater(cloud.filesOf((user: 'ich', password: 'falsch')), problem(RemoteProblem.refused));
  });

  test('gets the password without asking, as some ask for something else first', () async {
    final server = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.headers.value('authorization') == null) {
        request.response
          ..statusCode = 401
          ..headers.add('WWW-Authenticate', 'Bearer realm="ocis"')
          ..headers.add('WWW-Authenticate', 'Basic realm="ocis"');
      }
      await request.response.close();
    });
    final address = Uri.parse('http://127.0.0.1:${server.port}/remote.php/dav/files/ich');
    expect(isCloudAddress(address), isTrue);
    final web = WebConnection(address, user: 'ich', password: 'geheim', basic: isCloudAddress(address));
    addTearDown(web.close);
    expect((await web.send('GET', web.url('lied.mp3'))).statusCode, 200);
  });
}
