import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

import 'database.dart';
import 'media.dart';
import 'play_queue.dart';
import 'scan_planner.dart';
import 'settings.dart';
import 'smart_playlist.dart';
import 'sound_analysis.dart';
import 'sync_data.dart';

final class Playlist {
  const Playlist({required this.id, required this.name, required this.mediaIds});

  final int id;
  final String name;

  /// May contain ids of files that are currently missing.
  final List<int> mediaIds;
}

/// What is remembered of a [SoundAnalysis].
final class SoundFacts {
  const SoundFacts({required this.modifiedAtMs, required this.bpm, required this.features});

  final int modifiedAtMs;
  final double? bpm;
  final Float32List features;
}

final class InvalidBackupException implements Exception {
  const InvalidBackupException(this.message);

  final String message;

  @override
  String toString() => 'InvalidBackupException: $message';
}

/// Single access point to stored data.
final class LibraryRepository {
  LibraryRepository(QueryExecutor executor, {this._clock = DateTime.now}) : _db = AuraDatabase(executor);

  static const _settingsKey = 'app_settings';
  static const _sessionKey = 'playback_session';
  static const _backupFormat = 'aura-backup';
  static const _backupVersion = 1;

  final AuraDatabase _db;
  final DateTime Function() _clock;

  int get _now => _clock().millisecondsSinceEpoch;

  Future<void> close() => _db.close();

  // ---- Reading

  Stream<List<MediaItem>> watchItems() =>
      (_db.select(_db.mediaItems)..where((t) => t.missing.not())).watch().map((rows) => rows.map(_toItem).toList());

  Stream<Map<int, MediaStats>> watchStats() =>
      _db.select(_db.mediaStatsTable).watch().map((rows) => {for (final row in rows) row.mediaId: _toStats(row)});

  Stream<List<Playlist>> watchPlaylists() {
    final query = _db.select(_db.playlists).join([
      leftOuterJoin(_db.playlistItems, _db.playlistItems.playlistId.equalsExp(_db.playlists.id)),
    ])..orderBy([OrderingTerm.asc(_db.playlists.name.lower()), OrderingTerm.asc(_db.playlistItems.position)]);
    return query.watch().map((rows) {
      final lists = <int, Playlist>{};
      for (final row in rows) {
        final list = row.readTable(_db.playlists);
        final playlist = lists[list.id] ??= Playlist(id: list.id, name: list.name, mediaIds: []);
        final item = row.readTableOrNull(_db.playlistItems);
        if (item != null) playlist.mediaIds.add(item.mediaId);
      }
      return lists.values.toList();
    });
  }

  Stream<List<SmartPlaylist>> watchSmartPlaylists() =>
      (_db.select(_db.smartPlaylists)..orderBy([(t) => OrderingTerm.asc(t.name.lower())])).watch().map(
        (rows) => [
          for (final row in rows)
            if (_decode(row.definition, SmartDefinition.fromJson) case final definition?)
              SmartPlaylist(id: row.id, name: row.name, definition: definition),
        ],
      );

  Stream<AppSettings> watchSettings() => (_db.select(
    _db.settings,
  )..where((t) => t.key.equals(_settingsKey))).watchSingleOrNull().map((row) => _toSettings(row?.value));

  Future<PlaybackSession?> loadSession() async => _decode(await _readSetting(_sessionKey), PlaybackSession.fromJson);

  // ---- Library

  /// [found] must be a complete listing: files absent from it are treated as gone. It is one of the files on this
  /// device, or of those on a server whose path begins with [within].
  Future<ScanPlan> applyScan(List<ScannedFile> found, {String? within}) => _db.transaction(() async {
    final known = [
      for (final row in await _db.select(_db.mediaItems).get())
        if (_toItem(row) case final item when within == null ? !item.file.isRemote : item.file.path.startsWith(within))
          item,
    ];
    final plan = planScan(known, found);
    final addedAt = _now;
    await _db.batch((batch) {
      for (final id in plan.missing) {
        batch.update(_db.mediaItems, const MediaItemsCompanion(missing: Value(true)), where: (t) => t.id.equals(id));
      }
      for (final MapEntry(key: id, value: file) in plan.updated.entries) {
        batch.update(_db.mediaItems, _toRow(file).copyWith(missing: const Value(false)), where: (t) => t.id.equals(id));
      }
      batch.insertAll(_db.mediaItems, [
        for (final file in plan.added) _toRow(file).copyWith(addedAtMs: Value(addedAt)),
      ]);
    });
    return plan;
  });

