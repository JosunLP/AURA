import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:aura_core/aura_core.dart';
import 'package:path/path.dart' as p;

import 'cue_tracks.dart';

const audioTypes = {
  '.mp3': 'audio/mpeg',
  '.flac': 'audio/flac',
  '.wav': 'audio/wav',
  '.aac': 'audio/aac',
  '.m4a': 'audio/mp4',
  '.m4b': 'audio/mp4',
  '.ogg': 'audio/ogg',
  '.oga': 'audio/ogg',
  '.opus': 'audio/opus',
  '.aif': 'audio/aiff',
  '.aiff': 'audio/aiff',
};

const videoTypes = {
  '.mp4': 'video/mp4',
  '.m4v': 'video/mp4',
  '.mov': 'video/quicktime',
  '.mkv': 'video/x-matroska',
  '.webm': 'video/webm',
  '.avi': 'video/x-msvideo',
  '.mpg': 'video/mpeg',
  '.mpeg': 'video/mpeg',
  '.ts': 'video/mp2t',
  '.flv': 'video/x-flv',
};

/// The type of a file as far as its name tells.
String? mediaTypeOf(String path) {
  final extension = p.extension(path).toLowerCase();
  return audioTypes[extension] ?? videoTypes[extension];
}

final _audiobookFolder = RegExp(r'(^|/)(audiobooks?|hörbuch|hörbücher|ljudbok|ljudböcker)/', caseSensitive: false);
final _podcastFolder = RegExp(r'(^|/)(podcasts?|poddar)/', caseSensitive: false);

const _maxArtworkBytes = 20 * 1024 * 1024;

/// Lists all audio and video files below [root]. Files in [known] with unchanged size and date are not opened again.
/// Every path begins with [prefix]. Blocking; run it in an isolate.
List<ScannedFile> scanFolder(Directory root, Map<String, ScannedFile> known, {String prefix = ''}) {
  final result = <ScannedFile>[];
  for (final entity in _listFiles(root)) {
    final type = mediaTypeOf(entity.path);
    if (type == null) continue;
    final path = prefix + p.posix.joinAll(p.split(p.relative(entity.path, from: root.path)));
    final stat = entity.statSync();
    if (stat.type != FileSystemEntityType.file) continue; // vanished while scanning
    final modified = stat.modified.millisecondsSinceEpoch;
    final previous = known[path];
    final scanned = previous != null && previous.sizeBytes == stat.size && previous.modifiedAtMs == modified
        ? previous
        : _describe(entity, path, type, stat.size, modified);
    result.addAll(withCueTracks(entity, scanned));
  }
  return result;
}

/// Like a recursive listing, but an unreadable folder does not end the scan. Hidden folders are left out.
Iterable<File> _listFiles(Directory directory) sync* {
  final List<FileSystemEntity> entries;
  try {
    entries = directory.listSync(followLinks: false);
  } on FileSystemException {
    return;
  }
  for (final entry in entries) {
    if (p.basename(entry.path).startsWith('.')) continue;
    if (entry is File) yield entry;
    if (entry is Directory) yield* _listFiles(entry);
  }
}

/// Describes a file that is not part of the library. Blocking; run it in an isolate.
ScannedFile describeFile(File file) => _describe(file, file.path, mediaTypeOf(file.path) ?? '', 0, 0);

/// [left] is how many bytes of music were left out of the [file].
ScannedFile _describe(File file, String path, String type, int size, int modified, {int left = 0}) {
  final isVideo = type.startsWith('video/');
  // Only this container is one the library for tags knows as well.
  final tags = !isVideo || type == 'video/mp4' ? _readTags(file) : null;
  final genre = _text(tags?.genres.firstOrNull);
  return withRiffTags(
    file,
    ScannedFile(
      path: path,
      uri: path,
      title: _text(tags?.title) ?? p.basenameWithoutExtension(path),
      artist: _text(tags?.artist),
      album: _text(tags?.album),
      albumArtist: _text(tags?.albumArtist),
      genre: genre,
      year: switch (tags?.year?.year) {
        final year? when year > 0 => year,
        _ => null,
      },
      trackNumber: _positive(tags?.trackNumber),
      discNumber: _positive(tags?.discNumber),
      durationMs: _durationOf(file, tags, left).inMilliseconds,
      sizeBytes: size,
      modifiedAtMs: modified,
      mimeType: type,
      kind: mediaKindOf(path, type, genre: genre),
    ),
  );
}

