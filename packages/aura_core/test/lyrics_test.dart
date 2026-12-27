import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

List<int> _u32(int value) => [value >> 24 & 0xFF, value >> 16 & 0xFF, value >> 8 & 0xFF, value & 0xFF];
List<int> _le(int value) => _u32(value).reversed.toList();
List<int> _atom(String type, List<int> content) => [..._u32(content.length + 8), ...latin1.encode(type), ...content];
List<int> _utf16(String text) => [
  0xFF, 0xFE, //
  for (final unit in text.codeUnits) ...[unit & 0xFF, unit >> 8],
];
List<int> _frame(String id, List<int> data) => [...latin1.encode(id), ..._u32(data.length), 0, 0, ...data];
List<int> _mp3(List<int> frames) => [
  ...latin1.encode('ID3'), 3, 0, 0, 0, 0, frames.length >> 7, frames.length & 0x7F, ...frames, 0xFF, 0xFB, //
];
List<int> _flac(List<String> comments) {
  final block = [
    ..._le(0),
    ..._le(comments.length),
    for (final comment in comments) ...[..._le(utf8.encode(comment).length), ...utf8.encode(comment)],
  ];
  return [...latin1.encode('fLaC'), ..._u32(0x84 << 24 | block.length), ...block];
}

List<int> _mp4(String text) => [
  ..._atom('ftyp', latin1.encode('M4A ')),
  ..._atom(
    'moov',
    _atom(
      'udta',
      _atom('meta', [
        0, 0, 0, 0, //
        ..._atom('ilst', _atom('©lyr', _atom('data', [0, 0, 0, 1, 0, 0, 0, 0, ...utf8.encode(text)]))),
      ]),
    ),
  ),
];

/// Milliseconds and text of every line.
List<(int?, String)>? _lines(Lyrics? lyrics) =>
    lyrics == null ? null : [for (final line in lyrics.lines) (line.start?.inMilliseconds, line.text)];

