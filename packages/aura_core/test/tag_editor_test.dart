import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:aura_core/aura_core.dart';
import 'package:collection/collection.dart';
import 'package:test/test.dart';

List<int> _u32(int value) => [value >> 24 & 0xFF, value >> 16 & 0xFF, value >> 8 & 0xFF, value & 0xFF];
List<int> _safe(int value) => [value >> 21 & 0x7F, value >> 14 & 0x7F, value >> 7 & 0x7F, value & 0x7F];
List<int> _le(int value) => _u32(value).reversed.toList();
List<int> _atom(String type, List<int> content) => [..._u32(content.length + 8), ...latin1.encode(type), ...content];

final _audio = [0xFF, 0xFB, 0x90, 0x44, for (var i = 0; i < 400; i++) i * 7 & 0xFF];

List<int> _frame(String id, List<int> data, List<int> Function(int) size, [int flags = 0]) => [
  ...latin1.encode(id),
  ...size(data.length),
  0,
  flags,
  ...data,
];

List<int> _mp3(int version, List<int> frames, {int flags = 0, int padding = 0}) => [
  ...latin1.encode('ID3'),
  version,
  0,
  flags,
  ..._safe(frames.length + padding),
  ...frames,
  ...List.filled(padding, 0),
  ..._audio,
];

final _private = List.generate(300, (i) => i * 31 & 0xFF);

List<int> _flac() {
  List<int> text(String value) => [..._le(utf8.encode(value).length), ...utf8.encode(value)];
  final comments = [
    ...text('vendor'),
    ..._le(5),
    for (final entry in ['title=Old', 'ARTIST=A', 'ARTIST=B', 'TRACKNUMBER=3/12', 'MYTAG=keep ü']) ...text(entry),
  ];
  return [
    ...latin1.encode('fLaC'),
    ..._u32(34), ...List.filled(34, 1), //
    ..._u32(4 << 24 | comments.length), ...comments,
    ..._u32(0x82 << 24 | _private.length), ..._private,
    ..._audio,
  ];
}

/// The offset table points to the audio, wherever that ends up.
List<int> _mp4({bool headerFirst = true, bool tagged = true}) {
  final ftyp = _atom('ftyp', latin1.encode('M4A isom'));
  List<int> data(int type, List<int> value) => _atom('data', [..._u32(type), 0, 0, 0, 0, ...value]);
  List<int> moov(int offset) => _atom('moov', [
    ..._atom('mvhd', List.filled(100, 2)),
    ..._atom(
      'trak',
      _atom(
        'mdia',
        _atom('minf', _atom('stbl', _atom('stco', [0, 0, 0, 0, ..._u32(2), ..._u32(offset), ..._u32(offset + 100)]))),
      ),
    ),
    if (tagged)
      ..._atom(
        'udta',
        _atom('meta', [
          0, 0, 0, 0, //
          ..._atom('hdlr', List.filled(25, 0)),
          ..._atom('ilst', [
            ..._atom('©nam', data(1, utf8.encode('Old'))),
            ..._atom('trkn', data(0, [0, 0, 0, 3, 0, 12, 0, 0])),
            ..._atom('----', _private),
          ]),
        ]),
      ),
  ]);
  final media = _atom('mdat', _audio);
  return headerFirst
      ? [...ftyp, ...moov(ftyp.length + moov(0).length + 8), ...media]
      : [...ftyp, ...media, ...moov(ftyp.length + 8)];
}

