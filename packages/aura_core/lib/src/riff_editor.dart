part of 'tag_editor.dart';

// ---- WAV and AIFF: a list of chunks, one of which may hold an ID3 tag

/// [start] and [end] enclose the content; [next] is where the following chunk begins, after a byte of padding.
typedef _Chunk = ({String id, int start, int end, int next});

typedef _Riff = ({bool aiff, List<_Chunk> chunks, int end});

/// What was used before ID3. It is kept in step where it exists, as players differ in what they look at.
const _infoNames = {
  TagKey.title: ['INAM'],
  TagKey.artist: ['IART'],
  TagKey.album: ['IPRD'],
  TagKey.genre: ['IGNR'],
  TagKey.year: ['ICRD'],
  TagKey.trackNumber: ['ITRK', 'IPRT'],
};
const _aiffNames = {TagKey.title: 'NAME', TagKey.artist: 'AUTH'};

_Riff _readRiff(_Reader file) {
  if (file.length < 12) throw const UneditableFileException('not WAV or AIFF');
  final head = file.read(0, 12);
  final aiff = switch ((_ascii(head, 0, 4), _ascii(head, 8, 12))) {
    ('RIFF', 'WAVE') => false,
    ('FORM', 'AIFF' || 'AIFC') => true,
    _ => throw const UneditableFileException('not WAV or AIFF'),
  };
  int sizeAt(Uint8List data) => ByteData.sublistView(data).getUint32(4, aiff ? Endian.big : Endian.little);

  var end = 8 + sizeAt(head);
  // Recorders that were interrupted leave sizes that cannot be trusted.
  if (end > file.length) throw const UneditableFileException('damaged size');
  final chunks = <_Chunk>[];
  for (var at = 12; at < end; at = chunks.last.next) {
    final header = file.read(at, 8);
    final id = _ascii(header, 0, 4);
    final contentEnd = at + 8 + sizeAt(header);
    if (!RegExp(r'^[\x20-\x7E]{4}$').hasMatch(id) || contentEnd > end) {
      throw const UneditableFileException('damaged chunk');
    }
    // Some programs do not count the padding of the last chunk.
    if (contentEnd.isOdd && contentEnd == end && end + 1 == file.length) end++;
    chunks.add((id: id, start: at + 8, end: contentEnd, next: min(contentEnd + (contentEnd.isOdd ? 1 : 0), end)));
  }
  for (final id in aiff ? const ['COMM', 'SSND'] : const ['fmt ', 'data']) {
    if (chunks.where((chunk) => chunk.id == id).length != 1) throw UneditableFileException('no single $id chunk');
  }
  if (chunks.where(_isId3).length > 1) throw const UneditableFileException('several ID3 tags');
  return (aiff: aiff, chunks: chunks, end: end);
}

bool _isId3(_Chunk chunk) => chunk.id.toUpperCase() == 'ID3 ';

bool _isInfo(_Reader file, _Chunk chunk) =>
    chunk.id == 'LIST' && chunk.end - chunk.start >= 4 && _ascii(file.read(chunk.start, 4), 0, 4) == 'INFO';

Uint8List _content(_Reader file, _Chunk chunk) => file.read(chunk.start, chunk.end - chunk.start);

({int version, List<_Frame> frames}) _riffFrames(_Reader file, _Chunk chunk) {
  final data = _content(file, chunk);
  final tag = data.length < 10 ? null : _readId3(data);
  if (tag == null || data.skip(tag.end).any((byte) => byte != 0)) {
    throw const UneditableFileException('damaged ID3 tag');
  }
  return (version: tag.version, frames: tag.frames);
}

List<_Part> _editRiff(_Reader file, Map<TagKey, String> changes, CoverChange? cover) {
  final (:aiff, :chunks, :end) = _readRiff(file);
  final old = chunks.where(_isId3).firstOrNull;
  var version = 3;
  final frames = <_Frame>[];
  if (old == null) {
    // Many players ignore the old fields as soon as there is an ID3 tag, so it has to repeat them.
    _changeId3Text(frames, version, _oldRiffTags(file, chunks, aiff: aiff));
  } else {
    final tag = _riffFrames(file, old);
    version = tag.version;
    frames.addAll(tag.frames);
  }
  _changeId3Text(frames, version, changes);
  if (cover != null) _changeId3Cover(frames, version, cover);

  final parts = <_Part>[];
  var size = 4;
  void add(String id, Uint8List data) {
    final length = Uint8List(4)..buffer.asByteData().setUint32(0, data.length, aiff ? Endian.big : Endian.little);
    final bytes = _joined([
      latin1.encode(id),
      length,
      data,
      if (data.length.isOdd) const [0],
    ]);
    parts.add(_Bytes(bytes));
    size += bytes.length;
  }

  void addId3() {
    if (frames.isEmpty) return;
    add(old?.id ?? 'ID3 ', _writeId3(frames, version, old == null ? 0 : old.end - old.start, cover));
  }

  final replaced = <String>{};
  for (final chunk in chunks) {
    final key = aiff ? _aiffNames.entries.where((entry) => entry.value == chunk.id).firstOrNull?.key : null;
    if (chunk == old) {
      addId3();
    } else if (key != null && changes.containsKey(key)) {
      if (replaced.add(chunk.id) && changes[key]!.isNotEmpty) add(chunk.id, utf8.encode(changes[key]!));
    } else if (!aiff && _isInfo(file, chunk)) {
      add(chunk.id, _editInfo(_content(file, chunk), changes));
    } else {
      parts.add(_Copy(chunk.start - 8, chunk.next));
      size += chunk.next - chunk.start + 8;
      if (size.isOdd) {
        parts.add(_Bytes(Uint8List(1)));
        size++;
      }
    }
  }
  if (old == null) addId3();
  if (size > 0xFFFFFFFF) throw const UneditableFileException('file too large');

  final head = file.read(0, 12)..buffer.asByteData().setUint32(4, size, aiff ? Endian.big : Endian.little);
  return [_Bytes(head), ...parts, _Copy(end, file.length)];
}

