import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'artwork.dart';
import 'collection_page.dart';
import 'home_page.dart';
import 'media_tile.dart';
import 'now_playing_page.dart';

final class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final simple = ref.watch(currentSettingsProvider.select((s) => s.uiMode == UiMode.simple));
    final tabs = <(String, Widget)>[
      (l10n.albums, const _GroupList(GroupKind.album)),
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
    final songs = ref.watch(songsProvider);
    final player = ref.read(playbackProvider.notifier);
    if (songs.isEmpty) return Center(child: Text(l10n.emptyList));
    return Scrollbar(
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: ListTile(
              leading: const SizedBox.square(dimension: 48, child: Icon(Icons.shuffle)),
              title: Text(l10n.shuffleSmart),
              subtitle: Text(l10n.songCount(songs.length)),
              onTap: () => player.playItems(songs, shuffle: ShuffleMode.smart),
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
  }
}

final class _GroupList extends ConsumerWidget {
  const _GroupList(this.kind);

  final GroupKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      _Groups(ref.watch(groupsProvider(kind)), find: (ref) => ref.watch(groupsProvider(kind)));
}

final class _SpokenList extends ConsumerWidget {
  const _SpokenList();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      _Groups(ref.watch(spokenProvider), find: (ref) => ref.watch(spokenProvider));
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
    return Scrollbar(
      child: ListView.builder(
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
  const _Groups(this.groups, {required this.find});

  final List<MediaGroup> groups;
  final List<MediaGroup> Function(WidgetRef ref) find;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (groups.isEmpty) return Center(child: Text(l10n.emptyList));
    return Scrollbar(
      child: ListView.builder(
        itemExtent: tileExtent(context),
        itemCount: groups.length,
        itemBuilder: (_, i) {
          final group = groups[i];
          final name = group.name ?? l10n.unknown;
          return ListTile(
            leading: group.kind == GroupKind.folder
                ? const SizedBox.square(dimension: 48, child: Icon(Icons.folder_outlined))
                : Artwork(group.items.first, size: 48, radius: group.kind == GroupKind.artist ? 24 : 8),
            title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [?group.subtitle, l10n.songCount(group.items.length)].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => openCollection(
              context,
              CollectionPage(
                title: name,
                subtitle: group.subtitle,
                canEdit: group.kind == GroupKind.album && group.name != null,
                items: (ref) => find(ref).where((other) => other.key == group.key).firstOrNull?.items ?? const [],
              ),
            ),
          );
        },
      ),
    );
  }
}
