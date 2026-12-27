part of 'tag_editor.dart';

/// Lyrics stored inside a file whose tags can be edited, with timing where there is a choice. Blocking.
Lyrics? readEmbeddedLyrics(File file) {
  final read = switch (file.path.toLowerCase().split('.').last) {
    'mp3' => _mp3Lyrics,
    'flac' => _flacLyrics,
    'm4a' || 'm4b' => _mp4Lyrics,
    'ogg' || 'oga' || 'opus' => _oggLyrics,
    'wav' || 'aif' || 'aiff' || 'aifc' => _riffLyrics,
    _ => null,
  };
  if (read == null) return null;
  final input = file.openSync();
  try {
    final found = read(_Reader(input)).nonNulls.toList();
    return found.where((lyrics) => lyrics.synced).firstOrNull ?? found.firstOrNull;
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

Iterable<Lyrics?> _mp3Lyrics(_Reader file) sync* {
  final head = file.read(0, 10);
  final version = head[3];
  if (_ascii(head, 0, 3) != 'ID3' || (version != 3 && version != 4)) return;
  yield* _frameLyrics(_readFrames(file.read(10, _syncsafe(head, 6)), version, head[5]), version);
}

Iterable<Lyrics?> _frameLyrics(List<_Frame> frames, int version) sync* {
  for (final frame in frames) {
    if (frame.id != 'USLT' && frame.id != 'SYLT') continue;
    final data = _frameContent(frame, version);
    if (data == null || data.length < 6) continue;
    final encoding = data[0];
    if (frame.id == 'USLT') {
      final start = _textEnd(data, 4, encoding).next; // encoding, language, then a description
      yield parseLyrics(_decode(Uint8List.sublistView(data, start), encoding));
    } else if (data[4] == 2) {
      yield _timedFrame(data, encoding); // other units than milliseconds are not used in practice
    }
  }
}

/// `null` for compressed and encrypted frames.
Uint8List? _frameContent(_Frame frame, int version) {
  if (version == 3) return frame.flags & 0xC0 == 0 ? frame.data : null;
  if (frame.flags & 0x0C != 0) return null;
  final data = frame.flags & 0x02 != 0 ? _synchronise(frame.data) : frame.data;
  return frame.flags & 0x01 != 0 && data.length >= 4 ? Uint8List.sublistView(data, 4) : data;
}

({int end, int next}) _textEnd(Uint8List data, int start, int encoding) {
  final width = encoding == 1 || encoding == 2 ? 2 : 1;
  for (var i = start; i + width <= data.length; i += width) {
    if (data[i] == 0 && (width == 1 || data[i + 1] == 0)) return (end: i, next: i + width);
  }
  return (end: data.length, next: data.length);
}

String _decode(Uint8List data, int encoding) => switch (encoding) {
  1 => decodeUtf16(data),
  2 => decodeUtf16(data, bigEndian: true),
  3 => utf8.decode(data, allowMalformed: true),
  _ => latin1.decode(data),
};

/// Pieces of text, each followed by its time. Pieces are lines, or syllables with line breaks in between.
Lyrics? _timedFrame(Uint8List data, int encoding) {
  final pieces = <(String, Duration)>[];
  for (var at = _textEnd(data, 6, encoding).next; at < data.length;) {
    final (:end, :next) = _textEnd(data, at, encoding);
    if (next + 4 > data.length) break;
    pieces.add((
      _decode(Uint8List.sublistView(data, at, end), encoding).replaceAll('\r', ''),
      Duration(milliseconds: _uint32(data, next)),
    ));
    at = next + 4;
  }
  final syllables =
      pieces.skip(1).any((piece) => !piece.$1.startsWith('\n')) && pieces.any((piece) => piece.$1.contains('\n'));
  final lines = <LyricLine>[];
  for (final (text, start) in pieces) {
    final parts = syllables ? text.split('\n') : [text.replaceAll('\n', ' ')];
    if (syllables && lines.isNotEmpty) {
      lines.last = (start: lines.last.start, text: lines.last.text + parts.removeAt(0));
    }
    for (final part in parts) {
      lines.add((start: start, text: part));
    }
  }
  return syncedLyrics(lines);
}

Iterable<Lyrics?> _flacLyrics(_Reader file) => _flacComments(file).expand(_vorbisLyrics);

Iterable<Uint8List> _flacComments(_Reader file) sync* {
  if (_ascii(file.read(0, 4), 0, 4) != 'fLaC') return;
  var at = 4;
  for (var last = false; !last;) {
    final header = file.read(at, 4);
    last = header[0] & 0x80 != 0;
    final length = _uint32(header, 0) & 0xFFFFFF;
    if (header[0] & 0x7F == 4) {
      yield file.read(at + 4, length);
    }
    at += 4 + length;
  }
}

/// The cue sheet that some programs store in the comments of a FLAC or Ogg file holding a whole album. Blocking.
String? readEmbeddedCueSheet(File file) {
  final read = switch (file.path.toLowerCase().split('.').last) {
    'flac' => _flacComments,
    'ogg' || 'oga' || 'opus' => (_Reader file) => [_oggComments(_readOgg(file))],
    _ => null,
  };
  if (read == null) return null;
  final input = file.openSync();
  try {
    for (final comments in read(_Reader(input))) {
      for (final entry in _readVorbis(comments).entries) {
        final name = _vorbisName(entry);
        if (name == 'CUESHEET') {
          return utf8.decode(Uint8List.sublistView(entry, name.length + 1), allowMalformed: true);
        }
      }
    }
    return null;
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

Iterable<Lyrics?> _oggLyrics(_Reader file) => _vorbisLyrics(_oggComments(_readOgg(file)));

Iterable<Lyrics?> _vorbisLyrics(Uint8List comments) sync* {
  for (final entry in _readVorbis(comments).entries) {
    final name = _vorbisName(entry);
    if (const {'LYRICS', 'SYNCEDLYRICS', 'UNSYNCEDLYRICS'}.contains(name)) {
      yield parseLyrics(utf8.decode(Uint8List.sublistView(entry, name.length + 1), allowMalformed: true));
    }
  }
}

Iterable<Lyrics?> _mp4Lyrics(_Reader file) sync* {
  for (var at = 0; at + 8 <= file.length;) {
    final header = file.read(at, min(16, file.length - at));
    var size = _uint32(header, 0);
    if (size == 1) size = _uint32(header, 8) << 32 | _uint32(header, 12);
    if (size == 0) size = file.length - at;
    if (size < 8) return;
    if (_ascii(header, 4, 8) == 'moov') {
      Iterable<Uint8List> children(Uint8List parent, int start, String type) =>
          _atoms(parent, start).where((atom) => atom.type == type).map((atom) => atom.data);
      for (final udta in children(file.read(at, size), 8, 'udta')) {
        for (final meta in children(udta, 8, 'meta')) {
          for (final ilst in children(meta, _metaStart(meta), 'ilst')) {
            for (final item in children(ilst, 8, '©lyr')) {
              for (final data in children(item, 8, 'data')) {
                yield parseLyrics(utf8.decode(Uint8List.sublistView(data, 16), allowMalformed: true));
              }
            }
          }
        }
      }
    }
    at += size;
  }
}
