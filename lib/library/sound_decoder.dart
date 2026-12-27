import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:aura_core/aura_core.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../playback/mpv_engine.dart';

/// Longer files are left alone: an audiobook would take minutes and much space, and has no beat anyway.
const longestAnalysis = Duration(minutes: 20);

/// Listens to the whole file at [uri] as fast as the device can, without a sound. `null` if it is unplayable.
Future<SoundAnalysis?> listenTo(String uri) async {
  final folder = await (await getTemporaryDirectory()).createTemp('analysis');
  try {
    final samples = File(p.join(folder.path, 'samples'));
    await decode(uri, samples);
    if (!await samples.exists()) return null;
    return await _analyze(samples.path);
  } finally {
    await folder.delete(recursive: true);
  }
}

/// Writes the samples [analyzeSound] wants to have to [target].
Future<void> decode(String uri, File target) async {
  final engine = MpvEngine(
    options: {
      'ao': 'pcm',
      'ao-pcm-file': target.path,
      'ao-pcm-waveheader': 'no',
      'audio-format': 's16',
      'audio-samplerate': '$analysisRate',
      'audio-channels': 'mono',
    },
  );
  try {
    final completed = engine.completed.first;
    await engine.load(uri);
    await completed.timeout(const Duration(minutes: 3));
  } finally {
    // Closes the file, too.
    await engine.dispose();
  }
}

// A top-level function, so that nothing else is sent to the isolate.
Future<SoundAnalysis> _analyze(String path) => Isolate.run(() {
  final bytes = File(path).readAsBytesSync();
  return analyzeSound(bytes.buffer.asInt16List(0, bytes.length ~/ 2));
});

/// The shape of [waveform] in fewer or more [bars].
List<double> resampled(Uint8List waveform, int bars) => [
  for (var i = 0; i < bars; i++)
    () {
      final from = waveform.length * i ~/ bars;
      final to = (waveform.length * (i + 1) / bars).ceil();
      return waveform.sublist(from, to).reduce((a, b) => a > b ? a : b) / 255;
    }(),
];
