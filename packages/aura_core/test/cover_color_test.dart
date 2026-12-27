import 'dart:typed_data';

import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

Uint8List pixels(Map<int, int> counts) => Uint8List.fromList([
  for (final MapEntry(key: color, value: count) in counts.entries)
    for (var i = 0; i < count; i++) ...[color >> 16 & 255, color >> 8 & 255, color & 255, color >> 24 & 255],
]);

void main() {
  test('a plain cover yields its colour', () {
    for (final color in [0xFFC02020, 0xFF20C020, 0xFF2020C0, 0xFFC0207F]) {
      expect(prominentColor(pixels({color: 100})), color);
    }
  });

  test('colour wins over larger grey, black and white areas', () {
    expect(prominentColor(pixels({0xFF000000: 400, 0xFFFFFFFF: 300, 0xFF808080: 200, 0xFF2060C0: 100})), 0xFF2060C0);
  });

  test('a strong colour wins over a larger pale one', () {
    expect(prominentColor(pixels({0xFFD8C8B8: 300, 0xFF1040E0: 100})), 0xFF1040E0);
  });

  test('colourless, transparent, tiny and empty images yield nothing', () {
    expect(prominentColor(pixels({0xFF303030: 50, 0xFFE0E0E0: 50})), isNull);
    expect(prominentColor(pixels({0xFF050000: 100})), isNull, reason: 'saturated in name only');
    expect(prominentColor(pixels({0x00FF0000: 100})), isNull);
    expect(prominentColor(pixels({0xFF000000: 9999, 0xFFFF0000: 1})), isNull);
    expect(prominentColor(Uint8List(0)), isNull);
  });
}
