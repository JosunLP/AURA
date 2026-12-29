import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aura/library/local_streams.dart';
import 'package:aura/network/remote_covers.dart';
import 'package:aura/network/remote_folder.dart';
import 'package:aura/network/remote_library.dart';
import 'package:aura/network/servers.dart';
import 'package:aura/playback/playback_controller.dart';
import 'package:aura/providers.dart';
import 'package:aura_core/aura_core.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// An MP3 file as far as its tags go.
List<int> song(String title, {String artist = 'Vela', String album = 'Ozean', String? cover}) {
  List<int> frame(String name, List<int> content) => [
    ...name.codeUnits,
    ...[content.length >> 24, content.length >> 16 & 255, content.length >> 8 & 255, content.length & 255, 0, 0],
    ...content,
  ];
  final frames = [
    for (final (name, text) in [('TIT2', title), ('TPE1', artist), ('TALB', album)])
      ...frame(name, [3, ...utf8.encode(text)]),
    if (cover != null) ...frame('APIC', [0, ...'image/png'.codeUnits, 0, 3, 0, ...utf8.encode(cover)]),
  ];
  return [
    ...'ID3'.codeUnits,
    ...[3, 0, 0, frames.length >> 21, frames.length >> 14 & 127, frames.length >> 7 & 127, frames.length & 127],
    ...frames,
    ...List.filled(64, 0),
  ];
}

/// Counts what is asked for, and lets tests get in between.
final class _Folder extends FakeFolder {
  final listed = <String>[];
  final fetched = <String>[];
  final closed = <String>{};
  FutureOr<void> Function(String path)? beforeRead;
  FutureOr<void> Function(String path)? beforeList;

  /// Folders the server knows by heart, and those it is not sure about.
  List<String>? unsure;

  @override
  Future<({List<RemoteEntry> files, List<String> unsure})?> find(String path) async {
    final unsure = this.unsure;
    if (unsure == null) return null;
    return (
      files: [
        for (final MapEntry(:key, :value) in files.entries)
          if ((path.isEmpty || key.startsWith('$path/')) && !unsure.any((folder) => key.startsWith('$folder/')))
            (name: key.split('/').last, path: key, isFolder: false, size: value.length, modified: dates[key] ?? 0),
      ],
      unsure: unsure,
    );
  }

  @override
  Future<List<RemoteEntry>> list(String path) async {
    listed.add(path);
    await beforeList?.call(path);
    if (closed.contains(path)) throw const RemoteException(RemoteProblem.refused);
    return super.list(path);
  }

  @override
  Stream<List<int>> read(String path, int start, int end) async* {
    fetched.add(path);
    await beforeRead?.call(path);
    if (problem case final problem?) throw RemoteException(problem);
    yield* super.read(path, start, end);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final server = Server(id: 'nas', name: 'NAS', address: Uri.parse('smb://nas/Musik'));
  const all = (server: 'nas', path: '');
  const rock = (server: 'nas', path: 'Rock');
  late TestApp app;
  late _Folder folder;
  late Directory temporary;

  setUp(() async {
    app = TestApp([testFile('Hier', artist: 'Vela')]);
    app.folder = folder = _Folder();
    folder.files.addAll({
      'Rock/1.mp3': song('Welle', cover: 'Bild'),
      'Rock/2.mp3': song('Tiefe'),
      'Rock/Live/3.mp3': song('Brandung', album: 'Live'),
      'Pop/4.mp3': song('Sand'),
      'Pop/Film.mkv': [1, 2, 3],
      'Pop/leer.mp3': [],
    });
    folder.dates.addAll({'Rock/1.mp3': 1000, 'Rock/2.mp3': 2000});
    temporary = Directory.systemTemp.createTempSync('aura_library');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => temporary.path,
    );
    app.container.listen(itemsProvider, (_, _) {});
    await app.container.read(serverActionsProvider).save(server, 'geheim');
    await app.container.read(scanProvider.notifier).refresh();
    app.container.listen(remoteShelvesProvider, (_, _) {});
  });
  tearDown(() async {
    await app.container.read(localStreamsProvider).close();
    app.container.dispose();
    temporary.deleteSync(recursive: true);
  });

  RemoteLibrary library() => app.container.read(remoteLibraryProvider.notifier);
  RemoteLibraryState state() => app.container.read(remoteLibraryProvider);
  Future<Map<String, MediaItem>> items() async => {
    for (final item in await app.repository.watchItems().first) item.title: item,
  };
  Future<Set<String>> titles() async => (await items()).keys.toSet();

  test('a folder joins the library with its tags, and leaves it without taking anything else along', () async {
    await library().include(rock);
    expect(await titles(), {'Hier', 'Welle', 'Tiefe', 'Brandung'});
    final song = (await items())['Welle']!;
    expect((song.artist, song.album, song.file.modifiedAtMs), ('Vela', 'Ozean', 1000));
    expect(app.container.read(remoteShelvesProvider).value, {rock: app.now});
    expect(state().reading, isNull);
    expect(state().problems, isEmpty);

    // A scan of this device does not touch it.
    await app.container.read(scanProvider.notifier).refresh();
    expect(await titles(), hasLength(4));

    await app.repository.createPlaylist('Liste', [song.id]);
    await library().exclude(rock);
    expect(await titles(), {'Hier'});
    expect(app.container.read(remoteShelvesProvider).value, isEmpty);
    await library().include(rock);
    expect((await items())['Welle']!.id, song.id);
  });

