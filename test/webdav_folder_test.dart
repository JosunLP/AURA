import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aura/network/remote_folder.dart';
import 'package:aura/network/webdav_folder.dart';
import 'package:flutter_test/flutter_test.dart';

/// As much of a WebDAV server as AURA needs.
final class _Server {
  final files = <String, List<int>>{'/dav/Musik/Größe & Co/Lied 1.flac': List.generate(5000, (i) => i % 256)};
  final folders = {'/dav/Musik/', '/dav/Musik/Größe & Co/'};
  final methods = <String>[];
  bool ranges = true;

  /// After how many bytes the connection breaks, once for each.
  final breaks = <int>[];

  /// Compresses like Apache in front of Nextcloud, or like nginx.
  String Function(String tag)? compressed;
  bool always = false;

  /// What it answers instead of anything else.
  int? status;
  late final HttpServer _server;
  late final Uri address;

  Future<void> start({SecurityContext? security}) async {
    _server = security == null
        ? await HttpServer.bind('127.0.0.1', 0)
        : await HttpServer.bindSecure('127.0.0.1', 0, security);
    address = Uri.parse('${security == null ? 'http' : 'https'}://127.0.0.1:${_server.port}/dav/Musik');
    _server.listen(_answer);
  }

  Future<void> stop() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final response = request.response;
    final path = Uri.decodeComponent(request.uri.path);
    methods.add('${request.method} $path');
    final body = [await for (final part in request) ...part];
    String? header(String name) => request.headers.value(name);
    String tag(List<int> content) => '"${Object.hashAll(content)}"';
    if (status case final status?) {
      response.statusCode = status;
    } else if (header('authorization') != 'Basic ${base64Encode(utf8.encode('ich:geheim'))}') {
      response
        ..statusCode = 401
        ..headers.set('WWW-Authenticate', 'Basic realm="Musik"');
    } else {
      switch (request.method) {
        case 'PROPFIND' when folders.contains(path):
          String entry(String href, String prop) =>
              '<d:response><d:href>${Uri.encodeFull(href)}</d:href>'
              '<d:propstat><d:prop>$prop</d:prop></d:propstat></d:response>';
          bool isChild(String other) =>
              other.startsWith(path) && other != path && !other.substring(path.length, other.length - 1).contains('/');
          response
            ..statusCode = 207
            ..write(
              '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">'
              '${entry(path, '<d:resourcetype><d:collection/></d:resourcetype>')}'
              '${[for (final folder in folders.where(isChild)) entry(folder, '<d:resourcetype><d:collection/></d:resourcetype>')].join()}'
              '${[for (final MapEntry(:key, :value) in files.entries)
                if (isChild(key)) entry(key, '<d:resourcetype/><d:getcontentlength>${value.length}</d:getcontentlength>')].join()}'
              '<d:response><d:href>/dav/Musik/..%2Fgeheim</d:href></d:response>'
              '</d:multistatus>',
            );
        case 'GET' when files.containsKey(path):
          final content = files[path]!;
          final range = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(header('range') ?? '');
          final asked = header('accept-encoding') ?? '';
          final change = always || asked.contains('gzip') ? compressed : null;
          response.headers.set('ETag', change == null ? tag(content) : change(tag(content)));
          if (range != null && breaks.isNotEmpty) {
            final socket = await response.detachSocket(writeHeaders: false);
            final start = int.parse(range[1]!);
            socket
              ..write('HTTP/1.1 206 Partial Content\r\nContent-Length: ${int.parse(range[2]!) + 1 - start}\r\n\r\n')
              ..add(content.sublist(start, start + breaks.removeAt(0)));
            await socket.flush();
            socket.destroy();
            return;
          }
          if (range == null || !ranges) {
            response.add(content);
          } else {
            response
              ..statusCode = 206
              ..add(content.sublist(int.parse(range[1]!), int.parse(range[2]!) + 1));
          }
        case 'PUT':
          final old = files[path];
          final match = header('if-match');
          if ((header('if-none-match') == '*' && old != null) ||
              (match != null && (old == null || match != tag(old)))) {
            response.statusCode = 412;
          } else {
            files[path] = body;
            response.statusCode = 201;
          }
        case 'MKCOL':
          response.statusCode = folders.add(path) ? 201 : 405;
        default:
          response.statusCode = 404;
      }
    }
    await response.close();
  }
}

