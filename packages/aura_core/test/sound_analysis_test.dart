import 'dart:math';
import 'dart:typed_data';

import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

/// Short decaying hits, [bpm] a minute, at the pitch of [hertz].
Int16List beat(double bpm, {double seconds = 30, double hertz = 200, double noise = 0.02}) {
  final random = Random(1);
  final period = 60 / bpm;
  return Int16List.fromList([
    for (var i = 0; i < seconds * analysisRate; i++)
      () {
        final since = i / analysisRate % period;
        final hit = exp(-since * 25) * sin(2 * pi * hertz * since);
        return ((hit * 0.8 + (random.nextDouble() - 0.5) * noise) * 32000).round();
      }(),
  ]);
}

void main() {
  test('finds the tempo of a steady beat', () {
    for (final bpm in [72.0, 90.0, 120.0, 128.0, 140.0, 174.0]) {
      final found = analyzeSound(beat(bpm)).bpm;
      // Half or double the tempo is as much a truth as the other.
      final folded = [found! / bpm, found * 2 / bpm, found / 2 / bpm].map((r) => (r - 1).abs()).reduce(min);
      expect(folded, lessThan(0.015), reason: '$bpm was taken for $found');
    }
    expect(analyzeSound(beat(120)).bpm, closeTo(120, 1));
    expect(analyzeSound(beat(128)).bpm, closeTo(128, 1));
  });

  test('claims no tempo where there is none', () {
    final random = Random(2);
    final noise = Int16List.fromList([
      for (var i = 0; i < 20 * analysisRate; i++) ((random.nextDouble() - 0.5) * 20000).round(),
    ]);
    expect(analyzeSound(noise).bpm, isNull);
    expect(analyzeSound(Int16List(20 * analysisRate)).bpm, isNull);
    expect(analyzeSound(Int16List(0)).waveform, everyElement(0));
  });

  test('the waveform and the bars follow the sound', () {
    final sine = Int16List.fromList([
      for (var i = 0; i < 10 * analysisRate; i++)
        ((i < 5 * analysisRate ? 0.1 : 1) * 30000 * sin(2 * pi * 440 * i / analysisRate)).round(),
    ]);
    final analysis = analyzeSound(sine);
    expect(analysis.waveform, hasLength(SoundAnalysis.waveformLength));
    expect(analysis.waveform[100], closeTo(25, 3));
    expect(analysis.waveform[300], closeTo(255, 3));
    final quiet = analysis.barsAt(const Duration(seconds: 2));
    final loud = analysis.barsAt(const Duration(seconds: 7));
    expect(loud.reduce(max), greaterThan(0.95));
    expect(quiet.reduce(max), lessThan(loud.reduce(max)));
    expect(loud.first, lessThan(0.5), reason: 'there is no bass');
    expect(analysis.barsAt(const Duration(minutes: 1)), everyElement(0));
  });

  test('what sounds alike is found first', () {
    final features = {
      1: analyzeSound(beat(120, hertz: 100)).features,
      2: analyzeSound(beat(122, hertz: 110)).features,
      3: analyzeSound(beat(90, hertz: 2000, noise: 0.3)).features,
      4: analyzeSound(beat(170, hertz: 3000)).features,
    };
    expect(similarTo(1, features).first, 2);
    expect(similarTo(1, features), hasLength(3));
    expect(similarTo(9, features), isEmpty);
  });
}