  /// More became known about [files] that are in the library already. Those that have left it are ignored.
  Future<void> updateFiles(List<ScannedFile> files) => _db.batch((batch) {
    for (final file in files) {
      batch.update(_db.mediaItems, _toRow(file), where: (t) => t.path.equals(file.path));
    }
  });

  /// How long the file really is, as opposed to what could be told without all of it.
  Future<void> saveDuration(int id, Duration duration) => (_db.update(
    _db.mediaItems,
  )..where((t) => t.id.equals(id))).write(MediaItemsCompanion(durationMs: Value(duration.inMilliseconds)));

  // ---- What the files sound like

  Stream<Map<int, SoundFacts>> watchSoundFacts() {
    final a = _db.analyses;
    final query = _db.selectOnly(a)..addColumns([a.mediaId, a.modifiedAtMs, a.bpm, a.features]);
    return query.watch().map(
      (rows) => {
        for (final row in rows)
          row.read(a.mediaId)!: SoundFacts(
            modifiedAtMs: row.read(a.modifiedAtMs)!,
            bpm: row.read(a.bpm),
            // A copy, because the bytes need not begin where numbers may.
            features: Uint8List.fromList(row.read(a.features)!).buffer.asFloat32List(),
          ),
      },
    );
  }

  /// `null` if there is none, or if the file has changed since.
  Future<Uint8List?> loadWaveform(MediaItem item) async {
    final row = await (_db.select(
      _db.analyses,
    )..where((t) => t.mediaId.equals(item.id) & t.modifiedAtMs.equals(item.file.modifiedAtMs))).getSingleOrNull();
    return row?.waveform;
  }

  Future<void> saveAnalysis(MediaItem item, SoundAnalysis analysis) => _db
      .into(_db.analyses)
      .insertOnConflictUpdate(
        AnalysisRow(
          mediaId: item.id,
          modifiedAtMs: item.file.modifiedAtMs,
          bpm: analysis.bpm,
          waveform: analysis.waveform,
          features: analysis.features.buffer.asUint8List(),
        ),
      );

  Future<void> setFavorite(int id, bool favorite) =>
      _updateStats(id, MediaStatsTableCompanion(favorite: Value(favorite)));

  Future<void> setFavorites(Iterable<int> ids, bool favorite) => _db.transaction(() async {
    for (final id in ids) {
      await setFavorite(id, favorite);
    }
  });

  Future<void> setRating(int id, int rating) =>
      _updateStats(id, MediaStatsTableCompanion(rating: Value(rating.clamp(0, 5))));

  Future<void> setExcluded(int id, bool excluded) =>
      _updateStats(id, MediaStatsTableCompanion(excluded: Value(excluded)));

  // ---- Listening; nothing here is stored in private mode

  Future<void> recordPlay(int id) => _recordListening(
    id,
    MediaStatsTableCompanion.custom(
      playCount: _db.mediaStatsTable.playCount + const Constant(1),
      lastPlayedAtMs: Variable(_now),
    ),
  );

  Future<void> recordSkip(int id) => _recordListening(
    id,
    MediaStatsTableCompanion.custom(skipCount: _db.mediaStatsTable.skipCount + const Constant(1)),
  );

  Future<void> saveProgress(int id, Duration position) =>
      _recordListening(id, MediaStatsTableCompanion(resumePositionMs: Value(position.inMilliseconds)));

  /// The queue reveals what was heard, so private mode does not store it either.
  Future<void> saveSession(PlaybackSession session) => _db.transaction(() async {
    if (!(await _readSettings()).privateMode) await _writeSetting(_sessionKey, session.toJson());
  });

