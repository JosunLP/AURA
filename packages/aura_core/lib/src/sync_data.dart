import 'dart:convert';
import 'dart:math';

import 'package:collection/collection.dart';

import 'media.dart';
import 'text_folding.dart';

typedef JsonMap = Map<String, Object?>;

/// What recognises a file on another device, where it may lie elsewhere.
String syncKey(ScannedFile file) =>
    [fold(file.artist ?? ''), fold(file.album ?? ''), fold(file.title), '${file.trackNumber ?? ''}'].join('|');

/// What several devices share, as it is on one of them. Files go by their [syncKey].
final class SyncData {
  const SyncData({
    this.media = const {},
    this.bookmarks = const {},
    this.playlists = const {},
    this.smartPlaylists = const {},
    this.settings = const {},
  });

  /// Throws a [FormatException] if [content] is something else, or from a version that may mean something else by it.
  factory SyncData.decode(String content) {
    try {
      final json = jsonDecode(content) as JsonMap;
      if (json['format'] != _format || json['version'] != 1) throw const FormatException('Not for this version');
      return SyncData.fromJson(json);
      // Wrongly typed content surfaces like this.
      // ignore: avoid_catching_errors
    } on TypeError {
      throw const FormatException('Damaged');
    }
  }

  factory SyncData.fromJson(JsonMap json) {
    JsonMap object(String key) => json[key]! as JsonMap;
    return SyncData(
      media: {
        for (final MapEntry(:key, :value) in object('media').entries)
          key: {
            for (final MapEntry(key: name, :value) in (value! as JsonMap).entries)
              // Whatever a later version adds is kept as it is.
              name: _flags.contains(name)
                  ? value! as bool
                  : _numbers.contains(name)
                  ? max(0, value! as int)
                  : value,
          },
      },
      bookmarks: {
        for (final MapEntry(:key, :value) in object('bookmarks').entries)
          key: {
            for (final MapEntry(key: position, value: name) in (value! as JsonMap).entries)
              '${max(0, int.parse(position))}': name! as String,
          },
      },
      playlists: {
        for (final MapEntry(:key, :value) in object('playlists').entries) key: (value! as List).cast<String>().toList(),
      },
      smartPlaylists: object('smartPlaylists').map((key, value) => MapEntry(key, value! as JsonMap)),
      settings: object('settings'),
    );
  }

  static const _format = 'aura-sync';
  static const _flags = {'favorite', 'excluded'};
  static const _numbers = {'rating', 'playCount', 'skipCount', 'lastPlayedAtMs', 'resumePositionMs'};
  static const _counts = {'playCount', 'skipCount'};

  /// Only what differs from the default.
  final Map<String, JsonMap> media;

  /// Names by position in milliseconds.
  final Map<String, Map<String, String>> bookmarks;
  final Map<String, List<String>> playlists;
  final Map<String, JsonMap> smartPlaylists;
  final JsonMap settings;

  JsonMap toJson() => {
    'format': _format,
    'version': 1,
    'media': media,
    'bookmarks': bookmarks,
    'playlists': playlists,
    'smartPlaylists': smartPlaylists,
    'settings': settings,
  };

  String encode() => jsonEncode(toJson());

  /// Brings together what two devices made of [base]. Where both changed the same thing, [theirs] wins, unless both
  /// can be had.
  static SyncData merge({required SyncData base, required SyncData ours, required SyncData theirs}) => SyncData(
    media: _mergeMaps(base.media, ours.media, theirs.media, _mergeStats),
    bookmarks: _mergeMaps(
      base.bookmarks,
      ours.bookmarks,
      theirs.bookmarks,
      (base, ours, theirs) => _mergeMaps(base ?? const {}, ours ?? const {}, theirs ?? const {}, _either),
    ),
    playlists: _mergeMaps(base.playlists, ours.playlists, theirs.playlists, _mergeLists),
    smartPlaylists: _mergeMaps(base.smartPlaylists, ours.smartPlaylists, theirs.smartPlaylists, _either),
    settings: _mergeMaps(base.settings, ours.settings, theirs.settings, _either),
  );

  static const _same = DeepCollectionEquality();

  /// What only one side changed is taken from there; [both] decides the rest. `null` means that there is nothing.
  static Map<String, T> _mergeMaps<T>(
    Map<String, T> base,
    Map<String, T> ours,
    Map<String, T> theirs,
    T? Function(T? base, T? ours, T? theirs) both,
  ) {
    final result = <String, T>{};
    for (final key in {...theirs.keys, ...ours.keys}) {
      final (before, our, their) = (base[key], ours[key], theirs[key]);
      final merged = _same.equals(our, before)
          ? their
          : _same.equals(their, before)
          ? our
          : both(before, our, their);
      if (merged != null) result[key] = merged;
    }
    return result;
  }

  static T? _either<T>(T? base, T? ours, T? theirs) => theirs ?? ours;

  static JsonMap? _mergeStats(JsonMap? base, JsonMap? ours, JsonMap? theirs) {
    final (our, their) = (ours ?? const {}, theirs ?? const {});
    int number(JsonMap? stats, String key) => stats?[key] as int? ?? 0;
    final merged = _mergeMaps<Object?>(base ?? const {}, our, their, (_, a, b) => b ?? a);
    for (final key in _counts) {
      if (our[key] == base?[key] || their[key] == base?[key]) continue;
      merged[key] = base == null
          ? max(number(our, key), number(their, key))
          : max(0, number(our, key) + number(their, key) - number(base, key));
    }
    if (our['lastPlayedAtMs'] != null && their['lastPlayedAtMs'] != null) {
      merged['lastPlayedAtMs'] = max(number(our, 'lastPlayedAtMs'), number(their, 'lastPlayedAtMs'));
      // Where somebody stopped is a matter of who listened last.
      final last = number(our, 'lastPlayedAtMs') > number(their, 'lastPlayedAtMs') ? our : their;
      if (our['resumePositionMs'] != base?['resumePositionMs'] &&
          their['resumePositionMs'] != base?['resumePositionMs']) {
        merged['resumePositionMs'] = number(last, 'resumePositionMs');
      }
    }
    merged.removeWhere((_, value) => value == null || value == 0 || value == false);
    return merged.isEmpty ? null : merged;
  }

  /// Their list, with what we added and without what we removed. A list that one side deleted survives a change.
  static List<String>? _mergeLists(List<String>? base, List<String>? ours, List<String>? theirs) {
    if (ours == null || theirs == null) return theirs ?? ours;
    final before = base ?? const [];
    final added = [...ours];
    before.forEach(added.remove);
    final removed = [...before];
    ours.forEach(removed.remove);
    final result = [...theirs];
    removed.forEach(result.remove);
    // Both may have added the same.
    final alreadyAdded = [...result];
    before.forEach(alreadyAdded.remove);
    return [...result, ...added.whereNot(alreadyAdded.contains)];
  }
}
