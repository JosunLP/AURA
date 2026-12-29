import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'lyrics.dart';
import 'media.dart';

part 'cover_editor.dart';
part 'lyrics_reader.dart';
part 'ogg_editor.dart';
part 'riff_editor.dart';

enum TagKey { title, artist, album, albumArtist, genre, year, trackNumber, discNumber }

/// The file is not laid out in a way that can be edited without risk. Nothing has been changed.
final class UneditableFileException implements Exception {
  const UneditableFileException(this.reason);

  final String reason;

  @override
  String toString() => 'UneditableFileException: $reason';
}

bool canEditTags(String path) => !path.startsWith(ScannedFile.remotePrefix) && _editorFor(path) != null;

/// Writes a copy of [source] to [target] in which only [changes] and the [cover] differ; an empty value removes the
/// field.
///
/// Whatever is not understood is copied byte by byte, and a file with an unexpected structure is refused with an
/// [UneditableFileException], possibly after a part of [target] was written. [source] is never modified.
/// Blocking; run it in an isolate.
void copyWithTags(File source, File target, Map<TagKey, String> changes, {CoverChange? cover}) {
  final edit = _editorFor(source.path);
  if (edit == null) throw const UneditableFileException('unsupported format');
  final input = source.openSync();
  try {
    final parts = edit(_Reader(input), {
      for (final MapEntry(:key, :value) in changes.entries) key: _clean(value),
    }, cover);
    final output = target.openSync(mode: FileMode.write);
    try {
      for (final part in parts) {
        part.writeTo(output, input);
      }
      output.flushSync();
    } finally {
      output.closeSync();
    }
    // Malformed sizes surface as reads outside of the data.
    // ignore: avoid_catching_errors
  } on RangeError {
    throw const UneditableFileException('damaged structure');
  } finally {
    input.closeSync();
  }
}

typedef _Edit = List<_Part> Function(_Reader file, Map<TagKey, String> changes, CoverChange? cover);

_Edit? _editorFor(String path) => switch (path.toLowerCase().split('.').last) {
  'mp3' => _editMp3,
  'flac' => _editFlac,
  'm4a' || 'm4b' => _editMp4,
  'ogg' || 'oga' || 'opus' => _editOgg,
  'wav' || 'aif' || 'aiff' || 'aifc' => _editRiff,
  _ => null,
};

/// How much empty space to leave, given that [free] bytes are left of the old tag. The space of a cover that is gone is
/// given back.
int _padding(int free, CoverChange? cover, int fresh) => free < 0 || (cover != null && free > 64 * 1024) ? fresh : free;

String _clean(String value) {
  final clean = value.replaceAll(RegExp(r'[\x00-\x1F\x7F]+'), ' ').trim();
  return clean.length > 1000 ? clean.substring(0, 1000) : clean;
}

/// Structures larger than this are not metadata a music file plausibly has.
const _maxMetadataBytes = 128 * 1024 * 1024;

final class _Reader {
  _Reader(this._file) : length = _file.lengthSync();

  final RandomAccessFile _file;
  final int length;

  Uint8List read(int offset, int count) {
    if (offset < 0 || count < 0 || offset + count > length) throw RangeError('outside of the file');
    if (count > _maxMetadataBytes) throw const UneditableFileException('metadata too large');
    _file.setPositionSync(offset);
    return _file.readSync(count);
  }
}

/// A piece of the new file: either new bytes or a range of the old file.
sealed class _Part {
  void writeTo(RandomAccessFile output, RandomAccessFile input);
}

final class _Bytes extends _Part {
  _Bytes(this.bytes);

  final Uint8List bytes;

  @override
  void writeTo(RandomAccessFile output, RandomAccessFile input) => output.writeFromSync(bytes);
}

final class _Copy extends _Part {
  _Copy(this.start, this.end);

  final int start;
  final int end;

  @override
  void writeTo(RandomAccessFile output, RandomAccessFile input) {
    input.setPositionSync(start);
    for (var left = end - start; left > 0;) {
      final chunk = input.readSync(min(left, 1024 * 1024));
      if (chunk.isEmpty) throw const FileSystemException('The file became shorter while it was read');
      output.writeFromSync(chunk);
      left -= chunk.length;
    }
  }
}

