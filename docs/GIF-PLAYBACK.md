# GIF-Wiedergabe

Arbeitsaufträge 22 (Untersuchung) und 22b (Umsetzung der Stufe 1), abgeschlossen
und manuell abgenommen am 2026-12-05. Speicher nach Stop: Auftrag 28,
siehe [GIF-Speicher](GIF-MEMORY.md). Der Untersuchungspunkt zur
GIF-Wiedergabeleistung ist damit geschlossen. Nur der Desktop spielt GIFs ab;
Vorschaubilder zeigen das erste Bild.

## Manuelle Abnahme 2026-12-05

Praktischer Vergleich der bisherigen mit der neuen Version:

- Die Wiedergabe wirkt sichtbar flüssiger.
- Beim großen Test-GIF zeigte die Performanceanzeige von Wupsy mit der neuen
  Version rund 1 GB weniger Speicher.
- Beim Öffnen des Kontextmenüs am Menüleistensymbol blieb die Animation bisher
  stehen; in der neuen Version tritt das nicht mehr auf.
- Bei der Sichtprüfung waren keine Farbunterschiede erkennbar. Die prüfende
  Person hat eine Farbschwäche; zusammen mit dem
  [technischen Farbvergleich](#farbtreue) ist die Farbprüfung für den bisherigen
  Testumfang akzeptiert.

Akzeptiert sind Messwerte und gezielte Tests, die Hintergrund-Decodierung mit
Farbraumumwandlung, höchstens ein vorbereitetes Bild je Player, die
gleichmäßige, gegebenenfalls verlangsamte Wiedergabe bei Überlastung, die
FPS-Obergrenzen der Qualitätsprofile, die bisherige Pause-, Resume- und
Qualitätswechsel-Funktion sowie für den aktuellen Stand das kurze schwarze
Desktopfenster bis zum ersten Bild.

## Architektur

- `GIFPlayer` (Hauptthread) führt nur die Uhr und übergibt fertige Bilder an die
  `NSImageView`.
- `GIFDecoder` besitzt die ImageIO-Quelle. Nur seine serielle
  Hintergrundwarteschlange greift darauf zu. Dort laufen Ressourcenprüfung,
  Öffnen, Lesen der Frame-Dauern, Decodieren, Skalieren und die Umwandlung in
  den Farbraum der Anzeige (8 Bit BGRA, vormultipliziert, entsprechend
  gekennzeichnet).
- Je Player ist höchstens ein Auftrag unterwegs und höchstens ein Bild
  vorbereitet. Es gibt keine Vorabdecodierung und keine wachsende Warteschlange.
  Neben dem gezeigten Bild existieren damit das vorbereitete beziehungsweise das
  gerade entstehende Bild samt dem Zwischenbild von ImageIO.
- Die Grenzen aus [Bildressourcen](ARCHITECTURE.md#picture-resource-limits) sind
  unverändert.
- Bis zum ersten Bild bleibt das Desktopfenster schwarz. Öffnen und erstes
  Decodieren blockieren den Hauptthread nicht mehr.

## Zeitsteuerung

- Das nächste Bild ist für das Ende der Anzeigedauer des gezeigten Bildes
  geplant, frühestens aber 1/FPS des Qualitätsprofils nach dessen geplantem
  Zeitpunkt. Welches Bild das ist, folgt aus der Zeitachse mit den einzelnen
  Frame-Dauern (Mindestdauer weiter 20 ms).
- FPS-Obergrenze: Das Tempo bleibt erhalten. Ein zu kurzes Bild bleibt bis zum
  erlaubten Abstand stehen, die Zeit geht vom folgenden Bild ab. Bilder, deren
  Anzeigedauer vollständig dazwischen liegt, werden planmäßig ausgelassen und
  nicht decodiert.
- Überlastung: Ist das geplante Bild nicht rechtzeitig fertig, wird es gezeigt,
  sobald es da ist. Bei mehr als 10 ms Verspätung läuft die Uhr von diesem Bild
  aus weiter. Es wird nichts ausgelassen, um aufzuholen, und es sammelt sich
  keine Verspätung an. Die Animation läuft gleichmäßig langsamer. Bilder mit
  langer Dauer behalten ihre Dauer.
- Genügt die Leistung, läuft die Animation im normalen Tempo.

## Pause, Stop, Einstellungen, Fehler

- Pause: Bild, Index, Position und Restdauer bleiben. Das vorbereitete Bild wird
  verworfen, nichts wird neu eingeplant, ein laufender Decodierauftrag läuft aus
  und sein Ergebnis wird nicht gezeigt. Ein während der Pause neu entstandener
  Player decodiert nur sein erstes Bild.
- Resume: Weiterlauf an derselben Position, ohne Neustart.
- Stop: Das Bild verschwindet sofort, der Hauptthread wartet nicht. Ein
  laufender ImageIO-Aufruf läuft aus, sein Ergebnis wird verworfen, danach wird
  die Quelle freigegeben. `Renderer` meldet diesen Abschluss an seine
  Aufgabenverwaltung, sodass Wartung darauf wartet.
- Profilwechsel (Auftrag 16): Fenster, Ansicht, Player, Position und Restdauer
  bleiben. Ergibt die neue Grenze ein anderes Bild, bleibt das alte stehen, bis
  das neu decodierte da ist. Nur die zuletzt gültige Einstellung wird
  übernommen. Während einer Pause wird nicht decodiert.
- Farbraum: Meldet das Fenster einen anderen Bildschirm oder ein anderes
  Bildschirmprofil, wird bei laufender Wiedergabe das gezeigte Bild neu
  umgewandelt, nach einer Pause beim Resume.
- Fehler beim Öffnen werden asynchron als Laufzeitfehler des Renderers gemeldet;
  Player und Ansicht werden freigegeben. Lässt sich ein einzelnes Bild nicht
  decodieren, bleibt das vorherige stehen und die Wiedergabe läuft weiter.
- Anwenden prüft den Dateikopf weiterhin synchron und lehnt unzulässige Dateien
  wie bisher sofort ab.

## Verbleibende Einschränkungen

- Große GIFs laufen langsamer als vorgesehen, siehe Messungen. Eine flüssige
  Wiedergabe wird nicht zugesichert.
- Die Dateiprüfung beim Anwenden (`MediaResourceCheck`) läuft weiterhin synchron
  auf dem Hauptthread (`Library.apply`). Anwenden kehrte bei den synthetischen
  GIFs mit 35, 156 und 314 MiB (1920 × 1080, 3840 × 2160, 4096 × 4096) nach etwa
  30, 84 und 139 ms zurück; Auftrag 29 hat das reproduziert. Die Zeit folgt der
  Dateigröße und der Blockstruktur (ImageIO liest beim ersten Zugriff die ganze
  Datei), nicht der Auflösung allein; Standbilder kosten 3 bis 6 ms. Eine
  asynchrone Prüfung ist machbar, wurde aber nicht umgesetzt. Keine Änderung für
  0.9.1; Messwerte, Varianten und Entscheidung in
  [Dateiprüfung beim Anwenden](GIF-VALIDATION.md).
- Sehr große GIFs können besonders im Profil Original weiterhin viel Speicher
  beanspruchen; Verkleinern kostet in ImageIO viel Zeit und Speicher. 4096 × 4096
  im Profil Original (Verkleinerung auf 3840) belegte beim Abspielen im Mittel
  1,26 GiB.
- Speicher nach Stop: Bei diesem Fall blieben nach Stop rund 839 MiB (22b) und in
  der späteren Untersuchung rund 1035 MiB Footprint belegt. Auftrag 28 hat das
  eingeordnet: Wupsys Player, Decoder, Quelle und Aufträge sind danach
  freigegeben, der Rest liegt in ImageIO/CoreGraphics (große Puffer in einem
  CoreGraphics-Cache), bleibt über Wiederholungen auf einem Plateau, wird
  wiederverwendet und tritt auch in einem Minimalprogramm ohne Wupsy-Code auf. In
  den untersuchten Fällen wurde kein Speicherleck nachgewiesen. Keine Änderung
  für 0.9.1; Messwerte, Allokationsstapel und offene Beobachtungen in
  [GIF-Speicher](GIF-MEMORY.md).
- Die gemessenen Bildraten beschreiben die Übergabe an die Ansicht, nicht
  zwingend die tatsächlich auf dem Bildschirm dargestellten Bilder.
- Mehrere physische Anzeigen wurden nicht live geprüft. Nicht gemessen: ein
  echter Wechsel des Bildschirmfarbraums, Energie, Aufwand von WindowServer,
  sichtbare Übergänge.

## Abschlussmessung 2026-12-05

M4 Max, 36 GB, Anzeige AORUS FV43U, instrumentierte Kopien des alten Players
(`8a4e474`) und des neuen, synthetische GIFs, isolierte Bibliothek, Fenster nicht
verdeckt, je ein Lauf mit 10 s Messfenster, etwa 13 Minuten App-Laufzeit.
„Voll“ heißt vollständig wechselnde Bilder, „Teil“ kleine Teilbilder. Soweit
nicht anders genannt: Profil Ausgewogen (30 FPS), 20 Bilder/s vorgesehen.
Werte je Zelle: alt → neu. „–“ heißt in diesem Lauf nicht gemessen.

| GIF | gezeigte Bilder/s | längste Blockierung beim Anwenden, ms | längste Blockierung im Abspielen, ms | CPU, % eines Kerns | Speicher Abspielen / Pause, MiB |
| --- | --- | --- | --- | --- | --- |
| 480 × 270 | – → 19,9 | – → 97 | – → 1 | – → 15 | – → 54 / 56 |
| 1280 × 720 | 20,0 → 20,1 | 162 → 115 | 15 → 0 | 27 → 28 | 132 / 128 → 69 / 68 |
| 1920 × 1080 | 19,8 → 20,0 | 206 → 131 | 33 → 0 | 42 → 43 | 355 / 326 → 87 / 77 |
| 2560 × 1440 | 13,4 → 20,0 | 270 → 140 | 53 → 0 | 56 → 64 | 583 / 431 → 110 / 89 |
| 3840 × 2160 | 6,7 → 13,3 | 456 → 173 | 122 → 0 | 84 → 112 | 166 / 169 → 168 / 127 |
| 3840 × 2160, Original | 9,1 → 15,1 | 341 → 172 | 110 → 0 | 92 → 101 | 700 / 700 → 180 / 126 |
| 4096 × 4096 | 4,0 → 6,7 | 1109 → 191 | 235 → 0 | 98 → 112 | 270 / 273 → 298 / 198 |
| 4096 × 4096, Original | – → 5,4 | – → 191 | – → 0 | – → 105 | – → 1258 / 519 |
| 1920 × 1080 Teil | – → 20,0 | – → 125 | – → 1 | – → 27 | – → 79 / 76 |
| 3840 × 2160 Teil | 13,2 → 19,8 | 197 → 120 | 81 → 0 | 68 → 95 | 169 / 172 → 180 / 126 |
| 1280 × 720, 20 bis 300 ms | 7,5 → 9,4 | 183 → 131 | 54 → 2 | 24 → 24 | 185 / 127 → 68 / 68 |
| 1920 × 1080, 50 FPS, Original | 24,0 → 50,0 | 268 → 142 | 30 → 0 | 65 → 82 | 225 / 212 → 93 / 77 |
| 320 × 240, Disposal | 9,2 → 9,1 | 125 → 99 | 10 → 2 | 6 → 6 | 54 / 55 → 52 / 53 |

Die etwa 100 ms beim Anwenden treten auch bei den kleinsten GIFs auf; vermutlich
sind sie allgemeiner Aufwand des Anwendens (nicht einzeln gemessen).

| GIF | Bildabstand min / Median / max, ms | Dauer eines Durchlaufs, ms (vorgesehen) | erstes Bild nach Anwenden, ms |
| --- | --- | --- | --- |
| 1920 × 1080 | 46/50/68 → 48/50/52 | 3007 → 3000 (3000) | 160 → 155 |
| 2560 × 1440 | 62/76/80 → 48/50/52 | 3002 mit 33 % Auslassungen → 3000 (3000) | 221 → 198 |
| 3840 × 2160 | 143/151/157 → 73/75/77 | 3002 mit 67 % Auslassungen → 4499 (3000) | 440 → 370 |
| 3840 × 2160, Original | 65/104/144 → 63/66/74 | 3043 mit 55 % Auslassungen → 3970 (3000) | 325 → 358 |
| 4096 × 4096 | 243/250/259 → 146/149/157 | 2997 mit 80 % Auslassungen → etwa 9000 (3000) | 809 → 650 |
| 3840 × 2160 Teil | 66/70/124 → 48/50/76 | 3058 mit 34 % Auslassungen → 3027 (3000) | 151 → 178 |
| 1920 × 1080, 50 FPS | 31/42/46 → 19/20/21 | 2034 mit 52 % Auslassungen → 2000 (2000) | 204 → 181 |

Beim GIF mit Dauern von 20, 50, 100, 300 und 70 ms unter 30 FPS ließ der alte
Player 20 von 97 Schritten aus. Der neue zeigte alle Bilder: 20 ms standen
33 ms, das folgende 50-ms-Bild 37 ms, 70, 100 und 300 ms ihre Dauer; ein
Durchlauf dauerte wie vorgesehen 3240 ms. Beim Teilbild-GIF in 4K kostet das
vollständige erste Bild beim Wiederholen einmal etwa 26 ms zusätzlich.

CPU während der Pause und nach Stop: in allen Läufen 0,1 bis 0,7 % (neu höchstens
0,2 %). Freigabe nach Stop beim neuen Player 1 bis 58 ms, bis der laufende
Decodierauftrag beendet war; alt synchron.

| Speicher nach Stop (4 s), MiB | 1080p | 1440p | 4K | 4K Original | 4096² | 4096² Original |
| --- | --- | --- | --- | --- | --- | --- |
| alt → neu | 310 → 76 | 473 → 89 | 142 → 128 | 763 → 125 | 223 → 199 | – → 839 |

Schnelle Bedienung (20 Runden Profilwechsel, Pause und Resume, viermal erneutes
Anwenden). Wartezeit einer Anfrage an den Hauptthread P95 / längste
Blockierung, ms, alt → neu:

| 1080p | 1440p | 4K | 4K Original | 4096² | 1080p 50 FPS |
| --- | --- | --- | --- | --- | --- |
| 52/232 → 29/121 | 85/440 → 29/125 | 166/868 → 32/102 | 164/871 → 30/136 | 327/1171 → 70/214 | 64/301 → 27/68 |

## Entscheidungsgrundlage Stufe 2 (nicht freigegeben)

Entscheidung vom 2026-12-05: Stufe 2 wird derzeit nicht umgesetzt. Die erreichte
Verbesserung genügt für 0.9.1; eine spätere Neubewertung bleibt möglich und ist
keine Voraussetzung für die Veröffentlichung.

Zeiten je Bild außerhalb der App, Median, mit den Funktionen des Decoders:

| Fall (Dekodiergrenze) | Decodieren und Skalieren, ms | Farbumwandlung, ms |
| --- | --- | --- |
| 1920 × 1080 (2560) | 11 | 4 |
| 2560 × 1440 (2560) | 21 | 8 |
| 3840 × 2160 (2560) | 67 | 8 |
| 3840 × 2160 (3840) | 46 | 18 |
| 4096 × 4096 (2560) | 133 | 14 |
| 4096 × 4096 (3840) | 151 | 31 |
| 3840 × 2160 Teil (2560) | 29 | 8 |

Parallel ausgeführt bestimmte nur noch der längere Schritt die Bildrate. Daraus
geschätzt, nicht gemessen: 4K Ausgewogen etwa 15 statt 13 Bilder/s, 4K Original
etwa 20 statt 15, 4096² etwa 7 statt 5 bis 7. Preis wäre mindestens ein weiteres
Bild im Speicher. Das Verkleinern in ImageIO bleibt der größte Anteil.

## Farbtreue

Verglichen wurde das bisher gezeigte Bild (ImageIO, Quellfarbraum) mit dem neuen
(in den Anzeigefarbraum umgewandelt), beide mit `CARenderer` in eine Textur des
Zielfarbraums gezeichnet: sRGB, Display P3, Adobe RGB und das Profil der
angeschlossenen Anzeige; in 1:1, 1,5-fach, 0,5-fach und mit Dekodiergrenze;
Disposal 1, 2 und 3 mit Transparenz und Teilbildern, vollständige Bilder sowie
ein GIF mit eingebettetem P3-Profil. Ergebnis: in allen Fällen keine
Abweichung, auch im Alphakanal. Eine falsch gekennzeichnete Gegenprobe wich um
bis zu 33 von 255 ab. Das früher gemeldete Abweichen um bis zu 5 entsteht erst
beim Zurückrechnen aus dem Anzeigefarbraum nach sRGB. Die in der App gezeigten
24 Bilder des Disposal-GIFs stimmten mit den erwarteten Leinwänden nach
denselben beiden Umrechnungen exakt überein. Dieser Vergleich ersetzt nicht den
sichtbaren Vergleich auf dem Bildschirm; die Zusammensetzung durch WindowServer
wurde nicht aufgenommen.

## Referenz: ergänzende Messungen am alten Player, 2026-12-05

- 1280 × 720 mit gemischten Dauern, Ausgewogen: 29 von 144 Schritten ausgelassen;
  Abstand nach geplanten 50 / 70 / 100 / 300 ms im Median 58 / 101 / 68 / 314 ms.
- Disposal-GIF: 24 von 24 in der App gezeigten Bildern pixelgleich mit der
  erwarteten Leinwand.

| Fall | CPU Abspielen / Pause / nach Stop, % | Speicher Mittel / Pause / vor Stop / 4 s nach Stop, MiB |
| --- | --- | --- |
| Disposal 320 × 240 | – / 0,1 / 0,1 | 54 / 54 / 54 / 54 |
| gemischt 720p | 24 / 0,1 / 0,1 | 130 / 123 / 117 / 102 |
| 1080p | 42 / 0,1 / 0,1 | 355 / 325 / 357 / 310 |
| 4K | 84 / 0,1 / 0,1 | 168 / 171 / 172 / 143 |
| 4K Original | 93 / 0,1 / 0,1 | 690 / 634 / 602 / 476 |

## Auflösung und Skalierung

Ändert sich die Pixelgröße des Bildschirms, gilt die neue Decodiergröße im
selben Player; Fenster, Bild, Position und verbleibende Bilddauer bleiben. In
einer Pause wird erst beim Fortsetzen neu decodiert
([Vertrag](ARCHITECTURE.md#display-changes-and-display-loss)).

## Prüfungen

`GIFPlaybackTests` deckt Reihenfolge und Dauern, FPS-Obergrenze, künstlich
verlangsamte Decodierung, Einzelbild, Begrenzung der Vorbereitung, Transparenz
und Disposal, Farbraum und dessen Wechsel, Pause, Stop während einer
Decodierung, schnelle Einstellungswechsel, Fehler und schnellen Rendererwechsel
ab. Bestehende Tests wurden nur an den späteren Zeitpunkt der Ergebnisse
angepasst.

**Uhr und Timer austauschbar (R5b, 2026-12-07).** `GIFPlayer` bekommt Uhr und
Einmal-Timer über `GIFScheduling`; der Normalbetrieb nutzt `GIFSystemScheduler`
(`systemUptime`, `Timer` mit 3 ms Toleranz, wie zuvor). Die Tests der Zeitsteuerung
(Reihenfolge und Dauern, FPS-Obergrenze, verspätete Decodierung, Pause und
Fortsetzung, vorbereitetes Bild) lassen den echten Player mit echter
Decodierung auf einer manuellen Uhr laufen und prüfen die geplanten Zeiten
genau, ohne Wanduhr-Obergrenzen. Zwei Echtzeit-Tests mit der Systemuhr prüfen
Reihenfolge und Untergrenzen („nie zu früh“). Anlass: Der GitHub-Lauf auf
`5a029a9` scheiterte an Obergrenzen von 45 bis 80 ms, weil Timer dort 50 bis
150 ms zu spät kamen ([Record](releases/0.9.1-RECORD.md#r5b-correction-of-the-environment-dependent-tests)).
