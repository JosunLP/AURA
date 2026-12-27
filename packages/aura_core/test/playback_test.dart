import 'dart:convert';
import 'dart:math';

import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

List<int> ids(PlayQueue queue) => [for (final entry in queue.entries) entry.mediaId];
List<int> reversed(List<int> ids) => ids.reversed.toList();

void main() {
  group('queue', () {
    test('shuffle keeps the current entry and is reversible', () {
      final shuffled = PlayQueue.of([1, 2, 3, 4], startIndex: 2).shuffled(ShuffleMode.random, reversed);
      expect(ids(shuffled), [3, 4, 2, 1]);
      expect(shuffled.current?.mediaId, 3);
      final restored = shuffled.withIndex(1).shuffled(ShuffleMode.off, reversed);
      expect(ids(restored), [1, 2, 3, 4]);
      expect(restored.current?.mediaId, 4);
    });

    test('duplicates keep their identity', () {
      final queue = PlayQueue.of([7, 7, 8], startIndex: 1).shuffled(ShuffleMode.random, reversed);
      expect(ids(queue), [7, 8, 7]);
      expect({for (final entry in queue.entries) entry.uid}, hasLength(3));
      expect(queue.shuffled(ShuffleMode.off, reversed).index, 1);
    });

    test('editing never interrupts the current entry', () {
      var queue = PlayQueue.of([1, 2, 3], startIndex: 1).playNext([9]).append([10]);
      expect(ids(queue), [1, 2, 9, 3, 10]);
      queue = queue.move(0, 4);
      expect(ids(queue), [2, 9, 3, 10, 1]);
      queue = queue.move(0, 2);
      expect(queue.current?.mediaId, 2);
      expect(queue.remove(queue.current!.uid).entries, hasLength(5));
      queue = queue.remove(queue.entries.first.uid);
      expect(queue.current?.mediaId, 2);
    });

    test('next index and empty queue', () {
      final queue = PlayQueue.of([1, 2], startIndex: 1);
      expect(queue.nextIndex(QueueRepeat.off), isNull);
      expect(queue.nextIndex(QueueRepeat.all), 0);
      expect(PlayQueue.empty.nextIndex(QueueRepeat.all), isNull);
      expect(PlayQueue.empty.playNext([5]).current?.mediaId, 5);
    });

    test('survives JSON including the unshuffled order', () {
      final queue = PlayQueue.of([1, 2, 3]).shuffled(ShuffleMode.random, reversed);
      final json = jsonEncode(queue.toJson());
      final decoded = PlayQueue.fromJson(jsonDecode(json) as Map<String, Object?>);
      expect(jsonEncode(decoded.toJson()), json);
      expect(ids(decoded.shuffled(ShuffleMode.off, reversed)), [1, 2, 3]);
    });
  });

  group('smart shuffle', () {
    test('is a permutation without excluded items and spreads artists', () {
      final items = [for (var i = 1; i <= 200; i++) item(i, 'T$i', artist: 'A${i % 8}', album: 'B${i % 20}')];
      final library = LibrarySnapshot(items, const {5: MediaStats(excluded: true)});
      final result = smartShuffle(items, library, nowMs: 0, random: Random(1));
      expect(
        result.map((i) => i.id),
        unorderedEquals([
          for (var i = 1; i <= 200; i++)
            if (i != 5) i,
        ]),
      );
      final repeats = [
        for (var i = 1; i < result.length; i++)
          if (result[i].artist == result[i - 1].artist) i,
      ];
      expect(repeats.length, lessThanOrEqualTo(2));
    });

    test('prefers the unheard but never starves anyone', () {
      const now = 100 * day;
      const heard = MediaStats(playCount: 30, skipCount: 10, lastPlayedAtMs: now);
      final items = [for (var i = 1; i <= 20; i++) item(i, 'T$i')];
      final random = Random(42);
      double averagePosition(ShuffleWeights weights) {
        var sum = 0;
        for (var i = 0; i < 400; i++) {
          sum += smartShuffle(
            items,
            LibrarySnapshot(items, const {1: heard}),
            nowMs: now,
            weights: weights,
            random: random,
          ).indexWhere((item) => item.id == 1);
        }
        return sum / 400;
      }

      const off = ShuffleWeights(avoidRecent: 0, avoidFrequent: 0, avoidSkipped: 0, preferFavorites: 0);
      const full = ShuffleWeights(avoidRecent: 1, avoidFrequent: 1, avoidSkipped: 1, preferFavorites: 1);
      expect(averagePosition(const ShuffleWeights()), greaterThan(14));
      expect(averagePosition(off), inInclusiveRange(8, 11), reason: 'all weights off is a plain shuffle');
      expect(shuffleWeight(heard, now, full), greaterThan(0));
    });
  });

  test('listening rules', () {
    const s = Duration(seconds: 1);
    expect(resumeRewind(s * 59), Duration.zero);
    expect(resumeRewind(s * 60), s * 3);
    expect(resumeRewind(const Duration(days: 2)), s * 20);
    expect(remainingTime(s * 40, s * 100, 1.5), s * 40);
    expect(startPosition(MediaKind.music, s * 50, s * 200), Duration.zero);
    expect(startPosition(MediaKind.audiobook, s * 50, s * 200), s * 50);
    expect(startPosition(MediaKind.audiobook, s * 199, s * 200), Duration.zero, reason: 'finished books restart');
    expect(countsAsPlayed(s * 240, s * 3600), isTrue);
    expect(countsAsSkipped(s * 5, s * 200), isTrue);
    expect(countsAsSkipped(s * 6, s * 10), isFalse, reason: 'short jingle heard past half');
    expect(sleepFade(s * 10), 0.5);
  });
}
