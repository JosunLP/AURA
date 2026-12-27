import 'package:aura/ui/theme.dart';
import 'package:aura_core/aura_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
}

void expectReadable(ThemeData theme, double minimum, String name) {
  final c = theme.colorScheme;
  for (final (what, text, background) in [
    ('text', c.onSurface, c.surface),
    ('secondary text', c.onSurfaceVariant, c.surface),
    ('accent', c.primary, c.surface),
    ('accent on raised areas', c.primary, c.surfaceContainerHigh),
    ('button', c.onPrimary, c.primary),
    ('selection', c.onSecondaryContainer, c.secondaryContainer),
  ]) {
    expect(contrast(text, background), greaterThanOrEqualTo(minimum), reason: '$name: $what');
  }
  final track = Color.alphaBlend(theme.sliderTheme.inactiveTrackColor!, c.surface);
  expect(contrast(track, c.surface), greaterThan(1.3), reason: '$name: slider track');
  expect(contrast(track, c.primary), greaterThan(2), reason: '$name: played part of the slider');
}

void main() {
  test('every accent is readable, and far more so with high contrast', () {
    for (final (accent, hue) in [
      for (final accent in AccentColor.values) (accent, 0),
      for (var hue = 10; hue <= 360; hue += 10) (AccentColor.custom, hue),
    ]) {
      for (final brightness in Brightness.values) {
        for (final amoled in [false, true]) {
          final name = '${accent.name} $hue ${brightness.name} $amoled';
          expectReadable(auraTheme(brightness, accent: accent, accentHue: hue, amoled: amoled), 4.5, name);
        }
        expectReadable(
          auraTheme(brightness, accent: accent, accentHue: hue, highContrast: true),
          7,
          '$accent $hue $brightness contrast',
        );
      }
    }
  });

  test('every cover colour leaves the player readable', () {
    for (final brightness in Brightness.values) {
      for (final amoled in [false, true]) {
        final base = auraTheme(brightness, amoled: amoled);
        for (var hue = 0.0; hue < 360; hue += 30) {
          for (final lightness in [0.1, 0.5, 0.9]) {
            final seed = HSLColor.fromAHSL(1, hue, 1, lightness).toColor();
            expectReadable(tinted(base, seed), 4.5, 'hue $hue, lightness $lightness, ${brightness.name}');
          }
        }
      }
    }
    final black = auraTheme(Brightness.dark, amoled: true);
    expect(tinted(black, Colors.red).colorScheme.surface, Colors.black);
  });
}
