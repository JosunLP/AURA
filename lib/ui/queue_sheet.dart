import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'dialogs.dart';
import 'format.dart';
import 'media_tile.dart';

Future<void> showQueue(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.7,
    maxChildSize: 0.95,
    // Messages of the page below would be hidden behind this sheet.
    builder: (_, scroll) => ScaffoldMessenger(
      child: Scaffold(backgroundColor: Colors.transparent, body: _Queue(scroll)),
    ),
  ),
);

final class _Queue extends ConsumerWidget {
  const _Queue(this.scroll);

  final ScrollController scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final queue = ref.watch(playbackProvider.select((state) => state.queue));
    final library = ref.watch(libraryProvider);
    final player = ref.read(playbackProvider.notifier);
    // What has been played is history; the sheet starts at the current track.
    final offset = queue.index;
    final upcoming = [for (final entry in queue.entries.skip(offset + 1)) ?library[entry.mediaId]];
    final savable = [
      for (final entry in queue.entries)
        if (entry.mediaId >= 0) entry.mediaId,
    ];
    return Column(
      children: [
        Row(
          children: [
            const SizedBox(width: 24),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      l10n.queue,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (upcoming.isNotEmpty)
                    Text(
                      [
                        l10n.songCount(upcoming.length),
                        // Some files do not tell their length; a sum without them would be wrong.
                        if (upcoming.every((item) => item.file.durationMs > 0))
                          l10n.remaining(
                            formatDuration(upcoming.fold(Duration.zero, (sum, item) => sum + item.file.duration)),
                          ),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.playlist_add),
              tooltip: l10n.queueSave,
              onPressed: savable.isEmpty
                  ? null
                  : () async {
                      final name = await askForName(context, title: l10n.queueSave, action: l10n.save);
                      if (name == null) return;
                      await ref.read(repositoryProvider).createPlaylist(name, savable);
                      if (context.mounted) showMessage(context, l10n.addedTo(name));
                    },
            ),
            IconButton(
              icon: const Icon(Icons.clear_all),
              tooltip: l10n.queueClear,
              onPressed: offset + 1 >= queue.entries.length
                  ? null
                  : () => showMessage(context, l10n.removed, undo: player.clearUpcoming()),
            ),
            const SizedBox(width: 12),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ReorderableListView.builder(
            scrollController: scroll,
            buildDefaultDragHandles: false,
            itemExtent: tileExtent(context),
            itemCount: queue.entries.length - offset,
            onReorderItem: (from, to) => player.moveInQueue(from + offset, to + offset),
            itemBuilder: (_, i) {
              final entry = queue.entries[i + offset];
              final item = library[entry.mediaId];
              return ListTile(
                key: ValueKey(entry.uid),
                selected: i == 0,
                contentPadding: const EdgeInsets.only(left: 16, right: 4),
                leading: TileCover(item, current: i == 0),
                title: Text(item?.title ?? l10n.unknown, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: item == null
                    ? null
                    : Text(artistOf(item, l10n), maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (i > 0)
                      IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: l10n.removeFromQueue,
                        onPressed: () => showMessage(context, l10n.removed, undo: player.removeFromQueue(entry.uid)),
                      ),
                    ReorderableDragStartListener(
                      index: i,
                      child: const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.drag_handle)),
                    ),
                  ],
                ),
                onTap: i == 0 ? null : () => player.skipTo(i + offset),
              );
            },
          ),
        ),
      ],
    );
  }
}
