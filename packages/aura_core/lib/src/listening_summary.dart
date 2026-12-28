import 'package:collection/collection.dart';

import 'grouping.dart';
import 'media.dart';

/// Something that has been played, and how often.
typedef Ranked<T> = ({T entry, int plays});

/// What the counters of the library say about listening so far.
final class ListeningSummary {
  const ListeningSummary({
    required this.plays,
    required this.time,
    required this.songs,
    required this.artists,
    required this.albums,
  });

  /// The [limit] most played of each kind; what has never been played is left out. Only music is ranked, as a book
  /// is hardly ever heard twice, but everything counts towards the totals.
  factory ListeningSummary.of(
    LibrarySnapshot library, {
    required List<MediaGroup> artists,
    required List<MediaGroup> albums,
    int limit = 10,
  }) {
    int playsOf(MediaItem item) => library.statsOf(item.id).playCount;
    int playsIn(MediaGroup group) => group.items.fold(0, (sum, item) => sum + playsOf(item));

    List<Ranked<T>> top<T>(Iterable<T> entries, int Function(T) count) {
      final ranked = [
        for (final entry in entries)
          if (count(entry) case final plays when plays > 0) (entry: entry, plays: plays),
      ];
      mergeSort(ranked, compare: (a, b) => b.plays.compareTo(a.plays));
      return ranked.take(limit).toList();
    }

    var plays = 0;
    var timeMs = 0;
    for (final item in library.items) {
      final count = playsOf(item);
      plays += count;
      timeMs += count * item.file.durationMs;
    }
    return ListeningSummary(
      plays: plays,
      time: Duration(milliseconds: timeMs),
      songs: top(library.items.where((item) => item.file.kind == MediaKind.music), playsOf),
      artists: top(artists.where((artist) => artist.name != null), playsIn),
      albums: top(albums.where((album) => album.name != null), playsIn),
    );
  }

  final int plays;

  /// Only an estimate: what counts as played has been heard for at least half its length, not always to the end.
  final Duration time;
  final List<Ranked<MediaItem>> songs;
  final List<Ranked<MediaGroup>> artists;
  final List<Ranked<MediaGroup>> albums;
}