Duration _durationOf(File file, AudioMetadata? tags, int left) {
  final duration = tags?.duration ?? Duration.zero;
  final bitrate = tags?.bitrate ?? 0;
  if (left == 0 || bitrate <= 0) return duration;
  Duration lasting(int bytes) => Duration(milliseconds: bytes * 8000 ~/ bitrate);
  // Some files say how long they are. Longer than what is there means that this is one of them.
  return duration > lasting(file.lengthSync()) + const Duration(seconds: 1) ? duration : duration + lasting(left);
}

/// What to expect in a file of this [type] at [path].
MediaKind mediaKindOf(String path, String type, {String? genre}) => switch (path) {
  _ when type.startsWith('video/') => MediaKind.video,
  _ when _podcastFolder.hasMatch(path) || genre?.toLowerCase() == 'podcast' => MediaKind.podcast,
  _
      when path.toLowerCase().endsWith('.m4b') ||
          _audiobookFolder.hasMatch(path) ||
          const {'audiobook', 'hörbuch', 'ljudbok'}.contains(genre?.toLowerCase()) =>
    MediaKind.audiobook,
  _ => MediaKind.music,
};

/// What the tags in [copy] say about [file], which lies elsewhere and has [left] more bytes of music. Blocking; run it
/// in an isolate.
ScannedFile describeRemoteFile(File copy, ScannedFile file, {int left = 0}) {
  final described = _describe(copy, file.path, file.mimeType, file.sizeBytes, file.modifiedAtMs, left: left);
  return ScannedFile(
    path: file.path,
    uri: file.uri,
    title: described.title,
    artist: described.artist,
    album: described.album ?? file.album,
    albumArtist: described.albumArtist,
    genre: described.genre,
    year: described.year,
    trackNumber: described.trackNumber,
    discNumber: described.discNumber,
    durationMs: described.durationMs > 0 ? described.durationMs : file.durationMs,
    sizeBytes: file.sizeBytes,
    modifiedAtMs: file.modifiedAtMs,
    mimeType: file.mimeType,
    // It is playing as this already.
    kind: file.kind,
  );
}

/// Neither Android nor the library used here reads everything from WAV and AIFF files. [scanned] is returned as it is
/// for other formats, and if [file] cannot be read.
ScannedFile withRiffTags(File file, ScannedFile scanned) {
  if (!isRiff(scanned.path)) return scanned;
  final Map<TagKey, String>? tags;
  try {
    tags = readRiffTags(file);
  } on FileSystemException {
    return scanned;
  }
  if (tags == null) return scanned;
  int? number(TagKey key) => _positive(int.tryParse(tags![key]?.split('/').first.trim() ?? ''));
  final genre = tags[TagKey.genre];
  return ScannedFile(
    path: scanned.path,
    uri: scanned.uri,
    title: tags[TagKey.title] ?? p.basenameWithoutExtension(scanned.path),
    artist: tags[TagKey.artist],
    album: tags[TagKey.album] ?? scanned.album,
    albumArtist: tags[TagKey.albumArtist],
    // Old tags may have a number instead of a name.
    genre: genre == null || RegExp(r'^\(?\d').hasMatch(genre) ? scanned.genre : genre,
    composer: scanned.composer,
    year: number(TagKey.year),
    trackNumber: number(TagKey.trackNumber),
    discNumber: number(TagKey.discNumber),
    durationMs: scanned.durationMs,
    sizeBytes: scanned.sizeBytes,
    modifiedAtMs: scanned.modifiedAtMs,
    mimeType: scanned.mimeType,
    kind: scanned.kind,
  );
}

bool isRiff(String path) => const {'.wav', '.aif', '.aiff', '.aifc'}.contains(p.extension(path).toLowerCase());

/// Tags are untrusted input: whatever goes wrong with them must not keep a file out of the library.
AudioMetadata? _readTags(File file, {bool withImage = false}) {
  try {
    return readMetadata(file, getImage: withImage);
  } on Object {
    return null;
  }
}

Uint8List? readArtwork(File file) {
  final pictures = _readTags(file, withImage: true)?.pictures ?? const [];
  final cover = pictures.where((picture) => picture.pictureType == PictureType.coverFront).firstOrNull;
  final bytes = (cover ?? pictures.firstOrNull)?.bytes;
  return bytes == null || bytes.isEmpty || bytes.length > _maxArtworkBytes ? null : bytes;
}

int? _positive(int? number) => number != null && number > 0 ? number : null;

String? _text(String? tag) {
  final clean = tag?.replaceAll(RegExp(r'[\x00-\x1F\x7F]+'), ' ').trim();
  if (clean == null || clean.isEmpty) return null;
  return clean.length > 1000 ? clean.substring(0, 1000) : clean;
}
