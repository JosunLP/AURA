@Tags(['native'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aura/library/folder_scanner.dart';
import 'package:aura_core/aura_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// Edits real files and lets FFmpeg judge the result. Needs `ffmpeg` (see README).
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('aura_tags'));
  tearDown(() => dir.deleteSync(recursive: true));

  String run(String program, List<String> arguments) {
    final result = Process.runSync(program, ['-v', 'error', ...arguments], stdoutEncoding: utf8);
    expect((result.exitCode, result.stderr), (0, ''), reason: '$program $arguments');
    return result.stdout as String;
  }

  /// Audio as stored and as decoded, chapters and tags.
  (List<String>, Map<String, Object?>) inspect(File file) {
    String hash(List<String> options) => run('ffmpeg', ['-i', file.path, '-map', '0:a', ...options, '-f', 'md5', '-']);
    final description =
        jsonDecode(run('ffprobe', ['-show_format', '-show_streams', '-of', 'json', file.path])) as Map<String, Object?>;
    // Ogg has them in the stream, the others in the container.
    final tags = {
      for (final part in [description['format'], ...description['streams']! as List<Object?>])
        ...?(part! as Map<String, Object?>)['tags'] as Map<String, Object?>?,
    };
    return (
      [
        hash(const []),
        hash(const ['-c', 'copy']),
        run('ffprobe', ['-show_chapters', '-of', 'csv', file.path]),
      ],
      {for (final MapEntry(:key, :value) in tags.entries) key.toLowerCase(): value},
    );
  }

  for (final (name, options) in [
    ('a.mp3', <String>[]),
    ('a.flac', <String>[]),
    ('a.m4a', <String>[]),
    ('v.ogg', ['-c:a', 'libvorbis']),
    ('o.opus', ['-c:a', 'libopus']),
    ('w.wav', <String>[]),
    ('w.aiff', ['-write_id3v2', '1']),
  ]) {
    test('covers are found by FFmpeg and by AURA, and the sound survives: $name', () {
      File image(String name, String color) {
        final file = File('${dir.path}/$name');
        run('ffmpeg', ['-f', 'lavfi', '-i', 'color=$color:s=300x300:d=1', '-frames:v', '1', file.path]);
        return file;
      }

      final source = File('${dir.path}/$name');
      run('ffmpeg', ['-f', 'lavfi', '-i', 'sine=f=440:d=2', '-metadata', 'title=Old', ...options, source.path]);
      var current = source;
      for (final (i, cover) in [image('1.jpg', 'red'), image('2.png', 'blue')].indexed) {
        final bytes = cover.readAsBytesSync();
        final target = File('${dir.path}/$i$name');
        copyWithTags(current, target, const {}, cover: CoverChange(Cover.tryParse(bytes)));
        final extracted = File('${dir.path}/$i.out')..createSync();
        run('ffmpeg', [
          '-y',
          '-i',
          target.path,
          '-map',
          '0:v',
          '-c',
          'copy',
          '-f',
          'image2',
          '-update',
          '1',
          extracted.path,
        ]);
        expect(extracted.readAsBytesSync(), bytes);
        expect(readArtwork(target), bytes);
        expect(inspect(target).$1, inspect(source).$1);
        expect(inspect(target).$2['title'], 'Old');
        current = target;
      }
      final without = File('${dir.path}/without_$name');
      copyWithTags(current, without, const {}, cover: const CoverChange(null));
      expect(readArtwork(without), isNull);
      expect(inspect(without), isNotNull);
      expect(inspect(without).$1, inspect(source).$1);
    });
  }

  /// The last page tells how many there are.
  int pagesOf(File file) {
    final data = file.readAsBytesSync();
    final last = latin1.decode(data).lastIndexOf('OggS');
    return ByteData.sublistView(data).getUint32(last + 18, Endian.little);
  }

  for (final (name, codec) in [('v.ogg', 'libvorbis'), ('o.opus', 'libopus')]) {
    test('the sound survives when the tags need more or fewer pages: $name', () {
      final source = File('${dir.path}/$name');
      // Just under one page; covers are stored as text like this.
      run('ffmpeg', [
        '-f', 'lavfi', '-i', 'sine=f=440:d=5', '-c:a', codec, //
        '-metadata', 'title=Old', '-metadata', 'cover=${'x' * 60500}', source.path,
      ]);
      final longer = File('${dir.path}/longer_$name');
      const added = {
        TagKey.artist: 'artist',
        TagKey.album: 'album',
        TagKey.albumArtist: 'album_artist',
        TagKey.genre: 'genre',
        TagKey.year: 'date',
      };
      copyWithTags(source, longer, {for (final key in added.keys) key: 'z' * 1000});
      final shorter = File('${dir.path}/shorter_$name');
      copyWithTags(longer, shorter, {for (final key in added.keys) key: ''});
      expect(pagesOf(longer), pagesOf(shorter) + 1);
      final (content, tags) = inspect(source);
      for (final (file, expected) in [
        (longer, {...tags, for (final name in added.values) name: 'z' * 1000}),
        (shorter, tags),
      ]) {
        final (newContent, newTags) = inspect(file);
        expect(newContent, content);
        expect(newTags, expected);
      }
    });
  }

  for (final (name, options) in [
    ('v3.mp3', ['-id3v2_version', '3', '-write_id3v1', '1']),
    ('v4.mp3', ['-id3v2_version', '4']),
    ('a.flac', <String>[]),
    ('v.ogg', ['-c:a', 'libvorbis']),
    ('o.opus', ['-c:a', 'libopus']),
    ('end.m4a', <String>[]),
    ('start.m4b', ['-movflags', '+faststart']),
    ('info.wav', <String>[]),
    ('id3.aiff', ['-write_id3v2', '1']),
  ]) {
    test('changes nothing but the chosen tags: $name', () {
      final meta = File('${dir.path}/meta.txt')
        ..writeAsStringSync(
          ';FFMETADATA1\ntitle=Old\nartist=Someone\nalbum=Album\ncomposer=Comp\ncomment=Note ü\ntrack=3/12\ndate=2001\n'
          '[CHAPTER]\nTIMEBASE=1/1000\nSTART=0\nEND=1000\ntitle=One\n'
          '[CHAPTER]\nTIMEBASE=1/1000\nSTART=1000\nEND=2000\ntitle=Two\n',
        );
      final source = File('${dir.path}/$name');
      run('ffmpeg', [
        '-f', 'lavfi', '-i', 'sine=f=440:d=2', '-i', meta.path, '-map_metadata', '1', ...options, source.path, //
      ]);
      final target = File('${dir.path}/new_$name');
      copyWithTags(source, target, {TagKey.title: 'Neu ü 音', TagKey.album: 'L' * 900, TagKey.trackNumber: '5'});
      final (content, tags) = inspect(source);
      final (newContent, newTags) = inspect(target);
      expect(newContent, content);
      expect(newTags, {
        ...tags,
        'title': 'Neu ü 音',
        'album': 'L' * 900,
        'track': '${tags['track']}'.replaceFirst('3', '5'),
      });
      final scanned = scanFolder(dir, const {}).firstWhere((file) => file.path == 'new_$name');
      expect((scanned.title, scanned.artist, scanned.trackNumber), ('Neu ü 音', 'Someone', 5));
    });
  }
}
