import 'dart:io';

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

  setUp(() {
    dir = Directory.systemTemp.createTempSync('aura_store');
    song = File('${dir.path}/song.mp3')..writeAsBytesSync(audio);
    entry = ScannedFile(path: song.path, uri: song.path, title: 'song');
    failures = 0;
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
            return <Object?>[];
        }
        return null;
      });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Directory work() => Directory('${dir.path}/tag_edit');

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
