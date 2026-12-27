import 'dart:typed_data';
import 'dart:ui';

import 'package:audio_service/audio_service.dart' as system;
import 'package:aura_core/aura_core.dart';
import 'package:flutter/widgets.dart' show basicLocaleListResolution;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../providers.dart';
import '../ui/artwork.dart';
import '../ui/format.dart';
import 'playback_controller.dart';

/// The library as a car shows it: lists within lists, each found by a path like `group/album/key`. A song in a list
/// has the path of that list followed by its id, so that the rest of the list plays after it.
final class CarLibrary {
  CarLibrary(this._container, {this.onChanged});

  /// Called when lists handed out earlier may be out of date.
  final void Function()? onChanged;

  /// More would only distract the driver.
  static const _maxHits = 50;

  final ProviderContainer _container;
  late final Future<void> _connection = _connect();
  bool _justScanned = false;

  AppLocalizations get _l10n {
    final language = _container.read(currentSettingsProvider).language;
    return lookupAppLocalizations(
      language == AppLanguage.system
          ? basicLocaleListResolution(PlatformDispatcher.instance.locales, AppLocalizations.supportedLocales)
          : Locale(language.name),
    );
  }

  /// A car may be the first to ask for anything, long before there is a user interface.
  Future<void> _connect() async {
    void changed(AsyncValue<Object>? before, AsyncValue<Object> now) {
      if (before != null && before.hasValue && now.hasValue) onChanged?.call();
    }

    _container
      ..listen(settingsProvider, (_, _) {})
      ..listen(libraryProvider, (_, _) {})
      ..listen(itemsProvider, changed)
      ..listen(playlistsProvider, changed)
      ..listen(smartPlaylistsProvider, changed);
    if ((await _container.read(itemsProvider.future)).isEmpty) {
      // Without it, the lists are empty, but there are lists.
      await _container.read(scanProvider.notifier).refresh().catchError((Object _) {});
      _justScanned = true;
    }
  }

  Future<void> _load() async {
    await _connection;
    await _container.read(settingsProvider.future);
    await _container.read(itemsProvider.future);
    await _container.read(statsProvider.future);
    await _container.read(playlistsProvider.future);
    await _container.read(smartPlaylistsProvider.future);
  }

  Future<List<system.MediaItem>> children(String parentId) async {
    await _load();
    final l10n = _l10n;
    system.MediaItem folder(List<String> path, String title, {String? subtitle, MediaItem? cover}) =>
        system.MediaItem(id: _join(path), title: title, artist: subtitle, artUri: _cover(cover), playable: false);
    List<system.MediaItem> groups(Iterable<MediaGroup> groups, List<String> path) => [
      for (final group in groups)
        folder(
          [...path, group.key],
          group.name ?? l10n.unknown,
          subtitle: group.subtitle,
          cover: group.items.firstOrNull,
        ),
    ];

    final path = _split(parentId);
    // Every car begins here. New music is otherwise only looked for when the app is opened.
    if (path case [system.AudioService.browsableRootId]) {
      if (!_justScanned) _container.read(scanProvider.notifier).refresh().ignore();
      _justScanned = false;
    }
    return switch (path) {
      // A car has room for four of them.
      [system.AudioService.browsableRootId] => [
        folder(['mixes'], l10n.playlistsAndMixes),
        folder(['playlists'], l10n.playlists),
        folder(['library'], l10n.library),
        folder(['spoken'], l10n.audiobooks),
      ],
      ['mixes'] => [
        if (_items(['shuffle']).isNotEmpty) system.MediaItem(id: 'shuffle', title: l10n.shuffleSmart),
        // Nothing to choose from here: a mix is meant to be played as it is.
        for (final mix in Mix.values)
          if (_items(['mix', mix.name]).isNotEmpty)
            system.MediaItem(id: _join(['mix', mix.name]), title: mixName(mix, l10n)),
      ],
      ['playlists'] => [
        for (final playlist in _container.read(playlistsProvider).value ?? const <Playlist>[])
          folder(
            ['playlist', '${playlist.id}'],
            playlist.name,
            cover: _items(['playlist', '${playlist.id}']).firstOrNull,
          ),
        for (final playlist in _container.read(smartPlaylistsProvider).value ?? const <SmartPlaylist>[])
          folder(['smart', '${playlist.id}'], playlist.name, cover: _items(['smart', '${playlist.id}']).firstOrNull),
      ],
      ['library'] => [
        folder(['group', GroupKind.artist.name], l10n.artists),
        folder(['group', GroupKind.album.name], l10n.albums),
        folder(['group', GroupKind.genre.name], l10n.genres),
        folder(['songs'], l10n.songs),
      ],
      ['group', final kind] => groups(_container.read(groupsProvider(GroupKind.values.byName(kind))), path),
      ['spoken'] => groups(_container.read(spokenProvider), path),
      _ => [for (final item in _items(path)) _song(item, path)],
    };
  }

