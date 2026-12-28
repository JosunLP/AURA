# AURA

*Your media. Your way.* Ein Musik-, Hörbuch- und Videoplayer für Android und iOS: ohne Werbung, ohne
Konto, ohne Tracker. Er arbeitet offline und verbindet sich nur mit Servern, die jemand selbst einrichtet.

## Stand

Version 1.0.0 ist erschienen, 1.1.0 in Vorbereitung; [CHANGELOG.md](CHANGELOG.md) nennt den Umfang. [docs/status.md](docs/status.md)
zeigt, was vom Projektplan umgesetzt ist und was noch fehlt, [docs/release.md](docs/release.md), wie veröffentlicht wird.

## Aufbau

| Pfad | Inhalt |
|---|---|
| `packages/aura_core` | Reines Dart ohne Flutter: Bibliothek, Scan-Abgleich, Suche, Playlists, Zufall, Warteschlange, Equalizer, SQLite |
| `lib/playback` | Wiedergabesteuerung, libmpv-Anbindung, Sperrbildschirm und Audiofokus |
| `lib/library` | Medienquellen: MediaStore (Android), App-Ordner (iOS, Desktop) |
| `lib/network` | WebDAV, SMB 2 und Synchronisation über eigene Server |
| `lib/security` | App-Sperre und Tresor |
| `lib/ui` | Oberfläche; Texte in `lib/l10n/*.arb` (Englisch als Vorgabe, Deutsch, Schwedisch) |
| `android/app/src/main/kotlin` | Zugriff auf den MediaStore |

Die Entscheidungen dahinter stehen in [docs/architecture.md](docs/architecture.md).

## Entwickeln

Benötigt wird Flutter 3.50 oder neuer.

```sh
flutter pub get
flutter run                        # Android- oder iOS-Gerät
flutter analyze
flutter test                       # Oberfläche, Steuerung und Engine
flutter test integration_test      # Klang mit den Bibliotheken eines angeschlossenen Geräts
(cd packages/aura_core && dart test)
```

Die Engine-Tests laufen gegen das echte libmpv und brauchen `libmpv` und `ffmpeg`,
die für Windows-Freigaben Samba (`apt install libmpv-dev ffmpeg samba`). Ohne sie: `flutter test -x native`.

Unter Linux lässt sich die App ohne Smartphone ausprobieren (zusätzlich `apt install libgtk-3-dev`):

```sh
AURA_MUSIC_DIR=~/Musik flutter run -d linux
```

Nach Änderungen an `packages/aura_core/lib/src/database.dart`:

```sh
cd packages/aura_core && dart run build_runner build
```

Wer das Schema ändert, muss `schemaVersion` erhöhen und eine Migration schreiben.

## Auf einem Android-Gerät testen

Jeder CI-Lauf legt eine Test-APK ab; Download, Installation und Prüfpunkte stehen in
[docs/geraetetest.md](docs/geraetetest.md).

## Lizenz

MIT, siehe [LICENSE](LICENSE). Mitgeliefert wird libmpv mit FFmpeg unter LGPL. Lizenztexte stehen in der App unter
„Über AURA“, die Quelltexte liegen jedem Release bei; Näheres in [docs/release.md](docs/release.md).
