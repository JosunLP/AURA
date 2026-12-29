@Tags(['native'])
library;

import 'dart:io';
import 'dart:math';

import 'package:aura/library/folder_scanner.dart';
import 'package:aura/network/remote_details.dart';
import 'package:aura/network/remote_folder.dart';
import 'package:aura_core/aura_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Counts what is fetched.
final class _Folder implements RemoteFolder {
  _Folder(this._root);

  final Directory _root;
  int bytes = 0;

  @override
  Stream<List<int>> read(String path, int start, int end) {
    bytes += end - start;
    return File('${_root.path}/$path').openRead(start, end);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Tags are read from files made by FFmpeg. Needs `ffmpeg` (see README).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late Directory temporary;

  setUpAll(() {
    folder = Directory.systemTemp.createTempSync('aura_remote');
    // Noise does not get smaller, so this cover is about as large as they come.
    ffmpeg(folder, ['-f', 'lavfi', '-i', 'nullsrc=s=900x900,geq=random(1)*255:128:128', '-frames:v', '1', 'cover.png']);
  });
  tearDownAll(() => folder.deleteSync(recursive: true));
  setUp(() {
    temporary = Directory.systemTemp.createTempSync('aura_temporary');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => temporary.path,
    );
  });
  tearDown(() => temporary.deleteSync(recursive: true));

  ScannedFile named(String name, int size) => ScannedFile(
    path: 'server:nas/Hörbücher/$name',
    uri: 'http://127.0.0.1:1/x',
    title: name,
    album: 'Ordner',
    sizeBytes: size,
    mimeType: mediaTypeOf(name)!,
  );

  for (final (name, options, cover) in [
    ('mp3', ['-b:a', '320k'], true),
    ('mp3', ['-b:a', '128k', '-write_xing', '0', '-id3v2_version', '3'], true),
    ('flac', <String>[], true),
    // FFmpeg puts the table of contents at the end, unless it is told otherwise.
    ('m4a', ['-b:a', '256k'], true),
    ('m4a', ['-b:a', '256k', '-movflags', '+faststart'], true),
    ('ogg', ['-c:a', 'libvorbis', '-q:a', '9'], false),
    ('opus', ['-b:a', '256k'], false),
    ('wav', <String>[], false),
  ]) {
    test('the tags of $name ${options.join(' ')} are read from parts of the file', () async {
      final file = 'lied${options.length}.$name';
      ffmpeg(folder, [
        ...['-f', 'lavfi', '-i', 'anoisesrc=d=60:c=pink:r=44100', '-ac', '2'],
        if (cover) ...['-i', 'cover.png', '-map', '0', '-map', '1', '-c:v', 'copy', '-disposition:v', 'attached_pic'],
        ...['-metadata', 'title=Größe', '-metadata', 'artist=Vela', '-metadata', 'album=Ozean'],
        ...options,
        file,
      ]);
      final size = File('${folder.path}/$file').lengthSync();
      final remote = _Folder(folder);
      final details = (await readRemoteDetails(remote, file, named(file, size)))!;
      expect((details.file.title, details.file.artist, details.file.album), ('Größe', 'Vela', 'Ozean'));
      expect((details.file.uri, details.file.sizeBytes), ('http://127.0.0.1:1/x', size));
      final image = File('${folder.path}/cover.png');
      if (cover) expect(details.cover, image.readAsBytesSync());
      expect(details.file.durationMs, closeTo(60000, 100));
      final small = _Folder(folder);
      final tags = (await readRemoteDetails(small, file, named(file, size), withCover: false))!;
      expect((tags.file.title, tags.file.artist, tags.file.album), ('Größe', 'Vela', 'Ozean'));
      expect(tags.file.durationMs, closeTo(60000, 100));
      // The cover of these is in the middle of what is needed.
      if (name != 'm4a') expect(small.bytes, lessThan(100 * 1024));
      expect(remote.bytes - (cover ? image.lengthSync() : 0), lessThan(300 * 1024));
      expect(temporary.listSync(), isEmpty);
    });
  }

  test('nothing misleading comes from files that are not what they seem', () async {
    final random = Random(1);
    for (final (i, start) in <List<int>>[
      [],
      'ID3'.codeUnits + [4, 0, 0, 127, 127, 127, 127],
      'fLaC'.codeUnits + [0, 255, 255, 255],
      [0, 0, 0, 8, ...'ftyp'.codeUnits, 0, 0, 0, 0, ...'moov'.codeUnits],
      [0, 0, 0, 8, ...'ftyp'.codeUnits, 0, 0, 0, 1, ...'mdat'.codeUnits, 255, 255, 255, 255, 255, 255, 255, 255],
      'OggS'.codeUnits + List.filled(40, 255),
      'RIFF'.codeUnits + List.filled(40, 255),
      [0xFF, 0xFB, 0x90, 0x00],
    ].indexed) {
      for (final length in [20, 300000]) {
        final bytes = [...start, for (var i = 0; i < length; i++) random.nextInt(256)];
        File('${folder.path}/falsch$i.mp3').writeAsBytesSync(bytes);
        final remote = _Folder(folder);
        final details = await readRemoteDetails(remote, 'falsch$i.mp3', named('falsch$i.mp3', bytes.length));
        expect(details?.file.artist, isNull);
        expect(remote.bytes, lessThanOrEqualTo(2 * bytes.length));
      }
    }
    expect(temporary.listSync(), isEmpty);
  });
}

void ffmpeg(Directory folder, List<String> arguments) {
  final result = Process.runSync('ffmpeg', ['-v', 'error', '-y', ...arguments], workingDirectory: folder.path);
  if (result.exitCode != 0) fail('${result.stderr}');
}
