import 'media.dart';

typedef CueTrack = ({int number, String title, String? artist, Duration start});

final class CueSheet {
  const CueSheet({required this.tracks, this.title, this.artist, this.genre, this.year});

  final List<CueTrack> tracks;
  final String? title;
  final String? artist;
  final String? genre;
  final int? year;

  /// Tracks by someone other than the album's artist are given as "artist – title".
  List<Chapter> get chapters => [
    for (final (number: _, :title, artist: performer, :start) in tracks)
      Chapter(title: performer == null || performer == artist ? title : '$performer – $title', start: start),
  ];
}

/// The tracks a cue sheet lists for the audio file called [audioName]; `null` if there is nothing to choose between.
CueSheet? parseCueSheet(String text, {required String audioName}) {
  final files = <(String, List<_Track>)>[];
  String? albumTitle;
  String? albumArtist;
  String? genre;
  int? year;
  for (final line in text.split(RegExp(r'[\r\n]+'))) {
    final match = _command.firstMatch(line);
    if (match == null) continue;
    final value = _unquoted(match[2]!);
    final track = files.lastOrNull?.$2.lastOrNull;
    switch (match[1]!.toUpperCase()) {
      case 'FILE':
        files.add((_stem(value.replaceFirst(_fileType, '').replaceAll('"', '')), []));
      case 'TRACK':
        files.lastOrNull?.$2.add(_Track(int.tryParse(value.split(' ').first)));
      case 'TITLE':
        track == null ? albumTitle = value : track.title = value;
      case 'PERFORMER':
        track == null ? albumArtist = value : track.artist = value;
      case 'REM GENRE':
        genre = value;
      case 'REM DATE':
        year = int.tryParse(RegExp(r'\d{4}').stringMatch(value) ?? '');
      case 'INDEX':
        if (_index.firstMatch(value) case final time?) {
          final [minutes, seconds, frames] = [for (var i = 1; i <= 3; i++) int.parse(time[i]!)];
          track?.start = Duration(minutes: minutes, seconds: seconds, milliseconds: (frames * 1000 / 75).round());
        }
    }
  }
  // The sheet often still names the WAV file from which the audio file was made.
  final listed = files.length == 1
      ? files.single.$2
      : files.where((file) => file.$1.toLowerCase() == _stem(audioName).toLowerCase()).firstOrNull?.$2;
  final tracks = [
    for (final (i, _Track(:number, :title, :artist, :start)) in (listed ?? const <_Track>[]).indexed)
      if (start != null) (number: number ?? i + 1, title: title, artist: _orNull(artist), start: start),
  ]..sort((a, b) => a.start.compareTo(b.start));
  if (tracks.length < 2) return null;
  return CueSheet(
    tracks: tracks,
    title: _orNull(albumTitle),
    artist: _orNull(albumArtist),
    genre: _orNull(genre),
    year: year,
  );
}

String? _orNull(String? value) => value == null || value.isEmpty ? null : value;

final class _Track {
  _Track(this.number);

  final int? number;
  String title = '';
  String? artist;
  Duration? start;
}

final _command = RegExp(
  r'^[\s\uFEFF]*(FILE|TRACK|REM GENRE|REM DATE|TITLE|PERFORMER|INDEX)\s+(.*?)\s*$',
  caseSensitive: false,
);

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
