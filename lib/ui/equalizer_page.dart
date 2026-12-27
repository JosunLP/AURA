import 'dart:math';

import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../providers.dart';
import 'format.dart';

final class EqualizerPage extends ConsumerStatefulWidget {
  const EqualizerPage({super.key});

  @override
  ConsumerState<EqualizerPage> createState() => _EqualizerPageState();
}

final class _EqualizerPageState extends ConsumerState<EqualizerPage> {
  /// Settings being dragged; stored and applied on release, because changing filters is briefly audible.
  EqSettings? _draft;

  EqSettings get _stored {
    final stored = ref.watch(currentSettingsProvider.select((s) => s.equalizer));
    return stored.bands.isEmpty ? stored.copyWith(bands: EqPreset.flat.bands) : stored;
  }

  void _apply(EqSettings settings) {
    setState(() => _draft = null);
    ref.read(repositoryProvider).updateSettings((s) => s.copyWith(equalizer: settings));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final eq = _draft ?? _stored;
    final preset = eq.preset;
    EqSettings withGain(int index, double gain) =>
        eq.copyWith(bands: [for (final (i, band) in eq.bands.indexed) i == index ? band.copyWith(gainDb: gain) : band]);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.equalizer)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          SwitchListTile(
            title: Text(l10n.eqEnabled),
            value: eq.enabled,
            onChanged: (enabled) => _apply(eq.copyWith(enabled: enabled)),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: ExcludeSemantics(
              child: SizedBox(
                height: 120,
                child: CustomPaint(painter: _ResponseCurve(eq, Theme.of(context).colorScheme), size: Size.infinite),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              children: [
                for (final option in EqPreset.values)
                  ChoiceChip(
                    label: Text(presetName(option, l10n)),
                    selected: option == preset,
                    onSelected: (_) => _apply(eq.copyWith(enabled: true, bands: option.bands)),
                  ),
                if (preset == null) ChoiceChip(label: Text(l10n.custom), selected: true, onSelected: (_) {}),
              ],
            ),
          ),
          const SizedBox(height: 16),
          for (final (i, band) in eq.bands.indexed)
            _GainSlider(
              label: band.frequencyHz >= 1000
                  ? '${(band.frequencyHz / 1000).round()} kHz'
                  : '${band.frequencyHz.toStringAsFixed(band.frequencyHz < 100 && band.frequencyHz % 1 != 0 ? 1 : 0)} Hz',
              value: band.gainDb,
              min: -EqBand.maxGainDb,
              max: EqBand.maxGainDb,
              onChanged: (gain) => setState(() => _draft = withGain(i, gain)),
              onChangeEnd: (gain) => _apply(withGain(i, gain)),
            ),
          const Divider(),
          _GainSlider(
            label: l10n.preamp,
            value: eq.preampDb,
            min: EqSettings.minPreampDb,
            max: 0,
            onChanged: (gain) => setState(() => _draft = eq.copyWith(preampDb: gain)),
            onChangeEnd: (gain) => _apply(eq.copyWith(preampDb: gain)),
          ),
        ],
      ),
    );
  }
}

final class _GainSlider extends StatelessWidget {
  const _GainSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: MergeSemantics(
      child: Row(
        children: [
          Expanded(flex: 2, child: Text(label)),
          Expanded(
            flex: 6,
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: ((max - min) * 2).round(),
              semanticFormatterCallback: (value) => '${value.toStringAsFixed(1)} dB',
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
          Expanded(
            flex: 2,
            child: ExcludeSemantics(child: Text('${value.toStringAsFixed(1)} dB', textAlign: TextAlign.end)),
          ),
        ],
      ),
    ),
  );
}

final class _ResponseCurve extends CustomPainter {
  const _ResponseCurve(this.settings, this.colors);

  static const _rangeDb = 15.0;

  final EqSettings settings;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2;
    canvas.drawLine(Offset(0, middle), Offset(size.width, middle), Paint()..color = colors.outlineVariant);
    final path = Path();
    for (var x = 0.0; x <= size.width; x += 3) {
      final hz = 20 * pow(1000, x / size.width).toDouble();
      final db = settings.responseDb(hz).clamp(-_rangeDb, _rangeDb);
      final y = middle - db / _rangeDb * middle;
      x == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = settings.enabled ? colors.primary : colors.outline,
    );
  }

  @override
  bool shouldRepaint(_ResponseCurve old) => old.settings != settings || old.colors != colors;
}
