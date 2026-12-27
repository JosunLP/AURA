import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import 'artwork.dart';
import 'media_tile.dart';
import 'tag_editor_page.dart';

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
  });

  final String title;
  final String? subtitle;

  /// Evaluated on every build, so that the page follows the library.
  final List<MediaItem> Function(WidgetRef ref) items;
  final List<Widget> actions;
  final List<ItemAction> Function(int index)? itemActions;

  /// Whether the items share tags that can be edited together, as those of an album do.
  final bool canEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final items = this.items(ref);
    final player = ref.read(playbackProvider.notifier);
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
        ],
      ),
      body: items.isEmpty
          ? Center(child: Text(l10n.emptyList))
          : CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Artwork(items.first, size: 112, radius: 12),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (subtitle != null)
                                Text(subtitle!, style: text.titleMedium, maxLines: 3, overflow: TextOverflow.ellipsis),
                              Text(l10n.songCount(items.length), style: text.bodyMedium),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilledButton.icon(
                                    icon: const Icon(Icons.play_arrow),
                                    label: Text(l10n.play),
                                    onPressed: () => player.playItems(items),
                                  ),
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
                  ),
                ),
                SliverFixedExtentList.builder(
                  itemExtent: tileExtent(context),
                  itemCount: items.length,
                  itemBuilder: (_, i) => MediaTile(
                    item: items[i],
                    extraActions: itemActions?.call(i) ?? const [],
                    onTap: () => player.playItems(items, startIndex: i),
                  ),
                ),
              ],
            ),
    );
  }
}

void openCollection(BuildContext context, CollectionPage page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
