# Veröffentlichen

Ein Tag wie `v1.0.0` oder `v1.0.0-beta.1` löst [release.yml](../.github/workflows/release.yml) aus: alle Tests, signierte
Pakete für Android, Upload zu TestFlight und Google Play (wenn die Zugänge hinterlegt sind) und ein Release auf GitHub
mit Änderungen, Prüfsummen, SBOM (CycloneDX), Herkunftsnachweis und den Quelltexten der LGPL-Bibliotheken.

Pull Requests, die daran etwas ändern, probieren denselben Weg ohne Geheimnisse und ohne Veröffentlichung.

## Ablauf

1. Version in `pubspec.yaml` und `lib/version.dart` setzen, Abschnitt in `CHANGELOG.md` und
   `fastlane/metadata/**/{default,release_notes}.txt` schreiben. Ein Test vergleicht die Versionen. Die Build-Nummer
   vergibt die Pipeline.
2. Mergen, dann als Beta markieren: `git tag v1.0.0-beta.1 && git push origin v1.0.0-beta.1`.
3. [geraetetest.md](geraetetest.md) mit den Paketen aus diesem Release durchgehen.
4. `git tag v1.0.0 && git push origin v1.0.0`; danach in der Play Console und in App Store Connect freigeben.

## Einmalig einrichten

Alles unter GitHub → Settings → Secrets and variables → Actions. Schlüssel gehören nur dorthin, nie in das Repository
oder in einen Chat.

### Android

Den Schlüssel auf dem eigenen Rechner erzeugen und **sicher aufbewahren**. Wer ihn verliert, kann installierte Apps nicht
mehr aktualisieren.

```sh
keytool -genkeypair -v -keystore aura.jks -alias aura -keyalg RSA -keysize 4096 -validity 10000
base64 -w0 aura.jks     # macOS: base64 -i aura.jks
```

| Secret | Inhalt |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | Ausgabe von `base64` (Pflicht, ohne sie bricht ein Release ab) |
| `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` | Passwort und `aura` |
| `ANDROID_KEY_PASSWORD` | nur, wenn es vom ersten abweicht |
| `PLAY_SERVICE_ACCOUNT_BASE64` | Dienstkonto für die Play Console, optional |

Google Play verlangt, dass die erste Version von Hand hochgeladen wird; für neue private Konten kommt ein geschlossener
Test mit mehreren Personen dazu. Soll die Version von GitHub durch die aus dem Store aktualisierbar sein, muss bei „Play App
Signing“ derselbe Schlüssel hinterlegt werden.

### iOS

Nötig ist die Mitgliedschaft im Apple Developer Program. Dort die Kennungen `app.aura.player` und
`app.aura.player.widget` sowie die App-Gruppe `group.app.aura.player` anlegen und in App Store Connect die App und einen
API-Schlüssel mit der Rolle „Admin“ (sie erlaubt der Pipeline, Zertifikate selbst zu verwalten).

| Name | Art | Inhalt |
|---|---|---|
| `APPLE_TEAM_ID` | Variable | Team-ID; ohne sie wird iOS nur gebaut, nicht hochgeladen |
| `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID` | Variable | aus App Store Connect |
| `APP_STORE_CONNECT_KEY_BASE64` | Secret | die Datei `.p8`, mit `base64` umgewandelt |

**CarPlay** braucht eine [Freigabe von Apple](https://developer.apple.com/carplay/). Erst danach in
`ios/Flutter/Release.xcconfig` `AURA_ENTITLEMENTS = Runner/RunnerCarPlay.entitlements` setzen; vorher ließe sich die App
nicht signieren. Ohne die Freigabe erscheint AURA nicht im Auto, sonst ändert sich nichts.

## Angaben in den Stores

Texte, Symbol und Banner liegen in `fastlane/metadata`. Es fehlen Bilder von echten Geräten.

- **Datenschutz:** keine Daten erhoben, keine weitergegeben. Die Erklärung steht in der App und unter
  `assets/privacy/{en,de,sv}.md`; diese Adressen gehören in die Formulare.
- **Google, Vordergrunddienst:** Medienwiedergabe. **Zugriff auf Fotos und Videos:** Videos abspielen ist eine Kernfunktion.
- **Apple, Verschlüsselung:** AURA verwendet verbreitete Verfahren (ChaCha20-Poly1305 im Tresor, TLS, HMAC und NTLM für SMB), teils nicht aus
  dem Betriebssystem. Die Frage in App Store Connect muss beantworten, wer die App anbietet; deshalb steht im Projekt
  bewusst keine Vorgabe dazu.

## Lizenzen

Geprüft am 27.12.2026 an den ausgelieferten Dateien, nicht nur an der Beschreibung:

- **FFmpeg 6.0** meldet für beide Systeme „LGPL version 3 or later“ (`--disable-gpl` bzw. ohne `--enable-gpl`,
  `--enable-version3`).
- **mpv** ist mit `-Dgpl=false` gebaut, also LGPL 2.1 oder neuer.
- Der Rest steht unter freizügigen Lizenzen. Alles ist in `assets/licenses/libraries.json` verzeichnet; App, SBOM und
  Quelltextarchiv lesen dieselbe Liste. Ein Test schlägt an, wenn media_kit andere Bibliotheken mitbringt.

Was die LGPL verlangt und wie es erfüllt wird: Hinweis und Lizenztexte in der App, Quelltexte samt Bauanleitung bei jedem
Release, austauschbare Bibliotheken (eigene Dateien im APK, eigene Frameworks unter iOS) und eine App, die jede Person
aus dem offenen Quelltext mit anderen Bibliotheken neu bauen kann. Ob die Regeln des App Store zur LGPL passen, ist unter
Fachleuten umstritten; viele Apps mit FFmpeg sind dort vertreten. Das hier ist keine Rechtsberatung.
