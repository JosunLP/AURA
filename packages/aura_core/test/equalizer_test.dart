import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

void main() {
  test('neutral or disabled settings process nothing', () {
    expect(EqSettings(enabled: true, bands: EqPreset.flat.bands).toFilterGraph(), isEmpty);
    expect(EqSettings(bands: EqPreset.rock.bands).toFilterGraph(), isEmpty);
  });

  test('filters have their nominal response', () {
    double at(double hz, FilterType type, double q) => EqBand(1000, gainDb: 6, q: q, type: type).responseDb(hz);
    expect(at(1000, FilterType.peaking, 1), closeTo(6, 0.01));
    expect(at(30, FilterType.lowShelf, 0.7), closeTo(6, 0.1));
    expect(at(18000, FilterType.lowShelf, 0.7), closeTo(0, 0.1));
    expect(at(18000, FilterType.highShelf, 0.7), closeTo(6, 0.1));
    expect(at(1000, FilterType.lowPass, 0.7071), closeTo(-3, 0.05));
    expect(at(100, FilterType.highPass, 0.7071), closeTo(-40, 0.5));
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
    expect(const AppSettings().filterGraph, isEmpty);
    expect(const AppSettings(balance: -0.5).filterGraph, endsWith('pan=stereo|c0=1.000*c0|c1=0.500*c1'));
    expect(
      const AppSettings(balance: 1, mono: true).filterGraph,
      endsWith('pan=stereo|c0=0.000*c0+0.000*c1|c1=0.500*c0+0.500*c1'),
    );
    expect(AppSettings.fromJson({'balance': 7}).balance, 1);
  });

  test('imported values are clamped', () {
    final band = EqBand.fromJson({'hz': 1e9, 'gain': 500, 'q': 0, 'type': 'peaking'});
    expect((band.frequencyHz, band.gainDb, band.q), (20000, 12, 0.1));
  });
}
