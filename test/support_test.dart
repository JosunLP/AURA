import 'dart:async';
import 'dart:io';

import 'package:aura/support.dart';
import 'package:aura/ui/app.dart';
import 'package:aura/ui/settings_page.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

final class _Store implements StoreSupport {
  List<SupportOffer> available = [(id: 'support_small', price: '1,99 €'), (id: 'support_large', price: '9,99 €')];
  final given = <String>[];
  Completer<SupportOutcome> outcome = Completer();

  @override
  Future<List<SupportOffer>> offers() async => available;

  @override
  Future<SupportOutcome> give(SupportOffer offer) {
    given.add(offer.id);
    return outcome.future;
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<TestApp> openSettings(WidgetTester tester, Support? support, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(360, 2000);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final app = TestApp([testFile('Blaue Stunde')])..support = support;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: app.container,
        child: const AuraApp(locale: Locale('de')),
      ),
    );
    await settle(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      app.container.dispose();
      await tester.pump(const Duration(seconds: 1));
    });
    unawaited(
      Navigator.of(tester.element(find.byType(Scaffold).first))
          .push(MaterialPageRoute<void>(builder: (_) => const SettingsPage())),
    );
    await settle(tester);
    return app;
  }

  Future<void> openSupport(WidgetTester tester) async {
    final entry = find.text('AURA unterstützen');
    await tester.scrollUntilVisible(entry, 800, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(entry);
    await tester.pump();
    await tester.tap(entry);
    await settle(tester);
  }

  testWidgets('without a way to pay, nobody is asked', (tester) async {
    await openSettings(tester, null);
    await tester.scrollUntilVisible(find.text('Über AURA'), 800, scrollable: find.byType(Scrollable).last);
    expect(find.text('Über AURA'), findsOneWidget);
    expect(find.text('AURA unterstützen'), findsNothing);
  });

  testWidgets('outside the stores, a page opens in the browser', (tester) async {
    final page = Uri.parse('https://example.org/me');
    final app = await openSettings(tester, WebSupport(page));
    await openSupport(tester);
    expect(app.supportPages, isEmpty);
    await tester.tap(find.text('example.org im Browser öffnen'));
    await settle(tester);
    expect(app.supportPages, [page]);
    expect(find.textContaining('Google'), findsNothing);
  });

  testWidgets('the store takes one payment at a time and says how it ended', (tester) async {
    final store = _Store();
    final app = await openSettings(tester, store, textScale: 2);
    await openSupport(tester);
    for (final (outcome, message) in [
      (SupportOutcome.given, 'Danke! Das hilft AURA weiter.'),
      (SupportOutcome.pending, 'Danke! Google Play wartet noch auf deine Zahlung.'),
      (SupportOutcome.failed, 'Das hat nicht geklappt. Bitte versuche es später noch einmal.'),
    ]) {
      store
        ..outcome = Completer()
        ..given.clear();
      await tester.tap(find.text('1,99 €'));
      await tester.pump();
      await tester.tap(find.text('9,99 €'), warnIfMissed: false);
      expect(store.given, ['support_small']);
      store.outcome.complete(outcome);
      await settle(tester);
      expect(find.text(message), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.text(message))).removeCurrentSnackBar();
      await settle(tester);
    }
    expect(find.textContaining('Browser'), findsNothing);
    expect(app.supportPages, isEmpty);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  });

  testWidgets('a store out of reach is no reason to wait', (tester) async {
    await openSettings(tester, _Store()..available = []);
    await openSupport(tester);
    expect(find.text('Google Play ist gerade nicht erreichbar.'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  group('the build decides on the way', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('app.aura/support');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('Google Play', () async {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => switch (call.method) {
          'way' => 'play',
          'offers' => [
            {'id': 'support_small', 'price': '1,99 €'},
          ],
          'give' => call.arguments == 'support_small' ? 'pending' : null,
          _ => throw MissingPluginException(),
        },
      );
      final store = (await findSupport())! as StoreSupport;
      final offers = await store.offers();
      expect(offers, [(id: 'support_small', price: '1,99 €')]);
      expect(await store.give(offers.single), SupportOutcome.pending);
      expect(await store.give((id: 'interrupted', price: '')), SupportOutcome.cancelled);

      messenger.setMockMethodCallHandler(channel, (_) async => throw PlatformException(code: 'unavailable'));
      expect(await store.offers(), isEmpty);
    });

    test('elsewhere', () async {
      messenger.setMockMethodCallHandler(channel, (_) async => 'https://example.org/me');
      expect(((await findSupport())! as WebSupport).page.host, 'example.org');
    });

    test('nobody answers', () async => expect(await findSupport(), isNull));
  });

  test('paying makes no difference: only the settings know of it', () {
    final knowing = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') &&
            RegExp(r"import '[./]*(support|support_page|ui/support_page)\.dart'").hasMatch(file.readAsStringSync()))
          file.path,
    ]..sort();
    expect(knowing, ['lib/main.dart', 'lib/ui/settings_page.dart', 'lib/ui/support_page.dart']);
  });
}
