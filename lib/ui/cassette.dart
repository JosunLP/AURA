import 'dart:math';

import 'package:aura_core/aura_core.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../playback/playback_controller.dart';
import '../providers.dart';

/// A tape that winds from one reel to the other while the song plays. Decorative.
final class Cassette extends ConsumerStatefulWidget {
  const Cassette(this.item, {super.key});

  final MediaItem item;

  @override
  ConsumerState<Cassette> createState() => _CassetteState();
}

final class _CassetteState extends ConsumerState<Cassette> with SingleTickerProviderStateMixin {
  final _turn = ValueNotifier(0.0);
  late final Ticker _ticker = createTicker(_advance);
  Duration _last = Duration.zero;

  void _advance(Duration elapsed) {
    _turn.value += (elapsed - _last).inMicroseconds / 1e6 * 1.6;
    _last = elapsed;
  }

  void _follow({required bool moving}) {
    if (moving == _ticker.isActive) return;
    _last = Duration.zero;
    moving ? _ticker.start() : _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playing = ref.watch(playbackProvider.select((state) => state.playing));
    final wanted = ref.watch(currentSettingsProvider.select((s) => s.visualizer));
    _follow(moving: playing && wanted && !MediaQuery.disableAnimationsOf(context));
    final total = ref.watch(durationProvider).inMilliseconds;
    // Coarse steps: the tape moves too slowly for more.
    final part = ref.watch(
      positionProvider.select((p) => total == 0 ? 0.0 : (p.inMilliseconds * 200 ~/ total / 200).clamp(0.0, 1.0)),
    );
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: AspectRatio(
          aspectRatio: 1.6,
          child: CustomPaint(
            painter: _CassettePainter(
              _turn,
              part,
              body: colors.surfaceContainerHighest,
              label: colors.primary,
              lines: colors.onSurface,
              tape: const Color(0xFF4A3728),
            ),
          ),
        ),
      ),
    );
  }
}

final class _CassettePainter extends CustomPainter {
  _CassettePainter(
    this.turn,
    this.part, {
    required this.body,
    required this.label,
    required this.lines,
    required this.tape,
  }) : super(repaint: turn);

  final ValueNotifier<double> turn;
  final double part;
  final Color body, label, lines, tape;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / 100;
    RRect box(double left, double top, double width, double height, double radius) => RRect.fromRectAndRadius(
      Rect.fromLTWH(left * unit, top * unit, width * unit, height * unit),
      Radius.circular(radius * unit),
    );
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = unit * 0.6
      ..color = lines.withValues(alpha: 0.5);
    canvas
      ..drawRRect(box(0.5, 0.5, 99, 61.5, 4), Paint()..color = body)
      ..drawRRect(box(0.5, 0.5, 99, 61.5, 4), outline)
      ..drawRRect(box(8, 6, 84, 40, 3), Paint()..color = label)
      ..drawRRect(box(20, 16, 60, 22, 11), Paint()..color = body);
    for (final x in [5.0, 95.0]) {
      for (final y in [5.0, 57.5]) {
        canvas.drawCircle(Offset(x, y) * unit, unit * 1.2, outline);
      }
    }
    // The tape always has the same area, however it is spread over the reels.
    double radius(double share) => sqrt(16 + share * 60);
    for (final (x, share) in [(33.0, 1 - part), (67.0, part)]) {
      final center = Offset(x, 27) * unit;
      canvas
        ..drawCircle(center, (radius(share) + 1.5) * unit, Paint()..color = tape)
        ..drawCircle(center, 4.2 * unit, Paint()..color = Colors.white)
        ..drawCircle(center, 4.2 * unit, outline);
      for (var i = 0; i < 6; i++) {
        final angle = -turn.value + i * pi / 3;
        final direction = Offset(cos(angle), sin(angle));
        canvas.drawLine(
          center + direction * (2.2 * unit),
          center + direction * (3.8 * unit),
          Paint()
            ..color = Colors.black87
            ..strokeWidth = unit,
        );
      }
    }
    final foot = Path()
      ..moveTo(20 * unit, 62 * unit)
      ..lineTo(24 * unit, 50 * unit)
      ..lineTo(76 * unit, 50 * unit)
      ..lineTo(80 * unit, 62 * unit);
    canvas.drawPath(foot, outline);
  }

  @override
  bool shouldRepaint(_CassettePainter old) => old.part != part || old.body != body || old.label != label;
}