bool _contains(List<int> data, List<int> part) => latin1.decode(data).contains(latin1.decode(part));

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('aura_tags'));
  tearDown(() => dir.deleteSync(recursive: true));

  Uint8List edit(String extension, List<int> content, Map<TagKey, String> changes) {
    final source = File('${dir.path}/source.$extension')..writeAsBytesSync(content);
    final target = File('${dir.path}/target.$extension');
    if (target.existsSync()) target.deleteSync();
    try {
      copyWithTags(source, target, changes);
    } finally {
      expect(const ListEquality<int>().equals(source.readAsBytesSync(), content), isTrue, reason: 'source untouched');
    }
    return target.readAsBytesSync();
  }

  const changes = {TagKey.title: 'Neu 音', TagKey.trackNumber: '5'};

  test('ID3: other frames and the audio stay byte for byte', () {
    for (final (version, size) in [(3, _u32), (4, _safe), (4, _u32)]) {
      final keep = _frame('PRIV', _private, size);
      final result = edit(
        'mp3',
        _mp3(version, [
          ..._frame('TIT2', [0, ...latin1.encode('Old')], size),
          ...keep,
          ..._frame('TRCK', [0, ...latin1.encode('3/12')], size),
        ]),
        changes,
      );
      final reason = 'version $version';
      expect(result[3], version, reason: reason);
      expect(_contains(result, _private), isTrue, reason: reason);
      expect(_contains(result, latin1.encode('5/12')), isTrue, reason: reason);
      expect(_contains(result, latin1.encode('Old')), isFalse, reason: reason);
      expect(result.sublist(result.length - _audio.length), _audio, reason: reason);
    }
  });

  test('ID3: existing space is reused, and unsynchronised tags are understood', () {
    final padded = _mp3(3, _frame('TIT2', [0, 65], _u32), padding: 500);
    expect(edit('mp3', padded, changes), hasLength(padded.length));

    // Every 0xFF is followed by an inserted zero.
    final stuffed = _frame('PRIV', [0xFF, 0x00, 0xE0, 7], (_) => _u32(3));
    final plain = edit('mp3', _mp3(3, stuffed, flags: 0x80), changes);
    expect(_contains(plain, [...latin1.encode('PRIV'), ..._u32(3), 0, 0, 0xFF, 0xE0, 7]), isTrue);
    final perFrame = edit('mp3', _mp3(4, _frame('PRIV', [0xFF, 0x00, 0xE0, 7], _safe), flags: 0x80), changes);
    expect(_contains(perFrame, [...latin1.encode('PRIV'), ..._safe(4), 0, 2, 0xFF, 0, 0xE0, 7]), isTrue);
  });

  test('ID3: a file without tags gets some, and the old tag at the end follows', () {
    final v1 = [...latin1.encode('TAG'), ...List.filled(124, 0), 17];
    final result = edit('mp3', [..._audio, ...v1], {TagKey.title: 'Blå', TagKey.year: '1999'});
    expect(latin1.decode(result.sublist(0, 3)), 'ID3');
    final end = result.sublist(result.length - 128);
    expect(latin1.decode(end.sublist(3, 6)), 'Blå');
    expect(latin1.decode(end.sublist(93, 97)), '1999');
    expect(end.last, 17, reason: 'the genre was not changed');
  });

  test('FLAC: only the chosen comments change', () {
    final result = edit('flac', _flac(), {...changes, TagKey.artist: ''});
    expect(_contains(result, utf8.encode('TITLE=Neu 音')), isTrue);
    expect(_contains(result, utf8.encode('TRACKNUMBER=5/12')), isTrue);
    expect(_contains(result, utf8.encode('MYTAG=keep ü')), isTrue);
    expect(_contains(result, latin1.encode('ARTIST=')), isFalse);
    expect(_contains(result, _private), isTrue);
    expect(result.sublist(result.length - _audio.length), _audio);
  });

  test('MP4: the audio is still found after the header has grown', () {
    for (final headerFirst in [true, false]) {
      for (final tagged in [true, false]) {
        final result = edit('m4b', _mp4(headerFirst: headerFirst, tagged: tagged), {
          ...changes,
          TagKey.album: 'x' * 900,
        });
        final reason = 'header first: $headerFirst, tagged: $tagged';
        final table = latin1.decode(result).indexOf('stco') + 12;
        final offset = ByteData.sublistView(result).getUint32(table);
        expect(result.sublist(offset, offset + _audio.length), _audio, reason: reason);
        expect(ByteData.sublistView(result).getUint32(table + 4), offset + 100, reason: reason);
        expect(_contains(result, utf8.encode('Neu 音')), isTrue, reason: reason);
        expect(_contains(result, [0, 0, 0, 5, 0, if (tagged) 12 else 0, 0, 0]), isTrue, reason: reason);
        expect(_contains(result, _private), tagged, reason: reason);
      }
    }
  });

  test('what cannot be edited safely is refused', () {
    expect(canEditTags('a/b.OGG'), isFalse);
    expect(canEditTags('a/b.Mp3'), isTrue);
    final fragmented = [..._mp4(), ..._atom('moof', [])];
    final cases = {
      'mp3': [
        <int>[],
        [1, 2, 3, 4],
        _mp3(2, const []),
        _mp3(3, [
          ..._frame('TIT2', [0, 65], _u32),
          1,
          2,
          3,
          4,
          5,
          6,
          7,
          8,
          9,
          10,
          11,
        ]),
      ],
      'flac': [latin1.encode('OggS1234'), _flac().sublist(0, 60)],
      'm4a': [_mp4().sublist(0, 200), fragmented, _mp3(3, const [])],
    };
    for (final MapEntry(key: extension, value: contents) in cases.entries) {
      for (final (i, content) in contents.indexed) {
        expect(
          () => edit(extension, content, changes),
          throwsA(isA<UneditableFileException>()),
          reason: '$extension $i',
        );
      }
    }
  });

  test('damaged files are refused or edited, but never crash the editor', () {
    final random = Random(1);
    final samples = {
      'mp3': [
        _mp3(3, _frame('TIT2', [0, 65], _u32), padding: 20),
        _mp3(4, _frame('PRIV', _private, _safe)),
      ],
      'flac': [_flac()],
      'm4a': [_mp4(), _mp4(headerFirst: false)],
    };
    var refused = 0;
    for (var round = 0; round < 1500; round++) {
      final extension = samples.keys.elementAt(round % 3);
      final sample = samples[extension]!;
      final content = [...sample[random.nextInt(sample.length)]];
      for (var i = 0; i <= random.nextInt(4); i++) {
        content[random.nextInt(min(content.length, 500))] = random.nextInt(256);
      }
      if (random.nextInt(4) == 0) content.length = random.nextInt(content.length);
      try {
        edit(extension, content, changes);
      } on UneditableFileException {
        refused++;
      }
    }
    expect(refused, inInclusiveRange(100, 1400));
  });
}
