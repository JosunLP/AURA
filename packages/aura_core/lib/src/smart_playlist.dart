import 'dart:math';

import 'grouping.dart';
import 'media.dart';
import 'text_folding.dart';

// Enum names and JSON keys below are part of the storage and backup format: never rename them.

enum TextTag { title, artist, album, genre, composer, folder }

enum NumberField { year, rating, playCount, skipCount, durationSeconds }

enum DateField { added, lastPlayed }

enum FlagField { favorite, lossless }

/// One criterion of a smart playlist.
sealed class Rule {
  const Rule();

  /// Throws [FormatException] or [ArgumentError] for anything that is not a known rule.
  factory Rule.fromJson(Map<String, Object?> json) => switch (json) {
    {'type': 'text', 'field': final String field, 'contains': final String text} => TextRule(
      TextTag.values.byName(field),
      text,
    ),
    {'type': 'number', 'field': final String field} => NumberRule(
      NumberField.values.byName(field),
      min: json['min'] as int?,
      max: json['max'] as int?,
    ),
    {'type': 'date', 'field': final String field, 'days': final int days, 'within': final bool within} => DateRule(
      DateField.values.byName(field),
      days: days,
      within: within,
    ),
    {'type': 'flag', 'field': final String field, 'value': final bool value} => FlagRule(
      FlagField.values.byName(field),
      value: value,
    ),
    {'type': 'group', 'matchAll': final bool all, 'rules': final List<Object?> rules} => RuleGroup([
      for (final rule in rules) Rule.fromJson(rule! as Map<String, Object?>),
    ], matchAll: all),
    _ => throw FormatException('Unknown rule', json),
  };

  Map<String, Object?> toJson();

  bool matches(MediaItem item, MediaStats stats, int nowMs);
}

final class TextRule extends Rule {
  TextRule(this.field, this.contains);

  final TextTag field;
  final String contains;
  late final String _needle = fold(contains);

  @override
  bool matches(MediaItem item, MediaStats stats, int nowMs) {
    final text = switch (field) {
      TextTag.title => item.title,
      TextTag.artist => item.artist,
      TextTag.album => item.album,
      TextTag.genre => item.file.genre,
      TextTag.composer => item.file.composer,
      TextTag.folder => item.file.folder,
    };
    return text != null && fold(text).contains(_needle);
  }

  @override
  Map<String, Object?> toJson() => {'type': 'text', 'field': field.name, 'contains': contains};
}

/// Inclusive on both ends. A missing value (e.g. no year tag) never matches.
final class NumberRule extends Rule {
  const NumberRule(this.field, {this.min, this.max});

  final NumberField field;
  final int? min;
  final int? max;

  @override
  bool matches(MediaItem item, MediaStats stats, int nowMs) {
    final value = switch (field) {
      NumberField.year => item.file.year,
      NumberField.rating => stats.rating,
      NumberField.playCount => stats.playCount,
      NumberField.skipCount => stats.skipCount,
      NumberField.durationSeconds => item.file.durationMs ~/ 1000,
    };
    return value != null && value >= (min ?? value) && value <= (max ?? value);
  }

  @override
  Map<String, Object?> toJson() => {'type': 'number', 'field': field.name, 'min': ?min, 'max': ?max};
}

/// [within] the last [days], or longer ago than that. Never having happened does not count as long ago.
final class DateRule extends Rule {
  const DateRule(this.field, {required this.days, this.within = true});

  final DateField field;
  final int days;
  final bool within;

  @override
  bool matches(MediaItem item, MediaStats stats, int nowMs) {
    final date = switch (field) {
      DateField.added => item.addedAtMs,
      DateField.lastPlayed => stats.lastPlayedAtMs,
    };
    return date != null && (nowMs - date <= days * Duration.millisecondsPerDay) == within;
  }

  @override
  Map<String, Object?> toJson() => {'type': 'date', 'field': field.name, 'days': days, 'within': within};
}

final class FlagRule extends Rule {
  const FlagRule(this.field, {this.value = true});

  final FlagField field;
  final bool value;

  @override
  bool matches(MediaItem item, MediaStats stats, int nowMs) =>
      value ==
      switch (field) {
        FlagField.favorite => stats.favorite,
        FlagField.lossless => item.isLossless,
      };

  @override
  Map<String, Object?> toJson() => {'type': 'flag', 'field': field.name, 'value': value};
}

final class RuleGroup extends Rule {
  const RuleGroup(this.rules, {this.matchAll = true});

  final List<Rule> rules;
  final bool matchAll;

  @override
  bool matches(MediaItem item, MediaStats stats, int nowMs) => matchAll
      ? rules.every((rule) => rule.matches(item, stats, nowMs))
      : rules.any((rule) => rule.matches(item, stats, nowMs));

