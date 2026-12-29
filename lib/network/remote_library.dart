import 'dart:async';

import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../library/folder_scanner.dart';
import '../providers.dart';
import 'remote_covers.dart';
import 'remote_details.dart';
import 'remote_folder.dart';
import 'servers.dart';

/// A folder on a server whose files belong to the library, with all inside. An empty [path] means all of the server.
typedef RemoteShelf = ({String server, String path});

/// How the paths of all files on [shelf] begin in the library.
String _startOf(RemoteShelf shelf) =>
    '${ScannedFile.remotePrefix}${shelf.server}/${shelf.path.isEmpty ? '' : '${shelf.path}/'}';

/// With the time at which all of it was last read.
typedef RemoteShelves = Map<RemoteShelf, DateTime?>;

RemoteShelves _toShelves(Map<String, Object?>? note) => {
  for (final entry in (note?['list'] as List? ?? const []).cast<Map<String, Object?>>())
    (server: entry['server']! as String, path: entry['path']! as String): switch (entry['checked']) {
      final int time => DateTime.fromMillisecondsSinceEpoch(time),
      _ => null,
    },
};

final remoteShelvesProvider = StreamProvider<RemoteShelves>(
  (ref) => ref.watch(repositoryProvider).watchNote('remoteLibrary').map(_toShelves),
);

/// The one of [shelves] the folder [path] is part of.
RemoteShelf? shelfOf(Iterable<RemoteShelf> shelves, String server, String path) => shelves
    .where(
      (shelf) =>
          shelf.server == server && (shelf.path.isEmpty || shelf.path == path || path.startsWith('${shelf.path}/')),
    )
    .firstOrNull;

/// What is being read, and how many of its new files have been. While files are still being looked for, [total] is zero,
/// and [done] is how many there are so far.
typedef RemoteLibraryState = ({RemoteShelf? reading, int done, int total, Map<RemoteShelf, RemoteProblem> problems});

final remoteLibraryProvider = NotifierProvider<RemoteLibrary, RemoteLibraryState>(RemoteLibrary.new);

/// Keeps the library in step with folders on servers. Only the lists of files and the parts that hold tags are read.
///
/// New files appear at once with what their name says. The tags follow bit by bit, also after the app was closed in
/// between, as files whose tags are still to come are marked as [ScannedFile.isUnread].
final class RemoteLibrary extends Notifier<RemoteLibraryState> {
  static const _interval = Duration(hours: 12);

  /// Coming back to the app again and again should not mean asking an unreachable server each time.
  static const _pause = Duration(minutes: 5);
  static const _atOnce = 4;
  static const _deepest = 30;
  static const _attempts = 3;
  static const _wait = Duration(seconds: 1);
  static const _mostFiles = 100000;

  /// Every change makes the lists be built anew, so they come together.
  static const _writeEvery = Duration(seconds: 4);

  Future<void> _last = Future.value();
  Future<void>? _refreshing;
  DateTime? _tried;
  final _unwanted = <RemoteShelf>{};

  @override
  RemoteLibraryState build() => (reading: null, done: 0, total: 0, problems: const {});

  LibraryRepository get _repository => ref.read(repositoryProvider);

  Future<RemoteShelves> _shelves() async => _toShelves(await _repository.readNote('remoteLibrary'));

  Future<void> _changing = Future.value();

