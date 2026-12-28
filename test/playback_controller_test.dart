import 'package:aura/playback/playback_controller.dart';
import 'package:aura/providers.dart';
import 'package:aura_core/aura_core.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const s = Duration(seconds: 1);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late TestApp app;
  late PlaybackController player;
  late Map<String, MediaItem> items;

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

  Future<void> start(List<ScannedFile> files, {LibraryRepository? repository}) async {
    app = TestApp(files, repository: repository);
    addTearDown(app.container.dispose);
    await app.repository.applyScan(files);
    app.container.listen(libraryProvider, (_, _) {});
    app.container.listen(currentItemProvider, (_, _) {});
    player = app.container.read(playbackProvider.notifier);
    await settle();
    items = {for (final item in app.container.read(libraryProvider).items) item.title: item};
  }

  PlaybackState state() => app.container.read(playbackProvider);
  String? current() => app.container.read(currentItemProvider)?.title;
  MediaStats stats(String title) => app.container.read(libraryProvider).statsOf(items[title]!.id);
  List<MediaItem> list(List<String> titles) => [for (final title in titles) items[title]!];

  test('plays through the queue gaplessly and counts what was heard', () async {
    await start([testFile('A'), testFile('B'), testFile('C')]);
    await player.playItems(list(['A', 'B', 'C']));
    expect(app.engine.log, ['load A@0']);
    expect(app.engine.next, 'B');
    app.engine.listen(Duration.zero, s * 170);
    app.engine.finish();
    expect(current(), 'B');
    expect(app.engine.next, 'C');
    app.engine.finish();
    app.engine.finish();
    await settle();
    expect(state().playing, isFalse);
    expect(app.engine.log, ['load A@0'], reason: 'transitions need no loading');
    expect((stats('A').playCount, stats('B').playCount), (1, 0));
    await player.play();
    expect(app.engine.log.last, 'load C@0', reason: 'play after the end starts the last track again');
  });

  test('skipping early counts as skipped, seeking does not count as listening', () async {
    await start([testFile('A'), testFile('B'), testFile('C')]);
    await player.playItems(list(['A', 'B', 'C']));
    app.engine.listen(Duration.zero, s * 5);
    await player.next();
    await player.seek(s * 170);
    app.engine.listen(s * 170, s * 172);
    await player.next();
    await settle();
    expect((stats('A').skipCount, stats('A').playCount), (1, 0));
    expect((stats('B').skipCount, stats('B').playCount), (1, 0));
  });

  test('the measured length wins over a wrong tag', () async {
    await start([testFile('A', minutes: 60), testFile('B')]);
    await player.playItems(list(['A', 'B']));
    expect(app.container.read(durationProvider), const Duration(hours: 1));
    app.engine.measured.add(s * 60);
    expect(app.container.read(durationProvider), s * 60);
    app.engine.listen(Duration.zero, s * 40);
    app.engine.finish();
    await settle();
    expect(stats('A').playCount, 1);
    expect(app.container.read(durationProvider), const Duration(minutes: 3), reason: 'not that of the previous track');
  });

  test('repeat modes and queue edits reach the engine', () async {
    await start([testFile('A'), testFile('B'), testFile('C')]);
    await player.playItems(list(['A', 'B']), startIndex: 1);
    expect(app.engine.next, isNull);
    player.setRepeat(QueueRepeat.all);
    expect(app.engine.next, 'A');
    player.setRepeat(QueueRepeat.one);
    expect(app.engine.next, 'B');
    app.engine.listen(Duration.zero, s * 3);
    app.engine.finish();
    expect(current(), 'B');
    player.setRepeat(QueueRepeat.off);
    player.playNext(list(['C']));
    expect(app.engine.next, 'C');
    player.removeFromQueue(state().queue.entries.last.uid);
    expect(app.engine.next, isNull);
  });

  test('chapters are found and stepped through', () async {
    await start([testFile('Book', kind: MediaKind.audiobook, minutes: 10), testFile('A')]);
    app.engine.fileChapters = [
      const Chapter(title: 'One', start: Duration.zero),
      const Chapter(title: 'Two', start: Duration(seconds: 60)),
    ];
    await player.playItems(list(['Book', 'A']));
    app.engine.listen(Duration.zero, s * 5);
    await settle();
    expect(state().chapters, hasLength(2));
    await player.nextChapter();
    expect(app.engine.log.last, 'seek 60');
    app.engine.listen(s * 60, s * 65);
    await player.previousChapter();
    expect(app.engine.log.last, 'seek 60');
    await player.previousChapter();
    expect(app.engine.log.last, 'seek 0');
    await player.seek(s * 61);
    app.engine.fileChapters = [];
    await player.nextChapter();
    expect(current(), 'A');
    expect(state().chapters, isEmpty);
  });

  test('a cue sheet stands in for missing chapters', () async {
    await start([testFile('Album', minutes: 40), testFile('B')]);
    app.source.cueSheets['Album'] = [
      const Chapter(title: 'One', start: Duration.zero),
      const Chapter(title: 'Two', start: Duration(minutes: 4)),
    ];
    await player.playItems(list(['Album', 'B']));
    app.engine.listen(Duration.zero, s * 5);
    await settle();
    await player.nextChapter();
    expect(app.engine.log.last, 'seek 240');
    app.engine.listen(s * 240, s * 245);
    await player.nextChapter();
    expect(current(), 'B');
    await settle();
    expect(state().chapters, isEmpty);
  });

  test('a passage repeats until it is ended or another file starts', () async {
    await start([testFile('A'), testFile('B')]);
    await player.playItems(list(['A', 'B']));
    app.engine.listen(Duration.zero, s * 10);
    await player.cycleLoop();
    await player.cycleLoop();
    expect((state().loop, app.engine.loop), ((start: s * 10, end: null), null), reason: 'too short to repeat');
    app.engine.listen(s * 11, s * 15);
    await player.cycleLoop();
    expect(app.engine.loop, (start: s * 10, end: s * 15));
    expect(app.engine.log.last, 'seek 10');
    await player.cycleLoop();
    expect((state().loop, app.engine.loop), (null, null));

    await player.cycleLoop();
    app.engine.listen(s * 11, s * 15);
    await player.cycleLoop();
    expect(app.engine.loop, isNotNull);
    await player.next();
    expect((state().loop, app.engine.loop), (null, null));
  });

  test('songs fade into each other, but not album neighbours or audiobooks', () async {
    ScannedFile track(String title, int number) =>
        ScannedFile(path: 'M/$title', uri: title, title: title, album: 'X', artist: 'Y', trackNumber: number);
    await start([track('A1', 1), track('A2', 2), track('A4', 4), testFile('Buch', kind: MediaKind.audiobook)]);
    await player.playItems(list(['A1', 'A2', 'A4', 'Buch']));
    expect(app.engine.fade, Duration.zero);
    await app.repository.updateSettings((settings) => settings.copyWith(crossfadeSeconds: 6));
    await pumpEventQueue();
    expect((app.engine.next, app.engine.fade), ('A2', Duration.zero));
    await player.next();
    expect((app.engine.next, app.engine.fade), ('A4', s * 6));
    player.setRepeat(QueueRepeat.one);
    expect((app.engine.next, app.engine.fade), ('A2', Duration.zero));
    player.setRepeat(QueueRepeat.off);
    await player.next();
    expect((app.engine.next, app.engine.fade), ('Buch', Duration.zero));
  });

  test('files are closed while they are edited, and playback goes on after that', () async {
    await start([testFile('A'), testFile('B')]);
    await player.playItems(list(['A', 'B']));
    app.engine.listen(Duration.zero, s * 42);
    await player.withoutOpenFiles(() async => app.engine.log.add('edit'));
    expect(app.engine.log.skip(1), ['stop', 'edit', 'load A@42']);
    await player.pause();
    await player.withoutOpenFiles(() async {});
    expect(app.engine.log.last, 'stop');
    await player.play();
    expect(app.engine.log.last, 'load A@42');
  });

  test('previous restarts first, then goes back', () async {
    await start([testFile('A'), testFile('B')]);
    await player.playItems(list(['A', 'B']), startIndex: 1);
    app.engine.listen(Duration.zero, s * 10);
    await player.previous();
    expect((current(), app.engine.log.last), ('B', 'seek 0'));
    await player.previous();
    expect(current(), 'A');
  });

  test('audiobooks continue where they were left, rewound after a pause', () async {
    await start([testFile('Book', kind: MediaKind.audiobook, minutes: 60), testFile('A')]);
    await player.playItems(list(['Book', 'A']));
    app.engine.listen(Duration.zero, s * 600);
    await player.pause();
    app.now = app.now.add(const Duration(hours: 2));
    await player.play();
    expect(app.engine.log.last, 'seek 590');
    await player.pause();
    await player.skipTo(1);
    await settle();
    await player.skipTo(0);
    expect(app.engine.log.last, 'load Book@590');
  });

  test('a queue of unplayable files gives up instead of looping forever', () async {
    await start([testFile('A'), testFile('B')]);
    player.setRepeat(QueueRepeat.all);
    await player.playItems(list(['A', 'B']));
    app.engine.fail();
    app.engine.fail();
    await settle();
    expect(app.engine.log.last, 'stop');
    expect(state().failures, 2);

    app.engine.log.clear();
    player.setRepeat(QueueRepeat.off);
    await player.playItems(list(['A']));
    player.setRepeat(QueueRepeat.one);
    app.engine.next = null;
    app.engine.fail();
    await settle();
    expect(app.engine.log, ['load A@0']);
  });

  test('sleep after the track stops and leaves the next one ready', () async {
    await start([testFile('A'), testFile('B')]);
    await player.playItems(list(['A', 'B']));
    app.engine.listen(Duration.zero, s * 3);
    player.sleepAfterTrack();
    expect(app.engine.next, isNull);
    app.engine.finish();
    await settle();
    expect((state().playing, state().hasSleepTimer, current()), (false, false, 'B'));
  });

  test('sleep after the chapter stops where the next one begins, and only when it is heard', () async {
    await start([testFile('Buch', kind: MediaKind.audiobook, minutes: 60), testFile('A')]);
    app.engine.fileChapters = [const Chapter(title: '', start: Duration.zero), Chapter(title: '', start: s * 10)];
    await player.playItems(list(['Buch', 'A']));
    await settle();
    player.sleepAfterChapter();
    app.engine.listen(Duration.zero, s * 9);
    expect(state().playing, isTrue);
    app.engine.listen(s * 10, s * 10);
    expect((state().playing, state().hasSleepTimer, current()), (false, false, 'Buch'));

    await player.play();
    player.sleepAfterChapter();
    await player.seek(Duration.zero);
    await player.seek(s * 20);
    expect(state().playing, isTrue, reason: 'nobody heard the end of the chapter');
    app.engine.finish();
    await settle();
    expect((state().playing, state().hasSleepTimer, current()), (false, false, 'A'));
  });

  test('books keep their speed, also after a restart, and songs are not affected by it', () async {
    final files = [testFile('Buch', kind: MediaKind.audiobook, minutes: 60), testFile('A')];
    await start(files);
    await player.playItems(list(['Buch', 'A']));
    await player.setSpeed(1.5);
    expect(state().speed, 1.5);
    app.engine.finish();
    await settle();
    expect((current(), state().speed), ('A', 1));
    await player.setSpeed(1.25);
    await player.playItems(list(['Buch']));
    await settle();
    expect(state().speed, 1.5);
    expect(
      [
        for (final entry in app.engine.log)
          if (entry.startsWith('speed')) entry,
      ],
      [
        'speed 1.5', 'speed 1.0', 'speed 1.25', 'speed 1.5', //
      ],
    );

    await start(files, repository: app.repository);
    await player.restored;
    await settle();
    expect((current(), state().speed), ('Buch', 1.5));
  });

  test('interruptions resume only what they paused', () async {
    await start([testFile('A')]);
    await player.playItems(list(['A']));
    await player.onInterruption(begin: true);
    expect(state().playing, isFalse);
    await player.onInterruption(begin: false);
    expect(state().playing, isTrue);
    await player.pause();
    await player.onInterruption(begin: true);
    await player.onInterruption(begin: false);
    expect(state().playing, isFalse);
  });

  test('the session is restored after a restart, without starting to play', () async {
    await start([testFile('A'), testFile('B')]);
    await player.playItems(list(['A', 'B']), startIndex: 1);
    app.engine.listen(Duration.zero, s * 42);
    await player.pause();

    await start([testFile('A'), testFile('B')], repository: app.repository);
    expect(current(), 'B');
    expect(app.container.read(positionProvider), s * 42);
    expect(app.engine.log, isEmpty);
    await player.play();
    expect(app.engine.log, ['load B@42']);
  });

  test('files that disappeared are passed over', () async {
    await start([testFile('A'), testFile('B'), testFile('C')]);
    await player.playItems(list(['A', 'B', 'C']));
    await app.repository.applyScan([testFile('A'), testFile('C')]);
    await settle();
    await player.next();
    expect(app.engine.log.last, 'load C@0');
  });

  test('shuffle keeps the current track and covers everything once', () async {
    await start([for (var i = 0; i < 20; i++) testFile('T$i')]);
    await player.playItems(items.values.toList(), startIndex: 7);
    player.setShuffle(ShuffleMode.smart);
    expect(current(), items.values.elementAt(7).title);
    expect({for (final entry in state().queue.entries) entry.mediaId}, hasLength(20));
    expect(app.engine.log, hasLength(1), reason: 'playback goes on undisturbed');
  });

  test('equalizer settings reach the engine', () async {
    await start([testFile('A')]);
    await app.repository.updateSettings(
      (s) => s.copyWith(equalizer: EqSettings(enabled: true, bands: EqPreset.bassBoost.bands)),
    );
    await settle();
    expect(app.engine.filters, contains('equalizer=f=31.500'));
  });

  test('a device with a sound of its own is heard with it, and only while it is in use', () async {
    await start([testFile('A')]);
    const car = (id: 'name:Car', name: 'Car');
    await app.repository.updateSettings(
      (s) => s.withOwnSound(car.id, own: true).withSound(car.id, (s) => s.copyWith(mono: true)),
    );
    await settle();
    expect(app.engine.filters, isEmpty);
    app.outputs.add(car);
    await settle();
    expect(app.engine.filters, contains('mono'));
    app.outputs.add((id: 'speaker', name: null));
    await settle();
    expect(app.engine.filters, isEmpty);
  });

  test('losing access does not empty the library', () async {
    await start([testFile('A')]);
    app.source.access = false;
    await app.container.read(scanProvider.notifier).refresh();
    await settle();
    expect(app.container.read(libraryProvider).items, hasLength(1));
  });
}
