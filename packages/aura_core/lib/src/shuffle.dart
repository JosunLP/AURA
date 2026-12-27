import 'dart:collection';
import 'dart:math';

import 'package:meta/meta.dart';

import 'media.dart';

enum ShuffleMode { off, random, smart }

/// How strongly each signal counts, from 0 (ignored) to 1.
final class ShuffleWeights {
  const ShuffleWeights({
    this.avoidRecent = 1,
    this.avoidFrequent = 0.5,
    this.avoidSkipped = 0.7,
    this.preferFavorites = 0.5,
  });

  factory ShuffleWeights.fromJson(Map<String, Object?> json) {
    double weight(String key, double fallback) => ((json[key] as num?) ?? fallback).toDouble().clamp(0, 1);
    return ShuffleWeights(
      avoidRecent: weight('avoidRecent', 1),
      avoidFrequent: weight('avoidFrequent', 0.5),
      avoidSkipped: weight('avoidSkipped', 0.7),
      preferFavorites: weight('preferFavorites', 0.5),
    );
  }

  final double avoidRecent;
  final double avoidFrequent;
  final double avoidSkipped;
  final double preferFavorites;

  ShuffleWeights copyWith({
    double? avoidRecent,
    double? avoidFrequent,
    double? avoidSkipped,
    double? preferFavorites,
  }) => ShuffleWeights(
    avoidRecent: avoidRecent ?? this.avoidRecent,
    avoidFrequent: avoidFrequent ?? this.avoidFrequent,
    avoidSkipped: avoidSkipped ?? this.avoidSkipped,
    preferFavorites: preferFavorites ?? this.preferFavorites,
  );

  Map<String, Object?> toJson() => {
    'avoidRecent': avoidRecent,
    'avoidFrequent': avoidFrequent,
    'avoidSkipped': avoidSkipped,
    'preferFavorites': preferFavorites,
  };
}

const _spreadWindow = 40;
const _artistDistance = 3;

/// Weighted shuffle: every item keeps a chance, merely a smaller one if it was heard recently, often or was
/// skipped. Afterwards tracks are spread so that neither artist nor album repeats back to back where avoidable.
List<MediaItem> smartShuffle(
  Iterable<MediaItem> items,
  LibrarySnapshot library, {
  required int nowMs,
  ShuffleWeights weights = const ShuffleWeights(),
  Random? random,
}) {
  final source = random ?? Random();
  // Efraimidis–Spirakis weighted sampling without replacement, in its numerically stable log form.
  final keyed = [
    for (final item in items)
      if (library.statsOf(item.id) case final stats when !stats.excluded)
        (-log(max(source.nextDouble(), 1e-300)) / shuffleWeight(stats, nowMs, weights), item),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return _spread([for (final (_, item) in keyed) item]);
}

@visibleForTesting
double shuffleWeight(MediaStats stats, int nowMs, ShuffleWeights weights) {
  final lastPlayed = stats.lastPlayedAtMs;
  final days = lastPlayed == null ? double.infinity : max(0, nowMs - lastPlayed) / Duration.millisecondsPerDay;
  final recent = 1 - min(days / 14, 1);
  final frequent = stats.playCount / (stats.playCount + 10);
  final skipped = stats.skipCount / (stats.skipCount + stats.playCount + 2);
  return (1 - 0.95 * weights.avoidRecent * recent) *
      (1 - 0.8 * weights.avoidFrequent * frequent) *
      (1 - 0.9 * weights.avoidSkipped * skipped) *
      (stats.favorite ? 1 + 2 * weights.preferFavorites : 1);
}

List<MediaItem> _spread(List<MediaItem> ordered) {
  // Candidates are drawn from a small window, so removing from it stays cheap for any library size.
  final window = <MediaItem>[];
  final pending = Queue.of(ordered);
  final result = <MediaItem>[];
  while (window.isNotEmpty || pending.isNotEmpty) {
    while (window.length < _spreadWindow && pending.isNotEmpty) {
      window.add(pending.removeFirst());
    }
    var choice = 0;
    var leastConflict = 1 << 30;
    for (var i = 0; i < window.length && leastConflict > 0; i++) {
      final conflict = _conflict(window[i], result);
      if (conflict < leastConflict) {
        leastConflict = conflict;
        choice = i;
      }
    }
    result.add(window.removeAt(choice));
  }
  return result;
}

int _conflict(MediaItem candidate, List<MediaItem> played) {
  var conflict = 0;
  for (var distance = 1; distance <= min(_artistDistance, played.length); distance++) {
    final other = played[played.length - distance];
    final penalty = 1 << (_artistDistance - distance) * 2;
    if (candidate.artist != null && candidate.artist == other.artist) conflict += 2 * penalty;
    if (candidate.album != null && candidate.album == other.album) conflict += penalty;
  }
  return conflict;
}
