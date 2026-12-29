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

/// What is being read, and how many of its new files have been. While these are still being looked for, [total] is
/// zero.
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
      final folder = await ref.read(remoteFolderProvider(shelf.server).future);
      final dates = await _list(folder, shelf);
      if (dates != null) {
        await _change((shelves) => shelves..[shelf] = null);
        final now = ref.read(clockProvider)();
        await _readTags(folder, shelf, dates);
        if (_goesOn(shelf)) await _change((shelves) => shelves..[shelf] = now);
      }
    } on RemoteException catch (error) {
      problem = error.problem;
      // The connection itself may be what has failed.
      if (ref.mounted) ref.invalidate(remoteFolderProvider(shelf.server));
    } on Exception {
      problem = RemoteProblem.unexpected;
    }
    if (ref.mounted) state = _with(problems: {...state.problems, shelf: ?problem});
  }

  bool _goesOn(RemoteShelf shelf) => ref.mounted && !_unwanted.contains(shelf);

  /// Brings the library in step with the files that are there. Returns when each of those was changed whose tags are
  /// to be read, or `null` if nobody wants to know any more.
  Future<Map<String, int>?> _list(RemoteFolder folder, RemoteShelf shelf) async {
    final start = _startOf(shelf);
    final known = {
      for (final item in await _repository.watchItems().first)
        if (item.file.path.startsWith(start)) item.file.path: item.file,
    };
    final found = <ScannedFile>[];
    final dates = <String, int>{};
    final closed = <String>[];

    Future<List<String>> look(String path) async {
      final List<RemoteEntry> entries;
      try {
        entries = playable(await folder.list(path));
      } on RemoteException catch (error) {
        if (path == shelf.path || (_affectsAll(error.problem) && error.problem != RemoteProblem.refused)) rethrow;
        // One folder that cannot be opened does not keep the others out.
        closed.add(path);
        return const [];
      }
      final inside = <String>[];
      for (final entry in entries) {
        if (entry.isFolder) {
          entry.path.split('/').length > _deepest ? closed.add(entry.path) : inside.add(entry.path);
          continue;
        }
        if (entry.size == 0) continue;
        final date = entry.modified > 0 ? entry.modified : 1;
        final before = known['${ScannedFile.remotePrefix}${shelf.server}/${entry.path}'];
        if (before != null && before.sizeBytes == entry.size && before.modifiedAtMs == date) {
          found.add(before);
          continue;
        }
        final file = before ?? _named(shelf.server, entry);
        if (file.kind == MediaKind.video) {
          found.add(file.copyWith(sizeBytes: entry.size, modifiedAtMs: date));
        } else {
          found.add(file.copyWith(sizeBytes: entry.size, modifiedAtMs: ScannedFile.unread));
          dates[file.path] = date;
        }
      }
      return inside;
    }

    final waiting = [shelf.path];
    while (waiting.isNotEmpty && found.length < _mostFiles) {
      final next = waiting.sublist(waiting.length > _atOnce ? waiting.length - _atOnce : 0);
      waiting.length -= next.length;
      for (final inside in await Future.wait(next.map(look))) {
        waiting.addAll(inside);
      }
      if (!_goesOn(shelf)) return null;
    }
    // Nothing is known about what was not looked at, so it stays.
    for (final path in closed.followedBy(waiting)) {
      found.addAll(
        known.entries.where((entry) => entry.key.startsWith(_startOf((server: shelf.server, path: path)))).map((entry) {
          return entry.value;
        }),
      );
    }
    await _repository.applyScan(found, within: start);
    return dates;
  }

  /// Whether it is the server and not the file that is the reason.
  static bool _affectsAll(RemoteProblem problem) =>
      const {RemoteProblem.unreachable, RemoteProblem.busy, RemoteProblem.refused}.contains(problem);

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

  Future<void> _readTags(RemoteFolder folder, RemoteShelf shelf, Map<String, int> dates) async {
    final waiting = [
      for (final item in await _repository.watchItems().first)
        if (item.file.isUnread && dates.containsKey(item.file.path)) item.file,
    ];
    if (waiting.isEmpty) return;
    var done = 0;
    final read = <ScannedFile>[];
    final sinceWritten = Stopwatch()..start();
    Future<void> write() async {
      sinceWritten.reset();
      final files = [...read];
      read.clear();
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
          details = await readRemoteDetails(folder, remotePlaceOf(file).$2, file, withCover: false);
        } on RemoteException catch (error) {
          if (_affectsAll(error.problem)) {
            failure = error;
            return;
          }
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
  }
}
