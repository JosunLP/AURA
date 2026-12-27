import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:aura_core/aura_core.dart';
import 'package:path/path.dart' as p;

const _maxTextBytes = 1024 * 1024;

/// Lyrics from an LRC file next to [file], which someone put there on purpose, or else from its tags.
/// Blocking; run it in an isolate. Throws a [FileSystemException] if [file] cannot be read.
Lyrics? loadLyrics(File file) {
  for (final extension in const ['.lrc', '.LRC']) {
    final text = File(p.setExtension(file.path, extension));
    try {
      if (text.existsSync() && text.lengthSync() <= _maxTextBytes) {
        final lyrics = parseLyrics(decodeText(text.readAsBytesSync()));
        if (lyrics != null) return lyrics;
      }
    } on FileSystemException {
      // Not readable; the tags may still have some.
    }
  }
  return readEmbeddedLyrics(file) ?? _fromOtherTags(file);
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