int _uint32(Uint8List data, int at) => data[at] << 24 | data[at + 1] << 16 | data[at + 2] << 8 | data[at + 3];
Uint8List _toUint32(int value) => Uint8List(4)..buffer.asByteData().setUint32(0, value);
String _ascii(Uint8List data, int start, int end) => latin1.decode(Uint8List.sublistView(data, start, end));

/// "3/12" with a new number stays "5/12".
String _withTotal(String number, String? old) {
  final slash = old?.indexOf('/') ?? -1;
  return number.isEmpty || slash < 0 ? number : '$number${old!.substring(slash)}';
}

// ---- MP3: ID3v2.3 and 2.4, and the old ID3v1 at the end

typedef _Frame = ({String id, int flags, Uint8List data});

const _id3Frames = {
  TagKey.title: 'TIT2',
  TagKey.artist: 'TPE1',
  TagKey.album: 'TALB',
  TagKey.albumArtist: 'TPE2',
  TagKey.genre: 'TCON',
  TagKey.trackNumber: 'TRCK',
  TagKey.discNumber: 'TPOS',
};

List<_Part> _editMp3(_Reader file, Map<TagKey, String> changes, CoverChange? cover) {
  final head = file.read(0, min(10, file.length));
  var version = 3; // understood by more devices than 2.4, so new tags use it
  var tagEnd = 0;
  var frames = <_Frame>[];
  if (head.length == 10 && _ascii(head, 0, 3) == 'ID3') {
    final tag = _readId3(file.read(0, min(10 + _syncsafe(head, 6), file.length)))!;
    version = tag.version;
    tagEnd = tag.end;
    if (tagEnd > file.length) throw const UneditableFileException('damaged ID3 tag');
    frames = tag.frames;
  } else if (head.length < 2 || head[0] != 0xFF || head[1] & 0xE0 != 0xE0) {
    throw const UneditableFileException('not an MP3 stream');
  }
  _changeId3Text(frames, version, changes);
  if (cover != null) _changeId3Cover(frames, version, cover);

  final old = file.length - tagEnd >= 128 ? file.read(file.length - 128, 128) : null;
  final hasV1 = old != null && _ascii(old, 0, 3) == 'TAG';
  return [
    _Bytes(_writeId3(frames, version, tagEnd, cover)),
    _Copy(tagEnd, file.length - (hasV1 ? 128 : 0)),
    if (hasV1) _Bytes(_editId3v1(old, changes)),
  ];
}

/// The tag at the start of [data], or `null` if there is none. A footer, which counts for [end], need not be in [data].
({int version, List<_Frame> frames, int end})? _readId3(Uint8List data) {
  if (_ascii(data, 0, 3) != 'ID3') return null;
  final version = data[3];
  if (version != 3 && version != 4) throw UneditableFileException('ID3v2.$version');
  final flags = data[5];
  final end = 10 + _syncsafe(data, 6);
  if (end > data.length) throw const UneditableFileException('damaged ID3 tag');
  return (
    version: version,
    frames: _readFrames(Uint8List.sublistView(data, 10, end), version, flags),
    end: end + (version == 4 && flags & 0x10 != 0 ? 10 : 0),
  );
}

void _changeId3Text(List<_Frame> frames, int version, Map<TagKey, String> changes) {
  void replace(Set<String> ids, String id, String value) {
    final at = frames.indexWhere((frame) => ids.contains(frame.id));
    frames.removeWhere((frame) => ids.contains(frame.id));
    if (value.isEmpty) return;
    frames.insert(at < 0 ? frames.length : at, (id: id, flags: 0, data: _id3Text(value, version)));
  }

  for (final MapEntry(:key, :value) in changes.entries) {
    if (key == TagKey.year) {
      // 2.3 splits the date over several frames; day and time of another year would be wrong.
      replace({'TYER', 'TDRC', 'TDAT', 'TIME'}, version == 3 ? 'TYER' : 'TDRC', value);
    } else {
      final id = _id3Frames[key]!;
      final numbered = key == TagKey.trackNumber || key == TagKey.discNumber;
      final old = numbered ? frames.where((frame) => frame.id == id).firstOrNull : null;
      replace({id}, id, old == null ? value : _withTotal(value, _id3String(old)));
    }
  }
}

