import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'artwork.dart';
import 'cover_card.dart';
import 'dialogs.dart';
import 'format.dart';
import 'groups.dart';
import 'media_tile.dart';
import 'tag_editor_page.dart';
import 'track_selection.dart';

/// Any titled list of tracks: album, artist, mix, playlist.
final class CollectionPage extends ConsumerWidget {
  const CollectionPage({
    super.key,
    required this.title,
    this.subtitle,
    required this.items,
    this.actions = const [],
    this.itemActions,
    this.canEdit = false,
    this.kind,
    this.onReorder,
    this.onRemove,
  });

  final String title;
  final String? subtitle;

  /// Evaluated on every build, so that the page follows the library.
  final List<MediaItem> Function(WidgetRef ref) items;
  final List<Widget> actions;
  final List<ItemAction> Function(int index)? itemActions;

  /// Whether the items share tags that can be edited together, as those of an album do.
  final bool canEdit;

  /// What the items have in common, if that is one of the ways the library is divided.
  final GroupKind? kind;

  /// For lists whose order is up to the user.
  final void Function(int from, int to)? onReorder;
  final void Function(Set<int> ids)? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final items = this.items(ref);
    final player = ref.read(playbackProvider.notifier);
    final spoken = items.isNotEmpty && items.every((item) => item.file.kind == MediaKind.audiobook);
    final resume = spoken ? resumePoint(items, ref.watch(libraryProvider)) : null;
    final discs = {
      if (kind == GroupKind.album)
        for (final item in items) item.id: discOf(item),
    };
    final severalDiscs = discs.values.toSet().length > 1;
    final seen = <int, int>{};
    // The same song can be in a playlist twice.
    final keys = [
      if (onReorder != null)
        for (final item in items) (item.id, seen[item.id] = (seen[item.id] ?? 0) + 1),
    ];

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Row(
        children: [
          if (items.isNotEmpty)
            kind == null ? CoverCollage(items, size: 112, radius: 12) : Artwork(items.first, size: 112, radius: 12),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (subtitle != null)
                  Text(subtitle!, style: text.titleMedium, maxLines: 3, overflow: TextOverflow.ellipsis),
                Text(
                  [
                    if (kind == GroupKind.album) ?items.map((item) => item.file.year).nonNulls.firstOrNull,
                    l10n.songCount(items.length),
                    formatDuration(items.fold(Duration.zero, (sum, item) => sum + item.file.duration)),
                  ].join(' · '),
                  style: text.bodyMedium,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      icon: const Icon(Icons.play_arrow),
                      label: Text(resume == null ? l10n.play : l10n.continueListening),
                      onPressed: () => player.playItems(items, startIndex: resume?.index ?? 0),
                    ),
                    if (!spoken)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.shuffle),
                        label: Text(l10n.shuffle),
                        onPressed: () => player.playItems(items, shuffle: ShuffleMode.smart),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    MediaTile tile(int i) => MediaTile(
      key: onReorder == null ? null : ValueKey(keys[i]),
      item: items[i],
      extraActions: itemActions?.call(i) ?? const [],
      detail: kind == GroupKind.album
          ? [
              if (severalDiscs) l10n.disc(discs[items[i].id]!),
              artistOf(items[i], l10n),
              formatDuration(items[i].file.duration),
            ].join(' · ')
          : null,
      number: kind == GroupKind.album ? items[i].file.trackNumber : null,
      dragIndex: onReorder == null ? null : i,
      onTap: () => player.playItems(items, startIndex: i),
    );

    final Widget list;
    if (onReorder case final reorder?) {
      list = ReorderableListView.builder(
        header: header,
        buildDefaultDragHandles: false,
        itemExtent: tileExtent(context),
        itemCount: items.length,
        onReorderItem: reorder,
        itemBuilder: (_, i) => tile(i),
      );
    } else {
      final ids = {
        if (kind == GroupKind.artist)
          for (final item in items) item.id,
      };
      final albums = [
        if (kind == GroupKind.artist)
          for (final album in ref.watch(groupsProvider(GroupKind.album)))
            if (album.name != null && album.items.any((item) => ids.contains(item.id))) album,
      ];
      list = CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: header),
          if (albums.isNotEmpty)
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CoverShelf(
                    title: l10n.albums,
                    itemCount: albums.length,
                    itemBuilder: (context, i) => groupCard(context, albums[i]),
                  ),
                  SectionTitle(l10n.songs),
                ],
              ),
            ),
          SliverFixedExtentList.builder(
            itemExtent: tileExtent(context),
            itemCount: items.length,
            itemBuilder: (_, i) => tile(i),
          ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          ...actions,
          if (canEdit && items.any((item) => canEditTags(item.file.path)))
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: l10n.tagEditAlbum,
              onPressed: () async {
                // Under a new name this is another album, which this page would not find.
                if (await openTagEditor(context, items) && context.mounted) Navigator.pop(context);
              },
            ),
          if (items.isNotEmpty)
            PopupMenuButton<VoidCallback>(
              tooltip: l10n.more,
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () {
                    player.playNext(items);
                    showMessage(context, l10n.queued(items.length));
                  },
                  child: Text(l10n.playNext),
                ),
                PopupMenuItem(
                  value: () {
                    player.addToQueue(items);
                    showMessage(context, l10n.queued(items.length));
                  },
                  child: Text(l10n.addToQueue),
                ),
                PopupMenuItem(
                  value: () => showAddToPlaylist(context, [for (final item in items) item.id]),
                  child: Text(l10n.addToPlaylist),
                ),
              ],
            ),
        ],
      ),
      body: items.isEmpty
          ? Center(child: Text(l10n.emptyList))
          : TrackSelection(items: items, onRemove: onRemove, child: list),
    );
  }
}

void openCollection(BuildContext context, CollectionPage page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
