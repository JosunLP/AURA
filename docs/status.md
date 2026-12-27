# Umsetzungsstand

Bezug: Projektplan „AURA“, Kapitel 1 bis 22.

## Umgesetzt

| Kapitel | Funktion |
|---|---|
| 2 | Bedienmodi Einfach, Standard, Experte |
| 3 | P0-Formate, Hintergrundwiedergabe, Gapless, Warteschlange, Wiederholen, Tempo ohne Tonhöhenänderung, Sleep-Timer mit Ausblenden, ReplayGain, Fortsetzen nach Neustart, reiner und intelligenter Zufall |
| 4 | 10-Band-Equalizer mit Presets und automatischer Pegelkorrektur, Anzeige des tatsächlichen Audiopfads |
| 6 | Inkrementeller Scan mit Erkennung verschobener Dateien, Alben, Künstler, Genres, Ordner, Hörbücher und Podcasts |
| 7 | Fehlertolerante Suche, eigene und intelligente Playlists mit visuellem Regel-Editor, automatische Mixe |
| 8–10 | Themes Hell, Dunkel, AMOLED; Navigation, Mini-Player, Now Playing, Quer- und Tablet-Layout |
| 11 | Erster Start ohne Einrichtung |
| 12 | Beschriftungen für Screenreader, 48-dp-Flächen, Kontrast und doppelte Schriftgröße automatisch getestet |
| 13 | Privater Modus, Verlauf löschen, minimale Berechtigungen, keine Internetberechtigung |
| 20 | Fortschritt je Datei, Rücksprung nach Pausen, 15 s zurück / 30 s vor, echte Restzeit |
| 22 | Export und Import von Playlists, Favoriten, Verlauf und Einstellungen |

## Offen

- **Vor einer Beta:** Test auf echten Geräten (Akku, Bluetooth, Unterbrechungen, Speicher), Signierung, App-Icon,
  Lizenzprüfung für libmpv/FFmpeg.
- **Wiedergabe:** Crossfade, A-B-Wiederholung, Lesezeichen, Kapitel, CUE, Songtexte, Stille überspringen.
- **Audio:** parametrischer und 31-Band-Equalizer (der Kern kann beides, die Oberfläche fehlt), Balance, Geräteprofile.
- **Bibliothek:** Tag-Editor, Duplikate, weitere Ordner und SD-Karten unter iOS bzw. ohne MediaStore.
- **Video** (Kapitel 5).
- **System:** Widgets, Android Auto, CarPlay, Kurzbefehle, „Öffnen mit“, Cover auf dem Sperrbildschirm.
- **Design:** dynamische Coverfarben, hoher Kontrast, eigene Akzentfarben, weitere Player-Layouts, Waveform, Visualizer.
- **Sicherheit:** App-Sperre, Tresor, SBOM.
- **Später:** lokale Analyse (BPM, Ähnlichkeit), Synchronisation, WebDAV, SMB.

## Performance

Gemessen wurde bisher nur auf einem Entwicklungsrechner, nicht auf Referenzgeräten: Die Suche in 100.000 Titeln braucht
im 95. Perzentil rund 6 ms (Ziel < 150 ms). Alle übrigen Zielwerte aus Kapitel 18 sind noch nicht gemessen.
