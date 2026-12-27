import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

void main() {
  test('neutral or disabled settings process nothing', () {
    expect(soundFilters(EqSettings(enabled: true, bands: EqPreset.flat.bands)), isEmpty);
    expect(soundFilters(EqSettings(bands: EqPreset.rock.bands)), isEmpty);
  });

  test('filters have their nominal response', () {
    double at(double hz, FilterType type) => EqBand(1000, gainDb: 6, q: 1, type: type).responseDb(hz);
    expect(at(1000, FilterType.peaking), closeTo(6, 0.01));
    expect(
      [
        for (final hz in [20.0, 1000.0, 20000.0]) at(hz, FilterType.lowShelf),
      ],
      [
        closeTo(6, 0.1), closeTo(3, 0.01), closeTo(0, 0.1), //
      ],
    );
    expect(
      [
        for (final hz in [20.0, 1000.0, 20000.0]) at(hz, FilterType.highShelf),
      ],
      [
        closeTo(0, 0.1), closeTo(3, 0.01), closeTo(6, 0.1), //
      ],
    );
    expect(
      [
        for (final hz in [20.0, 1000.0]) at(hz, FilterType.lowPass),
      ],
      [closeTo(0, 0.1), closeTo(-3, 0.05)],
    );
    expect(at(10000, FilterType.lowPass), lessThan(-30));
    expect(
      [
        for (final hz in [20000.0, 1000.0]) at(hz, FilterType.highPass),
      ],
      [closeTo(0, 0.1), closeTo(-3, 0.05)],
    );
    expect(at(100, FilterType.highPass), closeTo(-32, 1));
    // The extremes, where the way they are made up could show.
    double extreme(double cutoff, FilterType type, double hz) => EqBand(cutoff, type: type).responseDb(hz);
    expect(extreme(20, FilterType.highPass, 20), closeTo(-3, 0.05));
    expect(extreme(20, FilterType.highPass, 1000), closeTo(0, 0.05));
    expect(extreme(20000, FilterType.lowPass, 20), closeTo(0, 0.05));
  });

  test('only what the libraries for Android and iOS contain is used', () {
    final everything = soundFilters(
      EqSettings(
        enabled: true,
        preampDb: -3,
        bands: [for (final type in FilterType.values) EqBand(500, gainDb: 6, type: type)],
      ),
      balance: 0.5,
      mono: true,
    );
    final [_, graph, _] = everything.split(RegExp(r'lavfi=\[|\]'));
    expect({for (final filter in graph.split(',')) filter.split('=').first}, {'equalizer'});
    final others = everything.split('lavfi=').first.split(',').where((filter) => filter.isNotEmpty);
    expect({for (final filter in others) filter.split('=').first}, {'format'});
  });

  test('headroom covers the boost of every preset', () {
    for (final preset in EqPreset.values) {
      final eq = EqSettings(enabled: true, bands: preset.bands);
      for (var hz = 20.0; hz < 20000; hz += 97) {
        expect(eq.responseDb(hz) + eq.headroomDb, lessThan(0.05), reason: '$preset at $hz Hz');
      }
      expect(eq.preset, preset);
    }
  });

  test('changing the layout keeps the curve', () {
    for (final preset in EqPreset.values) {
      final original = EqSettings(enabled: true, bands: preset.bands);
      final fine = original.withLayout(EqLayout.thirdOctave);
      expect(fine.bands, hasLength(31));
      final free = original.withLayout(EqLayout.parametric);
      final back = fine.withLayout(EqLayout.octave);
      for (final band in original.bands) {
        final hz = band.frequencyHz;
        expect(fine.responseDb(hz), closeTo(original.responseDb(hz), 0.5), reason: '$preset, 31 bands, $hz Hz');
        expect(free.responseDb(hz), closeTo(original.responseDb(hz), 0.01), reason: '$preset, parametric, $hz Hz');
        expect(back.responseDb(hz), closeTo(original.responseDb(hz), 0.5), reason: '$preset, back again, $hz Hz');
      }
      final many = fine.withLayout(EqLayout.parametric);
      expect(many.bands.length, lessThanOrEqualTo(EqSettings.maxParametricBands));
      for (final band in original.bands) {
        final hz = band.frequencyHz;
        expect(many.responseDb(hz), closeTo(original.responseDb(hz), 0.5), reason: '$preset, 31 to parametric, $hz Hz');
      }
    }
    final stored = EqSettings.fromJson(const EqSettings(layout: EqLayout.parametric).toJson());
    expect(stored.layout, EqLayout.parametric);
    expect(stored.bands, isEmpty);
  });

  test('settings from before there were layouts stay valid', () {
    final json = EqSettings(bands: EqPreset.rock.bands).toJson()..remove('layout');
    expect(EqSettings.fromJson(json).preset, EqPreset.rock);
  });

  test('balance and mono work without the equalizer', () {
    expect(const SoundSettings().filters, isEmpty);
    expect(const SoundSettings(balance: -0.5).filters, endsWith(':g=-6.021:c=FR]'));
    expect(const SoundSettings(balance: 1).filters, endsWith(':g=-120.000:c=FL]'));
    expect(const SoundSettings(mono: true).filters, 'format=channels=mono,format=channels=stereo');
    expect(AppSettings.fromJson({'balance': 7}).balance, 1);
  });

  test('imported values are clamped', () {
    final band = EqBand.fromJson({'hz': 1e9, 'gain': 500, 'q': 0, 'type': 'peaking'});
    expect((band.frequencyHz, band.gainDb, band.q), (20000, 12, 0.1));
  });
}
