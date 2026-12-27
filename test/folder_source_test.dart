import 'dart:io';

import 'package:aura/library/folder_scanner.dart';
import 'package:aura/library/media_source.dart';
import 'package:aura_core/aura_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('aura_folder'));
  tearDown(() => root.deleteSync(recursive: true));

  void write(String path, [String content = 'broken']) => File('${root.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  test('lists audio only, survives damaged files and classifies spoken content', () {
    write('A/Song.MP3');
    write('Hörbücher/Buch/01.mp3');
    write('Podcasts/Folge.ogg');
    write('Ljudböcker/Bok/01.mp3');
    write('B/Book.m4b');
    write('B/cover.jpg');
    write('.trash/Old.mp3');
    write('A/import.mp3.part');
    final files = {for (final file in scanFolder(root, const {})) file.path: file};
    expect(
      files.keys,
      unorderedEquals([
        'A/Song.MP3',
        'Hörbücher/Buch/01.mp3',
        'Ljudböcker/Bok/01.mp3',
        'Podcasts/Folge.ogg',
        'B/Book.m4b',
      ]),
    );
    expect(files['A/Song.MP3']!.title, 'Song');
    expect(files['Hörbücher/Buch/01.mp3']!.kind, MediaKind.audiobook);
    expect(files['Ljudböcker/Bok/01.mp3']!.kind, MediaKind.audiobook);
    expect(files['B/Book.m4b']!.kind, MediaKind.audiobook);
    expect(files['Podcasts/Folge.ogg']!.kind, MediaKind.podcast);
    expect(readArtwork(File('${root.path}/A/Song.MP3')), isNull);
  });

  test('unchanged files are not opened again', () {
    write('a.mp3');
    final first = scanFolder(root, const {}).single;
    expect(scanFolder(root, {first.path: first}).single, same(first));
    write('a.mp3', 'longer content');
    expect(scanFolder(root, {first.path: first}).single, isNot(same(first)));
  });

  test('an edit replaces the file or leaves it alone', () async {
    final source = FolderSource(root, canImport: true);
    final audio = [0xFF, 0xFB, 0x90, 0x44, ...List.filled(400, 1)];
    File('${root.path}/a.mp3').writeAsBytesSync(audio);
    write('b.mp3');
    final before = {for (final file in scanFolder(root, const {})) file.path: file};
    await source.editTags(before['a.mp3']!, {TagKey.title: 'Größer', TagKey.artist: 'Åsa'});
    await expectLater(source.editTags(before['b.mp3']!, {TagKey.title: 'x'}), throwsA(isA<UneditableFileException>()));
    final after = {for (final file in scanFolder(root, before)) file.path: file};
    expect((after['a.mp3']!.title, after['a.mp3']!.artist), ('Größer', 'Åsa'));
    expect(after['b.mp3'], same(before['b.mp3']));
    expect(root.listSync(), hasLength(2), reason: 'no temporary files are left');
  });

  test('lyrics next to a file win over those inside, and unreadable ones are no error', () async {
    final source = FolderSource(root, canImport: true);
    write('a.mp3');
    write('a.lrc', '[00:01]Zeile');
    write('b.opus');
    Future<Lyrics?> lyrics(String path) => source.lyrics(ScannedFile(path: path, uri: path, title: path));
    expect((await lyrics('a.mp3'))!.lines, [(start: const Duration(seconds: 1), text: 'Zeile')]);
    expect(await lyrics('b.opus'), isNull);
    await expectLater(lyrics('gone.mp3'), throwsA(isA<FileSystemException>()));
    await expectLater(lyrics('gone.opus'), throwsA(isA<FileSystemException>()));
  });

  test('a cue sheet next to a file lists its tracks', () async {
    final source = FolderSource(root, canImport: true);
    const sheet =
        'FILE "x.wav" WAVE\nTRACK 01 AUDIO\nINDEX 01 00:00:00\nTRACK 02 AUDIO\nTITLE "Zwölf"\nINDEX 01 01:00:00';
    for (final (audio, cue) in [('a.flac', 'a.cue'), ('b.flac', 'b.flac.cue')]) {
      write(audio);
      write(cue, sheet);
      final tracks = await source.cueSheet(ScannedFile(path: audio, uri: audio, title: audio));
      expect([for (final track in tracks) track.title], ['', 'Zwölf']);
    }
    expect(await source.cueSheet(const ScannedFile(path: 'c.flac', uri: '', title: '')), isEmpty);
    expect(await source.scan(const {}), hasLength(2), reason: 'cue sheets are no music');
  });

  test('imports never overwrite and cannot leave the folder', () async {
    final source = FolderSource(root, canImport: true);
    final outside = Directory.systemTemp.createTempSync('aura_import');
    addTearDown(() => outside.deleteSync(recursive: true));
    final file = File('${outside.path}/x')..writeAsStringSync('new');
    write('song.mp3', 'old');
    await source.import([(name: 'song.mp3', path: file.path), (name: '../../evil.mp3', path: file.path)]);
    expect(File('${root.path}/song.mp3').readAsStringSync(), 'old');
    expect([
      for (final entry in root.listSync()) entry.uri.pathSegments.last,
    ], unorderedEquals(['song.mp3', 'song (2).mp3', '_.._evil.mp3']));
  });
}
