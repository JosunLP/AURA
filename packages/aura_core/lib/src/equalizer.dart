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

  /// Whether [q] matters; the slopes of all other types are fixed.
  bool get hasWidth => type == FilterType.peaking;

  double responseDb(double hz) => _sections.fold(0, (sum, section) => sum + section.responseDb(hz));

  List<_Section> get _sections => switch (type) {
    FilterType.peaking => [_Section(frequencyHz, q, gainDb)],
    FilterType.lowShelf => [_Section.lowShelf(_warped(frequencyHz), gainDb)],
    FilterType.highShelf => [_Section.flat(gainDb), _Section.lowShelf(_warped(frequencyHz), -gainDb)],
    // Two in a row, each of which contributes half of the usual 3 dB at the given frequency.
    FilterType.lowPass => [
      for (var i = 0; i < 2; i++) ...[
        _Section.flat(-_stopDb),
        _Section.lowShelf(_warped(frequencyHz) / _halfOf3Db * _amplitude(_stopDb), _stopDb),
      ],
    ],
    FilterType.highPass => [
      for (var i = 0; i < 2; i++) _Section.lowShelf(_warped(frequencyHz) * _halfOf3Db * _amplitude(-_stopDb), -_stopDb),
    ],
  };

  static const _stopDb = 60.0;
  static const _halfOf3Db = 0.6436;
}

/// The rate at which sound is processed; bands above half the rate of a file would be refused.
const _sampleRate = 48000;

double _warped(double hz) => tan(pi * hz / _sampleRate);
double _amplitude(double db) => pow(10, db / 40).toDouble();

/// One peaking filter after the RBJ Audio EQ Cookbook, as implemented by FFmpeg's `equalizer`.
///
/// The libraries for Android and iOS contain no other filter for sound, so everything is made of it: If it is extremely
/// wide, it changes the volume of all that can be heard, and if its middle lies far below that as well, its upper edge
/// is a shelf.
final class _Section {
  const _Section(this.hz, this.q, this.gainDb) : channel = null;

  const _Section.flat(this.gainDb, {this.channel}) : hz = _sampleRate / 4, q = 1e-7;

  /// Reaches half of [gainDb] at the frequency whose [_warped] value is given.
  _Section.lowShelf(double warped, this.gainDb) : hz = _inaudibleHz, q = _warped(_inaudibleHz) / warped, channel = null;

  static const _inaudibleHz = 0.01;

  final double hz;
  final double q;
  final double gainDb;

  /// FFmpeg's name of the only channel to change.
  final String? channel;

  double responseDb(double at) {
    final w0 = 2 * pi * hz / _sampleRate;
    final alpha = sin(w0) / (2 * q);
    final a = _amplitude(gainDb);
    final w = 2 * pi * at / _sampleRate;
    double power(double alpha) {
      final re = 1 + alpha - 2 * cos(w0) * cos(w) + (1 - alpha) * cos(2 * w);
      final im = -2 * cos(w0) * sin(w) + (1 - alpha) * sin(2 * w);
      return max(re * re + im * im, 1e-20);
    }

    return 10 * log(power(alpha * a) / power(alpha / a)) / ln10;
  }

  @override
  String toString() =>
      'equalizer=f=${hz.toStringAsFixed(3)}:t=q:w=${q.toStringAsPrecision(6)}:g=${gainDb.toStringAsFixed(3)}'
      '${channel == null ? '' : ':c=$channel'}';
}

