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

List<int> _chunk(String id, List<int> data, {bool aiff = false}) => [
  ...latin1.encode(id),
  ...aiff ? _u32(data.length) : _le(data.length),
  ...data,
  if (data.length.isOdd) 0,
];

List<int> _wav(List<int> chunks, {List<int> after = const []}) {
  final content = [
    ...latin1.encode('WAVE'),
    ..._chunk('fmt ', List.filled(16, 1)),
    ..._chunk('bext', _private.sublist(1)), // odd, so padded
    ..._chunk('data', _audio),
    ...chunks,
  ];
  return [...latin1.encode('RIFF'), ..._le(content.length), ...content, ...after];
}

List<int> _aiff(List<int> chunks) {
  final content = [
    ...latin1.encode('AIFF'),
    ..._chunk('COMM', List.filled(18, 1), aiff: true),
    ...chunks,
    ..._chunk('SSND', _audio, aiff: true),
  ];
  return [...latin1.encode('FORM'), ..._u32(content.length), ...content];
}

List<int> _id3() {
  final file = _mp3(3, _frame('TIT2', [0, 65], _u32), padding: 20);
  return file.sublist(0, file.length - _audio.length);
}

List<int> _info(Map<String, List<int>> fields) => _chunk('LIST', [
  ...latin1.encode('INFO'),
  for (final MapEntry(:key, :value) in fields.entries) ..._chunk(key, value),
]);

final _crcTable = [for (var i = 0; i < 256; i++) _shifted(i << 24, 8)];

int _shifted(int crc, int bits) =>
    bits == 0 ? crc : _shifted((crc << 1 ^ (crc & 0x80000000 != 0 ? 0x04C11DB7 : 0)) & 0xFFFFFFFF, bits - 1);

int _crc(List<int> data) {
  var crc = 0;
  for (final byte in data) {
    crc = (crc << 8 & 0xFFFFFFFF) ^ _crcTable[crc >> 24 ^ byte];
  }
  return crc;
}

/// A page with whole packets.
List<int> _page(int number, List<List<int>> packets, {int flags = 0, int serial = 77}) {
  final lacing = [
    for (final packet in packets) ...[...List.filled(packet.length ~/ 255, 255), packet.length % 255],
  ];
  List<int> page(int crc) => [
    ...latin1.encode('OggS'), 0, flags, ...List.filled(8, 0), ..._le(serial), ..._le(number), ..._le(crc), //
    lacing.length, ...lacing, for (final packet in packets) ...packet,
  ];
  return page(_crc(page(0)));
}

List<int> _comments(List<String> entries) => [
  ..._le(6), ...latin1.encode('vendor'), ..._le(entries.length), //
  for (final entry in entries) ...[..._le(utf8.encode(entry).length), ...utf8.encode(entry)],
];

final _oggAudio = [for (var i = 0; i < 3; i++) List.filled(700, i + 1)];
final _oggTags = _comments(['title=Old', 'TRACKNUMBER=3/12', 'MYTAG=keep ü']);

List<int> _vorbis({List<int>? tags, int serial = 77}) => [
  ..._page(
    0,
    [
      [1, ...latin1.encode('vorbis'), ...List.filled(23, 9)],
    ],
    flags: 2,
    serial: serial,
  ),
  ..._page(1, [
    [3, ...latin1.encode('vorbis'), ...tags ?? _oggTags, 1],
    [5, ...latin1.encode('vorbis'), ..._private],
  ], serial: serial),
  for (final (i, packet) in _oggAudio.indexed) ..._page(i + 2, [packet], flags: i == 2 ? 4 : 0, serial: serial),
];

List<int> _opus({List<int>? tags}) => [
  ..._page(0, [
    [...latin1.encode('OpusHead'), ...List.filled(11, 1)],
  ], flags: 2),
  ..._page(1, [
    [...latin1.encode('OpusTags'), ...tags ?? _oggTags, 1, 2, 3],
  ]),
  for (final (i, packet) in _oggAudio.indexed) ..._page(i + 2, [packet], flags: i == 2 ? 4 : 0),
];

