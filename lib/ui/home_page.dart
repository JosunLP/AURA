import 'package:aura_core/aura_core.dart';
import 'package:collection/collection.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../library/folder_scanner.dart';
import '../network/remote_library.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'artwork.dart';
import 'collection_page.dart';
import 'cover_card.dart';
import 'format.dart';
import 'groups.dart';
import 'media_tile.dart';
import 'mini_player.dart';
import 'now_playing_page.dart';
import 'servers_page.dart';
import 'settings_page.dart';
import 'statistics_page.dart';

final class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final items = ref.watch(itemsProvider);
    final simple = ref.watch(currentSettingsProvider.select((s) => s.uiMode == UiMode.simple));
    final hour = ref.watch(clockProvider)().hour;
    final greeting = switch (hour) {
      >= 5 && < 11 => l10n.greetingMorning,
      >= 11 && < 18 => l10n.greetingDay,
      _ => l10n.greetingEvening,
    };
    final isEmpty = items.value?.isEmpty ?? false;
    return Scaffold(
      appBar: AppBar(
        title: isEmpty ? null : Text(greeting),
        actions: [
          if (!isEmpty && !simple)
            IconButton(
              icon: const Icon(Icons.insights),
              tooltip: l10n.statistics,
              onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const StatisticsPage())),
            ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: l10n.settings,
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const SettingsPage())),
          ),
        ],
      ),
      body: switch (items.value) {
        null => const SizedBox.shrink(), // loads within a frame or two; a spinner would only flicker
        [] => const _Welcome(),
        _ => const _Overview(),
      },
    );
  }
}

/// Looks for what is new on this device, and goes on in the background with folders on servers.
Future<void> refreshLibrary(WidgetRef ref) {
  ref.read(remoteLibraryProvider.notifier).refresh().ignore();
  return ref.read(scanProvider.notifier).refresh();
}

Future<void> importFiles(WidgetRef ref) async {
  final files = await openFiles(
    acceptedTypeGroups: [
      XTypeGroup(
        label: 'Audio, Video',
        extensions: [for (final extension in audioTypes.keys.followedBy(videoTypes.keys)) extension.substring(1)],
        uniformTypeIdentifiers: const ['public.audio', 'public.movie', 'org.matroska.mkv', 'org.webmproject.webm'],
      ),
    ],
  );
  if (files.isEmpty) return;
  await ref.read(scanProvider.notifier).import([for (final file in files) (name: file.name, path: file.path)]);
}

/// Shown for as long as there is nothing to play; replaces a separate onboarding.
final class _Welcome extends ConsumerWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final scan = ref.watch(scanProvider);
    final controller = ref.read(scanProvider.notifier);
    final canImport = ref.watch(mediaSourceProvider).canImport;
    final hasAccess = scan.access == LibraryAccess.granted;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.welcomeTitle, style: text.headlineMedium),
              const SizedBox(height: 12),
              Text(l10n.welcomeText, style: text.titleMedium),
              const SizedBox(height: 24),
              for (final promise in [l10n.promiseNoAds, l10n.promiseNoAccount, l10n.promiseOffline])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(Icons.check, color: Theme.of(context).colorScheme.secondary),
                      const SizedBox(width: 12),
                      Expanded(child: Text(promise)),
                    ],
                  ),
                ),
              const SizedBox(height: 24),
              if (scan.scanning) ...[
                Text(l10n.scanning),
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ] else if (!hasAccess) ...[
                FilledButton(onPressed: controller.requestAccess, child: Text(l10n.chooseMedia)),
                const SizedBox(height: 12),
                if (scan.access == LibraryAccess.denied) Text(l10n.accessDenied, style: text.bodySmall),
              ] else ...[
                if (canImport) ...[
                  FilledButton(onPressed: () => importFiles(ref), child: Text(l10n.importFiles)),
                  const SizedBox(height: 8),
                ],
                OutlinedButton(onPressed: controller.refresh, child: Text(l10n.scanAgain)),
                const SizedBox(height: 12),
                Text(
                  scan.failed
                      ? l10n.scanFailed
                      : canImport
                      ? l10n.emptyImportHint
                      : '${l10n.emptyLibrary}. ${l10n.emptyLibraryHint}',
                  style: text.bodySmall,
                ),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: () =>
                      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ServersPage())),
                  icon: const Icon(Icons.cloud_outlined),
                  label: Text(l10n.streamFromServer),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

final class _Overview extends ConsumerWidget {
  const _Overview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final library = ref.watch(libraryProvider);
    final scan = ref.watch(scanProvider);
    final player = ref.read(playbackProvider.notifier);
    final current = ref.watch(currentItemProvider);
    final songs = ref.watch(songsProvider);
    final added = ref.watch(recentlyAddedProvider);

