import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../library/analysis.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'artwork.dart';
import 'collection_page.dart';
import 'dialogs.dart';
import 'format.dart';
import 'groups.dart';
import 'tag_editor_page.dart';
import 'track_selection.dart';
import 'vault_page.dart';

/// Fixed row height for the current text size, which lets long lists scroll without measuring every row.
double tileExtent(BuildContext context) => 40 + MediaQuery.textScalerOf(context).scale(32);

final class MediaTile extends ConsumerWidget {
  const MediaTile({
    super.key,
    required this.item,
    required this.onTap,
    this.extraActions = const [],
    this.detail,
    this.number,
    this.dragIndex,
  });

  final MediaItem item;
  final VoidCallback onTap;
  final List<ItemAction> extraActions;

  /// Takes the place of artist and album, where these are known anyway.
  final String? detail;

  /// Shown instead of the cover, where that would be the same all the way down.
  final int? number;

  /// Place in a list whose order can be changed; adds a handle for that.
  final int? dragIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final current = ref.watch(playbackProvider.select((state) => state.currentId == item.id));
    final selection = TrackSelection.of(context);
    final selecting = selection?.isActive ?? false;
    final selected = selection?.contains(item.id) ?? false;
    void openMenu() => showItemMenu(
      context,
      item,
      extraActions: extraActions,
      onSelect: selection == null ? null : () => selection.toggle(item.id),
    );
    final menu = IconButton(icon: const Icon(Icons.more_vert), tooltip: l10n.more, onPressed: openMenu);
    return ListTile(
      selected: selecting ? selected : current,
      leading: selecting
          ? SizedBox.square(dimension: 48, child: Icon(selected ? Icons.check_circle : Icons.circle_outlined))
          : TileCover(item, number: number, current: current),
      title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text.rich(
        TextSpan(
          children: [
            if (item.file.isRemote && !item.isGuest)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 4),
                  child: Icon(Icons.cloud_outlined, size: 14, semanticLabel: l10n.onServer),
                ),
              ),
            TextSpan(
              text:
                  detail ??
                  (item.file.kind == MediaKind.video && item.artist == null
                      ? (item.file.durationMs == 0
                            ? formatBytes(item.file.sizeBytes)
                            : formatDuration(item.file.duration))
                      : [artistOf(item, l10n), ?item.album].join(' · ')),
            ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: selecting
          ? null
          : dragIndex == null
          ? menu
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                menu,
                ReorderableDragStartListener(
                  index: dragIndex!,
                  child: const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.drag_handle)),
                ),
              ],
            ),
      onTap: selecting ? () => selection!.toggle(item.id) : onTap,
      onLongPress: selecting ? null : openMenu,
    );
  }
}

/// Cover or number at the beginning of a row, marked if that is what is playing.
final class TileCover extends StatelessWidget {
  const TileCover(this.item, {super.key, this.number, required this.current});

  final MediaItem? item;
  final int? number;
  final bool current;

  @override
  Widget build(BuildContext context) {
    // Colour alone would not tell everyone what is playing.
    Icon playing(Color? color) =>
        Icon(Icons.graphic_eq, color: color, semanticLabel: AppLocalizations.of(context).nowPlaying);
    if (number case final number?) {
      return SizedBox.square(
        dimension: 48,
        child: Center(
          child: current
              ? playing(null)
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('$number', style: Theme.of(context).textTheme.titleMedium),
                ),
        ),
      );
    }
    final cover = Artwork(item, size: 48);
    if (!current) return cover;
    return Stack(
      alignment: Alignment.center,
      children: [
        cover,
        DecoratedBox(
          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
          child: SizedBox.square(dimension: 48, child: playing(Colors.white)),
        ),
      ],
    );
  }
}

typedef ItemAction = ({IconData icon, String label, VoidCallback run});

Future<void> showItemMenu(
  BuildContext context,
  MediaItem item, {
  List<ItemAction> extraActions = const [],
  VoidCallback? onSelect,
}) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _ItemMenu(item: item, extraActions: extraActions, onSelect: onSelect, pageContext: context),
);

final class _ItemMenu extends ConsumerWidget {
  const _ItemMenu({required this.item, required this.extraActions, this.onSelect, required this.pageContext});

