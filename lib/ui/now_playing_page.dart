import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'artwork.dart';
import 'audio_info_sheet.dart';
import 'cover_theme.dart';
import 'equalizer_page.dart';
import 'format.dart';
import 'lyrics_page.dart';
import 'marks_sheet.dart';
import 'media_tile.dart';
import 'queue_sheet.dart';

const _playerRoute = 'player';

void openNowPlaying(BuildContext context) {
  final navigator = Navigator.of(context, rootNavigator: true);
  String? top;
  // The only way to look at the top route; nothing is popped.
  navigator.popUntil((route) {
    top = route.settings.name;
    return true;
  });
  if (top == _playerRoute) return;
  navigator.push(
    PageRouteBuilder<void>(
      settings: const RouteSettings(name: _playerRoute),
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => const CoverTheme(child: NowPlayingPage()),
      transitionsBuilder: (context, animation, _, child) => MediaQuery.disableAnimationsOf(context)
          ? child
          : SlideTransition(
              position: animation.drive(
                Tween(begin: const Offset(0, 1), end: Offset.zero).chain(CurveTween(curve: Curves.easeOutCubic)),
              ),
              child: child,
            ),
    ),
  );
}

final class NowPlayingPage extends ConsumerWidget {
  const NowPlayingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final item = ref.watch(currentItemProvider);
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final cover = Center(child: AspectRatio(aspectRatio: 1, child: Artwork(item, radius: 20)));
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down),
          tooltip: l10n.close,
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(l10n.nowPlaying, style: Theme.of(context).textTheme.titleMedium),
        centerTitle: true,
        actions: [
          if (item != null) ...[
            IconButton(
              icon: const Icon(Icons.lyrics_outlined),
              tooltip: l10n.lyrics,
              onPressed: () => openLyrics(context),
            ),
            if (!item.isGuest)
              IconButton(
                icon: const Icon(Icons.more_horiz),
                tooltip: l10n.more,
                onPressed: () => showItemMenu(context, item),
              ),
          ],
        ],
      ),
      body: SafeArea(
        child: item == null
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: landscape
                    ? Row(
                        children: [
                          Expanded(child: cover),
                          const SizedBox(width: 24),
                          Expanded(
                            child: Center(child: SingleChildScrollView(child: _Controls(item))),
                          ),
                        ],
                      )
                    // With large text the cover gives way first, then the controls scroll.
                    : LayoutBuilder(
                        builder: (context, constraints) => Column(
                          children: [
                            Expanded(child: cover),
                            const SizedBox(height: 16),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.8),
                              child: SingleChildScrollView(child: _Controls(item)),
                            ),
                          ],
                        ),
                      ),
              ),
      ),
    );
  }
}

