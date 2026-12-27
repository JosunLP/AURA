import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:aura/library/cue_tracks.dart';
import 'package:aura/library/sound_decoder.dart';
import 'package:aura/playback/mpv_engine.dart';
import 'package:aura_core/aura_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// Measures what the sound settings do to the sound. It matters where this runs: the libraries for Android and iOS
/// contain far fewer filters than those of a computer.
Future<void> checkSoundSettings() async {
  final dir = Directory.systemTemp.createTempSync('aura_sound');
  try {
    /// Loudness in dB on the left and on the right of a tone of 440 Hz after everything was done to it.
    Future<(double, double)> play(
      SoundSettings settings, {
      int rate = 48000,
      int channels = 2,
      bool rightOnly = false,
    }) {
      final source = File('${dir.path}/tone.wav')
        ..writeAsBytesSync(_tone(rate: rate, channels: channels, rightOnly: rightOnly));
      return _record(source, settings.filters);
    }

    SoundSettings bands(List<EqBand> bands) => SoundSettings(equalizer: EqSettings(enabled: true, bands: bands));

    final (left, right) = await play(const SoundSettings());
    expect(left, closeTo(-12 - 3.01, 0.1), reason: 'the measurement itself');
    expect(right, closeTo(left, 0.01));

    final all = {
      for (final preset in EqPreset.values) preset.name: bands(preset.bands),
      for (final type in FilterType.values)
        for (final hz in [100.0, 440.0, 2000.0]) '${type.name} $hz': bands([EqBand(hz, gainDb: 6, q: 0.7, type: type)]),
    };
    for (final MapEntry(key: name, value: settings) in all.entries) {
      final eq = settings.equalizer;
      final expected = left + (eq.isActive ? eq.responseDb(440) + eq.headroomDb : 0);
      final (l, r) = await play(settings);
      expect(l, closeTo(expected, 0.25), reason: name);
      expect(r, closeTo(expected, 0.25), reason: name);
    }

    // Boosting only the 16 kHz band lowers everything else by the headroom, so a refused band would show.
    final treble = bands([const EqBand(440, gainDb: 6), const EqBand(16000, gainDb: 12)]);
    final (flat, _) = await play(const SoundSettings(), rate: 22050, channels: 1);
    final (boosted, _) = await play(treble, rate: 22050, channels: 1);
    expect(boosted - flat, closeTo(treble.equalizer.responseDb(440) + treble.equalizer.headroomDb, 0.3));

    for (final channels in [1, 2]) {
      final (l, r) = await play(const SoundSettings(balance: -0.5), channels: channels);
      expect(l - r, closeTo(6.02, 0.1), reason: '$channels channels');
    }
    final (silent, loud) = await play(const SoundSettings(balance: 1));
    expect(silent, lessThan(-100));
    expect(loud, closeTo(left, 0.1));

    // In stereo, one side is silent; in mono, both get half of the other.
    expect((await play(const SoundSettings(), rightOnly: true)).$1, lessThan(-100));
    final (monoLeft, monoRight) = await play(const SoundSettings(mono: true), rightOnly: true);
    expect(monoLeft, closeTo(monoRight, 0.01));
    expect(monoLeft, closeTo(left - 6.02, 0.2));
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// Tracks of a cue sheet are passages of one file. Played one after the other, they have to sound like the whole.
Future<void> checkPassages() async {
  final dir = Directory.systemTemp.createTempSync('aura_passages');
  try {
    final source = File('${dir.path}/ä,b;%.wav')..writeAsBytesSync(_tone(rate: 48000, channels: 2, rightOnly: false));
    String passage(int start, int length) => passageUri(
      source.path,
      ScannedFile(path: '${source.path}#01', uri: '', title: '', startMs: start, durationMs: length),
    );
    final output = File('${dir.path}/out');
    const samples = 48000; // half a second on two channels
    final whole = await _play([source.path], output, bytes: samples * 4);
    final parts = await _play([passage(0, 200), passage(200, 300)], output, bytes: (samples - 4) * 4);
    expect(whole, hasLength(samples));
    expect(parts.length, closeTo(samples, 4));
    // Rounding may move what follows the seam by a sample.
    final fits = [
      for (final shift in [-2, 0, 2])
        Iterable<int>.generate(
          whole.length - 12000,
          (i) => i + 4000,
        ).every((i) => (parts[i] - whole[i + (i < 19190 ? 0 : shift)]).abs() < (i < 19190 || i > 19210 ? 0.001 : 0.1)),
    ];
    expect(fits, contains(true));
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// A quarter of full scale.
Uint8List _tone({required int rate, required int channels, required bool rightOnly, double seconds = 0.5}) {
  final frames = (rate * seconds).round();
  final size = frames * channels * 2;
  final data = ByteData(44 + size);
  void text(int at, String value) => data.buffer.asUint8List().setAll(at, value.codeUnits);
  text(0, 'RIFF');
  data.setUint32(4, 36 + size, Endian.little);
  text(8, 'WAVEfmt ');
  data
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, channels, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * channels * 2, Endian.little)
    ..setUint16(32, channels * 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, size, Endian.little);
  for (var i = 0; i < frames; i++) {
    final sample = (sin(2 * pi * 440 * i / rate) * 32767 * pow(10, -12 / 20)).round();
    for (var c = 0; c < channels; c++) {
      data.setInt16(44 + (i * channels + c) * 2, rightOnly && c == 0 ? 0 : sample, Endian.little);
    }
  }
  return data.buffer.asUint8List();
}

/// Listening without a sound, which shows waveform and tempo.
Future<void> checkAnalysis() async {
  final dir = Directory.systemTemp.createTempSync('aura_analysis');
  try {
    const rate = 44100;
    final clicks = _tone(rate: rate, channels: 2, rightOnly: false, seconds: 20);
    final data = ByteData.sublistView(clicks);
    // Leaves a tenth of every half second: 120 beats a minute.
    for (var i = 0; i < (clicks.length - 44) ~/ 4; i++) {
      if (i % (rate ~/ 2) > rate ~/ 10) data.setUint32(44 + i * 4, 0);
    }
    final source = File('${dir.path}/clicks.wav')..writeAsBytesSync(clicks);
    final samples = File('${dir.path}/samples');
    await decode(source.path, samples);
    final bytes = samples.readAsBytesSync();
    expect(bytes.length / 2 / analysisRate, closeTo(20, 0.3), reason: 'the last buffer may be missing');
    expect(analyzeSound(bytes.buffer.asInt16List(0, bytes.length ~/ 2)).bpm, closeTo(120, 1));
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// mpv may still be writing the last of a recording when it has already reported the end.
Future<void> waitForSize(File recording, int bytes) async {
  for (var i = 0; i < 200 && recording.lengthSync() < bytes; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

/// What mpv would send to the speaker. It has to be at least [bytes] long.
Future<Float32List> _play(List<String> uris, File output, {String filters = '', int bytes = 0}) async {
  final engine = MpvEngine(
    options: {'ao': 'pcm', 'ao-pcm-file': output.path, 'ao-pcm-waveheader': 'no', 'audio-format': 'float'},
  );
  try {
    await engine.setFilters(filters);
    final completed = engine.completed.first;
    await engine.load(uris.first, next: uris.elementAtOrNull(1));
    await completed.timeout(const Duration(seconds: 10));
  } finally {
    await engine.dispose();
  }
  await waitForSize(output, bytes);
  final samples = output.readAsBytesSync().buffer.asFloat32List();
  output.deleteSync();
  return samples;
}

/// Measures the middle.
Future<(double, double)> _record(File source, String filters) async {
  final samples = await _play([source.path], File('${source.path}.out'), filters: filters);
  // A mono file stays one, unless something is done to it; reading pairs gives the same level on both sides then.
  final from = samples.length ~/ 10 * 4 ~/ 2 * 2;
  final to = samples.length ~/ 10 * 8 ~/ 2 * 2;
  double level(int channel) {
    var sum = 0.0;
    for (var i = from + channel; i < to; i += 2) {
      sum += samples[i] * samples[i];
    }
    return 10 * log(max(sum / ((to - from) / 2), 1e-20)) / ln10;
  }

  return (level(0), level(1));
}
