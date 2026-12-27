import 'package:aura_core/aura_core.dart';

import '../l10n/app_localizations.dart';

String formatDuration(Duration duration) {
  String two(int value) => value.toString().padLeft(2, '0');
  final minutes = duration.inMinutes.remainder(60);
  final seconds = two(duration.inSeconds.remainder(60));
  return duration.inHours > 0 ? '${duration.inHours}:${two(minutes)}:$seconds' : '$minutes:$seconds';
}

/// In megabytes, as files with sound are hardly ever anything else.
String formatBytes(int bytes) => '${(bytes / 1000000).toStringAsFixed(1)} MB';

String formatFrequency(double hz) {
  String short(double value, int digits) => value.toStringAsFixed(digits).replaceFirst(RegExp(r'\.?0+$'), '');
  // Whole numbers must keep their zeros.
  String number(double value, int digits) => value % 1 == 0 ? value.toStringAsFixed(0) : short(value, digits);
  return hz >= 1000 ? '${number(hz / 1000, 2)} kHz' : '${number(hz, 1)} Hz';
}

String artistOf(MediaItem item, AppLocalizations l10n) => item.artist ?? l10n.unknownArtist;

String mixName(Mix mix, AppLocalizations l10n) => switch (mix) {
  Mix.newMusic => l10n.mixNewMusic,
  Mix.favorites => l10n.mixFavorites,
  Mix.mostPlayed => l10n.mixMostPlayed,
  Mix.forgotten => l10n.mixForgotten,
  Mix.undiscovered => l10n.mixUndiscovered,
  Mix.topRated => l10n.mixTopRated,
  Mix.lossless => l10n.mixLossless,
  Mix.shortTrip => l10n.mixShortTrip,
};

String presetName(EqPreset? preset, AppLocalizations l10n) => switch (preset) {
  null => l10n.custom,
  EqPreset.flat => l10n.presetFlat,
  EqPreset.bassBoost => l10n.presetBassBoost,
  EqPreset.rock => 'Rock',
  EqPreset.pop => 'Pop',
  EqPreset.electronic => 'Electronic',
  EqPreset.classical => l10n.presetClassical,
  EqPreset.jazz => 'Jazz',
  EqPreset.acoustic => l10n.presetAcoustic,
  EqPreset.hipHop => 'Hip-Hop',
  EqPreset.vocal => l10n.presetVocal,
  EqPreset.speech => l10n.presetSpeech,
  EqPreset.night => l10n.presetNight,
};