  /// One change after the other, as each begins with what the one before has left.
  Future<void> _change(RemoteShelves Function(RemoteShelves shelves) change) {
    final result = _changing.then((_) async {
      final shelves = change(await _shelves());
      await _repository.writeNote(
        'remoteLibrary',
        shelves.isEmpty
            ? null
            : {
                'list': [
                  for (final MapEntry(key: (:server, :path), value: checked) in shelves.entries)
                    {'server': server, 'path': path, 'checked': ?checked?.millisecondsSinceEpoch},
                ],
              },
      );
    });
    _changing = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  /// The files of one folder after those of the other.
  Future<void> _inTurn(Future<void> Function() action) {
    final result = _last.then((_) => action());
    _last = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  /// Adds everything in the folder to the library. Completes when all of it has been read.
  Future<void> include(RemoteShelf shelf) async {
    _unwanted.remove(shelf);
    await _change(
      (shelves) => {
        for (final MapEntry(:key, :value) in shelves.entries)
          if (shelfOf([shelf], key.server, key.path) == null) key: value,
        shelf: null,
      },
    );
    await _inTurn(() => _read(shelf));
  }

  /// Takes the folder out of the library. What was said about its files is kept, in case it comes back.
  Future<void> exclude(RemoteShelf shelf) async {
    _unwanted.add(shelf);
    await _inTurn(() async {
      if (!_unwanted.remove(shelf)) return;
      await _change((shelves) => shelves..remove(shelf));
      await _repository.applyScan(const [], within: _startOf(shelf));
      if (ref.mounted) state = _with(problems: {...state.problems}..remove(shelf));
    });
  }

  Future<void> excludeServer(String server) async {
    for (final shelf in (await _shelves()).keys) {
      if (shelf.server == server) await exclude(shelf);
    }
  }

  /// Joins one that is already running.
  Future<void> refresh() => _refreshing ??= _refresh((_) => true).whenComplete(() => _refreshing = null);

  Future<void> refreshIfDue() async {
    final now = ref.read(clockProvider)();
    if (_refreshing != null || (_tried != null && now.difference(_tried!) < _pause)) return;
    await (_refreshing = _refresh((checked) => checked == null || now.difference(checked) >= _interval)
        .whenComplete(() => _refreshing = null));
  }

  Future<void> _refresh(bool Function(DateTime? checked) isDue) async {
    for (final MapEntry(key: shelf, value: checked) in (await _shelves()).entries) {
      if (!ref.mounted) return;
      if (!isDue(checked)) continue;
      await _inTurn(() => _read(shelf));
    }
  }

  RemoteLibraryState _with({
    RemoteShelf? reading,
    int done = 0,
    int total = 0,
    Map<RemoteShelf, RemoteProblem>? problems,
  }) => (reading: reading, done: done, total: total, problems: problems ?? state.problems);

  Future<void> _read(RemoteShelf shelf) async {
    if (!ref.mounted || !(await _shelves()).containsKey(shelf)) return;
    state = _with(reading: shelf, problems: {...state.problems}..remove(shelf));
    _tried = ref.read(clockProvider)();
    RemoteProblem? problem;
    try {
      final now = ref.read(clockProvider)();
      problem = await _list(shelf);
      // What could not be looked at is tried again before long.
      if (_goesOn(shelf)) await _change((shelves) => shelves..[shelf] = problem == null ? now : null);
    } on RemoteException catch (error) {
      problem = error.problem;
      // The connection itself may be what has failed.
      if (ref.mounted && problem != RemoteProblem.storage) ref.invalidate(remoteFolderProvider(shelf.server));
    } on Object catch (error, stack) {
      // Nobody waits for this, and without an answer it would seem to go on forever.
      problem = RemoteProblem.unexpected;
      Zone.current.handleUncaughtError(error, stack);
    } finally {
      if (ref.mounted) state = _with(problems: {...state.problems, shelf: ?problem});
    }
  }

  bool _goesOn(RemoteShelf shelf) => ref.mounted && !_unwanted.contains(shelf);

  /// Calls [ask] again if the connection breaks, which may be another one by then.
  Future<T> _patiently<T>(RemoteShelf shelf, Future<T> Function(RemoteFolder folder) ask) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await ask(await ref.read(remoteFolderProvider(shelf.server).future));
      } on RemoteException catch (error) {
        final passes = error.problem == RemoteProblem.unreachable || error.problem == RemoteProblem.busy;
        if (!passes || attempt == _attempts || !_goesOn(shelf)) rethrow;
        await Future<void>.delayed(_wait * attempt);
      }
    }
  }

  /// Brings the library in step with the files that are there, and reads their tags. Returns why some folder could not
  /// be looked at, if there was one.
  Future<RemoteProblem?> _list(RemoteShelf shelf) async {
    final start = _startOf(shelf);
    final known = {
      for (final item in await _repository.watchItems().first)
        if (item.file.path.startsWith(start)) item.file.path: item.file,
    };
    // Files can only be told to have moved, and not to be new, once all are known. The first time none can have.
    final atOnce = (await _shelves())[shelf] == null;
    final found = <String, ScannedFile>{};
    var dates = <String, int>{};
    final closed = <String>[];
    RemoteProblem? problem;
    var failures = 0;

    void add(RemoteEntry entry) {
      if (entry.size == 0) return;
      final date = entry.modified > 0 ? entry.modified : 1;
      final before = known['${ScannedFile.remotePrefix}${shelf.server}/${entry.path}'];
      if (before != null && before.sizeBytes == entry.size && before.modifiedAtMs == date) {
        found[before.path] = before;
        return;
      }
      final file = before ?? _named(shelf.server, entry);
      if (file.kind == MediaKind.video) {
        found[file.path] = file.copyWith(sizeBytes: entry.size, modifiedAtMs: date);
      } else {
        found[file.path] = file.copyWith(sizeBytes: entry.size, modifiedAtMs: ScannedFile.unread);
        dates[file.path] = date;
      }
    }

    Future<List<String>> look(String path) async {
      final List<RemoteEntry> entries;
      try {
        entries = playable(await _patiently(shelf, (folder) => folder.list(path)));
        failures = 0;
      } on RemoteException catch (error) {
        final isServer = _affectsAll(error.problem) && error.problem != RemoteProblem.refused;
        if (path == shelf.path || (isServer && ++failures >= _atOnce)) rethrow;
        // One folder that cannot be opened does not keep the others out.
        if (isServer) problem = error.problem;
        closed.add(path);
        return const [];
      }
      final inside = <String>[];
      for (final entry in entries) {
        if (!entry.isFolder) {
          add(entry);
        } else {
          entry.path.split('/').length > _deepest ? closed.add(entry.path) : inside.add(entry.path);
        }
      }
      return inside;
    }

    /// Shows what was found so far.
    Future<void> write() async {
      await _repository.applyScan([
        ...known.values.where((file) => !found.containsKey(file.path)),
        ...found.values,
      ], within: start);
      final now = dates;
      dates = {};
      final read = await _readTags(shelf, now);
      for (final file in read) {
        known[file.path] = found[file.path] = file;
      }
      if (ref.mounted) state = _with(reading: shelf, done: found.length);
    }

    final all = await _patiently(shelf, (folder) => folder.find(shelf.path));
    if (all != null) {
      for (final entry in all.files) {
        // Hidden folders stay hidden.
        final below = shelf.path.isEmpty ? entry.path : entry.path.substring(shelf.path.length + 1);
        if (mediaTypeOf(entry.name) != null && !below.split('/').any((part) => part.startsWith('.'))) add(entry);
      }
    }
    final waiting = all == null ? [shelf.path] : [...all.unsure.where((path) => !path.split('/').last.startsWith('.'))];
    final sinceWritten = Stopwatch()..start();
    while (waiting.isNotEmpty && found.length < _mostFiles) {
      if (!_goesOn(shelf)) return null;
      final next = waiting.sublist(waiting.length > _atOnce ? waiting.length - _atOnce : 0);
      waiting.length -= next.length;
      for (final inside in await Future.wait(next.map(look))) {
        waiting.addAll(inside);
      }
      if (ref.mounted) state = _with(reading: shelf, done: found.length);
      if (atOnce && dates.isNotEmpty && sinceWritten.elapsed > _writeEvery && _goesOn(shelf)) {
        await write();
        sinceWritten.reset();
      }
    }
    if (!_goesOn(shelf)) return null;
    // Nothing is known about what was not looked at, so it stays.
    for (final path in closed.followedBy(waiting)) {
      final inside = _startOf((server: shelf.server, path: path));
      for (final MapEntry(:key, :value) in known.entries) {
        if (key.startsWith(inside)) found[key] ??= value;
      }
    }
    // Tags that are still missing if this ends early are a reason to come back soon.
    if (dates.isNotEmpty) await _change((shelves) => shelves.containsKey(shelf) ? (shelves..[shelf] = null) : shelves);
    await _repository.applyScan([...found.values], within: start);
    await _readTags(shelf, dates);
    return problem;
  }

  /// Whether it is the server or this device, and not the file, that is the reason.
  static bool _affectsAll(RemoteProblem problem) => const {
    RemoteProblem.unreachable,
    RemoteProblem.busy,
    RemoteProblem.refused,
    RemoteProblem.storage,
  }.contains(problem);

  static ScannedFile _named(String server, RemoteEntry entry) {
    final path = '${ScannedFile.remotePrefix}$server/${entry.path}';
    final type = mediaTypeOf(entry.name)!;
    return ScannedFile(
      path: path,
      uri: path,
      title: p.basenameWithoutExtension(entry.name),
      mimeType: type,
      kind: mediaKindOf(path, type),
    );
  }

  /// Reads the tags of the files whose [dates] are given, and returns these files.
  Future<List<ScannedFile>> _readTags(RemoteShelf shelf, Map<String, int> dates) async {
    final waiting = [
      for (final item in await _repository.watchItems().first)
        if (item.file.isUnread && dates.containsKey(item.file.path)) item.file,
    ];
    final all = <ScannedFile>[];
    if (waiting.isEmpty) return all;
    var done = 0;
    final read = <ScannedFile>[];
    final sinceWritten = Stopwatch()..start();
    Future<void> write() async {
      sinceWritten.reset();
      final files = [...read];
      read.clear();
      all.addAll(files);
      await _repository.updateFiles(files);
    }

    void show() {
      if (ref.mounted) state = _with(reading: shelf, done: done, total: waiting.length);
    }

    show();
    RemoteException? failure;
    final files = waiting.iterator;
    Future<void> work() async {
      while (failure == null && _goesOn(shelf) && files.moveNext()) {
        final file = files.current;
        RemoteDetails? details;
        try {
          await ref.read(remoteCoversProvider).forget(file);
          details = await _patiently(
            shelf,
            (folder) => readRemoteDetails(folder, remotePlaceOf(file).$2, file, withCover: false),
          );
        } on RemoteException catch (error) {
          if (_affectsAll(error.problem)) {
            failure = error;
            return;
          }
        } on Object {
          // A damaged file goes by its name, and does not keep out the others.
        }
        final described = details?.file ?? file;
        read.add(
          described.copyWith(
            modifiedAtMs: dates[file.path],
            kind: mediaKindOf(file.path, file.mimeType, genre: described.genre),
          ),
        );
        done++;
        show();
        if (sinceWritten.elapsed > _writeEvery) await write();
      }
    }

    try {
      await Future.wait([for (var i = 0; i < _atOnce; i++) work()]);
    } finally {
      if (read.isNotEmpty) await write();
    }
    if (failure case final failure?) throw failure;
    return all;
  }
}
