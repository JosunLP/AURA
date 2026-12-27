import 'equalizer.dart';
import 'shuffle.dart';

enum AppTheme { system, light, dark, amoled }

enum AccentColor { violet, blue, green, orange, pink }

/// [system] follows the device, with English for languages AURA does not speak.
enum AppLanguage { system, en, de, sv }

enum UiMode { simple, standard, expert }

enum ReplayGainMode { off, track, album }

/// All preferences. Unknown or missing entries fall back to their default, so that data written by other
/// versions stays readable.
final class AppSettings {
  const AppSettings({
    this.language = AppLanguage.system,
    this.theme = AppTheme.system,
    this.accent = AccentColor.violet,
    this.coverColors = true,
    this.highContrast = false,
    this.uiMode = UiMode.standard,
    this.privateMode = false,
    this.equalizer = const EqSettings(),
    this.balance = 0,
    this.mono = false,
    this.replayGain = ReplayGainMode.off,
    this.shuffleWeights = const ShuffleWeights(),
    this.rewindAfterPause = true,
    this.crossfadeSeconds = 0,
  });

  factory AppSettings.fromJson(Map<String, Object?> json) {
    const defaults = AppSettings();
    T read<T, J>(String key, T fallback, T Function(J) convert) {
      try {
        return json[key] == null ? fallback : convert(json[key] as J);
      } on Object {
        return fallback;
      }
    }

    return AppSettings(
      language: read('language', defaults.language, AppLanguage.values.byName),
      theme: read('theme', defaults.theme, AppTheme.values.byName),
      accent: read('accent', defaults.accent, AccentColor.values.byName),
      coverColors: read('coverColors', defaults.coverColors, (bool value) => value),
      highContrast: read('highContrast', defaults.highContrast, (bool value) => value),
      uiMode: read('uiMode', defaults.uiMode, UiMode.values.byName),
      privateMode: read('privateMode', defaults.privateMode, (bool value) => value),
      equalizer: read('equalizer', defaults.equalizer, EqSettings.fromJson),
      balance: read('balance', defaults.balance, (num value) => value.toDouble().clamp(-1, 1)),
      mono: read('mono', defaults.mono, (bool value) => value),
      replayGain: read('replayGain', defaults.replayGain, ReplayGainMode.values.byName),
      shuffleWeights: read('shuffleWeights', defaults.shuffleWeights, ShuffleWeights.fromJson),
      rewindAfterPause: read('rewindAfterPause', defaults.rewindAfterPause, (bool value) => value),
      crossfadeSeconds: read('crossfadeSeconds', defaults.crossfadeSeconds, (int value) => value.clamp(0, 12)),
    );
  }

  final AppLanguage language;
  final AppTheme theme;
  final AccentColor accent;

  /// Whether the player takes on the colour of the cover.
  final bool coverColors;
  final bool highContrast;
  final UiMode uiMode;

  /// While on, nothing about listening is recorded.
  final bool privateMode;
  final EqSettings equalizer;

  /// From -1, only the left speaker, to 1, only the right one.
  final double balance;

  /// Both channels on both sides, for listening with one ear.
  final bool mono;
  final ReplayGainMode replayGain;
  final ShuffleWeights shuffleWeights;
  final bool rewindAfterPause;

  /// Overlap between songs; 0 for none.
  final int crossfadeSeconds;

  /// Everything done to the sound, as an FFmpeg filter graph; empty when it is left untouched.
  String get filterGraph =>
      [if (equalizer.isActive) equalizer.toFilterGraph(), if (mono || balance != 0) _channelFilter].join(',');

  String get _channelFilter {
    final left = balance > 0 ? 1 - balance : 1.0;
    final right = balance < 0 ? 1 + balance : 1.0;
    String mix(double gain, int channel) {
      if (!mono) return '${gain.toStringAsFixed(3)}*c$channel';
      final half = (gain / 2).toStringAsFixed(3);
      return '$half*c0+$half*c1';
    }

    return 'aformat=channel_layouts=stereo,pan=stereo|c0=${mix(left, 0)}|c1=${mix(right, 1)}';
  }

  AppSettings copyWith({
    AppLanguage? language,
    AppTheme? theme,
    AccentColor? accent,
    bool? coverColors,
    bool? highContrast,
    UiMode? uiMode,
    bool? privateMode,
    EqSettings? equalizer,
    double? balance,
    bool? mono,
    ReplayGainMode? replayGain,
    ShuffleWeights? shuffleWeights,
    bool? rewindAfterPause,
    int? crossfadeSeconds,
  }) => AppSettings(
    language: language ?? this.language,
    theme: theme ?? this.theme,
    accent: accent ?? this.accent,
    coverColors: coverColors ?? this.coverColors,
    highContrast: highContrast ?? this.highContrast,
    uiMode: uiMode ?? this.uiMode,
    privateMode: privateMode ?? this.privateMode,
    equalizer: equalizer ?? this.equalizer,
    balance: balance ?? this.balance,
    mono: mono ?? this.mono,
    replayGain: replayGain ?? this.replayGain,
    shuffleWeights: shuffleWeights ?? this.shuffleWeights,
    rewindAfterPause: rewindAfterPause ?? this.rewindAfterPause,
    crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
  );

  Map<String, Object?> toJson() => {
    'language': language.name,
    'theme': theme.name,
    'accent': accent.name,
    'coverColors': coverColors,
    'highContrast': highContrast,
    'uiMode': uiMode.name,
    'privateMode': privateMode,
    'equalizer': equalizer.toJson(),
    'balance': balance,
    'mono': mono,
    'replayGain': replayGain.name,
    'shuffleWeights': shuffleWeights.toJson(),
    'rewindAfterPause': rewindAfterPause,
    'crossfadeSeconds': crossfadeSeconds,
  };
}
