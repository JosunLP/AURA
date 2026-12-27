import 'dart:typed_data';

import 'package:aura/playback/car_library.dart';
import 'package:aura/playback/playback_controller.dart';
import 'package:aura/providers.dart';
import 'package:aura_core/aura_core.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late TestApp app;
  late CarLibrary car;

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 60));

  /// Nothing has been looked at before, as when a car starts the app.
  Future<void> start(List<ScannedFile> files) async {
    app = TestApp(files);
    addTearDown(app.container.dispose);
    await app.repository.applyScan(files);
    await app.repository.updateSettings((s) => s.copyWith(language: AppLanguage.de));
    car = CarLibrary(app.container);
  }

  final files = [
    testFile('A', artist: 'Björk', album: 'Eins / 50%'),
    testFile('B', artist: 'Björk', album: 'Eins / 50%'),
    testFile('C', artist: 'Cher'),
    testFile('Kapitel', kind: MediaKind.audiobook, album: 'Buch'),
  ];

  Future<Map<String, String>> list(String id) async => {for (final item in await car.children(id)) item.title: item.id};
  String? current() => app.container.read(currentItemProvider)?.title;
  List<String?> queue() => [
    for (final entry in app.container.read(playbackProvider).queue.entries)
      app.container.read(libraryProvider)[entry.mediaId]?.title,
  ];

  test('a car finds its way from the first list to a song, and the rest of the list follows', () async {
    await start(files);
    final areas = await car.children('root');
    expect([for (final area in areas) area.title], ['Mixe', 'Playlists', 'Bibliothek', 'Hörbücher & Podcasts']);
    expect(areas.map((area) => area.playable), everyElement(isFalse));

    final albums = await list((await list((await list('root'))['Bibliothek']!))['Alben']!);
    expect(albums.keys, ['Eins / 50%', 'Unbekannt']);
    final songs = await list(albums['Eins / 50%']!);
    expect(songs.keys, ['A', 'B']);
    await car.play(songs['B']!);
    await settle();
    expect(current(), 'B');
    expect(queue(), ['A', 'B']);

    final books = await list((await list('root'))['Hörbücher & Podcasts']!);
    expect((await list(books['Buch']!)).keys, ['Kapitel']);
  });

  test('music is looked for, even if nobody has opened the app yet', () async {
    app = TestApp(files);
    addTearDown(app.container.dispose);
    var changes = 0;
    car = CarLibrary(app.container, onChanged: () => changes++);
    expect(await car.children('root'), hasLength(4));
    await settle();
    expect(app.source.scans, 1);
    expect((await list('songs')).keys, ['A', 'B', 'C']);

    app.source.files = [...files, testFile('Neu')];
    changes = 0;
    await car.children('root');
    await settle();
    expect((await list('songs')).keys, contains('Neu'));
    expect(changes, isPositive, reason: 'the car may still show the old list');

    changes = 0;
    await car.children('root');
    await settle();
    expect(app.source.scans, 3);
    expect(changes, 0, reason: 'nothing is new');
  });

  test('covers have an address the car can fetch them from', () async {
    await start([testFile('A', album: 'Eins', uri: 'content://media/external/audio/media/42'), testFile('B')]);
    final songs = await car.children('songs');
    expect(songs.map((song) => song.artUri?.toString()), ['content://app.aura.player.covers/42?0', null]);
    final albums = await car.children('group/album');
    expect(albums.first.artUri, songs.first.artUri);
    expect((await car.children('root')).map((area) => area.artUri), everyElement(isNull));
  });

  test('covers can be fetched for songs and for lists', () async {
    final image = Uint8List.fromList([1, 2, 3]);
    await start(files);
    final [first, ...] = await car.children('songs');
    app.source.covers[first.title] = image;
    expect(await car.cover(first.id), image);
    expect(await car.cover('songs'), image);
    expect(await car.cover('playlists'), isNull);
  });

  test('mixes and playlists play, and what is gone does no harm', () async {
    await start(files);
    final mixes = await car.children('mixes');
    expect(mixes.map((mix) => mix.playable), everyElement(isTrue));
    expect(mixes.map((mix) => mix.title), isNot(contains('Favoriten')), reason: 'there are none');
    await car.play(mixes.first.id);
    await settle();
    expect(queue(), unorderedEquals(['A', 'B', 'C']));

    final items = app.container.read(libraryProvider).items;
    final id = await app.repository.createPlaylist('Fahrt');
    await app.repository.setPlaylistItems(id, [items[2].id, items[0].id]);
    await settle();
    final songs = await list((await list('playlists'))['Fahrt']!);
    expect(songs.keys, ['C', 'A']);

    await app.repository.deletePlaylist(id);
    await settle();
    expect(await car.children('playlist/$id'), isEmpty);
    await car.play(songs['A']!);
    await settle();
    expect(queue(), ['A'], reason: 'the song is still there');
    await car.play('playlist/$id/999');
    expect(current(), 'A');
  });

  test('a voice request plays what it finds, or anything if it is empty', () async {
    await start(files);
    await car.playSearch('');
    await settle();
    expect(queue(), hasLength(3));
    await car.playSearch('bjork');
    await settle();
    expect(queue(), unorderedEquals(['A', 'B']));
    final playing = queue();
    await car.playSearch('gibt es nicht');
    await settle();
    expect(queue(), playing);
    final hits = await car.search('cher');
    expect(hits.single.title, 'C');
    await car.play(hits.single.id);
    await settle();
    expect(queue(), ['C']);
  });
}
