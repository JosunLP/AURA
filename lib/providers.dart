import 'dart:isolate';

import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'library/media_source.dart';
import 'playback/audio_output.dart';
import 'playback/player_engine.dart';

// Provided by main() or by tests.
final repositoryProvider = Provider<LibraryRepository>((ref) => throw UnimplementedError());
final mediaSourceProvider = Provider<MediaSource>((ref) => throw UnimplementedError());
final engineProvider = Provider<PlayerEngine>((ref) => throw UnimplementedError());
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final settingsProvider = StreamProvider<AppSettings>((ref) => ref.watch(repositoryProvider).watchSettings());

/// Current settings, or the defaults for the moment before they are loaded.
final currentSettingsProvider = Provider<AppSettings>(
  (ref) => ref.watch(settingsProvider).value ?? const AppSettings(),
);

/// What applies to the sound where it comes out right now.
final soundProvider = Provider<SoundSettings>(
  (ref) => ref.watch(currentSettingsProvider).soundOf(ref.watch(outputProvider).value?.id),
);

/// Changes the settings [soundProvider] shows.
Future<void> updateSound(WidgetRef ref, SoundSettings Function(SoundSettings) change) {
  final device = ref.read(outputProvider).value?.id;
  return ref.read(repositoryProvider).updateSettings((s) => s.withSound(device, change));
}

final itemsProvider = StreamProvider<List<MediaItem>>((ref) => ref.watch(repositoryProvider).watchItems());
final statsProvider = StreamProvider<Map<int, MediaStats>>((ref) => ref.watch(repositoryProvider).watchStats());

final libraryProvider = Provider<LibrarySnapshot>(
  (ref) => LibrarySnapshot(
    ref.watch(itemsProvider).value ?? const [],
    ref.watch(statsProvider).value ?? const {},
    ref.watch(guestProvider),
  ),
);

/// What can be played without being in the library, by id. Forgotten when the app ends.
final guestProvider = NotifierProvider<GuestNotifier, Map<int, MediaItem>>(GuestNotifier.new);

final class GuestNotifier extends Notifier<Map<int, MediaItem>> {
  @override
  Map<int, MediaItem> build() => const {};

  /// Every guest gets its own id, so that it is not taken for the one before.
  List<MediaItem> welcome(List<ScannedFile> files) {
    final items = [for (final (i, file) in files.indexed) MediaItem(id: -state.length - i - 1, file: file)];
    state = {...state, for (final item in items) item.id: item};
    return items;
  }

  /// Something more became known about the guest [id].
  void describe(int id, ScannedFile file) {
    if (state.containsKey(id)) state = {...state, id: MediaItem(id: id, file: file)};
  }
}

final playlistsProvider = StreamProvider<List<Playlist>>((ref) => ref.watch(repositoryProvider).watchPlaylists());
final smartPlaylistsProvider = StreamProvider<List<SmartPlaylist>>(
  (ref) => ref.watch(repositoryProvider).watchSmartPlaylists(),
);

/// Depends on the files only, so that it is not rebuilt whenever something is played.
final songsProvider = Provider<List<MediaItem>>(
  (ref) =>
      sortedByTitle((ref.watch(itemsProvider).value ?? const []).where((item) => item.file.kind == MediaKind.music)),
);

/// [songsProvider] in the order chosen for the list of all songs.
final sortedSongsProvider = Provider<List<MediaItem>>((ref) {
  final sort = ref.watch(currentSettingsProvider.select((s) => s.songSort));
  final songs = ref.watch(songsProvider);
  return sort == SongSort.title ? songs : sortSongs(songs, sort);
});

final sortedAlbumsProvider = Provider<List<MediaGroup>>(
  (ref) => sortAlbums(
    ref.watch(groupsProvider(GroupKind.album)),
    ref.watch(currentSettingsProvider.select((s) => s.albumSort)),
  ),
);

final spokenProvider = Provider<List<MediaGroup>>((ref) {
  final items = (ref.watch(itemsProvider).value ?? const []).where(
    (item) => item.file.kind == MediaKind.audiobook || item.file.kind == MediaKind.podcast,
  );
  return groupItems(items, GroupKind.album);
});

/// What is new among everything but videos, which come from the camera as often as not.
final recentlyAddedProvider = Provider<List<Addition>>(
  (ref) => recentlyAdded(
    (ref.watch(itemsProvider).value ?? const []).where((item) => item.file.kind != MediaKind.video),
    [...ref.watch(groupsProvider(GroupKind.album)), ...ref.watch(spokenProvider)],
  ),
);

