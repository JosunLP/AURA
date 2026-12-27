import 'dart:typed_data';

import 'package:aura/library/analysis.dart';
import 'package:aura/providers.dart';
import 'package:aura_core/aura_core.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

SoundAnalysis sound(double seed) => SoundAnalysis(
  waveform: Uint8List.fromList(List.filled(SoundAnalysis.waveformLength, 100)),
  spectrum: Uint8List(SoundAnalysis.bands * 100),
  bpm: 100 + seed,
  features: Float32List.fromList([seed, 1, -seed]),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('the library is analysed once, on demand only, and leaves out what is spoken', () async {
    final files = [testFile('A'), testFile('B'), testFile('C'), testFile('Buch', kind: MediaKind.audiobook)];
    final app = TestApp(files);
    addTearDown(app.container.dispose);
    app.analyses.addAll({'A': sound(0), 'B': sound(10), 'C': sound(1)});
    await app.repository.applyScan(files);
    app.container
      ..listen(songsProvider, (_, _) {})
      ..listen(libraryProvider, (_, _) {})
      ..listen(soundFactsProvider, (_, _) {});
    await app.container.read(itemsProvider.future);
    await app.container.read(statsProvider.future);
    expect(app.listened, isEmpty);

    final analyzer = app.container.read(libraryAnalyzerProvider.notifier);
    await analyzer.start();
    expect(app.listened, ['A', 'B', 'C']);
    await analyzer.start();
    expect(app.listened, hasLength(3), reason: 'nothing has changed');

    await Future<void>.delayed(const Duration(milliseconds: 50));
    final a = app.container.read(songsProvider).first;
    expect(app.container.read(soundFactsProvider).value![a.id]!.bpm, 100);
    expect(app.container.read(similarProvider(a.id)).map((item) => item.title), ['C', 'B']);
    expect(await app.repository.loadWaveform(a), hasLength(SoundAnalysis.waveformLength));
  });
}
