import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'dialogs.dart';
import 'format.dart';

Future<void> showMarks(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.7,
    maxChildSize: 0.95,
    builder: (_, scroll) => _Marks(scroll),
  ),
);

final _bookmarksProvider = StreamProvider.autoDispose.family<List<Bookmark>, int>(
  (ref, mediaId) => ref.watch(repositoryProvider).watchBookmarks(mediaId),
);

String chapterName(Chapter chapter, int index, AppLocalizations l10n) =>
    chapter.title.isEmpty ? l10n.chapterNumber(index + 1) : chapter.title;

/// Ways to find a place within the current file: repeated passage, bookmarks and chapters.
final class _Marks extends ConsumerWidget {
  const _Marks(this.scroll);

  final ScrollController scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final item = ref.watch(currentItemProvider);
    if (item == null) return const SizedBox.shrink();
    final repository = ref.read(repositoryProvider);
    final player = ref.read(playbackProvider.notifier);
    final loop = ref.watch(playbackProvider.select((state) => state.loop));
    final chapters = ref.watch(playbackProvider.select((state) => state.chapters));
    final chapter = ref.watch(positionProvider.select((position) => chapterIndexAt(chapters, position)));
    final bookmarks = ref.watch(_bookmarksProvider(item.id)).value ?? const [];

    Widget header(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Semantics(header: true, child: Text(title, style: theme.textTheme.titleMedium)),
    );

    return CustomScrollView(
      controller: scroll,
      slivers: [
        SliverList.list(
          children: [
            ListTile(
              leading: Icon(loop?.end == null ? Icons.repeat : Icons.repeat_on),
              title: Text(l10n.loop),
              subtitle: Text(switch (loop) {
                null => l10n.loopSetStart,
                (:final start, end: null) => l10n.loopSetEnd(formatDuration(start)),
                (:final start, :final end?) => l10n.loopActive(formatDuration(start), formatDuration(end)),
              }),
              selected: loop != null,
              onTap: player.cycleLoop,
            ),
            if (!item.isGuest) ...[
              header(l10n.bookmarks),
              ListTile(
                leading: const Icon(Icons.bookmark_add_outlined),
                title: Text(l10n.addBookmark),
                onTap: () => repository.addBookmark(item.id, ref.read(positionProvider)),
              ),
            ],
            for (final bookmark in bookmarks)
              ListTile(
                leading: const Icon(Icons.bookmark_outline),
                title: Text(bookmark.name.isEmpty ? formatDuration(bookmark.position) : bookmark.name),
                subtitle: bookmark.name.isEmpty ? null : Text(formatDuration(bookmark.position)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      tooltip: l10n.rename,
                      onPressed: () async {
                        final name = await askForName(
                          context,
                          title: l10n.rename,
                          initial: bookmark.name,
                          action: l10n.save,
                        );
                        if (name != null) await repository.renameBookmark(bookmark.id, name);
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: l10n.delete,
                      onPressed: () => repository.deleteBookmark(bookmark.id),
                    ),
                  ],
                ),
                onTap: () => player.seek(bookmark.position),
              ),
            if (chapters.isNotEmpty) header(l10n.chapters),
          ],
        ),
        SliverList.builder(
          itemCount: chapters.length,
          itemBuilder: (_, i) => ListTile(
            selected: i == chapter,
            leading: Icon(i == chapter ? Icons.play_arrow : Icons.article_outlined),
            title: Text(chapterName(chapters[i], i, l10n)),
            trailing: Text(formatDuration(chapters[i].start)),
            onTap: () => player.seek(chapters[i].start),
          ),
        ),
        const SliverSafeArea(top: false, sliver: SliverToBoxAdapter(child: SizedBox(height: 16))),
      ],
    );
  }
}
