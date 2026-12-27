import 'dart:math' as math;
import 'dart:typed_data';

const _buckets = 24;

/// The most prominent colour of an image given as RGBA bytes, as 0xAARRGGBB; `null` if it is practically colourless.
int? prominentColor(Uint8List rgba) {
  final weights = List.filled(_buckets, 0.0);
  final sums = List.generate(_buckets, (_) => [0.0, 0.0, 0.0]);
  final pixels = rgba.length ~/ 4;
  for (var i = 0; i < pixels; i++) {
    final (r, g, b, a) = (rgba[4 * i], rgba[4 * i + 1], rgba[4 * i + 2], rgba[4 * i + 3]);
    final high = math.max(r, math.max(g, b));
    // As the difference counts, neither greys nor nearly black pixels with a high nominal saturation do.
    final chroma = high - math.min(r, math.min(g, b));
    if (a < 128 || chroma < 24) continue;
    final hue = switch (high) {
      _ when high == r => ((g - b) / chroma) % 6,
      _ when high == g => (b - r) / chroma + 2,
      _ => (r - g) / chroma + 4,
    };
    final bucket = (hue / 6 * _buckets).floor() % _buckets;
    final weight = chroma / 255;
    weights[bucket] += weight;
    for (final (channel, value) in [r, g, b].indexed) {
      sums[bucket][channel] += value * weight;
    }
  }
  // Neighbours count as well, so that a colour on the border between two buckets is not underrated.
  double around(int i) => weights[i] + (weights[(i + 1) % _buckets] + weights[(i - 1) % _buckets]) / 2;
  var best = 0;
  for (var i = 1; i < _buckets; i++) {
    if (around(i) > around(best)) best = i;
  }
  if (weights[best] == 0 || around(best) < pixels * 0.01) return null;
  int channel(int i) => (sums[best][i] / weights[best]).round();
  return 0xFF000000 | channel(0) << 16 | channel(1) << 8 | channel(2);
}
