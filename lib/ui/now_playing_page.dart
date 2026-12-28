import 'dart:async';

import 'package:aura_core/aura_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../l10n/app_localizations.dart';
import '../playback/playback_controller.dart';
import '../playback/player_engine.dart';
import '../playback/video.dart';
import '../providers.dart';
import 'artwork.dart';
import 'audio_info_sheet.dart';
import 'cassette.dart';
import 'cover_theme.dart';
import 'equalizer_page.dart';
import 'format.dart';
import 'lyrics_page.dart';
import 'marks_sheet.dart';
import 'media_tile.dart';
import 'queue_sheet.dart';
import 'sound_pictures.dart';
import 'swipe.dart';
import 'theme.dart';
import 'tracks_sheet.dart';

part 'video_view.dart';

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
    if (item != null && item.file.kind == MediaKind.video) return _VideoView(item, key: ValueKey(item.id));
    final (layout, mode) = ref.watch(currentSettingsProvider.select((s) => (s.playerLayout, s.uiMode)));
    final overCover = layout == PlayerLayout.artwork && item != null;
    // On a cover of any colour, only a background of their own keeps the buttons visible.
    final style = overCover
        ? IconButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.surface.withValues(alpha: 0.8))
        : null;
    return Scaffold(
      extendBodyBehindAppBar: overCover,
      appBar: AppBar(
        backgroundColor: overCover ? Colors.transparent : null,
        scrolledUnderElevation: overCover ? 0 : null,
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down),
          style: style,
          tooltip: l10n.close,
          onPressed: () => Navigator.pop(context),
        ),
        title: overCover ? null : Text(l10n.nowPlaying, style: Theme.of(context).textTheme.titleMedium),
        centerTitle: true,
        actions: [
          if (item != null) ...[
            if (layout != PlayerLayout.driving)
              IconButton(
                icon: const Icon(Icons.lyrics_outlined),
                style: style,
                tooltip: l10n.lyrics,
                onPressed: () => openLyrics(context),
              ),
            // Always there where it is the way back.
            if (mode != UiMode.simple || layout != PlayerLayout.classic)
              IconButton(
                icon: const Icon(Icons.style_outlined),
                style: style,
                tooltip: l10n.playerLayout,
                onPressed: () => _chooseLayout(context, ref),
              ),
            if (!item.isGuest && layout != PlayerLayout.driving)
              IconButton(
                icon: const Icon(Icons.more_horiz),
                style: style,
                tooltip: l10n.more,
                onPressed: () => showItemMenu(context, item),
              ),
          ],
        ],
      ),
      body: item == null
          ? const SizedBox.shrink()
          : switch (layout) {
              PlayerLayout.classic => _WithCover(item),
              PlayerLayout.artwork => _WithCover(item, large: true),
              PlayerLayout.compact => _Compact(item),
              PlayerLayout.waveform => _WithPicture(item, picture: WaveformBar(item), seekBar: false),
              PlayerLayout.audiophile => _WithPicture(
                item,
                picture: Column(children: [const _SignalPath(), const SizedBox(height: 16), Visualizer(item)]),
              ),
              PlayerLayout.retro => _WithPicture(item, picture: Cassette(item), cover: false),
              PlayerLayout.minimal => _Minimal(item),
              PlayerLayout.driving => _Driving(item),
            },
    );
  }
}

const _margin = EdgeInsets.fromLTRB(20, 8, 20, 8);

/// The cover with everything else below or, in landscape, beside it. A [large] one reaches the edges of the screen.
final class _WithCover extends StatelessWidget {
  const _WithCover(this.item, {this.large = false});

