import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aura/library/local_streams.dart';
import 'package:aura/security/vault.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  late Directory folder;
  late Vault vault;
  final key = List.generate(32, (i) => i);
  // More than two blocks, and not a whole number of them.
  final content = Uint8List.fromList([for (var i = 0; i < 150000; i++) i * 31 % 251]);

  setUp(() async {
    root = Directory.systemTemp.createTempSync('aura_vault');
    folder = Directory('${root.path}/vault');
    vault = Vault(folder, key);
    final source = File('${root.path}/Geheim.mp3')..writeAsBytesSync(content);
    await vault.add(source.path, title: 'Mein Geheimnis', artist: 'Ich', durationMs: 1000);
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<List<int>> read(VaultEntry entry, int start, int end) async => [
    await for (final part in vault.read(entry, start, end)) ...part,
  ];

  test('gives back exactly what was put in, from anywhere', () async {
    final entry = (await vault.entries()).single;
    expect((entry.title, entry.artist, entry.name, entry.size), ('Mein Geheimnis', 'Ich', 'Geheim.mp3', 150000));
    for (final (start, end) in [(0, 150000), (65535, 65537), (131072, 150000), (10, 11), (149999, 150000)]) {
      expect(await read(entry, start, end), content.sublist(start, end));
    }
    final target = File('${root.path}/out.mp3');
    await vault.export(entry, target);
    expect(target.readAsBytesSync(), content);
    await vault.delete(entry);
    expect(await vault.entries(), isEmpty);
  });

  test('shows nothing to anybody without the key', () async {
    final bytes = folder.listSync().whereType<File>().single.readAsBytesSync();
    final text = latin1.decode(bytes);
    expect(text, isNot(contains('Geheim')));
    expect(text, isNot(contains(latin1.decode(content.sublist(0, 16)))));
    expect(await Vault(folder, List.filled(32, 1)).entries(), isEmpty);
  });

  test('notices every change', () async {
    final entry = (await vault.entries()).single;
    final file = folder.listSync().whereType<File>().single;
    final bytes = file.readAsBytesSync();
    final blocks = bytes.length - 150000 - 3 * 16;
    Future<void> expectRefusal(List<int> changed) async {
      file.writeAsBytesSync(changed);
      await expectLater(read(entry, 0, 150000), throwsA(isA<VaultException>()));
    }

    await expectRefusal([...bytes]..[blocks + 70000] ^= 1);
    await expectRefusal(bytes.sublist(0, bytes.length - 1));
    await expectRefusal(bytes.sublist(0, blocks + 65552));
    const block = 65536 + 16;
    await expectRefusal([
      ...bytes.sublist(0, blocks),
      ...bytes.sublist(blocks + block, blocks + 2 * block),
      ...bytes.sublist(blocks, blocks + block),
      ...bytes.sublist(blocks + 2 * block),
    ]);
  });

  test('leaves nothing behind when adding fails', () async {
    await expectLater(vault.add('${root.path}/missing.mp3', title: ''), throwsA(isA<FileSystemException>()));
    expect(folder.listSync(), hasLength(1));
  });

  test('a stream can be read in parts, but only by those who know its address', () async {
    final streams = LocalStreams();
    addTearDown(streams.close);
    final url = Uri.parse(
      await streams.publish((
        size: content.length,
        mimeType: 'audio/mpeg',
        read: (start, end) => Stream.value(content.sublist(start, end)),
      ), name: 'Ein Lied?.mp3'),
    );
    expect(url.path, endsWith('.mp3'));
    final client = HttpClient();
    addTearDown(client.close);
    Future<(int, List<int>)> get(Uri url, [String? range]) async {
      final request = await client.getUrl(url);
      if (range != null) request.headers.set('range', range);
      final response = await request.close();
      return (response.statusCode, [await for (final part in response) ...part]);
    }

    var (status, body) = await get(url);
    expect((status, body.length), (200, 150000));
    (status, body) = await get(url, 'bytes=100-199');
    expect(status, 206);
    expect(body, content.sublist(100, 200));
    (status, body) = await get(url, 'bytes=149990-');
    expect(body, content.sublist(149990));
    expect((await get(url, 'bytes=150000-')).$1, 416);
    expect((await get(url.replace(path: '/something.mp3'))).$1, 404);
    await streams.revive();
    expect((await get(url)).$1, 200);
  });
}
