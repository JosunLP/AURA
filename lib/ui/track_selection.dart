import 'package:aura_core/aura_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'dialogs.dart';
import 'media_tile.dart';

/// Lets several of the [MediaTile]s in [child] be selected, and offers what can be done with them above the list.
final class TrackSelection extends ConsumerStatefulWidget {
  const TrackSelection({super.key, required this.items, this.onRemove, required this.child});

  /// What [child] lists, in the same order.
  final List<MediaItem> items;

  /// Takes the selected items out of the list, if it is one that allows this.
  final void Function(Set<int> ids)? onRemove;
  final Widget child;

  /// `null` where nothing can be selected.
  static SelectionScope? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SelectionScope>();

  @override
  ConsumerState<TrackSelection> createState() => _TrackSelectionState();
}

final class SelectionScope extends InheritedWidget {
  const SelectionScope._({required this._ids, required this._change, required super.child});

  final Set<int> _ids;
  final void Function(Set<int>) _change;

  bool get isActive => _ids.isNotEmpty;
  bool contains(int id) => _ids.contains(id);
  void toggle(int id) => _change(contains(id) ? _ids.difference({id}) : {..._ids, id});

  @override
  bool updateShouldNotify(SelectionScope oldWidget) => !setEquals(oldWidget._ids, _ids);
}

enum _Action { playNext, addToQueue, favorite, remove }

final class _TrackSelectionState extends ConsumerState<TrackSelection> {
  Set<int> _ids = const {};

  void _change(Set<int> ids) => setState(() => _ids = ids);
  void _clear() => _change(const {});

  void _run(_Action action, List<MediaItem> items) {
    final l10n = AppLocalizations.of(context);
    final player = ref.read(playbackProvider.notifier);
    switch (action) {
      case _Action.playNext:
        player.playNext(items);
        showMessage(context, l10n.queued(items.length));
      case _Action.addToQueue:
        player.addToQueue(items);
        showMessage(context, l10n.queued(items.length));
      case _Action.favorite:
        ref.read(repositoryProvider).setFavorites([for (final item in items) item.id], true);
        showMessage(context, l10n.addedTo(l10n.mixFavorites));
      case _Action.remove:
        widget.onRemove!({for (final item in items) item.id});
    }
    _clear();
  }

  @override
  Widget build(BuildContext context) {
    // Files can disappear while they are selected.
    final selected = [
      if (_ids.isNotEmpty)
        for (final item in widget.items)
          if (_ids.contains(item.id)) item,
    ];
    return PopScope(
      canPop: selected.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _clear();
      },
      child: Column(
        children: [
          if (selected.isNotEmpty) _bar(context, selected),
          Expanded(
            child: SelectionScope._(ids: {for (final item in selected) item.id}, change: _change, child: widget.child),
          ),
        ],
      ),
    );
  }

  Widget _bar(BuildContext context, List<MediaItem> selected) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    PopupMenuItem<_Action> entry(_Action action, IconData icon, String label) => PopupMenuItem(
      value: action,
      child: ListTile(contentPadding: EdgeInsets.zero, leading: Icon(icon), title: Text(label)),
    );
    return Material(
      color: colors.secondaryContainer,
      child: IconTheme.merge(
        data: IconThemeData(color: colors.onSecondaryContainer),
        child: Row(
          children: [
            IconButton(icon: const Icon(Icons.close), tooltip: l10n.cancel, onPressed: _clear),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  l10n.selectedCount(selected.length),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(color: colors.onSecondaryContainer),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.select_all),
              tooltip: l10n.selectAll,
              onPressed: () => _change({for (final item in widget.items) item.id}),
            ),
            IconButton(
              icon: const Icon(Icons.playlist_add),
              tooltip: l10n.addToPlaylist,
              onPressed: () async {
                if (await showAddToPlaylist(context, [for (final item in selected) item.id]) && mounted) _clear();
              },
            ),
            PopupMenuButton<_Action>(
              tooltip: l10n.more,
              onSelected: (action) => _run(action, selected),
              itemBuilder: (_) => [
                entry(_Action.playNext, Icons.playlist_play, l10n.playNext),
                entry(_Action.addToQueue, Icons.add_to_queue, l10n.addToQueue),
                entry(_Action.favorite, Icons.favorite_border, l10n.addFavorite),
                if (widget.onRemove != null) entry(_Action.remove, Icons.playlist_remove, l10n.removeFromPlaylist),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