/// A complete tag that takes up [oldSize] bytes where possible, which also keeps byte offsets stored elsewhere valid.
Uint8List _writeId3(List<_Frame> frames, int version, int oldSize, CoverChange? cover) {
  final body = BytesBuilder(copy: false);
  for (final frame in frames) {
    body
      ..add(latin1.encode(frame.id))
      ..add(version == 4 ? _toSyncsafe(frame.data.length) : _toUint32(frame.data.length))
      ..add([frame.flags >> 8, frame.flags & 0xFF])
      ..add(frame.data);
  }
  body.add(Uint8List(_padding(oldSize - 10 - body.length, cover, 2048)));
  final content = body.takeBytes();
  if (content.length >= 1 << 28) throw const UneditableFileException('ID3 tag too large');
  return _joined([
    [0x49, 0x44, 0x33, version, 0, 0, ..._toSyncsafe(content.length)],
    content,
  ]);
}

int _syncsafe(Uint8List data, int at) {
  if ((data[at] | data[at + 1] | data[at + 2] | data[at + 3]) & 0x80 != 0) {
    throw const UneditableFileException('damaged ID3 size');
  }
  return data[at] << 21 | data[at + 1] << 14 | data[at + 2] << 7 | data[at + 3];
}

Uint8List _toSyncsafe(int value) {
  if (value >= 1 << 28) throw const UneditableFileException('ID3 frame too large');
  return Uint8List.fromList([value >> 21 & 0x7F, value >> 14 & 0x7F, value >> 7 & 0x7F, value & 0x7F]);
}

List<_Frame> _readFrames(Uint8List raw, int version, int flags) {
  final unsynchronised = flags & 0x80 != 0;
  // 2.3 applies unsynchronisation to the whole tag, 2.4 to each frame.
  final data = unsynchronised && version == 3 ? _synchronise(raw) : raw;
  var start = 0;
  if (flags & 0x40 != 0) start = version == 3 ? 4 + _uint32(data, 0) : _syncsafe(data, 0);
  final List<_Frame>? frames;
  if (version == 3) {
    frames = _tryFrames(data, start, _uint32);
  } else {
    // Some programs write 2.4 with the sizes of 2.3. Only one reading leads from frame to frame to the end.
    frames =
        _tryFrames(data, start, (data, at) => _uint32(data, at) & 0x80808080 != 0 ? -1 : _syncsafe(data, at)) ??
        _tryFrames(data, start, _uint32);
  }
  if (frames == null) throw const UneditableFileException('damaged ID3 frames');
  return [
    for (final frame in frames)
      if (unsynchronised && version == 4) (id: frame.id, flags: frame.flags | 0x02, data: frame.data) else frame,
  ];
}

List<_Frame>? _tryFrames(Uint8List data, int start, int Function(Uint8List, int) sizeAt) {
  final frames = <_Frame>[];
  var at = start;
  while (at < data.length && data[at] != 0) {
    if (at + 10 > data.length) return null;
    final id = _ascii(data, at, at + 4);
    final size = sizeAt(data, at + 4);
    final end = at + 10 + size;
    if (!RegExp(r'^[A-Z][A-Z0-9]{3}$').hasMatch(id) || size < 0 || end > data.length) return null;
    frames.add((id: id, flags: data[at + 8] << 8 | data[at + 9], data: Uint8List.sublistView(data, at + 10, end)));
    at = end;
  }
  // Only padding may follow the frames; anything else would be lost.
  for (var i = at; i < data.length; i++) {
    if (data[i] != 0) return null;
  }
  return frames;
}

/// Removes the zero bytes inserted after 0xFF.
Uint8List _synchronise(Uint8List data) {
  final result = BytesBuilder();
  for (var i = 0; i < data.length; i++) {
    result.addByte(data[i]);
    if (data[i] == 0xFF && i + 1 < data.length && data[i + 1] == 0) i++;
  }
  return result.takeBytes();
}

Uint8List _id3Text(String value, int version) {
  if (version == 4) return Uint8List.fromList([3, ...utf8.encode(value)]);
  if (value.codeUnits.every((unit) => unit < 0x80)) return Uint8List.fromList([0, ...latin1.encode(value)]);
  return Uint8List.fromList([
    1, 0xFF, 0xFE, //
    for (final unit in value.codeUnits) ...[unit & 0xFF, unit >> 8],
  ]);
}

/// Good enough for numbers, which are ASCII in every encoding.
String _id3String(_Frame frame) => [
  for (final byte in frame.data.skip(1))
    if (byte >= 0x20 && byte < 0x7F) String.fromCharCode(byte),
].join();

