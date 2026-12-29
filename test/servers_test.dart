import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aura/library/local_streams.dart';
import 'package:aura/network/cloud.dart';
import 'package:aura/network/remote_folder.dart';
import 'package:aura/network/servers.dart';
import 'package:aura/playback/playback_controller.dart';
import 'package:aura/providers.dart';
import 'package:aura/ui/app.dart';
import 'package:aura_core/aura_core.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

final _server = Server(id: 'nas', name: 'NAS', address: Uri.parse('smb://nas/Musik'), user: 'ich');

/// Fails as soon as anything wants to talk to another device.
final class _Offline extends IOOverrides {
  final tried = <String>[];

  Never _refuse(Object host) {
    tried.add('$host');
    throw const SocketException('This should not have been tried');
  }

  @override
  Future<Socket> socketConnect(host, int port, {sourceAddress, int sourcePort = 0, Duration? timeout}) =>
      _refuse(host as Object);
  @override
  Future<ConnectionTask<Socket>> socketStartConnect(host, int port, {sourceAddress, int sourcePort = 0}) =>
      _refuse(host as Object);
}

final class _FakeCloud implements Cloud {
  _FakeCloud(this.page);

  final Uri page;
  bool browser = true;
  CloudAccount? account;
  bool closed = false;

  @override
  Future<BrowserSignIn> signIn() async {
    if (!browser) throw const RemoteException(RemoteProblem.unexpected);
    return (page: page, account: () async => account);
  }

  @override
  Future<Uri> filesOf(CloudAccount account) async => Uri.parse('https://cloud.example.org/remote.php/dav/files/ich');

  @override
  void close() => closed = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('understands addresses the way people type them', () {
    String? parse(String text) => parseServerAddress(text)?.toString();
    expect(parse(r'\\nas\Musik\Neue Alben'), 'smb://nas/Musik/Neue%20Alben');
    expect(parse('//nas/Musik/'), 'smb://nas/Musik');
    expect(parse(' cloud.example.org/dav '), 'https://cloud.example.org/dav');
    expect(parse('http://10.0.0.2:8080/dav/'), 'http://10.0.0.2:8080/dav');
    expect(parse('https://ich:geheim@cloud.example.org/x?y=1#z'), 'https://cloud.example.org/x');
    for (final wrong in ['', 'smb://nas', 'ftp://nas/x', 'file:///etc', 'https://', 'a b']) {
      expect(parse(wrong), isNull, reason: wrong);
    }
  });

