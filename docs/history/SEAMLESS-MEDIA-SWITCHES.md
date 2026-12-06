# Untersuchung nahtloser Medienwechsel (Arbeitsauftrag 25e)

> Untersuchung vom 2026-12-05, die selbst keinen Produktcode geändert hat.
> Variante A ist mit Arbeitsauftrag 25f [umgesetzt](#umsetzung-von-a-25f) und
> [abgeschlossen](#abnahme-und-offene-beobachtungen); Variante B ist mit Arbeitsauftrag
> 25g [umgesetzt](#umsetzung-von-b-25g) und abgenommen. Geltendes Verhalten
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

## Umsetzung von B (25g)

Umgesetzt auf Basis `4711cc5`. Die Regeln stehen in der
[Architektur](../ARCHITECTURE.md#playlist-video-look-ahead). Abweichend von der
Skizze oben bricht die Sicherung nur eine laufende Vorbereitung ab; eine fertige
Kopie bleibt.

Messungen (M4 Max, 36 GB, ein Display mit 3840 × 2160 bei Skalierung 1, Profil
Ausgewogen, künstliche Videos 3840 × 2160, 2 Minuten, echter Desktop,
Testprozess, je ein Durchlauf), Zeiten ab Aktivierung:

| | zwei neue Videos, 60 s | zwei neue Videos, 5 s |
| --- | --- | --- |
| Eintrag 1 übernommen | 15,05 s | 14,89 s |
| Vorbereitung von Eintrag 2 beginnt | 15,06 s | 14,89 s |
| Vorbereitung endet | 29,91 s | 29,82 s |
| Wechsel fällig | 75,05 s | 19,89 s |
| Eintrag 2 übernommen | 75,19 s | 29,94 s |
| Verzögerung nach Fälligkeit | rund 0,1 s Übergabe | 10,0 s, davon 9,9 s Restaufbereitung und 0,1 s Übergabe |

Bei 60 s entfällt die Exportverzögerung, die vorher bei rund 15 s lag. Bei 5 s
bleibt nur der Rest der Aufbereitung. Eine Wiederholung aus dem Cache (vier
Wechsel alle 5 s) startete keine Aufbereitung. In einer gemischten Liste (Bild,
WSS, Video, GIF, Web) lief genau eine Vorbereitung, während die WSS-Szene vor dem
Video gezeigt wurde.

| Ressourcen | Wert |
| --- | --- |
| Footprint, Video läuft und nächstes wird aufbereitet | bis 240 MB, danach 22 bis 24 MB |
| Metal während der Aufbereitung | bis 277 MB, danach 0 MB |
| Prozess-CPU | 36 bis 37 % während, rund 10 % nach der Aufbereitung |
| laufendes Video während der Aufbereitung | 29 bis 30 Bilder/s, längster Abstand 40 bis 54 ms |
| längste Lücke eines Hauptthread-Taktgebers | 18 bis 25 ms, einmal 74 ms in der Phase mit der ersten Übernahme |
| gleichzeitige Aufbereitungen, Player | je höchstens 1 |
| Renderer | 1, bei der Übergabe kurz 2 |
| temporäre Exportordner | höchstens 1, danach 0 |
| Cache | rund 5 MB je Kopie dieser Testvideos |

In der gemischten Liste lag der Footprint während der Aufbereitung neben der
WSS-Szene bei 536 MB (Metal 327 MB) und fiel mit der Übernahme des Videos auf
52 MB, vergleichbar mit 25f (571 MB). Beim großen GIF danach stieg er ohne
Vorbereitung schrittweise auf 345 MB und fiel in den folgenden rund 20 s auch mit
anderem Wallpaper und nach Stoppen nicht (359 MB); die Ursache wurde nicht
untersucht, der Ausgangsstand nicht verglichen. Nachtrag: Auftrag 28 hat das
allgemeine GIF-Speicherverhalten untersucht und eingeordnet (Speicher in
ImageIO/CoreGraphics, in den untersuchten Fällen kein Leck nachgewiesen, siehe
[GIF-Speicher](../GIF-MEMORY.md)). Die konkrete gemischte Messfolge aus 25g wurde
dabei nicht identisch reproduziert, ihre Speicherbelegung nicht vollständig
zugeordnet.

Automatisiert geprüft mit simulierten Displays und echtem Export, für Halten,
Fehler und niemals endende Aufbereitung mit ersetztem Export. Nicht gemessen:
Hilfsprozesse für Dekodieren und Kodieren, systemweite GPU-Last, sichtbare
Bildfolge.

Gezielte Regressionstests (neue Prüfungen sowie die betroffenen der
Arbeitsaufträge 16, 23 und 25 bis 25f): 353 ausgeführt, davon 17 neu in
`PlaylistLookAheadTests`, 0 Fehler, 2 übersprungen. Strenge Metal-Prüfungen
(`WUPSY_REQUIRE_METAL_PRESENTATION=1`): 85 ausgeführt, 0 Fehler. Keine
vollständige Testsuite, keine CI.

Nachtrag aus Arbeitsauftrag 26: Die Auswahl dieser Läufe erfasste
`WSSActiveSaveRefreshTests` und `WSSImageReplacementPlaybackTests` nicht. Vier
Erwartungen zur Zahl der Mischvorgänge bestanden auf `4711cc5` und schlugen auf
`6660c0d` fehl, weil der nächste Eintrag seit B sofort vorgemerkt wird. Mit
Arbeitsauftrag 26 sind nur diese Erwartungen angepasst; Produktverhalten war nicht
betroffen.

Cache: Die Grenze von 1 GB bleibt. Geschützt ist höchstens eine zusätzliche Kopie,
die des nächsten Eintrags, bis sie benutzt oder freigegeben wird. Ausnahme: Sind
sehr große Videodateien gleichzeitig geschützt, kann der Cache die Grenze
vorübergehend überschreiten, wie zuvor schon mit angezeigtem und neuem Video.

## Abnahme von B und offene Beobachtungen

B ist am 2026-12-05 anhand von Bericht, automatisierten Prüfungen, Messungen und
erfolgreicher manueller Abnahme akzeptiert; Arbeitsauftrag 25g ist abgeschlossen.
Bei ausreichend langen Intervallen entfällt die zusätzliche Wartezeit durch die
erste Videoaufbereitung, die Vorbereitung beginnt direkt nach Übernahme des
aktuellen Eintrags, und die vollständigen Übergänge aus 25f verhalten sich wie
erwartet.

Hängende Videoaufbereitung: Die ursprüngliche Aufbereitung ohne Ergebnis über
mehr als 90 s bleibt ohne geklärte Ursache offen und gilt nicht als behoben. Mit
einer simulierten, nicht abbrechbaren Aufbereitung gilt:

- Benutzeraktionen bleiben möglich.
- Weitere gültige Aufbereitungen sind möglich.
- Verspätete Ergebnisse werden nicht veröffentlicht.
- Ein verwaister temporärer Exportordner kann bis zur bestehenden späteren
  Bereinigung (mindestens 24 Stunden) erhalten bleiben.
- Eine Wiedergabeliste kann ohne Benutzereingriff weiter auf den nicht
  abgeschlossenen Export warten. Eine allgemeine Exportzeitbegrenzung wurde
  bewusst nicht eingeführt.

GIF-Speicherverbrauch (allgemeines Verhalten durch Auftrag 28 eingeordnet, die
konkrete gemischte Messfolge nicht identisch reproduziert und nicht vollständig
zugeordnet, siehe [GIF-Speicher](../GIF-MEMORY.md)): In der gemischten Messung
blieb der Prozess-Footprint nach dem Stoppen eines großen GIFs bei rund 359 MB.
Zu diesem Zeitpunkt lief keine vorausschauende Videoaufbereitung, der Speicher
ging im beobachteten Zeitraum von rund 20 s nicht zurück, und mit dem
Ausgangsstand wurde nicht verglichen. Weder ein Speicherleck noch eine durch 25g
verursachte Regression ist nachgewiesen.

Weiterhin offen: mehrere physische kabelgebundene Anzeigen, macOS 14 und 15, die
HEIC-Prüfung unter macOS 26 vor der abschließenden 0.9.1-CI, die früheren, nicht
erneut aufgetretenen Metal-Darstellungsfehler und das einmal unsichtbare
Mediathekfenster (Untersuchung nur bei erneutem Auftreten).

## Abnahme und offene Beobachtungen

A ist am 2026-12-05 anhand von Bericht, automatisierten Prüfungen und manueller
Abnahme akzeptiert und abgeschlossen. Das bisherige Wallpaper bleibt während der
ersten Videoaufbereitung sichtbar, auch zwischen den Einträgen einer
Wiedergabeliste mit noch nicht aufbereiteten Videos. Die Verzögerung im ersten
Durchlauf gehörte zum Umfang von A; B (Arbeitsauftrag 25g) setzt dort an.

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

## Einträge wählen und verfolgen (26 und 26b)

Arbeitsaufträge 26 (Doppelklick) und 26b (Markierung und Verfolgung) sind am
2026-12-05 anhand der Berichte, automatisierten Prüfungen und erfolgreichen
manuellen Abnahme vollständig akzeptiert. Damit sind die Playlist-Verbesserungen
der Arbeitsaufträge 25 bis 26b abgeschlossen. Regeln:
[Doppelklick](../ARCHITECTURE.md#choosing-an-entry),
[Markierung und Scrollposition](../ARCHITECTURE.md#marked-entry). Akzeptiert ist
ausdrücklich, dass die Markierung während der Rotation wandert, ohne die
Scrollposition zu ändern.

Automatisierte Prüfungen mit allen Testklassen mit Playlistbezug und den
betroffenen Medienübergangsprüfungen: Auftrag 26 mit 615 Tests, Auftrag 26b mit
619 Tests, jeweils 0 Fehler und 2 übersprungen. Die vier in Auftrag 26
korrigierten Erwartungen aus 25g und ihre Ursache stehen unter
[Umsetzung von B](#umsetzung-von-b-25g). Keine vollständige Testsuite, keine CI.

Prüfgrenzen: Die Klicktests erkennen Zeilen und Markierung am gezeichneten Bild
und liefen nur auf dem Entwicklungsrechner. Ziehen mit der Maus, Kontextmenü,
VoiceOver und das Ergrauen der Markierung beim tatsächlichen Fensterwechsel sind
nicht automatisch geprüft. Die unter
[Abnahme von B](#abnahme-von-b-und-offene-beobachtungen) und
[Abnahme von A](#abnahme-und-offene-beobachtungen) genannten offenen
Beobachtungen und Prüfgrenzen bestehen unverändert; keine gilt als behoben.

## Vorgemerkter README-Text

Erst bei der Release-Vorbereitung in den Absatz zur Wiedergabe übernehmen, anstelle
des Satzes zu geeigneten Bild- und WSS-Wechseln.

- Deutsch: „Beim Wechseln bleibt das bisherige Wallpaper stehen, bis das neue
  bereit ist, auch während der ersten Aufbereitung einer Videokopie, und es bleibt
  bei einem Vorbereitungsfehler erhalten. Eine Pause oder der Ruhezustand verwirft
  deine Wahl nicht; sie wird danach angewendet. Das Ausschalten einer
  Wiedergabeliste behält das angezeigte Wallpaper, Stopp entfernt alle Wallpaper.
  Eine Wiedergabeliste bereitet das nächste Video im Voraus auf; bei sehr kurzen
  Intervallen kann der erste Durchlauf trotzdem länger dauern. Ein Doppelklick auf
  einen Eintrag spielt die Wiedergabeliste ab diesem Wallpaper ab, ein einfacher
  Klick markiert ihn nur. Während der Wiedergabe folgt die Markierung dem
  angezeigten Wallpaper.“
- Englisch: "When you change the wallpaper, the current one stays until the new one
  is ready, also during the first preparation of a video copy, and it stays if
  preparation fails. A pause or sleep does not discard your choice; it is applied
  afterwards. Switching a playlist off keeps the wallpaper that is shown, while
  Stop removes all wallpapers. A playlist prepares its next video in advance; with
  very short intervals the first round can still take longer. Double-click an entry
  to play the playlist from that wallpaper; a single click only marks it. During
  playback the mark follows the shown wallpaper."

## Offen

- Vor der abschließenden 0.9.1-CI: die HEIC-Prüfung unter
  macOS 26 laut [Release-Prüfliste](../releases/0.9.1-CHECKLIST.md).
