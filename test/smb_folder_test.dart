@Tags(['native'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:aura/network/ntlm.dart';
import 'package:aura/network/remote_folder.dart';
import 'package:aura/network/smb_folder.dart';
import 'package:flutter_test/flutter_test.dart';

/// Talks to a real Samba server, which needs `samba` (see README).
void main() {
  test('MD4 agrees with RFC 1320', () {
    String hash(String text) => [for (final byte in md4(text.codeUnits)) byte.toRadixString(16).padLeft(2, '0')].join();
    expect(hash(''), '31d6cfe0d16ae931b73c59d7e0c089c0');
    expect(hash('abc'), 'a448017aaf21d8525fc10ae87aa6729d');
    expect(
      hash('12345678901234567890123456789012345678901234567890123456789012345678901234567890'),
      'e33b4ddc9c38f2199c3e7b164fcc0536',
    );
  });

  group('Samba', () {
    late Directory root;
    late Process server;
    late int port;
    final user = Platform.environment['USER'] ?? 'root';
    final music = Uint8List.fromList([for (var i = 0; i < 700001; i++) i * 7 % 253]);
    late SmbFolder folder;

    Uri address([String path = 'Musik']) => Uri.parse('smb://127.0.0.1:$port/$path');

    setUpAll(() async {
      root = Directory.systemTemp.createTempSync('aura_smb');
      final share = Directory('${root.path}/share')..createSync();
      Directory('${share.path}/Alben/Größe & Co').createSync(recursive: true);
      File('${share.path}/Alben/Größe & Co/Lied 1.flac').writeAsBytesSync(music);
      for (var i = 0; i < 1500; i++) {
        File('${share.path}/Alben/$i ${'lang' * 10}.mp3').writeAsStringSync('$i');
      }
      final socket = await ServerSocket.bind('127.0.0.1', 0);
      port = socket.port;
      await socket.close();
      for (final name in ['private', 'state', 'cache', 'lock', 'pid', 'rpc']) {
        Directory('${root.path}/$name').createSync();
      }
      final config = File('${root.path}/smb.conf')
        ..writeAsStringSync('''
[global]
  smb ports = $port
  bind interfaces only = yes
  interfaces = 127.0.0.1/8
  private dir = ${root.path}/private
  state directory = ${root.path}/state
  cache directory = ${root.path}/cache
  lock directory = ${root.path}/lock
  pid directory = ${root.path}/pid
  ncalrpc dir = ${root.path}/rpc
  log file = ${root.path}/log
  server signing = mandatory
  disable spoolss = yes
[Musik]
  path = ${share.path}
  read only = no
''');
      final password = await Process.start('pdbedit', ['-s', config.path, '-a', '-t', '-u', user]);
      password.stdin.write('geheim ü\ngeheim ü\n');
      await password.stdin.close();
      expect(await password.exitCode, 0);
      server = await Process.start('smbd', ['-F', '-l', root.path, '-s', config.path]);
      for (var i = 0; i < 100; i++) {
        try {
          (await Socket.connect('127.0.0.1', port)).destroy();
          return;
        } on SocketException {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
      fail('Samba does not start: ${File('${root.path}/log').readAsStringSync()}');
    });
    tearDownAll(() async {
      server.kill();
      await server.exitCode;
      root.deleteSync(recursive: true);
    });
    setUp(() => folder = SmbFolder(address(), user: user, password: 'geheim ü'));
    tearDown(() => folder.close());

    Matcher problem(RemoteProblem problem) =>
        throwsA(isA<RemoteException>().having((e) => e.problem, 'problem', problem));

    test('lists and reads', () async {
      final album = (await folder.list('')).single;
      expect((album.name, album.path, album.isFolder), ('Alben', 'Alben', true));
      expect(DateTime.fromMillisecondsSinceEpoch(album.modified).difference(DateTime.now()).inHours, 0);
      final albums = await folder.list('Alben');
      expect(albums, hasLength(1501));
      final song = (await SmbFolder(address('Musik/Alben'), user: user, password: 'geheim ü').list('Größe & Co'))
          .single;
      expect((song.path, song.size), ('Größe & Co/Lied 1.flac', music.length));
      Future<List<int>> read(int start, int end) async => [
        await for (final part in folder.read('Alben/Größe & Co/Lied 1.flac', start, end)) ...part,
      ];
      expect(await read(0, music.length), music);
      expect(await read(65530, 65540), music.sublist(65530, 65540));
      // A player that skips stops reading in the middle.
      await folder.read('Alben/Größe & Co/Lied 1.flac', 0, music.length).first;
      expect(await read(700000, 700001), music.sublist(700000));
    });

    test('says what is wrong', () async {
      await expectLater(folder.list('Nichts'), problem(RemoteProblem.notFound));
      await expectLater(SmbFolder(address(), user: user, password: 'falsch').list(''), problem(RemoteProblem.refused));
      await expectLater(
        SmbFolder(address('Fehlt'), user: user, password: 'geheim ü').list(''),
        problem(RemoteProblem.notFound),
      );
      await expectLater(SmbFolder(Uri.parse('smb://127.0.0.1:1/x')).list(''), problem(RemoteProblem.unreachable));
    });

    test('replaces a small file only as long as nobody else did', () async {
      expect(await folder.load('AURA/sync.json'), isNull);
      await folder.store('AURA/sync.json', Uint8List.fromList([1, 2, 3]), version: null);
      final first = (await folder.load('AURA/sync.json'))!;
      expect(first.content, [1, 2, 3]);
      await folder.store('AURA/sync.json', Uint8List(100000), version: first.version);
      expect((await folder.load('AURA/sync.json'))!.content, hasLength(100000));
      await expectLater(
        folder.store('AURA/sync.json', Uint8List(1), version: first.version),
        problem(RemoteProblem.conflict),
      );
      await expectLater(folder.store('AURA/sync.json', Uint8List(1), version: null), problem(RemoteProblem.conflict));
    });

    test('connects again after the connection was lost', () async {
      await folder.list('');
      Process.runSync('pkill', ['-P', '${server.pid}']);
      expect(await folder.list(''), hasLength(greaterThan(0)));
    });
  });
}