  Future<void> clearHistory() => _db.transaction(() async {
    await _db
        .update(_db.mediaStatsTable)
        .write(
          const MediaStatsTableCompanion(
            playCount: Value(0),
            skipCount: Value(0),
            lastPlayedAtMs: Value(null),
            resumePositionMs: Value(0),
          ),
        );
    await (_db.delete(_db.settings)..where((t) => t.key.equals(_sessionKey))).go();
  });

  // ---- Bookmarks

  Stream<List<Bookmark>> watchBookmarks(int mediaId) =>
      (_db.select(_db.bookmarks)
            ..where((t) => t.mediaId.equals(mediaId))
            ..orderBy([(t) => OrderingTerm.asc(t.positionMs)]))
          .watch()
          .map(
            (rows) => [
              for (final row in rows)
                Bookmark(
                  id: row.id,
                  mediaId: row.mediaId,
                  position: Duration(milliseconds: row.positionMs),
                  name: row.name,
                ),
            ],
          );

  /// Marking the same position twice changes nothing.
  Future<void> addBookmark(int mediaId, Duration position, {String name = ''}) => _db
      .into(_db.bookmarks)
      .insert(
        BookmarksCompanion.insert(mediaId: mediaId, positionMs: position.inMilliseconds, name: Value(name)),
        mode: InsertMode.insertOrIgnore,
      );

  Future<void> renameBookmark(int id, String name) =>
      (_db.update(_db.bookmarks)..where((t) => t.id.equals(id))).write(BookmarksCompanion(name: Value(name)));

  Future<void> deleteBookmark(int id) => (_db.delete(_db.bookmarks)..where((t) => t.id.equals(id))).go();

  // ---- Playlists

  Future<int> createPlaylist(String name, [List<int> mediaIds = const []]) => _db.transaction(() async {
    final id = await _db.into(_db.playlists).insert(PlaylistsCompanion.insert(name: name, createdAtMs: _now));
    await _append(id, 0, mediaIds);
    return id;
  });

  Future<void> renamePlaylist(int id, String name) =>
      (_db.update(_db.playlists)..where((t) => t.id.equals(id))).write(PlaylistsCompanion(name: Value(name)));

  Future<void> deletePlaylist(int id) => (_db.delete(_db.playlists)..where((t) => t.id.equals(id))).go();

  Future<void> addToPlaylist(int id, List<int> mediaIds) => _db.transaction(() async {
    final last = _db.playlistItems.position.max();
    final query = _db.selectOnly(_db.playlistItems)
      ..addColumns([last])
      ..where(_db.playlistItems.playlistId.equals(id));
    await _append(id, ((await query.getSingle()).read(last) ?? -1) + 1, mediaIds);
  });

  Future<void> setPlaylistItems(int id, List<int> mediaIds) => _db.transaction(() async {
    await (_db.delete(_db.playlistItems)..where((t) => t.playlistId.equals(id))).go();
    await _append(id, 0, mediaIds);
  });

  /// Takes back that [before] became [after], and keeps what has been changed since.
  Future<void> undoRemoval(int id, {required List<int> before, required List<int> after}) => _db.transaction(() async {
    if (await (_db.select(_db.playlists)..where((t) => t.id.equals(id))).getSingleOrNull() == null) return;
    final rows =
        await (_db.select(_db.playlistItems)
              ..where((t) => t.playlistId.equals(id))
              ..orderBy([(t) => OrderingTerm.asc(t.position)]))
            .get();
    await setPlaylistItems(id, restoreRemoved([for (final row in rows) row.mediaId], before: before, after: after));
  });

  Future<void> _append(int playlistId, int start, List<int> mediaIds) => _db.batch(
    (batch) => batch.insertAll(_db.playlistItems, [
      for (final (i, mediaId) in mediaIds.indexed)
        PlaylistItemsCompanion.insert(playlistId: playlistId, position: start + i, mediaId: mediaId),
    ]),
  );

  Future<void> createSmartPlaylist(String name, SmartDefinition definition) => _db
      .into(_db.smartPlaylists)
      .insert(SmartPlaylistsCompanion.insert(name: name, definition: jsonEncode(definition.toJson())));

