import 'dart:async';
import 'dart:io';

import 'package:aura/app_shortcuts.dart';
import 'package:aura/library/analysis.dart';
import 'package:aura/library/media_source.dart';
import 'package:aura/library/opened_files.dart';
import 'package:aura/library/tag_edit.dart';
import 'package:aura/network/cloud.dart';
import 'package:aura/network/remote_folder.dart';
import 'package:aura/network/servers.dart';
import 'package:aura/support.dart';
import 'package:aura/ui/servers_page.dart';
import 'package:aura/ui/support_page.dart';
import 'package:aura/playback/audio_output.dart';
import 'package:aura/playback/player_engine.dart';
import 'package:aura/providers.dart';
import 'package:aura/security/device_lock.dart';
import 'package:aura/security/secrets.dart';
import 'package:aura/security/vault.dart';
import 'package:aura_core/aura_core.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

ScannedFile testFile(
  String title, {
  MediaKind kind = MediaKind.music,
  String? artist,
  String? album,
  int minutes = 3,
  String? uri,
}) => ScannedFile(
  path: 'Music/$title.mp3',
  uri: uri ?? title,
  title: title,
  artist: artist,
  album: album,
  durationMs: minutes * 60000,
  sizeBytes: 1000 + title.length,
  mimeType: 'audio/mpeg',
  kind: kind,
);

/// Records what it is told and lets tests play the part of the real player.
final class FakeEngine implements PlayerEngine {
  final log = <String>[];
  String? next;
  Duration fade = Duration.zero;
  String filters = '';
  double volume = 1;
  LoopRange? loop;
  List<Chapter> fileChapters = [];

  final measured = StreamController<Duration>.broadcast(sync: true);
  final _playing = StreamController<bool>.broadcast(sync: true);
  final _position = StreamController<Duration>.broadcast(sync: true);
  final _advanced = StreamController<void>.broadcast(sync: true);
  final _completed = StreamController<void>.broadcast(sync: true);
  final _failures = StreamController<String>.broadcast(sync: true);

  void listen(Duration from, Duration to) {
    for (var at = from; at <= to; at += const Duration(seconds: 1)) {
      _position.add(at);
    }
  }

  void finish() {
    if (next != null) {
      _advanced.add(null);
    } else {
      _playing.add(false);
      _completed.add(null);
    }
  }

  void fail() {
    _failures.add('Failed to open');
    finish();
  }

  @override
  Stream<bool> get playing => _playing.stream;
  @override
  Stream<Duration> get position => _position.stream;
  @override
  Stream<Duration> get duration => measured.stream;
  @override
  Stream<void> get advanced => _advanced.stream;
  @override
  Stream<void> get completed => _completed.stream;
  @override
  Stream<String> get failures => _failures.stream;

  @override
  Future<void> load(
    String uri, {
    Duration start = Duration.zero,
    bool play = true,
    String? next,
    Duration fade = Duration.zero,
  }) async {
    this.fade = fade;
    log.add('load $uri@${start.inSeconds}');
    this.next = next;
    _playing.add(play);
  }

  @override
  Future<void> setNext(String? uri, {Duration fade = Duration.zero}) async {
    next = uri;
    this.fade = fade;
  }

  @override
  Future<void> play() async => _playing.add(true);
  @override
  Future<void> pause() async => _playing.add(false);
  @override
  Future<void> stop() async {
    log.add('stop');
    _playing.add(false);
  }

  @override
  Future<void> seek(Duration position) async => log.add('seek ${position.inSeconds}');
  @override
  Future<void> setLoop(LoopRange? range) async => loop = range;
  @override
  Future<List<Chapter>> chapters() async => fileChapters;
  @override
  Future<void> setSpeed(double speed) async => log.add('speed $speed');
  @override
  Future<void> setVolume(double volume) async => this.volume = volume;
  @override
  Future<void> setFilters(String filters) async => this.filters = filters;
  @override
  Future<void> setReplayGain(ReplayGainMode mode) async {}
  @override
  Future<AudioPath> describe() async => const AudioPath(codec: 'flac', sourceRate: 96000, outputRate: 48000);
  @override
  Future<void> dispose() async {}
}

final class FakeSource implements MediaSource {
  FakeSource(this.files, {this.access = true});

  List<ScannedFile> files;
  bool access;

  @override
  bool get canImport => false;
  @override
  Future<bool> hasAccess() async => access;
  @override
  Future<bool> requestAccess() async => access = true;
  bool videoAccess = true;
  @override
  Future<bool> hasVideoAccess() async => videoAccess;
  @override
  Future<bool> requestVideoAccess() async => videoAccess = true;
  @override
  Future<List<ScannedFile>> scan(Map<String, ScannedFile> known) async {
    scans++;
    return files;
  }

  int scans = 0;
  @override
  String playableUri(ScannedFile file) => file.uri;
  @override
  Future<Uint8List?> artwork(ScannedFile file) async => covers[file.title];
  final covers = <String, Uint8List>{};
  Lyrics? words;

  final cueSheets = <String, List<Chapter>>{};
  @override
  Future<List<Chapter>> cueSheet(ScannedFile file) async => cueSheets[file.title] ?? const [];
  @override
  Future<Lyrics?> lyrics(ScannedFile file) async => words;
  final edits = <(String, Map<TagKey, String>)>[];
  bool allowsEdit = true;

  final deleted = <String>[];
  bool allowsDelete = true;