  final MediaItem item;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final surface = Theme.of(context).colorScheme.surface;
    final cover = large
        ? Stack(
            fit: StackFit.expand,
            children: [
              Artwork(item, radius: 0),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.center,
                    end: landscape ? AlignmentDirectional.centerEnd : Alignment.bottomCenter,
                    colors: [surface.withValues(alpha: 0), surface],
                  ),
                ),
              ),
            ],
          )
        : Center(child: AspectRatio(aspectRatio: 1, child: Artwork(item, radius: 20)));
    final swipeable = _SwipeableCover(item, child: cover);
    final controls = SingleChildScrollView(child: _Controls(item));
    final content = landscape
        ? Row(
            children: [
              Expanded(child: swipeable),
              const SizedBox(width: 24),
              Expanded(
                child: large
                    ? SafeArea(
                        left: false,
                        minimum: const EdgeInsets.only(right: 20),
                        child: Center(child: controls),
                      )
                    : Center(child: controls),
              ),
            ],
          )
        // With large text the cover gives way first, then the controls scroll.
        : LayoutBuilder(
            builder: (context, constraints) => Column(
              children: [
                Expanded(child: swipeable),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.8),
                  child: large ? SafeArea(top: false, minimum: _margin, child: controls) : controls,
                ),
              ],
            ),
          );
    return large
        ? content
        : SafeArea(
            child: Padding(padding: _margin, child: content),
          );
  }
}

/// Sideways to other songs, down to close the player.
final class _SwipeableCover extends ConsumerWidget {
  const _SwipeableCover(this.item, {required this.child});

  final MediaItem item;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.read(playbackProvider.notifier);
    // In a book, a careless swipe would lose the place.
    final skips = item.file.kind == MediaKind.music;
    return Swipeable(
      onLeft: skips ? player.next : null,
      onRight: skips ? player.previous : null,
      onDown: () => Navigator.maybePop(context),
      child: child,
    );
  }
}

/// Something of its own between the cover and the buttons.
final class _WithPicture extends StatelessWidget {
  const _WithPicture(this.item, {required this.picture, this.cover = true, this.seekBar = true});

  final MediaItem item;
  final Widget picture;
  final bool cover;
  final bool seekBar;

  @override
  Widget build(BuildContext context) {
    final controls = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Title(item),
        const SizedBox(height: 16),
        picture,
        const SizedBox(height: 8),
        const _ChapterName(),
        if (seekBar) const _SeekBar(),
        _Transport(item),
        const SizedBox(height: 8),
        _Extras(item),
      ],
    );
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth > constraints.maxHeight;
          final scrolling = SingleChildScrollView(padding: _margin, child: controls);
          final image = ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320, maxWidth: 320),
            child: _SwipeableCover(item, child: AspectRatio(aspectRatio: 1, child: Artwork(item, radius: 20))),
          );
          if (!cover) return Center(child: scrolling);
          return wide
              ? Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: _margin,
                        child: Center(child: image),
                      ),
                    ),
                    Expanded(child: Center(child: scrolling)),
                  ],
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Padding(padding: _margin, child: image),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.85),
                      child: scrolling,
                    ),
                  ],
                );
        },
      ),
    );
  }
}

/// What the file holds and what reaches the device, in one glance.
final class _SignalPath extends ConsumerWidget {
  const _SignalPath();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = ref.watch(audioPathProvider).value;
    final style = Theme.of(context).textTheme.titleMedium;
    String? khz(int? rate) => rate == null ? null : '${(rate / 1000).toStringAsFixed(rate % 1000 == 0 ? 0 : 1)} kHz';
    final source = [?path?.codec?.toUpperCase(), ?path?.sourceFormat, ?khz(path?.sourceRate)].join(' · ');
    final output = [?khz(path?.outputRate), ?path?.outputFormat].join(' · ');
    return Column(
      children: [
        Text(source.isEmpty ? '–' : source, style: style, textAlign: TextAlign.center),
        const ExcludeSemantics(child: Icon(Icons.arrow_downward, size: 20)),
        Text(output.isEmpty ? '–' : output, style: style, textAlign: TextAlign.center),
      ],
    );
  }
}

