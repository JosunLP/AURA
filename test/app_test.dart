import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:aura/app_shortcuts.dart';
import 'package:aura/playback/playback_controller.dart';
import 'package:aura/providers.dart';
import 'package:aura/ui/cover_card.dart';
import 'package:aura/ui/app.dart';
import 'package:aura/ui/artwork.dart';
import 'package:aura/ui/fast_scroll.dart';
import 'package:aura/ui/media_tile.dart';
import 'package:aura/ui/mini_player.dart';
import 'package:aura/ui/now_playing_page.dart';
import 'package:aura/ui/settings_page.dart';
import 'package:aura/ui/sound_pictures.dart';
import 'package:aura/ui/theme.dart';
import 'package:aura_core/aura_core.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late TestApp app;

  final files = [
    testFile('Blaue Stunde', artist: 'Müller', album: 'Nacht'),
    testFile('Zweites Lied', artist: 'Müller', album: 'Nacht'),
    testFile('Sehr langer Titel, der garantiert nicht in eine einzige Zeile passt', artist: 'Orchester'),
    testFile('Kapitel 1', kind: MediaKind.audiobook, artist: 'Autorin', album: 'Das Buch', minutes: 60),
  ];

  /// Lets database work, which runs on real timers, finish between frames.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> launch(
    WidgetTester tester, {
    List<ScannedFile>? library,
    bool access = true,
    Size size = const Size(360, 740),
    double textScale = 1,
    Locale locale = const Locale('de'),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    app = TestApp(library ?? files, access: access);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: app.container,
        child: AuraApp(locale: locale),
      ),
    );
    await settle(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      app.container.dispose();
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('from the first start to the first playback in three taps', (tester) async {
    await launch(tester, access: false);
    expect(find.text('Willkommen bei AURA'), findsOneWidget);
    await tester.tap(find.text('Musik freigeben'));
    await settle(tester);
    expect(find.text('Guten Morgen'), findsOneWidget);
    await tester.tap(find.text('Bibliothek'));
    await settle(tester);
    await tester.tap(find.text('Titel'));
    await settle(tester);
    await tester.tap(find.text('Blaue Stunde'));
    await settle(tester);
    expect(app.engine.log, ['load Blaue Stunde@0']);
    expect(find.byTooltip('Pause'), findsOneWidget);
  });

  testWidgets('support is voluntary and opens in the browser', (tester) async {
    await launch(tester);
    unawaited(
      Navigator.of(tester.element(find.byType(Scaffold).first))
          .push(MaterialPageRoute<void>(builder: (_) => const SettingsPage())),
    );
    await settle(tester);
    final entry = find.text('AURA unterstützen');
    await tester.scrollUntilVisible(entry, 400, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(entry);
    await tester.pump();
    final pages = <Uri>[];
    app.openExternally = (page) async {
      pages.add(page);
      return true;
    };
    await tester.tap(entry);
    await settle(tester);
    expect(pages, [Uri.parse('https://ko-fi.com/JosunLP')]);
    expect(find.textContaining('ließ sich nicht öffnen'), findsNothing);

    app.openExternally = (_) => throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
    await tester.tap(entry);
    await settle(tester);
    expect(find.textContaining('ließ sich nicht öffnen'), findsOneWidget);
  });

  testWidgets('the page for support opens outside the app', (tester) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(await container.read(externalBrowserProvider)(Uri.parse('https://example.org')), isTrue);
    final arguments = calls.singleWhere((call) => call.method == 'launch').arguments as Map<Object?, Object?>;
    expect((arguments['useWebView'], arguments['useSafariVC']), (false, false));
  });

  testWidgets('search finds umlauts and plays the hit', (tester) async {
    await launch(tester);
    await tester.tap(find.text('Suche'));
    await settle(tester);
    await tester.enterText(find.byType(EditableText), 'muller stunde');
    await settle(tester);
    expect(find.text('Blaue Stunde'), findsOneWidget);
    expect(find.text('Zweites Lied'), findsNothing);
    await tester.enterText(find.byType(EditableText), 'xyzxyz');
    await settle(tester);
    expect(find.text('Nichts gefunden'), findsOneWidget);
  });

  testWidgets('a playlist can be created, filled and emptied', (tester) async {
    await launch(tester);
    await tester.tap(find.text('Mixe').last);
    await settle(tester);
    await tester.tap(find.byTooltip('Neue Playlist'));
    await settle(tester);
    await tester.enterText(find.byType(EditableText), 'Abends');
    await settle(tester);
    await tester.tap(find.text('Erstellen'));
    await settle(tester);
    expect(find.text('Abends'), findsOneWidget);

    await tester.tap(find.text('Bibliothek'));
    await settle(tester);
    await tester.tap(find.text('Nacht'));
    await settle(tester);
    await tester.tap(find.byTooltip('Mehr').first);
    await settle(tester);
    await tester.tap(find.text('Zu Playlist hinzufügen'));
    await settle(tester);
    await tester.tap(find.descendant(of: find.byType(SimpleDialog), matching: find.text('Abends')));
    await settle(tester);
    expect(app.container.read(playlistsProvider).value!.single.mediaIds, hasLength(1));
  });

  Future<void> openMenu(WidgetTester tester, String title, String entry) async {
    await tester.tap(
      find.descendant(of: find.widgetWithText(MediaTile, title).first, matching: find.byTooltip('Mehr')),
    );
    await settle(tester);
    await tester.ensureVisible(find.text(entry).last);
    await tester.tap(find.text(entry).last);
    await settle(tester);
  }

  List<String> queued() => [
    for (final entry in app.container.read(playbackProvider).queue.entries)
      app.container.read(libraryProvider)[entry.mediaId]!.title,
  ];

  testWidgets('several songs are selected, queued and put into a playlist at once', (tester) async {
    await launch(tester);
    await tester.tap(find.text('Bibliothek'));
    await settle(tester);
    await tester.tap(find.text('Titel'));
    await settle(tester);
    await openMenu(tester, 'Blaue Stunde', 'Auswählen');
    expect(find.text('1 ausgewählt'), findsOneWidget);
    await tester.tap(find.text('Zweites Lied'));
    await settle(tester);
    expect(find.text('2 ausgewählt'), findsOneWidget);
    expect(app.engine.log, isEmpty, reason: 'a tap selects instead of playing');
    await tester.tap(find.byTooltip('Mehr'));
    await settle(tester);
    await tester.tap(find.text('Zur Warteschlange'));
    await settle(tester);
    expect(queued(), ['Blaue Stunde', 'Zweites Lied']);
    expect(find.textContaining('ausgewählt'), findsNothing);

    await openMenu(tester, 'Blaue Stunde', 'Auswählen');
    await tester.tap(find.byTooltip('Alle auswählen'));
    await settle(tester);
    expect(find.text('3 ausgewählt'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.textContaining('ausgewählt'), findsNothing, reason: 'going back ends the selection first');
    expect(find.text('Zweites Lied'), findsOneWidget);
  });

  testWidgets('the songs of a playlist are moved and removed, and come back', (tester) async {
    await launch(tester);
    final songs = app.container.read(songsProvider);
    final ids = [for (final song in songs) song.id];
    await tester.runAsync(() => app.repository.createPlaylist('Abends', [...ids, ids.first]));
    await tester.tap(find.text('Mixe').last);
    await settle(tester);
    await tester.tap(find.text('Abends'));
    await settle(tester);
    List<int> stored() => app.container.read(playlistsProvider).value!.single.mediaIds;
    final drag = await tester.startGesture(tester.getCenter(find.byIcon(Icons.drag_handle).first));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 4; i++) {
      await drag.moveBy(const Offset(0, 24));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await settle(tester);
    expect(stored(), [ids[1], ids[0], ids[2], ids[0]]);

    await openMenu(tester, 'Zweites Lied', 'Aus Playlist entfernen');
    expect(stored(), hasLength(3));
    await tester.tap(find.text('Rückgängig'));
    await settle(tester);
    expect(stored(), [ids[1], ids[0], ids[2], ids[0]]);
  });

  testWidgets('the queue can be saved, cleared and brought back', (tester) async {
    await launch(tester);
    await app.container.read(playbackProvider.notifier).playItems(app.container.read(songsProvider));
    await settle(tester);
    await tester.tap(find.byType(ListTile).last); // mini player
    await settle(tester);
    await tester.ensureVisible(find.byTooltip('Warteschlange'));
    await tester.tap(find.byTooltip('Warteschlange'));
    await settle(tester);
    await tester.tap(find.byTooltip('Folgende Titel entfernen'));
    await settle(tester);
    expect(queued(), hasLength(1));
    await tester.tap(find.text('Rückgängig'));
    await settle(tester);
    expect(queued(), hasLength(3));
    await tester.tap(find.byTooltip('Als Playlist speichern'));
    await settle(tester);
    await tester.enterText(find.byType(EditableText), 'Heute');
    await settle(tester);
    await tester.tap(find.text('Speichern'));
    await settle(tester);
    final saved = await tester.runAsync(() => app.repository.watchPlaylists().first);
    expect(saved!.single.mediaIds, hasLength(3));
    expect(app.container.read(playbackProvider).playing, isTrue);
  });

  testWidgets('the queue tells the time that is left only if it knows all of it', (tester) async {
    await launch(tester, library: [...files, testFile('Ohne Länge', minutes: 0)]);
    final player = app.container.read(playbackProvider.notifier);
    MediaItem named(String title) =>
        app.container.read(libraryProvider).items.singleWhere((item) => item.title == title);
    await player.playItems([named('Blaue Stunde'), named('Zweites Lied')]);
    await settle(tester);
    await tester.tap(find.byType(MiniPlayer));
    await settle(tester);
    await tester.ensureVisible(find.byTooltip('Warteschlange'));
    await tester.tap(find.byTooltip('Warteschlange'));
    await settle(tester);
    expect(find.text('1 Titel · noch 3:00'), findsOneWidget);
    player.addToQueue([named('Ohne Länge')]);
    await settle(tester);
    expect(find.text('2 Titel'), findsOneWidget);
  });

  testWidgets('search finds albums, artists and playlists as well', (tester) async {
    await launch(tester);
    await tester.runAsync(() => app.repository.createPlaylist('Nachtfahrt'));
    await tester.tap(find.text('Suche'));
    await settle(tester);
    await tester.enterText(find.byType(EditableText), 'nacht');
    await settle(tester);
    expect(find.text('Alben'), findsOneWidget);
    expect(find.text('Nachtfahrt'), findsOneWidget);
    await tester.tap(find.text('Nacht'));
    await settle(tester);
    expect(find.text('2 Titel · 6:00'), findsOneWidget);
    expect(find.text('Müller · 3:00'), findsNWidgets(2));

    // From a song to its artist, whose albums are on the page.
    await openMenu(tester, 'Blaue Stunde', 'Zum Künstler');
    expect(find.text('Alben'), findsOneWidget);
    expect(find.text('Nacht'), findsOneWidget);
  });

  testWidgets('lists are shown in the chosen order and form', (tester) async {
    await launch(tester);
    await tester.tap(find.text('Bibliothek'));
    await settle(tester);
    await tester.tap(find.byTooltip('Als Liste anzeigen'));
    await settle(tester);
    expect(find.text('Müller · 2 Titel'), findsOneWidget);
    await tester.tap(find.text('Titel'));
    await settle(tester);
    await tester.tap(find.byTooltip('Sortierung'));
    await settle(tester);
    await tester.tap(find.text('Künstler').last, warnIfMissed: false);
    await settle(tester);
    double top(String title) => tester.getTopLeft(find.text(title)).dy;
    expect(top('Zweites Lied'), lessThan(top(files[2].title)));
    expect(app.container.read(currentSettingsProvider).songSort, SongSort.artist);
  });

  testWidgets('an album that is new appears once on the start page, and a long press offers what can be done with it', (
    tester,
  ) async {
    await launch(tester);
    expect(find.text('Zuletzt hinzugefügt'), findsOneWidget);
    expect(find.text('Nacht'), findsOneWidget);
    expect(find.text('Blaue Stunde'), findsNothing);
    await tester.longPress(find.text('Nacht'));
    await settle(tester);
    await tester.tap(find.text('Zur Warteschlange'));
    await settle(tester);
    expect(queued(), ['Blaue Stunde', 'Zweites Lied']);

    await tester.tap(find.text('Alles zufällig'));
    await settle(tester);
    expect(queued(), hasLength(3), reason: 'books are not shuffled');
  });

  testWidgets('swiping skips songs but not books, and opens and closes the player', (tester) async {
    await launch(tester);
    final player = app.container.read(playbackProvider.notifier);
    final songs = app.container.read(songsProvider);
    String? current() => app.container.read(currentItemProvider)?.title;
    await player.playItems(songs);
    await settle(tester);
    final mini = find.byType(MiniPlayer);
    await tester.fling(mini, const Offset(-200, 0), 1000);
    await settle(tester);
    expect(current(), songs[1].title);
    await tester.drag(mini, const Offset(40, 0));
    await settle(tester);
    expect(current(), songs[1].title, reason: 'not far enough');
    await tester.drag(mini, const Offset(200, 0));
    await settle(tester);
    expect(current(), songs[0].title);

    await tester.fling(mini, const Offset(0, -100), 1000);
    await settle(tester);
    expect(find.byType(NowPlayingPage), findsOneWidget);
    final cover = find.descendant(of: find.byType(NowPlayingPage), matching: find.byType(Artwork)).first;
    await tester.fling(cover, const Offset(-200, 0), 1000);
    await settle(tester);
    expect(current(), songs[1].title);
    await tester.fling(cover, const Offset(0, 200), 1000);
    await settle(tester);
    expect(find.byType(NowPlayingPage), findsNothing);

    final book = app.container.read(libraryProvider).items.singleWhere((item) => item.title == 'Kapitel 1');
    await player.playItems([book, ...songs]);
    await settle(tester);
    await tester.fling(mini, const Offset(-200, 0), 1000);
    await settle(tester);
    expect(current(), 'Kapitel 1');
  });

  testWidgets('the scroll bar of a long list can be dragged and names the letter', (tester) async {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    await launch(
      tester,
      library: [
        for (final letter in alphabet.split(''))
          for (var i = 0; i < 10; i++) testFile('$letter$i'),
      ],
    );
    await tester.tap(find.text('Bibliothek'));
    await settle(tester);
    await tester.tap(find.text('Titel'));
    await settle(tester);
    expect(find.text('A0'), findsOneWidget);
    await tester.drag(find.text('A3'), const Offset(0, -60));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300)); // fades in
    final list = tester.getRect(find.byType(FastScroll));
    final finger = await tester.startGesture(list.topRight + const Offset(-4, 20));
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(Offset(0, (list.height - 48) / 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final shown = find.byWidgetPredicate((w) => w is Text && alphabet.contains(w.data ?? '-'));
    final letter = tester.widget<Text>(shown).data!;
    expect(alphabet.indexOf(letter), inInclusiveRange(11, 15));
    expect(find.textContaining(RegExp('^$letter[0-9]')), findsWidgets, reason: 'what it names can be seen');
    await finger.up();
    await settle(tester);
    expect(shown, findsNothing);
  });

  testWidgets('the statistics show what has been played most', (tester) async {
    await launch(tester);
    await tester.tap(find.byTooltip('Hörstatistik'));
    await settle(tester);
    expect(find.textContaining('Hör erst einmal etwas'), findsOneWidget);
    final songs = app.container.read(songsProvider);
    for (final song in [songs[0], songs[0], songs[2]]) {
      await tester.runAsync(() => app.repository.recordPlay(song.id));
      await settle(tester);
    }
    expect(find.text('0 Std. 9 Min.'), findsOneWidget);
    expect(find.text('Müller'), findsOneWidget);
    expect(find.text('3-mal gespielt'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Müller · 2-mal gespielt'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Müller · 2-mal gespielt'));
    await settle(tester);
    expect(queued(), [songs[0].title, songs[2].title]);
  });

  testWidgets('the sleep timer knows chapters and can be extended', (tester) async {
    await launch(tester);
    app.engine.fileChapters = const [
      Chapter(title: 'Eins', start: Duration.zero),
      Chapter(title: 'Zwei', start: Duration(minutes: 5)),
    ];
    final player = app.container.read(playbackProvider.notifier);
    await player.playItems([app.container.read(libraryProvider).items.last]);
    await settle(tester);
    await tester.tap(find.byType(MiniPlayer));
    await settle(tester);
    Future<void> choose(String option) async {
      await tester.ensureVisible(find.byTooltip('Sleep-Timer'));
      await tester.tap(find.byTooltip('Sleep-Timer'));
      await settle(tester);
      await tester.tap(find.text(option));
      await settle(tester);
    }

    await choose('Ende des Kapitels');
    expect(app.container.read(playbackProvider).sleepAfterChapter, isTrue);
    await choose('15 Minuten');
    app.now = app.now.add(const Duration(minutes: 5));
    await choose('10 Minuten länger');
    expect(app.container.read(playbackProvider).sleepAt, app.now.add(const Duration(minutes: 20)));
    await choose('Aus');
    expect(app.container.read(playbackProvider).hasSleepTimer, isFalse);
  });

  testWidgets('a book goes on where it was left', (tester) async {
    await launch(
      tester,
      library: [
        for (var i = 1; i <= 3; i++)
          testFile('Kapitel $i', kind: MediaKind.audiobook, artist: 'Autorin', album: 'Das Buch', minutes: 60),
      ],
    );
    expect(find.text('Weiterhören'), findsNothing);
    final second = app.container.read(libraryProvider).items[1];
    await tester.runAsync(() => app.repository.saveProgress(second.id, const Duration(minutes: 30)));
    await settle(tester);
    expect(find.text('Weiterhören'), findsOneWidget);
    // Also among what is new, further down.
    await tester.tap(find.text('Das Buch').first);
    await settle(tester);
    expect(app.engine.log, ['load Kapitel 2@1800']);

    await tester.tap(find.text('Bibliothek'));
    await settle(tester);
    await tester.ensureVisible(find.text('Hörbücher & Podcasts'));
    await settle(tester);
    await tester.tap(find.text('Hörbücher & Podcasts'));
    await settle(tester);
    await tester.tap(find.text('Das Buch'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Weitermachen'));
    await settle(tester);
    expect(app.engine.log.last, startsWith('load Kapitel 2@'));
  });

  testWidgets('the book heard last comes first, and a chapter heard to its end is finished', (tester) async {
    await launch(
      tester,
      library: [
        for (final book in ['Buch A', 'Buch B'])
          for (var i = 1; i <= 2; i++)
            testFile('$book $i', kind: MediaKind.audiobook, artist: 'Autorin', album: book, minutes: 60),
      ],
    );
    final items = app.container.read(libraryProvider).items;
    MediaItem named(String title) => items.singleWhere((item) => item.title == title);
    final playback = app.container.read(playbackProvider.notifier);
    final other = named('Buch B 1').id;
    await tester.runAsync(() => app.repository.saveProgress(other, const Duration(minutes: 5)));
    await settle(tester);
    await tester.runAsync(() => app.repository.recordPlay(other));
    await settle(tester);
    await playback.playItems([named('Buch A 1'), named('Buch A 2')]);
    await settle(tester);
    app.engine.finish();
    await settle(tester);
    final library = app.container.read(libraryProvider);
    expect(library.statsOf(named('Buch A 1').id).resumePositionMs, 60 * 60 * 1000);
    expect(savedStart(named('Buch A 1'), library), Duration.zero);
    final shelf = tester.widgetList<CoverCard>(find.byType(CoverCard)).map((card) => card.title);
    expect(shelf.where((title) => title.startsWith('Buch')).take(2), ['Buch A', 'Buch B']);
  });

  for (final (size, textScale) in [
    (const Size(320, 568), 1.0),
    (const Size(320, 568), 2.0),
    (const Size(740, 360), 2.0),
    (const Size(1024, 768), 1.0),
  ]) {
    testWidgets('albums, playlists and selections fit $size at text scale $textScale', (tester) async {
      final semantics = tester.ensureSemantics();
      await launch(tester, size: size, textScale: textScale);
      final ids = [for (final song in app.container.read(songsProvider)) song.id];
      await tester.runAsync(() => app.repository.createPlaylist('Abends', ids));
      Future<void> check(String reason) async {
        await settle(tester);
        expect(tester.takeException(), isNull, reason: reason);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: reason);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: reason);
        await expectLater(tester, meetsGuideline(textContrastGuideline), reason: reason);
      }

      await tester.tap(find.text('Bibliothek').last);
      await check('albums');
      await tester.ensureVisible(find.text('Titel'));
      await tester.tap(find.text('Titel'));
      await check('songs');
      await tester.ensureVisible(find.byTooltip('Mehr').first);
      await settle(tester);
      await tester.tap(find.byTooltip('Mehr').first);
      await settle(tester);
      await tester.ensureVisible(find.text('Auswählen'));
      await settle(tester);
      await tester.tap(find.text('Auswählen'));
      await check('selection');
      await tester.tap(find.text('Mixe').last);
      await settle(tester);
      await tester.tap(find.text('Abends'));
      await check('playlist');
      await tester.tap(find.text('Suche').last);
      await settle(tester);
      await tester.enterText(find.byType(EditableText), 'nacht');
      await check('search');
      semantics.dispose();
    });
  }

  testWidgets('smart playlists come from the visual editor', (tester) async {
    await launch(tester);
    await tester.tap(find.text('Mixe').last);
    await settle(tester);
    await tester.tap(find.byTooltip('Neue intelligente Playlist'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Müllers');
    await tester.enterText(find.widgetWithText(TextField, 'Wert'), 'muller');
    await settle(tester);
    expect(find.text('2 Titel'), findsWidgets);
    await tester.scrollUntilVisible(find.text('Erstellen'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Erstellen'));
    await settle(tester);
    await tester.tap(find.text('Müllers'));
    await settle(tester);
    expect(find.text('Zweites Lied'), findsOneWidget);
    expect(find.text('Kapitel 1'), findsNothing);
  });

  for (final (device, greeting) in [
    ('en', 'Good morning'),
    ('de', 'Guten Morgen'),
    ('sv', 'God morgon'),
    ('fr', 'Good morning'),
  ]) {
    testWidgets('a device set to $device', (tester) async {
      await launch(tester, locale: Locale(device));
      expect(find.text(greeting), findsOneWidget);
    });
  }

  testWidgets('the language can be chosen in the app', (tester) async {
    await launch(tester);
    await tester.tap(find.byTooltip('Einstellungen'));
    await settle(tester);
    await tester.tap(find.text('System').first);
    await settle(tester);
    await tester.tap(find.text('Svenska').last);
    await settle(tester);
    expect(find.text('Inställningar'), findsOneWidget);
  });

  testWidgets('bookmarks, chapters and a repeated passage', (tester) async {
    await launch(tester);
    app.engine.fileChapters = [
      const Chapter(title: 'Vorwort', start: Duration.zero),
      const Chapter(title: '', start: Duration(minutes: 10)),
    ];
    final player = app.container.read(playbackProvider.notifier);
    await player.playItems([app.container.read(libraryProvider).items.last]);
    app.engine.listen(Duration.zero, const Duration(seconds: 65));
    await settle(tester);
    await tester.tap(find.text('Kapitel 1').last);
    await settle(tester);
    expect(find.text('Vorwort'), findsOneWidget);
    await tester.tap(find.byTooltip('Lesezeichen und Kapitel'));
    await settle(tester);
    await tester.tap(find.text('Lesezeichen an dieser Stelle setzen'));
    await settle(tester);
    await player.seek(Duration.zero);
    await tester.tap(find.widgetWithText(ListTile, '1:05'));
    expect(app.engine.log.last, 'seek 65');
    await tester.tap(find.byTooltip('Umbenennen'));
    await settle(tester);
    await tester.enterText(find.byType(EditableText), 'Zitat');
    await settle(tester);
    await tester.tap(find.text('Speichern'));
    await settle(tester);
    expect(find.text('Zitat'), findsOneWidget);
    await tester.tap(find.byTooltip('Löschen'));
    await settle(tester);
    expect(find.text('Zitat'), findsNothing);
    await tester.tap(find.text('Kapitel 2'));
    expect(app.engine.log.last, 'seek 600');
    await tester.tap(find.text('Abschnitt wiederholen (A–B)'));
    await settle(tester);
    expect(find.text('Beginnt bei 10:00. Am Ende erneut antippen'), findsOneWidget);
  });

  testWidgets('files from other apps play, from the library or as a guest that leaves no trace', (tester) async {
    await launch(tester);
    final items = app.container.read(libraryProvider).items;
    final player = app.container.read(playbackProvider.notifier);
    await player.playItems(items);
    await settle(tester);

    app.opened.add((file: testFile('Fremd'), libraryUri: null, libraryPath: items[1].file.path));
    await settle(tester);
    expect(app.container.read(currentItemProvider), items[1]);
    expect(find.byTooltip('Mehr'), findsOneWidget);
    expect(find.byTooltip('Zu Favoriten hinzufügen'), findsOneWidget);
    await tester.runAsync(player.saveProgress);

    app.opened.add((file: testFile('Sprachnachricht'), libraryUri: 'content://x/1', libraryPath: null));
    await settle(tester);
    expect(app.engine.log.last, 'load Sprachnachricht@0');
    expect(find.text('Sprachnachricht'), findsOneWidget);
    expect(find.byType(NowPlayingPage, skipOffstage: false), findsOneWidget);
    expect(find.byTooltip('Mehr'), findsNothing);
    expect(find.byTooltip('Zu Favoriten hinzufügen'), findsNothing);
    await tester.tap(find.byTooltip('Lesezeichen und Kapitel'));
    await settle(tester);
    expect(find.text('Lesezeichen'), findsNothing);

    app.engine.listen(Duration.zero, const Duration(minutes: 4));
    app.engine.finish();
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(app.container.read(libraryProvider).items, hasLength(files.length));
    final session = (await tester.runAsync(app.repository.loadSession))!;
    expect(session.queue.current?.mediaId, items[1].id, reason: 'the session before the guest is kept');
  });

  testWidgets('shortcuts on the icon of the app do what they say', (tester) async {
    await launch(tester);
    expect(app.shortcutTitles, {
      AppShortcut.resume: 'Weitermachen',
      AppShortcut.shuffle: 'Zufall',
      AppShortcut.search: 'Suche',
    });
    app.shortcuts.add(AppShortcut.resume);
    await settle(tester);
    expect(find.byType(NowPlayingPage), findsNothing, reason: 'nothing was played yet');

    app.shortcuts.add(AppShortcut.shuffle);
    await settle(tester);
    expect(find.byType(NowPlayingPage), findsOneWidget);
    expect(app.container.read(playbackProvider).queue.shuffle, ShuffleMode.smart);
    unawaited(app.container.read(playbackProvider.notifier).pause());
    await settle(tester);
    for (var i = 0; i < 2; i++) {
      app.shortcuts.add(AppShortcut.resume);
      await settle(tester);
      expect(app.container.read(playbackProvider).playing, isTrue, reason: 'it never pauses');
    }

    app.shortcuts.add(AppShortcut.search);
    await settle(tester);
    expect(find.byType(NowPlayingPage), findsNothing);
    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a file that is a whole album in the library plays all of its tracks', (tester) async {
    await launch(tester);
    app.source.files = [
      ...app.source.files,
      for (final (i, title) in ['Eins', 'Zwei'].indexed)
        ScannedFile(path: 'x.flac#0${i + 1}', uri: 'content://x', title: title, startMs: i * 60000, durationMs: 60000),
    ];
    unawaited(app.container.read(scanProvider.notifier).refresh());
    await settle(tester);
    app.opened.add((file: testFile('x'), libraryUri: 'content://x', libraryPath: null));
    await settle(tester);
    expect(app.container.read(currentItemProvider)!.title, 'Eins');
    expect(app.container.read(playbackProvider).queue.entries, hasLength(2));
  });

  testWidgets('lyrics follow the song, and a tap on a line goes there', (tester) async {
    await launch(tester);
    app.source.words = parseLyrics([for (var i = 0; i < 60; i++) '[00:${'$i'.padLeft(2, '0')}]Zeile $i'].join('\n'));
    await app.container.read(playbackProvider.notifier).playItems(app.container.read(songsProvider));
    await settle(tester);
    await tester.tap(find.byType(ListTile).last); // mini player
    await settle(tester);
    await tester.tap(find.byTooltip('Songtext'));
    await settle(tester);
    bool visible(int line) => find.text('Zeile $line').hitTestable().evaluate().isNotEmpty;
    expect((visible(0), visible(40)), (true, false));
    app.engine.listen(Duration.zero, const Duration(seconds: 40));
    await settle(tester);
    expect((visible(0), visible(40)), (false, true));

    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 5000));
    await settle(tester);
    app.engine.listen(const Duration(seconds: 41), const Duration(seconds: 41));
    await settle(tester);
    expect(visible(0), isTrue, reason: 'does not pull the reader away');
    await tester.tap(find.text('Zeile 2'));
    expect(app.engine.log.last, 'seek 2');

    app.source.words = null;
    await app.container.read(playbackProvider.notifier).next();
    await settle(tester);
    expect(find.text('Diese Datei enthält keinen Songtext.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('details of a file and of an album can be edited', (tester) async {
    await launch(tester);
    await tester.tap(find.text('Bibliothek'));
    await settle(tester);
    await tester.tap(find.text('Nacht'));
    await settle(tester);
    await tester.tap(find.byTooltip('Mehr').first);
    await settle(tester);
    await tester.ensureVisible(find.text('Angaben bearbeiten'));
    await tester.tap(find.text('Angaben bearbeiten'));
    await settle(tester);
    Finder field(String label) => find.widgetWithText(TextField, label);
    Future<void> save({required bool confirm}) async {
      await tester.tap(find.text('Speichern'));
      await settle(tester);
      if (find.byType(AlertDialog).evaluate().isEmpty) return;
      await tester.tap(find.text(confirm ? 'In Datei schreiben' : 'Abbrechen'));
      await settle(tester);
    }

    await save(confirm: true);
    expect(app.source.edits, isEmpty, reason: 'nothing was changed yet');
    await tester.enterText(field('Titel'), 'Blaue Nacht');
    await settle(tester);
    await save(confirm: false);
    expect(app.source.edits, isEmpty);
    app.source.allowsEdit = false;
    await save(confirm: true);
    expect(app.source.edits, isEmpty);
    app.source.allowsEdit = true;
    await save(confirm: true);
    expect(app.source.edits.single.$2, {TagKey.title: 'Blaue Nacht'});

    app.source.edits.clear();
    await tester.tap(find.byTooltip('Album bearbeiten'));
    await settle(tester);
    expect(field('Titel'), findsNothing);
    await tester.enterText(field('Jahr'), '19x99');
    await settle(tester);
    await save(confirm: true);
    expect([for (final (title, _) in app.source.edits) title], unorderedEquals(['Blaue Stunde', 'Zweites Lied']));
    expect(app.source.edits.first.$2, {TagKey.year: '1999'});
  });

  testWidgets('the cover of an album can be replaced and removed', (tester) async {
    await launch(tester, size: const Size(320, 640), textScale: 1.5);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.red, BlendMode.src);
    final png = (await tester.runAsync(() async {
      final image = await recorder.endRecording().toImage(20, 20);
      return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    }))!;
    await tester.tap(find.text('Bibliothek'));
    await settle(tester);
    await tester.tap(find.text('Nacht'));
    await settle(tester);
    await tester.tap(find.byTooltip('Album bearbeiten'));
    await settle(tester);

    for (final unusable in [
      Uint8List.fromList([1, 2, 3]),
      png.sublist(0, 20), // cut off
    ]) {
      app.pickedImage = unusable;
      await tester.tap(find.text('Cover wählen'));
      await settle(tester);
      expect(find.textContaining('Nur unbeschädigte'), findsOneWidget);
      expect(find.text('Cover entfernen'), findsOneWidget);
    }
    app.pickedImage = null;
    await tester.tap(find.text('Cover wählen'));
    await settle(tester);
    expect(find.text('Cover entfernen'), findsOneWidget, reason: 'the choice was cancelled');

    app.pickedImage = png;
    await tester.tap(find.text('Cover wählen'));
    await settle(tester);
    await tester.tap(find.text('Bisheriges Cover behalten'));
    await settle(tester);
    await tester.tap(find.text('Speichern'));
    await settle(tester);
    expect(find.byType(AlertDialog), findsNothing, reason: 'nothing is left to save');

    await tester.tap(find.text('Cover wählen'));
    await settle(tester);
    await tester.tap(find.text('Speichern'));
    await settle(tester);
    expect(find.text('Cover: (neues Bild)'), findsOneWidget);
    await tester.tap(find.text('In Datei schreiben'));
    await settle(tester);
    expect([for (final change in app.source.coverEdits) change!.cover!.bytes], [png, png]);
    expect(app.source.edits.first.$2, isEmpty);

    app.source.coverEdits.clear();
    await tester.tap(find.text('Nacht'));
    await settle(tester);
    await tester.tap(find.byTooltip('Album bearbeiten'));
    await settle(tester);
    await tester.tap(find.text('Cover entfernen'));
    await settle(tester);
    await tester.tap(find.text('Speichern'));
    await settle(tester);
    expect(find.text('Cover: (entfernt)'), findsOneWidget);
    await tester.tap(find.text('In Datei schreiben'));
    await settle(tester);
    expect([for (final change in app.source.coverEdits) change!.cover], [null, null]);
  });

  // The matrix catches overflowing layouts, which fail a widget test by themselves.
  for (final (name, size, scale) in [
    ('small phone', const Size(320, 568), 1.0),
    ('phone with double text size', const Size(360, 740), 2.0),
    ('landscape', const Size(740, 360), 1.0),
    ('tablet', const Size(1024, 768), 1.3),
  ]) {
    testWidgets('all pages fit on: $name', (tester) async {
      await launch(tester, size: size, textScale: scale, locale: const Locale('de'));
      await tester.runAsync(() => app.repository.updateSettings((s) => s.copyWith(uiMode: UiMode.expert)));
      final items = app.container.read(libraryProvider).items;
      final player = app.container.read(playbackProvider.notifier);
      await player.playItems(items, startIndex: 2);
      await settle(tester);
      for (final area in ['Bibliothek', 'Suche', 'Mixe', 'Home']) {
        await tester.tap(find.text(area).last);
        await settle(tester);
      }
      await tester.runAsync(() => app.repository.recordPlay(items.first.id));
      await tester.tap(find.byTooltip('Hörstatistik'));
      await settle(tester);
      expect(find.text('Wiedergaben'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester);
      await tester.tap(find.byTooltip('Einstellungen'));
      await settle(tester);
      await tester.drag(find.byType(ListView).last, const Offset(0, -2000));
      await settle(tester);
      await tester.tap(find.byType(ListTile).last);
      await settle(tester);
      expect(find.text('Wiedergabe'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Audioinformationen'));
      await tester.tap(find.byTooltip('Audioinformationen'));
      await settle(tester);
      expect(find.text('Bitgenaue Ausgabe'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await settle(tester);
      await tester.ensureVisible(find.byTooltip('Warteschlange'));
      await tester.tap(find.byTooltip('Warteschlange'));
      await settle(tester);
      await tester.tapAt(const Offset(5, 5));
      await settle(tester);
      await tester.ensureVisible(find.byTooltip('Lesezeichen und Kapitel'));
      await tester.tap(find.byTooltip('Lesezeichen und Kapitel'));
      await settle(tester);
      expect(find.text('Lesezeichen'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await settle(tester);
      await tester.ensureVisible(find.byTooltip('Equalizer'));
      await tester.tap(find.byTooltip('Equalizer'));
      await settle(tester);
      expect(find.text('Equalizer verwenden'), findsOneWidget);
      for (final layout in ['31 Bänder', 'Parametrisch']) {
        await tester.ensureVisible(find.text(layout));
        await tester.tap(find.text(layout));
        await settle(tester);
      }
      await tester.scrollUntilVisible(find.text('Band hinzufügen'), 100, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('Band hinzufügen'));
      await settle(tester);
      await tester.scrollUntilVisible(find.text('Balance'), 200, scrollable: find.byType(Scrollable).last);
    });
  }

  testWidgets('the player takes on the colour of the cover, unless that is unwanted', (tester) async {
    await launch(tester);
    Future<Uint8List> cover(Color color) async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(color, BlendMode.src);
      final image = await recorder.endRecording().toImage(20, 20);
      return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    }

    await tester.runAsync(() async {
      app.source.covers['Blaue Stunde'] = await cover(const Color(0xFF1030E0));
      app.source.covers['Zweites Lied'] = Uint8List.fromList([1, 2, 3]);
    });
    app.container.invalidate(artworkCacheProvider); // The home page has already looked for covers.
    Future<void> set(AppSettings Function(AppSettings) change) async {
      await tester.runAsync(() => app.repository.updateSettings(change));
      await settle(tester);
      await settle(tester); // The colours take a moment to blend, in the app and then in the player.
    }

    await set((s) => s.copyWith(theme: AppTheme.light, accent: AccentColor.orange));
    final items = app.container.read(libraryProvider).items;
    await app.container.read(playbackProvider.notifier).playItems(items.take(2).toList());
    await settle(tester);
    await tester.tap(find.byType(ListTile).last); // mini player
    await settle(tester);
    ColorScheme colors() => Theme.of(tester.element(find.byType(NowPlayingPage))).colorScheme;
    double hue() => HSLColor.fromColor(colors().primary).hue;
    final orange = auraTheme(Brightness.light, accent: AccentColor.orange).colorScheme;
    expect(hue(), inInclusiveRange(210, 260));

    await set((s) => s.copyWith(coverColors: false));
    expect(colors().primary, orange.primary);
    await set((s) => s.copyWith(coverColors: true));
    expect(hue(), inInclusiveRange(210, 260));
    await set((s) => s.copyWith(highContrast: true));
    expect(colors().surface, Colors.white);
    await set((s) => s.copyWith(highContrast: false));

    await app.container.read(playbackProvider.notifier).next();
    await settle(tester);
    expect(colors().primary, orange.primary, reason: 'the cover of the second song is broken');
    expect(tester.takeException(), isNull);
  });

  testWidgets('any accent colour can be chosen', (tester) async {
    await launch(tester);
    await tester.tap(find.byTooltip('Einstellungen'));
    await settle(tester);
    expect(find.bySemanticsLabel('Eigene Farbe'), findsNothing);
    await tester.tap(find.text('Violett'));
    await settle(tester);
    await tester.tap(find.text('Eigene Farbe').last);
    await settle(tester);
    final slider = tester.getRect(find.byType(Slider));
    await tester.tapAt(Offset(slider.left + 26, slider.center.dy));
    await settle(tester);
    final settings = app.container.read(currentSettingsProvider);
    expect((settings.accent, settings.accentHue), (AccentColor.custom, 0));
    final shown = Theme.of(tester.element(find.byType(Slider))).colorScheme.primary;
    expect(HSLColor.fromColor(shown).hue, anyOf(lessThan(25), greaterThan(335)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a device can get a sound of its own', (tester) async {
    await launch(tester);
    await app.container.read(playbackProvider.notifier).playItems(app.container.read(libraryProvider).items);
    await settle(tester);
    await tester.tap(find.byType(ListTile).last); // mini player
    await settle(tester);
    await tester.ensureVisible(find.byTooltip('Equalizer'));
    await tester.tap(find.byTooltip('Equalizer'));
    await settle(tester);
    expect(find.textContaining('Eigener Klang'), findsNothing, reason: 'it is not known where the sound comes out');

    app.outputs.add((id: 'name:Box', name: 'Box'));
    await settle(tester);
    await tester.tap(find.text('Eigener Klang für „Box“'));
    await settle(tester);
    await tester.tap(find.text('Equalizer verwenden'));
    await settle(tester);
    AppSettings settings() => app.container.read(currentSettingsProvider);
    expect((settings().equalizer.enabled, settings().soundOf('name:Box').equalizer.enabled), (false, true));

    app.outputs.add((id: 'wired', name: null));
    await settle(tester);
    expect(find.text('Eigener Klang für „Kabelkopfhörer“'), findsOneWidget);
    expect(tester.widgetList<SwitchListTile>(find.byType(SwitchListTile)).map((tile) => tile.value), [false, false]);

    app.outputs.add((id: 'name:Box', name: 'Box'));
    await settle(tester);
    await tester.tap(find.text('Eigener Klang für „Box“'));
    await settle(tester);
    await tester.tap(find.text('Löschen'));
    await settle(tester);
    expect(settings().deviceSounds, isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final (size, textScale) in [
    (const Size(320, 568), 1.0),
    (const Size(320, 568), 2.0),
    (const Size(360, 740), 1.0),
    (const Size(740, 360), 2.0),
    (const Size(1024, 768), 1.0),
  ]) {
    testWidgets('every player layout fits $size at text scale $textScale', (tester) async {
      final semantics = tester.ensureSemantics();
      await launch(tester, size: size, textScale: textScale);
      final player = app.container.read(playbackProvider.notifier);
      final items = app.container.read(libraryProvider).items;
      app.shortcuts.add(AppShortcut.shuffle);
      await settle(tester);
      // The longest title, and something spoken, which has other buttons.
      for (final item in [items[2], items[3]]) {
        await player.playItems([item]);
        for (final layout in PlayerLayout.values) {
          await tester.runAsync(() => app.repository.updateSettings((s) => s.copyWith(playerLayout: layout)));
          await settle(tester);
          expect(tester.takeException(), isNull, reason: layout.name);
          expect(find.text(item.title), findsOneWidget, reason: layout.name);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: layout.name);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: layout.name);
          await expectLater(tester, meetsGuideline(textContrastGuideline), reason: layout.name);
        }
      }
      semantics.dispose();
    });
  }

  testWidgets('waveform and bars show the song, and the song can be entered anywhere', (tester) async {
    await launch(tester);
    app.analyses['Blaue Stunde'] = SoundAnalysis(
      waveform: Uint8List.fromList([for (var i = 0; i < SoundAnalysis.waveformLength; i++) i % 256]),
      spectrum: Uint8List(SoundAnalysis.bands * 4000)..fillRange(0, SoundAnalysis.bands * 4000, 255),
      bpm: 120,
      features: Float32List(3),
    );
    final items = app.container.read(libraryProvider).items;
    final song = items.firstWhere((item) => item.title == 'Blaue Stunde');
    app.shortcuts.add(AppShortcut.shuffle);
    await settle(tester);
    await app.container.read(playbackProvider.notifier).playItems([song]);
    Future<void> set(AppSettings Function(AppSettings) change) async {
      await tester.runAsync(() => app.repository.updateSettings(change));
      await settle(tester);
    }

    await set((s) => s.copyWith(playerLayout: PlayerLayout.waveform));
    expect(app.listened, contains('Blaue Stunde'));
    await tester.tapAt(tester.getCenter(find.byType(WaveformBar)) - const Offset(0, 20));
    await settle(tester);
    expect(app.engine.log.last, startsWith('seek'));

    await set((s) => s.copyWith(playerLayout: PlayerLayout.audiophile));
    await settle(tester);
    double bar() => tester
        .widget<AnimatedFractionallySizedBox>(
          find.descendant(of: find.byType(Visualizer), matching: find.byType(AnimatedFractionallySizedBox)).first,
        )
        .heightFactor!;
    expect(bar(), 1);
    await set((s) => s.copyWith(visualizer: false));
    expect(
      find.descendant(of: find.byType(Visualizer), matching: find.byType(AnimatedFractionallySizedBox)),
      findsNothing,
    );
  });

  testWidgets('the player layout is chosen in the player, and the large buttons work', (tester) async {
    await launch(tester);
    app.shortcuts.add(AppShortcut.shuffle);
    await settle(tester);
    await tester.tap(find.byTooltip('Player-Ansicht'));
    await settle(tester);
    await tester.tap(find.text('Unterwegs: große Tasten'));
    await settle(tester);
    expect(find.byType(Slider), findsNothing);
    final first = app.container.read(currentItemProvider);
    await tester.tap(find.bySemanticsLabel('Pause'));
    await settle(tester);
    expect(app.container.read(playbackProvider).playing, isFalse);
    await tester.tap(find.bySemanticsLabel('Weiter'));
    await settle(tester);
    expect(app.container.read(currentItemProvider), isNot(first));

    // Simple mode has no such button, unless it is needed to get back.
    await tester.runAsync(() => app.repository.updateSettings((s) => s.copyWith(uiMode: UiMode.simple)));
    await settle(tester);
    await tester.tap(find.byTooltip('Player-Ansicht'));
    await settle(tester);
    await tester.tap(find.text('Klassisch'));
    await settle(tester);
    expect(find.byTooltip('Player-Ansicht'), findsNothing);
    expect(find.byType(Slider), findsOneWidget);
  });

  testWidgets('the app lock hides everything until the owner is there', (tester) async {
    await launch(tester);
    await tester.runAsync(() => app.repository.updateSettings((s) => s.copyWith(appLock: true, appLockMinutes: 1)));
    await settle(tester);
    expect(find.text('Home'), findsWidgets, reason: 'turning it on does not lock the owner out');
    Future<void> away(Duration time) async {
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      app.now = app.now.add(time);
      for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await settle(tester);
    }

    app.lock.opens = false;
    await away(const Duration(seconds: 30));
    expect(find.text('AURA ist gesperrt'), findsNothing);
    final semantics = tester.ensureSemantics();
    await away(const Duration(minutes: 2));
    expect(app.lock.asked, 1);
    expect(find.text('AURA ist gesperrt'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
    expect(find.bySemanticsLabel('Home'), findsNothing);
    semantics.dispose();
    app.lock.opens = true;
    await tester.tap(find.text('Entsperren'));
    await settle(tester);
    expect(find.text('AURA ist gesperrt'), findsNothing);
    expect(find.text('Home'), findsWidgets);
  });

  testWidgets('files in the vault are shown to the owner only and play without a name on the lock screen', (
    tester,
  ) async {
    final folder = Directory.systemTemp.createTempSync('aura_vault_page');
    addTearDown(() => folder.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    await launch(tester);
    app.vault = Directory('${folder.path}/vault');
    app.lock.opens = false;
    await tester.tap(find.byTooltip('Einstellungen'));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Tresor'), 200, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(find.text('Tresor'));
    await settle(tester);
    await tester.tap(find.text('Tresor'));
    await settle(tester);
    expect(find.text('Der Tresor ist gesperrt'), findsOneWidget);
    expect(find.byTooltip('Dateien hinzufügen'), findsNothing);
    app.lock.opens = true;
    await tester.tap(find.text('Entsperren'));
    await settle(tester);
    expect(find.byTooltip('Dateien hinzufügen'), findsOneWidget);
    expect(app.secrets.values, contains('vault_key'));
  });

  testWidgets('a copy is deleted after asking, and only then', (tester) async {
    await launch(tester);
    Future<void> delete(String answer) async {
      await tester.tap(find.text('Bibliothek').last);
      await settle(tester);
      await tester.tap(find.text('Titel'));
      await settle(tester);
      await tester.longPress(find.text('Blaue Stunde').last);
      await settle(tester);
      await tester.ensureVisible(find.text('Vom Gerät löschen'));
      await tester.tap(find.text('Vom Gerät löschen'));
      await settle(tester);
      await tester.tap(find.text(answer));
      await settle(tester);
    }

    await delete('Abbrechen');
    expect(app.source.deleted, isEmpty);
    app.source.allowsDelete = false;
    await delete('Löschen');
    expect(find.text('Die Datei wurde nicht gelöscht.'), findsOneWidget);
    app.source.allowsDelete = true;
    await delete('Löschen');
    expect(app.source.deleted, ['Blaue Stunde']);
    await settle(tester);
    expect(app.container.read(libraryProvider).items.map((item) => item.title), isNot(contains('Blaue Stunde')));
  });

  testWidgets('a video has a player of its own, whose gestures can be switched off', (tester) async {
    const film = 'Urlaub';
    await launch(
      tester,
      library: [
        ...files,
        testFile(film, kind: MediaKind.video),
      ],
      size: const Size(740, 360),
    );
    await tester.tap(find.text('Bibliothek').last);
    await settle(tester);
    await tester.ensureVisible(find.text('Videos'));
    await tester.tap(find.text('Videos'));
    await settle(tester);
    await tester.tap(find.text(film));
    await settle(tester);
    expect(find.byTooltip('Bildschirm sperren'), findsOneWidget);
    for (final mix in Mix.values) {
      expect(app.container.read(mixProvider(mix)).map((item) => item.title), isNot(contains(film)));
    }

    Future<void> doubleTap() async {
      for (var i = 0; i < 2; i++) {
        await tester.tapAt(const Offset(700, 120));
        await tester.pump(const Duration(milliseconds: 60));
      }
      await settle(tester);
    }

    await doubleTap();
    expect(app.engine.log.last, 'seek 10');
    await tester.dragFrom(const Offset(200, 120), const Offset(370, 0));
    await settle(tester);
    expect(app.engine.log.last, startsWith('seek 5'));
    await tester.runAsync(() => app.repository.updateSettings((s) => s.copyWith(videoGestures: false)));
    await settle(tester);
    final before = app.engine.log.length;
    await doubleTap();
    expect(app.engine.log, hasLength(before));

    await tester.pump(const Duration(seconds: 1));
    if (find.byTooltip('Bildschirm sperren').evaluate().isEmpty) await tester.tapAt(const Offset(700, 120));
    await settle(tester);
    await tester.ensureVisible(find.byTooltip('Bildschirm sperren'));
    await tester.tap(find.byTooltip('Bildschirm sperren'));
    await settle(tester);
    expect(find.byTooltip('Bildschirm sperren'), findsNothing);
    await tester.tap(find.text('Bildschirm entsperren'));
    await settle(tester);
    expect(find.byTooltip('Bildschirm sperren'), findsOneWidget);
    await tester.tap(find.byTooltip('Schließen'));
    await settle(tester);
  });

  for (final (size, textScale) in [
    (const Size(320, 568), 1.0),
    (const Size(320, 568), 2.0),
    (const Size(740, 360), 2.0),
  ]) {
    testWidgets('the video player fits $size at text scale $textScale', (tester) async {
      final semantics = tester.ensureSemantics();
      final film = testFile('Ein Film mit einem besonders langen Titel', kind: MediaKind.video);
      await launch(tester, library: [film], size: size, textScale: textScale);
      await app.container.read(playbackProvider.notifier).playItems(app.container.read(videosProvider));
      app.shortcuts.add(AppShortcut.resume);
      await settle(tester);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.ensureVisible(find.byTooltip('Ton und Untertitel'));
      await tester.tap(find.byTooltip('Ton und Untertitel'));
      await settle(tester);
      expect(find.text('Tonspur'), findsOneWidget);
      semantics.dispose();
    });
  }

  testWidgets('duplicates are listed with their location and can be played', (tester) async {
    final song = testFile('Blaue Stunde', artist: 'Müller');
    await launch(
      tester,
      library: [
        song,
        ScannedFile(
          path: 'Alt/Kopie.flac',
          uri: 'copy',
          title: song.title,
          artist: song.artist,
          durationMs: song.durationMs,
          sizeBytes: 31000000,
          mimeType: 'audio/flac',
        ),
        testFile('Zweites Lied', artist: 'Müller'),
      ],
    );
    await tester.tap(find.byTooltip('Einstellungen'));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Doppelte Titel'), 200, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(find.text('Doppelte Titel'));
    await settle(tester);
    await tester.tap(find.text('Doppelte Titel'));
    await settle(tester);
    expect(find.text('Blaue Stunde · Müller'), findsOneWidget);
    expect(find.text('Music/Blaue Stunde.mp3'), findsOneWidget);
    expect(find.text('Music/Zweites Lied.mp3'), findsNothing);
    expect(find.text('FLAC · 31 MB · 3:00'), findsOneWidget);
    await tester.tap(find.text('Alt/Kopie.flac'));
    await settle(tester);
    expect(app.engine.log, ['load copy@0']);

    app.source.files = [song];
    unawaited(app.container.read(scanProvider.notifier).refresh());
    await settle(tester);
    expect(find.text('Keine doppelten Titel gefunden'), findsOneWidget);
  });

  for (final (theme, contrast) in [
    for (final theme in [AppTheme.light, AppTheme.dark, AppTheme.amoled]) (theme, false),
    (AppTheme.light, true),
    (AppTheme.dark, true),
  ]) {
    testWidgets('meets accessibility guidelines: ${theme.name}${contrast ? ' with high contrast' : ''}', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await launch(tester);
      await tester.runAsync(
        () => app.repository.updateSettings((s) => s.copyWith(theme: theme, highContrast: contrast)),
      );
      await app.container.read(playbackProvider.notifier).playItems(app.container.read(libraryProvider).items);
      await settle(tester);

      Future<void> check() async {
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      await check();
      await tester.runAsync(() => app.repository.recordPlay(app.container.read(songsProvider).first.id));
      await tester.tap(find.byTooltip('Hörstatistik'));
      await settle(tester);
      await check();
      await tester.tap(find.text('Suche'));
      await settle(tester);
      await check();
      await tester.tap(find.text('Bibliothek'));
      await settle(tester);
      await check();
      await tester.tap(find.byType(ListTile).last);
      await settle(tester);
      await check();
      app.source.words = parseLyrics('[00:00]Erste\n[00:09]Zweite');
      await tester.tap(find.byTooltip('Songtext'));
      await settle(tester);
      expect(find.text('Zweite'), findsOneWidget);
      await check();
      semantics.dispose();
    });
  }
}
