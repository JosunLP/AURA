import 'dart:math';
import 'dart:typed_data';

/// The rate samples must have to be analysed. It holds everything that matters for rhythm and timbre.
const analysisRate = 11025;

const _window = 512;
const _hop = 256;
const _frameRate = analysisRate / _hop;

/// Frames of the analysis that make up one of [SoundAnalysis.spectrum].
const _framesPerColumn = 4;

/// What can be heard in a song, derived from nothing but its samples.
final class SoundAnalysis {
  const SoundAnalysis({required this.waveform, required this.spectrum, required this.bpm, required this.features});

  static const waveformLength = 400;
  static const bands = 12;

  /// Loudness from the beginning to the end, relative to the loudest part.
  final Uint8List waveform;

  /// Loudness of [bands] ranges of pitch, one group after the other, [columnsPerSecond] groups a second.
  final Uint8List spectrum;

  static const columnsPerSecond = _frameRate / _framesPerColumn;

  /// `null` if there is no steady beat.
  final double? bpm;

  /// Describes rhythm and timbre; see [similarTo].
  final Float32List features;

  /// Bars from 0 to 1 for what is heard at [position].
  List<double> barsAt(Duration position) {
    final column = (position.inMilliseconds / 1000 * columnsPerSecond).floor();
    final start = column * bands;
    if (column < 0 || start + bands > spectrum.length) return List.filled(bands, 0);
    return [for (var i = 0; i < bands; i++) spectrum[start + i] / 255];
  }
}

/// Takes mono [samples] at [analysisRate].
SoundAnalysis analyzeSound(Int16List samples) {
  final frames = samples.length < _window ? 0 : (samples.length - _window) ~/ _hop + 1;
  final fft = _Fft(_window);
  final edges = [
    for (var i = 0; i <= SoundAnalysis.bands; i++)
      // Equal steps in pitch, as the ear hears them, from 40 Hz to the highest frequency there is.
      (40 * pow(analysisRate / 2 / 40, i / SoundAnalysis.bands) / analysisRate * _window).toDouble(),
  ];
  final energies = List.generate(frames, (_) => Float32List(SoundAnalysis.bands), growable: false);
  final onsets = Float64List(frames);
  Float64List? before;
  for (var frame = 0; frame < frames; frame++) {
    final magnitudes = fft.magnitudes(samples, frame * _hop);
    final energy = energies[frame];
    for (var band = 0; band < SoundAnalysis.bands; band++) {
      // Low bands are narrower than a step of the transform, but each has at least one.
      final from = max(1, edges[band].floor());
      final to = max(from + 1, edges[band + 1].floor());
      var sum = 0.0;
      for (var i = from; i < to && i < magnitudes.length; i++) {
        sum += magnitudes[i] * magnitudes[i];
      }
      energy[band] = 10 * log(sum / (to - from) + 1e-9) / ln10;
    }
    if (before != null) {
      var rise = 0.0;
      for (var i = 1; i < magnitudes.length; i++) {
        rise += max(0, log(1 + 100 * magnitudes[i]) - log(1 + 100 * before[i]));
      }
      onsets[frame] = rise;
    }
    before = magnitudes;
  }
  final (bpm, regularity) = _tempo(onsets);
  return SoundAnalysis(
    waveform: _waveform(samples),
    spectrum: _spectrum(energies),
    bpm: bpm,
    features: _features(energies, onsets, bpm, regularity),
  );
}

Uint8List _waveform(Int16List samples) {
  const length = SoundAnalysis.waveformLength;
  final levels = Float64List(length);
  for (var i = 0; i < length; i++) {
    final start = samples.length * i ~/ length;
    final end = samples.length * (i + 1) ~/ length;
    var sum = 0.0;
    for (var j = start; j < end; j++) {
      sum += samples[j] * samples[j].toDouble();
    }
    levels[i] = end > start ? sqrt(sum / (end - start)) : 0;
  }
  final loudest = levels.fold(0.0, max);
  return Uint8List.fromList([for (final level in levels) loudest == 0 ? 0 : (level / loudest * 255).round()]);
}

