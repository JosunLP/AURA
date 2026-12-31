# Architektur

## Datenfluss

```text
MediaSource ──scan──▶ LibraryRepository (SQLite) ──streams──▶ Provider ──▶ UI
                              ▲                                  │
                              └── Hörverlauf, Position ── PlaybackController ◀── Befehle (UI, Sperrbildschirm)
                                                                 │
                                                            PlayerEngine (libmpv)
```

Daten fließen in eine Richtung. Die Oberfläche liest unveränderliche Momentaufnahmen und ruft Befehle auf; auf die
Datenbank greift nur `LibraryRepository` zu.

## Entscheidungen

**Flutter statt nativer Oberflächen mit Kotlin Multiplatform.** Abweichend vom Projektplan, auf Wunsch des Auftraggebers.
Eine Codebasis statt zwei. Der Kern bleibt ein eigenes Paket ohne Flutter, damit er schnell testbar und die Oberfläche
austauschbar ist.

**libmpv (`media_kit`) als Engine.** Die Systemplayer unterscheiden sich: AVPlayer spielt weder Ogg Vorbis noch Opus. Mit
libmpv verhalten sich Formate, Gapless, ReplayGain und Equalizer überall gleich. Preis: eine größere App und
LGPL-Pflichten. `PlayerEngine` hält die Engine austauschbar.

**Die Engine kennt nur den aktuellen und den nächsten Titel.** Das genügt für lückenlose Übergänge. Warteschlangen mit
100.000 Einträgen kosten dadurch nichts, und ihre Logik lässt sich ohne Player testen.

**Suche im Arbeitsspeicher statt SQLite-Volltext.** Der Index versteht Umlautvarianten (Müller, Mueller, muller) und
Tippfehler. Er wird im Hintergrund-Isolate gebaut.

**Verschwundene Dateien werden markiert, nicht gelöscht.** Eine entnommene SD-Karte oder eine entzogene Berechtigung darf
keine Playlist zerstören. Verschobene Dateien werden an Name, Größe und Länge erkannt, aber nur, wenn das eindeutig ist.

**Der Equalizer senkt den Pegel um seine eigene Anhebung.** So kann er nicht übersteuern. Neutrale Bänder und ein
ausgeschalteter Equalizer erzeugen gar keinen Filter.

**Überblenden mit zwei Playern.** `CrossfadeEngine` legt sich um den eigentlichen Player und öffnet einen zweiten erst,
wenn ein Übergang überblendet werden soll. Alle anderen Übergänge bleiben bei einem einzigen Player und damit lückenlos.
Ob überblendet wird, entscheidet der `PlaybackController`: nie zwischen aufeinanderfolgenden Titeln eines Albums und nie
bei Hörbüchern und Podcasts.

**Titel aus CUE-Dateien.** Ein Album in einer Datei ersetzt der Scan durch seine Titel (`withCueTracks`): eigene Einträge
mit dem Pfad `Datei#Nummer`, Anfang und Länge. Abgespielt werden sie als Ausschnitte über mpvs `edl://`. Für alles
andere sind es gewöhnliche Dateien, und der Übergang ist lückenlos. Verschwindet die CUE-Datei, kehrt der Eintrag für die
ganze Datei samt Favorit und Verlauf zurück.

**Alben erkennt `findAlbums` aus Tags und Ordnern zusammen.** Tags allein genügen nicht: CDs haben eigene Titel („X (CD 2)“)
oder Ordner, der Albumkünstler fehlt bei einzelnen Titeln oder heißt bei jedem anders, und manche Ordner haben gar keine
Tags. Ein Ordner, der nur ein Album enthält, gilt als starker Hinweis; widersprechen sich die Titelnummern, bleiben
gleichnamige Alben getrennt. Nummerierte Ordner ohne Tags werden zu Alben, Sammelordner wie „Download“ nicht. Im Zweifel
bleibt getrennt, was sich nicht belegen lässt: Ein Sampler, der ohne Albumkünstler auf Ordner je Interpret verteilt ist,
wird nicht zusammengefügt. An den Dateien ändert das nichts.