final class _Controls extends ConsumerWidget {
  const _Controls(this.item);

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final state = ref.watch(playbackProvider);
    final player = ref.read(playbackProvider.notifier);
    final mode = ref.watch(currentSettingsProvider.select((s) => s.uiMode));
    final favorite = ref.watch(libraryProvider.select((library) => library.statsOf(item.id).favorite));
    final spoken = item.file.kind != MediaKind.music;
    final activeColor = theme.colorScheme.primary;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.title, style: theme.textTheme.headlineSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(
                    artistOf(item, l10n),
                    style: theme.textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (item.album != null)
                    Text(
                      item.album!,
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            if (!item.isGuest)
              IconButton(
                icon: Icon(favorite ? Icons.favorite : Icons.favorite_border),
                color: favorite ? activeColor : null,
                isSelected: favorite,
                tooltip: favorite ? l10n.removeFavorite : l10n.addFavorite,
                onPressed: () => ref.read(repositoryProvider).setFavorite(item.id, !favorite),
              ),
          ],
        ),
        const SizedBox(height: 8),
        const _ChapterName(),
        const _SeekBar(),
        _FittedRow(
          children: [
            if (spoken)
              IconButton(
                icon: const Icon(Icons.skip_previous),
                tooltip: l10n.previous,
                onPressed: player.previousChapter,
              )
            else
              IconButton(
                icon: Icon(state.queue.shuffle == ShuffleMode.smart ? Icons.shuffle_on_outlined : Icons.shuffle),
                color: state.queue.shuffle == ShuffleMode.off ? null : activeColor,
                tooltip: switch (state.queue.shuffle) {
                  ShuffleMode.off => l10n.shuffleOff,
                  ShuffleMode.random => l10n.shuffleRandom,
                  ShuffleMode.smart => l10n.shuffleSmart,
                },
                onPressed: () => player.setShuffle(_following(ShuffleMode.values, state.queue.shuffle)),
              ),
            IconButton(
              icon: Icon(spoken ? Icons.replay : Icons.skip_previous),
              iconSize: 36,
              tooltip: spoken ? l10n.back15 : l10n.previous,
              onPressed: spoken ? () => player.seekBy(const Duration(seconds: -15)) : player.previousChapter,
            ),
            IconButton.filled(
              icon: Icon(state.playing ? Icons.pause : Icons.play_arrow),
              iconSize: 44,
              padding: const EdgeInsets.all(14),
              tooltip: state.playing ? l10n.pause : l10n.play,
              onPressed: player.toggle,
            ),
            IconButton(
              icon: Icon(spoken ? Icons.forward_30 : Icons.skip_next),
              iconSize: 36,
              tooltip: spoken ? l10n.forward30 : l10n.next,
              onPressed: spoken ? () => player.seekBy(const Duration(seconds: 30)) : player.nextChapter,
            ),
            if (spoken)
              IconButton(icon: const Icon(Icons.skip_next), tooltip: l10n.next, onPressed: player.nextChapter)
            else
              IconButton(
                icon: Icon(state.repeat == QueueRepeat.one ? Icons.repeat_one : Icons.repeat),
                color: state.repeat == QueueRepeat.off ? null : activeColor,
                tooltip: switch (state.repeat) {
                  QueueRepeat.off => l10n.repeatOff,
                  QueueRepeat.all => l10n.repeatAll,
                  QueueRepeat.one => l10n.repeatOne,
                },
                onPressed: () => player.setRepeat(_following(QueueRepeat.values, state.repeat)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        _FittedRow(
          children: [
            if (mode != UiMode.simple || spoken)
              TextButton(
                onPressed: () => _chooseSpeed(context, ref),
                child: Text('${state.speed}×', semanticsLabel: '${l10n.speed} ${state.speed}'),
              ),
            IconButton(
              icon: const Icon(Icons.bedtime_outlined),
              color: state.hasSleepTimer ? activeColor : null,
              isSelected: state.hasSleepTimer,
              tooltip: l10n.sleepTimer,
              onPressed: () => _chooseSleep(context, ref),
            ),
            if (mode != UiMode.simple || spoken)
              IconButton(
                icon: Icon(state.loop == null ? Icons.bookmark_border : Icons.repeat_on),
                color: state.loop == null ? null : activeColor,
                isSelected: state.loop != null,
                tooltip: l10n.marks,
                onPressed: () => showMarks(context),
              ),
            if (mode != UiMode.simple)
              IconButton(
                icon: const Icon(Icons.equalizer),
                tooltip: l10n.equalizer,
                onPressed: () =>
                    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const EqualizerPage())),
              ),
            if (mode == UiMode.expert)
              IconButton(
                icon: const Icon(Icons.info_outline),
                tooltip: l10n.audioInfo,
                onPressed: () => showAudioInfo(context),
              ),
            IconButton(icon: const Icon(Icons.queue_music), tooltip: l10n.queue, onPressed: () => showQueue(context)),
          ],
        ),
      ],
    );
  }
}

