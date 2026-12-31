# Veröffentlichen

AURA erscheint als Release auf GitHub. Freie Stores wie [Komi Store](https://github.com/komi-store/komi-store) oder
[Obtainium](https://github.com/ImranR98/Obtainium) installieren und aktualisieren die App von dort. Dazu
kommt eine eigene Version für [Google Play](#google-play). Der App Store ist nicht das Ziel.

Ein Tag wie `v1.0.0` oder `v1.0.0-beta.1` löst [release.yml](../.github/workflows/release.yml) aus. Das braucht für GitHub
weder Konten noch Geheimnisse. Nach allen Tests entsteht ein Release mit:

- APKs für `arm64-v8a`, `armeabi-v7a` und `x86_64`
- einer unsignierten IPA zum Nachsignieren mit AltStore, SideStore und Ähnlichem
- Änderungen, Prüfsummen, SBOM (CycloneDX), Herkunftsnachweis und Quelltexten der LGPL-Bibliotheken

Pull Requests, die daran etwas ändern, probieren denselben Weg ohne Veröffentlichung.

## Ablauf

1. Version in `pubspec.yaml` und `lib/version.dart` setzen, Abschnitt in `CHANGELOG.md` und
   `fastlane/metadata/android/*/changelogs/default.txt` schreiben. Ein Test vergleicht die Versionen. Die Build-Nummer
   vergibt die Pipeline.
2. Mergen, dann als Beta markieren: `git tag v1.5.0-beta.1 && git push origin v1.5.0-beta.1`.
3. [geraetetest.md](geraetetest.md) mit den Paketen aus diesem Release durchgehen.
4. `git tag v1.5.0 && git push origin v1.5.0`.
5. Das Paket für Google Play aus demselben Lauf hochladen, siehe unten.

## Signatur unter Android

Android installiert nur signierte APKs, und Updates nur mit derselben Signatur wie zuvor. Eine Stelle, die den Schlüssel
bestätigt, gibt es nicht; jeder selbst erzeugte genügt.

**Ohne eigenen Schlüssel** signiert die Pipeline mit dem Testschlüssel. Das läuft ohne Einrichtung, aber der Schlüssel liegt
nur im Cache von GitHub, das ihn nach sieben Tagen ohne Nutzung löscht. Danach entsteht ein neuer, und niemand kann mehr
aktualisieren, ohne die App vorher zu deinstallieren. Für eine Beta reicht das, auf Dauer nicht.

1.0.0 trägt noch den Testschlüssel. Der Wechsel auf einen eigenen verlangt daher einmal eine Neuinstallation. Je
früher er geschieht, desto weniger Menschen betrifft das. Dabei gilt diese Reihenfolge:

1. Dateien aus dem Tresor einzeln exportieren. Die Sicherung enthält sie **nicht**, und Android löscht sie mit der App.
2. In den Einstellungen eine Sicherung exportieren.
3. App deinstallieren, neue Version installieren und die Bibliothek einlesen lassen.
4. Erst dann die Sicherung importieren: Angaben zu Dateien, die noch nicht in der Bibliothek sind, überspringt sie.

**Mit eigenem Schlüssel** bleiben Updates möglich. Einmal auf dem eigenen Rechner:

```sh
keytool -genkeypair -keystore aura.jks -alias aura -keyalg RSA -keysize 4096 -validity 10000 -dname CN=AURA
base64 < aura.jks | gh secret set ANDROID_KEYSTORE_BASE64 --repo JosunLP/AURA
gh secret set ANDROID_KEYSTORE_PASSWORD --repo JosunLP/AURA
```

Ohne `gh` geht es unter GitHub → Settings → Secrets and variables → Actions. `aura.jks` und Passwort sicher aufbewahren;
sie gehören nie in das Repository oder in einen Chat. Weicht Alias oder Schlüsselpasswort ab, gibt es dafür
`ANDROID_KEY_ALIAS` und `ANDROID_KEY_PASSWORD`.

## Google Play

Jeder Lauf von release.yml baut auch `aura-<Version>-play.aab`. Es liegt nur bei den Artefakten des Laufs (`play-bundle`),
nicht beim Release. Von den APKs unterscheidet es sich allein darin, wie man AURA unterstützen kann:

| | GitHub | Google Play |
|---|---|---|
| Unterstützen | Ko-fi im Browser | Abrechnung von Google Play |
| Bauen | `flutter build apk --release` | `flutter build appbundle --release -P store=play` |

**Das Paket aus Google Play darf nie auf Ko-fi verweisen**, auch nicht im Text für den Store. Die CI prüft beide Pakete.

### Einmal einrichten

1. Eigenen Schlüssel anlegen (oben). Mit dem Testschlüssel signierte Pakete lehnt Google ab.
2. Konto in der [Play Console](https://play.google.com/console) anlegen und bestätigen, dazu ein Zahlungsprofil; ohne
   dieses gibt es keine Produkte.
3. App anlegen: kostenlos, Paketname `app.aura.player`. Texte, Symbol und Banner liegen in `fastlane/metadata/android`.
   Es fehlen mindestens zwei Screenshots.
4. Bei der App-Signatur entscheiden: Übernimmt Google den eigenen Schlüssel, lässt sich ein APK von GitHub als
   Update über die Version aus Google Play installieren. Umgekehrt geht es nur mit Neuinstallation, weil die APKs höhere
   Versionscodes tragen (1000 je Architektur dazu). Erzeugt Google einen neuen Schlüssel, ist beides nur mit
   Neuinstallation möglich, dafür verlässt der eigene das Haus nicht. Das lässt sich später kaum ändern.
5. Paket in den internen Test hochladen. Erst danach lassen sich unter „Produkte“ die Beträge anlegen: einmalige
   Produkte mit genau diesen Kennungen, je einer Kaufoption und den Preisen nach Wunsch. Fehlende blendet AURA aus.

   | Kennung | Name |
   |---|---|
   | `support_small` | Kleine Unterstützung |
   | `support_medium` | Mittlere Unterstützung |
   | `support_large` | Große Unterstützung |

   Beschreibung: „Freiwillig. Schaltet keine Funktionen frei.“ Nicht „Spende“ schreiben: So nennt Google steuerbegünstigte
   Spenden an gemeinnützige Organisationen, und für die gelten andere Regeln.
6. Unter „Lizenztests“ das eigene Konto eintragen und [geraetetest.md](geraetetest.md) durchgehen. Testkäufe kosten nichts.
7. Neue private Konten müssen vor der Veröffentlichung einen geschlossenen Test mit mindestens 12 Personen über 14 Tage
   am Stück führen.

### Angaben in der Play Console

- **Datenschutzerklärung:** `https://github.com/JosunLP/AURA/blob/main/assets/privacy/en.md`
- **Datensicherheit:** AURA selbst erhebt und teilt keine Daten.
- **Werbung:** keine. **In-App-Käufe:** ja.
- **Dienst im Vordergrund (`mediaPlayback`):** spielt Musik bei ausgeschaltetem Bildschirm weiter; Google möchte dazu ein
  kurzes Video.
- **Zugriff auf Videos (`READ_MEDIA_VIDEO`):** AURA ist ein Player und listet alle Videos des Geräts auf.
- **Händlerstatus (EU):** Wer Einnahmen hat, gilt dort in der Regel als Händler; Google zeigt dann Name und Anschrift
  öffentlich. Einnahmen über Google Play und Ko-fi sind außerdem steuerlich zu klären. Das hier ist keine Rechtsberatung.

## iOS

Die IPA trägt nur eine Signatur ohne Identität. Wer sie installiert, signiert sie über AltStore oder SideStore mit der eigenen
Apple-ID; bei kostenlosen Konten muss das alle sieben Tage erneuert werden. CarPlay funktioniert so nicht, weil Apple es
nur freigegebenen Entwicklerkonten erlaubt (dann in `ios/Flutter/Release.xcconfig`
`AURA_ENTITLEMENTS = Runner/RunnerCarPlay.entitlements`). Das Widget ist auf diesem Weg noch ungetestet.

## Texte

`fastlane/metadata/android` enthält Texte, Symbol und Banner in drei Sprachen, in der Form, die F-Droid und IzzyOnDroid
lesen. Es fehlen Bilder von echten Geräten. Die Datenschutzerklärung steht in der App und unter
`assets/privacy/{en,de,sv}.md`.

## Lizenzen

Geprüft am 27.12.2026 an den ausgelieferten Dateien, nicht nur an der Beschreibung:

- **FFmpeg 6.0** meldet für beide Systeme „LGPL version 3 or later“ (`--disable-gpl` bzw. ohne `--enable-gpl`,
  `--enable-version3`).
- **mpv** ist mit `-Dgpl=false` gebaut, also LGPL 2.1 oder neuer.
- Der Rest steht unter freizügigen Lizenzen. Alles ist in `assets/licenses/libraries.json` verzeichnet; App, SBOM und
  Quelltextarchiv lesen dieselbe Liste. Ein Test schlägt an, wenn media_kit andere Bibliotheken mitbringt.

Was die LGPL verlangt und wie es erfüllt wird: Hinweis und Lizenztexte in der App, Quelltexte samt Bauanleitung bei jedem
Release, austauschbare Bibliotheken (eigene Dateien im APK, eigene Frameworks unter iOS) und eine App, die jede Person
aus dem offenen Quelltext mit anderen Bibliotheken neu bauen kann. Das hier ist keine
Rechtsberatung.
