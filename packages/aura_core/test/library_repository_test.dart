import 'dart:convert';
import 'dart:io';

import 'package:aura_core/aura_core.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final now = DateTime(2026, 5, 1);

  LibraryRepository open() {
    final repo = LibraryRepository(NativeDatabase.memory(), clock: () => now);
    addTearDown(repo.close);
    return repo;
  }

  Future<Map<String, int>> ids(LibraryRepository repo) async => {
    for (final item in await repo.watchItems().first) item.title: item.id,
  };
  Future<MediaStats> stats(LibraryRepository repo, int id) async =>
      (await repo.watchStats().first)[id] ?? MediaStats.none;

  test('files on this device and in folders of servers come and go on their own', () async {
    final repo = open();
    ScannedFile there(String path, {int size = 5}) => ScannedFile(path: path, uri: path, title: path, sizeBytes: size);
    Future<List<String>> paths() async => [for (final item in await repo.watchItems().first) item.file.path]..sort();
    await repo.applyScan([file('A')]);
    await repo.applyScan([
      there('server:x/Rock/1.mp3'),
      there('server:x/Rock/2.mp3', size: 6),
    ], within: 'server:x/Rock/');
    await repo.applyScan([there('server:x/Rock 2/1.mp3')], within: 'server:x/Rock 2/');
    await repo.applyScan([file('B')]);
    expect(await paths(), [file('B').path, 'server:x/Rock 2/1.mp3', 'server:x/Rock/1.mp3', 'server:x/Rock/2.mp3']);

    // Its length became known, and then it was moved.
    final second = (await repo.watchItems().first).firstWhere((item) => item.file.path == 'server:x/Rock/2.mp3');
    await repo.saveDuration(second.id, const Duration(seconds: 90));
    await repo.applyScan([there('server:x/Rock/Neu/2.mp3', size: 6)], within: 'server:x/Rock/');
    final moved = (await repo.watchItems().first).firstWhere((item) => item.id == second.id);
    expect(moved.file.path, 'server:x/Rock/Neu/2.mp3');

    await repo.updateFiles([
      ScannedFile(path: moved.file.path, uri: moved.file.uri, title: 'Neu', artist: 'Vela'),
      there('server:x/Rock/1.mp3'),
    ]);
    final items = await repo.watchItems().first;
    expect(items.firstWhere((item) => item.id == second.id).artist, 'Vela');
    expect(items.any((item) => item.file.path == 'server:x/Rock/1.mp3'), isFalse);
  });

  test('user data survives disappearing and moved files', () async {
    final repo = open();
    await repo.applyScan([file('A'), file('B')]);
    final a = (await ids(repo))['A']!;
    await repo.setFavorite(a, true);
    await repo.createPlaylist('Mine', [a, a]);

    await repo.applyScan([]);
    expect(await ids(repo), isEmpty);
    await repo.applyScan([file('A', path: 'Elsewhere/A.mp3')]);

    expect(await ids(repo), {'A': a});
    expect((await stats(repo, a)).favorite, isTrue);
    expect((await repo.watchPlaylists().first).single.mediaIds, [a, a]);
  });

  test('playlists can be edited', () async {
    final repo = open();
    await repo.applyScan([file('A'), file('B')]);
    final [a, b] = [(await ids(repo))['A']!, (await ids(repo))['B']!];
    final id = await repo.createPlaylist('x', [a]);
    await repo.addToPlaylist(id, [b, a]);
    expect((await repo.watchPlaylists().first).single.mediaIds, [a, b, a]);
    await repo.setPlaylistItems(id, [b]);
    await repo.setPlaylistItems(id, [b, a]);
    await repo.undoRemoval(id, before: [a, b], after: [b]);
    expect((await repo.watchPlaylists().first).single.mediaIds, [a, b, a], reason: 'what came since stays');
    await repo.setPlaylistItems(id, [b]);
    await repo.renamePlaylist(id, 'y');
    final list = (await repo.watchPlaylists().first).single;
    expect(list.name, 'y');
    expect(list.mediaIds, [b]);
    await repo.deletePlaylist(id);
    await repo.undoRemoval(id, before: [a, b], after: [b]);
    expect(await repo.watchPlaylists().first, isEmpty);
  });

  test('private mode records nothing but keeps deliberate choices', () async {
    final repo = open();
    await repo.applyScan([file('A')]);
    final a = (await ids(repo))['A']!;
    await repo.updateSettings((s) => s.copyWith(privateMode: true));
    await repo.recordPlay(a);
    await repo.recordSkip(a);
    await repo.saveProgress(a, const Duration(seconds: 5));
    await repo.saveSession(PlaybackSession(queue: PlayQueue.of([a]), positionMs: 1));
    await repo.setRating(a, 4);
    final s = await stats(repo, a);
    expect((s.playCount, s.skipCount, s.resumePositionMs, s.lastPlayedAtMs), (0, 0, 0, null));
    expect(s.rating, 4);
    expect(await repo.loadSession(), isNull);
  });

  test('bookmarks are sorted, unique per position and kept in private mode', () async {
    final repo = open();
    await repo.applyScan([file('A'), file('B')]);
    final a = (await ids(repo))['A']!;
    await repo.updateSettings((s) => s.copyWith(privateMode: true));
    await repo.addBookmark(a, const Duration(seconds: 9));
    await repo.addBookmark(a, const Duration(seconds: 4), name: 'early');
    await repo.addBookmark(a, const Duration(seconds: 4), name: 'again');
    var marks = await repo.watchBookmarks(a).first;
    expect([for (final mark in marks) (mark.position.inSeconds, mark.name)], [(4, 'early'), (9, '')]);
    await repo.renameBookmark(marks.last.id, 'late');
    await repo.deleteBookmark(marks.first.id);
    marks = await repo.watchBookmarks(a).first;
    expect(marks.single.name, 'late');
    expect(await repo.watchBookmarks((await ids(repo))['B']!).first, isEmpty);
  });

  test('a database from before there were bookmarks is upgraded with its content', () async {
    final dir = Directory.systemTemp.createTempSync('aura_db');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = File('${dir.path}/library.sqlite');
    var repo = LibraryRepository(NativeDatabase(path));
    await repo.applyScan([file('A')]);
    final a = (await ids(repo))['A']!;
    await repo.setFavorite(a, true);
    await repo.close();
    // Version 1 lacked these tables and this column.
    sqlite3.open(path.path)
      ..execute(
        'DROP TABLE bookmarks; DROP TABLE analyses; ALTER TABLE media_items DROP COLUMN start_ms; PRAGMA user_version = 1;',
      )
      ..close();

    repo = LibraryRepository(NativeDatabase(path));
    addTearDown(repo.close);
    expect((await stats(repo, a)).favorite, isTrue);
    await repo.addBookmark(a, const Duration(seconds: 1));
    expect(await repo.watchBookmarks(a).first, hasLength(1));
    const track = ScannedFile(path: 'x.flac#02', uri: 'x.flac', title: 'T', startMs: 5000, durationMs: 9);
    await repo.applyScan([track]);
    final stored = (await repo.watchItems().first).single.file;
    expect(stored, track);
    expect((stored.isPassage, stored.audioPath, stored.fileName), (true, 'x.flac', 'x.flac#02'));
  });

  test('clearing the history removes counts, progress and session but keeps favourites', () async {
    final repo = open();
    await repo.applyScan([file('A')]);
    final a = (await ids(repo))['A']!;
    await repo.setFavorite(a, true);
    await repo.recordPlay(a);
    await repo.recordPlay(a);
    await repo.saveProgress(a, const Duration(seconds: 5));
    await repo.saveSession(PlaybackSession(queue: PlayQueue.of([a]), positionMs: 42));
    expect((await stats(repo, a)).playCount, 2);
    expect((await repo.loadSession())!.positionMs, 42);
    await repo.clearHistory();
    final s = await stats(repo, a);
    expect((s.playCount, s.lastPlayedAtMs, s.resumePositionMs, s.favorite), (0, null, 0, true));
    expect(await repo.loadSession(), isNull);
  });

  test('a backup moves to another install and importing twice changes nothing', () async {
    final source = open();
    await source.applyScan([file('A'), file('B'), file('OnlyHere')]);
    final old = await ids(source);
    await source.setFavorite(old['A']!, true);
    await source.recordPlay(old['B']!);
    await source.setRating(old['OnlyHere']!, 5);
    await source.createPlaylist('Mix', [old['B']!, old['A']!]);
    await source.createSmartPlaylist('Neu', Mix.newMusic.definition);
    await source.addBookmark(old['A']!, const Duration(seconds: 7), name: 'here');
    await source.updateSettings((s) => s.copyWith(theme: AppTheme.amoled));
    final backup = await source.exportBackup();

    final target = open();
    await target.applyScan([file('Z'), file('B'), file('A')]);
    for (var i = 0; i < 2; i++) {
      expect(await target.importBackup(backup), 1);
    }
    final fresh = await ids(target);
    expect((await stats(target, fresh['A']!)).favorite, isTrue);
    expect((await stats(target, fresh['B']!)).playCount, 1);
    expect((await stats(target, fresh['B']!)).lastPlayedAtMs, now.millisecondsSinceEpoch);
    expect((await target.watchPlaylists().first).single.mediaIds, [fresh['B'], fresh['A']]);
    final mark = (await target.watchBookmarks(fresh['A']!).first).single;
    expect((mark.position.inSeconds, mark.name), (7, 'here'));
    expect((await target.watchSmartPlaylists().first).single.name, 'Neu');
    expect((await target.watchSettings().first).theme, AppTheme.amoled);
  });

  test('a backup without bookmarks can still be read', () async {
    final repo = open();
    final old = jsonDecode(await repo.exportBackup()) as Map<String, Object?>;
    expect(await repo.importBackup(jsonEncode(old..remove('bookmarks'))), 0);
  });

  test('invalid backups are rejected without side effects', () async {
    final repo = open();
    final valid = jsonDecode(await repo.exportBackup()) as Map<String, Object?>;
    final settings = const AppSettings(theme: AppTheme.light).toJson();
    for (final content in [
      '',
      '{}',
      '[1]',
      jsonEncode({...valid, 'version': 2}),
      jsonEncode({
        ...valid,
        'settings': settings,
        'playlists': [
          {'name': 3},
        ],
      }),
      jsonEncode({
        ...valid,
        'settings': settings,
        'smartPlaylists': [
          {
            'name': 'x',
            'definition': {'sort': 'x'},
          },
        ],
      }),
    ]) {
      await expectLater(repo.importBackup(content), throwsA(isA<InvalidBackupException>()), reason: content);
    }
    expect((await repo.watchSettings().first).theme, AppTheme.system);
  });

  test('settings from other versions stay readable', () {
    final settings = AppSettings.fromJson({'theme': 'neon', 'uiMode': 'expert', 'equalizer': 3, 'new': true});
    expect((settings.theme, settings.uiMode), (AppTheme.system, UiMode.expert));
  });
}