void main() {
  test('LRC: times, repeated lines, offset and word timing', () {
    final lyrics = parseLyrics(
      '[ar:Someone]\r\n[offset:+500]\r\n[00:10.5]One <00:11.00>two\r\n[00:02.25][01:00:125] Refrain\r\n[00:20]\r\nnoise',
    )!;
    expect(lyrics.synced, isTrue);
    expect(_lines(lyrics), [(1750, 'Refrain'), (10000, 'One two'), (19500, ''), (59625, 'Refrain')]);
    expect(lyrics.lineAt(Duration.zero), -1);
    expect(lyrics.lineAt(const Duration(milliseconds: 10000)), 1);
    expect(lyrics.lineAt(const Duration(hours: 1)), 3);
  });

  test('plain text keeps its paragraphs', () {
    final lyrics = parseLyrics('\n\n[ti:Song]\n[Chorus]\nLa\n\nLa [live]\n\n')!;
    expect(lyrics.synced, isFalse);
    expect(_lines(lyrics), [(null, '[Chorus]'), (null, 'La'), (null, ''), (null, 'La [live]')]);
    expect(lyrics.lineAt(const Duration(seconds: 5)), -1);
    expect(parseLyrics(' \n[ti:x]\n'), isNull);
    expect(parseLyrics('[00:01]\n[00:02] '), isNull);
  });

  test('text files are read in common encodings', () {
    expect(decodeText(utf8.encode('Blå 音')), 'Blå 音');
    expect(decodeText(latin1.encode('Blå')), 'Blå');
    expect(decodeText(Uint8List.fromList(_utf16('Blå 音'))), 'Blå 音');
  });

  group('embedded', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('aura_lyrics'));
    tearDown(() => dir.deleteSync(recursive: true));
    Lyrics? read(String extension, List<int> content) =>
        readEmbeddedLyrics(File('${dir.path}/a.$extension')..writeAsBytesSync(content));

    final plainFrame = _frame('USLT', [1, ...latin1.encode('eng'), ..._utf16('note'), 0, 0, ..._utf16('Blå\n音')]);

    test('MP3', () {
      expect(_lines(read('mp3', _mp3(plainFrame))), [(null, 'Blå'), (null, '音')]);
      final latin = _frame('USLT', [0, ...latin1.encode('eng'), 0, ...latin1.encode('Blå')]);
      expect(_lines(read('mp3', _mp3(latin))), [(null, 'Blå')]);
      expect(read('mp3', _mp3(_frame('TIT2', [0, 65]))), isNull);
      expect(read('mp3', const [1, 2]), isNull);
    });

    test('cue sheets are found where lyrics are', () {
      String? cue(String extension, List<int> content) =>
          readEmbeddedCueSheet(File('${dir.path}/c.$extension')..writeAsBytesSync(content));
      expect(cue('flac', _flac(['TITLE=x', 'cuesheet=TITLE "Größe"\nFILE'])), 'TITLE "Größe"\nFILE');
      expect(cue('flac', _flac(['TITLE=x'])), isNull);
      expect(cue('flac', const [1, 2]), isNull);
      expect(cue('mp3', const [1, 2]), isNull);
    });

    test('WAV', () {
      List<int> chunk(String id, List<int> data) => [
        ...latin1.encode(id),
        ...Uint8List(4)..buffer.asByteData().setUint32(0, data.length, Endian.little),
        ...data,
        if (data.length.isOdd) 0,
      ];
      final chunks = [
        ...latin1.encode('WAVE'),
        ...chunk('fmt ', List.filled(16, 0)),
        ...chunk('data', const [0, 0]),
        ...chunk('id3 ', _mp3(plainFrame).sublist(0, 10 + plainFrame.length)), // without sound
      ];
      expect(_lines(read('wav', chunk('RIFF', chunks))), [(null, 'Blå'), (null, '音')]);
    });

    test('MP3: timed lyrics are preferred, by line or by syllable', () {
      List<int> timed(List<(String, int)> pieces) => _frame('SYLT', [
        3, ...latin1.encode('eng'), 2, 1, 0, //
        for (final (text, time) in pieces) ...[...utf8.encode(text), 0, ..._u32(time)],
      ]);
      final lines = timed([('Eins', 1000), ('\nZwei', 2000)]);
      expect(_lines(read('mp3', _mp3([...plainFrame, ...lines]))), [(1000, 'Eins'), (2000, 'Zwei')]);
      final syllables = timed([('La', 1000), ('la', 1500), ('\nEn', 2000), ('de', 2500)]);
      expect(_lines(read('mp3', _mp3(syllables))), [(1000, 'Lala'), (2000, 'Ende')]);
    });

    test('FLAC and MP4', () {
      expect(_lines(read('flac', _flac(['TITLE=x', 'lyrics=Text', 'SYNCEDLYRICS=[00:01]Zeile']))), [(1000, 'Zeile')]);
      expect(_lines(read('m4a', _mp4('Å\nB'))), [(null, 'Å'), (null, 'B')]);
    });

    test('Ogg', () {
      // Made by FFmpeg: 0.01 s of silence as Opus, with a title and lyrics.
      final opus = base64.decode(
        'T2dnUwACAAAAAAAAAAAAAAAAAAAAAAIotXIBE09wdXNIZWFkAQE4AYC7AAAAAABPZ2dTAAAAAAAAAAAAAAAAAAABAAAArrdA5gFc'
        'T3B1c1RhZ3MGAAAAZmZtcGVnAwAAABQAAABlbmNvZGVyPUxhdmMgbGlib3B1cwcAAAB0aXRsZT14HwAAAGx5cmljcz1bMDA6MDFd'
        'WmVpbGUKWzAwOjAyXUJsw6VPZ2dTAAQYAwAAAAAAAAAAAAACAAAA9i0jmwED+P/+',
      );
      expect(_lines(read('opus', opus)), [(1000, 'Zeile'), (2000, 'Blå')]);
      expect(read('ogg', opus.sublist(0, 60)), isNull);
    });

    test('damaged files have no lyrics, or some, but never crash', () {
      final random = Random(1);
      final samples = {
        'mp3': _mp3(plainFrame),
        'flac': _flac(['LYRICS=Text']),
        'm4a': _mp4('Text'),
      };
      for (var round = 0; round < 1500; round++) {
        final extension = samples.keys.elementAt(round % 3);
        final content = [...samples[extension]!];
        for (var i = 0; i <= random.nextInt(4); i++) {
          content[random.nextInt(content.length)] = random.nextInt(256);
        }
        if (random.nextInt(4) == 0) content.length = random.nextInt(content.length);
        read(extension, content);
      }
    });
  });
}