Uint8List _editId3v1(Uint8List old, Map<TagKey, String> changes) {
  final tag = Uint8List.fromList(old);
  void put(TagKey key, int start, int length) {
    final value = changes[key];
    if (value == null) return;
    tag.fillRange(start, start + length, 0);
    for (final (i, unit) in value.codeUnits.take(length).indexed) {
      tag[start + i] = unit < 256 ? unit : 0x3F;
    }
  }

  put(TagKey.title, 3, 30);
  put(TagKey.artist, 33, 30);
  put(TagKey.album, 63, 30);
  put(TagKey.year, 93, 4);
  final track = changes[TagKey.trackNumber];
  // Version 1.1 keeps the number at the end of the comment, marked by a zero.
  if (track != null && tag[125] == 0) tag[126] = (int.tryParse(track) ?? 0).clamp(0, 255);
  if (changes.containsKey(TagKey.genre)) tag[127] = 255; // unknown
  return tag;
}

// ---- FLAC: Vorbis comments

const _vorbisNames = {
  TagKey.title: ['TITLE'],
  TagKey.artist: ['ARTIST'],
  TagKey.album: ['ALBUM'],
  TagKey.albumArtist: ['ALBUMARTIST', 'ALBUM ARTIST'],
  TagKey.genre: ['GENRE'],
  TagKey.year: ['DATE', 'YEAR'],
  TagKey.trackNumber: ['TRACKNUMBER'],
  TagKey.discNumber: ['DISCNUMBER'],
};

List<_Part> _editFlac(_Reader file, Map<TagKey, String> changes, CoverChange? cover) {
  if (file.length < 8 || _ascii(file.read(0, 4), 0, 4) != 'fLaC') throw const UneditableFileException('not FLAC');
  final blocks = <(int type, Uint8List data)>[];
  var at = 4;
  for (var last = false; !last;) {
    final header = file.read(at, 4);
    last = header[0] & 0x80 != 0;
    final length = _uint32(header, 0) & 0xFFFFFF;
    blocks.add((header[0] & 0x7F, file.read(at + 4, length)));
    at += 4 + length;
  }
  if (blocks.first.$1 != 0 || blocks.where((block) => block.$1 == 4).length > 1) {
    throw const UneditableFileException('unexpected FLAC blocks');
  }
  final position = blocks.indexWhere((block) => block.$1 == 4);
  final comments = _editVorbis(position < 0 ? null : blocks[position].$2, changes);
  position < 0 ? blocks.insert(1, (4, comments)) : blocks[position] = (4, comments);
  blocks.removeWhere((block) => block.$1 == 1);
  if (cover != null) {
    _changeCover(
      blocks,
      cover,
      isPicture: (block) => block.$1 == 6,
      typeOf: (block) => _uint32(block.$2, 0),
      create: (cover) => (6, _flacPicture(cover)),
    );
  }

  final used = blocks.fold(4, (sum, block) => sum + 4 + block.$2.length);
  final padding = _padding(at - used - 4, cover, 4096);
  blocks.add((1, Uint8List(padding < 1 << 24 ? padding : 4096)));
  final output = BytesBuilder(copy: false)..add(latin1.encode('fLaC'));
  for (final (i, (type, data)) in blocks.indexed) {
    if (data.length >= 1 << 24) throw const UneditableFileException('FLAC block too large');
    output
      ..add(_toUint32((i == blocks.length - 1 ? 0x80 | type : type) << 24 | data.length))
      ..add(data);
  }
  return [_Bytes(output.takeBytes()), _Copy(at, file.length)];
}

({Uint8List vendor, List<Uint8List> entries, Uint8List rest}) _readVorbis(Uint8List data) {
  final view = ByteData.sublistView(data);
  var at = 0;
  Uint8List next() {
    final length = view.getUint32(at, Endian.little);
    at += 4 + length;
    return Uint8List.sublistView(data, at - length, at);
  }

  final vendor = next();
  final count = view.getUint32(at, Endian.little);
  at += 4;
  final entries = [for (var i = 0; i < count; i++) next()];
  return (vendor: vendor, entries: entries, rest: Uint8List.sublistView(data, at));
}

String _vorbisName(Uint8List entry) {
  final equals = entry.indexOf(0x3D);
  return equals < 0 ? '' : latin1.decode(Uint8List.sublistView(entry, 0, equals)).toUpperCase();
}

