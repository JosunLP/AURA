import 'dart:convert';
import 'dart:io';

import 'package:aura_core/aura_core.dart';

import 'lyrics_loader.dart';

/// Shorter files are hardly a whole album, and looking for a cue sheet next to every song would take long.
const _shortestAlbum = Duration(minutes: 10);

/// The tracks a cue sheet lists for [file], each as an item of its own, or else [scanned] as it is. Blocking.
List<ScannedFile> withCueTracks(File file, ScannedFile scanned) {
  if (scanned.kind != MediaKind.music || scanned.duration < _shortestAlbum) return [scanned];
  final sheet = loadCueSheet(file);
  final tracks = [...?sheet?.tracks.where((track) => track.start < scanned.duration)];
  if (tracks.length < 2) return [scanned];
  return [
    for (final (i, track) in tracks.indexed)
      ScannedFile(
        path: '${scanned.path}#${'${i + 1}'.padLeft(2, '0')}',
        uri: scanned.uri,
        title: track.title.isEmpty ? '${scanned.title} (${track.number})' : track.title,
        artist: track.artist ?? sheet!.artist ?? scanned.artist,
        album: sheet!.title ?? scanned.album,
        albumArtist: sheet.artist ?? scanned.albumArtist ?? scanned.artist,
        genre: scanned.genre ?? sheet.genre,
        composer: scanned.composer,
        year: scanned.year ?? sheet.year,
        trackNumber: track.number,
        discNumber: scanned.discNumber,
        startMs: track.start.inMilliseconds,
        durationMs: ((i + 1 < tracks.length ? tracks[i + 1].start : scanned.duration) - track.start).inMilliseconds,
        sizeBytes: scanned.sizeBytes,
        modifiedAtMs: scanned.modifiedAtMs,
        mimeType: scanned.mimeType,
      ),
  ];
}

/// What mpv calls an edit decision list: the passage plays like a file of its own, and without a gap before the next.
String passageUri(String path, ScannedFile track) {
  String seconds(int milliseconds) => '${milliseconds / 1000}';
  final length = track.durationMs > 0 ? ',${seconds(track.durationMs)}' : '';
  // The length in bytes makes every character in the path harmless.
  return 'edl://%${utf8.encode(path).length}%$path,${seconds(track.startMs!)}$length';
}

/// The file a [passageUri] is about; `null` for any other address.
String? passageSource(String uri) {
  final match = RegExp(r'^edl://%(\d+)%').firstMatch(uri);
  if (match == null) return null;
  final rest = utf8.encode(uri.substring(match.end));
  final length = int.parse(match[1]!);
  return length > rest.length ? null : utf8.decode(rest.sublist(0, length), allowMalformed: true);
}
