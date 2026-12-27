import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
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
    builder: (_, scroll) => _Queue(scroll),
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
    return Column(
      children: [
        Semantics(header: true, child: Text(l10n.queue, style: Theme.of(context).textTheme.titleLarge)),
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
                leading: i == 0
                    ? const Icon(Icons.play_arrow)
                    : IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: l10n.removeFromQueue,
                        onPressed: () => player.removeFromQueue(entry.uid),
                      ),
                title: Text(item?.title ?? l10n.unknown, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: item == null
                    ? null
                    : Text(artistOf(item, l10n), maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: ReorderableDragStartListener(
                  index: i,
                  child: const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.drag_handle)),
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
