import 'package:aura_core/aura_core.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:test/test.dart';

ScannedFile _file(String title, {String folder = 'Music'}) => ScannedFile(
  path: '$folder/$title.mp3',
  uri: '$folder/$title',
  title: title,
  artist: 'Vela',
  durationMs: 1000,
  sizeBytes: 1000 + title.length,
  mimeType: 'audio/mpeg',
);

/// One of several devices that share what is on [server].
final class _Device {
  _Device(this.folder, this.server);

  final String folder;
  final List<String> server;
  final repository = LibraryRepository(NativeDatabase.memory());
  SyncData base = const SyncData();
  Set<String> absent = const {};

  Future<void> scan(List<String> titles) =>
      repository.applyScan([for (final title in titles) _file(title, folder: folder)]);

  Future<Map<String, MediaItem>> get items async => {
    for (final item in await repository.watchItems().first) item.title: item,
  };
  Future<MediaStats> stats(String title) async =>
      (await repository.watchStats().first)[(await items)[title]!.id] ?? const MediaStats();
  Future<int> id(String title) async => (await items)[title]!.id;
  Future<Map<String, List<String>>> get playlists async {
    final titles = {for (final item in (await items).values) item.id: item.title};
    return {
      for (final list in await repository.watchPlaylists().first)
        list.name: [for (final id in list.mediaIds) titles[id]!],
    };
  }