Uint8List _spectrum(List<Float32List> energies) {
  final columns = energies.length ~/ _framesPerColumn;
  if (columns == 0) return Uint8List(0);
  final result = Uint8List(columns * SoundAnalysis.bands);
  // High pitches carry less energy; measured against its own loudest moment, every band has something to show.
  final loudest = Float64List(SoundAnalysis.bands)..fillRange(0, SoundAnalysis.bands, double.negativeInfinity);
  for (final energy in energies) {
    for (var band = 0; band < energy.length; band++) {
      loudest[band] = max(loudest[band], energy[band]);
    }
  }
  final top = loudest.reduce(max);
  for (var column = 0; column < columns; column++) {
    for (var band = 0; band < SoundAnalysis.bands; band++) {
      var peak = double.negativeInfinity;
      for (var i = 0; i < _framesPerColumn; i++) {
        peak = max(peak, energies[column * _framesPerColumn + i][band]);
      }
      // 45 dB from bottom to top. A band that is as good as silent all the time stays at the bottom.
      final reference = max(loudest[band], top - 40);
      result[column * SoundAnalysis.bands + band] = ((1 + (peak - reference) / 45).clamp(0, 1) * 255).round();
    }
  }
  return result;
}

/// The tempo after which the onsets repeat themselves best, and how well they do so from 0 to 1.
(double?, double) _tempo(Float64List onsets) {
  if (onsets.length < _frameRate * 8) return (null, 0);
  // Only what stands out from its surroundings counts, not the general bustle.
  const reach = 8;
  final salient = Float64List(onsets.length);
  var sum = 0.0;
  for (var i = 0; i < onsets.length + reach; i++) {
    if (i < onsets.length) sum += onsets[i];
    if (i > 2 * reach) sum -= onsets[i - 2 * reach - 1];
    final center = i - reach;
    if (center >= 0) salient[center] = max(0, onsets[center] - sum / (2 * reach + 1));
  }
  // Around zero, so that what is unrelated cancels itself out.
  final mean = salient.reduce((a, b) => a + b) / salient.length;
  for (var i = 0; i < salient.length; i++) {
    salient[i] -= mean;
  }
  double correlation(int lag) {
    var sum = 0.0;
    for (var i = lag; i < salient.length; i++) {
      sum += salient[i] * salient[i - lag];
    }
    return sum / (salient.length - lag);
  }

  final power = correlation(0);
  if (power == 0) return (null, 0);
  final shortest = (_frameRate * 60 / 210).floor();
  final longest = (_frameRate * 60 / 55).ceil();
  // Up to four beats, whose sum makes the lag precise and tells the beat from its fractions.
  final correlations = [for (var lag = 0; lag <= longest * 4 + 4; lag++) lag < shortest ? 0.0 : correlation(lag)];
  double at(double lag) {
    final whole = lag.floor();
    return correlations[whole] + (correlations[whole + 1] - correlations[whole]) * (lag - whole);
  }

  var best = 0.0;
  var bestScore = 0.0;
  var bestStrength = 0.0;
  for (var bpm = 60.0; bpm <= 200; bpm += 0.25) {
    final beat = _frameRate * 60 / bpm;
    final strength = (at(beat) + at(2 * beat) + at(3 * beat) + at(4 * beat)) / 4 / power;
    // Most music is felt between 80 and 160 beats a minute.
    final octaves = log(bpm / 118) / ln2;
    final score = strength * exp(-0.5 * octaves * octaves / 0.64);
    if (score > bestScore) (best, bestScore, bestStrength) = (bpm, score, strength);
  }
  return (bestStrength < 0.12 ? null : best, bestStrength.clamp(0, 1));
}

