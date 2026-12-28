import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

void main() {
  test('appearance and crossfade survive storage, nonsense falls back', () {
    const settings = AppSettings(
      accent: AccentColor.custom,
      accentHue: 90,
      coverColors: false,
      highContrast: true,
      playerLayout: PlayerLayout.driving,
      crossfadeSeconds: 6,
      spokenSpeed: 1.5,
      songSort: SongSort.added,
      albumSort: AlbumSort.year,
      albumGrid: false,
    );
    expect(AppSettings.fromJson(settings.toJson()).toJson(), settings.toJson());
    final broken = AppSettings.fromJson({
      'accent': 'plaid',
      'accentHue': 'red',
      'coverColors': 3,
      'highContrast': 'yes',
      'playerLayout': 'upside down',
      'songSort': 'upside down',
      'albumGrid': 1,
      'spokenSpeed': 'fast',
    });
    expect(broken.toJson(), const AppSettings().toJson());
    expect(AppSettings.fromJson({'accentHue': 5000}).accentHue, 360);
  });

  test('a device can have a sound of its own', () {
    const general = AppSettings(balance: 0.5);
    expect(general.withSound('car', (s) => s.copyWith(mono: true)).mono, isTrue, reason: 'nothing of its own yet');

    final own = general.withOwnSound('car', own: true).withSound('car', (s) => s.copyWith(mono: true));
    expect((own.mono, own.soundOf(null).mono, own.soundOf('speaker').mono), (false, false, false));
    expect((own.soundOf('car').mono, own.soundOf('car').balance), (true, 0.5));
    expect(AppSettings.fromJson(own.toJson()).toJson(), own.toJson());
    expect(own.withOwnSound('car', own: false).toJson(), general.toJson());

    final broken = own.toJson()..['deviceSounds'] = {'car': 7};
    expect(AppSettings.fromJson(broken).toJson(), general.toJson());
  });
}
