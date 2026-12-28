import 'package:aura_core/aura_core.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'cover_card.dart';
import 'groups.dart';
import 'media_tile.dart';
import 'mixes_page.dart';
import 'track_selection.dart';

final class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.focus});

  final FocusNode? focus;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

final class _SearchPageState extends ConsumerState<SearchPage> {
  /// Songs are what is looked for most; the rest must not push them out of sight.
  static const _groupLimit = 3;

  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final library = ref.watch(libraryProvider);
    final index = ref.watch(searchIndexProvider).value;
    final artists = ref.watch(groupSearchProvider(SearchArea.artists)).value;
    final albums = ref.watch(groupSearchProvider(SearchArea.albums)).value;
    final spoken = ref.watch(groupSearchProvider(SearchArea.spoken)).value;
    final playlists = ref.watch(playlistsProvider).value ?? const [];
    // The largest first; a library can have hundreds of them.
    final genres = ref
        .watch(groupsProvider(GroupKind.genre))
        .where((genre) => genre.name != null)
        .sorted((a, b) => b.items.length.compareTo(a.items.length))
        .take(24)
        .toList();
    final playlistSearch = ref.watch(playlistSearchProvider);
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: ListenableBuilder(
          listenable: _query,
          builder: (_, _) => SearchBar(
            controller: _query,
            focusNode: widget.focus,
            hintText: l10n.searchHint,
            leading: const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.search)),
            trailing: [
              if (_query.text.isNotEmpty)
                IconButton(icon: const Icon(Icons.clear), tooltip: l10n.delete, onPressed: _query.clear),
            ],
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: _query,
        builder: (context, _) {
          final query = _query.text;
          final hits = [for (final id in index?.search(query) ?? const <int>[]) ?library[id]];
          List<Widget> found(GroupSearch? search) => [
            for (final i in search?.index.search(query, limit: _groupLimit) ?? const <int>[])
              GroupTile(search!.groups[i]),
          ];
          final byId = {for (final playlist in playlists) playlist.id: playlist};
          final sections = <(String, List<Widget>)>[
            (l10n.artists, found(artists)),
            (l10n.albums, found(albums)),
            (l10n.audiobooks, found(spoken)),
            (
              l10n.playlists,
              [
                for (final id in playlistSearch.search(query, limit: _groupLimit))
                  if (byId[id] case final playlist?)
                    ListTile(
                      leading: const SizedBox.square(dimension: 48, child: Icon(Icons.queue_music)),
                      title: Text(playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(l10n.songCount(playlist.mediaIds.length)),
                      onTap: () =>
                          Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PlaylistPage(playlist.id))),
                    ),
              ],
            ),
          ].where((section) => section.$2.isNotEmpty).toList();
          if (query.trim().isEmpty && genres.isNotEmpty) {
            return ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                SectionTitle(l10n.genres),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final genre in genres)
                        ActionChip(label: Text(genre.name!), onPressed: () => openGroup(context, genre)),
                    ],
                  ),
                ),
              ],
            );
          }
          if (hits.isEmpty && sections.isEmpty) {
            return Center(child: Text(query.trim().isEmpty || index == null ? l10n.searchHint : l10n.noResults));
          }
          return TrackSelection(
            items: hits,
            child: CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                for (final (title, tiles) in sections) SliverList.list(children: [SectionTitle(title), ...tiles]),
                if (sections.isNotEmpty && hits.isNotEmpty) SliverToBoxAdapter(child: SectionTitle(l10n.songs)),
                SliverFixedExtentList.builder(
                  itemExtent: tileExtent(context),
                  itemCount: hits.length,
                  itemBuilder: (_, i) => MediaTile(
                    item: hits[i],
                    onTap: () => ref.read(playbackProvider.notifier).playItems(hits, startIndex: i),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