  Future<void> deleteSmartPlaylist(int id) => (_db.delete(_db.smartPlaylists)..where((t) => t.id.equals(id))).go();

  // ---- Settings

  Future<void> updateSettings(AppSettings Function(AppSettings) change) =>
      _db.transaction(() async => _writeSetting(_settingsKey, change(await _readSettings()).toJson()));

  // ---- Backup

  /// Everything that cannot be rebuilt by scanning, as JSON. Files are identified by path.
  Future<String> exportBackup() => _db.transaction(() async {
    final paths = {for (final row in await _db.select(_db.mediaItems).get()) row.id: row.path};
    final playlists = await watchPlaylists().first;
    return jsonEncode({
      'format': _backupFormat,
      'version': _backupVersion,
      'settings': (await _readSettings()).toJson(),
      'media': [
        for (final row in await _db.select(_db.mediaStatsTable).get())
          {'path': paths[row.mediaId], ...row.toJson()..remove('mediaId')},
      ],
      'bookmarks': [
        for (final row in await _db.select(_db.bookmarks).get())
          {'path': paths[row.mediaId], 'positionMs': row.positionMs, 'name': row.name},
      ],
      'playlists': [
        for (final list in playlists)
          {
            'name': list.name,
            'paths': [for (final id in list.mediaIds) paths[id]],
          },
      ],
      'smartPlaylists': [
        for (final row in await _db.select(_db.smartPlaylists).get())
          {'name': row.name, 'definition': jsonDecode(row.definition)},
      ],
    });
  });

  /// Merges a backup into the current data; nothing is deleted. Entries whose file is not in the library are
  /// skipped; their number is returned. Throws [InvalidBackupException], having changed nothing, if [content]
  /// is not a backup this version can read.
  Future<int> importBackup(String content) async {
    try {
      final json = jsonDecode(content) as Map<String, Object?>;
      if (json['format'] != _backupFormat) throw const InvalidBackupException('Not an AURA backup');
      if (json['version'] != _backupVersion) throw InvalidBackupException('Unsupported version ${json['version']}');
      return await _db.transaction(() => _merge(json));
    } on FormatException catch (e) {
      throw InvalidBackupException(e.message);
      // Wrongly typed content surfaces as these errors; the transaction has been rolled back.
      // ignore: avoid_catching_errors
    } on TypeError {
      throw const InvalidBackupException('Damaged backup');
      // ignore: avoid_catching_errors
    } on ArgumentError {
      throw const InvalidBackupException('Damaged backup');
    }
  }

  Future<int> _merge(Map<String, Object?> json) async {
    List<Map<String, Object?>> objects(String key) => (json[key]! as List).cast();
    final ids = {for (final row in await _db.select(_db.mediaItems).get()) row.path: row.id};
    final unmatched = <String>{};
    int? idOf(String path) {
      if (!ids.containsKey(path)) unmatched.add(path);
      return ids[path];
    }

    await _writeSetting(_settingsKey, AppSettings.fromJson(json['settings']! as Map<String, Object?>).toJson());

    final current = {for (final row in await _db.select(_db.mediaStatsTable).get()) row.mediaId: row};
    for (final media in objects('media')) {
      final id = idOf(media['path']! as String);
      if (id == null) continue;
      final backup = MediaStatsRow.fromJson({...media, 'mediaId': id});
      final old = current[id];
      await _db
          .into(_db.mediaStatsTable)
          .insertOnConflictUpdate(
            backup.copyWith(
              rating: backup.rating.clamp(0, 5),
              playCount: [backup.playCount, old?.playCount ?? 0].max,
              skipCount: [backup.skipCount, old?.skipCount ?? 0].max,
              lastPlayedAtMs: Value([?backup.lastPlayedAtMs, ?old?.lastPlayedAtMs].maxOrNull),
              resumePositionMs: [backup.resumePositionMs, 0].max,
            ),
          );
    }

    // Backups made before there were bookmarks lack them.
    for (final mark in json['bookmarks'] == null ? const <Map<String, Object?>>[] : objects('bookmarks')) {
      final id = idOf(mark['path']! as String);
      final position = Duration(milliseconds: [mark['positionMs']! as int, 0].max);
      if (id != null) await addBookmark(id, position, name: mark['name']! as String);
    }

    // Importing the same backup twice must not duplicate playlists.
    final existing = await watchPlaylists().first;
    for (final list in objects('playlists')) {
      final name = list['name']! as String;
      final members = [for (final path in (list['paths']! as List).cast<String>()) ?idOf(path)];
      if (!existing.any((other) => other.name == name && const ListEquality<int>().equals(other.mediaIds, members))) {
        await createPlaylist(name, members);
      }
    }
    final existingSmart = {for (final row in await _db.select(_db.smartPlaylists).get()) (row.name, row.definition)};
    for (final smart in objects('smartPlaylists')) {
      final name = smart['name']! as String;
      final definition = SmartDefinition.fromJson(smart['definition']! as Map<String, Object?>);
      if (!existingSmart.contains((name, jsonEncode(definition.toJson())))) {
        await createSmartPlaylist(name, definition);
      }
    }
    return unmatched.length;
  }

