import 'equalizer.dart';
import 'grouping.dart';
import 'shuffle.dart';

enum AppTheme { system, light, dark, amoled }

/// [custom] stands for [AppSettings.accentHue].
enum AccentColor { violet, blue, green, orange, pink, custom }

/// [system] follows the device, with English for languages AURA does not speak.
enum AppLanguage { system, en, de, sv }

enum UiMode { simple, standard, expert }

/// How the player looks. [driving] has nothing but large buttons.
enum PlayerLayout { classic, artwork, compact, waveform, audiophile, retro, minimal, driving }

enum ReplayGainMode { off, track, album }

/// What is done to the sound, for all devices or for a certain one.
final class SoundSettings {
  const SoundSettings({this.equalizer = const EqSettings(), this.balance = 0, this.mono = false});

  factory SoundSettings.fromJson(Map<String, Object?> json) => SoundSettings(
    equalizer: EqSettings.fromJson(json['equalizer']! as Map<String, Object?>),
    balance: _balance(json['balance']! as num),
    mono: json['mono']! as bool,
  );

  final EqSettings equalizer;

  /// From -1, only the left speaker, to 1, only the right one.
  final double balance;

  /// Both channels on both sides, for listening with one ear.
  final bool mono;

  /// Everything done to the sound, as filters for mpv; empty when it is left untouched.
  String get filters => soundFilters(equalizer, balance: balance, mono: mono);

  SoundSettings copyWith({EqSettings? equalizer, double? balance, bool? mono}) =>
      SoundSettings(equalizer: equalizer ?? this.equalizer, balance: balance ?? this.balance, mono: mono ?? this.mono);

  Map<String, Object?> toJson() => {'equalizer': equalizer.toJson(), 'balance': balance, 'mono': mono};
}

double _balance(num value) => value.toDouble().clamp(-1, 1);

/// All preferences. Unknown or missing entries fall back to their default, so that data written by other
/// versions stays readable.
final class AppSettings {
  const AppSettings({
    this.language = AppLanguage.system,
    this.theme = AppTheme.system,
    this.accent = AccentColor.violet,
    this.accentHue = 180,
    this.coverColors = true,
    this.playerLayout = PlayerLayout.classic,
    this.visualizer = true,
    this.appLock = false,
    this.appLockMinutes = 1,
    this.videoGestures = true,
    this.highContrast = false,
    this.uiMode = UiMode.standard,
    this.privateMode = false,
    this.equalizer = const EqSettings(),
    this.balance = 0,
    this.mono = false,
    this.deviceSounds = const {},
    this.replayGain = ReplayGainMode.off,
    this.shuffleWeights = const ShuffleWeights(),
    this.rewindAfterPause = true,
    this.spokenSpeed = 1,
    this.crossfadeSeconds = 0,
    this.songSort = SongSort.title,
    this.albumSort = AlbumSort.name,
    this.albumGrid = true,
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
      accentHue: read('accentHue', defaults.accentHue, (int value) => value.clamp(0, 360)),
      coverColors: read('coverColors', defaults.coverColors, (bool value) => value),
      playerLayout: read('playerLayout', defaults.playerLayout, PlayerLayout.values.byName),
      visualizer: read('visualizer', defaults.visualizer, (bool value) => value),
      appLock: read('appLock', defaults.appLock, (bool value) => value),
      appLockMinutes: read('appLockMinutes', defaults.appLockMinutes, (int value) => value.clamp(0, 60)),
      videoGestures: read('videoGestures', defaults.videoGestures, (bool value) => value),
      highContrast: read('highContrast', defaults.highContrast, (bool value) => value),
      uiMode: read('uiMode', defaults.uiMode, UiMode.values.byName),
      privateMode: read('privateMode', defaults.privateMode, (bool value) => value),
      equalizer: read('equalizer', defaults.equalizer, EqSettings.fromJson),
      balance: read('balance', defaults.balance, _balance),
      mono: read('mono', defaults.mono, (bool value) => value),
      deviceSounds: read(
        'deviceSounds',
        defaults.deviceSounds,
        (Map<String, Object?> sounds) => {
          for (final MapEntry(:key, :value) in sounds.entries)
            key: SoundSettings.fromJson(value! as Map<String, Object?>),
        },
      ),
      replayGain: read('replayGain', defaults.replayGain, ReplayGainMode.values.byName),
      shuffleWeights: read('shuffleWeights', defaults.shuffleWeights, ShuffleWeights.fromJson),
      rewindAfterPause: read('rewindAfterPause', defaults.rewindAfterPause, (bool value) => value),
      spokenSpeed: read('spokenSpeed', defaults.spokenSpeed, (num value) => value.toDouble().clamp(0.25, 4)),
      crossfadeSeconds: read('crossfadeSeconds', defaults.crossfadeSeconds, (int value) => value.clamp(0, 12)),
      songSort: read('songSort', defaults.songSort, SongSort.values.byName),
      albumSort: read('albumSort', defaults.albumSort, AlbumSort.values.byName),
      albumGrid: read('albumGrid', defaults.albumGrid, (bool value) => value),
    );
  }

  final AppLanguage language;
  final AppTheme theme;
  final AccentColor accent;

  /// In degrees on the colour wheel. Lightness follows from the theme, so that every hue stays readable.
  final int accentHue;

