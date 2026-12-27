import 'package:aura_core/aura_core.dart';

const day = Duration.millisecondsPerDay;

ScannedFile file(
  String title, {
  String? artist,
  String? album,
  String? albumArtist,
  String? path,
  int? year,
  int? track,
  int? disc,
  int durationMs = 200000,
}) => ScannedFile(
  path: path ?? 'Music/$title.mp3',
  uri: 'file:///Music/$title.mp3',
  title: title,
  artist: artist,
  album: album,
  albumArtist: albumArtist,
  year: year,
  trackNumber: track,
  discNumber: disc,
  durationMs: durationMs,
  sizeBytes: 1000 + title.codeUnits.fold(0, (sum, c) => sum * 31 + c & 0xffff),
  mimeType: 'audio/mpeg',
);

MediaItem item(int id, String title, {String? artist, String? album, int? year, int durationMs = 200000}) => MediaItem(
  id: id,
  file: file(title, artist: artist, album: album, year: year, durationMs: durationMs),
);