  // ---- Synchronisation

  /// These belong to one device, or must not be changed from another one.
  static const _localSettings = {'appLock', 'appLockMinutes', 'privateMode', 'deviceSounds'};

  /// The first of the files that share a key stands for all of them.
  Future<Map<String, MediaItemRow>> _byKey() async {
    final rows = await (_db.select(_db.mediaItems)..orderBy([(t) => OrderingTerm(expression: t.id)])).get();
    final result = <String, MediaItemRow>{};
    for (final row in rows) {
      result.putIfAbsent(syncKey(_toItem(row).file), () => row);
    }
    return result;
  }

  /// The state of this device. What is in [base] but about files that are not here counts as unchanged. So does what
  /// is about files in [absent]: they were not here when [base] was made, so nothing about them was cleared here.
  /// Returns whatever is still to be told about such files as well.
  Future<({SyncData data, Set<String> absent})> syncState(SyncData base, {Set<String> absent = const {}}) =>
      _db.transaction(() async {
        final items = await _byKey();
        return (data: await _syncState(base, items, absent), absent: {...absent, ..._missingFrom(items, base)});
      });

  static Set<String> _missingFrom(Map<String, MediaItemRow> items, SyncData data) => {
    for (final key in [...data.media.keys, ...data.bookmarks.keys, ...data.playlists.values.flattened])
      if (!items.containsKey(key)) key,
  };

  Future<SyncData> _syncState(SyncData base, Map<String, MediaItemRow> items, Set<String> absent) async {
    bool isHere(String key) => items.containsKey(key) && !absent.contains(key);
    final keys = {for (final MapEntry(:key, :value) in items.entries) value.id: key};
    Map<String, T> elsewhere<T>(Map<String, T> entries) => {
      for (final MapEntry(:key, :value) in entries.entries)
        if (!isHere(key)) key: value,
    };
    final media = elsewhere(base.media);
    for (final row in await _db.select(_db.mediaStatsTable).get()) {
      final stats = row.toJson()
        ..remove('mediaId')
        ..removeWhere((_, value) => value == null || value == 0 || value == false);
      if (keys[row.mediaId] case final key? when stats.isNotEmpty) media[key] = {...?media[key], ...stats};
    }
    final bookmarks = elsewhere(base.bookmarks).map((key, value) => MapEntry(key, {...value}));
    for (final row in await _db.select(_db.bookmarks).get()) {
      if (keys[row.mediaId] case final key?) (bookmarks[key] ??= {})['${row.positionMs}'] = row.name;
    }
    // Lists may contain other files with the same key.
    final allKeys = {for (final row in await _db.select(_db.mediaItems).get()) row.id: syncKey(_toItem(row).file)};
    final playlists = <String, List<String>>{};
    for (final list in await watchPlaylists().first) {
      final here = [for (final id in list.mediaIds) ?allKeys[id]];
      final before = base.playlists[list.name] ?? const [];
      final known = [...before.where(isHere)];
      playlists.putIfAbsent(
        list.name,
        () => const ListEquality<String>().equals(known, here)
            ? before
            : _withOthers(here, before, (key) => isHere(key) || here.contains(key)),
      );
    }
    return SyncData(
      media: media,
      bookmarks: bookmarks,
      playlists: playlists,
      smartPlaylists: {
        for (final row in await _db.select(_db.smartPlaylists).get())
          row.name: jsonDecode(row.definition) as Map<String, Object?>,
      },
      settings: (await _readSettings()).toJson()..removeWhere((key, _) => _localSettings.contains(key)),
    );
  }