  @override
  Map<String, Object?> toJson() => {
    'type': 'group',
    'matchAll': matchAll,
    'rules': [for (final rule in rules) rule.toJson()],
  };
}

enum SmartSort { title, recentlyAdded, mostPlayed, leastRecentlyPlayed, rating, random }

final class SmartDefinition {
  const SmartDefinition(this.rule, {this.sort = SmartSort.title, this.maxItems, this.maxMinutes});

  factory SmartDefinition.fromJson(Map<String, Object?> json) => SmartDefinition(
    Rule.fromJson(json['rule']! as Map<String, Object?>),
    sort: SmartSort.values.byName(json['sort']! as String),
    maxItems: json['maxItems'] as int?,
    maxMinutes: json['maxMinutes'] as int?,
  );

  final Rule rule;
  final SmartSort sort;
  final int? maxItems;
  final int? maxMinutes;

  Map<String, Object?> toJson() => {
    'rule': rule.toJson(),
    'sort': sort.name,
    'maxItems': ?maxItems,
    'maxMinutes': ?maxMinutes,
  };

  List<MediaItem> evaluate(LibrarySnapshot library, {required int nowMs, Random? random}) {
    var matches = [
      for (final item in library.items)
        // A mix is for listening; videos have a place of their own.
        if (item.file.kind != MediaKind.video)
          if (library.statsOf(item.id) case final stats when !stats.excluded && rule.matches(item, stats, nowMs)) item,
    ];
    int Function(MediaItem, MediaItem) descending(int Function(MediaItem) key) =>
        (a, b) => key(b).compareTo(key(a));
    switch (sort) {
      case SmartSort.title:
        matches = sortedByTitle(matches);
      case SmartSort.recentlyAdded:
        matches.sort(descending((item) => item.addedAtMs));
      case SmartSort.mostPlayed:
        matches.sort(descending((item) => library.statsOf(item.id).playCount));
      case SmartSort.leastRecentlyPlayed:
        matches.sort(descending((item) => -(library.statsOf(item.id).lastPlayedAtMs ?? 0)));
      case SmartSort.rating:
        matches.sort(descending((item) => library.statsOf(item.id).rating));
      case SmartSort.random:
        if (random == null) {
          // Evaluated again whenever something is played. The order must not change under the listener's finger, so it
          // depends on nothing but the item and the day.
          final day = nowMs ~/ Duration.millisecondsPerDay;
          final places = {for (final item in matches) item.id: Random(item.id * 100003 + day).nextInt(1 << 32)};
          matches.sort((a, b) {
            final place = places[a.id]!.compareTo(places[b.id]!);
            return place != 0 ? place : a.id.compareTo(b.id);
          });
        } else {
          matches.shuffle(random);
        }
    }
    return _limit(matches);
  }

  List<MediaItem> _limit(List<MediaItem> items) {
    if (maxItems == null && maxMinutes == null) return items;
    var budgetMs = (maxMinutes ?? 1 << 30) * Duration.millisecondsPerMinute;
    final result = <MediaItem>[];
    for (final item in items) {
      if (maxItems != null && result.length >= maxItems!) break;
      // Skip what no longer fits instead of stopping, so a long track cannot end the list early.
      if (item.file.durationMs > budgetMs) continue;
      budgetMs -= item.file.durationMs;
      result.add(item);
    }
    return result;
  }
}

final class SmartPlaylist {
  const SmartPlaylist({required this.id, required this.name, required this.definition});

  final int id;
  final String name;
  final SmartDefinition definition;
}

/// Built-in mixes; the UI supplies the localized names.
enum Mix {
  newMusic(SmartDefinition(DateRule(DateField.added, days: 30), sort: SmartSort.recentlyAdded, maxItems: 200)),
  favorites(SmartDefinition(FlagRule(FlagField.favorite))),
  mostPlayed(SmartDefinition(NumberRule(NumberField.playCount, min: 1), sort: SmartSort.mostPlayed, maxItems: 100)),
  forgotten(
    SmartDefinition(
      DateRule(DateField.lastPlayed, days: 180, within: false),
      sort: SmartSort.leastRecentlyPlayed,
      maxItems: 200,
    ),
  ),
  undiscovered(SmartDefinition(NumberRule(NumberField.playCount, max: 0))),
  topRated(SmartDefinition(NumberRule(NumberField.rating, min: 4), sort: SmartSort.rating)),
  lossless(SmartDefinition(FlagRule(FlagField.lossless))),
  shortTrip(SmartDefinition(NumberRule(NumberField.durationSeconds, min: 1), sort: SmartSort.random, maxMinutes: 20));

  const Mix(this.definition);

  final SmartDefinition definition;
}
