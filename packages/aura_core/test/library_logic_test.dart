import 'dart:convert';

import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  group('scan', () {
    test('unchanged library needs no work', () {
      expect(planScan([item(1, 'A'), item(2, 'B')], [file('A'), file('B')]).isEmpty, isTrue);
    });

    test('detects added, changed, moved and missing files', () {
      final moved = file('B', path: 'Archive/B.mp3');
      final retagged = file('A', artist: 'New');
      final plan = planScan([item(1, 'A'), item(2, 'B'), item(3, 'C')], [retagged, moved, file('D')]);
      expect(plan.added, [file('D')]);
      expect(plan.updated, {1: retagged, 2: moved});
      expect(plan.missing, [3]);
    });

    test('does not guess ambiguous moves', () {
      final gone = [
        for (final id in [1, 2])
          MediaItem(
            id: id,
            file: file('X', path: '$id/X.mp3'),
          ),
      ];
      final plan = planScan(gone, [file('X', path: '3/X.mp3')]);
      expect(plan.added, hasLength(1));
      expect(plan.missing, [1, 2]);
    });

    test('missing files return', () {
      final gone = MediaItem(id: 1, file: file('A'), missing: true);
      expect(planScan([gone], [file('A')]).updated.keys, [1]);
      expect(planScan([gone], []).isEmpty, isTrue);
    });
  });

  group('grouping', () {
    test('samplers stay one album, equal titles of different artists do not', () {
      MediaItem track(int id, String folder, String artist, [String? albumArtist]) => MediaItem(
        id: id,
        file: file('T$id', artist: artist, album: 'Greatest Hits', albumArtist: albumArtist, path: '$folder/$id.mp3'),
      );
      final groups = groupItems([
        track(1, 's', 'A'), track(2, 's', 'B'), track(3, 'x', 'C', 'C'), track(4, 'y', 'D', 'D'), //
      ], GroupKind.album);
      expect(
        groups.map((g) => g.items.map((i) => i.id).toList()),
        unorderedEquals([
          [1, 2],
          [3],
          [4],
        ]),
      );
    });

    test('albums follow disc and track number, nameless groups come last', () {
      MediaItem track(int id, int? disc, int number) => MediaItem(
        id: id,
        file: file('T$id', album: 'X', track: number, disc: disc),
      );
      final groups = groupItems([item(9, 'Loose'), track(1, 2, 1), track(2, null, 2), track(3, 1, 1)], GroupKind.album);
      expect(groups.map((g) => g.name), ['X', null]);
      expect(groups.first.items.map((i) => i.id), [3, 2, 1]);
    });
  });

  group('smart playlists', () {
    const now = 1000 * day;
    List<int> ids(Rule rule, List<MediaItem> items, [Map<int, MediaStats> stats = const {}]) => [
      for (final i in SmartDefinition(rule).evaluate(LibrarySnapshot(items, stats), nowMs: now)) i.id,
    ];

    test('rules combine and missing values never match', () {
      final items = [
        item(1, 'A', artist: 'Müller', year: 2005),
        item(2, 'B', artist: 'Other', year: 2010),
        item(3, 'C', artist: 'Müller'),
      ];
      const decade = NumberRule(NumberField.year, min: 2000, max: 2009);
      final artist = TextRule(TextTag.artist, 'muller');
      expect(ids(RuleGroup([decade, artist]), items), [1]);
      expect(ids(RuleGroup([decade, artist], matchAll: false), items), [1, 3]);
      expect(ids(const NumberRule(NumberField.year, max: 2009), items), [1]);
    });

    test('forgotten means played long ago, not never', () {
      expect(
        ids(
          Mix.forgotten.definition.rule,
          [item(1, 'A'), item(2, 'B'), item(3, 'C')],
          const {1: MediaStats(lastPlayedAtMs: now - 200 * day), 2: MediaStats(lastPlayedAtMs: now)},
        ),
        [1],
      );
    });

    test('short trip fits its budget and honours exclusions', () {
      final items = [for (var i = 1; i <= 30; i++) item(i, 'T$i', durationMs: i * 60000)];
      final library = LibrarySnapshot(items, const {1: MediaStats(excluded: true)});
      final trip = Mix.shortTrip.definition.evaluate(library, nowMs: now);
      expect(trip, isNotEmpty);
      expect(trip.fold(0, (sum, i) => sum + i.file.durationMs), lessThanOrEqualTo(20 * 60000));
      expect(trip.map((i) => i.id), isNot(contains(1)));
    });

    test('definitions survive JSON', () {
      final definition = SmartDefinition(
        RuleGroup([
          TextRule(TextTag.genre, 'Jazz'),
          const NumberRule(NumberField.rating, min: 3),
          const DateRule(DateField.lastPlayed, days: 9, within: false),
          const FlagRule(FlagField.lossless, value: false),
        ], matchAll: false),
        sort: SmartSort.random,
        maxMinutes: 5,
      );
      final json = jsonEncode(definition.toJson());
      final decoded = SmartDefinition.fromJson(jsonDecode(json) as Map<String, Object?>);
      expect(jsonEncode(decoded.toJson()), json);
      expect(() => Rule.fromJson({'type': 'nope'}), throwsFormatException);
    });
  });
}
