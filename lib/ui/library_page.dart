import 'package:aura_core/aura_core.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'fast_scroll.dart';
import 'groups.dart';
import 'home_page.dart';
import 'media_tile.dart';
import 'now_playing_page.dart';
import 'track_selection.dart';

final class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final simple = ref.watch(currentSettingsProvider.select((s) => s.uiMode == UiMode.simple));
    final tabs = <(String, Widget)>[
      (l10n.albums, const _AlbumList()),
      (l10n.artists, const _GroupList(GroupKind.artist)),
      (l10n.songs, const _SongList()),
      (l10n.audiobooks, const _SpokenList()),
      if (!simple || ref.watch(videosProvider).isNotEmpty) (l10n.videos, const _VideoList()),
      if (!simple) (l10n.genres, const _GroupList(GroupKind.genre)),
      if (!simple) (l10n.folders, const _GroupList(GroupKind.folder)),
    ];
    return DefaultTabController(
      key: ValueKey(tabs.length),
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.library),
          actions: [
            if (ref.watch(mediaSourceProvider).canImport)
              IconButton(icon: const Icon(Icons.add), tooltip: l10n.importFiles, onPressed: () => importFiles(ref)),
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: l10n.scanAgain,
              onPressed: ref.read(scanProvider.notifier).refresh,
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [for (final (label, _) in tabs) Tab(text: label)],
          ),
        ),
        body: TabBarView(children: [for (final (_, view) in tabs) view]),
      ),
    );
  }
}

final class _SongList extends ConsumerWidget {
  const _SongList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final songs = ref.watch(sortedSongsProvider);
    final sort = ref.watch(currentSettingsProvider.select((s) => s.songSort));
    final player = ref.read(playbackProvider.notifier);
    if (songs.isEmpty) return Center(child: Text(l10n.emptyList));
    final list = FastScroll(
      itemCount: songs.length,
      labelOf: switch (sort) {
        SongSort.title => (i) => indexLetter(songs[i].title),
        SongSort.artist => (i) => indexLetter(songs[i].groupingArtist),
        SongSort.added || SongSort.duration => null,
      },
      child: CustomScrollView(
        primary: true,
        slivers: [
          SliverToBoxAdapter(
            child: ListTile(
              leading: const SizedBox.square(dimension: 48, child: Icon(Icons.shuffle)),
              title: Text(l10n.shuffleSmart),
              subtitle: Text(l10n.songCount(songs.length)),
              onTap: () => player.playItems(songs, shuffle: ShuffleMode.smart),
              trailing: _SortButton(
                value: sort,
                labels: {
                  SongSort.title: l10n.sortTitle,
                  SongSort.artist: l10n.tagArtist,
                  SongSort.added: l10n.sortRecentlyAdded,
                  SongSort.duration: l10n.sortDuration,
                },
                onSelected: (sort) => ref.read(repositoryProvider).updateSettings((s) => s.copyWith(songSort: sort)),
              ),
            ),
          ),
          SliverFixedExtentList.builder(
            itemExtent: tileExtent(context),
            itemCount: songs.length,
            itemBuilder: (_, i) => MediaTile(
              item: songs[i],
              onTap: () => player.playItems(songs, startIndex: i),
            ),
          ),
        ],
      ),
    );
    return TrackSelection(items: songs, child: list);
  }
}

final class _SortButton<T> extends StatelessWidget {
  const _SortButton({required this.value, required this.labels, required this.onSelected});

  final T value;
  final Map<T, String> labels;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
    icon: const Icon(Icons.sort),
    tooltip: AppLocalizations.of(context).sortBy,
    onSelected: onSelected,
    itemBuilder: (_) => [
      for (final MapEntry(:key, value: label) in labels.entries)
        CheckedPopupMenuItem(value: key, checked: key == value, child: Text(label)),
    ],
  );
}