**Ein eigener Tag-Editor.** Er ändert Dateien der Nutzer und darf dabei nichts verlieren. Die Bibliothek, die beim Scannen
die Tags liest, verwirft beim Schreiben alles, was sie nicht kennt (Songtexte, ReplayGain, Kapitel). `copyWithTags`
ersetzt nur die gewählten Felder, kopiert den Rest Byte für Byte und lehnt Dateien mit unerwartetem Aufbau ab.
Geschrieben wird immer zuerst eine vollständige Kopie. In eigenen Ordnern ersetzt sie das Original in einem Schritt.
Android erlaubt nur das Überschreiben an Ort und Stelle; dort bleibt das Original aufgehoben, bis alles geschrieben ist,
und kehrt nach einem Abbruch zurück.

Tags in WAV- und AIFF-Dateien liest AURA selbst (`readRiffTags`), auch unter Android: Auf den Medienindex ist dafür kein
Verlass, und eine Änderung wäre sonst in der Bibliothek nicht zu sehen.

**Klanganalyse mit einem zweiten, stummen Player.** libmpv schreibt den Titel mono mit 11 kHz in eine temporäre Datei; so
klappt es auf jeder Plattform mit jedem Format. `analyzeSound` leitet daraus Wellenform, Tempo, Merkmale für die
Ähnlichkeit und die Balken des Visualizers ab. Der Visualizer zeigt also den Titel selbst und braucht kein Mikrofon;
Equalizer und Lautstärke sind darin nicht enthalten. Für den laufenden Titel geschieht das nur, wenn eine Ansicht es
zeigt, für die ganze Bibliothek nur auf Wunsch. Titel über 20 Minuten bleiben außen vor.

**iOS ohne Fenster.** Widget und CarPlay können die App starten, ohne dass sie auf dem iPhone zu sehen ist. Deshalb gehört
die Flutter-Engine dem `AppDelegate` und nicht dem Fenster. CarPlay zeigt dieselben Listen wie Android Auto; beide
kommen aus `car_library.dart`. Das Widget liest einen kleinen Zustand aus dem gemeinsamen Ordner der App-Gruppe
`group.app.aura.player`; seine Tasten laufen als `AudioPlaybackIntent` in der App.

**Videos sind Einträge wie alle anderen.** Sie laufen durch dieselbe Warteschlange und dieselbe Engine; der Player zeigt
nur zusätzlich ein Bild (`VideoPlayback`). Dadurch gelten Sleep-Timer, Lesezeichen, Fortsetzen und Sperrbildschirm ohne
eigenen Code. Bilder werden nur dekodiert, solange sie jemand sieht. In Mixen und intelligenten Playlists kommen Videos
nicht vor. Android fragt für sie eine eigene Berechtigung ab, und zwar erst im Bereich „Videos“.

**Tresor.** Der Tresor enthält eigene, verschlüsselte Kopien; die Originale bleiben, wo sie sind, bis die Nutzer sie
selbst löschen. Verschlüsselt wird mit ChaCha20-Poly1305 aus dem Paket `cryptography`, in Blöcken, damit ein Titel ab
jeder Stelle spielen kann (Format: `lib/security/vault.dart`). Der Schlüssel liegt im Schlüsselspeicher des Systems und
verlässt das Gerät nicht. Beim Abspielen entsteht keine lesbare Datei: `LocalStreams` reicht den Inhalt über eine
Verbindung an libmpv, die nur auf dem Gerät selbst und nur unter einer zufälligen Adresse antwortet. Grenzen: Wer das
entsperrte Gerät in der Hand hält, während etwas aus dem Tresor läuft, sieht in der App dessen Titel; Sperrbildschirm und
Widget nennen ihn nicht. Beim Hinzufügen und Exportieren gibt es kurz eine lesbare Kopie im privaten Ordner der App.

**Tempo je Art.** Sprache hat ein eigenes, gespeichertes Tempo; Musik und Videos beginnen nach jedem Start der App normal.
Der `PlaybackController` stellt es bei jedem Titelwechsel ein, damit ein schnelles Hörbuch nicht die Musik danach
beschleunigt.

