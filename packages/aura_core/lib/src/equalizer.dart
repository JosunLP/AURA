import 'dart:math';

enum FilterType { peaking, lowShelf, highShelf, lowPass, highPass }

final class EqBand {
  const EqBand(this.frequencyHz, {this.gainDb = 0, this.q = 1.41, this.type = FilterType.peaking});

  factory EqBand.fromJson(Map<String, Object?> json) => EqBand(
    (json['hz']! as num).toDouble().clamp(minFrequencyHz, maxFrequencyHz),
    gainDb: (json['gain']! as num).toDouble().clamp(-maxGainDb, maxGainDb),
    q: (json['q']! as num).toDouble().clamp(minQ, maxQ),
    type: FilterType.values.byName(json['type']! as String),
  );

  static const minFrequencyHz = 20.0;
  static const maxFrequencyHz = 20000.0;
  static const maxGainDb = 12.0;
  static const minQ = 0.1;
  static const maxQ = 10.0;

  final double frequencyHz;
  final double gainDb;
  final double q;
  final FilterType type;

  /// A band that would not change the signal is not computed at all.
  bool get isNeutral => type != FilterType.lowPass && type != FilterType.highPass && gainDb.abs() < 0.05;

  EqBand copyWith({double? frequencyHz, double? gainDb, double? q, FilterType? type}) =>
      EqBand(frequencyHz ?? this.frequencyHz, gainDb: gainDb ?? this.gainDb, q: q ?? this.q, type: type ?? this.type);

  Map<String, Object?> toJson() => {'hz': frequencyHz, 'gain': gainDb, 'q': q, 'type': type.name};

  /// Gain at [hz], after the RBJ Audio EQ Cookbook, whose filters FFmpeg implements.
  double responseDb(double hz, {double sampleRate = 48000}) {
    final w0 = 2 * pi * frequencyHz / sampleRate;
    final cosW = cos(w0);
    final alpha = sin(w0) / (2 * q);
    final a = pow(10, gainDb / 40).toDouble();
    final s = 2 * sqrt(a) * alpha;
    final (b0, b1, b2, a0, a1, a2) = switch (type) {
      FilterType.peaking => (1 + alpha * a, -2 * cosW, 1 - alpha * a, 1 + alpha / a, -2 * cosW, 1 - alpha / a),
      FilterType.lowShelf => (
        a * (a + 1 - (a - 1) * cosW + s),
        2 * a * (a - 1 - (a + 1) * cosW),
        a * (a + 1 - (a - 1) * cosW - s),
        a + 1 + (a - 1) * cosW + s,
        -2 * (a - 1 + (a + 1) * cosW),
        a + 1 + (a - 1) * cosW - s,
      ),
      FilterType.highShelf => (
        a * (a + 1 + (a - 1) * cosW + s),
        -2 * a * (a - 1 + (a + 1) * cosW),
        a * (a + 1 + (a - 1) * cosW - s),
        a + 1 - (a - 1) * cosW + s,
        2 * (a - 1 - (a + 1) * cosW),
        a + 1 - (a - 1) * cosW - s,
      ),
      FilterType.lowPass => ((1 - cosW) / 2, 1 - cosW, (1 - cosW) / 2, 1 + alpha, -2 * cosW, 1 - alpha),
      FilterType.highPass => ((1 + cosW) / 2, -(1 + cosW), (1 + cosW) / 2, 1 + alpha, -2 * cosW, 1 - alpha),
    };
    final w = 2 * pi * hz / sampleRate;
    double power(double c0, double c1, double c2) {
      final re = c0 + c1 * cos(w) + c2 * cos(2 * w);
      final im = c1 * sin(w) + c2 * sin(2 * w);
      return max(re * re + im * im, 1e-20);
    }

    return 10 * log(power(b0, b1, b2) / power(a0, a1, a2)) / ln10;
  }