  /// Whether the player takes on the colour of the cover.
  final bool coverColors;
  final PlayerLayout playerLayout;

  /// Whether players that have moving parts may move them.
  final bool visualizer;
  final bool appLock;

  /// How long the app may be in the background before it is locked.
  final int appLockMinutes;
  final bool videoGestures;
  final bool highContrast;
  final UiMode uiMode;

  /// While on, nothing about listening is recorded.
  final bool privateMode;
  final EqSettings equalizer;
  final double balance;
  final bool mono;

  /// Takes the place of [equalizer], [balance] and [mono] while the device with that id is in use.
  final Map<String, SoundSettings> deviceSounds;
  final ReplayGainMode replayGain;
  final ShuffleWeights shuffleWeights;
  final bool rewindAfterPause;

  /// How fast books and podcasts are played. Music and videos always begin at normal speed.
  final double spokenSpeed;

  /// Overlap between songs; 0 for none.
  final int crossfadeSeconds;
  final SongSort songSort;
  final AlbumSort albumSort;

  /// Whether albums are shown as large covers rather than as a list.
  final bool albumGrid;

  /// The settings that apply to [device], which are the general ones if it has none of its own.
  SoundSettings soundOf(String? device) =>
      deviceSounds[device] ?? SoundSettings(equalizer: equalizer, balance: balance, mono: mono);

  /// Changes what applies to [device], and with it the general settings if it has none of its own.
  AppSettings withSound(String? device, SoundSettings Function(SoundSettings) change) {
    final sound = change(soundOf(device));
    return device != null && deviceSounds.containsKey(device)
        ? copyWith(deviceSounds: {...deviceSounds, device: sound})
        : copyWith(equalizer: sound.equalizer, balance: sound.balance, mono: sound.mono);
  }

  /// Gives [device] settings of its own, which start as those that applied before, or takes them away.
  AppSettings withOwnSound(String device, {required bool own}) =>
      copyWith(deviceSounds: own ? {...deviceSounds, device: soundOf(device)} : ({...deviceSounds}..remove(device)));

  AppSettings copyWith({
    AppLanguage? language,
    AppTheme? theme,
    AccentColor? accent,
    int? accentHue,
    bool? coverColors,
    PlayerLayout? playerLayout,
    bool? visualizer,
    bool? appLock,
    int? appLockMinutes,
    bool? videoGestures,
    bool? highContrast,
    UiMode? uiMode,
    bool? privateMode,
    EqSettings? equalizer,
    double? balance,
    bool? mono,
    Map<String, SoundSettings>? deviceSounds,
    ReplayGainMode? replayGain,
    ShuffleWeights? shuffleWeights,
    bool? rewindAfterPause,
    double? spokenSpeed,
    int? crossfadeSeconds,
    SongSort? songSort,
    AlbumSort? albumSort,
    bool? albumGrid,
  }) => AppSettings(
    language: language ?? this.language,
    theme: theme ?? this.theme,
    accent: accent ?? this.accent,
    accentHue: accentHue ?? this.accentHue,
    coverColors: coverColors ?? this.coverColors,
    playerLayout: playerLayout ?? this.playerLayout,
    visualizer: visualizer ?? this.visualizer,
    appLock: appLock ?? this.appLock,
    appLockMinutes: appLockMinutes ?? this.appLockMinutes,
    videoGestures: videoGestures ?? this.videoGestures,
    highContrast: highContrast ?? this.highContrast,
    uiMode: uiMode ?? this.uiMode,
    privateMode: privateMode ?? this.privateMode,
    equalizer: equalizer ?? this.equalizer,
    balance: balance ?? this.balance,
    mono: mono ?? this.mono,
    deviceSounds: deviceSounds ?? this.deviceSounds,
    replayGain: replayGain ?? this.replayGain,
    shuffleWeights: shuffleWeights ?? this.shuffleWeights,
    rewindAfterPause: rewindAfterPause ?? this.rewindAfterPause,
    spokenSpeed: spokenSpeed ?? this.spokenSpeed,
    crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
    songSort: songSort ?? this.songSort,
    albumSort: albumSort ?? this.albumSort,
    albumGrid: albumGrid ?? this.albumGrid,
  );

  Map<String, Object?> toJson() => {
    'language': language.name,
    'theme': theme.name,
    'accent': accent.name,
    'accentHue': accentHue,
    'coverColors': coverColors,
    'playerLayout': playerLayout.name,
    'visualizer': visualizer,
    'appLock': appLock,
    'appLockMinutes': appLockMinutes,
    'videoGestures': videoGestures,
    'highContrast': highContrast,
    'uiMode': uiMode.name,
    'privateMode': privateMode,
    'equalizer': equalizer.toJson(),
    'balance': balance,
    'mono': mono,
    'deviceSounds': {for (final MapEntry(:key, :value) in deviceSounds.entries) key: value.toJson()},
    'replayGain': replayGain.name,
    'shuffleWeights': shuffleWeights.toJson(),
    'rewindAfterPause': rewindAfterPause,
    'spokenSpeed': spokenSpeed,
    'crossfadeSeconds': crossfadeSeconds,
    'songSort': songSort.name,
    'albumSort': albumSort.name,
    'albumGrid': albumGrid,
  };
}