  /// The cover of what [children] has listed as [id].
  Future<Uint8List?> cover(String id) async {
    await _load();
    final path = _split(id);
    final item = _items(path).firstOrNull ?? _container.read(libraryProvider)[int.tryParse(path.last) ?? 0];
    return item == null ? null : _container.read(artworkCacheProvider).of(item.file);
  }

  Future<List<system.MediaItem>> search(String query) async => [
    for (final item in await _find(query)) _song(item, ['item']),
  ];

  Future<void> play(String id) async {
    await _load();
    final player = _container.read(playbackProvider.notifier);
    final path = _split(id);
    if (path case ['shuffle']) return player.playItems(_items(path), shuffle: ShuffleMode.smart);
    if (path case ['mix', _]) return player.playItems(_items(path));
    final mediaId = int.tryParse(path.last);
    final items = _items(path.sublist(0, path.length - 1));
    final index = items.indexWhere((item) => item.id == mediaId);
    if (index >= 0) return player.playItems(items, startIndex: index);
    final item = mediaId == null ? null : _container.read(libraryProvider)[mediaId];
    if (item != null) await player.playItems([item]);
  }

  /// "Play something" goes on with what was played last, if there is anything.
  Future<void> playSearch(String query) async {
    await _load();
    final player = _container.read(playbackProvider.notifier);
    if (query.trim().isNotEmpty) return player.playItems(await _find(query));
    if (!await player.resume()) await play('shuffle');
  }

  Future<List<MediaItem>> _find(String query) async {
    await _load();
    final index = await _container.read(searchIndexProvider.future);
    final library = _container.read(libraryProvider);
    return [for (final id in index.search(query).take(_maxHits)) ?library[id]];
  }

  system.MediaItem _song(MediaItem item, List<String> path) => system.MediaItem(
    id: _join([...path, '${item.id}']),
    title: item.title,
    artist: item.artist,
    album: item.album,
    duration: item.file.duration,
    artUri: _cover(item),
  );

  /// Where a car finds the cover; see Covers.kt. It keeps what it has seen, so an edited file gets a new address.
  static Uri? _cover(MediaItem? item) => switch (Uri.tryParse(item?.file.uri ?? '')) {
    Uri(scheme: 'content', host: 'media', pathSegments: [..., final id]) => Uri(
      scheme: 'content',
      host: 'app.aura.player.covers',
      path: '/$id',
      query: '${item!.file.modifiedAtMs}',
    ),
    _ => null,
  };

  /// What the list at [path] contains; nothing if there is no such list, or not any more.
  List<MediaItem> _items(List<String> path) {
    final library = _container.read(libraryProvider);
    MediaGroup? group(List<MediaGroup> groups, String key) => groups.where((group) => group.key == key).firstOrNull;
    return switch (path) {
      ['shuffle'] || ['songs'] => _container.read(songsProvider),
      ['mix', final name] => _container.read(mixProvider(Mix.values.byName(name))),
      ['playlist', final id] => [
        for (final playlist in _container.read(playlistsProvider).value ?? const <Playlist>[])
          if ('${playlist.id}' == id)
            for (final mediaId in playlist.mediaIds) ?library[mediaId],
      ],
      ['smart', final id] => [
        for (final playlist in _container.read(smartPlaylistsProvider).value ?? const <SmartPlaylist>[])
          if ('${playlist.id}' == id)
            ...playlist.definition.evaluate(library, nowMs: _container.read(clockProvider)().millisecondsSinceEpoch),
      ],
      ['group', final kind, final key] =>
        group(_container.read(groupsProvider(GroupKind.values.byName(kind))), key)?.items ?? const [],
      ['spoken', final key] => group(_container.read(spokenProvider), key)?.items ?? const [],
      _ => const [],
    };
  }

  static String _join(List<String> path) => path.map(Uri.encodeComponent).join('/');
  static List<String> _split(String id) => [for (final part in id.split('/')) Uri.decodeComponent(part)];
}
