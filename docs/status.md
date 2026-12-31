# Umsetzungsstand

Bezug: Projektplan „AURA“, Kapitel 1 bis 22.

## Umgesetzt

| Kapitel | Funktion |
|---|---|
| 2 | Bedienmodi Einfach, Standard, Experte |
| 3 | P0-Formate, Hintergrundwiedergabe, Gapless, Crossfade, Warteschlange, Wiederholen, Tempo ohne Tonhöhenänderung (für Hörbücher und Podcasts eigens gemerkt), Sleep-Timer mit Ausblenden, bis zum Kapitelende und verlängerbar, ReplayGain, Fortsetzen nach Neustart, reiner und intelligenter Zufall, Kapitel, CUE-Dateien und eingebettete Cuesheets, deren Titel ab 10 Minuten Gesamtlänge als eigene Einträge in der Bibliothek stehen, Lesezeichen, A-B-Wiederholung, „Öffnen mit“ unter Android und iOS, Songtexte aus Tags und LRC-Dateien, mitlaufend, wenn sie Zeitangaben enthalten |
| 4 | Equalizer mit 10 Bändern und Presets, mit 31 Bändern und parametrisch (Expertenmodus), automatische Pegelkorrektur, Balance, Mono, eigener Klang je Kopfhörer oder Lautsprecher, Anzeige des tatsächlichen Audiopfads |
| 5 | Videos (MP4, MKV, MOV, WebM, AVI, MPEG, TS, FLV) in derselben Warteschlange wie Musik, mit Ton im Hintergrund, Fortsetzen, Kapiteln, mehreren Ton- und Untertitelspuren, Untertiteln aus Dateien, Verzögerung für beide, Zoom, Drehen, Bildschirmsperre, Bild im Bild (Android) und Gesten, die sich abschalten lassen |
| 6 | Inkrementeller Scan mit Erkennung verschobener Dateien, Alben, Künstler, Genres, Ordner, Hörbücher und Podcasts, Tag-Editor für MP3, FLAC, M4A/M4B, Ogg Vorbis, Opus, WAV und AIFF (einzeln und je Album, mit Cover), Liste doppelter Titel, Löschen von Dateien nach Rückfrage |
| 6 | Albumerkennung über mehrere CDs, Sampler, uneinheitliche und fehlende Tags hinweg; Sortierung, Cover-Raster, Schnellscrollen mit Buchstaben, Mehrfachauswahl, Alben auf der Seite des Künstlers |
| 7 | Fehlertolerante Suche nach Titeln, Alben, Künstlern und Playlists, eigene Playlists mit freier Reihenfolge und intelligente mit visuellem Regel-Editor, automatische Mixe |
| – | Deutsch, Englisch und Schwedisch; Englisch für alle anderen Gerätesprachen; Sprachwahl in der App |
| 8–10 | Themes Hell, Dunkel, AMOLED, hoher Kontrast (auch über die Systemeinstellung), fünf Akzentfarben und eine frei wählbare, Player in den Farben des Covers; Navigation, Mini-Player, Now Playing in acht Ansichten (Klassisch, Großes Cover, Kompakt, Wellenform, Audiophil, Retro, Minimalistisch, Unterwegs mit großen Tasten), abschaltbarer Visualizer, Wischgesten für Titelwechsel, Öffnen und Schließen, Quer- und Tablet-Layout |
| 7, 13 | Hörstatistik aus den ohnehin geführten Zählern: meistgespielte Künstler, Alben und Titel |
| 7, 16 | Lokale Klanganalyse auf Wunsch: Tempo, ähnliche Titel; keine Arbeit im Hintergrund, nichts verlässt das Gerät |
| 9 | Schnellaktionen am App-Symbol: Weitermachen, Zufall, Suche |
| 19 | Android Auto: Mixe, Playlists, Bibliothek, Hörbücher, Cover, Suche und Sprachbefehle; auf die Bibliothek zugreifen dürfen nur Android Auto, der Google Assistant und das System selbst |
| 9, 19 | Android: Widget für den Startbildschirm mit Cover, Titel und Tasten; im privaten Modus ohne Titel |
| 9, 19 | iOS: Widget mit Tasten (ab iOS 17) und CarPlay mit denselben Listen wie Android Auto |
| 6 | Weitere Ordner: unter Android findet das System auch die auf SD-Karten, unter iOS lassen sich Ordner hinzufügen, etwa von einem USB-Stick |
| 11 | Erster Start ohne Einrichtung |
| 12 | Beschriftungen für Screenreader, 48-dp-Flächen, Kontrast und doppelte Schriftgröße automatisch getestet |
| 13 | App-Sperre mit Gesicht, Fingerabdruck oder Gerätecode, verdeckte Vorschau im App-Umschalter, Tresor mit verschlüsselten Kopien samt Import und Export |
| 13 | Privater Modus, Verlauf löschen, minimale Berechtigungen; Verbindungen nur zu Servern, die jemand selbst eingerichtet hat |
| 13 | SBOM, Prüfsummen und Herkunftsnachweis je Release, Datenschutzerklärung in der App |
| 20 | Fortschritt je Datei, Rücksprung nach Pausen, angefangene Hörbücher auf der Startseite, 15 s zurück / 30 s vor, echte Restzeit |
| 22 | Eigene Server: Nextcloud (Anmeldung im Browser) und ownCloud, WebDAV und SMB 2 (Windows-Freigaben): durchsuchen, abspielen, auf das Gerät laden und ganze Ordner in die Bibliothek aufnehmen, samt Suche, Playlists und Mixen; Synchronisation von Favoriten, Bewertungen, Playlists, Lesezeichen, Verlauf, Positionen und Einstellungen über eine Datei auf dem eigenen Server |
| – | Freiwillige Unterstützung ohne Gegenleistung: über Google Play in der Version von dort, sonst über Ko-fi im Browser |
| 22 | Export und Import von Playlists, Lesezeichen, Favoriten, Verlauf und Einstellungen |