final videosProvider = Provider<List<MediaItem>>(
  (ref) =>
      sortedByTitle((ref.watch(itemsProvider).value ?? const []).where((item) => item.file.kind == MediaKind.video)),
);

/// Whether videos on the device can be found. Asked for apart from music, as not everybody wants that.
final videoAccessProvider = FutureProvider<bool>((ref) => ref.watch(mediaSourceProvider).hasVideoAccess());

final groupsProvider = Provider.family<List<MediaGroup>, GroupKind>((ref, kind) {
  final items = ref.watch(itemsProvider).value ?? const <MediaItem>[];
  return groupItems(kind == GroupKind.folder ? items : items.where((item) => item.file.kind == MediaKind.music), kind);
});

final mixProvider = Provider.family<List<MediaItem>, Mix>(
  (ref, mix) =>
      mix.definition.evaluate(ref.watch(libraryProvider), nowMs: ref.watch(clockProvider)().millisecondsSinceEpoch),
);

/// Built in the background; the old index keeps answering meanwhile.
final searchIndexProvider = FutureProvider<SearchIndex>((ref) async {
  final items = await ref.watch(itemsProvider.future);
  return _buildIndex(items);
});

enum SearchArea { artists, albums, spoken }

typedef GroupSearch = ({List<MediaGroup> groups, SearchIndex index});

/// Finds whole albums and artists by the rules that apply to songs. The index knows them by their place in the list.
final groupSearchProvider = FutureProvider.family<GroupSearch, SearchArea>((ref, area) async {
  final groups = [
    for (final group in ref.watch(switch (area) {
      SearchArea.artists => groupsProvider(GroupKind.artist),
      SearchArea.albums => groupsProvider(GroupKind.album),
      SearchArea.spoken => spokenProvider,
    }))
      if (group.name != null) group,
  ];
  return (
    groups: groups,
    index: await _buildIndex([for (final (i, group) in groups.indexed) _named(i, group.name!, group.subtitle)]),
  );
});

final playlistSearchProvider = Provider<SearchIndex>(
  (ref) => SearchIndex([
    for (final playlist in ref.watch(playlistsProvider).value ?? const <Playlist>[]) _named(playlist.id, playlist.name),
  ]),
);

MediaItem _named(int id, String name, [String? artist]) => MediaItem(
  id: id,
  file: ScannedFile(path: '', uri: '', title: name, artist: artist),
);

// A top-level function, so that the closure sent to the isolate captures nothing but the items.
Future<SearchIndex> _buildIndex(List<MediaItem> items) =>
    items.length < 500 ? Future.value(SearchIndex(items)) : Isolate.run(() => SearchIndex(items));

enum LibraryAccess { unknown, denied, granted }

typedef ScanState = ({LibraryAccess access, bool scanning, bool failed});

/// Keeps the library in step with the files on the device.
final class ScanController extends Notifier<ScanState> {
  @override
  ScanState build() {
    Future.microtask(refresh);
    return (access: LibraryAccess.unknown, scanning: false, failed: false);
  }

  MediaSource get _source => ref.read(mediaSourceProvider);

  Future<void> requestAccess() async {
    if (await _source.requestAccess()) {
      await refresh();
    } else {
      state = (access: LibraryAccess.denied, scanning: false, failed: false);
    }
  }

  Future<void> import(List<ImportFile> files) async {
    await _source.import(files);
    await refresh();
  }

  Future<void>? _running;

  /// Joins a scan that is already running.
  Future<void> refresh() => _running ??= _refresh().whenComplete(() => _running = null);

  Future<void> _refresh() async {
    if (!await _source.hasAccess()) {
      // The library stays as it is: missing access does not mean that files are gone.
      state = (access: LibraryAccess.denied, scanning: false, failed: false);
      return;
    }
    state = (access: LibraryAccess.granted, scanning: true, failed: false);
    var failed = false;
    try {
      final known = await ref.read(itemsProvider.future);
      final found = await _source.scan({for (final item in known) item.file.path: item.file});
      await ref.read(repositoryProvider).applyScan(found);
    } on Exception {
      failed = true;
    }
    if (ref.mounted) state = (access: LibraryAccess.granted, scanning: false, failed: failed);
  }
}

final scanProvider = NotifierProvider<ScanController, ScanState>(ScanController.new);
