import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:aura/playback/mpv_engine.dart';
import 'package:aura_core/aura_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// Measures what the sound settings do to the sound. It matters where this runs: the libraries for Android and iOS
/// contain far fewer filters than those of a computer.
Future<void> checkSoundSettings() async {
  final dir = Directory.systemTemp.createTempSync('aura_sound');
  try {
    /// Loudness in dB on the left and on the right of a tone of 440 Hz after everything was done to it.
    Future<(double, double)> play(AppSettings settings, {int rate = 48000, int channels = 2, bool rightOnly = false}) {
      final source = File('${dir.path}/tone.wav')
        ..writeAsBytesSync(_tone(rate: rate, channels: channels, rightOnly: rightOnly));
      return _record(source, settings.filters);
    }

    AppSettings bands(List<EqBand> bands) => AppSettings(equalizer: EqSettings(enabled: true, bands: bands));

    final (left, right) = await play(const AppSettings());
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
    final (flat, _) = await play(const AppSettings(), rate: 22050, channels: 1);
    final (boosted, _) = await play(treble, rate: 22050, channels: 1);
    expect(boosted - flat, closeTo(treble.equalizer.responseDb(440) + treble.equalizer.headroomDb, 0.3));

    for (final channels in [1, 2]) {
      final (l, r) = await play(const AppSettings(balance: -0.5), channels: channels);
      expect(l - r, closeTo(6.02, 0.1), reason: '$channels channels');
    }
    final (silent, loud) = await play(const AppSettings(balance: 1));
    expect(silent, lessThan(-100));
    expect(loud, closeTo(left, 0.1));

    // In stereo, one side is silent; in mono, both get half of the other.
    expect((await play(const AppSettings(), rightOnly: true)).$1, lessThan(-100));
    final (monoLeft, monoRight) = await play(const AppSettings(mono: true), rightOnly: true);
    expect(monoLeft, closeTo(monoRight, 0.01));
    expect(monoLeft, closeTo(left - 6.02, 0.2));
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// Half a second at a quarter of full scale.
Uint8List _tone({required int rate, required int channels, required bool rightOnly}) {
  final frames = rate ~/ 2;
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

/// mpv writes what it would send to the speaker into a file, whose middle is measured.
Future<(double, double)> _record(File source, String filters) async {
  final output = File('${source.path}.out');
  // ignore: avoid_print
  void report(String step) => print('$step: $filters');
  report('open');
  final engine = MpvEngine(
    options: {'ao': 'pcm', 'ao-pcm-file': output.path, 'ao-pcm-waveheader': 'no', 'audio-format': 'float'},
  );
  try {
    await engine.setFilters(filters);
    report('load');
    final completed = engine.completed.first;
    await engine.load(source.path);
    report('wait');
    await completed.timeout(const Duration(seconds: 10));
  } finally {
    report('close');
    await engine.dispose();
  }
  final samples = output.readAsBytesSync().buffer.asFloat32List();
  output.deleteSync();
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
