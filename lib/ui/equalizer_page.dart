import 'dart:math';

import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../playback/audio_output.dart';
import '../providers.dart';
import 'dialogs.dart';
import 'format.dart';

final class EqualizerPage extends ConsumerStatefulWidget {
  const EqualizerPage({super.key});

  @override
  ConsumerState<EqualizerPage> createState() => _EqualizerPageState();
}

final class _EqualizerPageState extends ConsumerState<EqualizerPage> {
  /// Settings being dragged; stored and applied on release, because changing filters is briefly audible.
  EqSettings? _draft;
  double? _draftBalance;

  EqSettings get _stored {
    final stored = ref.watch(soundProvider.select((s) => s.equalizer));
    return stored.bands.isEmpty && stored.layout == EqLayout.octave
        ? stored.copyWith(bands: EqPreset.flat.bands)
        : stored;
  }

  void _apply(EqSettings settings) {
    setState(() => _draft = null);
    updateSound(ref, (s) => s.copyWith(equalizer: settings));
  }

  Future<void> _setOwnSound(AudioOutput output, {required bool own}) async {
    final l10n = AppLocalizations.of(context);
    if (!own &&
        !await confirmDeletion(
          context,
          title: l10n.deleteQuestion(outputName(output, l10n)),
          text: l10n.ownSoundDeleted,
        )) {
      return;
    }
    await ref.read(repositoryProvider).updateSettings((s) => s.withOwnSound(output.id, own: own));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // What is being dragged was meant for the device that has just been replaced.
    ref.listen(
      outputProvider,
      (_, _) => setState(() {
        _draft = null;
        _draftBalance = null;
      }),
    );
    final output = ref.watch(outputProvider).value;
    final eq = _draft ?? _stored;
    final preset = eq.preset;
    final expert = ref.watch(currentSettingsProvider.select((s) => s.uiMode)) == UiMode.expert;
    final double balance = _draftBalance ?? ref.watch(soundProvider.select((s) => s.balance));
    EqSettings withBand(int index, EqBand changed) =>
        eq.copyWith(bands: [for (final (i, band) in eq.bands.indexed) i == index ? changed : band]);
    EqSettings withGain(int index, double gain) => withBand(index, eq.bands[index].copyWith(gainDb: gain));
    return Scaffold(
      appBar: AppBar(title: Text(l10n.equalizer)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (output != null)
            SwitchListTile(
              secondary: const Icon(Icons.headphones),
              title: Text(l10n.ownSound(outputName(output, l10n))),
              subtitle: Text(l10n.ownSoundHint),
              value: ref.watch(currentSettingsProvider.select((s) => s.deviceSounds.containsKey(output.id))),
              onChanged: (own) => _setOwnSound(output, own: own),
            ),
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
          // Whoever leaves the expert mode can still see and undo what was set there.
          if (expert || eq.layout != EqLayout.octave)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final (layout, name) in [
                    (EqLayout.octave, l10n.eqBands(10)),
                    (EqLayout.thirdOctave, l10n.eqBands(31)),
                    (EqLayout.parametric, l10n.eqParametric),
                  ])
                    ChoiceChip(
                      label: Text(name),
                      selected: layout == eq.layout,
                      onSelected: (_) {
                        if (layout != eq.layout) _apply(eq.withLayout(layout));
                      },
                    ),
                ],
              ),
            ),
          if (eq.layout == EqLayout.octave)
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
          if (eq.layout == EqLayout.parametric) ...[
            for (final (i, band) in eq.bands.indexed)
              _BandEditor(
                // Without the count, a band would inherit the state of a deleted one.
                key: ValueKey((eq.bands.length, i)),
                number: i + 1,
                band: band,
                onChanged: (band) => setState(() => _draft = withBand(i, band)),
                onChangeEnd: (band) => _apply(withBand(i, band)),
                onDelete: () => _apply(eq.copyWith(bands: [...eq.bands]..removeAt(i))),
              ),
            if (eq.bands.length < EqSettings.maxParametricBands)
              ListTile(
                leading: const Icon(Icons.add),
                title: Text(l10n.eqAddBand),
                onTap: () => _apply(eq.copyWith(bands: [...eq.bands, const EqBand(1000, q: 1)])),
              ),
          ] else
            for (final (i, band) in eq.bands.indexed)
              _GainSlider(
                label: formatFrequency(band.frequencyHz),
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
          _LabelledSlider(
            label: l10n.balance,
            value: balance,
            min: -1,
            max: 1,
            divisions: 20,
            format: (value) => switch ((value * 100).round()) {
              0 => l10n.balanceCentre,
              final percent when percent < 0 => l10n.balanceLeft(-percent),
              final percent => l10n.balanceRight(percent),
            },
            onChanged: (value) => setState(() => _draftBalance = value),
            onChangeEnd: (value) {
              setState(() => _draftBalance = null);
              updateSound(ref, (s) => s.copyWith(balance: value));
            },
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
  Widget build(BuildContext context) => _LabelledSlider(
    label: label,
    value: value,
    min: min,
    max: max,
    divisions: ((max - min) * 2).round(),
    format: (value) => '${value.toStringAsFixed(1)} dB',
    onChanged: onChanged,
    onChangeEnd: onChangeEnd,
  );
}

final class _LabelledSlider extends StatelessWidget {
  const _LabelledSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.format,
    required this.onChanged,
    required this.onChangeEnd,
    this.divisions,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String Function(double) format;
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
              divisions: divisions,
              semanticFormatterCallback: format,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
          Expanded(
            flex: 2,
            child: ExcludeSemantics(child: Text(format(value), textAlign: TextAlign.end)),
          ),
        ],
      ),
    ),
  );
}

