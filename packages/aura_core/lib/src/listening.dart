/// Rules around resuming, counting and fading.
library;

import 'media.dart';

/// The longer the pause, the further spoken content jumps back so the listener finds the thread again.
Duration resumeRewind(Duration paused) => switch (paused) {
  < const Duration(minutes: 1) => Duration.zero,
  < const Duration(minutes: 10) => const Duration(seconds: 3),
  < const Duration(hours: 1) => const Duration(seconds: 5),
  < const Duration(hours: 24) => const Duration(seconds: 10),
  _ => const Duration(seconds: 20),
};

/// Real time left at [speed].
Duration remainingTime(Duration position, Duration duration, double speed) =>
    position >= duration ? Duration.zero : (duration - position) * (1 / speed);

/// Where to start an item: books and podcasts continue, music and finished items start over.
Duration startPosition(MediaKind kind, Duration saved, Duration duration) {
  final finished = duration > Duration.zero && saved >= duration - const Duration(seconds: 15);
  return kind == MediaKind.music || finished ? Duration.zero : saved;
}

/// [startPosition] of [item], from what is stored about it.
Duration savedStart(MediaItem item, LibrarySnapshot library) => startPosition(
  item.file.kind,
  Duration(milliseconds: library.statsOf(item.id).resumePositionMs),
  item.file.duration,
);

/// Heard for half its length or four minutes.
bool countsAsPlayed(Duration listened, Duration duration) =>
    listened >= const Duration(minutes: 4) || duration > Duration.zero && listened * 2 >= duration;

/// Left within the first seconds, before it had a chance.
bool countsAsSkipped(Duration listened, Duration duration) =>
    listened < const Duration(seconds: 20) && !countsAsPlayed(listened, duration);

/// Volume (0–1) while a sleep timer runs out: full until the last [fade], then down to silence.
double sleepFade(Duration remaining, {Duration fade = const Duration(seconds: 20)}) =>
    (remaining.inMilliseconds / fade.inMilliseconds).clamp(0, 1);

/// What to store as the position of a book, podcast or video that has been heard to its end.
Duration finishedPosition(MediaItem item) => item.file.duration;

/// Where to go on in a book or podcast that has been begun: which of its [items], and how much of the book, or of the
/// episode, has been heard (0–1). `null` if it has not been begun or is finished.
({int index, double progress})? resumePoint(List<MediaItem> items, LibrarySnapshot library) {
  Duration startOf(MediaItem item) => savedStart(item, library);

  var index = items.lastIndexWhere((item) => startOf(item) > Duration.zero);
  final isBook = items.every((item) => item.file.kind == MediaKind.audiobook);
  if (isBook) {
    // Between two files nothing is left to go on with, but the one after the last one heard is next.
    int? last;
    for (final (i, item) in items.indexed) {
      final stats = library.statsOf(item.id);
      final isFinished = stats.resumePositionMs > 0 && startOf(item) == Duration.zero;
      if (!isFinished) continue;
      final lastPlayedAt = last == null ? 0 : library.statsOf(items[last].id).lastPlayedAtMs ?? 0;
      if ((stats.lastPlayedAtMs ?? 0) >= lastPlayedAt) last = i;
    }
    if (last != null && last + 1 < items.length && last + 1 > index) index = last + 1;
  }
  if (index < 0) return null;
  int length(Iterable<MediaItem> items) => items.fold(0, (sum, item) => sum + item.file.durationMs);
  final heard = startOf(items[index]).inMilliseconds + (isBook ? length(items.take(index)) : 0);
  final total = isBook ? length(items) : items[index].file.durationMs;
  return (index: index, progress: total <= 0 ? 0 : (heard / total).clamp(0, 1).toDouble());
}