final class _AlbumList extends ConsumerWidget {
  const _AlbumList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final albums = ref.watch(sortedAlbumsProvider);
    final (sort, grid) = ref.watch(currentSettingsProvider.select((s) => (s.albumSort, s.albumGrid)));
    final repository = ref.read(repositoryProvider);
    if (albums.isEmpty) return Center(child: Text(l10n.emptyList));
    final labels = {
      AlbumSort.name: l10n.tagAlbum,
      AlbumSort.artist: l10n.tagArtist,
      AlbumSort.year: l10n.tagYear,
      AlbumSort.added: l10n.sortRecentlyAdded,
    };
    return FastScroll(
      itemCount: albums.length,
      labelOf: switch (sort) {
        AlbumSort.name => (i) => indexLetter(albums[i].name),
        AlbumSort.artist => (i) => indexLetter(albums[i].subtitle),
        AlbumSort.year => (i) => albums[i].items.map((item) => item.file.year).nonNulls.maxOrNull?.toString(),
        AlbumSort.added => null,
      },
      child: CustomScrollView(
        primary: true,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
              child: Row(
                children: [
                  Expanded(child: Text(labels[sort]!, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  _SortButton(
                    value: sort,
                    labels: labels,
                    onSelected: (sort) => repository.updateSettings((s) => s.copyWith(albumSort: sort)),
                  ),
                  IconButton(
                    icon: Icon(grid ? Icons.view_list : Icons.grid_view),
                    tooltip: grid ? l10n.showAsList : l10n.showAsGrid,
                    onPressed: () => repository.updateSettings((s) => s.copyWith(albumGrid: !grid)),
                  ),
                ],
              ),
            ),
          ),
          if (grid)
            SliverGroupGrid(albums)
          else
            SliverFixedExtentList.builder(
              itemExtent: tileExtent(context),
              itemCount: albums.length,
              itemBuilder: (_, i) => GroupTile(albums[i]),
            ),
        ],
      ),
    );
  }
}

final class _GroupList extends ConsumerWidget {
  const _GroupList(this.kind);

  final GroupKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Groups(ref.watch(groupsProvider(kind)));
}

final class _SpokenList extends ConsumerWidget {
  const _SpokenList();

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Groups(ref.watch(spokenProvider));
}

final class _VideoList extends ConsumerWidget {
  const _VideoList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final videos = ref.watch(videosProvider);
    final player = ref.read(playbackProvider.notifier);
    if (videos.isEmpty) {
      final access = ref.watch(videoAccessProvider).value ?? true;
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            children: [
              Text(access ? l10n.videosNone : l10n.videoAccessHint, textAlign: TextAlign.center),
              if (!access) ...[
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    if (!await ref.read(mediaSourceProvider).requestVideoAccess()) return;
                    ref.invalidate(videoAccessProvider);
                    await ref.read(scanProvider.notifier).refresh();
                  },
                  child: Text(l10n.videoAccess),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return FastScroll(
      itemCount: videos.length,
      labelOf: (i) => indexLetter(videos[i].title),
      child: ListView.builder(
        primary: true,
        itemExtent: tileExtent(context),
        itemCount: videos.length,
        itemBuilder: (_, i) => MediaTile(
          item: videos[i],
          onTap: () {
            // One after the other would be a surprise with films.
            player.playItems([videos[i]]);
            openNowPlaying(context);
          },
        ),
      ),
    );
  }
}

final class _Groups extends StatelessWidget {
  const _Groups(this.groups);

  final List<MediaGroup> groups;

  @override
  Widget build(BuildContext context) => groups.isEmpty
      ? Center(child: Text(AppLocalizations.of(context).emptyList))
      : FastScroll(
          itemCount: groups.length,
          labelOf: (i) => indexLetter(groups[i].name),
          child: ListView.builder(
            primary: true,
            itemExtent: tileExtent(context),
            itemCount: groups.length,
            itemBuilder: (_, i) => GroupTile(groups[i]),
          ),
        );
}