/// What mpv has to do to the sound; empty to leave it untouched. [balance] goes from -1, only left, to 1, only right.
String soundFilters(EqSettings equalizer, {double balance = 0, bool mono = false}) {
  final sections = [
    if (equalizer.isActive) ...[
      // Attenuating first keeps every later stage below full scale.
      _Section.flat(equalizer.preampDb + equalizer.headroomDb),
      for (final band in equalizer.bands)
        if (!band.isNeutral) ...band._sections,
    ],
    if (balance != 0) _Section.flat(max(-120, 20 * log(1 - balance.abs()) / ln10), channel: balance > 0 ? 'FL' : 'FR'),
  ];
  return [
    if (mono) 'format=channels=mono',
    if (mono || balance != 0) 'format=channels=stereo',
    // The shelves need the precision of 64 bits.
    if (sections.isNotEmpty) 'format=format=doublep:srate=$_sampleRate,lavfi=[${sections.join(',')}]',
  ].join(',');
}

enum EqLayout {
  octave(1.41, [31.5, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]),
  thirdOctave(4.32, [
    20, 25, 31.5, 40, 50, 63, 80, 100, 125, 160, 200, 250, 315, 400, 500, 630, 800, //
    1000, 1250, 1600, 2000, 2500, 3150, 4000, 5000, 6300, 8000, 10000, 12500, 16000, 20000,
  ]),

  /// Frequency, width and type of every band are free.
  parametric(1, []);

  const EqLayout(this._q, this._frequencies);

  final double _q;
  final List<double> _frequencies;

  List<EqBand> get _flatBands => [for (final hz in _frequencies) EqBand(hz, q: _q)];
}

final class EqSettings {
  const EqSettings({this.enabled = false, this.bands = const [], this.preampDb = 0, this.layout = EqLayout.octave});

  factory EqSettings.fromJson(Map<String, Object?> json) => EqSettings(
    enabled: json['enabled']! as bool,
    bands: [for (final band in json['bands']! as List) EqBand.fromJson(band as Map<String, Object?>)],
    preampDb: (json['preamp']! as num).toDouble().clamp(minPreampDb, 0),
    layout: EqLayout.values.byName(json['layout'] as String? ?? EqLayout.octave.name),
  );

  static const minPreampDb = -12.0;
  static const maxParametricBands = 10;

  final bool enabled;
  final List<EqBand> bands;

  /// Additional attenuation; never positive.
  final double preampDb;
  final EqLayout layout;

  /// The same curve, as closely as [target] can draw it.
  EqSettings withLayout(EqLayout target) {
    if (target == EqLayout.parametric) {
      final used = bands.where((band) => !band.isNeutral).toList();
      // Too many bands are first redrawn with one per octave, which always fit.
      return used.length > maxParametricBands
          ? withLayout(EqLayout.octave).withLayout(target)
          : copyWith(layout: target, bands: used);
    }
    var result = copyWith(layout: target, bands: target._flatBands);
    // Neighbouring bands overlap, so their gains are found by repeatedly correcting the remaining difference.
    for (var i = 0; i < 12; i++) {
      result = result.copyWith(
        bands: [
          for (final band in result.bands)
            band.copyWith(
              gainDb: (band.gainDb + 0.7 * (responseDb(band.frequencyHz) - result.responseDb(band.frequencyHz))).clamp(
                -EqBand.maxGainDb,
                EqBand.maxGainDb,
              ),
            ),
        ],
      );
    }
    return result;
  }

  bool get isActive => enabled && (preampDb < 0 || bands.any((band) => !band.isNeutral));

  /// The preset these bands came from, or `null` if they were changed by hand.
  EqPreset? get preset {
    if (layout != EqLayout.octave) return null;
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

  EqSettings copyWith({bool? enabled, List<EqBand>? bands, double? preampDb, EqLayout? layout}) => EqSettings(
    enabled: enabled ?? this.enabled,
    bands: bands ?? this.bands,
    preampDb: preampDb ?? this.preampDb,
    layout: layout ?? this.layout,
  );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'bands': [for (final band in bands) band.toJson()],
    'preamp': preampDb,
    'layout': layout.name,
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

  List<EqBand> get bands => [
    for (final (i, band) in EqLayout.octave._flatBands.indexed) band.copyWith(gainDb: _gains[i]),
  ];
}