  group('With the app', () {
    late TestApp app;
    late Directory temporary;

    setUp(() {
      app = TestApp([testFile('Ozean', artist: 'Vela'), testFile('Wald', artist: 'Vela')]);
      temporary = Directory.systemTemp.createTempSync('aura_servers');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => temporary.path,
      );
    });
    tearDown(() async {
      app.container.dispose();
      temporary.deleteSync(recursive: true);
    });

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> start(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(400, 1400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.localeTestValue = const Locale('de');
      tester.platformDispatcher.localesTestValue = const [Locale('de')];
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(UncontrolledProviderScope(container: app.container, child: const AuraApp()));
      await settle(tester);
    }

    Future<void> openServers(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Einstellungen').first);
      await settle(tester);
      await tester.scrollUntilVisible(find.text('Eigene Server'), 300, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('Eigene Server'));
      await settle(tester);
    }

    testWidgets('nothing connects to anything unless a server was set up', (tester) async {
      final offline = _Offline();
      await IOOverrides.runWithIOOverrides(() async {
        await start(tester);
        unawaited(app.container.read(syncProvider.notifier).syncIfDue());
        await settle(tester);
        for (final place in ['Bibliothek', 'Suche', 'Mixe', 'Home']) {
          await tester.tap(find.text(place).last);
          await settle(tester);
        }
        final items = app.container.read(itemsProvider).value!;
        unawaited(app.container.read(playbackProvider.notifier).playItems(items));
        await settle(tester);
        await openServers(tester);
        expect(find.text('Geräte synchronisieren'), findsNothing);
      }, offline);
      expect(offline.tried, isEmpty);
      expect(app.connections, isEmpty);
    });

    testWidgets('a server is saved once it has answered, and only trusted when asked', (tester) async {
      await start(tester);
      await openServers(tester);
      await tester.tap(find.text('Server hinzufügen'));
      await settle(tester);
      await tester.tap(find.text('NAS oder anderer Server'));
      await settle(tester);
      Finder field(String label) => find.widgetWithText(TextFormField, label);
      await tester.enterText(field('Adresse'), 'nas');
      await tester.enterText(field('Benutzername'), 'ich');
      await tester.enterText(field('Passwort'), 'geheim');

      app.folder.problem = RemoteProblem.refused;
      await tester.tap(find.text('Verbinden'));
      await settle(tester);
      expect(find.textContaining('lehnt Benutzername'), findsOneWidget);
      expect(app.secrets.values, isEmpty);

      app.folder.problem = RemoteProblem.untrusted;
      await tester.tap(find.text('Verbinden'));
      await settle(tester);
      expect(find.textContaining('ABCD 1234'), findsOneWidget);
      app.folder.problem = null;
      await tester.tap(find.text('Trotzdem verbinden'));
      await settle(tester);
      final (server, password) = app.connections.last;
      expect((server.fingerprint, password), ('abcd1234', 'geheim'));
      expect(app.secrets.values, {server.secretName: 'geheim'});
      expect(find.text('https://nas'), findsOneWidget);

      // The password must not go to another server than the one it was entered for.
      await tester.tap(find.byTooltip('Server bearbeiten'));
      await settle(tester);
      await tester.enterText(field('Adresse'), 'https://other');
      await tester.tap(find.text('Verbinden'));
      await settle(tester);
      expect((app.connections.last.$1.fingerprint, app.connections.last.$2), (null, ''));

      await tester.tap(find.byTooltip('Server bearbeiten'));
      await settle(tester);
      await tester.tap(find.byTooltip('Löschen'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Löschen'));
      await settle(tester);
      expect(app.container.read(serversProvider).value, isEmpty);
      expect(app.secrets.values, isEmpty);
    });

    group('A cloud', () {
      final page = Uri.parse('https://cloud.example.org/login/v2/flow/abc');
      late _FakeCloud cloud;
      late List<Uri> opened;

      setUp(() {
        cloud = _FakeCloud(page);
        opened = [];
        app.cloud = cloud;
        app.openPage = (page) async {
          opened.add(page);
          return true;
        };
      });

      Finder field(String label) => find.widgetWithText(TextFormField, label);
      Future<void> openForm(WidgetTester tester) async {
        await start(tester);
        await openServers(tester);
        await tester.tap(find.text('Server hinzufügen'));
        await settle(tester);
        await tester.tap(find.text('Nextcloud oder ownCloud'));
        await settle(tester);
        await tester.enterText(field('Adresse'), 'cloud.example.org');
      }

      testWidgets('is set up with the address and the browser', (tester) async {
        await openForm(tester);
        await tester.tap(find.text('Im Browser anmelden'));
        await settle(tester);
        expect(opened, [page]);
        expect(find.textContaining('Bestätige die Anmeldung'), findsOneWidget);
        await tester.pump(const Duration(seconds: 2));
        await settle(tester);
        expect(app.connections, isEmpty);

        cloud.account = (user: 'ich@example.org', password: 'nur-für-aura');
        await tester.pump(const Duration(seconds: 2));
        await settle(tester);
        final (server, password) = app.connections.last;
        expect('${server.address}', 'https://cloud.example.org/remote.php/dav/files/ich');
        expect((server.user, password, server.isCloud), ('ich@example.org', 'nur-für-aura', true));
        expect(app.secrets.values, {server.secretName: 'nur-für-aura'});
        expect(find.text('cloud.example.org'), findsOneWidget);
        expect(cloud.closed, isTrue);
      });

      testWidgets('can be left alone while the browser is open', (tester) async {
        await openForm(tester);
        await tester.tap(find.text('Im Browser anmelden'));
        await settle(tester);
        await tester.tap(find.text('Abbrechen'));
        await settle(tester);
        cloud.account = (user: 'ich', password: 'zu spät');
        await tester.pump(const Duration(seconds: 2));
        await settle(tester);
        expect(app.secrets.values, isEmpty);
        expect(find.text('Im Browser anmelden'), findsOneWidget);
      });

      testWidgets('without such a sign-in takes an app password', (tester) async {
        cloud.browser = false;
        await openForm(tester);
        await tester.tap(find.text('Im Browser anmelden'));
        await settle(tester);
        expect(find.textContaining('bietet keine Anmeldung im Browser'), findsOneWidget);
        await tester.enterText(field('Benutzername'), 'ich');
        await tester.enterText(field('Passwort'), 'app-passwort');
        await tester.tap(find.text('Verbinden'));
        await settle(tester);
        expect(app.secrets.values.values, ['app-passwort']);

        // The folder can be changed later without anything else.
        await tester.tap(find.byTooltip('Server bearbeiten'));
        await settle(tester);
        await tester.enterText(field('Adresse'), 'https://cloud.example.org/remote.php/dav/files/ich/Musik');
        await tester.tap(find.text('Verbinden'));
        await settle(tester);
        final (server, password) = app.connections.last;
        expect((server.address.pathSegments.last, password), ('Musik', 'app-passwort'));
      });

      testWidgets('is not found where there is none', (tester) async {
        app.cloud = null;
        await openForm(tester);
        await tester.tap(find.text('Im Browser anmelden'));
        await settle(tester);
        expect(find.textContaining('gibt es keine Nextcloud'), findsOneWidget);
        expect(opened, isEmpty);
      });

      testWidgets('fits small screens and large text', (tester) async {
        await openForm(tester);
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        await settle(tester);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('a folder joins the library with a switch', (tester) async {
      app.folder.files.addAll({'Vela/Meer/Welle.mp3': List.filled(64, 0), 'Vela/Meer/Tiefe.mp3': List.filled(65, 0)});
      await start(tester);
      unawaited(app.container.read(serverActionsProvider).save(_server, 'geheim'));
      await settle(tester);
      await openServers(tester);
      await tester.tap(find.text('NAS'));
      await settle(tester);
      await tester.tap(find.text('Vela'));
      await settle(tester);
      await tester.tap(find.text('In die Bibliothek aufnehmen'));
      for (var i = 0; i < 4; i++) {
        await settle(tester);
      }
      expect(find.textContaining('Zuletzt geprüft am'), findsOneWidget);
      await tester.tap(find.text('Meer'));
      await settle(tester);
      expect(find.text('Gehört schon durch „Vela“ dazu'), findsOneWidget);

      await tester.tap(find.text('Suche').last);
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'welle');
      await settle(tester);
      expect(find.text('Welle'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Auf einem Server')), findsOneWidget);
      await tester.longPress(find.text('Welle'));
      await settle(tester);
      expect(find.text('Zu Playlist hinzufügen'), findsOneWidget);
      expect(find.text('Vom Gerät löschen'), findsNothing);
      await tester.tapAt(const Offset(200, 10));
      await settle(tester);

      await tester.tap(find.text('Home').last);
      await settle(tester);
      await tester.tap(find.byType(BackButton).last);
      await settle(tester);
      await tester.tap(find.byType(BackButton).last);
      await settle(tester);
      await tester.tap(find.byType(BackButton).last);
      await settle(tester);
      expect(find.text('Ordner in der Bibliothek'), findsOneWidget);
      await tester.tap(find.text('NAS · Vela'));
      await settle(tester);
      await tester.tap(find.text('In die Bibliothek aufnehmen'));
      await settle(tester);
      expect(app.container.read(songsProvider).map((item) => item.title), ['Ozean', 'Wald']);
    });

    testWidgets('somebody without music here finds the way to a server', (tester) async {
      app.container.dispose();
      app = TestApp([]);
      await start(tester);
      await tester.tap(find.text('Aus der eigenen Cloud abspielen'));
      await settle(tester);
      expect(find.text('Server hinzufügen'), findsOneWidget);
    });

    testWidgets('a folder is played with everything inside, and tells what it knows', (tester) async {
      app.folder.files.addAll({
        'Vela/2 Wald/1 Baum.mp3': utf8.encode('Baum'),
        'Vela/1 Ozean/2 Tiefe.mp3': utf8.encode('Tiefe'),
        // An ID3 tag with nothing but a title.
        'Vela/1 Ozean/1 Welle.mp3': [
          ...[...'ID3'.codeUnits, 3, 0, 0, 0, 0, 0, 17],
          ...[...'TIT2'.codeUnits, 0, 0, 0, 7, 0, 0, 0, ...'Brandu'.codeUnits],
          ...List.filled(64, 0),
        ],
        'Vela/liesmich.txt': [1],
      });
      await start(tester);
      unawaited(app.container.read(serverActionsProvider).save(_server, 'geheim'));
      await settle(tester);
      await openServers(tester);
      await tester.tap(find.text('NAS'));
      await settle(tester);
      await tester.tap(find.byTooltip('Alles abspielen, auch aus Unterordnern'));
      await settle(tester);
      await settle(tester);
      final library = app.container.read(libraryProvider);
      expect(
        [for (final entry in app.container.read(playbackProvider).queue.entries) library[entry.mediaId]!.title],
        ['Brandu', '2 Tiefe', '1 Baum'],
      );
      expect(find.text('Brandu'), findsOneWidget);
      await tester.runAsync(app.container.read(localStreamsProvider).close);
    });

    testWidgets('music is played and downloaded from there', (tester) async {
      app.folder.files.addAll({
        'Alben/10 Ende.mp3': utf8.encode('zehn'),
        'Alben/2 Anfang.mp3': utf8.encode('zwei'),
        'Alben/cover.jpg': [1],
        'Alben/.versteckt.mp3': [1],
      });
      await start(tester);
      unawaited(app.container.read(serverActionsProvider).save(_server, 'geheim'));
      await settle(tester);
      await openServers(tester);
      await tester.tap(find.text('NAS'));
      await settle(tester);
      await tester.tap(find.text('Alben'));
      await settle(tester);
      expect(find.textContaining('cover'), findsNothing);
      expect(find.textContaining('versteckt'), findsNothing);
      expect(tester.getTopLeft(find.text('2 Anfang.mp3')).dy, lessThan(tester.getTopLeft(find.text('10 Ende.mp3')).dy));

      await tester.tap(find.text('10 Ende.mp3'));
      await settle(tester);
      expect(app.container.read(currentItemProvider)!.title, '10 Ende');
      expect(app.engine.log.last, startsWith('load http://127.0.0.1:'));

      await tester.tap(find.byTooltip('Alle laden'));
      for (var i = 0; i < 10 && app.source.imported.length < 2; i++) {
        await settle(tester);
      }
      await settle(tester);
      expect(app.source.imported, {'2 Anfang.mp3': 'zwei', '10 Ende.mp3': 'zehn'});
      expect(find.text('2 Dateien sind jetzt auf diesem Gerät'), findsOneWidget);
      expect(temporary.listSync(), isEmpty);

      app.folder.problem = RemoteProblem.unreachable;
      await tester.tap(find.byTooltip('Aktualisieren'));
      await settle(tester);
      expect(find.text('Der Server ist nicht erreichbar.'), findsOneWidget);
      app.folder.problem = null;
      await tester.tap(find.text('Erneut versuchen'));
      await settle(tester);
      expect(find.text('2 Anfang.mp3'), findsOneWidget);
      // Its server has a clock of its own.
      await tester.runAsync(app.container.read(localStreamsProvider).close);
    });

    testWidgets('the pages fit small screens and large text', (tester) async {
      app.folder.files['Ein sehr langer Name eines Titels, der nirgendwo ganz hineinpasst.flac'] = [1];
      await start(tester);
      unawaited(app.container.read(serverActionsProvider).save(_server, 'geheim'));
      await settle(tester);
      await openServers(tester);
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await settle(tester);
      final handle = tester.ensureSemantics();
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(tester.takeException(), isNull);
      }

      await check();
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -250));
      await settle(tester);
      await tester.tap(find.byTooltip('Server bearbeiten'));
      await settle(tester);
      await check();
      await tester.tap(find.byType(BackButton).last);
      await settle(tester);
      await tester.tap(find.text('NAS').first);
      await settle(tester);
      await check();
      handle.dispose();
    });

    test('devices come into step through the server', () async {
      final other = TestApp([testFile('Ozean', artist: 'Vela')])..folder = app.folder;
      addTearDown(other.container.dispose);
      for (final device in [app, other]) {
        // What the user interface does otherwise.
        device.container
          ..listen(serversProvider, (_, _) {})
          ..listen(syncSetupProvider, (_, _) {})
          ..listen(itemsProvider, (_, _) {});
        await device.container.read(scanProvider.notifier).refresh();
        await device.container.read(serverActionsProvider).save(_server, 'geheim');
      }
      Future<int> ocean(TestApp app) async =>
          (await app.container.read(itemsProvider.future)).firstWhere((item) => item.title == 'Ozean').id;
      SyncController sync(TestApp app) => app.container.read(syncProvider.notifier);
      Future<MediaStats> stats(TestApp app) async =>
          (await app.repository.watchStats().first)[await ocean(app)] ?? const MediaStats();

      await app.repository.setFavorite(await ocean(app), true);
      await sync(app).use(_server);
      expect(app.container.read(syncProvider), (running: false, problem: null));
      await sync(other).use(_server);
      expect((await stats(other)).favorite, isTrue);

      // Somebody else is faster.
      await other.repository.setRating(await ocean(other), 5);
      await app.repository.setFavorite(await ocean(app), false);
      final file = app.folder.files['AURA/sync.json']!;
      app.folder.beforeStore = () {
        app.folder.beforeStore = null;
        app.folder.files['AURA/sync.json'] = [...file, 10];
      };
      await sync(app).sync();
      await sync(other).sync();
      await sync(app).sync();
      for (final device in [app, other]) {
        expect(((await stats(device)).favorite, (await stats(device)).rating), (false, 5));
      }

      // What is not understood stays as it is, here and there.
      app.folder.files['AURA/sync.json'] = utf8.encode('{"format":"aura-sync","version":9}');
      await sync(app).sync();
      expect(app.container.read(syncProvider).problem, RemoteProblem.unexpected);
      expect(utf8.decode(app.folder.files['AURA/sync.json']!), contains('9'));

      // An empty one is what older versions could leave behind.
      app.folder.files['AURA/sync.json'] = [];
      await sync(app).sync();
      expect(app.container.read(syncProvider).problem, isNull);
      expect((await stats(app)).rating, 5);
      expect(app.folder.files['AURA/sync.json'], isNotEmpty);

      // Without the file, everything here is still wanted.
      app.folder.files.clear();
      await sync(app).sync();
      expect((await stats(app)).rating, 5);
      expect(app.folder.files, hasLength(1));

      final requests = app.connections.length;
      app.now = app.now.add(const Duration(minutes: 1));
      final content = app.folder.files['AURA/sync.json'];
      await app.repository.setRating(await ocean(app), 1);
      await sync(app).syncIfDue();
      expect(app.folder.files['AURA/sync.json'], content);
      app.now = app.now.add(const Duration(minutes: 10));
      await sync(app).syncIfDue();
      expect(app.folder.files['AURA/sync.json'], isNot(content));
      expect(app.connections, hasLength(requests));
    });
  });
}