  test('a folder above takes the place of those inside', () async {
    await library().include(rock);
    folder.fetched.clear();
    await library().include(all);
    expect(app.container.read(remoteShelvesProvider).value!.keys, [all]);
    expect(await titles(), {'Hier', 'Welle', 'Tiefe', 'Brandung', 'Sand', 'Film'});
    expect(folder.fetched.toSet(), {'Pop/4.mp3'});
    expect(shelfOf([all], 'nas', 'Rock/Live'), all);
    expect(shelfOf([rock], 'nas', 'Rock 2'), isNull);
    expect(shelfOf([rock], 'other', 'Rock'), isNull);
  });

  test('only what has changed is read again', () async {
    await library().include(rock);
    final before = await items();
    folder.fetched.clear();
    await library().refreshIfDue();
    expect(folder.fetched, isEmpty);

    app.now = app.now.add(const Duration(hours: 13));
    folder.files
      ..['Rock/2.mp3'] = song('Tiefer')
      ..['Rock/Neu/1.mp3'] = folder.files.remove('Rock/1.mp3')!
      ..remove('Rock/Live/3.mp3');
    folder.dates['Rock/2.mp3'] = 3000;
    await library().refreshIfDue();
    expect(folder.fetched.toSet(), {'Rock/2.mp3', 'Rock/Neu/1.mp3'});
    final after = await items();
    expect(after.keys.toSet(), {'Hier', 'Welle', 'Tiefer'});
    // Moved, and changed.
    expect((after['Welle']!.id, after['Tiefer']!.id), (before['Welle']!.id, before['Tiefe']!.id));
  });

  test('without a connection everything stays, and reading goes on where it was', () async {
    folder.beforeRead = (path) {
      if (path != 'Rock/1.mp3') folder.problem = RemoteProblem.unreachable;
    };
    await library().include(rock);
    expect(state().problems, {rock: RemoteProblem.unreachable});
    // What is not read yet goes by its file name.
    expect(await titles(), hasLength(4));
    expect(await titles(), contains('3'));

    // Not asked all the time.
    folder.listed.clear();
    await library().refreshIfDue();
    expect(folder.listed, isEmpty);
    app.now = app.now.add(const Duration(minutes: 6));
    await library().refreshIfDue();
    expect(await titles(), hasLength(4));

    folder
      ..problem = null
      ..beforeRead = null;
    await library().refresh();
    expect(await titles(), {'Hier', 'Welle', 'Tiefe', 'Brandung'});
    expect(state().problems, isEmpty);
  });

  test('a folder that cannot be opened keeps what is known from it, and does not keep out the others', () async {
    await library().include(all);
    folder.closed.add('Rock/Live');
    folder.files['Pop/5.mp3'] = song('Kies');
    await library().refresh();
    expect(await titles(), containsAll(['Brandung', 'Kies']));
  });

  test('a server that knows its files is not asked for each folder', () async {
    folder.unsure = ['Pop'];
    folder.files.addAll({
      'Rock/.trash/5.mp3': song('Müll'),
      'Rock/Text.txt': [1],
    });
    await library().include(all);
    expect(await titles(), {'Hier', 'Welle', 'Tiefe', 'Brandung', 'Sand', 'Film'});
    expect(folder.listed, ['Pop']);

    // What has gone there goes here.
    folder.files.remove('Rock/1.mp3');
    await library().refresh();
    expect(await titles(), {'Hier', 'Tiefe', 'Brandung', 'Sand', 'Film'});
  });

  test('a connection that breaks for a moment is no reason to give up', () async {
    var breaks = 2;
    folder.beforeList = (path) {
      if (path == 'Rock' && breaks-- > 0) throw const RemoteException(RemoteProblem.unreachable);
    };
    await library().include(all);
    expect(await titles(), containsAll(['Welle', 'Sand']));
    expect(state().problems, isEmpty);
  });

  test('a folder the server does not answer for is told, and does not keep out the others', () async {
    folder.beforeList = (path) {
      if (path == 'Rock/Live') throw const RemoteException(RemoteProblem.busy);
    };
    await library().include(all);
    expect(await titles(), containsAll(['Welle', 'Tiefe', 'Sand']));
    expect(state().problems, {all: RemoteProblem.busy});
    expect(app.container.read(remoteShelvesProvider).value, {all: null});
  });

