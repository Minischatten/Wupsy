# Untersuchung nahtloser Medienwechsel (Arbeitsauftrag 25e)

> Untersuchung vom 2026-12-05, die selbst keinen Produktcode geändert hat.
> Variante A ist mit Arbeitsauftrag 25f [umgesetzt](#umsetzung-von-a-25f) und
> [abgeschlossen](#abnahme-und-offene-beobachtungen); Variante B steht aus. Geltendes Verhalten
> steht in der [Architektur](../ARCHITECTURE.md#media-transitions).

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

## Umsetzung von A (25f)

Umgesetzt auf Basis `34df4e0` ohne zweite Übergangsarchitektur: der Weg für Bild
und Szene gilt jetzt für alle Formate. Die Bereitschaftskriterien und ihre
Grenzen stehen in der [Architektur](../ARCHITECTURE.md#media-transitions). Die in
25e beschriebene verlorene manuelle Wahl bei Pause ist behoben.

Geprüft mit simulierten Displays und künstlichen Dateien: alle 25 Kombinationen
aus alt und neu, Fehler ohne Wiederholung, Pausenwege, Abbruch vor und nach der
Bereitschaft, schnelle Wechsel, Profilwechsel während der Videoaufbereitung, zwei
Displays, Wiedergabeliste, Stoppen, App-Ende und kritischer Speicherdruck.

Messungen wie oben (M4 Max, 36 GB, Profil Ausgewogen, künstliche Videos
3840 × 2160, 60 FPS, 2 Minuten, ein Display mit 3840 × 2160 bei Skalierung 1),
im Testprozess, je ein Durchlauf pro Fenstergröße:

| Wechsel auf dem echten Desktop | Dauer | Footprint vorher → Spitze | Metal-Spitze | Altes Video |
| --- | --- | --- | --- | --- |
| Video → neues Video | 14,8 s | 52 → 279 MB | 291 MB | 30,0 Bilder/s, Abstand ≤ 37 ms |
| WSS-Szene → neues Video | 14,8 s | 344 → 571 MB | 321 MB | entfällt |
| Video → vorhandene Kopie | 0,11 s | 52 → 52 MB | 0 MB | entfällt |
| GIF → Web | 1,3 s | 59 → 59 MB | 0 MB | entfällt |

- Prozess-CPU während der Aufbereitung 36 bis 39 %, laufendes Video 7 bis 8 %.
- Längste Lücke eines Hauptthread-Taktgebers meist unter 30 ms, beim Anlegen
  einer Webansicht 62 bis 91 ms.
- Nach drei Runden mit je fünf Wechseln unveränderter Footprint (52 beziehungsweise
  74 MB), ein Renderer, keine Metal-Zuteilung auf Video, keine temporären Ordner.
- Im Testfenster mit 1920 × 1080 vergleichbare Werte (Aufbereitung 14,8 s, rund
  230 bis 290 MB zusätzlich).
- Einmal blieb die allererste Aufbereitung direkt nach dem Schreiben der
  Testquellen länger als 90 s ohne Ergebnis. Zwei gezielte Wiederholungen endeten
  nach je 15 s; die Ursache ist offen. Dieser Weg ohne vorhandenes Wallpaper wurde
  durch 25f nicht geändert.
- Die Webzeit von 1,3 s entsteht auf dem verdeckten Desktop durch das Warten auf
  Animationsbilder.

Nicht gemessen: Decoder- und Encoder-Hilfsprozesse, systemweite GPU-Last und die
tatsächlich auf dem Bildschirm sichtbare Bildfolge beim Übernehmen.

## Abnahme und offene Beobachtungen

A ist am 2026-12-05 anhand von Bericht, automatisierten Prüfungen und manueller
Abnahme akzeptiert und abgeschlossen. Das bisherige Wallpaper bleibt während der
ersten Videoaufbereitung sichtbar, auch zwischen den Einträgen einer
Wiedergabeliste mit noch nicht aufbereiteten Videos. Die Verzögerung im ersten
Durchlauf gehört zum Umfang von A und ist Gegenstand von B (Arbeitsauftrag 25g).

Der vorübergehende Mehrbedarf während der Videoaufbereitung betrug auf dem
Desktop rund 227 MB Prozess-Footprint (52 → 279 MB, neben einer Szene
344 → 571 MB), Metal-Spitzen von 291 bis 321 MB und 36 bis 39 % Prozess-CPU.

Offen beobachtet:

- Die oben genannte erste Videoaufbereitung, die über 90 s ohne Ergebnis blieb.
  Die Ursache ist nicht geklärt.
- Während der Umsetzung schlugen in einem nicht strengen Lauf auf dem M4 Max zwei
  Prüfungen von `testScenePresentationWithDesktopWindowCover`
  (`RendererReadinessTests`) fehl: Die vorgeschaltete Metal-Probe hatte die
  Darstellung bestätigt, das sichtbare WSS-Testfenster zählte danach aber keine
  bestätigte Darstellung und lieferte keine Darstellungsrate. Spätere Läufe,
  auch streng, bestanden ohne Änderung an diesem Test. Die Ursache ist nicht
  geklärt; mit dem Ausgangsstand `34df4e0` wurde der Fehlschlag nicht verglichen.

Prüfgrenzen: Mehrere physische kabelgebundene Displays, Display-Verlust und
Ruhezustand sind in den automatisierten Tests nur simuliert, macOS 14 und 15 sind
praktisch ungeprüft. Bereitschaft belegt kein Bild auf dem Bildschirm.

## Vorgemerkter README-Text

Erst bei der Release-Vorbereitung in den Absatz zur Wiedergabe übernehmen, anstelle
des Satzes zu geeigneten Bild- und WSS-Wechseln.

- Deutsch: „Beim Wechseln bleibt das bisherige Wallpaper stehen, bis das neue
  bereit ist, auch während der ersten Aufbereitung einer Videokopie, und es bleibt
  bei einem Vorbereitungsfehler erhalten. Eine Pause oder der Ruhezustand verwirft
  deine Wahl nicht; sie wird danach angewendet. Das Ausschalten einer
  Wiedergabeliste behält das angezeigte Wallpaper, Stopp entfernt alle Wallpaper.“
- Englisch: "When you change the wallpaper, the current one stays until the new one
  is ready, also during the first preparation of a video copy, and it stays if
  preparation fails. A pause or sleep does not discard your choice; it is applied
  afterwards. Switching a playlist off keeps the wallpaper that is shown, while
  Stop removes all wallpapers."

## Offen

- Umsetzung von B (Arbeitsauftrag 25g) einschließlich Tests und manueller Abnahme,
  als eigener Commit.
- Unabhängig davon vor der abschließenden 0.9.1-CI: die HEIC-Prüfung unter
  macOS 26 laut [Projektstand](../../PROJECT.md#version-091).