final class _ChapterName extends ConsumerWidget {
  const _ChapterName();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chapters = ref.watch(playbackProvider.select((state) => state.chapters));
    final index = ref.watch(positionProvider.select((position) => chapterIndexAt(chapters, position)));
    if (index < 0) return const SizedBox.shrink();
    return Text(
      chapterName(chapters[index], index, AppLocalizations.of(context)),
      style: Theme.of(context).textTheme.titleSmall,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Spreads its children over the full width and shrinks them where even that is not enough.
final class _FittedRow extends StatelessWidget {
  const _FittedRow({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, constraints) => FittedBox(
      fit: BoxFit.scaleDown,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: constraints.maxWidth),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: children),
      ),
    ),
  );
}

T _following<T>(List<T> values, T current) => values[(values.indexOf(current) + 1) % values.length];

final class _SeekBar extends ConsumerStatefulWidget {
  const _SeekBar();

  @override
  ConsumerState<_SeekBar> createState() => _SeekBarState();
}

final class _SeekBarState extends ConsumerState<_SeekBar> {
  /// While dragging, the thumb follows the finger instead of the player.
  double? _dragged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final duration = ref.watch(durationProvider);
    final speed = ref.watch(playbackProvider.select((state) => state.speed));
    final total = duration.inMilliseconds.toDouble();
    final value = (_dragged ?? ref.watch(positionProvider).inMilliseconds.toDouble()).clamp(0.0, total);
    final position = Duration(milliseconds: value.round());
    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(overlayShape: SliderComponentShape.noOverlay),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Slider(
              value: value,
              max: total,
              semanticFormatterCallback: (value) =>
                  '${l10n.position} ${formatDuration(Duration(milliseconds: value.round()))}',
              onChanged: total == 0 ? null : (value) => setState(() => _dragged = value),
              onChangeEnd: (value) {
                ref.read(playbackProvider.notifier).seek(Duration(milliseconds: value.round()));
                setState(() => _dragged = null);
              },
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(formatDuration(position)),
            Text(
              speed == 1
                  ? formatDuration(duration)
                  : l10n.remaining(formatDuration(remainingTime(position, duration, speed))),
            ),
          ],
        ),
      ],
    );
  }
}

Future<void> _chooseSpeed(BuildContext context, WidgetRef ref) async {
  final l10n = AppLocalizations.of(context);
  final speed = await _choose(context, l10n.speed, ref.read(playbackProvider).speed, {
    for (final speed in [0.5, 0.75, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]) speed: '$speed×',
  });
  if (speed != null) await ref.read(playbackProvider.notifier).setSpeed(speed);
}

Future<void> _chooseSleep(BuildContext context, WidgetRef ref) async {
  final l10n = AppLocalizations.of(context);
  final player = ref.read(playbackProvider.notifier);
  final state = ref.read(playbackProvider);
  // Minutes; 0 switches off, -1 waits for the end of the track.
  final choice = await _choose(
    context,
    l10n.sleepTimer,
    state.sleepAfterTrack
        ? -1
        : state.sleepAt == null
        ? 0
        : null,
    {
      0: l10n.sleepOff,
      -1: l10n.sleepEndOfTrack,
      for (final minutes in [5, 10, 15, 30, 45, 60, 90]) minutes: l10n.minutes(minutes),
    },
  );
  switch (choice) {
    case null:
      return;
    case 0:
      player.cancelSleep();
    case -1:
      player.sleepAfterTrack();
    default:
      player.sleepAfter(Duration(minutes: choice));
  }
}

Future<T?> _choose<T>(BuildContext context, String title, T? selected, Map<T, String> options) => showDialog<T>(
  context: context,
  builder: (context) => SimpleDialog(
    title: Text(title),
    children: [
      for (final MapEntry(:key, :value) in options.entries)
        ListTile(
          title: Text(value),
          selected: key == selected,
          trailing: key == selected ? const Icon(Icons.check) : null,
          onTap: () => Navigator.pop(context, key),
        ),
    ],
  ),
);