## Offen

- **Release:** Test auf echten Geräten (Akku, Bluetooth, Unterbrechungen, Speicher), eigener Signaturschlüssel,
  Einrichtung bei Google Play; siehe [release.md](release.md).
- **Wiedergabe:** CUE-Dateien neben der Musik ab Android 10; das System zeigt sie Apps nicht, dort wirken nur eingebettete Cuesheets (FLAC, Ogg). Stille zu überspringen ist mit den fertigen Bibliotheken von media_kit nicht möglich: Sie enthalten
  für Android und iOS von den Klangfiltern aus FFmpeg nur `equalizer`. Nötig wäre ein eigener Build von libmpv.
- **Audio:** Sind unter Android mehrere Geräte zugleich verbunden, rät AURA, welches spielt (Bluetooth vor Kabel vor
  Lautsprecher).
- **Video:** Bild im Bild unter iOS (das ginge nur mit dem Systemplayer), Vorschaubilder beim Spulen; HDR und 4K sind
  ungeprüft.
- **System:** CarPlay und das iOS-Widget sind programmiert und werden in der CI gebaut, aber noch nie benutzt worden.
  CarPlay braucht außerdem eine Freigabe von Apple. Das Cover auf dem Sperrbildschirm ist
  eingebaut, aber noch auf keinem Gerät gesehen worden.
- **Netzwerk:** SMB 3 und dessen Verschlüsselung; Songtexte, CUE-Dateien
  und einzelne Coverdateien (`cover.jpg`) von dort; derselbe Titel auf Gerät und Server erscheint doppelt; Cover von dort
  in Android Auto; Anmeldung bei ownCloud im Browser. Von Hand getestet gegen Nextcloud 35, ownCloud 10.16 und
  Infinite Scale 9 in Containern, in der CI gegen Samba und nachgebaute Server, noch nicht gegen echte NAS-Geräte.

## Performance

Gemessen wurde bisher nur auf einem Entwicklungsrechner (Linux, Release-Build, 4 Kerne, ohne Grafikkarte) mit kurzen
MP3-Dateien. Die Werte zeigen, dass nichts aus dem Ruder läuft; ob die Ziele aus Kapitel 18 erreicht sind, zeigen erst
echte Geräte.

| | 10.000 Titel | 100.000 Titel |
|---|---:|---:|
| Erster Scan | 2,4 s | 12,8 s |
| Start bis zur Oberfläche | 0,6 s | 0,5 s |
| Start bis zum Ende des Abgleichs im Hintergrund | 1,2 s | 5,5 s |
| Arbeitsspeicher einschließlich der Grafikausgabe über den Prozessor | 360 MB | 500 MB |
| Rechenzeit im Leerlauf ohne Wiedergabe | keine messbar | keine messbar |

Mit 100.000 Titeln erscheint die Bibliothek nach etwa 2 s. Die Suche darin braucht im 95. Perzentil rund 6 ms
(Ziel < 150 ms). Der Speicher liegt über dem Ziel von 180 MB, ist wegen der Grafikausgabe aber nicht vergleichbar.
