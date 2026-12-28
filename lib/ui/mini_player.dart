import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import 'artwork.dart';
import 'format.dart';
import 'now_playing_page.dart';
import 'swipe.dart';

final class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(currentItemProvider);
    if (item == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final player = ref.read(playbackProvider.notifier);
    final playing = ref.watch(playbackProvider.select((state) => state.playing));
    // In a book, a careless swipe would lose the place.
    final skips = item.file.kind == MediaKind.music;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ExcludeSemantics(child: PlaybackProgress()),
          Swipeable(
            onUp: () => openNowPlaying(context),
            onLeft: skips ? player.next : null,
            onRight: skips ? player.previous : null,
            child: ListTile(
              leading: Artwork(item, size: 44),
              title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(artistOf(item, l10n), maxLines: 1, overflow: TextOverflow.ellipsis),
              contentPadding: const EdgeInsets.only(left: 16, right: 4),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                    tooltip: playing ? l10n.pause : l10n.play,
                    onPressed: player.toggle,
                  ),
                  IconButton(icon: const Icon(Icons.skip_next), tooltip: l10n.next, onPressed: player.nextChapter),
                ],
              ),
              onTap: () => openNowPlaying(context),
            ),
          ),
        ],
      ),
    );
  }
}

/// How far the current item has got, as a line.
final class PlaybackProgress extends ConsumerWidget {
  const PlaybackProgress({super.key, this.height = 2});

  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final duration = ref.watch(durationProvider).inMilliseconds;
    final position = ref.watch(positionProvider).inMilliseconds;
    return LinearProgressIndicator(
      value: duration == 0 ? 0 : (position / duration).clamp(0, 1),
      minHeight: height,
      backgroundColor: Colors.transparent,
    );
  }
}