  /// [here] with those of [before] that are not on this device, each still behind the one it was behind.
  static List<String> _withOthers(List<String> here, List<String> before, bool Function(String key) isHere) {
    final result = [...here];
    for (final (i, key) in before.indexed) {
      if (!isHere(key)) result.insert(i == 0 ? 0 : result.indexOf(before[i - 1]) + 1, key);
    }
    return result;
  }

  /// Takes over [merged], which is based on [seen] and [absent], an earlier [syncState]. What has happened here since
  /// then stays. Returns what is [absent] from now on.
  Future<Set<String>> applySync({required SyncData seen, required SyncData merged, Set<String> absent = const {}}) =>
      _db.transaction(() async {
        final items = await _byKey();
        final now = await _syncState(seen, items, absent);
        final target = SyncData.merge(base: seen, ours: now, theirs: merged);
        const same = DeepCollectionEquality();

        for (final MapEntry(:key, value: row) in items.entries) {
          final stats = target.media[key] ?? const {};
          if (absent.contains(key) || !same.equals(stats, now.media[key] ?? const {})) {
            T read<T>(String name, T fallback) => stats[name] is T ? stats[name] as T : fallback;
            await _updateStats(
              row.id,
              MediaStatsTableCompanion(
                favorite: Value(read('favorite', false)),
                excluded: Value(read('excluded', false)),
                rating: Value(read('rating', 0).clamp(0, 5)),
                playCount: Value(read('playCount', 0)),
                skipCount: Value(read('skipCount', 0)),
                lastPlayedAtMs: Value(read<int?>('lastPlayedAtMs', null)),
                resumePositionMs: Value(read('resumePositionMs', 0)),
              ),
            );
          }
          final marks = target.bookmarks[key] ?? const {};
          if (absent.contains(key) || !same.equals(marks, now.bookmarks[key] ?? const {})) {
            await (_db.delete(_db.bookmarks)..where((t) => t.mediaId.equals(row.id))).go();
            for (final MapEntry(key: position, value: name) in marks.entries) {
              await addBookmark(row.id, Duration(milliseconds: int.parse(position)), name: name);
            }
          }
        }

        final lists = <String, Playlist>{};
        for (final list in await watchPlaylists().first) {
          lists.putIfAbsent(list.name, () => list);
        }
        for (final MapEntry(key: name, value: list) in lists.entries) {
          if (!target.playlists.containsKey(name)) await deletePlaylist(list.id);
        }
        for (final MapEntry(key: name, value: members) in target.playlists.entries) {
          final appeared = members.any((key) => absent.contains(key) && items.containsKey(key));
          if (!appeared && same.equals(members, now.playlists[name])) continue;
          final ids = [for (final key in members) ?items[key]?.id];
          final list = lists[name];
          await (list == null ? createPlaylist(name, ids) : setPlaylistItems(list.id, ids));
        }

        for (final name in {...now.smartPlaylists.keys, ...target.smartPlaylists.keys}) {
          final definition = target.smartPlaylists[name];
          if (same.equals(definition, now.smartPlaylists[name])) continue;
          final SmartDefinition? checked;
          try {
            checked = definition == null ? null : SmartDefinition.fromJson(definition);
          } on Object {
            continue; // From a version that knows more rules; it stays on the server.
          }
          await (_db.delete(_db.smartPlaylists)..where((t) => t.name.equals(name))).go();
          if (checked != null) await createSmartPlaylist(name, checked);
        }

        if (!same.equals(target.settings, now.settings)) {
          final all = {...(await _readSettings()).toJson()};
          for (final MapEntry(:key, :value) in target.settings.entries) {
            if (!_localSettings.contains(key)) all[key] = value;
          }
          await _writeSetting(_settingsKey, AppSettings.fromJson(all).toJson());
        }
        return _missingFrom(items, target);
      });

