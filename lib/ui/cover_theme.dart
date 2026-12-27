import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../playback/playback_controller.dart';
import '../providers.dart';
import 'artwork.dart';
import 'theme.dart';

/// Enough to tell the colours of a cover; more pixels would only cost time.
const _sampleSize = 48;

final _coverColorProvider = FutureProvider.autoDispose<Color?>((ref) async {
  final file = ref.watch(currentItemProvider.select((item) => item?.file));
  if (file == null) return null;
  final image = await ref.watch(artworkCacheProvider).of(file);
  try {
    return image == null ? null : await _colorOf(image);
  } on Exception {
    return null; // Not an image, whatever the file claims.
  }
});

Future<Color?> _colorOf(Uint8List encoded) async {
  final codec = await ui.instantiateImageCodec(encoded, targetWidth: _sampleSize, targetHeight: _sampleSize);
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final pixels = await image.toByteData();
      final color = pixels == null ? null : prominentColor(pixels.buffer.asUint8List());
      return color == null ? null : Color(color);
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

/// Tints everything below in the colour of the cover that is playing, unless the settings speak against it.
final class CoverTheme extends ConsumerWidget {
  const CoverTheme({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wanted = ref.watch(currentSettingsProvider.select((s) => s.coverColors && !s.highContrast));
    // While the next cover loads, the previous colour stays instead of flashing.
    final color = wanted && !MediaQuery.highContrastOf(context) ? ref.watch(_coverColorProvider).value : null;
    final base = Theme.of(context);
    // [Theme.of] has completed the text styles; only equally complete ones can be blended with them.
    final script = MaterialLocalizations.of(context).scriptCategory;
    ThemeData complete(ThemeData theme) => ThemeData.localize(theme, theme.typography.geometryThemeFor(script));
    return AnimatedTheme(
      data: color == null ? base : complete(tinted(base, color)),
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 400),
      child: child,
    );
  }
}
