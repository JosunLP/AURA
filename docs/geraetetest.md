# Test auf einem Android-Gerät

Dauer: etwa 20 Minuten. Nötig ist ein Gerät mit Android 7 oder neuer und 64-Bit-ARM-Prozessor, also fast jedes aktuelle
Smartphone.

## Installieren

1. Auf GitHub anmelden und unter [Actions → CI](https://github.com/JosunLP/AURA/actions/workflows/ci.yml?query=branch%3Amain)
   den neuesten grünen Lauf auf `main` öffnen.
2. Ganz unten bei „Artifacts“ `aura-test-apk` herunterladen und entpacken. Die Datei bleibt 30 Tage verfügbar.
3. `app-release.apk` auf dem Gerät öffnen und die Installation aus dieser Quelle erlauben.

Meldet Android einen Konflikt mit einer vorhandenen Version, wurde der Testschlüssel erneuert. Dann in AURA die Dateien aus
dem Tresor und eine Sicherung exportieren, die App neu installieren, die Bibliothek einlesen lassen und die Sicherung
importieren. Der Testschlüssel ist nicht für eine Veröffentlichung gedacht.

## Vorbereiten

Für den Tag-Editor **Kopien** von zwei oder drei Titeln in einen eigenen Ordner legen, am besten je eine MP3-, FLAC-,
M4A-, WAV- und Opus- oder Ogg-Datei. Bitte nicht mit Originalen testen: Das Schreiben ist auf echten Geräten noch ungeprüft.

## Prüfen

### 1. Grundlagen
- [ ] Nach „Musik freigeben“ erscheinen alle Titel mit Covern.
- [ ] Musik läuft bei ausgeschaltetem Bildschirm mindestens zehn Minuten weiter.
- [ ] Sperrbildschirm und Benachrichtigung zeigen Titel und Cover, die Tasten funktionieren.
- [ ] Kopfhörer abziehen oder Bluetooth trennen: Die Wiedergabe pausiert.
- [ ] Bei einem Anruf pausiert sie ebenfalls und geht danach weiter.
- [ ] App aus der Übersicht wischen und neu öffnen: Titel und Stelle sind noch da.

- [ ] Alben mit mehreren CDs und Sampler, die in einem Ordner liegen oder einen Albumkünstler haben, erscheinen je einmal,
  mit allen Titeln in der richtigen Reihenfolge. Ein Sampler ohne Albumkünstler, der auf Ordner je Interpret verteilt
  ist, darf geteilt bleiben. Gleichnamige Alben verschiedener Künstler bleiben getrennt.
- [ ] Update von der vorigen Version: Playlists, Favoriten und Positionen sind noch da.
- [ ] Mehrere Titel auswählen und zu einer Playlist hinzufügen, dort einen verschieben, einen entfernen und zurückholen.
- [ ] Ein Hörbuch anfangen, die App beenden: Auf der Startseite geht es unter „Weiterhören“ an derselben Stelle weiter.
- [ ] Hörbuch auf 1,5× stellen, danach Musik starten: Sie läuft normal. Nach einem Neustart ist das Hörbuch wieder bei 1,5×.
- [ ] Titelliste antippen und am Balken rechts ziehen: Der Buchstabe passt zu dem, was zu sehen ist.
- [ ] Auf dem Mini-Player und dem Cover wischen: Der Titel wechselt, ohne dass die Zurück-Geste von Android dazwischenkommt.

### 2. Tag-Editor (nur mit den Kopien)
- [ ] Titel ändern: Android fragt um Erlaubnis, danach steht der neue Titel in der Bibliothek.
- [ ] Die Datei spielt weiterhin bis zum Ende, Cover und übrige Angaben sind noch da.
- [ ] Die Abfrage von Android ablehnen: Die Datei bleibt unverändert, AURA meldet das.
- [ ] Den gerade laufenden Titel bearbeiten: Die Wiedergabe geht an derselben Stelle weiter.
- [ ] Ein Cover wählen: Das neue Bild erscheint in der Bibliothek und auf dem Sperrbildschirm.
- [ ] Das Cover wieder entfernen.
- [ ] Titel und Cover einer WAV-Datei ändern: Beides erscheint in der Bibliothek. (Unter Android 10 bleibt dort der alte
  Titel stehen, weil Apps die Datei nicht selbst lesen dürfen.)
- [ ] Ein Album über den Stift bearbeiten: Alle Kopien sind geändert.

### 3. „Öffnen mit“
- [ ] Titel im Dateimanager mit AURA öffnen, während AURA geschlossen ist.
- [ ] Dasselbe, während AURA etwas anderes spielt.
- [ ] Audiodatei aus einem Messenger öffnen: Sie spielt, erscheint danach aber nicht in der Bibliothek.
- [ ] iOS: Titel aus der Dateien-App über „Teilen“ mit AURA öffnen, auch einen, der nur in der iCloud liegt.

### 4. Klang, Überblenden und Songtexte
- [ ] Überblenden auf 6 Sekunden stellen: Der Übergang klingt sauber, auch bei ausgeschaltetem Bildschirm.
- [ ] Equalizer einschalten, Preset „Bassanhebung“: Der Bass wird deutlich hörbar stärker.
- [ ] Balance ganz nach links, dann nach rechts: Es klingt jeweils nur eine Seite.
- [ ] Android Auto: In den Einstellungen von Android Auto die Version mehrfach antippen und in den
  Entwicklereinstellungen „Unbekannte Quellen“ erlauben, falls AURA nicht aus dem Play Store kommt. Dann erscheint AURA
  im Auto; Listen mit Covern, Suche und „Spiele … auf AURA“ funktionieren, auch wenn die App vorher nicht offen war.
- [ ] Android-Widget hinzufügen: Es zeigt Cover und Titel, die Tasten wirken auch, wenn die App beendet ist, und der Text
  bleibt im hellen wie im dunklen Design lesbar.
- [ ] Player-Ansicht „Großes Cover“: Das Bild läuft nach unten weich aus, ohne harte Kante.
- [ ] App-Symbol gedrückt halten: „Weitermachen“, „Zufall“ und „Suche“ haben Symbole und funktionieren, auch wenn die
  App vorher beendet war. Danach über die letzten Apps zurückkehren: Es startet nichts von selbst.
- [ ] Bluetooth-Kopfhörer verbinden und im Equalizer „Eigener Klang“ einschalten: Der Name stimmt, die Einstellungen
  gelten nur dort und kommen beim nächsten Verbinden wieder.
- [ ] Bibliothek → Videos: Android fragt erst hier nach Zugriff. Ein Video läuft flüssig, auch in 4K, falls vorhanden.
- [ ] Video: Drehen, Bild im Bild, Gesten für Helligkeit und Lautstärke, Ton bei ausgeschaltetem Bildschirm.
- [ ] Einstellungen → Eigene Server: NAS oder ownCloud einrichten, Ordner öffnen, abspielen, vorspulen, einen Titel laden.
- [ ] Nextcloud im Browser anmelden und danach zu AURA zurückkehren: Der Server ist eingerichtet. Einen Ordner mit
      Unterordnern abspielen; Titel und Cover erscheinen, auch auf dem Sperrbildschirm.
- [ ] Einen Ordner der Cloud in die Bibliothek aufnehmen: Titel, Cover und Suche stimmen. App während des Einlesens
      beenden und neu öffnen: Es geht weiter. Im Flugmodus bleibt alles sichtbar.
- [ ] Beim Streamen kurz den Flugmodus einschalten: Danach geht es an derselben Stelle weiter.
      iOS fragt dabei nach dem lokalen Netzwerk.
- [ ] Auf zwei Geräten Synchronisation einschalten: Favorit und Playlist kommen auf dem anderen an.
- [ ] iOS: Einstellungen → Ordner hinzufügen, etwa von einem USB-Stick; nach dem Neustart der App ist er noch da.
- [ ] iOS 17 oder neuer: Widget hinzufügen. Die Tasten wirken auch, nachdem die App beendet wurde.
- [ ] CarPlay (nach Apples Freigabe): Listen, Cover und Wiedergabe, auch wenn die App auf dem iPhone nicht läuft.
- [ ] App-Sperre einschalten, App verlassen und zurückkehren: Es wird gefragt; im App-Umschalter ist nichts zu sehen.
- [ ] Titel in den Tresor kopieren, dort abspielen, spulen und exportieren. Auf dem Sperrbildschirm steht kein Titel.
- [ ] Eine Kopie über „Vom Gerät löschen“ löschen: Android fragt nach, danach ist sie weg.
- [ ] Zwei aufeinanderfolgende Albumtitel gehen ohne Pause und ohne Blende ineinander über.
- [ ] Ein Album in einer einzigen FLAC-Datei mit eingebettetem Cuesheet erscheint als einzelne Titel, die lückenlos
  ineinander übergehen.
- [ ] Einstellungen → AURA unterstützen (nicht in der Version aus Google Play): Der Knopf öffnet die Seite auf Ko-fi im Browser.
- [ ] Nur Version aus Google Play, mit einem Konto für Lizenztests: Die Beträge erscheinen mit Preis und Währung, und es gibt
  keinen Verweis auf Ko-fi. Zahlen, Abbrechen und eine Karte, die abgelehnt wird, melden sich richtig; derselbe Betrag
  geht zweimal nacheinander. Mit der langsamen Testkarte die App vor der Bestätigung beenden und danach neu öffnen: In der
  Play Console ist die Zahlung einige Minuten später nicht erstattet.
- [ ] Der Songtext eines Titels mit eingebettetem Text wird angezeigt.

## Melden

Für jeden Fehler genügen: Gerät und Android-Version, die Nummer des Prüfpunkts, was passiert ist und was stattdessen
passieren sollte. Bei Problemen mit einer Datei hilft auch deren Format.
