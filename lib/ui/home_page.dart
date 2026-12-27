import 'package:aura_core/aura_core.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../library/folder_scanner.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'artwork.dart';
import 'collection_page.dart';
import 'format.dart';
import 'settings_page.dart';

final class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final items = ref.watch(itemsProvider);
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

    final added = [...library.items]..sort((a, b) => b.addedAtMs.compareTo(a.addedAtMs));
    final played = [
      for (final item in library.items)
        if (library.statsOf(item.id).lastPlayedAtMs != null) item,
    ]..sort((a, b) => library.statsOf(b.id).lastPlayedAtMs!.compareTo(library.statsOf(a.id).lastPlayedAtMs!));
    final favorites = ref.watch(mixProvider(Mix.favorites));

    return RefreshIndicator(
      onRefresh: ref.read(scanProvider.notifier).refresh,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (scan.scanning) const LinearProgressIndicator(minHeight: 2),
          if (scan.failed) ListTile(leading: const Icon(Icons.warning_amber), title: Text(l10n.scanFailed)),
          if (current != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: player.toggle,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Artwork(current, size: 96, radius: 12),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(l10n.continueListening, style: Theme.of(context).textTheme.labelLarge),
                              const SizedBox(height: 4),
                              Text(
                                current.title,
                                style: Theme.of(context).textTheme.titleLarge,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(artistOf(current, l10n), maxLines: 1, overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          _Shelf(title: l10n.recentlyAdded, items: added),
          _Shelf(title: l10n.recentlyPlayed, items: played),
          _Shelf(title: l10n.mixFavorites, items: favorites),
          _SectionTitle(l10n.mixes),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final mix in Mix.values)
                  if (mix != Mix.favorites && ref.watch(mixProvider(mix)).isNotEmpty)
                    ActionChip(
                      label: Text(mixName(mix, l10n)),
                      onPressed: () => openCollection(
                        context,
                        CollectionPage(title: mixName(mix, l10n), items: (ref) => ref.watch(mixProvider(mix))),
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

final class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
    child: Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
  );
}

final class _Shelf extends ConsumerWidget {
  const _Shelf({required this.title, required this.items});

  static const _width = 136.0;

  final String title;
  final List<MediaItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (items.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final shown = items.take(20).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(title),
        SizedBox(
          height: _width + 12 + MediaQuery.textScalerOf(context).scale(42),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: shown.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) => SizedBox(
              width: _width,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => ref.read(playbackProvider.notifier).playItems(shown, startIndex: i),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Artwork(shown[i], size: _width, radius: 12),
                    const SizedBox(height: 6),
                    Text(shown[i].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodyMedium),
                    Text(
                      artistOf(shown[i], l10n),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