/// [cover] and [keepRest] are for Ogg, where a marker or further data may follow the comments.
Uint8List _editVorbis(Uint8List? old, Map<TagKey, String> changes, {bool keepRest = false, CoverChange? cover}) {
  Uint8List little(int value) => Uint8List(4)..buffer.asByteData().setUint32(0, value, Endian.little);
  final (:vendor, :entries, :rest) = old == null
      ? (vendor: utf8.encode('AURA'), entries: <Uint8List>[], rest: Uint8List(0))
      : _readVorbis(old);
  for (final MapEntry(:key, :value) in changes.entries) {
    final names = _vorbisNames[key]!;
    final at = entries.indexWhere((entry) => names.contains(_vorbisName(entry)));
    var text = value;
    if (at >= 0 && (key == TagKey.trackNumber || key == TagKey.discNumber)) {
      text = _withTotal(value, utf8.decode(entries[at], allowMalformed: true));
    }
    entries.removeWhere((entry) => names.contains(_vorbisName(entry)));
    if (text.isNotEmpty) entries.insert(at < 0 ? entries.length : at, utf8.encode('${names.first}=$text'));
  }
  if (cover != null) _changeOggCover(entries, cover);
  final output = BytesBuilder()
    ..add(little(vendor.length))
    ..add(vendor)
    ..add(little(entries.length));
  for (final entry in entries) {
    output
      ..add(little(entry.length))
      ..add(entry);
  }
  if (keepRest) output.add(rest);
  return output.takeBytes();
}

// ---- MP4: iTunes item list

const _mp4Atoms = {
  TagKey.title: '©nam',
  TagKey.artist: '©ART',
  TagKey.album: '©alb',
  TagKey.albumArtist: 'aART',
  TagKey.genre: '©gen',
  TagKey.year: '©day',
  TagKey.trackNumber: 'trkn',
  TagKey.discNumber: 'disk',
};

/// [data] includes the header of 8 bytes.
typedef _Atom = ({String type, Uint8List data});

List<_Part> _editMp4(_Reader file, Map<TagKey, String> changes, CoverChange? cover) {
  (int, int)? moov;
  for (var at = 0; at < file.length;) {
    final header = file.read(at, min(16, file.length - at));
    if (header.length < 8) throw const UneditableFileException('damaged MP4 atom');
    final type = _ascii(header, 4, 8);
    if (at == 0 && type != 'ftyp') throw const UneditableFileException('not MP4');
    var size = _uint32(header, 0);
    if (size == 1) size = _uint32(header, 8) << 32 | _uint32(header, 12);
    if (size == 0) size = file.length - at;
    if (size < 8 || at + size > file.length) throw const UneditableFileException('damaged MP4 atom');
    // Fragments store positions in many more places.
    if (type == 'moof' || type == 'sidx') throw const UneditableFileException('fragmented MP4');
    if (type == 'moov') {
      if (moov != null || _uint32(header, 0) < 8) throw const UneditableFileException('unusual MP4 header');
      moov = (at, at + size);
    }
    at += size;
  }
  if (moov == null) throw const UneditableFileException('no MP4 header');
  final (start, end) = moov;
  final old = file.read(start, end - start);

  var updated = _replaceAtom(old, 8, 'udta', (udta) {
    return _replaceAtom(udta ?? _atom('udta', const []), 8, 'meta', (meta) {
      meta ??= _atom('meta', [
        ...[0, 0, 0, 0],
        ..._atom('hdlr', [...Uint8List(8), ...latin1.encode('mdirappl'), ...Uint8List(9)]),
      ]);
      return _replaceAtom(meta, _metaStart(meta), 'ilst', (ilst) => _editItems(ilst, changes, cover));
    });
  });
  final shift = updated.length - old.length;
  if (shift != 0) {
    updated = Uint8List.fromList(updated);
    _shiftOffsets(updated, 8, updated.length, end, shift);
  }
  return [_Copy(0, start), _Bytes(updated), _Copy(end, file.length)];
}

/// Where the children of a meta atom begin. QuickTime leaves out the four bytes for version and flags.
int _metaStart(Uint8List meta) => meta.length >= 16 && _ascii(meta, 12, 16) == 'hdlr' ? 8 : 12;

Uint8List _atom(String type, List<int> content) =>
    _joined([_toUint32(content.length + 8), latin1.encode(type), content]);

