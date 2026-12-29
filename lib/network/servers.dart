import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../library/folder_scanner.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import '../security/secrets.dart';
import 'remote_details.dart';
import 'remote_folder.dart';
import 'remote_library.dart';
import 'smb_folder.dart';
import 'web_connection.dart';
import 'webdav_folder.dart';

/// A server the user has set up. Only these are ever connected to.
final class Server {
  const Server({required this.id, required this.name, required this.address, this.user = '', this.fingerprint});

  factory Server.fromJson(Map<String, Object?> json) => Server(
    id: json['id']! as String,
    name: json['name']! as String,
    address: Uri.parse(json['address']! as String),
    user: json['user']! as String,
    fingerprint: json['fingerprint'] as String?,
  );

  final String id;
  final String name;
  final Uri address;
  final String user;

  /// Of the certificate the user trusts although nobody known vouches for it.
  final String? fingerprint;

  /// The password is in [Secrets].
  String get secretName => 'server_$id';

  /// Whether this is a Nextcloud or ownCloud.
  bool get isCloud => isCloudAddress(address);

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'address': '$address',
    'user': user,
    'fingerprint': fingerprint,
  };
}

/// Makes sense of what people type, such as `\\nas\Musik` or `cloud.example.org`. `null` if it is no address.
Uri? parseServerAddress(String text) {
  var address = text.trim().replaceAll(r'\', '/');
  if (address.startsWith('//')) address = 'smb:$address';
  if (!address.contains('://')) address = 'https://$address';
  final Uri uri;
  try {
    uri = Uri.parse(address);
    // Fails on broken escapes.
    uri.pathSegments;
  } on Object {
    return null;
  }
  if (!const {'https', 'http', 'smb'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.host.contains(RegExp('%20|[ %]'))) {
    return null;
  }
  if (uri.scheme == 'smb' && !uri.pathSegments.any((part) => part.isNotEmpty)) return null;
  // A password in an address would be stored in the open.
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    pathSegments: uri.pathSegments.where((part) => part.isNotEmpty),
  );
}

/// Opens the folder of a server. Replaced in tests.
final openFolderProvider = Provider<RemoteFolder Function(Server server, String password)>(
  (ref) =>
      (server, password) => server.address.scheme == 'smb'
      ? SmbFolder(server.address, user: server.user, password: password)
      : WebDavFolder(server.address, user: server.user, password: password, fingerprint: server.fingerprint),
);

List<Server> _toServers(Map<String, Object?>? note) => [
  for (final entry in note?['list'] as List? ?? const []) Server.fromJson(entry as Map<String, Object?>),
];

final serversProvider = StreamProvider<List<Server>>(
  (ref) => ref.watch(repositoryProvider).watchNote('servers').map(_toServers),
);

/// On which server [file] is, and where.
(String server, String path) remotePlaceOf(ScannedFile file) {
  final place = file.path.substring(ScannedFile.remotePrefix.length);
  final slash = place.indexOf('/');
  return (place.substring(0, slash), place.substring(slash + 1));
}

/// Stays connected for as long as the app runs, as music may be playing from there.
final remoteFolderProvider = FutureProvider.family<RemoteFolder, String>((ref, id) async {
  // Not watched, as a change to one server is no reason to leave the others.
  final servers = _toServers(await ref.watch(repositoryProvider).readNote('servers'));
  final server = servers.where((server) => server.id == id).firstOrNull;
  if (server == null) throw const RemoteException(RemoteProblem.notFound);
  final password = await ref.watch(secretsProvider).read(server.secretName);
  final folder = ref.watch(openFolderProvider)(server, password ?? '');
  ref.onDispose(folder.close);
  return folder;
}, retry: (_, _) => null);

final remoteListProvider = FutureProvider.autoDispose.family<List<RemoteEntry>, (String server, String path)>((
  ref,
  place,
) async {
  final (server, path) = place;
  return playable(await (await ref.watch(remoteFolderProvider(server).future)).list(path));
}, retry: (_, _) => null);

/// Folders, and files AURA can play, in order.
List<RemoteEntry> playable(List<RemoteEntry> entries) =>
    [
      for (final entry in entries)
        if (!entry.name.startsWith('.') && (entry.isFolder || mediaTypeOf(entry.name) != null)) entry,
    ]..sort((a, b) {
      if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
      return _naturalOrder(a.name, b.name);
    });

/// Puts "Track 2" before "Track 10".
int _naturalOrder(String a, String b) {
  String padded(String name) => fold(name).replaceAllMapped(RegExp(r'\d+'), (match) => match[0]!.padLeft(12, '0'));
  return padded(a).compareTo(padded(b));
}

final serverActionsProvider = Provider<ServerActions>(ServerActions.new);

final class ServerActions {
  ServerActions(this._ref);

  final Ref _ref;

  static String newId() {
    final random = Random.secure();
    return [for (var i = 0; i < 8; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }

  /// Throws a [RemoteException] if [server] cannot be used like this.
  Future<void> check(Server server, String password) async {
    final folder = _ref.read(openFolderProvider)(server, password);
    try {
      await folder.list('');
    } finally {
      await folder.close();
    }
  }

  Future<void> save(Server server, String password) async {
    await _ref.read(secretsProvider).write(server.secretName, password);
    final servers = await _servers();
    await _write([
      for (final other in servers) other.id == server.id ? server : other,
      if (!servers.any((other) => other.id == server.id)) server,
    ]);
    _ref.invalidate(remoteFolderProvider(server.id));
  }

  Future<void> delete(Server server) async {
    await _ref.read(remoteLibraryProvider.notifier).excludeServer(server.id);
    await _write([...(await _servers()).where((other) => other.id != server.id)]);
    await _ref.read(secretsProvider).delete(server.secretName);
    _ref.invalidate(remoteFolderProvider(server.id));
  }

  Future<List<Server>> _servers() async => _toServers(await _ref.read(repositoryProvider).readNote('servers'));

  Future<void> _write(List<Server> servers) => _ref
      .read(repositoryProvider)
      .writeNote(
        'servers',
        servers.isEmpty
            ? null
            : {
                'list': [for (final server in servers) server.toJson()],
              },
      );

  /// Plays everything in the folder [path] and those inside, and begins as soon as something was found. [goOn] is
  /// asked again and again. `false` if there is nothing to play.
  Future<bool> playFolder(String server, String path, {required bool Function() goOn}) async {
    final folder = await _ref.read(remoteFolderProvider(server).future);
    final player = _ref.read(playbackProvider.notifier);
    int? first;
    var files = 0;
    final waiting = [path];
    for (var folders = 0; waiting.isNotEmpty && folders < _mostFolders && files < _mostFiles; folders++) {
      final entries = playable(await folder.list(waiting.removeLast()));
      if (!goOn()) return true;
      // Somebody has chosen something else in the meantime.
      if (first != null && !_ref.read(playbackProvider).queue.entries.any((entry) => entry.mediaId == first)) {
        return true;
      }
      // The next one is taken from the end.
      waiting.addAll([
        for (final entry in entries.reversed)
          if (entry.isFolder) entry.path,
      ]);
      final found = [...entries.where((entry) => !entry.isFolder).take(_mostFiles - files)];
      if (found.isEmpty) continue;
      files += found.length;
      final items = _welcome(server, found);
      if (first == null) {
        first = items.first.id;
        await player.playItems(items);
        _ref.read(remoteTagsProvider);
      } else {
        player.addToQueue(items);
      }
    }
    return first != null;
  }

  static const _mostFolders = 500;
  static const _mostFiles = 2000;

  Future<void> play(String server, List<RemoteEntry> files, int index) async {
    // Fails here and not in the player if there is no way to the server.
    await _ref.read(remoteFolderProvider(server).future);
    await _ref.read(playbackProvider.notifier).playItems(_welcome(server, files), startIndex: index);
    _ref.read(remoteTagsProvider);
  }

  /// Files that belong to the library are taken from there, and others are guests.
  List<MediaItem> _welcome(String server, List<RemoteEntry> files) {
    String pathOf(RemoteEntry file) => '${ScannedFile.remotePrefix}$server/${file.path}';
    final known = {
      for (final item in _ref.read(itemsProvider).value ?? const <MediaItem>[])
        if (item.file.isRemote) item.file.path: item,
    };
    final guests = _ref.read(guestProvider.notifier).welcome([
      for (final file in files)
        if (!known.containsKey(pathOf(file)))
          ScannedFile(
            path: pathOf(file),
            uri: pathOf(file),
            title: p.basenameWithoutExtension(file.name),
            album: p.posix.dirname(file.path) == '.' ? null : p.posix.basename(p.posix.dirname(file.path)),
            sizeBytes: file.size,
            mimeType: mediaTypeOf(file.name) ?? '',
            kind: mediaKindOf('/${file.path}', mediaTypeOf(file.name) ?? ''),
          ),
    ]).iterator;
    return [for (final file in files) known[pathOf(file)] ?? (guests..moveNext()).current];
  }

  /// Copies [file] into the library on this device.
  Future<void> download(String server, RemoteEntry file) async {
    final folder = await _ref.read(remoteFolderProvider(server).future);
    final temporary = await (await getTemporaryDirectory()).createTemp('download');
    try {
      final copy = File(p.join(temporary.path, 'file${p.extension(file.name)}'));
      final target = copy.openWrite();
      try {
        await target.addStream(folder.read(file.path, 0, file.size));
      } finally {
        await target.close();
      }
      if (await copy.length() != file.size) throw const RemoteException(RemoteProblem.unexpected, 'incomplete');
      await _ref.read(scanProvider.notifier).import([(name: file.name, path: copy.path)]);
    } finally {
      await temporary.delete(recursive: true);
    }
  }
}

/// What is remembered about synchronisation: where to, when last, what was the same everywhere then, and which files it
/// is about that were not here.
typedef SyncSetup = ({String server, DateTime? last, SyncData base, Set<String> absent});

SyncSetup? _toSetup(Map<String, Object?>? note) {
  if (note == null) return null;
  final last = note['last'] as int?;
  return (
    server: note['server']! as String,
    last: last == null ? null : DateTime.fromMillisecondsSinceEpoch(last),
    base: SyncData.fromJson(note['base']! as Map<String, Object?>),
    absent: {...(note['absent'] as List? ?? const []).cast<String>()},
  );
}

final syncSetupProvider = StreamProvider<SyncSetup?>(
  (ref) => ref.watch(repositoryProvider).watchNote('sync').map(_toSetup),
);

typedef SyncState = ({bool running, RemoteProblem? problem});

final syncProvider = NotifierProvider<SyncController, SyncState>(SyncController.new);

/// Keeps devices in step through one file on a server of the user.
final class SyncController extends Notifier<SyncState> {
  static const file = 'AURA/sync.json';

  /// Coming back to the app again and again should not mean asking the server each time.
  static const _pause = Duration(minutes: 5);

  Future<void>? _running;
  DateTime? _tried;

  @override
  SyncState build() => (running: false, problem: null);

  /// Begins anew with [server], or stops with `null`. Neither changes anything here or there.
  Future<void> use(Server? server) async {
    await _running;
    await ref
        .read(repositoryProvider)
        .writeNote('sync', server == null ? null : {'server': server.id, 'base': const SyncData().toJson()});
    state = (running: false, problem: null);
    if (server != null) await sync();
  }

  Future<void> syncIfDue() async {
    final now = ref.read(clockProvider)();
    if (_tried != null && now.difference(_tried!) < _pause) return;
    await sync();
  }

  /// Joins one that is already running.
  Future<void> sync() => _running ??= _sync().whenComplete(() => _running = null);

  Future<void> _sync() async {
    final setup = _toSetup(await ref.read(repositoryProvider).readNote('sync'));
    if (setup == null) return;
    _tried = ref.read(clockProvider)();
    state = (running: true, problem: null);
    RemoteProblem? problem;
    try {
      final folder = await ref.read(remoteFolderProvider(setup.server).future);
      // Another device may have been faster.
      for (var attempt = 1; ; attempt++) {
        try {
          await _exchange(folder, setup);
          break;
        } on RemoteException catch (error) {
          if (error.problem != RemoteProblem.conflict || attempt == 3) rethrow;
        }
      }
    } on RemoteException catch (error) {
      problem = error.problem;
    } on Exception {
      problem = RemoteProblem.unexpected;
    }
    if (ref.mounted) state = (running: false, problem: problem);
  }

  Future<void> _exchange(RemoteFolder folder, SyncSetup setup) async {
    final repository = ref.read(repositoryProvider);
    final (data: seen, :absent) = await repository.syncState(setup.base, absent: setup.absent);
    final there = await folder.load(file);
    // What cannot be read is left alone; it may come from a later version.
    // An empty file is what is left when storing went wrong, and holds nothing to lose.
    final theirs = there == null || there.content.isEmpty ? null : SyncData.decode(utf8.decode(there.content));
    // Without a file somebody has started over, which does not mean that everything here is to go.
    final base = theirs == null ? const SyncData() : setup.base;
    final merged = SyncData.merge(base: base, ours: seen, theirs: theirs ?? const SyncData());
    final content = merged.encode();
    if (content != theirs?.encode()) {
      await folder.store(file, utf8.encode(content), version: there?.version);
    }
    final stillAbsent = await repository.applySync(seen: seen, merged: merged, absent: absent);
    await repository.writeNote('sync', {
      'server': setup.server,
      'last': ref.read(clockProvider)().millisecondsSinceEpoch,
      'base': merged.toJson(),
      'absent': [...stillAbsent],
    });
  }
}
