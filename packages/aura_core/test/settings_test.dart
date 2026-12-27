import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

void main() {
  test('appearance and crossfade survive storage, nonsense falls back', () {
    const settings = AppSettings(
      accent: AccentColor.green,
      coverColors: false,
      highContrast: true,
      crossfadeSeconds: 6,
    );
    expect(AppSettings.fromJson(settings.toJson()).toJson(), settings.toJson());
    final broken = AppSettings.fromJson({'accent': 'plaid', 'coverColors': 3, 'highContrast': 'yes'});
    expect(broken.toJson(), const AppSettings().toJson());
  });
}
