import 'package:aura_core/aura_core.dart';
import 'package:material_ui/material_ui.dart';

abstract final class AuraColors {
  static const primary = Color(0xFF8B7CFF);

  /// The brand colour is too light for text on white (3.3:1); this shade reaches 6:1.
  static const primaryOnLight = Color(0xFF5A48D6);
  static const secondary = Color(0xFF38D9C5);
  static const secondaryOnLight = Color(0xFF0B7568);
  static const error = Color(0xFFFF647C);
  static const errorOnLight = Color(0xFFB3233C);
}

const _dark = ColorScheme(
  brightness: Brightness.dark,
  primary: AuraColors.primary,
  onPrimary: Color(0xFF0D0F14),
  primaryContainer: Color(0xFF37306B),
  onPrimaryContainer: Color(0xFFE5E1FF),
  secondary: AuraColors.secondary,
  onSecondary: Color(0xFF0D0F14),
  secondaryContainer: Color(0xFF2E2A55),
  onSecondaryContainer: Color(0xFFE5E1FF),
  error: AuraColors.error,
  onError: Color(0xFF0D0F14),
  surface: Color(0xFF0D0F14),
  onSurface: Color(0xFFF5F5F7),
  onSurfaceVariant: Color(0xFFA7ADBA),
  surfaceContainerLowest: Color(0xFF0D0F14),
  surfaceContainerLow: Color(0xFF171A21),
  surfaceContainer: Color(0xFF171A21),
  surfaceContainerHigh: Color(0xFF222630),
  surfaceContainerHighest: Color(0xFF222630),
  outline: Color(0xFF7D8494),
  outlineVariant: Color(0xFF333845),
);

const _light = ColorScheme(
  brightness: Brightness.light,
  primary: AuraColors.primaryOnLight,
  onPrimary: Colors.white,
  primaryContainer: Color(0xFFE5E1FF),
  onPrimaryContainer: Color(0xFF241A73),
  secondary: AuraColors.secondaryOnLight,
  onSecondary: Colors.white,
  secondaryContainer: Color(0xFFE5E1FF),
  onSecondaryContainer: Color(0xFF241A73),
  error: AuraColors.errorOnLight,
  onError: Colors.white,
  surface: Color(0xFFF7F8FA),
  onSurface: Color(0xFF14161C),
  onSurfaceVariant: Color(0xFF555C6B),
  surfaceContainerLowest: Colors.white,
  surfaceContainerLow: Colors.white,
  surfaceContainer: Colors.white,
  surfaceContainerHigh: Color(0xFFECEEF3),
  surfaceContainerHighest: Color(0xFFE3E6ED),
  outline: Color(0xFF6F7686),
  outlineVariant: Color(0xFFD3D7E0),
);

/// The colours a theme is derived from; the brand colour has its own hand-picked schemes above.
Color accentSeed(AccentColor accent, int hue) => switch (accent) {
  AccentColor.violet => AuraColors.primary,
  AccentColor.blue => const Color(0xFF2F80ED),
  AccentColor.green => const Color(0xFF2E9E5B),
  AccentColor.orange => const Color(0xFFE0701A),
  AccentColor.pink => const Color(0xFFD6408A),
  AccentColor.custom => HSLColor.fromAHSL(1, hue.toDouble(), 0.8, 0.5).toColor(),
};

ThemeData auraTheme(
  Brightness brightness, {
  AccentColor accent = AccentColor.violet,
  int accentHue = 0,
  bool amoled = false,
  bool highContrast = false,
}) {
  final dark = brightness == Brightness.dark;
  if (highContrast) {
    final plain = dark ? Colors.black : Colors.white;
    return _theme(
      ColorScheme.fromSeed(
        seedColor: accentSeed(accent, accentHue),
        brightness: brightness,
        contrastLevel: 1,
        surface: plain,
        surfaceContainerLowest: plain,
        surfaceContainerLow: plain,
      ),
    );
  }
  var colors = dark ? _dark : _light;
  if (accent != AccentColor.violet) colors = _recolored(colors, accentSeed(accent, accentHue));
  if (dark && amoled) {
    // True black switches pixels off on OLED displays.
    colors = colors.copyWith(
      surface: Colors.black,
      surfaceContainerLowest: Colors.black,
      surfaceContainerLow: const Color(0xFF0D0F14),
      surfaceContainer: const Color(0xFF0D0F14),
    );
  }
  return _theme(colors);
}

/// [base] in the colour of a cover. A black background stays black.
ThemeData tinted(ThemeData base, Color seed) {
  final colors = _recolored(base.colorScheme, seed);
  if (colors.surface == Colors.black) return _theme(colors);
  final tint = colors.primaryContainer.withValues(alpha: colors.brightness == Brightness.dark ? 0.35 : 0.5);
  // All surfaces alike, as raised ones would otherwise vanish in the background.
  Color blend(Color surface) => Color.alphaBlend(tint, surface);
  return _theme(
    colors.copyWith(
      surface: blend(colors.surface),
      surfaceContainerLowest: blend(colors.surfaceContainerLowest),
      surfaceContainerLow: blend(colors.surfaceContainerLow),
      surfaceContainer: blend(colors.surfaceContainer),
      surfaceContainerHigh: blend(colors.surfaceContainerHigh),
      surfaceContainerHighest: blend(colors.surfaceContainerHighest),
    ),
  );
}

ColorScheme _recolored(ColorScheme base, Color seed) {
  final colors = ColorScheme.fromSeed(seedColor: seed, brightness: base.brightness);
  return base.copyWith(
    primary: colors.primary,
    onPrimary: colors.onPrimary,
    primaryContainer: colors.primaryContainer,
    onPrimaryContainer: colors.onPrimaryContainer,
    secondary: colors.secondary,
    onSecondary: colors.onSecondary,
    secondaryContainer: colors.secondaryContainer,
    onSecondaryContainer: colors.onSecondaryContainer,
  );
}

ThemeData _theme(ColorScheme colors) => ThemeData(
  colorScheme: colors,
  // Touch targets stay at 48 dp on every platform.
  materialTapTargetSize: MaterialTapTargetSize.padded,
  visualDensity: VisualDensity.standard,
  appBarTheme: AppBarTheme(backgroundColor: colors.surface, scrolledUnderElevation: 0),
  cardTheme: CardThemeData(color: colors.surfaceContainer, elevation: 0, margin: EdgeInsets.zero),
  navigationBarTheme: NavigationBarThemeData(backgroundColor: colors.surfaceContainer),
  // The default is hard to tell from the background, above all from a tinted one.
  sliderTheme: SliderThemeData(inactiveTrackColor: colors.primary.withValues(alpha: 0.3)),
  snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
);

ThemeMode themeModeOf(AppTheme theme) => switch (theme) {
  AppTheme.system => ThemeMode.system,
  AppTheme.light => ThemeMode.light,
  AppTheme.dark || AppTheme.amoled => ThemeMode.dark,
};