    final played = [
      for (final item in library.items)
        if (library.statsOf(item.id).lastPlayedAtMs != null) item,
    ]..sort((a, b) => library.statsOf(b.id).lastPlayedAtMs!.compareTo(library.statsOf(a.id).lastPlayedAtMs!));
    final favorites = ref.watch(mixProvider(Mix.favorites));
    final mixes = [
      for (final mix in Mix.values)
        if (mix != Mix.favorites)
          if (ref.watch(mixProvider(mix)) case final items when items.isNotEmpty) (mix: mix, items: items),
    ];

    return RefreshIndicator(
      onRefresh: () => refreshLibrary(ref),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (scan.scanning) const LinearProgressIndicator(minHeight: 2),
          if (scan.failed) ListTile(leading: const Icon(Icons.warning_amber), title: Text(l10n.scanFailed)),
          if (current != null) _Current(current),
          if (songs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.shuffle),
                label: Text(l10n.shuffleAll),
                onPressed: () => player.playItems(songs, shuffle: ShuffleMode.smart),
              ),
            ),
          const _Begun(),
          CoverShelf(
            title: l10n.recentlyAdded,
            itemCount: added.length,
            itemBuilder: (context, i) {
              final (:album, :item) = added[i];
              return album != null
                  ? groupCard(context, album)
                  : CoverCard(
                      cover: Artwork(item, radius: CoverCard.radius),
                      title: item.title,
                      subtitle: artistOf(item, l10n),
                      onTap: () => player.playItems([item]),
                      onLongPress: () => showItemMenu(context, item),
                    );
            },
          ),
          CoverShelf(
            title: l10n.mixes,
            itemCount: mixes.length,
            itemBuilder: (context, i) {
              final (:mix, :items) = mixes[i];
              return CoverCard(
                cover: CoverCollage(items, radius: CoverCard.radius),
                title: mixName(mix, l10n),
                subtitle: l10n.songCount(items.length),
                onTap: () => openCollection(
                  context,
                  CollectionPage(title: mixName(mix, l10n), items: (ref) => ref.watch(mixProvider(mix))),
                ),
              );
            },
          ),
          _Shelf(title: l10n.recentlyPlayed, items: played),
          _Shelf(title: l10n.mixFavorites, items: favorites),
        ],
      ),
    );
  }
}

/// What is loaded, how far it has got, and a button to go on with it.
final class _Current extends ConsumerWidget {
  const _Current(this.item);

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final playing = ref.watch(playbackProvider.select((state) => state.playing));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openNowPlaying(context),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Artwork(item, size: 88, radius: 12),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            playing ? l10n.nowPlaying : l10n.continueListening,
                            style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            item.title,
                            style: theme.textTheme.titleLarge,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(artistOf(item, l10n), maxLines: 1, overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                      iconSize: 28,
                      tooltip: playing ? l10n.pause : l10n.play,
                      onPressed: ref.read(playbackProvider.notifier).toggle,
                    ),
                  ],
                ),
              ),
              const ExcludeSemantics(child: PlaybackProgress(height: 4)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Later than anything that has been played.
const _now = 1 << 62;

/// Books and podcasts that have been begun, the last one heard first.
final class _Begun extends ConsumerWidget {
  const _Begun();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final library = ref.watch(libraryProvider);
    final begun = [
      for (final group in ref.watch(spokenProvider))
        if (group.name != null)
          if (resumePoint(group.items, library) case final point?) (group: group, point: point),
    ];
    // What is loaded was heard last, but only counts as played once it is left.
    final current = ref.watch(playbackProvider.select((state) => state.currentId));
    int lastPlayed(MediaGroup group) => group.items.any((item) => item.id == current)
        ? _now
        : group.items.map((item) => library.statsOf(item.id).lastPlayedAtMs ?? 0).max;
    begun.sort((a, b) => lastPlayed(b.group).compareTo(lastPlayed(a.group)));
    return CoverShelf(
      title: l10n.keepListening,
      itemCount: begun.length,
      itemBuilder: (_, i) {
        final (:group, :point) = begun[i];
        return CoverCard(
          cover: Artwork(group.items[point.index], radius: CoverCard.radius),
          title: group.name!,
          subtitle: group.items.length > 1 ? group.items[point.index].title : group.subtitle ?? l10n.unknownArtist,
          progress: point.progress,
          onTap: () => ref.read(playbackProvider.notifier).playItems(group.items, startIndex: point.index),
          onLongPress: () => showGroupMenu(context, group),
        );
      },
    );
  }
}

final class _Shelf extends ConsumerWidget {
  const _Shelf({required this.title, required this.items});

  final String title;
  final List<MediaItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final shown = items.take(20).toList();
    return CoverShelf(
      title: title,
      itemCount: shown.length,
      itemBuilder: (context, i) => CoverCard(
        cover: Artwork(shown[i], radius: CoverCard.radius),
        title: shown[i].title,
        subtitle: artistOf(shown[i], l10n),
        onTap: () => ref.read(playbackProvider.notifier).playItems(shown, startIndex: i),
        onLongPress: () => showItemMenu(context, shown[i]),
      ),
    );
  }
}
