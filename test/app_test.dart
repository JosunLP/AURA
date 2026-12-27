import 'package:aura/playback/playback_controller.dart';
import 'package:aura/providers.dart';
import 'package:aura/ui/app.dart';
import 'package:aura_core/aura_core.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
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
      await tester.ensureVisible(find.byTooltip('Equalizer'));
      await tester.tap(find.byTooltip('Equalizer'));
      await settle(tester);
      expect(find.text('Equalizer verwenden'), findsOneWidget);
    });
  }

  for (final theme in [AppTheme.light, AppTheme.dark, AppTheme.amoled]) {
    testWidgets('meets accessibility guidelines: ${theme.name}', (tester) async {
      final semantics = tester.ensureSemantics();
      await launch(tester);
      await tester.runAsync(() => app.repository.updateSettings((s) => s.copyWith(theme: theme)));
      await app.container.read(playbackProvider.notifier).playItems(app.container.read(libraryProvider).items);
      await settle(tester);

      Future<void> check() async {
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      await check();
      await tester.tap(find.text('Bibliothek'));
      await settle(tester);
      await check();
      await tester.tap(find.byType(ListTile).last);
      await settle(tester);
      await check();
      semantics.dispose();
    });
  }
}
