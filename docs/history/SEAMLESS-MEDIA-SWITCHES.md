# Untersuchung nahtloser Medienwechsel (Arbeitsauftrag 25e)

> Stand der Untersuchung vom 2026-12-05. Sie hat keinen Produktcode geändert und
> ist keine geltende Regel. Die beschriebenen Erweiterungen sind nicht umgesetzt
> und brauchen eigene Arbeitsaufträge. Das geltende Verhalten steht in der
> [Architektur](../ARCHITECTURE.md#apply-outcomes).

## Ausgangslage und Ursache

Beim ersten Aktivieren einer Playlist und beim Wechsel auf ein noch nicht
aufbereitetes Video verschwindet das alte Wallpaper, während der Aufbereitung ist
der Schreibtischhintergrund sichtbar.

- Video, GIF und HTML laufen über den ursprünglichen Anwendungsweg: erst alle
  Player stoppen, dann aufbereiten, dann neu aufbauen. Das gilt seit der ersten
  Quellveröffentlichung 0.5.0, deren Dokumentation ausdrücklich keinen nahtlosen
  Übergang zusagte.
- Mit `f573882` kamen Übergänge nur für Bilder und WSS-Szenen hinzu. Sie erzeugen
  vorab ein Standbild; für Video, GIF und HTML meldet der Renderer keine
  Bereitschaft.
- Ein dokumentierter technischer Grund, eine Ressourcengrenze oder eine
  Fehlerkorrektur, die das sofortige Entfernen verlangt, wurde nicht gefunden.
- Die Videoaufbereitung braucht nur Datei und Qualitätsprofil. Erst die
  Reihenfolge in der Mediathek koppelt sie an das Entfernen der alten Player.

## Messungen

M4 Max mit 36 GB, macOS 27.2.1, Netzbetrieb, Profil Ausgewogen. Quelle waren
künstliche Videos (3840 × 2160, 60 FPS, 2 Minuten), je drei Durchläufe, laufendes
Wallpaper in einem Testfenster mit 1920 × 1080 Pixeln, eigene temporäre
Cache-Ordner. Die temporären Messsonden sind entfernt.

| Aufbereitung neben | Dauer | Prozess-CPU vorher → währenddessen | Footprint vorher → Spitze | Laufende Wiedergabe |
| --- | --- | --- | --- | --- |
| nichts | 14,9–15,0 s | 1 % → 29–30 % | 15–31 → 233–248 MB | entfällt |
| statisches Bild | 14,9–15,0 s | 1 % → 30 % | 42–47 → 259–264 MB | entfällt |
| animierte WSS-Szene | 15,0 s | 6–7 % → 33 % | 258–261 → 475–478 MB | 30,0 → 30,0 Bilder/s |
| laufendes Video | 14,9 s | 4 % → 30–31 % | 30–32 → 247–248 MB | 29,9–30,1 → 30,0 Bilder/s |

- Zusätzlich während der Aufbereitung: rund 215 MB Prozess-Footprint, bis 278 MB
  Metal-Zuteilung im Prozess, etwa ein Drittel CPU-Kern in der App und etwa ein
  Drittel im Encoder-Hilfsprozess. Danach fällt der Footprint wieder.
- Längster Bildabstand beim laufenden Video: 35–43 ms ohne, 42–52 ms mit
  Aufbereitung. Ein 10-ms-Taktgeber auf dem Hauptthread lag höchstens bei 20 ms.
- Systemweite GPU-Auslastung 0–18 % ohne erkennbaren Zusammenhang; die Media
  Engine wurde nicht gemessen.
- Je Kopie etwa 5 MB geschrieben; eine vorhandene Kopie ist in 1–2 ms gefunden.

| Umschalten bei vorhandener Datei | Zeit bis bereit |
| --- | --- |
| Video, auch in einem nicht eingeblendeten Fenster | 24–49 ms, erster kalter Start 100 ms |
| GIF mit 3200 Pixeln, erstes Bild | 68–71 ms |
| HTML-Testseite, Laden abgeschlossen | 78–83 ms, erster Start 229 ms |

Zwei Wallpaper gleichzeitig kosteten beim Umschalten im App-Prozess kaum
zusätzlichen Footprint (Video zu Video 91 → 92 MB, Szene zu Video 321 → 322 MB,
Bild zu Video 106 → 106 MB).

Grenzen: Die künstlichen Videos sind stark komprimierbar, reale Aufnahmen ergeben
größere Kopien; Dauer und Bedarf hängen von Datei, Profil und Hardware ab. Der
Speicher der Decoder-Hilfsprozesse ist nicht enthalten. „Laden abgeschlossen"
garantiert bei HTML noch kein gezeichnetes erstes Bild.

## Empfehlung

Beides gilt in 0.9.1 als machbar, als zwei getrennte Arbeitsaufträge.

### A: vollständiger Medienübergang

Alte Renderer behalten, neue verdeckt vorbereiten, erst bei Bereitschaft
übernehmen. Bloßes Vorziehen der Aufbereitung ließe eine kurze schwarze Phase.
Eine separate Wiederherstellung beim Beenden einer aktiven Playlist entfällt.

- Bereitschaft für Video (Bildebene darstellbereit), GIF (erstes Bild) und HTML
  (zusätzliche Prüfung des ersten Bildes nötig).
- Eine Pause während der Vorbereitung muss die Anfrage behalten und danach neu
  vorbereiten. Laut Quellcode geht eine manuell gewählte Bild- oder Szenenwahl
  heute durch eine Pause während des Übergangs verloren.
- Ein Profilwechsel während der Videoaufbereitung erstellt die Kopie neu, ohne
  die Anfrage zu beenden; Bildrate und Auflösung bleiben wie bisher.
- Ein Anzeigenwechsel darf bei HTML als altem Wallpaper den laufenden Übergang
  nicht durch den Neuaufbau beenden.
- Beim Start, nach Stoppen und nach bereits freigegebenen Renderern gibt es kein
  altes Wallpaper. HTML wird bei Pause weiterhin entladen, Stoppen entfernt alles.
- Betroffen sind die Regeln aus 25b–25d, die Videobereinigung und das Beenden der
  App. Während der Vorbereitung laufen altes Wallpaper und Aufbereitung zugleich.

### B: nächstes Playlist-Video vorbereiten

Nur die Cache-Kopie des unmittelbar nächsten Videos, direkt nach Übernahme des
aktuellen, höchstens ein Auftrag, kein zweiter Player. Bei Zufallswiedergabe wird
der nächste Eintrag vorgemerkt und erst bei Übernahme verbraucht.

| Zum Wechselzeitpunkt | Verhalten |
| --- | --- |
| fertig | normaler Wechsel mit der Kopie |
| läuft noch | auf denselben Auftrag warten; kein Aufholen, kein Überspringen, Intervall ab Übernahme |
| fehlgeschlagen | genau ein normaler Versuch, danach wie heute Ende mit Meldung |
| ungültig geworden | verwerfen und den neuen nächsten Eintrag vorbereiten |

| Ereignis | Vorbereitung |
| --- | --- |
| Mitglieder, Reihenfolge oder Modus geändert | nächsten Eintrag neu bestimmen, bei Abweichung neu beginnen |
| Intervall, Bildrate, Szenenauflösung geändert | weiterlaufen |
| Qualitätsprofil geändert | mit neuem Profil neu beginnen |
| Pause, Ruhezustand, Anzeigenverlust, kritischer Speicherdruck | abbrechen, später neu beginnen |
| manuelles Anwenden, andere Playlist, Beenden der Playlist, Stoppen, App beenden | abbrechen; beim App-Ende temporäre Ordner abwarten |
| Wallpaper gelöscht | vor dem Entfernen der Datei abbrechen |
| Video-Cache leeren | abbrechen, leeren, erst nach dem nächsten Wechsel neu beginnen |
| Sicherung oder Wiederherstellung | abbrechen und abwarten |

Die Cache-Grenze von 1 GB bleibt; die vorbereitete Kopie braucht denselben Schutz
vor dem Aufräumen wie eine benutzte. Cache-Schlüssel, Veröffentlichung, Abbruch
und Bereinigung bleiben, neu wäre eine kleine gemeinsame Verwaltung des laufenden
Auftrags. Bei Intervallen unter der Aufbereitungsdauer wartet nur der erste
Durchlauf, das alte Wallpaper läuft mit A weiter.

## Offen

- Umsetzung von A und B einschließlich Tests und manueller Abnahme.
- Unabhängig davon vor der abschließenden 0.9.1-CI: die HEIC-Prüfung unter
  macOS 26 laut [Projektstand](../../PROJECT.md#version-091).
