import 'dart:async';
import 'dart:io';

import 'package:aura/library/media_source.dart';
import 'package:aura/library/opened_files.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('app.aura/opened');
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('aura_opened'));
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    root.deleteSync(recursive: true);
  });

  test('files opened on iOS are recognised if they belong to the library, and playable where they are', () async {
    // The library is reached through a link, like /var on iOS.
    final music = Directory('${root.path}/music')..createSync();
    final library = Link('${root.path}/link')..createSync(music.path);
    File('${music.path}/A/Eins.mp3')
      ..createSync(recursive: true)
      ..writeAsStringSync('broken');
    final foreign = File('${root.path}/tmp/Zwei ä.flac')
      ..createSync(recursive: true)
      ..writeAsStringSync('broken');

    String? waiting = '${music.path}/A/Eins.mp3';
    messenger.setMockMethodCallHandler(channel, (call) async {
      final path = waiting;
      waiting = null;
      return path == null ? null : {'path': path};
    });
    final files = StreamIterator(iosOpenedFiles(Directory(library.path)));
    expect(await files.moveNext(), isTrue);
    expect(files.current.libraryPath, 'A/Eins.mp3');

    Future<void> arrive(String path) {
      waiting = path;
      return messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('arrived')),
        null,
      );
    }

    Future<void> open(String path) async {
      await arrive(path);
      expect(await files.moveNext(), isTrue);
    }

    final source = FolderSource(Directory(library.path), canImport: true);
    await open(foreign.path);
    expect(files.current.libraryPath, isNull);
    expect(files.current.file.title, 'Zwei ä');
    expect(files.current.file.mimeType, 'audio/flac');
    expect(source.playableUri(files.current.file), foreign.path);

    await open('${root.path}/gone.mp3');
    expect(files.current.file.title, 'gone', reason: 'the player reports what cannot be played');

    // The first call has fetched its file before the second one is made, but has not described it yet.
    final first = arrive(foreign.path);
    await pumpEventQueue(times: 1);
    await Future.wait([first, arrive('${root.path}/newer.mp3')]);
    expect(await files.moveNext(), isTrue);
    expect(files.current.file.title, 'newer');
    await files.cancel();
  });
}