  Future<void> sync() async {
    final (data: ours, absent: before) = await repository.syncState(base, absent: absent);
    final theirs = server.isEmpty ? base : SyncData.decode(server.last);
    final merged = SyncData.merge(base: base, ours: ours, theirs: theirs);
    server.add(merged.encode());
    absent = await repository.applySync(seen: ours, merged: merged, absent: before);
    base = SyncData.decode(merged.encode());
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late List<String> server;
  late _Device phone;
  late _Device tablet;

  setUp(() async {
    server = [];
    phone = _Device('Music', server);
    tablet = _Device('SD/Songs', server);
    await phone.scan(['A', 'B', 'C']);
    await tablet.scan(['A', 'B', 'D']);
  });
  tearDown(() async {
    await phone.repository.close();
    await tablet.repository.close();
  });

  test('changes of both devices come together', () async {
    await phone.repository.setFavorite(await phone.id('A'), true);
    await phone.repository.recordPlay(await phone.id('A'));
    await phone.repository.addBookmark(await phone.id('B'), const Duration(seconds: 5), name: 'hier');
    await phone.sync();
    await tablet.sync();
    expect((await tablet.stats('A')).favorite, isTrue);
    expect((await tablet.stats('A')).playCount, 1);
    expect((await tablet.repository.watchBookmarks(await tablet.id('B')).first).single.name, 'hier');

    await phone.repository.recordPlay(await phone.id('A'));
    await tablet.repository.recordPlay(await tablet.id('A'));
    await tablet.repository.recordPlay(await tablet.id('A'));
    await tablet.repository.setFavorite(await tablet.id('A'), false);
    await phone.sync();
    await tablet.sync();
    await phone.sync();
    for (final device in [phone, tablet]) {
      expect((await device.stats('A')).playCount, 4);
      expect((await device.stats('A')).favorite, isFalse);
    }
  });

  test('playlists keep files that only exist elsewhere, and follow both sides', () async {
    final list = await phone.repository.createPlaylist('Auto', [
      await phone.id('A'),
      await phone.id('C'),
      await phone.id('B'),
    ]);
    await phone.sync();
    await tablet.sync();
    expect(await tablet.playlists, {
      'Auto': ['A', 'B'],
    });
    await tablet.sync();
    await phone.sync();
    expect((await phone.playlists)['Auto'], ['A', 'C', 'B']);

    final theirs = (await tablet.repository.watchPlaylists().first).single;
    await tablet.repository.addToPlaylist(theirs.id, [await tablet.id('D')]);
    await phone.repository.setPlaylistItems(list, [await phone.id('C'), await phone.id('B')]);
    await tablet.sync();
    await phone.sync();
    await tablet.sync();
    expect((await phone.playlists)['Auto'], ['C', 'B']);
    expect((await tablet.playlists)['Auto'], ['B', 'D']);

    await phone.repository.deletePlaylist(list);
    await phone.sync();
    await tablet.sync();
    expect(await tablet.playlists, isEmpty);
  });

  test('files that appear later get what is known about them, instead of clearing it everywhere', () async {
    await phone.repository.setFavorite(await phone.id('C'), true);
    await phone.repository.addBookmark(await phone.id('C'), const Duration(seconds: 5), name: 'hier');
    await phone.repository.createPlaylist('Liste', [await phone.id('A'), await phone.id('C')]);
    await phone.sync();
    await tablet.sync();
    expect(await tablet.playlists, {
      'Liste': ['A'],
    });

    await tablet.scan(['A', 'B', 'C', 'D']);
    await tablet.repository.setRating(await tablet.id('C'), 4);
    await tablet.sync();
    await phone.sync();
    for (final device in [tablet, phone]) {
      expect((await device.stats('C')).favorite, isTrue);
      expect((await device.stats('C')).rating, 4);
      expect((await device.repository.watchBookmarks(await device.id('C')).first).single.name, 'hier');
      expect(await device.playlists, {
        'Liste': ['A', 'C'],
      });
    }

    // From then on it can be cleared from there like anything else.
    await tablet.repository.setFavorite(await tablet.id('C'), false);
    await tablet.sync();
    await phone.sync();
    expect((await phone.stats('C')).favorite, isFalse);
  });

  test('settings travel, except for those of the device itself', () async {
    await phone.sync();
    await tablet.sync();
    await phone.repository.updateSettings((s) => s.copyWith(theme: AppTheme.amoled, privateMode: true, appLock: true));
    await tablet.repository.updateSettings((s) => s.copyWith(crossfadeSeconds: 4));
    await phone.sync();
    await tablet.sync();
    await phone.sync();
    final (ours, theirs) = (
      await phone.repository.watchSettings().first,
      await tablet.repository.watchSettings().first,
    );
    expect((ours.theme, ours.crossfadeSeconds), (AppTheme.amoled, 4));
    expect((theirs.theme, theirs.crossfadeSeconds), (AppTheme.amoled, 4));
    expect((theirs.privateMode, theirs.appLock), (false, false));
  });

  test('where somebody stopped is decided by who listened last', () {
    Map<String, Object?> stats(int position, int time) => {'resumePositionMs': position, 'lastPlayedAtMs': time};
    SyncData data(Map<String, Object?> stats) => SyncData(media: {'x': stats});
    final merged = SyncData.merge(base: data(stats(1, 1)), ours: data(stats(500, 9)), theirs: data(stats(900, 5)));
    expect(merged.media['x'], stats(500, 9));
  });

  test('what happens while the server answers is not lost', () async {
    final seen = (await phone.repository.syncState(const SyncData())).data;
    await phone.repository.setRating(await phone.id('A'), 4);
    await phone.repository.applySync(
      seen: seen,
      merged: SyncData.merge(
        base: seen,
        ours: seen,
        theirs: SyncData(
          media: {
            syncKey((await phone.items)['A']!.file): {'favorite': true},
          },
          settings: seen.settings,
        ),
      ),
    );
    final stats = await phone.stats('A');
    expect((stats.rating, stats.favorite), (4, true));
  });

  test('refuses what it does not understand', () {
    for (final content in [
      '',
      '[]',
      '{}',
      '{"format":"aura-sync","version":2}',
      '{"format":"aura-sync","version":1}',
    ]) {
      expect(() => SyncData.decode(content), throwsFormatException, reason: content);
    }
    expect(
      () => SyncData.decode(const SyncData().encode().replaceFirst('"media":{}', '"media":{"x":{"favorite":7}}')),
      throwsFormatException,
    );
  });
}
