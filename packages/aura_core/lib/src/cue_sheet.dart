import 'media.dart';

/// The tracks a cue sheet lists for the audio file called [audioName]; empty if there is nothing to choose between.
/// Tracks by someone other than the album's artist are given as "artist – title".
List<Chapter> parseCueSheet(String text, {required String audioName}) {
  final files = <(String, List<_Track>)>[];
  String? albumArtist;
  for (final line in text.split(RegExp(r'[\r\n]+'))) {
    final match = _command.firstMatch(line);
    if (match == null) continue;
    final value = _unquoted(match[2]!);
    final track = files.lastOrNull?.$2.lastOrNull;
    switch (match[1]!.toUpperCase()) {
      case 'FILE':
        files.add((_stem(value.replaceFirst(_fileType, '').replaceAll('"', '')), []));
      case 'TRACK':
        files.lastOrNull?.$2.add(_Track());
      case 'TITLE':
        track?.title = value;
      case 'PERFORMER':
        track == null ? albumArtist = value : track.artist = value;
      case 'INDEX':
        if (_index.firstMatch(value) case final time?) {
          final [minutes, seconds, frames] = [for (var i = 1; i <= 3; i++) int.parse(time[i]!)];
          track?.start = Duration(minutes: minutes, seconds: seconds, milliseconds: (frames * 1000 / 75).round());
        }
    }
  }
  // The sheet often still names the WAV file from which the audio file was made.
  final tracks = files.length == 1
      ? files.single.$2
      : files.where((file) => file.$1.toLowerCase() == _stem(audioName).toLowerCase()).firstOrNull?.$2;
  final chapters = [
    for (final _Track(:title, :artist, :start) in tracks ?? const <_Track>[])
      if (start != null)
        Chapter(title: artist == null || artist == albumArtist ? title : '$artist – $title', start: start),
  ]..sort((a, b) => a.start.compareTo(b.start));
  return chapters.length < 2 ? const [] : chapters;
}

final class _Track {
  String title = '';
  String? artist;
  Duration? start;
}

final _command = RegExp(r'^[\s\uFEFF]*(FILE|TRACK|TITLE|PERFORMER|INDEX)\s+(.*?)\s*$', caseSensitive: false);

/// Only index 01 is the beginning of a track; 00 is the pause before it.
final _index = RegExp(r'^0?1\s+(\d{1,4}):(\d{1,2}):(\d{1,2})$');
final _fileType = RegExp(r'\s+\w+$');

String _unquoted(String value) =>
    value.length >= 2 && value.startsWith('"') && value.endsWith('"') ? value.substring(1, value.length - 1) : value;

String _stem(String path) {
  final name = path.split(RegExp(r'[/\\]')).last;
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? name : name.substring(0, dot);
}