  // ---- Notes of the app that are neither settings nor part of a backup

  Stream<Map<String, Object?>?> watchNote(String key) => (_db.select(
    _db.settings,
  )..where((t) => t.key.equals('note_$key'))).watchSingleOrNull().map((row) => _decode(row?.value, (json) => json));

  Future<Map<String, Object?>?> readNote(String key) async => _decode(await _readSetting('note_$key'), (json) => json);

  Future<void> writeNote(String key, Map<String, Object?>? value) => value == null
      ? (_db.delete(_db.settings)..where((t) => t.key.equals('note_$key'))).go()
      : _writeSetting('note_$key', value);

  // ---- Helpers

  Future<void> _updateStats(int id, Insertable<MediaStatsRow> change) => _db.transaction(() async {
    await _db
        .into(_db.mediaStatsTable)
        .insert(MediaStatsTableCompanion(mediaId: Value(id)), mode: InsertMode.insertOrIgnore);
    await (_db.update(_db.mediaStatsTable)..where((t) => t.mediaId.equals(id))).write(change);
  });

  Future<void> _recordListening(int id, Insertable<MediaStatsRow> change) => _db.transaction(() async {
    if (!(await _readSettings()).privateMode) await _updateStats(id, change);
  });

  Future<String?> _readSetting(String key) async =>
      (await (_db.select(_db.settings)..where((t) => t.key.equals(key))).getSingleOrNull())?.value;

  Future<void> _writeSetting(String key, Map<String, Object?> value) =>
      _db.into(_db.settings).insertOnConflictUpdate(SettingRow(key: key, value: jsonEncode(value)));

  Future<AppSettings> _readSettings() async => _toSettings(await _readSetting(_settingsKey));

  static AppSettings _toSettings(String? stored) => _decode(stored, AppSettings.fromJson) ?? const AppSettings();

  /// Unreadable values count as absent instead of making the app unusable.
  static T? _decode<T>(String? value, T Function(Map<String, Object?>) convert) {
    if (value == null) return null;
    try {
      return convert(jsonDecode(value) as Map<String, Object?>);
    } on Object {
      return null;
    }
  }
}

MediaItemsCompanion _toRow(ScannedFile file) => MediaItemsCompanion(
  path: Value(file.path),
  uri: Value(file.uri),
  title: Value(file.title),
  artist: Value(file.artist),
  album: Value(file.album),
  albumArtist: Value(file.albumArtist),
  genre: Value(file.genre),
  composer: Value(file.composer),
  year: Value(file.year),
  trackNumber: Value(file.trackNumber),
  discNumber: Value(file.discNumber),
  startMs: Value(file.startMs),
  durationMs: Value(file.durationMs),
  sizeBytes: Value(file.sizeBytes),
  modifiedAtMs: Value(file.modifiedAtMs),
  mimeType: Value(file.mimeType),
  kind: Value(file.kind),
);

MediaItem _toItem(MediaItemRow row) => MediaItem(
  id: row.id,
  addedAtMs: row.addedAtMs,
  missing: row.missing,
  file: ScannedFile(
    path: row.path,
    uri: row.uri,
    title: row.title,
    artist: row.artist,
    album: row.album,
    albumArtist: row.albumArtist,
    genre: row.genre,
    composer: row.composer,
    year: row.year,
    trackNumber: row.trackNumber,
    discNumber: row.discNumber,
    startMs: row.startMs,
    durationMs: row.durationMs,
    sizeBytes: row.sizeBytes,
    modifiedAtMs: row.modifiedAtMs,
    mimeType: row.mimeType,
    kind: row.kind,
  ),
);

MediaStats _toStats(MediaStatsRow row) => MediaStats(
  favorite: row.favorite,
  rating: row.rating,
  excluded: row.excluded,
  playCount: row.playCount,
  skipCount: row.skipCount,
  lastPlayedAtMs: row.lastPlayedAtMs,
  resumePositionMs: row.resumePositionMs,
);
