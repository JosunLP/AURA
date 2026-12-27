import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../library/analysis.dart';
import '../library/sound_decoder.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'format.dart';

/// Shows the whole song and lets it be entered anywhere. A plain line until the song has been listened to.
final class WaveformBar extends ConsumerStatefulWidget {
  const WaveformBar(this.item, {super.key});

  final MediaItem item;

  @override
  ConsumerState<WaveformBar> createState() => _WaveformBarState();
}

final class _WaveformBarState extends ConsumerState<WaveformBar> {
  double? _dragged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final waveform = ref.watch(waveformProvider(widget.item)).value;
    final duration = ref.watch(durationProvider);
    final total = duration.inMilliseconds;
    final heard = total == 0 ? 0.0 : (ref.watch(positionProvider).inMilliseconds / total).clamp(0.0, 1.0);
    final shown = _dragged ?? heard;
    void seek(double part) =>
        ref.read(playbackProvider.notifier).seek(Duration(milliseconds: (part.clamp(0, 1) * total).round()));
    void step(int direction) => seek(heard + direction * 0.05);
    String at(double part) => formatDuration(duration * part.clamp(0, 1).toDouble());

    return Column(
      children: [
        Semantics(
          slider: true,
          label: l10n.position,
          value: at(shown),
          increasedValue: at(shown + 0.05),
          decreasedValue: at(shown - 0.05),
          onIncrease: () => step(1),
          onDecrease: () => step(-1),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Music runs from left to right in every language.
              double part(Offset position) => (position.dx / constraints.maxWidth).clamp(0, 1);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapUp: total == 0 ? null : (details) => seek(part(details.localPosition)),
                onHorizontalDragUpdate: total == 0
                    ? null
                    : (details) => setState(() => _dragged = part(details.localPosition)),
                onHorizontalDragCancel: () => setState(() => _dragged = null),
                onHorizontalDragEnd: (_) {
                  if (_dragged case final target?) seek(target);
                  setState(() => _dragged = null);
                },
                child: CustomPaint(
                  size: Size(constraints.maxWidth, 96),
                  painter: _WaveformPainter(
                    waveform == null ? null : resampled(waveform, (constraints.maxWidth / 5).floor().clamp(1, 400)),
                    shown,
                    played: colors.primary,
                    ahead: colors.onSurface.withValues(alpha: 0.3),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [Text(at(shown)), Text(formatDuration(duration))],
          ),
        ),
      ],
    );
  }
}

final class _WaveformPainter extends CustomPainter {
  const _WaveformPainter(this.bars, this.part, {required this.played, required this.ahead});

  final List<double>? bars;
  final double part;
  final Color played;
  final Color ahead;

  @override
  void paint(Canvas canvas, Size size) {
    final bars = this.bars ?? List.filled((size.width / 5).floor().clamp(1, 400), 0.0);
    final step = size.width / bars.length;
    final paint = Paint()
      ..strokeWidth = step * 0.6
      ..strokeCap = StrokeCap.round;
    final reach = size.height - paint.strokeWidth;
    for (final (i, bar) in bars.indexed) {
      final x = (i + 0.5) * step;
      final half = (bar * reach / 2).clamp(1.0, reach / 2);
      paint.color = x / size.width <= part ? played : ahead;
      canvas.drawLine(Offset(x, size.height / 2 - half), Offset(x, size.height / 2 + half), paint);
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.part != part || old.bars?.length != bars?.length || old.bars == null || old.played != played;
}

/// Bars that move with the music: low pitches on the left, high ones on the right. They come from the song itself,
/// so that the microphone is not needed. Decorative.
final class Visualizer extends ConsumerWidget {
  const Visualizer(this.item, {super.key, this.height = 96});

  final MediaItem item;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(currentSettingsProvider.select((s) => s.visualizer)) || MediaQuery.disableAnimationsOf(context)) {
      return const SizedBox.shrink();
    }
    final analysis = ref.watch(soundAnalysisProvider(item)).value;
    final playing = ref.watch(playbackProvider.select((state) => state.playing));
    final bars = analysis != null && playing
        ? analysis.barsAt(ref.watch(positionProvider))
        : List.filled(SoundAnalysis.bands, 0.0);
    final color = Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: Row(
          textDirection: TextDirection.ltr,
          spacing: 6,
          children: [
            for (final bar in bars)
              Expanded(
                child: AnimatedFractionallySizedBox(
                  duration: const Duration(milliseconds: 140),
                  heightFactor: bar.clamp(0.04, 1),
                  alignment: Alignment.bottomCenter,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
