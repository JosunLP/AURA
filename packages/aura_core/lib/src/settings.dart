import 'equalizer.dart';
import 'shuffle.dart';

enum AppTheme { system, light, dark, amoled }

enum UiMode { simple, standard, expert }

enum ReplayGainMode { off, track, album }

/// All preferences. Unknown or missing entries fall back to their default, so that data written by other
/// versions stays readable.
final class AppSettings {
  const AppSettings({
    this.theme = AppTheme.system,
    this.uiMode = UiMode.standard,
    this.privateMode = false,
    this.equalizer = const EqSettings(),
    this.replayGain = ReplayGainMode.off,
    this.shuffleWeights = const ShuffleWeights(),
    this.rewindAfterPause = true,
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
      theme: read('theme', defaults.theme, AppTheme.values.byName),
      uiMode: read('uiMode', defaults.uiMode, UiMode.values.byName),
      privateMode: read('privateMode', defaults.privateMode, (bool value) => value),
      equalizer: read('equalizer', defaults.equalizer, EqSettings.fromJson),
      replayGain: read('replayGain', defaults.replayGain, ReplayGainMode.values.byName),
      shuffleWeights: read('shuffleWeights', defaults.shuffleWeights, ShuffleWeights.fromJson),
      rewindAfterPause: read('rewindAfterPause', defaults.rewindAfterPause, (bool value) => value),
    );
  }

  final AppTheme theme;
  final UiMode uiMode;

  /// While on, nothing about listening is recorded.
  final bool privateMode;
  final EqSettings equalizer;
  final ReplayGainMode replayGain;
  final ShuffleWeights shuffleWeights;
  final bool rewindAfterPause;

  AppSettings copyWith({
    AppTheme? theme,
    UiMode? uiMode,
    bool? privateMode,
    EqSettings? equalizer,
    ReplayGainMode? replayGain,
    ShuffleWeights? shuffleWeights,
    bool? rewindAfterPause,
  }) => AppSettings(
    theme: theme ?? this.theme,
    uiMode: uiMode ?? this.uiMode,
    privateMode: privateMode ?? this.privateMode,
    equalizer: equalizer ?? this.equalizer,
    replayGain: replayGain ?? this.replayGain,
    shuffleWeights: shuffleWeights ?? this.shuffleWeights,
    rewindAfterPause: rewindAfterPause ?? this.rewindAfterPause,
  );

  Map<String, Object?> toJson() => {
    'theme': theme.name,
    'uiMode': uiMode.name,
    'privateMode': privateMode,
    'equalizer': equalizer.toJson(),
    'replayGain': replayGain.name,
    'shuffleWeights': shuffleWeights.toJson(),
    'rewindAfterPause': rewindAfterPause,
  };
}