/// The mean of every band relative to the whole, how much each one varies, and three numbers about rhythm.
Float32List _features(List<Float32List> energies, Float64List onsets, double? bpm, double regularity) {
  const bands = SoundAnalysis.bands;
  final features = Float32List(2 * bands + 3);
  if (energies.isEmpty) return features;
  final means = Float64List(bands);
  for (final energy in energies) {
    for (var band = 0; band < bands; band++) {
      means[band] += energy[band] / energies.length;
    }
  }
  final level = means.reduce((a, b) => a + b) / bands;
  for (var band = 0; band < bands; band++) {
    var variance = 0.0;
    for (final energy in energies) {
      variance += pow(energy[band] - means[band], 2) / energies.length;
    }
    features[band] = means[band] - level;
    features[bands + band] = sqrt(variance);
  }
  features[2 * bands] = log((bpm ?? 118) / 118) / ln2;
  features[2 * bands + 1] = regularity;
  features[2 * bands + 2] = onsets.reduce((a, b) => a + b) / onsets.length;
  return features;
}

/// The entries of [features] that sound most like [id], best first, without [id] itself.
List<int> similarTo(int id, Map<int, Float32List> features, {int limit = 50}) {
  final wanted = features[id];
  if (wanted == null) return const [];
  final comparable = features.entries.where((entry) => entry.value.length == wanted.length).toList();
  // Every number counts as much as it tells songs of this library apart.
  final weights = Float64List(wanted.length);
  for (var i = 0; i < wanted.length; i++) {
    var mean = 0.0;
    for (final entry in comparable) {
      mean += entry.value[i] / comparable.length;
    }
    var variance = 0.0;
    for (final entry in comparable) {
      variance += pow(entry.value[i] - mean, 2) / comparable.length;
    }
    weights[i] = variance < 1e-9 ? 0 : 1 / variance;
  }
  final distances = <int, double>{
    for (final MapEntry(:key, :value) in comparable)
      if (key != id)
        key: [for (var i = 0; i < wanted.length; i++) weights[i] * pow(value[i] - wanted[i], 2)]
            .fold(0, (a, b) => a + b),
  };
  final ids = distances.keys.toList()..sort((a, b) => distances[a]!.compareTo(distances[b]!));
  return ids.take(limit).toList();
}

/// Fast Fourier transform of a fixed, even power of two.
final class _Fft {
  _Fft(this.size)
    : _real = Float64List(size),
      _imaginary = Float64List(size),
      _cos = Float64List.fromList([for (var i = 0; i < size ~/ 2; i++) cos(2 * pi * i / size)]),
      _sin = Float64List.fromList([for (var i = 0; i < size ~/ 2; i++) sin(2 * pi * i / size)]),
      _hann = Float64List.fromList([for (var i = 0; i < size; i++) 0.5 - 0.5 * cos(2 * pi * i / size)]);

  final int size;
  final Float64List _real, _imaginary, _cos, _sin, _hann;

  Float64List magnitudes(Int16List samples, int start) {
    for (var i = 0; i < size; i++) {
      _real[i] = samples[start + i] / 32768 * _hann[i];
      _imaginary[i] = 0;
    }
    for (var i = 1, j = 0; i < size; i++) {
      var bit = size >> 1;
      for (; j & bit != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final value = _real[i];
        _real[i] = _real[j];
        _real[j] = value;
      }
    }
    for (var length = 2; length <= size; length <<= 1) {
      final half = length >> 1;
      final step = size ~/ length;
      for (var block = 0; block < size; block += length) {
        for (var i = 0; i < half; i++) {
          final a = block + i;
          final b = a + half;
          final c = _cos[i * step];
          final s = _sin[i * step];
          final real = _real[b] * c + _imaginary[b] * s;
          final imaginary = _imaginary[b] * c - _real[b] * s;
          _real[b] = _real[a] - real;
          _imaginary[b] = _imaginary[a] - imaginary;
          _real[a] += real;
          _imaginary[a] += imaginary;
        }
      }
    }
    return Float64List.fromList([
      for (var i = 0; i < size ~/ 2; i++) sqrt(_real[i] * _real[i] + _imaginary[i] * _imaginary[i]) / size * 4,
    ]);
  }
}