/// [data] begins with the word INFO.
List<({String id, Uint8List value})> _readInfo(Uint8List data) {
  final fields = <({String id, Uint8List value})>[];
  for (var at = 4; at < data.length;) {
    if (at + 8 > data.length) {
      if (data.skip(at).any((byte) => byte != 0)) throw const UneditableFileException('damaged INFO');
      break;
    }
    final end = at + 8 + ByteData.sublistView(data).getUint32(at + 4, Endian.little);
    fields.add((id: _ascii(data, at, at + 4), value: Uint8List.sublistView(data, at + 8, end)));
    at = end + (end.isOdd ? 1 : 0);
  }
  return fields;
}

Uint8List _editInfo(Uint8List data, Map<TagKey, String> changes) {
  final fields = _readInfo(data);
  for (final MapEntry(:key, :value) in changes.entries) {
    final names = _infoNames[key] ?? const [];
    final at = fields.indexWhere((field) => names.contains(field.id));
    if (at < 0) continue;
    final (:id, value: previous) = fields[at];
    final text = key == TagKey.trackNumber ? _withTotal(value, _plainText(previous)) : value;
    fields.removeWhere((field) => names.contains(field.id));
    if (text.isNotEmpty) fields.insert(at, (id: id, value: Uint8List.fromList([...utf8.encode(text), 0])));
  }
  return _joined([
    latin1.encode('INFO'),
    for (final (:id, :value) in fields) ...[
      latin1.encode(id),
      Uint8List(4)..buffer.asByteData().setUint32(0, value.length, Endian.little),
      value,
      if (value.length.isOdd) const [0],
    ],
  ]);
}

/// There never was a rule for the encoding.
String _plainText(Uint8List data) {
  final zero = data.indexOf(0);
  final text = zero < 0 ? data : Uint8List.sublistView(data, 0, zero);
  try {
    return _clean(utf8.decode(text));
  } on FormatException {
    return _clean(latin1.decode(text));
  }
}

String _yearOf(String date) => RegExp(r'\d{4}').firstMatch(date)?.group(0) ?? '';

Map<TagKey, String> _oldRiffTags(_Reader file, List<_Chunk> chunks, {required bool aiff}) {
  final fields = [
    for (final chunk in chunks)
      if (aiff && _aiffNames.containsValue(chunk.id))
        (id: chunk.id, value: _content(file, chunk))
      else if (!aiff && _isInfo(file, chunk))
        ..._readInfo(_content(file, chunk)),
  ];
  final names = aiff
      ? {
          for (final MapEntry(:key, :value) in _aiffNames.entries) key: [value],
        }
      : _infoNames;
  final tags = {
    for (final MapEntry(:key, :value) in names.entries)
      key: _plainText(fields.where((field) => value.contains(field.id)).firstOrNull?.value ?? Uint8List(0)),
  };
  if (tags[TagKey.year] case final date?) tags[TagKey.year] = _yearOf(date);
  return tags..removeWhere((_, value) => value.isEmpty);
}

/// The tags of a WAV or AIFF file as [copyWithTags] sees them, or `null` if it would refuse the file. Blocking.
Map<TagKey, String>? readRiffTags(File source) {
  final input = source.openSync();
  try {
    final file = _Reader(input);
    final (:aiff, :chunks, end: _) = _readRiff(file);
    final tags = _oldRiffTags(file, chunks, aiff: aiff);
    final id3 = chunks.where(_isId3).firstOrNull;
    if (id3 == null) return tags;
    final (:version, :frames) = _riffFrames(file, id3);
    for (final frame in frames) {
      final year = frame.id == 'TYER' || frame.id == 'TDRC';
      final key = year ? TagKey.year : _id3Frames.entries.where((entry) => entry.value == frame.id).firstOrNull?.key;
      final data = key == null ? null : _frameContent(frame, version);
      if (data == null || data.isEmpty) continue;
      final text = Uint8List.sublistView(data, 1, _textEnd(data, 1, data[0]).end);
      final value = _clean(_decode(text, data[0]));
      if (value.isNotEmpty) tags[key!] = year ? _yearOf(value) : value;
    }
    return tags;
  } on UneditableFileException {
    return null;
    // Malformed sizes surface as reads outside of the data.
    // ignore: avoid_catching_errors
  } on RangeError {
    return null;
  } finally {
    input.closeSync();
  }
}

Iterable<Lyrics?> _riffLyrics(_Reader file) sync* {
  for (final chunk in _readRiff(file).chunks.where(_isId3)) {
    final (:version, :frames) = _riffFrames(file, chunk);
    yield* _frameLyrics(frames, version);
  }
}
