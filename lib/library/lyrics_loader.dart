import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart' hide Chapter;
import 'package:aura_core/aura_core.dart';
import 'package:path/path.dart' as p;

const _maxTextBytes = 1024 * 1024;

/// Lyrics from an LRC file next to [file], which someone put there on purpose, or else from its tags.
/// Blocking; run it in an isolate. Throws a [FileSystemException] if [file] cannot be read.
Lyrics? loadLyrics(File file) {
  for (final extension in const ['.lrc', '.LRC']) {
    final text = _readText(p.setExtension(file.path, extension));
    final lyrics = text == null ? null : parseLyrics(text);
    if (lyrics != null) return lyrics;
  }
  return readEmbeddedLyrics(file) ?? _fromOtherTags(file);
}

/// Tracks from a cue sheet next to [file]. Blocking; run it in an isolate.
List<Chapter> loadCueSheet(File file) {
  for (final extension in const ['.cue', '.CUE']) {
    for (final path in [p.setExtension(file.path, extension), '${file.path}$extension']) {
      final text = _readText(path);
      final tracks = text == null ? const <Chapter>[] : parseCueSheet(text, audioName: p.basename(file.path));
      if (tracks.isNotEmpty) return tracks;
    }
  }
  return const [];
}

/// `null` if there is no such file, or none that may be read.
String? _readText(String path) {
  final file = File(path);
  try {
    return file.existsSync() && file.lengthSync() <= _maxTextBytes ? decodeText(file.readAsBytesSync()) : null;
  } on FileSystemException {
    return null;
  }
}

Lyrics? _fromOtherTags(File file) {
  if (canEditTags(file.path)) return null; // already looked at, and more thoroughly
  file.openSync().closeSync();
  try {
    final text = readMetadata(file).lyrics;
    return text == null ? null : parseLyrics(text);
    // Tags are untrusted input.
  } on Object {
    return null;
  }
}