List<_Atom> _atoms(Uint8List data, int start) {
  final atoms = <_Atom>[];
  for (var at = start; at < data.length;) {
    // QuickTime ends some lists with four zero bytes.
    if (data.length - at == 4 && _uint32(data, at) == 0) {
      atoms.add((type: '', data: Uint8List.sublistView(data, at)));
      break;
    }
    final size = _uint32(data, at);
    if (size < 8 || at + size > data.length) throw const UneditableFileException('damaged MP4 atom');
    atoms.add((type: _ascii(data, at + 4, at + 8), data: Uint8List.sublistView(data, at, at + size)));
    at += size;
  }
  return atoms;
}

/// Rebuilds [parent], whose children begin at [start], with its child [type] replaced or added.
Uint8List _replaceAtom(Uint8List parent, int start, String type, Uint8List Function(Uint8List? old) change) {
  final children = _atoms(parent, start);
  final matches = children.where((child) => child.type == type).length;
  if (matches > 1) throw UneditableFileException('several $type atoms');
  final output = BytesBuilder()..add(Uint8List.sublistView(parent, 0, start));
  for (final child in children) {
    if (child.type == '' && matches == 0) output.add(change(null));
    output.add(child.type == type ? change(child.data) : child.data);
  }
  if (matches == 0 && !children.any((child) => child.type == '')) output.add(change(null));
  final result = output.takeBytes();
  return result..setRange(0, 4, _toUint32(result.length));
}

Uint8List _editItems(Uint8List? old, Map<TagKey, String> changes, CoverChange? cover) {
  final items = old == null ? <_Atom>[] : _atoms(old, 8);
  for (final MapEntry(:key, :value) in changes.entries) {
    final type = _mp4Atoms[key]!;
    // The numeric genre of old iTunes versions would contradict the new one.
    final types = {type, if (key == TagKey.genre) 'gnre'};
    final at = items.indexWhere((item) => types.contains(item.type));
    final previous = at < 0 ? null : items[at].data;
    items.removeWhere((item) => types.contains(item.type));
    if (value.isEmpty) continue;
    final Uint8List data;
    if (key == TagKey.trackNumber || key == TagKey.discNumber) {
      final number = int.tryParse(value) ?? 0;
      if (number < 0 || number > 0xFFFF) throw const UneditableFileException('number out of range');
      // Item header 8, data header 16, then two bytes each: reserved, number, total.
      final hasTotal = previous != null && previous.length >= 30;
      data = _atom('data', [
        ...[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, number >> 8, number & 0xFF],
        ...hasTotal ? previous.sublist(28, 30) : [0, 0],
        if (key == TagKey.trackNumber) ...[0, 0],
      ]);
    } else {
      data = _atom('data', [0, 0, 0, 1, 0, 0, 0, 0, ...utf8.encode(value)]);
    }
    items.insert(at < 0 ? items.length : at, (type: type, data: _atom(type, data)));
  }
  if (cover != null) _changeMp4Cover(items, cover);
  return _atom('ilst', _joined([for (final item in items) item.data]));
}

/// Adds [shift] to every position of audio data that lies behind the header, which used to end at [from].
void _shiftOffsets(Uint8List data, int start, int end, int from, int shift) {
  final view = ByteData.sublistView(data);
  for (var at = start; at + 8 <= end;) {
    final size = _uint32(data, at);
    if (size == 0 && end - at == 4) break;
    if (size < 8 || at + size > end) throw const UneditableFileException('damaged MP4 atom');
    switch (_ascii(data, at + 4, at + 8)) {
      case 'trak' || 'mdia' || 'minf' || 'stbl':
        _shiftOffsets(data, at + 8, at + size, from, shift);
      case 'cmov':
        throw const UneditableFileException('compressed MP4 header');
      case final type when type == 'stco' || type == 'co64':
        final width = type == 'stco' ? 4 : 8;
        final count = _uint32(data, at + 12);
        if (16 + count * width > size) throw const UneditableFileException('damaged MP4 offsets');
        for (var i = 0; i < count; i++) {
          final entry = at + 16 + i * width;
          final offset = width == 4 ? view.getUint32(entry) : view.getUint64(entry);
          if (offset < from) continue;
          if (width == 8) {
            view.setUint64(entry, offset + shift);
          } else if (offset + shift > 0xFFFFFFFF) {
            throw const UneditableFileException('MP4 too large');
          } else {
            view.setUint32(entry, offset + shift);
          }
        }
    }
    at += size;
  }
}