/// Everything small, so that what comes next has room.
final class _Compact extends ConsumerWidget {
  const _Compact(this.item);

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final queue = ref.watch(playbackProvider.select((state) => state.queue));
    final library = ref.watch(libraryProvider);
    final player = ref.read(playbackProvider.notifier);
    final first = queue.index + 1;
    return SafeArea(
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: _margin,
            sliver: SliverList.list(
              children: [
                Row(
                  children: [
                    Artwork(item, size: 72, radius: 12),
                    const SizedBox(width: 16),
                    Expanded(child: _Title(item)),
                  ],
                ),
                const SizedBox(height: 8),
                const _ChapterName(),
                const _SeekBar(),
                _Transport(item),
                _Extras(item),
                if (first < queue.entries.length) ...[
                  const SizedBox(height: 16),
                  Semantics(header: true, child: Text(l10n.upNext, style: Theme.of(context).textTheme.titleMedium)),
                ],
              ],
            ),
          ),
          SliverFixedExtentList.builder(
            itemExtent: tileExtent(context),
            itemCount: queue.entries.length - first,
            itemBuilder: (_, i) {
              final next = library[queue.entries[first + i].mediaId];
              return ListTile(
                leading: Artwork(next, size: 48),
                title: Text(next?.title ?? l10n.unknown, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: next == null
                    ? null
                    : Text(artistOf(next, l10n), maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => player.skipTo(first + i),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Only what is playing and what controls it.
final class _Minimal extends StatelessWidget {
  const _Minimal(this.item);

  final MediaItem item;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: SingleChildScrollView(
        padding: _margin,
        child: Column(
          children: [
            _LargeTitle(item, maxLines: 4),
            const SizedBox(height: 32),
            const _ChapterName(),
            const _SeekBar(),
            const SizedBox(height: 8),
            _Transport(item),
          ],
        ),
      ),
    ),
  );
}

/// Buttons that can be hit without looking, and nothing that can be hit by mistake.
final class _Driving extends ConsumerWidget {
  const _Driving(this.item);

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final playing = ref.watch(playbackProvider.select((state) => state.playing));
    final player = ref.read(playbackProvider.notifier);
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final spoken = item.file.kind != MediaKind.music;

    Widget button(IconData icon, String label, VoidCallback onPressed, {bool primary = false}) {
      final style = FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        padding: const EdgeInsets.all(12),
      );
      final child = SizedBox.expand(
        child: FittedBox(child: Icon(icon, semanticLabel: label)),
      );
      return primary
          ? FilledButton(style: style, onPressed: onPressed, child: child)
          : FilledButton.tonal(style: style, onPressed: onPressed, child: child);
    }

    final back = button(
      spoken ? Icons.replay : Icons.skip_previous,
      spoken ? l10n.back15 : l10n.previous,
      spoken ? () => player.seekBy(const Duration(seconds: -15)) : player.previousChapter,
    );
    final toggle = button(
      playing ? Icons.pause : Icons.play_arrow,
      playing ? l10n.pause : l10n.play,
      player.toggle,
      primary: true,
    );
    final forward = button(
      spoken ? Icons.forward_30 : Icons.skip_next,
      spoken ? l10n.forward30 : l10n.next,
      spoken ? () => player.seekBy(const Duration(seconds: 30)) : player.nextChapter,
    );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            _LargeTitle(item, maxLines: landscape ? 1 : 2),
            const SizedBox(height: 16),
            if (landscape)
              Expanded(
                child: Row(
                  spacing: 16,
                  children: [
                    Expanded(child: back),
                    Expanded(child: toggle),
                    Expanded(child: forward),
                  ],
                ),
              )
            else ...[
              Expanded(flex: 3, child: toggle),
              const SizedBox(height: 16),
              Expanded(
                flex: 2,
                child: Row(
                  spacing: 16,
                  children: [
                    Expanded(child: back),
                    Expanded(child: forward),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

final class _LargeTitle extends StatelessWidget {
  const _LargeTitle(this.item, {required this.maxLines});

  final MediaItem item;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        Text(
          item.title,
          style: text.headlineMedium,
          textAlign: TextAlign.center,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        Text(
          artistOf(item, AppLocalizations.of(context)),
          style: text.titleLarge,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

final class _Controls extends StatelessWidget {
  const _Controls(this.item);

  final MediaItem item;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      _Title(item),
      const SizedBox(height: 8),
      const _ChapterName(),
      const _SeekBar(),
      _Transport(item),
      const SizedBox(height: 8),
      _Extras(item),
    ],
  );
}

final class _Title extends ConsumerWidget {
  const _Title(this.item);

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final favorite = ref.watch(libraryProvider.select((library) => library.statsOf(item.id).favorite));
    return Row(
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
            color: favorite ? theme.colorScheme.primary : null,
            isSelected: favorite,
            tooltip: favorite ? l10n.removeFavorite : l10n.addFavorite,
            onPressed: () => ref.read(repositoryProvider).setFavorite(item.id, !favorite),
          ),
      ],
    );
  }
}

final class _Transport extends ConsumerWidget {
  const _Transport(this.item);

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(playbackProvider);
    final player = ref.read(playbackProvider.notifier);
    final spoken = item.file.kind != MediaKind.music;
    final activeColor = Theme.of(context).colorScheme.primary;
    return _FittedRow(
      children: [
        if (spoken)
          IconButton(icon: const Icon(Icons.skip_previous), tooltip: l10n.previous, onPressed: player.previousChapter)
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
    );
  }
}

final class _Extras extends ConsumerWidget {
  const _Extras(this.item, {this.more = const []});

  final MediaItem item;
  final List<Widget> more;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(playbackProvider);
    final mode = ref.watch(currentSettingsProvider.select((s) => s.uiMode));
    final spoken = item.file.kind != MediaKind.music;
    final activeColor = Theme.of(context).colorScheme.primary;
    // Goes on in a second row rather than shrinking the buttons.
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ...more,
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
              onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const EqualizerPage())),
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
        // Large text puts the times below each other.
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(formatDuration(position)),
              Text(
                speed == 1
                    ? formatDuration(duration)
                    : l10n.remaining(formatDuration(remainingTime(position, duration, speed))),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

Map<PlayerLayout, String> playerLayouts(AppLocalizations l10n) => {
  PlayerLayout.classic: l10n.layoutClassic,
  PlayerLayout.artwork: l10n.layoutArtwork,
  PlayerLayout.compact: l10n.layoutCompact,
  PlayerLayout.waveform: l10n.layoutWaveform,
  PlayerLayout.audiophile: l10n.layoutAudiophile,
  PlayerLayout.retro: l10n.layoutRetro,
  PlayerLayout.minimal: l10n.layoutMinimal,
  PlayerLayout.driving: l10n.layoutDriving,
};

Future<void> _chooseLayout(BuildContext context, WidgetRef ref) async {
  final l10n = AppLocalizations.of(context);
  final current = ref.read(currentSettingsProvider).playerLayout;
  final layout = await _choose(context, l10n.playerLayout, current, playerLayouts(l10n));
  if (layout != null) await ref.read(repositoryProvider).updateSettings((s) => s.copyWith(playerLayout: layout));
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
  // Minutes; 0 switches off, -1 waits for the end of the track, -2 for that of the chapter, -3 adds some time.
  const longer = Duration(minutes: 10);
  final remaining = state.sleepAt?.difference(ref.read(clockProvider)());
  final choice = await _choose(
    context,
    remaining == null ? l10n.sleepTimer : '${l10n.sleepTimer} · ${l10n.remaining(formatDuration(remaining))}',
    state.sleepAfterTrack
        ? -1
        : state.sleepAfterChapter
        ? -2
        : state.sleepAt == null
        ? 0
        : null,
    {
      0: l10n.sleepOff,
      if (remaining != null) -3: l10n.sleepExtend(longer.inMinutes),
      if (state.chapters.isNotEmpty) -2: l10n.sleepEndOfChapter,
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
    case -2:
      player.sleepAfterChapter();
    case -3:
      // The dialog may have been open for a while.
      final left = state.sleepAt!.difference(ref.read(clockProvider)());
      player.sleepAfter((left.isNegative ? Duration.zero : left) + longer);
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
