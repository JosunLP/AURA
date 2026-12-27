import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'format.dart';
import 'media_tile.dart';

final duplicatesProvider = Provider.autoDispose<List<List<MediaItem>>>(
  (ref) => findDuplicates(ref.watch(itemsProvider).value ?? const []),
);

/// Shows what is there twice and where. Deciding what to delete stays with the user.
final class DuplicatesPage extends ConsumerWidget {
  const DuplicatesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final groups = ref.watch(duplicatesProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.duplicates)),
      body: groups.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(l10n.duplicatesNone, textAlign: TextAlign.center),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: groups.length + 1,
              itemBuilder: (_, i) {
                if (i == 0) return Padding(padding: const EdgeInsets.all(16), child: Text(l10n.duplicatesHint));
                final group = groups[i - 1];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                      child: Semantics(
                        header: true,
                        child: Text('${group.first.title} · ${artistOf(group.first, l10n)}', style: text.titleMedium),
                      ),
                    ),
                    for (final item in group) _Copy(item),
                  ],
                );
              },
            ),
    );
  }
}

final class _Copy extends ConsumerWidget {
  const _Copy(this.item);

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final file = item.file;
    final format = p.extension(file.audioPath).replaceFirst('.', '').toUpperCase();
    final megabytes = MaterialLocalizations.of(context).formatDecimal((file.sizeBytes / 1e6).ceil());
    return ListTile(
      title: Text([format, if (!file.isPassage) '$megabytes MB', formatDuration(file.duration)].join(' · ')),
      // In full, since the location is what tells copies apart.
      subtitle: Text(file.audioPath),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!file.isPassage)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: l10n.deleteFile,
              onPressed: () => deleteFromDevice(context, item),
            ),
          IconButton(
            icon: const Icon(Icons.more_vert),
            tooltip: l10n.more,
            onPressed: () => showItemMenu(context, item),
          ),
        ],
      ),
      onTap: () => ref.read(playbackProvider.notifier).playItems([item]),
    );
  }
}