  test('songs appear while others are still being looked for', () async {
    final reached = Completer<void>();
    final goOn = Completer<void>();
    folder.files['Rock/Live/Tief/Tiefer/6.mp3'] = song('Grund');
    folder.beforeList = (path) async {
      if (path == 'Rock/Live') await Future<void>.delayed(const Duration(milliseconds: 4100));
      if (path != 'Rock/Live/Tief/Tiefer') return;
      reached.complete();
      await goOn.future;
    };
    final including = library().include(all);
    await reached.future;
    expect(await titles(), containsAll(['Welle', 'Brandung', 'Sand']));
    expect((state().reading, state().total, state().done), (all, 0, 5));
    goOn.complete();
    await including;
    expect(await titles(), contains('Grund'));
  });

  test('a mistake does not look like work', () async {
    folder.files['Rock/2.mp3'] = 'ID3'.codeUnits;
    await library().include(rock);
    expect(await titles(), {'Hier', 'Welle', '2', 'Brandung'});

    folder.beforeList = (_) => throw StateError('unexpected');
    final errors = <Object>[];
    await runZonedGuarded(library().refresh, (error, _) => errors.add(error));
    expect(errors, hasLength(1));
    expect(state().reading, isNull);
    expect(state().problems, {rock: RemoteProblem.unexpected});
  });

  test('without space on this device, tags are read later', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    for (final method in ['getTemporaryDirectory', 'getApplicationCacheDirectory']) {
      messenger.setMockMethodCallHandler(
        paths,
        (call) async => call.method == method ? '/dev/null/full' : temporary.path,
      );
      app.container.invalidate(remoteCoversProvider);
      await library().include(rock);
      expect(state().problems, {rock: RemoteProblem.storage}, reason: method);
      expect(await titles(), {'Hier', '1', '2', '3'});
      expect(app.container.read(remoteShelvesProvider).value, {rock: null});
    }

    // Not only after a restart.
    messenger.setMockMethodCallHandler(paths, (_) async => temporary.path);
    await library().refresh();
    expect(await titles(), {'Hier', 'Welle', 'Tiefe', 'Brandung'});
    expect(state().problems, isEmpty);
  });

  test('reading ends when somebody changes their mind', () async {
    folder.beforeRead = (_) => Future<void>.delayed(const Duration(milliseconds: 5));
    final including = library().include(all);
    while (folder.fetched.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    await library().exclude(all);
    await including;
    expect(await titles(), {'Hier'});

    await library().include(rock);
    await app.container.read(serverActionsProvider).delete(server);
    expect(await titles(), {'Hier'});
    expect(app.container.read(remoteShelvesProvider).value, isEmpty);
  });

  test('its songs are played like others, and are the same in the folder on the server', () async {
    await library().include(rock);
    await pumpEventQueue();
    app.container.listen(playbackProvider, (_, _) {});
    final all = await items();
    final player = app.container.read(playbackProvider.notifier);
    // The way to the server is only prepared when it is needed.
    await player.playItems([all['Hier']!, all['Welle']!, all['Tiefe']!]);
    while (app.engine.next == null) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final address = app.engine.next!;
    expect(address, startsWith('http://127.0.0.1:'));
    final answer = await HttpOverrides.runWithHttpOverrides(
      () async => (await (await HttpClient().getUrl(Uri.parse(address))).close()).expand((part) => part).toList(),
      _Direct(),
    );
    expect(answer, folder.files['Rock/1.mp3']);
    player.setRepeat(QueueRepeat.all);
    expect(app.engine.next, address);

    await player.next();
    app.engine.measured.add(const Duration(minutes: 2));
    app.engine.listen(Duration.zero, const Duration(seconds: 61));
    await player.next();
    await pumpEventQueue();
    expect((await items())['Welle']!.file.duration, const Duration(minutes: 2));
    expect((await app.repository.watchStats().first)[all['Welle']!.id]!.playCount, 1);
    // Without guests, the queue is remembered.
    expect((await app.repository.loadSession())!.queue.entries, hasLength(3));

    final entries = await folder.list('Rock');
    await app.container.read(serverActionsProvider).play('nas', [...entries.where((entry) => !entry.isFolder)], 1);
    expect(app.container.read(currentItemProvider)!.id, all['Tiefe']!.id);
  });

  test('covers are fetched once for an album, and again when a song has changed', () async {
    await library().include(rock);
    final songs = await items();
    folder.fetched.clear();
    final covers = app.container.read(remoteCoversProvider);
    Future<String?> cover(String title) async {
      final bytes = await covers.of(songs[title]!.file);
      return bytes == null ? null : utf8.decode(bytes);
    }

    expect(await cover('Welle'), 'Bild');
    expect(await cover('Tiefe'), 'Bild');
    expect(await cover('Brandung'), isNull);
    expect(await cover('Brandung'), isNull);
    expect(folder.fetched.toSet(), {'Rock/1.mp3', 'Rock/Live/3.mp3'});

    folder.files['Rock/1.mp3'] = song('Welle', cover: 'Neues Bild');
    folder.dates['Rock/1.mp3'] = 4000;
    await library().refresh();
    app.container.invalidate(remoteCoversProvider);
    expect(
      utf8.decode((await app.container.read(remoteCoversProvider).of((await items())['Welle']!.file))!),
      'Neues Bild',
    );
  });
}

final class _Direct extends HttpOverrides {}