  final MediaItem item;
  final List<ItemAction> extraActions;
  final VoidCallback? onSelect;
  final BuildContext pageContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final stats = ref.watch(libraryProvider).statsOf(item.id);
    final hasSimilar = ref.watch(similarProvider(item.id)).isNotEmpty;
    final repository = ref.read(repositoryProvider);
    final player = ref.read(playbackProvider.notifier);
    final album = groupOf(ref, item, GroupKind.album);
    final artist = groupOf(ref, item, GroupKind.artist);
    final actions = <ItemAction>[
      (icon: Icons.playlist_play, label: l10n.playNext, run: () => player.playNext([item])),
      (icon: Icons.add_to_queue, label: l10n.addToQueue, run: () => player.addToQueue([item])),
      (icon: Icons.playlist_add, label: l10n.addToPlaylist, run: () => showAddToPlaylist(pageContext, [item.id])),
      ...extraActions,
      if (onSelect case final select?) (icon: Icons.check_circle_outline, label: l10n.select, run: select),
      if (album != null) (icon: Icons.album_outlined, label: l10n.goToAlbum, run: () => openGroup(pageContext, album)),
      if (artist != null)
        (icon: Icons.person_outline, label: l10n.goToArtist, run: () => openGroup(pageContext, artist)),
      if (item.file.kind == MediaKind.music)
        (
          icon: Icons.graphic_eq,
          label: l10n.similarSongs,
          run: () {
            if (!hasSimilar) return showMessage(pageContext, l10n.similarNone);
            openCollection(
              pageContext,
              CollectionPage(
                title: l10n.similarSongs,
                subtitle: item.title,
                items: (ref) => ref.watch(similarProvider(item.id)),
              ),
            );
          },
        ),
      if (!item.isGuest && !item.file.isPassage && !item.file.isRemote) ...[
        (icon: Icons.enhanced_encryption_outlined, label: l10n.vaultCopy, run: () => copyToVault(pageContext, item)),
        (icon: Icons.delete_outline, label: l10n.deleteFile, run: () => deleteFromDevice(pageContext, item)),
      ],
      if (!item.isGuest && canEditTags(item.file.path))
        (icon: Icons.edit_outlined, label: l10n.tagEdit, run: () => openTagEditor(pageContext, [item])),
    ];
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Artwork(item, size: 48),
              title: Text(item.title),
              subtitle: Text(artistOf(item, l10n)),
              trailing: IconButton(
                icon: Icon(stats.favorite ? Icons.favorite : Icons.favorite_border),
                isSelected: stats.favorite,
                tooltip: stats.favorite ? l10n.removeFavorite : l10n.addFavorite,
                onPressed: () => repository.setFavorite(item.id, !stats.favorite),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var star = 1; star <= 5; star++)
                  IconButton(
                    icon: Icon(star <= stats.rating ? Icons.star : Icons.star_border),
                    color: Theme.of(context).colorScheme.primary,
                    tooltip: l10n.stars(star),
                    isSelected: star == stats.rating,
                    // Tapping the current rating again takes it back.
                    onPressed: () => repository.setRating(item.id, star == stats.rating ? 0 : star),
                  ),
              ],
            ),
            const Divider(),
            for (final action in actions)
              ListTile(
                leading: Icon(action.icon),
                title: Text(action.label),
                onTap: () {
                  Navigator.pop(context);
                  action.run();
                },
              ),
            SwitchListTile(
              secondary: const Icon(Icons.shuffle),
              title: Text(l10n.exclude),
              value: stats.excluded,
              onChanged: (value) => repository.setExcluded(item.id, value),
            ),
          ],
        ),
      ),
    );
  }
}

/// Deletes the file after asking. Android asks once more by itself.
Future<void> deleteFromDevice(BuildContext context, MediaItem item) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  if (!await confirmDeletion(context, title: l10n.deleteFile, text: l10n.deleteFileText(item.file.fileName))) return;
  final deleted = await container.read(mediaSourceProvider).delete([item.file]);
  if (deleted) {
    final queue = container.read(playbackProvider).queue;
    for (final (index, entry) in queue.entries.indexed) {
      if (entry.mediaId == item.id && index != queue.index) {
        container.read(playbackProvider.notifier).removeFromQueue(entry.uid);
      }
    }
    await container.read(scanProvider.notifier).refresh();
  }
  if (context.mounted) showMessage(context, deleted ? l10n.done : l10n.deleteFailed);
}

/// Whether they have been added.
Future<bool> showAddToPlaylist(BuildContext context, List<int> mediaIds) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final repository = container.read(repositoryProvider);
  final l10n = AppLocalizations.of(context);
  final playlists = await repository.watchPlaylists().first;
  if (!context.mounted) return false;
  final choice = await showDialog<int>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(l10n.addToPlaylist),
      children: [
        ListTile(
          leading: const Icon(Icons.add),
          title: Text(l10n.newPlaylist),
          onTap: () => Navigator.pop(context, -1),
        ),
        for (final playlist in playlists)
          ListTile(
            leading: const Icon(Icons.queue_music),
            title: Text(playlist.name),
            subtitle: Text(l10n.songCount(playlist.mediaIds.length)),
            onTap: () => Navigator.pop(context, playlist.id),
          ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return false;
  final String name;
  if (choice == -1) {
    final entered = await askForName(context, title: l10n.newPlaylist, action: l10n.create);
    if (entered == null) return false;
    name = entered;
    await repository.createPlaylist(name, mediaIds);
  } else {
    name = playlists.firstWhere((playlist) => playlist.id == choice).name;
    await repository.addToPlaylist(choice, mediaIds);
  }
  if (context.mounted) showMessage(context, l10n.addedTo(name));
  return true;
}
