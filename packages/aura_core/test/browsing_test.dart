import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

List<int> ids(PlayQueue queue) => [for (final entry in queue.entries) entry.mediaId];

void main() {
  group('sorting', () {
    final songs = [
      MediaItem(id: 1, file: file('B', artist: 'Zoe', durationMs: 1000), addedAtMs: 5),
      MediaItem(
        id: 2,
        file: file('Ä', artist: 'Ada', album: 'X', track: 2, durationMs: 3000),
        addedAtMs: 9,
      ),
      MediaItem(
        id: 3,
        file: file('C', artist: 'Ada', album: 'X', track: 1, durationMs: 2000),
        addedAtMs: 5,
      ),
      MediaItem(id: 4, file: file('A', durationMs: 1000), addedAtMs: 1),
    ];

    test('songs', () {
      List<int> sorted(SongSort sort) => [for (final song in sortSongs(songs, sort)) song.id];
      expect(sorted(SongSort.title), [4, 2, 1, 3]);
      expect(sorted(SongSort.artist), [3, 2, 1, 4], reason: 'in album order, without an artist last');
      expect(sorted(SongSort.added), [2, 1, 3, 4], reason: 'newest first, equal ones by title');
      expect(sorted(SongSort.duration), [2, 3, 4, 1]);
    });

    test('albums', () {
      final albums = groupItems([
        MediaItem(
          id: 1,
          file: file('a', artist: 'Zoe', album: 'A', year: 1999),
          addedAtMs: 1,
        ),
        MediaItem(
          id: 2,
          file: file('b', artist: 'Ada', album: 'B'),
          addedAtMs: 3,
        ),
        MediaItem(id: 3, file: file('c', album: 'C', year: 2020), addedAtMs: 2),
      ], GroupKind.album);
      List<String?> sorted(AlbumSort sort) => [for (final album in sortAlbums(albums, sort)) album.name];
      expect(sorted(AlbumSort.name), ['A', 'B', 'C']);
      expect(sorted(AlbumSort.artist), ['B', 'A', 'C']);
      expect(sorted(AlbumSort.year), ['C', 'A', 'B']);
      expect(sorted(AlbumSort.added), ['B', 'C', 'A']);
    });
  });

  group('changing the queue', () {
    test('what comes next can be cleared and brought back while playback goes on', () {
      final before = PlayQueue.of([1, 2, 3, 4], startIndex: 1);
      final after = before.clearUpcoming();
      expect(ids(after), [1, 2]);
      expect(after.index, 1);
      expect(after.clearUpcoming(), same(after));
      final undone = after.withIndex(0).undo(before: before, after: after);
      expect(ids(undone), [1, 2, 3, 4]);
      expect(undone.index, 0);
    });

    test('clearing a shuffled queue also clears the order it came from', () {
      final queue = PlayQueue.of([1, 2, 3]).shuffled(ShuffleMode.random, (ids) => ids.reversed.toList());
      expect(ids(queue.clearUpcoming().shuffled(ShuffleMode.off, (ids) => ids)), [1]);
    });

    test('undo leaves a queue alone that has been changed or replaced since', () {
      final before = PlayQueue.of([1, 2, 3]);
      final after = before.remove(1);
      final changed = after.append([9]);
      expect(changed.undo(before: before, after: after), same(changed));
      final other = PlayQueue.of([7, 8]);
      expect(other.undo(before: before, after: after), same(other));
    });

    test('entries of a playlist move among the visible ones, and hidden ones stay', () {
      // 99 stands for a file that is missing.
      const list = [1, 99, 2, 3];
      const shown = [0, 2, 3];
      expect(moveShown(list, shown, 0, 2), [99, 2, 3, 1]);
      expect(moveShown(list, shown, 2, 0), [3, 1, 99, 2]);
      expect(moveShown(list, shown, 0, 1), [99, 2, 1, 3]);
      expect(moveShown(list, shown, 1, 1), [1, 99, 2, 3]);
    });
  });

  test('undo puts entries back and keeps what has changed since', () {
    List<int> undo(List<int> now) => restoreRemoved(now, before: [1, 2, 3, 4], after: [1, 4]);
    expect(undo([1, 4]), [1, 2, 3, 4]);
    expect(undo([1, 4, 5]), [1, 2, 3, 4, 5]);
    expect(undo([4, 1]), [4, 2, 3, 1]);
    expect(undo([]), [2, 3]);
    expect(restoreRemoved([1], before: [1, 1], after: [1]), [1, 1]);
  });

  group('going on with a book', () {
    const hour = 3600000;
    List<MediaItem> parts(MediaKind kind) => [
      for (var i = 0; i < 4; i++)
        MediaItem(
          id: i,
          file: ScannedFile(path: '$i', uri: '$i', title: '$i', durationMs: hour, kind: kind),
        ),
    ];
    ({int index, double progress})? resume(Map<int, MediaStats> stats, [MediaKind kind = MediaKind.audiobook]) =>
        resumePoint(parts(kind), LibrarySnapshot(parts(kind), stats));
    const half = MediaStats(resumePositionMs: hour ~/ 2);
    MediaStats heard(int at) => MediaStats(resumePositionMs: hour, lastPlayedAtMs: at, playCount: 1);

    test('it has to be begun and unfinished', () {
      expect(resume({}), isNull);
      expect(resume({for (var i = 0; i < 4; i++) i: heard(i)}), isNull);
    });

    test('in the middle of a file, or with the file after the last one', () {
      expect(resume({0: heard(1), 1: half}), (index: 1, progress: 1.5 / 4));
      expect(resume({0: heard(1), 1: heard(2)}), (index: 2, progress: 0.5));
      expect(resume({0: half, 1: heard(2)}), (index: 2, progress: 0.5), reason: 'the first part was skipped');
    });

    test('a finished book that is begun again', () {
      expect(resume({0: half, for (var i = 1; i < 4; i++) i: heard(i)}), (index: 0, progress: 0.5 / 4));
    });

    test('a file that was only set back to its start is not finished', () {
      expect(resume({0: heard(1), 1: const MediaStats(lastPlayedAtMs: 2, playCount: 1)}), (index: 1, progress: 0.25));
      expect(resume({0: const MediaStats(lastPlayedAtMs: 2, playCount: 1)}), isNull);
    });

    test('a file heard to its end counts even if most of it was skipped', () {
      expect(resume({0: const MediaStats(resumePositionMs: hour)}), (index: 1, progress: 0.25));
    });

    test('episodes of a podcast stand for themselves', () {
      expect(resume({0: heard(1)}, MediaKind.podcast), isNull);
      expect(resume({2: half}, MediaKind.podcast), (index: 2, progress: 0.5));
    });

    test('music always starts over', () => expect(resume({1: half}, MediaKind.music), isNull));
  });
}