void main() {
  late _Server server;
  late WebDavFolder folder;

  setUp(() async {
    server = _Server();
    await server.start();
    folder = WebDavFolder(server.address, user: 'ich', password: 'geheim');
  });
  tearDown(() async {
    await folder.close();
    await server.stop();
  });

  Matcher problem(RemoteProblem problem) =>
      throwsA(isA<RemoteException>().having((e) => e.problem, 'problem', problem));

  test('lists and reads, even from a server that cannot begin in the middle', () async {
    expect(await folder.list(''), [(name: 'Größe & Co', path: 'Größe & Co', isFolder: true, size: 0, modified: 0)]);
    final song = (await folder.list('Größe & Co')).single;
    expect((song.name, song.size, song.isFolder), ('Lied 1.flac', 5000, false));
    for (final ranges in [true, false]) {
      server.ranges = ranges;
      final bytes = [await for (final part in folder.read(song.path, 1000, 1300)) ...part];
      expect(bytes, server.files.values.first.sublist(1000, 1300));
    }
  });

  test('goes on where it was when the connection breaks, but not forever', () async {
    const song = 'Größe & Co/Lied 1.flac';
    final content = server.files.values.first;
    Future<List<int>> read() async => [await for (final part in folder.read(song, 100, 5000)) ...part];
    server.breaks.addAll([700, 0, 1500]);
    expect(await read(), content.sublist(100));
    final hasty = WebDavFolder(server.address, user: 'ich', password: 'geheim', patience: Duration.zero);
    addTearDown(hasty.close);
    server.breaks.add(700);
    await expectLater(hasty.read(song, 100, 5000).drain<void>(), problem(RemoteProblem.unreachable));
  });

  test('knows the version of a file that was compressed on the way', () async {
    await folder.store('sync.json', Uint8List.fromList([1]), version: null);
    for (final change in <String Function(String)>[
      (tag) => tag.replaceFirst(RegExp(r'"$'), '-gzip"'),
      (tag) => 'W/$tag',
    ]) {
      for (final always in [false, true]) {
        server
          ..compressed = change
          ..always = always;
        final there = (await folder.load('sync.json'))!;
        await folder.store('sync.json', Uint8List.fromList([...there.content, 2]), version: there.version);
      }
    }
    expect((await folder.load('sync.json'))!.content, [1, 2, 2, 2, 2]);
  });

  test('asks a Nextcloud for all files at once', () async {
    final asked = <String>[];
    var external = '';
    var status = 207;
    final server = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => server.close(force: true));
    const top = '/cloud/remote.php/dav/files/ich';
    server.listen((request) async {
      final body = utf8.decode([await for (final part in request) ...part]);
      asked.add('${request.method} ${Uri.decodeComponent(request.uri.path)}');
      String entry(String path, [String prop = '']) =>
          '<d:response><d:href>${Uri.encodeFull('$top/$path').replaceAll('&', '&amp;')}</d:href>'
          '<d:propstat><d:prop>$prop</d:prop></d:propstat></d:response>';
      String folder(String path) => entry(
        path,
        '<d:resourcetype><d:collection/></d:resourcetype><nc:mount-type>'
        '${path == external ? 'external' : ''}</nc:mount-type>',
      );
      request.response.statusCode = request.method == 'SEARCH' ? status : 207;
      request.response.write(
        '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:" xmlns:nc="http://nextcloud.org/ns">'
        '${request.method == 'SEARCH' ? [entry('Größe & Co/Live/1.mp3', '<d:getcontentlength>7</d:getcontentlength>'
                  '<d:getlastmodified>Tue, 29 Dec 2026 12:41:29 GMT</d:getlastmodified>'), entry('Anderes/2.mp3')].join() : [folder('Größe & Co/'), folder('Größe & Co/Platte/')].join()}'
        '</d:multistatus>',
      );
      // As it is, and not as in an address.
      if (request.method == 'SEARCH') expect(body, contains('<d:href>/files/ich/Größe &amp; Co</d:href>'));
      await request.response.close();
    });
    final cloud = WebDavFolder(Uri.parse('http://127.0.0.1:${server.port}$top'), user: 'ich', password: 'geheim');
    addTearDown(cloud.close);
    var found = await cloud.find('Größe & Co');
    expect(found!.files, [
      (
        name: '1.mp3',
        path: 'Größe & Co/Live/1.mp3',
        isFolder: false,
        size: 7,
        modified: DateTime.utc(2026, 12, 29, 12, 41, 29).millisecondsSinceEpoch,
      ),
    ]);
    expect(found.unsure, isEmpty);
    expect(asked.last, 'SEARCH /cloud/remote.php/dav/');

    // It may not know what is on other storages.
    external = 'Größe & Co/Platte/';
    found = await cloud.find('Größe & Co');
    expect(found!.unsure, ['Größe & Co/Platte']);
    external = 'Größe & Co/';
    expect(await cloud.find('Größe & Co'), isNull);

    // ownCloud cannot do it, and other servers are not even asked.
    external = '';
    status = 501;
    expect(await cloud.find('Größe & Co'), isNull);
    expect(await folder.find(''), isNull);
  });

  test('stores the content even if the server only then asks who is there', () async {
    for (final scheme in ['Basic realm="x"', 'Digest realm="x", nonce="1", qop="auth"']) {
      final stored = <List<int>>[];
      final server = await HttpServer.bind('127.0.0.1', 0);
      server.listen((request) async {
        final body = [await for (final part in request) ...part];
        final known = request.headers.value('authorization') != null;
        if (!known) request.response.headers.set('WWW-Authenticate', scheme);
        if (known && request.method == 'PUT') stored.add(body);
        request.response.statusCode = known ? 201 : 401;
        await request.response.close();
      });
      final folder = WebDavFolder(Uri.parse('http://127.0.0.1:${server.port}/'), user: 'ich', password: 'geheim');
      await folder.store('sync.json', Uint8List.fromList([1, 2]), version: null);
      expect(stored, [
        [1, 2],
      ]);
      await folder.close();
      await server.close(force: true);
    }
  });

  test('a server that is busy is no riddle', () async {
    for (final status in [423, 429, 503]) {
      server.status = status;
      await expectLater(folder.list(''), problem(RemoteProblem.busy));
      await expectLater(folder.store('x', Uint8List(1), version: '"1"'), problem(RemoteProblem.busy));
    }
  });

  test('says what is wrong', () async {
    await expectLater(folder.list('Nichts'), problem(RemoteProblem.notFound));
    await expectLater(WebDavFolder(server.address, user: 'ich').list(''), problem(RemoteProblem.refused));
    await expectLater(WebDavFolder(Uri.parse('http://127.0.0.1:1/')).list(''), problem(RemoteProblem.unreachable));
  });

  test('replaces a small file only as long as nobody else did', () async {
    expect(await folder.load('AURA/sync.json'), isNull);
    await folder.store('AURA/sync.json', Uint8List.fromList([1]), version: null);
    final first = (await folder.load('AURA/sync.json'))!;
    await folder.store('AURA/sync.json', Uint8List.fromList([2]), version: first.version);
    await expectLater(
      folder.store('AURA/sync.json', Uint8List.fromList([3]), version: first.version),
      problem(RemoteProblem.conflict),
    );
    await expectLater(
      folder.store('AURA/sync.json', Uint8List.fromList([3]), version: null),
      problem(RemoteProblem.conflict),
    );
    expect((await folder.load('AURA/sync.json'))!.content, [2]);
  });

  test('trusts an unknown certificate only if it is the confirmed one', () async {
    final keys = Directory.systemTemp.createTempSync('aura_tls');
    addTearDown(() => keys.deleteSync(recursive: true));
    final (key, certificate) = ('${keys.path}/key.pem', '${keys.path}/cert.pem');
    final made = Process.runSync('openssl', [
      ...['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-subj', '/CN=nas', '-days', '2'],
      ...['-keyout', key, '-out', certificate],
    ]);
    expect(made.exitCode, 0, reason: '${made.stderr}');
    final shown = Process.runSync('openssl', ['x509', '-in', certificate, '-noout', '-fingerprint', '-sha256']);
    final fingerprint = '${shown.stdout}'.split('=').last.trim().replaceAll(':', '').toLowerCase();
    final secure = _Server();
    await secure.start(
      security: SecurityContext()
        ..useCertificateChain(certificate)
        ..usePrivateKey(key),
    );
    addTearDown(secure.stop);
    WebDavFolder open(String? fingerprint) =>
        WebDavFolder(secure.address, user: 'ich', password: 'geheim', fingerprint: fingerprint);

    for (final wrong in [null, fingerprint.replaceRange(0, 1, fingerprint[0] == '0' ? '1' : '0')]) {
      await expectLater(
        open(wrong).list(''),
        throwsA(
          isA<RemoteException>()
              .having((e) => e.problem, 'problem', RemoteProblem.untrusted)
              .having((e) => e.detail, 'detail', fingerprint),
        ),
      );
    }
    expect(secure.methods, isEmpty);
    expect(await open(fingerprint).list(''), hasLength(1));
  });
}