  @override
  Future<File> copyTo(ScannedFile file, Directory folder) =>
      File('${folder.path}/${file.title}').writeAsString('content of ${file.title}');
  @override
  Future<bool> delete(List<ScannedFile> files) async {
    if (!allowsDelete) return false;
    deleted.addAll([for (final file in files) file.title]);
    this.files = [...this.files]..removeWhere(files.contains);
    return true;
  }

  @override
  Future<bool> requestEdit(List<ScannedFile> files) async => allowsEdit;
  @override
  Future<void> editTags(ScannedFile file, Map<TagKey, String> changes, {CoverChange? cover}) async {
    edits.add((file.title, changes));
    coverEdits.add(cover);
  }

  final coverEdits = <CoverChange?>[];
  final imported = <String, String>{};
  @override
  Future<void> import(List<ImportFile> files) async {
    for (final file in files) {
      imported[file.name] = await File(file.path).readAsString();
    }
  }
}

final class FakeLock implements DeviceLock {
  bool setUp = true;
  bool opens = true;
  int asked = 0;

  @override
  Future<bool> isSetUp() async => setUp;
  @override
  Future<bool> unlock(String reason) async {
    asked++;
    return opens;
  }
}

final class FakeSecrets implements Secrets {
  final values = <String, String>{};

  @override
  Future<String?> read(String name) async => values[name];
  @override
  Future<void> write(String name, String value) async => values[name] = value;
  @override
  Future<void> delete(String name) async => values.remove(name);
}

/// A server with [files], by path.
base class FakeFolder implements RemoteFolder {
  final files = <String, List<int>>{};
  final dates = <String, int>{};

  /// What goes wrong from now on.
  RemoteProblem? problem;

  /// Called before something is stored, as another device might get in between.
  void Function()? beforeStore;

  void _check() {
    if (problem case final problem?) throw RemoteException(problem, 'abcd1234');
  }

  static String _version(List<int> content) => '${Object.hashAll(content)}';

  @override
  Future<List<RemoteEntry>> list(String path) async {
    _check();
    final start = path.isEmpty ? '' : '$path/';
    return [
      for (final name in {
        for (final file in files.keys)
          if (file.startsWith(start)) file.substring(start.length).split('/').first,
      })
        (
          name: name,
          path: '$start$name',
          isFolder: !files.containsKey('$start$name'),
          size: files['$start$name']?.length ?? 0,
          modified: dates['$start$name'] ?? 0,
        ),
    ];
  }

  @override
  Future<({List<RemoteEntry> files, List<String> unsure})?> find(String path) async => null;

  @override
  Stream<List<int>> read(String path, int start, int end) => Stream.value(files[path]!.sublist(start, end));

  @override
  Future<({Uint8List content, String version})?> load(String path) async {
    _check();
    final content = files[path];
    return content == null ? null : (content: Uint8List.fromList(content), version: _version(content));
  }

  @override
  Future<void> store(String path, Uint8List content, {required String? version}) async {
    beforeStore?.call();
    final old = files[path];
    if ((old == null ? null : _version(old)) != version) throw const RemoteException(RemoteProblem.conflict);
    files[path] = content;
  }

  @override
  Future<void> close() async {}
}

final class TestApp {
  TestApp(List<ScannedFile> files, {bool access = true, LibraryRepository? repository})
    : source = FakeSource(files, access: access) {
    this.repository = repository ?? LibraryRepository(NativeDatabase.memory(), clock: () => now);
    container = ProviderContainer(
      overrides: [
        repositoryProvider.overrideWithValue(this.repository),
        mediaSourceProvider.overrideWithValue(source),
        engineProvider.overrideWithValue(engine),
        openedFilesProvider.overrideWithValue(opened.stream),
        shortcutsProvider.overrideWithValue((used: shortcuts.stream, show: (titles) => shortcutTitles = titles)),
        supportProvider.overrideWith((ref) async => support),
        supportBrowserProvider.overrideWithValue((page) async {
          supportPages.add(page);
          return true;
        }),
        outputProvider.overrideWith((ref) => outputs.stream),
        listenProvider.overrideWithValue((uri) async {
          listened.add(uri);
          return analyses[uri];
        }),
        clockProvider.overrideWithValue(() => now),
        openFolderProvider.overrideWithValue((server, password) {
          connections.add((server, password));
          return folder;
        }),
        findCloudProvider.overrideWithValue(
          (address, {fingerprint}) async =>
              cloud ?? (throw const RemoteException(RemoteProblem.notFound, 'no cloud here')),
        ),
        browserProvider.overrideWithValue((open: (page) => openPage(page), close: () async {})),
        deviceLockProvider.overrideWithValue(lock),
        secretsProvider.overrideWithValue(secrets),
        vaultFolderProvider.overrideWith((ref) async => vault),
        imagePickerProvider.overrideWithValue(() async => pickedImage),
      ],
    );
  }

  final connections = <(Server, String)>[];
  FakeFolder folder = FakeFolder();
  Cloud? cloud;
  Future<bool> Function(Uri page) openPage = (_) async => false;
  final lock = FakeLock();
  final secrets = FakeSecrets();
  Directory vault = Directory('/does/not/exist');
  final listened = <String>[];
  final analyses = <String, SoundAnalysis>{};
  Uint8List? pickedImage;
  DateTime now = DateTime(2026, 5, 1, 9);
  final engine = FakeEngine();
  final outputs = StreamController<AudioOutput?>.broadcast();
  final shortcuts = StreamController<AppShortcut>.broadcast();
  Map<AppShortcut, String> shortcutTitles = {};
  final opened = StreamController<OpenedFile>.broadcast();
  final FakeSource source;
  late final LibraryRepository repository;
  Support? support;
  final supportPages = <Uri>[];
  late final ProviderContainer container;
}