**Zufällige Mixe hängen vom Tag ab.** Mixe werden bei jeder Änderung am Hörverlauf neu berechnet, bei Hörbüchern alle zehn
Sekunden. Ihre Reihenfolge folgt deshalb nur aus Titel und Datum, sonst sprängen die Einträge unter dem Finger.

**Eigene Server.** `RemoteFolder` ist, was AURA von einem Server braucht: auflisten, ab einer Stelle lesen, eine kleine
Datei ersetzen. WebDAV und SMB 2 sind selbst geschrieben (`lib/network`), da es für Dart kein ausgereiftes Paket für SMB
gibt und der nötige Ausschnitt klein ist. SMB 1 fehlt absichtlich; alle SMB-Nachrichten sind signiert, aber nicht
verschlüsselt. Abgespielt wird über `LocalStreams`, wie beim Tresor: libmpv selbst sieht weder Adresse noch Passwort.
Weiterleitungen folgt AURA nicht, damit ein Server das Passwort nicht woandershin lenken kann. Unbekannte Zertifikate
gelten nur, wenn jemand ihren Fingerabdruck bestätigt hat, und nur genau dieses eine.

**Nextcloud und ownCloud.** `WebCloud` findet zur Adresse aus dem Browser die Cloud (`status.php`) und den Ordner des
Kontos; danach sind beide ein `WebDavFolder` wie jeder andere. Bei Nextcloud läuft die Anmeldung über Login Flow v2 im
Browser und endet mit einem App-Passwort. Die Adressen, die der Server dabei nennt, gelten nur mit ihrem Pfad: Hinter einem
Proxy sind sie oft falsch, und das Passwort bleibt so beim eingegebenen Server. Name und Passwort schickt AURA Clouds
ungefragt, da Infinite Scale zuerst nach `Bearer` fragt und Darts `HttpClient` nur die erste Frage beachtet. ownCloud meldet
Apps im Browser nur über eine eigens registrierte Kennung an, daher dort App-Passwörter.

**Tags vom Server.** Für Titel und Cover holt `readRemoteDetails` nur die Teile einer Datei, in denen Tags stehen, meist
128 KB und das Cover, und setzt daraus eine kleine gültige Datei zusammen. Für die Bibliothek bleibt
das Cover weg; das sind je Titel rund 30 KB.

**Server-Ordner in der Bibliothek.** `RemoteLibrary` gleicht jeden aufgenommenen Ordner für sich ab (`applyScan` mit
`within`), damit sich Gerät und Server nicht gegenseitig die Titel wegnehmen. Neue Dateien stehen sofort mit ihrem
Dateinamen da und sind als `isUnread` markiert, bis ihre Tags gelesen sind; so geht es nach einem Abbruch dort weiter.
Eine Nextcloud nennt alle Dateien auf eine Anfrage (`find`, WebDAV `SEARCH`); nur externe Speicher, die direkt in dem
Ordner eingebunden sind oder in denen er liegt, sieht AURA selbst durch, da die Cloud dort nicht alles kennen muss.
Tiefer eingebundene erkennt es nicht; von dort kommt nur, was die Cloud schon kennt. Bei allen anderen Servern geht es
Ordner für Ordner, und beim ersten Mal erscheinen die Titel schon währenddessen. Was in einem Ordner war, der sich nicht
öffnen lässt, bleibt; fällt der Server beim Auflisten ganz aus, bleibt ein schon einmal vollständig gelesener Ordner,
wie er war, und bei anderen bleibt stehen, was bis dahin gefunden ist. Eine vollständige Liste gilt, auch wenn danach
das Lesen der Tags scheitert. Kann das Gerät nichts speichern (`RemoteProblem.storage`), bleiben die übrigen Dateien
`isUnread`. In der Datenbank steht nur der Ort (`server:<id>/…`), nie eine Adresse zum Abspielen: Die vergibt
`RemoteStreams` erst bei Bedarf. Tag-Editor, Tresor, Löschen, Klanganalyse und die Liste doppelter Titel lassen solche
Dateien aus. Cover liegen im Cache der App, höchstens 150 MB, je Album eines.

