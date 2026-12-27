import 'dart:io';
import 'dart:typed_data';

import 'package:aura/library/media_source.dart';
import 'package:aura_core/aura_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Android side is replaced by one that works on an ordinary file and can fail half-way.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const source = MediaStoreSource();
  const changes = {TagKey.title: 'New'};
  final audio = [0xFF, 0xFB, 0x90, 0x44, ...List.filled(400, 1)];

  late Directory dir;
  late File song;
  late ScannedFile entry;

  /// How many of the next attempts to overwrite the file break off in the middle.
  late int failures;

  /// What the index of the system reports.
  late List<Object?> rows;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('aura_store');
    song = File('${dir.path}/song.mp3')..writeAsBytesSync(audio);
    entry = ScannedFile(path: song.path, uri: song.path, title: 'song');
    failures = 0;
    rows = [];
    messenger
      ..setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path)
      ..setMockMethodCallHandler(const MethodChannel('app.aura/media'), (call) async {
        switch (call.method) {
          case 'copyOut':
            final arguments = call.arguments as Map;
            File(arguments['uri'] as String).copySync(arguments['target'] as String);
          case 'replace':
            final arguments = call.arguments as Map;
            final content = File(arguments['content'] as String).readAsBytesSync();
            final target = File(arguments['uri'] as String);
            if (failures > 0) {
              failures--;
              target.writeAsBytesSync(content.sublist(0, content.length ~/ 2));
              throw PlatformException(code: 'failed');
            }
            target.writeAsBytesSync(content);
          case 'scan':
            return rows;
        }
        return null;
      });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Directory work() => Directory('${dir.path}/tag_edit');

  test('tags and cover of WAV files are read by the app, as Android does not know them', () async {
    List<int> chunk(String id, List<int> data) => [
      ...id.codeUnits,
      ...Uint8List(4)..buffer.asByteData().setUint32(0, data.length, Endian.little),
      ...data,
    ];
    final plain = File('${dir.path}/plain.wav')
      ..writeAsBytesSync(
        chunk('RIFF', [
          ...'WAVE'.codeUnits,
          ...chunk('fmt ', List.filled(16, 1)),
          ...chunk('data', List.filled(50, 1)),
        ]),
      );
    final wav = File('${dir.path}/song.wav');
    final cover = Cover.tryParse(Uint8List.fromList([0xFF, 0xD8, 0xFF, 7]))!;
    copyWithTags(plain, wav, const {
      TagKey.title: 'Neu 音',
      TagKey.artist: 'Artist',
      TagKey.albumArtist: 'Band',
      TagKey.trackNumber: '3/12',
      TagKey.discNumber: '2',
      TagKey.year: '1999',
    }, cover: CoverChange(cover));
    Map<String, Object?> row(String path) => {
      'path': path, 'uri': path, 'title': 'from Android', 'album': 'Music', //
      'duration': 1000, 'size': 9, 'modified': 5, 'mime': 'audio/x-wav', 'kind': 'music',
    };
    rows = [row(wav.path), row(plain.path), row(song.path), row('${dir.path}/hidden.wav')];
    final [tagged, untagged, mp3, unreadable] = await source.scan(const {});
    expect((tagged.title, tagged.artist, tagged.albumArtist, tagged.album), ('Neu 音', 'Artist', 'Band', 'Music'));
    expect((tagged.trackNumber, tagged.discNumber, tagged.year, tagged.durationMs), (3, 2, 1999, 1000));
    expect((untagged.title, untagged.artist), ('plain', null));
    expect((mp3.title, unreadable.title), ('from Android', 'from Android'));
    expect(await source.artwork(tagged), cover.bytes);
    expect(await source.artwork(mp3), isNull);
    expect(await source.artwork(unreadable), isNull);
  });

  test('lyrics come from a copy where the file itself cannot be opened', () async {
    final flac = [...'fLaC'.codeUnits, 0x84, 0, 0, 23, 0, 0, 0, 0, 1, 0, 0, 0, 11, 0, 0, 0, ...'LYRICS=Text'.codeUnits];
    song.writeAsBytesSync(flac);
    final hidden = ScannedFile(path: '${dir.path}/hidden.flac', uri: song.path, title: 'x');
    expect((await source.lyrics(hidden))!.lines.single.text, 'Text');
    expect(dir.listSync(), hasLength(1), reason: 'the copy is gone');
  });

  test('an edit reaches the file and leaves nothing behind', () async {
    await source.editTags(entry, changes);
    expect(String.fromCharCodes(song.readAsBytesSync()), contains('New'));
    expect(work().existsSync(), isFalse);
  });

  test('a file that cannot be edited is not opened for writing', () async {
    song.writeAsStringSync('not audio');
    failures = 1;
    await expectLater(source.editTags(entry, changes), throwsA(isA<UneditableFileException>()));
    expect((song.readAsStringSync(), failures, work().existsSync()), ('not audio', 1, false));
  });

  test('the original returns at once if writing breaks off', () async {
    failures = 1;
    await expectLater(source.editTags(entry, changes), throwsA(isA<PlatformException>()));
    expect(song.readAsBytesSync(), audio);
    expect(work().existsSync(), isFalse);
  });

  test('the original is kept until it can be put back', () async {
    failures = 3;
    await expectLater(source.editTags(entry, changes), throwsA(isA<PlatformException>()));
    expect(song.readAsBytesSync(), isNot(audio));
    await expectLater(source.editTags(entry, changes), throwsA(isA<FileSystemException>()));
    expect(song.readAsBytesSync(), isNot(audio), reason: 'the damaged file must not replace the original');
    await source.scan(const {});
    expect(song.readAsBytesSync(), audio);
    expect(work().existsSync(), isFalse);
  });
}