final class _BandEditor extends StatelessWidget {
  const _BandEditor({
    super.key,
    required this.number,
    required this.band,
    required this.onChanged,
    required this.onChangeEnd,
    required this.onDelete,
  });

  final int number;
  final EqBand band;
  final ValueChanged<EqBand> onChanged;
  final ValueChanged<EqBand> onChangeEnd;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final hasGain = band.type != FilterType.lowPass && band.type != FilterType.highPass;

    // Both are perceived in ratios, so the sliders are logarithmic.
    Widget logarithmic(
      String label,
      double value,
      (double, double) range,
      String Function(double) format,
      EqBand Function(double) change,
    ) => _LabelledSlider(
      label: label,
      value: log(value),
      min: log(range.$1),
      max: log(range.$2),
      format: (value) => format(exp(value)),
      onChanged: (value) => onChanged(change(exp(value))),
      onChangeEnd: (value) => onChangeEnd(change(exp(value))),
    );

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 4),
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<FilterType>(
                      key: ValueKey(band.type),
                      initialValue: band.type,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: l10n.eqBand(number)),
                      items: [
                        for (final type in FilterType.values)
                          DropdownMenuItem(value: type, child: Text(_typeName(type, l10n))),
                      ],
                      onChanged: (type) => onChangeEnd(band.copyWith(type: type)),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: l10n.eqRemoveBand(number),
                    onPressed: onDelete,
                  ),
                ],
              ),
            ),
            logarithmic(
              l10n.eqFrequency,
              band.frequencyHz,
              (EqBand.minFrequencyHz, EqBand.maxFrequencyHz),
              formatFrequency,
              (value) =>
                  band.copyWith(frequencyHz: value.clamp(EqBand.minFrequencyHz, EqBand.maxFrequencyHz).roundToDouble()),
            ),
            if (hasGain)
              _GainSlider(
                label: l10n.eqGain,
                value: band.gainDb,
                min: -EqBand.maxGainDb,
                max: EqBand.maxGainDb,
                onChanged: (gain) => onChanged(band.copyWith(gainDb: gain)),
                onChangeEnd: (gain) => onChangeEnd(band.copyWith(gainDb: gain)),
              ),
            if (band.hasWidth)
              logarithmic(
                l10n.eqQ,
                band.q,
                (EqBand.minQ, EqBand.maxQ),
                (value) => value.toStringAsFixed(2),
                (value) => band.copyWith(q: value.clamp(EqBand.minQ, EqBand.maxQ)),
              ),
          ],
        ),
      ),
    );
  }

  static String _typeName(FilterType type, AppLocalizations l10n) => switch (type) {
    FilterType.peaking => l10n.eqTypePeaking,
    FilterType.lowShelf => l10n.eqTypeLowShelf,
    FilterType.highShelf => l10n.eqTypeHighShelf,
    FilterType.lowPass => l10n.eqTypeLowPass,
    FilterType.highPass => l10n.eqTypeHighPass,
  };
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