  String get _filter {
    final width = 'f=${_number(frequencyHz)}:t=q:w=${_number(q)}';
    return switch (type) {
      FilterType.peaking => 'equalizer=$width:g=${_number(gainDb)}',
      FilterType.lowShelf => 'bass=$width:g=${_number(gainDb)}',
      FilterType.highShelf => 'treble=$width:g=${_number(gainDb)}',
      FilterType.lowPass => 'lowpass=$width',
      FilterType.highPass => 'highpass=$width',
    };
  }
}

String _number(double value) => value.toStringAsFixed(3);

final class EqSettings {
  const EqSettings({this.enabled = false, this.bands = const [], this.preampDb = 0});

  factory EqSettings.fromJson(Map<String, Object?> json) => EqSettings(
    enabled: json['enabled']! as bool,
    bands: [for (final band in json['bands']! as List) EqBand.fromJson(band as Map<String, Object?>)],
    preampDb: (json['preamp']! as num).toDouble().clamp(minPreampDb, 0),
  );

  static const minPreampDb = -12.0;

  final bool enabled;
  final List<EqBand> bands;

  /// Additional attenuation; never positive.
  final double preampDb;

  bool get isActive => enabled && (preampDb < 0 || bands.any((band) => !band.isNeutral));

  /// The preset these bands came from, or `null` if they were changed by hand.
  EqPreset? get preset {
    for (final preset in EqPreset.values) {
      final other = preset.bands;
      if (other.length != bands.length) continue;
      if (Iterable<int>.generate(other.length).every((i) => '${other[i].toJson()}' == '${bands[i].toJson()}')) {
        return preset;
      }
    }
    return null;
  }

  double responseDb(double hz) => bands.fold(0, (sum, band) => band.isNeutral ? sum : sum + band.responseDb(hz));

  /// Attenuation compensating the bands' combined boost, so that boosting cannot clip. 0 or negative.
  double get headroomDb {
    var peak = 0.0;
    for (var hz = 20.0; hz < 20000; hz *= 1.03) {
      peak = max(peak, responseDb(hz));
    }
    return -peak;
  }

  /// FFmpeg filter graph, or an empty string when no processing is needed at all.
  String toFilterGraph() {
    if (!isActive) return '';
    // Attenuating first keeps every later stage below full scale.
    return [
      'volume=${_number(preampDb + headroomDb)}dB:precision=float',
      for (final band in bands)
        if (!band.isNeutral) band._filter,
    ].join(',');
  }

  EqSettings copyWith({bool? enabled, List<EqBand>? bands, double? preampDb}) =>
      EqSettings(enabled: enabled ?? this.enabled, bands: bands ?? this.bands, preampDb: preampDb ?? this.preampDb);

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'bands': [for (final band in bands) band.toJson()],
    'preamp': preampDb,
  };
}

enum EqPreset {
  flat([0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
  bassBoost([6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
  rock([4, 3, 2, 0, -1, -1, 0, 2, 3, 4]),
  pop([-1, 0, 1, 2, 3, 3, 2, 1, 0, -1]),
  electronic([5, 4, 2, 0, -1, 0, 1, 2, 4, 5]),
  classical([3, 2, 1, 0, 0, 0, 0, 1, 2, 3]),
  jazz([3, 2, 1, 1, -1, -1, 0, 1, 2, 3]),
  acoustic([3, 2, 1, 1, 1, 1, 2, 2, 2, 1]),
  hipHop([5, 4, 2, 2, -1, -1, 1, 0, 1, 2]),
  vocal([-3, -2, -1, 1, 3, 4, 3, 2, 0, -1]),
  speech([-6, -4, -1, 1, 2, 3, 4, 3, 0, -2]),
  night([-6, -4, -2, 0, 1, 1, 1, 0, -1, -2]);

  const EqPreset(this._gains);

  final List<double> _gains;

  /// ISO octave centres.
  static const frequencies = [31.5, 63.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0];

  List<EqBand> get bands => [for (final (i, hz) in frequencies.indexed) EqBand(hz, gainDb: _gains[i])];
}
