import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  final items = [
    item(1, 'A', artist: 'Björk', album: 'Eins'),
    item(2, 'B', artist: 'Björk', album: 'Eins'),
    item(3, 'C', artist: 'Cher', album: 'Zwei', durationMs: 60000),
    item(4, 'D'),
  ];

  test('counts what was played and ranks it, without what never was', () {
    final library = LibrarySnapshot(items, const {
      1: MediaStats(playCount: 2),
      2: MediaStats(playCount: 2),
      3: MediaStats(playCount: 3),
      4: MediaStats(skipCount: 5),
    });
    final summary = ListeningSummary.of(
      library,
      artists: groupItems(items, GroupKind.artist),
      albums: groupItems(items, GroupKind.album),
    );
    expect(summary.plays, 7);
    expect(summary.time, const Duration(milliseconds: 4 * 200000 + 3 * 60000));
    expect([for (final (:entry, :plays) in summary.songs) (entry.title, plays)], [('C', 3), ('A', 2), ('B', 2)]);
    expect([for (final (:entry, :plays) in summary.artists) (entry.name, plays)], [('Björk', 4), ('Cher', 3)]);
    expect([for (final (:entry, :plays) in summary.albums) (entry.name, plays)], [('Eins', 4), ('Zwei', 3)]);
  });

  test('new albums appear once, songs without an album by themselves', () {
    MediaItem added(MediaItem item, int at) => MediaItem(id: item.id, file: item.file, addedAtMs: at);
    final library = [added(items[0], 5), added(items[1], 9), added(items[2], 1), added(items[3], 7)];
    final albums = groupItems(library, GroupKind.album);
    List<String> names(int limit) => [
      for (final (:album, :item) in recentlyAdded(library, albums, limit: limit)) album?.name ?? item.title,
    ];
    expect(names(20), ['Eins', 'D', 'Zwei']);
    expect(names(2), ['Eins', 'D']);
  });

  test('letters for the index of a list', () {
    expect(
      [
        for (final name in ['Über', 'zebra', '99 Luftballons', '', null, 'Ёлка', '東京', 'العربية', '…', '🎵', '１'])
          indexLetter(name),
      ],
      ['U', 'Z', '#', '#', '#', isNot('#'), '東', 'ا', '#', '#', '#'],
    );
  });

  test('a random list keeps its order for the day, also when something in it has been played', () {
    const mix = SmartDefinition(NumberRule(NumberField.playCount, max: 0), sort: SmartSort.random);
    final many = [for (var i = 0; i < 40; i++) item(i, '$i')];
    List<int> order(int now, [Map<int, MediaStats> stats = const {}]) => [
      for (final item in mix.evaluate(LibrarySnapshot(many, stats), nowMs: now)) item.id,
    ];
    final today = order(day * 100);
    expect(today, isNot(List.generate(40, (i) => i)));
    expect(order(day * 100 + 5000, const {7: MediaStats(playCount: 1)}), [...today]..remove(7));
    expect(order(day * 101), isNot(today));

    // These two draw the same place on day 100.
    final tied = [
      for (final id in [...List.generate(33, (i) => i + 1), 18630, 46694]) item(id, '$id'),
    ];
    for (final list in [tied, tied.where((item) => item.id != 23), tied.reversed]) {
      final ids = [for (final item in mix.evaluate(LibrarySnapshot(list.toList()), nowMs: day * 100)) item.id];
      expect(ids.indexOf(18630), lessThan(ids.indexOf(46694)));
    }
  });
}