**Versionen auf dem Server.** Damit kein Gerät ein anderes überschreibt, speichert AURA nur, wenn die Datei noch die
gelesene Version hat (`If-Match`). Komprimiert ein Webserver die Antwort, ändert er die Kennung und erkennt sie danach nicht
wieder. AURA holt solche Dateien deshalb unkomprimiert und entfernt den Zusatz, falls es ihn doch gibt.

**Synchronisation.** Alle Geräte teilen sich `AURA/sync.json` auf einem eigenen Server. Jedes merkt sich den letzten
gemeinsamen Stand und führt damit zusammen, was seitdem hier und dort geschah (`SyncData.merge`): Wiedergaben werden
addiert, bei Positionen zählt, wer zuletzt gehört hat, Playlists behalten Titel, die es nur auf anderen Geräten gibt.
Dateien erkennt AURA an Interpret, Album, Titel und Nummer, da die Pfade verschieden sind. Welche davon beim letzten Mal
auf diesem Gerät fehlten, steht im gemerkten Stand (`absent`): Tauchen sie später auf, bekommen sie die Angaben der
anderen, statt dass deren Fehlen als Löschen gilt. Kommt ein anderes Gerät
dazwischen, beginnt der Abgleich neu, statt etwas zu überschreiben. App-Sperre, privater Modus und Klang je Gerät bleiben
auf dem Gerät.

**Freiwillige Unterstützung ohne Gegenleistung.** `Support` kennt zwei Wege, und der Build legt fest, welcher gilt: Mit
`-P store=play` übernimmt `src/play` mit Googles Abrechnung, sonst nennt `src/other` eine Seite für den Browser. Googles
Regeln verbieten in der Play-Version den Verweis auf andere Zahlungswege; umgekehrt sollen die freien Versionen nichts
Unfreies von Google enthalten. Deshalb erkennt die App das nicht erst zur Laufzeit. Käufe verbraucht AURA sofort, damit sie
sich wiederholen lassen, und merkt sich nicht, wer etwas gegeben hat. Ein Test achtet darauf, dass außer den Einstellungen
nichts davon weiß. Unbestätigte Zahlungen erstattet Google nach drei Tagen; darum steht auf dem Gerät, solange eine offen
ist, und nur dann meldet sich AURA beim Start bei Google Play. Googles Bibliothek würde außerdem Berichte über ihre Nutzung
senden. Das Manifest entfernt den Eintrag, über den sie ihren Empfänger findet.

## Datenschutz

- AURA verbindet sich **nur mit Servern, die jemand selbst eingerichtet hat**, und in der Play-Version mit
  Google Play, wenn jemand die Seite zum Unterstützen öffnet oder eine Zahlung noch offen sein kann. Ein Test startet die App ohne Server und
  scheitert, sobald sie irgendeine Verbindung versucht. Seit es diese Funktionen gibt, braucht die App unter Android die
  Internetberechtigung; die CI vergleicht alle Berechtigungen des fertigen Pakets mit `.github/permissions.txt`.
- Mediendateien können sich als Playlist tarnen und auf Internetadressen verweisen, denen libmpv folgen würde. AURA
  verbietet libmpv deshalb je Datei, Verweisen zu folgen. Ein Test spielt solche Dateien ab und horcht, ob jemand fragt.
- Die App-Sperre schützt die Oberfläche, nicht die Dateien; das sagt auch der Text in den Einstellungen.
- Cloud-Sicherungen der App-Daten durch Android sind ausgeschlossen.
- Im privaten Modus werden Verlauf, Positionen und Warteschlange nicht gespeichert, und der Sperrbildschirm nennt keinen
  Titel. Bewusste Eingaben wie Favoriten werden weiterhin gespeichert.
- Der Dienst von `audio_service`, der die Bibliothek für Android Auto auflistet, würde jeder App auf dem Gerät
  antworten. Er ist deshalb nicht erreichbar; davor steht `CarLibrary.kt` und prüft die Signatur des Aufrufers. Ein Test
  auf dem Emulator versucht den Zugriff mit einer fremden App. Für die Cover (`Covers.kt`) gilt dasselbe.
- Tags, Cover und Sicherungsdateien gelten als nicht vertrauenswürdig: Fehler darin dürfen weder den Scan abbrechen noch
  Daten verändern.