/// Gives every page a valid checksum, as far as pages can be found.
void _seal(List<int> data) {
  for (var at = 0; at + 27 < data.length && data[at + 26] + at + 27 <= data.length;) {
    final end = data.sublist(at + 27, at + 27 + data[at + 26]).fold(at + 27 + data[at + 26], (sum, v) => sum + v);
    if (end > data.length) return;
    data.setRange(at + 22, at + 26, [0, 0, 0, 0]);
    data.setRange(at + 22, at + 26, _le(_crc(data.sublist(at, end))));
    at = end;
  }
}

/// Packets of a stream whose pages must be numbered without a gap and have valid checksums.
List<List<int>> _packets(Uint8List data) {
  final packets = <List<int>>[];
  var open = <int>[];
  var number = 0;
  for (var at = 0; at < data.length; number++) {
    final count = data[at + 26];
    final lacing = data.sublist(at + 27, at + 27 + count);
    var from = at + 27 + count;
    final end = lacing.fold(from, (sum, value) => sum + value);
    final view = ByteData.sublistView(data, at, end);
    expect(view.getUint32(18, Endian.little), number);
    expect(data[at + 5] & 1, open.isEmpty ? 0 : 1);
    final blank = data.sublist(at, end)..fillRange(22, 26, 0);
    expect(view.getUint32(22, Endian.little), _crc(blank));
    for (final length in lacing) {
      open.addAll(data.sublist(from, from += length));
      if (length < 255) {
        packets.add(open);
        open = [];
      }
    }
    at = end;
  }
  expect(open, isEmpty);
  return packets;
}

