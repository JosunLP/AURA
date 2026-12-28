import 'package:aura_core/aura_core.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../providers.dart';
import 'artwork.dart';
import 'collection_page.dart';
import 'dialogs.dart';
import 'format.dart';
import 'smart_playlist_editor.dart';

final class MixesPage extends ConsumerWidget {
  const MixesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final repository = ref.read(repositoryProvider);
    final playlists = ref.watch(playlistsProvider).value ?? const [];
    final library = ref.watch(libraryProvider);
    final smart = ref.watch(smartPlaylistsProvider).value ?? const [];
    final simple = ref.watch(currentSettingsProvider.select((s) => s.uiMode == UiMode.simple));

    Widget header(String title, {VoidCallback? onAdd, String? addLabel}) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
          ),
          if (onAdd != null) IconButton(icon: const Icon(Icons.add), tooltip: addLabel, onPressed: onAdd),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.playlistsAndMixes)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          header(
            l10n.playlists,
            addLabel: l10n.newPlaylist,
            onAdd: () async {
              final name = await askForName(context, title: l10n.newPlaylist, action: l10n.create);
              if (name != null) await repository.createPlaylist(name);
            },
          ),
          if (playlists.isEmpty) ListTile(title: Text(l10n.emptyList)),
          for (final playlist in playlists)
            ListTile(
              leading: _Cover([for (final id in playlist.mediaIds.take(50)) ?library[id]], icon: Icons.queue_music),
              title: Text(playlist.name),
              subtitle: Text(l10n.songCount(playlist.mediaIds.length)),
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PlaylistPage(playlist.id))),
            ),
          if (!simple) ...[
            header(
              l10n.smartPlaylists,
              addLabel: l10n.newSmartPlaylist,
              onAdd: () =>
                  Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const SmartPlaylistEditor())),
            ),
            if (smart.isEmpty) ListTile(title: Text(l10n.emptyList)),
            for (final playlist in smart)
              ListTile(
                leading: const SizedBox.square(dimension: 48, child: Icon(Icons.auto_awesome)),
                title: Text(playlist.name),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: l10n.delete,
                  onPressed: () async {
                    if (await confirmDeletion(context, title: l10n.deleteQuestion(playlist.name))) {
                      await repository.deleteSmartPlaylist(playlist.id);
                    }
                  },
                ),
                onTap: () => openCollection(
                  context,
                  CollectionPage(
                    title: playlist.name,
                    items: (ref) => playlist.definition.evaluate(
                      ref.watch(libraryProvider),
                      nowMs: ref.watch(clockProvider)().millisecondsSinceEpoch,
                    ),
                  ),
                ),
              ),
          ],
          header(l10n.mixes),
          for (final mix in Mix.values)
            ListTile(
              leading: _Cover(ref.watch(mixProvider(mix)), icon: Icons.blur_on),
              title: Text(mixName(mix, l10n)),
              subtitle: Text(l10n.songCount(ref.watch(mixProvider(mix)).length)),
              onTap: () => openCollection(
                context,
                CollectionPage(title: mixName(mix, l10n), items: (ref) => ref.watch(mixProvider(mix))),
              ),
            ),
        ],
      ),
    );
  }
}

final class _Cover extends StatelessWidget {
  const _Cover(this.items, {required this.icon});

  final List<MediaItem> items;

  /// For a list with nothing in it.
  final IconData icon;

  @override
  Widget build(BuildContext context) =>
      items.isEmpty ? SizedBox.square(dimension: 48, child: Icon(icon)) : CoverCollage(items, size: 48);
}

final class PlaylistPage extends ConsumerStatefulWidget {
  const PlaylistPage(this.id, {super.key});

  final int id;

  @override
  ConsumerState<PlaylistPage> createState() => _PlaylistPageState();
}

final class _PlaylistPageState extends ConsumerState<PlaylistPage> {
  int get id => widget.id;

  /// Shown until the change is stored, so that a moved entry does not jump back for a moment.
  List<int>? _pending;

  Future<void> _store(List<int> mediaIds) async {
    setState(() => _pending = mediaIds);
    await ref.read(repositoryProvider).setPlaylistItems(id, mediaIds);
  }

  void _remove(List<int> before, List<int> after) {
    final repository = ref.read(repositoryProvider);
    _store(after);
    showMessage(
      context,
      AppLocalizations.of(context).removed,
      undo: () => repository.undoRemoval(id, before: before, after: after),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playlistsProvider, (_, _) => setState(() => _pending = null));
    final l10n = AppLocalizations.of(context);
    final repository = ref.read(repositoryProvider);
    final playlist = (ref.watch(playlistsProvider).value ?? const []).where((other) => other.id == id).firstOrNull;
    if (playlist == null) return const Scaffold(); // just deleted
    final mediaIds = _pending ?? playlist.mediaIds;
    final library = ref.watch(libraryProvider);
    // Entries whose file is missing are hidden, but stay in the playlist.
    final positions = [
      for (final (position, mediaId) in mediaIds.indexed)
        if (library[mediaId] != null) position,
    ];
    return CollectionPage(
      title: playlist.name,
      items: (_) => [for (final position in positions) library[mediaIds[position]]!],
      onReorder: (from, to) => _store(moveShown(mediaIds, positions, from, to)),
      onRemove: (ids) => _remove(mediaIds, mediaIds.whereNot(ids.contains).toList()),
      itemActions: (index) => [
        (
          icon: Icons.playlist_remove,
          label: l10n.removeFromPlaylist,
          run: () => _remove(mediaIds, [...mediaIds]..removeAt(positions[index])),
        ),
      ],
      actions: [
        IconButton(
          icon: const Icon(Icons.edit_outlined),
          tooltip: l10n.rename,
          onPressed: () async {
            final name = await askForName(context, title: l10n.rename, initial: playlist.name, action: l10n.save);
            if (name != null) await repository.renamePlaylist(id, name);
          },
        ),
        IconButton(
          icon: const Icon(Icons.delete_outline),
          tooltip: l10n.delete,
          onPressed: () async {
            if (!await confirmDeletion(context, title: l10n.deleteQuestion(playlist.name)) || !context.mounted) return;
            Navigator.pop(context);
            await repository.deletePlaylist(id);
          },
        ),
      ],
    );
  }
}