bool _contains(List<int> data, List<int> part) => latin1.decode(data).contains(latin1.decode(part));

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('aura_tags'));
  tearDown(() => dir.deleteSync(recursive: true));

  Uint8List edit(String extension, List<int> content, Map<TagKey, String> changes, [CoverChange? cover]) {
    final source = File('${dir.path}/source.$extension')..writeAsBytesSync(content);
    final target = File('${dir.path}/target.$extension');
    if (target.existsSync()) target.deleteSync();
    try {
      copyWithTags(source, target, changes, cover: cover);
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

  for (final (extension, sample, magic, rest, nearlyFull) in [
    ('ogg', _vorbis, [3, ...latin1.encode('vorbis')], [1], 62300),
    ('opus', _opus, latin1.encode('OpusTags'), [1, 2, 3], 62750),
  ]) {
    test('Ogg: only the chosen comments change, on one page or on more: $extension', () {
      final album = 'ü' * 1000;
      final pageCounts = <int>{};
      // The tags grow past what fits on one page (255 * 255 bytes); lengths around that are the ones to get wrong.
      for (final filler in [0, 300, for (var i = 0; i < 300; i++) nearlyFull + i]) {
        final cover = 'COVER=${'x' * filler}';
        final source = sample(tags: _comments(['title=Old', 'TRACKNUMBER=3/12', cover]));
        final result = edit(extension, source, {...changes, TagKey.album: album});
        final before = _packets(Uint8List.fromList(source));
        final expected = [
          before.first,
          [
            ...magic,
            ..._comments(['TITLE=Neu 音', 'TRACKNUMBER=5/12', cover, 'ALBUM=$album']),
            ...rest,
          ],
          ...before.skip(2),
        ];
        final packets = _packets(result);
        expect(const DeepCollectionEquality().equals(packets, expected), isTrue, reason: 'filler $filler');
        pageCounts.add('OggS'.allMatches(latin1.decode(result)).length);
      }
      expect(pageCounts, {5, 6});
    });
  }

  test('Ogg: a second recording in the same file stays as it is', () {
    final second = _vorbis(serial: 5);
    final first = _vorbis(tags: _comments(['title=Old', 'COVER=${'x' * 64000}']));
    final result = edit('ogg', [...first, ...second], {TagKey.album: 'z' * 1000});
    expect(result.sublist(result.length - second.length), second);
    expect(_packets(result.sublist(0, result.length - second.length)), hasLength(6));
  });

  test('WAV: old fields and ID3 agree, and everything else stays', () {
    final old = _info({
      'INAM': latin1.encode('Old'),
      'IART': latin1.encode('Bl\u00e5'), // not UTF-8
      'ISFT': latin1.encode('Keep'),
      'ITRK': latin1.encode('3/12\x00'),
      'ICRD': latin1.encode('2001-05-03'),
    });
    final source = _wav(old, after: [1, 2, 3]);
    final result = edit('wav', source, {...changes, TagKey.discNumber: '2'});
    final file = File('${dir.path}/target.wav');
    expect(readRiffTags(file), {
      TagKey.title: 'Neu 音',
      TagKey.artist: 'Blå',
      TagKey.trackNumber: '5/12',
      TagKey.discNumber: '2',
      TagKey.year: '2001',
    });
    expect(result.sublist(0, 4), latin1.encode('RIFF'));
    expect(ByteData.sublistView(result).getUint32(4, Endian.little), result.length - 8 - 3);
    expect(result.sublist(result.length - 3), [1, 2, 3], reason: 'what follows the last chunk');
    expect(_contains(result, _chunk('INAM', [...utf8.encode('Neu 音'), 0])), isTrue);
    expect(_contains(result, _chunk('ISFT', latin1.encode('Keep'))), isTrue);
    expect(_contains(result, _chunk('ICRD', latin1.encode('2001-05-03'))), isTrue);
    final start = source.indexOf(0x57); // WAVE
    final untouched = _wav(const []).sublist(start);
    expect(result.sublist(start, start + untouched.length), untouched);

    final again = edit('wav', result, {TagKey.title: 'Short', TagKey.artist: ''});
    expect(readRiffTags(file), isNot(contains(TagKey.artist)));
    expect(readRiffTags(file)![TagKey.title], 'Short');
    expect('ID3 '.allMatches(latin1.decode(again)), hasLength(1));
  });

  test('WAV: a file without tags gets some, and gives them back', () {
    final plain = _wav(const []);
    edit('wav', plain, changes);
    expect(readRiffTags(File('${dir.path}/target.wav')), {TagKey.title: 'Neu 音', TagKey.trackNumber: '5'});
    final tagged = File('${dir.path}/target.wav').readAsBytesSync();
    expect(edit('wav', tagged, {TagKey.title: '', TagKey.trackNumber: ''}), plain);
    expect(edit('wav', plain, const {}), plain);
    expect(
      edit(
        'wav',
        _wav(
          _info({
            'ISFT': [65, 0],
          }),
        ),
        const {},
      ),
      _wav(
        _info({
          'ISFT': [65, 0],
        }),
      ),
    );
  });

  test('WAV: a last chunk without padding is completed before something is added', () {
    final complete = _wav(_chunk('note', [1, 2, 3]));
    final bare = complete.sublist(0, complete.length - 1);
    bare.setRange(4, 8, _le(bare.length - 8));
    final uncounted = [...complete]..setRange(4, 8, _le(bare.length - 8));
    final expected = edit('wav', complete, changes);
    expect(edit('wav', bare, changes), expected);
    expect(edit('wav', uncounted, changes), expected);
  });

  test('AIFF: old fields and ID3 agree, and everything else stays', () {
    List<int> chunk(String id, List<int> data) => _chunk(id, data, aiff: true);
    final mark = chunk('MARK', _private);
    final result = edit(
      'aiff',
      _aiff([...chunk('NAME', latin1.encode('Old')), ...chunk('AUTH', latin1.encode('Someone')), ...mark]),
      changes,
    );
    final file = File('${dir.path}/target.aiff');
    expect(readRiffTags(file), {TagKey.title: 'Neu 音', TagKey.artist: 'Someone', TagKey.trackNumber: '5'});
    expect(_contains(result, chunk('NAME', utf8.encode('Neu 音'))), isTrue);
    expect(_contains(result, [...mark, ...chunk('SSND', _audio)]), isTrue);
    expect(ByteData.sublistView(result).getUint32(4), result.length - 8);
    expect(_contains(edit('aiff', result, {TagKey.title: ''}), latin1.encode('NAME')), isFalse);
    expect(readRiffTags(file), {TagKey.artist: 'Someone', TagKey.trackNumber: '5'});
  });

  test('WAV and AIFF: the old size is kept where possible, and other frames stay', () {
    final tag = _mp3(4, _frame('PRIV', _private, _safe), padding: 501);
    final id3 = tag.sublist(0, tag.length - _audio.length);
    final wav = _wav(_chunk('id3 ', id3));
    final aiff = _aiff(_chunk('ID3 ', id3, aiff: true));
    for (final (extension, source) in [('wav', wav), ('aif', aiff)]) {
      final result = edit(extension, source, changes);
      expect(result, hasLength(source.length));
      expect(_contains(result, _private), isTrue);
    }
  });

  test('covers: the front is replaced, other pictures stay unless all are removed', () {
    final cover = Cover.tryParse(Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3, ...List.filled(90000, 7)]))!;
    List<int> id3(int type, String content) =>
        _frame('APIC', [0, ...latin1.encode('image/png'), 0, type, 0, ...latin1.encode(content)], _u32);
    List<int> block(int type, String content) => [
      ..._u32(type), ..._u32(9), ...latin1.encode('image/png'), ...List.filled(20, 0), //
      ..._u32(content.length), ...latin1.encode(content),
    ];
    List<int> flac(List<List<int>> pictures) => [
      ...latin1.encode('fLaC'), ..._u32(34), ...List.filled(34, 1), //
      for (final (i, picture) in pictures.indexed) ...[
        ..._u32((i == pictures.length - 1 ? 0x86 : 6) << 24 | picture.length), ...picture, //
      ],
      ..._audio,
    ];
    String ogg(int type, String content) => 'metadata_block_picture=${base64.encode(block(type, content))}';
    final samples = {
      'mp3': _mp3(3, [...id3(4, 'BACK'), ...id3(3, 'FRONT'), ...id3(0, 'OTHER')]),
      'flac': flac([block(4, 'BACK'), block(3, 'FRONT'), block(0, 'OTHER')]),
      'opus': _opus(tags: _comments([ogg(4, 'BACK'), ogg(3, 'FRONT'), ogg(0, 'OTHER'), 'COVERART=OLD', 'KEEP=me'])),
    };
    for (final MapEntry(key: extension, value: sample) in samples.entries) {
      /// Everything as plain text, with the pictures of Ogg decoded.
      String text(Uint8List file) {
        if (extension != 'opus') return latin1.decode(file);
        final comments = latin1.decode(_packets(file)[1]);
        return comments.replaceAllMapped(RegExp('metadata_block_picture=([A-Za-z0-9+/]+=*)', caseSensitive: false), (
          match,
        ) {
          // The length of the next entry may look like one more character.
          final code = match[1]!;
          return latin1.decode(base64.decode(code.substring(0, code.length - code.length % 4)));
        });
      }

      final replaced = edit(extension, sample, const {}, CoverChange(cover));
      final content = text(replaced);
      expect(content.indexOf(latin1.decode(cover.bytes)), inInclusiveRange(0, content.indexOf('BACK')));
      expect(content, isNot(anyOf(contains('FRONT'), contains('OTHER'), contains('OLD'))), reason: extension);
      final removed = edit(extension, replaced, const {}, const CoverChange(null));
      expect(text(removed), isNot(anyOf(contains('BACK'), contains('image/'))), reason: extension);
      expect(removed.length, lessThan(sample.length + 5000), reason: '$extension: the space is given back');
      if (extension == 'opus') expect(text(removed), contains('KEEP=me'));
    }
    final mp4 = edit('m4a', _mp4(), const {}, CoverChange(cover));
    expect(_contains(mp4, cover.bytes), isTrue);
    expect(_contains(mp4, _private), isTrue);
    expect(_contains(edit('m4a', mp4, const {}, const CoverChange(null)), latin1.encode('covr')), isFalse);
  });

  test('covers: only JPEG and PNG of a reasonable size', () {
    Uint8List bytes(List<int> start, [int length = 100]) => Uint8List(length)..setAll(0, start);
    expect(Cover.tryParse(bytes([0xFF, 0xD8, 0xFF]))!.mimeType, 'image/jpeg');
    expect(Cover.tryParse(bytes([0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10]))!.mimeType, 'image/png');
    expect(Cover.tryParse(bytes(latin1.encode('GIF89a'))), isNull);
    expect(Cover.tryParse(bytes([0xFF, 0xD8, 0xFF], Cover.maxBytes + 1)), isNull);
    expect(Cover.tryParse(Uint8List(0)), isNull);
  });

  test('what cannot be edited safely is refused', () {
    expect(canEditTags('a/b.aac'), isFalse);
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
      'ogg': [
        <int>[],
        _flac(),
        _vorbis().sublist(0, 200),
        [..._vorbis()]..[150] ^= 1, // checksum
        [..._vorbis(serial: 1).sublist(0, 58), ..._vorbis()], // two streams side by side
        // Damaged sound, noticed only when it has to be renumbered.
        [
          ..._vorbis(tags: _comments(['COVER=${'x' * 64470}'])),
        ]..[66000] ^= 1,
        _vorbis(tags: _comments(['COVER=${'x' * 64470}'])).sublist(0, 66000), // cut off
      ],
      'wav': [
        <int>[],
        _aiff(const []).sublist(0, 40),
        _wav(const []).sublist(0, 400), // cut off
        [..._wav(const [])]..setRange(4, 8, _le(0xFFFFFFFF)), // recording was interrupted
        [..._wav(const [])]..setRange(0, 4, latin1.encode('RF64')),
        _wav(_chunk('data', _audio)),
        _wav([..._chunk('ID3 ', _id3()), ..._chunk('id3 ', _id3())]),
        _wav(_chunk('ID3 ', [..._id3(), 1])),
        _wav(_chunk('LIST', [...latin1.encode('INFOINAM'), ..._le(50), 65])),
      ],
      'aiff': [_aiff(_chunk('COMM', const [], aiff: true)), _aiff(const []).sublist(0, 300)],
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
      'ogg': [_vorbis()],
      'opus': [_opus()],
      'wav': [
        _wav(_info({'INAM': latin1.encode('Old'), 'ITRK': latin1.encode('3/12')})),
        _wav(_chunk('ID3 ', _id3())),
      ],
      'aiff': [
        _aiff([..._chunk('NAME', latin1.encode('Old'), aiff: true), ..._chunk('ID3 ', _id3(), aiff: true)]),
      ],
    };
    final smallCover = Cover.tryParse(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0]));
    var refused = 0;
    for (var round = 0; round < 3500; round++) {
      final extension = samples.keys.elementAt(round % 7);
      final sample = samples[extension]!;
      final content = [...sample[random.nextInt(sample.length)]];
      for (var i = 0; i <= random.nextInt(4); i++) {
        content[random.nextInt(min(content.length, 500))] = random.nextInt(256);
      }
      if (random.nextInt(4) == 0) content.length = random.nextInt(content.length);
      // With a valid checksum the damage gets past the first line of defence.
      if ((extension == 'ogg' || extension == 'opus') && round.isEven) _seal(content);
      final cover = round % 9 < 5 ? null : CoverChange(round % 9 == 5 ? null : smallCover);
      try {
        edit(extension, content, changes, cover);
      } on UneditableFileException {
        refused++;
      }
      final file = File('${dir.path}/source.$extension');
      readRiffTags(file);
      readEmbeddedLyrics(file);
    }
    expect(refused, inInclusiveRange(200, 2500));
  });
}
