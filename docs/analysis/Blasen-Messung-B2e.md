# Blasen-Prototyp: Ressourcen- und Leistungsmessung (Auftrag B2e)

Messung am isolierten Prototyp `scripts/bubble-preview` (Stand B2f plus reine Messinstrumentierung),
erhoben am 2026-12-09. Es wurde ausschließlich gemessen: Produktcode, Materialien, Bewegung,
Brechung und Zerplatzen des Prototyps sind unverändert. Vorgänger: [B1](Blasen-Analyse-B1.md).

Kennzeichnung: **[N]** gemessen, **[S]** technische Schlussfolgerung, **[A]** unbestätigte Annahme.

## Messbedingungen

| Punkt | Wert |
|---|---|
| Rechner | Mac Studio, Apple M4 Max, macOS 27.2, Netzbetrieb |
| Renderfläche | 2560 × 1440 (bgra8, privat), Leinwand 1920 × 1080 Einheiten |
| Bildrate | 30 FPS (Balanced), Takt durch den Messtreiber, tatsächlich 30,08 FPS in allen Läufen |
| Hintergrund | synthetisch, „Mehrere Ebenen“ (Bild, Überlagerung, animierte Lichtstrahlen) |
| Verfahren | ein Prozess je Szenario; 3 s Aufwärmen, ein `vmmap -summary`, 1 s Pause, 12 s Stichprobe; Seed 1, Szenenzeit ab 0 |
| Wiederholung | 11 Szenarien zweimal, zweite Reihe in umgekehrter Reihenfolge |
| Werkzeuge | `--measure` und `--lifecycle` der Prüf-App (`dist/B2e/`), Treiber `scripts/measure-bubbles.py`, Rohdaten `dist/B2e/results/` (nicht im Repository) |
| Wachhalten | `caffeinate -dis` nur um den Messlauf |

Wichtige Einschränkungen der Methode:

- **Offscreen, keine Präsentation.** Es wird in eine Textur gerendert, nicht in ein Drawable. GPU-Abschlüsse
  werden gezählt (jeder Lauf: Abschlüsse = Bilder), bestätigte Präsentationen werden nicht erfasst und nicht
  behauptet.
- **Prozess-CPU enthält Taktschleife.** Der Treiber wartet mit 300-µs-Schlafschritten auf den nächsten Takt;
  die 3,5 bis 5 % des Referenzlaufs sind überwiegend dieser Messartefakt-Anteil. Aussagekräftig sind die
  Unterschiede und die CPU-Zeiten je Bild (Modell, Kodierung).
- **Grafikregionen** sind die Zeile `IOAccelerator (graphics)` von `vmmap -summary` und im Prototyp nicht mit
  dem Produktbezugswert 24 vergleichbar (anderes Programm, drei Hintergrundtexturen); nur Unterschiede zählen.
- GPU-Zeit je Bild stammt aus den Command-Buffer-Zeiten; Schwankungen zwischen Wiederholungen betragen
  etwa ±0,03 ms.

## Ergebnisse

### Referenz und Material (40 Slots, 14 bis 70 px Radius, im Mittel 22,6 Blasen, Quadfläche 9,9 % der Ausgabe)

| Konfiguration | GPU ms | p95 ms | Kodieren ms | Footprint MiB | Regionen |
|---|---|---|---|---|---|
| Referenz ohne Blasen (R0) | 0,31 / 0,30 | 0,38 | 0,18 | 246,2 | 34 |
| A dekorativ | 0,30 / 0,26 | 0,38 | 0,20 | 246,8 | 34 |
| B Luftblase | 0,27 / 0,27 | 0,36 | 0,15 | 246,5 | 34 |
| C ohne Schillern | 0,29 | 0,36 | 0,17 | 246,5 | 34 |
| C F1 Palette | 0,28 / 0,23 | 0,35 | 0,17 | 246,5 | 34 |
| C F2 Interferenz | 0,29 / 0,26 | 0,35 | 0,18 | 246,5 | 34 |

(Wiederholungswerte nach dem Schrägstrich.) **[N]** Die Blasen sind bei diesem Umfang von der Hintergrunddarstellung
(rund 0,3 ms) nicht zu unterscheiden. F1 und F2 lösen **keine** zusätzlichen Grafikregionen aus (34 wie die Referenz)
und kein zusätzliches Footprint-Delta. **[S]** Die Materialunterschiede sind bei realistischen Flächen kleiner als die
Messstreuung; sie treten erst bei hoher Last hervor (unten).

### Lichtbrechung

| Konfiguration | GPU ms | Pässe | Zeichenaufrufe | Metal MiB | Footprint MiB | Regionen |
|---|---|---|---|---|---|---|
| B R0 | 0,28 | 1 | 4 | 32,2 | 246,5 | 34 |
| B R1 | 0,29 / 0,27 | 1 | 4 | 32,2 | 246,5 | 34 |
| B R2 | 0,44 / 0,40 | 4 | 6 | 61,5 | 276,0 | 35 |
| C-F2 R2 | 0,44 / 0,42 | 4 | 6 | 61,5 | 276,1 | 35 |
| 60 kleine Blasen (3,7 %) R0 / R2 | 0,29 / 0,41 | 1 / 4 | 4 / 6 | 32,2 / 61,5 | 247,8 / 277,4 | 34 / 35 |
| 5 sehr große Blasen (109 %) R0 / R1 / R2 | 0,35 / 0,41 / 0,59 | 1 / 1 / 4 | 4 / 4 / 6 | 32,2 / 32,2 / 61,5 | 246,5 / 246,5 / 276,0 | 34 / 34 / 35 |

- **[N] R1 braucht keine zusätzliche Textur und keinen zusätzlichen Durchgang:** Pässe, Zeichenaufrufe, Metal-Belegung
  (32,2 MiB) und Regionen sind mit R0 identisch; die Rohdaten zeigen 0,00 MiB Zwischentexturen. R1 liest das schon
  vorhandene Hintergrundbild (1920 × 1080) über Framebuffer-Fetch auf dem Ziel.
- **[N] R2 legt zwei Texturen in Ausgabegröße an** (Szene und Kopie, zusammen 29,25 MiB bei 2560 × 1440; dasselbe Maß
  wie 29,3 MiB im Slime-Bericht), vier Durchgänge, zwei Zeichenaufrufe mehr. Der Footprint steigt um rund 29,5 MiB,
  die Zahl der Grafikregionen um 1. Die GPU-Zeit steigt um 0,12 bis 0,16 ms bei kleinen Flächen und 0,24 ms bei
  109 % Quadfläche.
- **[N] Freigabe beim Wechsel zurück zu R0:** Metal-Belegung fällt von 61,5 auf 32,2 MiB, die Zwischentexturen auf 0,
  der Footprint sinkt um etwa 28 MiB (Lebensdauer unten). Die Region bleibt gezählt (siehe Auffälligkeiten).
- **[N]** Ohne Blasen und gewähltem R2 wird nichts angelegt (Referenz R2: 1 Pass, 32,2 MiB, 34 Regionen): R2 greift
  nur, wenn Blasen die Fläche bedecken.
- **[S]** Die Kosten von R2 sind überwiegend fest (Texturen, Kopie), nicht proportional zur Blasenzahl.

### Blasenzahl und überdeckte Fläche (B, R0, soweit nicht anders genannt)

| Konfiguration | Blasen (Mittel/max.) | Quadfläche | GPU ms | p95 | Modell ms | Kodieren ms |
|---|---|---|---|---|---|---|
| wenige kleine (10 Slots, 10–30 px) | 6,2 | 0,4 % | 0,28 | 0,35 | 0,01 | 0,17 |
| viele kleine (512 Slots, 8–24 px) | 294 | 22,7 % | 0,27 | 0,35 | 0,48 | 0,14 |
| mittel (60 Slots, 30–90 px) | 34 | 33,5 % | 0,24 | 0,34 | – | 0,12 |
| mittel dicht (200 Slots, 30–90 px) | 112 | 119 % | 0,37 | 0,49 | 0,20 | 0,16 |
| 5 sehr große (300–420 px) | 3,2 | 110 % | 0,35 | 0,40 | 0,03 | 0,16 |
| hohe Last B (512 Slots, 30–120 px) | 294 | 497 % | 0,70 | 0,75 | 0,46 | 0,20 |
| hohe Last B, R2 | 294 | 497 % | 1,08 / 1,06 | 1,20 | – | 0,26 |
| hohe Last C-F2, R0 | 294 | 497 % | 1,14 | 1,27 | 0,44 | 0,17 |
| hohe Last C-F2, R2 | 294 | 497 % | 1,49 | 1,68 | – | 0,25 |
| 40 sehr große C-F2 (250–400 px) | 22,6 | 704 % | 1,32 | 1,65 | 0,07 | 0,17 |

**[N]** Die GPU-Zeit folgt der überdeckten Quadfläche, nicht der Blasenzahl: 294 kleine Blasen (23 %) kosten nicht mehr
als die Referenz, wenige sehr große (110 %) und 112 mittlere (119 %) merklich mehr. Je Million überdeckter
Quad-Pixel über der Referenz (3,69 Mpx je 100 %): B etwa 0,02 ms, C-F2 etwa 0,05 ms. Die CPU-Zeit (Modell) wächst
mit der Zahl aktiver Blasen, etwa 1,6 µs je Blase (0,46 ms bei 294), die Kodierzeit ist von der Zahl unabhängig
(ein instanzierter Aufruf). Die Instanzpuffer sind fest: 3 × 80 KiB = 240 KiB, unabhängig von der Last.

### Zerplatzen (C, 40 Slots, 0,25 s, soweit nicht anders genannt)

| Konfiguration | GPU ms | Zeichenaufrufe | Footprint MiB | Regionen |
|---|---|---|---|---|
| ohne (Ausblenden) | 0,30 | 4 | 246,6 | 34 |
| P0 Aufweiten | 0,33 | 4 | 246,6 | 34 |
| P1 Hautrückzug | 0,30 | 4 | 246,6 | 34 |
| P2, 8 Tröpfchen | 0,31 | 5 | 247,7 | 34 |
| P2, 12 Tröpfchen | 0,32 | 5 | 247,7 | 34 |
| P3 Ringwelle | 0,31 | 4 | 246,5 | 34 |
| dicht (200 Slots, Lebensdauer 2 s) ohne Zerplatzen | 0,39 | 4 | 247,8 | 34 |
| dicht, P2, 1,0 s, 12 Tröpfchen (im Mittel 127,6 Blasen) | 0,44 | 5 | 247,8 | 34 |
| dichtes P2 mit R2 | 0,65 | 7 | 277,5 | 35 |

- **[N]** Zerplatzen kostet weder Passe noch Regionen. Tröpfchen kosten genau einen zusätzlichen Zeichenaufruf und
  einen Footprint-Anstieg von etwa 1,1 MiB, der aber auch in den Läufen mit 200 und 512 Slots ohne Zerplatzen
  auftritt und damit nicht den Tröpfchen zuzuordnen ist **[A]** (wahrscheinlich seitenweiser Zugriff auf Modell- und
  Pufferdaten; nicht weiter untersucht).
- **[N]** Mehrere gleichzeitig zerplatzende Blasen (im Mittel 42,8 zerplatzende Blasen und 513 Tröpfchen bei der dichten Szene) ändern Pässe und Regionen nicht.
- **Bei deaktiviertem Zerplatzen** werden keine Zeichenaufrufe und keine Zusatzpuffer genutzt **[N]**, aber der
  Tröpfchen-Pipelinezustand und der Tröpfchenanteil des Instanzpuffers (16 KiB je Ring) werden beim Start immer
  angelegt **[N]** (Quelltext). Der Betrag ist vernachlässigbar; in der Produktintegration ließe sich beides erst bei
  Bedarf erzeugen.

### Ressourcenlebensdauer (`--lifecycle`, ein Prozess, 27 Messzeilen, C-F2, 40 Slots)

| Schritt | Metal MiB | Footprint MiB | Regionen |
|---|---|---|---|
| Start R0 / R1 | 32,2 | 246,5 | 34 |
| R2 (erstes Mal) | 61,5 | 275,8 | 35 |
| zurück zu R0 | 32,2 | 246,8 | 35 |
| 6 Wechsel R2 ↔ R0 | 61,5 / 32,2 | 276–277,5 / 248,0–248,3 | 35 |
| Pause 5 s (R2 aktiv), CPU 0,01 % | 61,5 | 83,3* | 35 (vorher 35) |
| Wiedergabe in R2 | 61,5 | 277,7 | 35 |
| Effekt aus (0 Slots) / ein, 6 Wechsel | 32,2 (R2-Texturen frei) | 248,4–248,6 | 35 |
| Materialwechsel A, B, C | 32,2 | 248,6 | 35 |
| Szenenzeit 1 Tag / 10 Tage / zurück zu 0 | 32,2 | 248,7 | 35 |

\* Während der Pause drückt macOS den untätigen Prozess zusammen; der Wert ist nicht mit dem Footprint im Betrieb
vergleichbar. Er belegt nur, dass die Pause nichts nachlädt.

- **[N]** R2-Texturen werden beim Wechsel zu R0 und bei Blasenzahl 0 freigegeben, die Metal-Belegung kehrt jedes
  Mal auf 32,2 MiB zurück. Eine Pause im Prototyp hält die R2-Texturen (61,5 MiB bleiben), weil der Prototyp nichts
  freigibt; das Verhalten des Produkts bei Pause ist eine Eigenschaft der Integration.
- **[N]** Der Footprint wächst über die 27 Messzeilen von 246,5 auf 248,7 MiB (hauptsächlich in den ersten sieben
  Wechseln, danach praktisch flach). **[S]** Das ist kein Hinweis auf ein Leck, aber wegen der kurzen Dauer (rund
  1,5 Minuten) auch kein Nachweis der Leckfreiheit.
- **[N]** Lange Szenenzeit: bei 1 Tag und 10 Tagen bleibt die Blasenzahl im erwarteten Bereich (18 bis 25) und kein
  Ressourcenwachstum. Visuell geprüft wurde die Genauigkeit bei großen Zeiten nicht; die Zeit wird je Slot in
  Double reduziert **[A]**.
- Nur nach der Produktintegration prüfbar: Pause und Fortsetzen mit dem Produktzeitgeber, Profilwechsel,
  Mehr-Display-Betrieb, Ressourcenfreigabe beim Entfernen der Ebene, Zusammenspiel mit der Slime-Brechung und
  tatsächliche Präsentationen.

## Auffälligkeiten

1. **Region bleibt nach R2 gezählt.** Nach dem ersten R2 sind es 35 statt 34 Regionen, auch nach der Rückkehr zu R0;
   die Belegung und der Footprint fallen aber zurück. Ursache nicht untersucht **[A]**: Metal könnte die Region
   behalten und wiederverwenden.
2. **Footprint-Anstieg bei dichten Szenen** (+1,1 MiB bei 200 und 512 Slots) ohne Bezug zum Zerplatzen, Ursache offen.
3. **Keine unerwarteten Zusatzkosten**: weder F1 noch F2, noch Tröpfchen, noch R1 erzeugen Regionen, Texturen oder
   Pässe.

## Verbleibende Unsicherheiten

- Alles ist **offscreen** gemessen; Präsentation, Compositor-Skalierung und Display-Wechsel fehlen.
- Nur 2560 × 1440. Die Füllratenkosten wachsen mit der Pixelzahl **[A]**: bei 8192 Pixeln Breite (Original, etwa 10×
  die Pixel) wären die Flächenkosten der Tabelle etwa zehnfach; nicht gemessen.
- Kein Mehrfachlauf über Tage, kein Wärme- oder Dauerverhalten, kein Energieverbrauch.
- Die Grafikregionen im Prototyp sind nicht mit dem Produktwert 24 vergleichbar.
- Die Prozess-CPU des Treibers enthält einen Takt-Anteil und taugt nur für Vergleiche.

## Empfehlung für spätere Produktgrenzen (zur Entscheidung, keine Beschlüsse)

1. **Begrenzung über die überdeckte Quadfläche statt nur über die Anzahl.** Als Richtwert ein Budget von rund
   20 Mpx Quadfläche je Bild bei 2560 × 1440 (etwa 540 %), das in der Messung höchstens 1,5 ms GPU ergibt (4,5 % des
   33-ms-Bildes). Für andere Profile proportional zur Ausgabepixelzahl ansetzen **[A]**.
2. **Slots:** 512 als harte Obergrenze ist technisch tragfähig (CPU-Modell 0,46 ms, Kodierung konstant); als
   Voreinstellung genügen 40 bis 100. Die Quadfläche, nicht die Slotzahl, bestimmt die Last.
3. **Instanzpuffer:** 1024 Instanzen und 1024 Tröpfchen je Ring sind reichlich; 3 × 80 KiB sind unerheblich.
4. **R2 nur bei Bedarf und mit eigener Warnung** im Editor: fester Aufschlag von rund 29 MiB (Balanced) und 0,12 bis
   0,25 ms. R1 ist als Standard-Brechung wirtschaftlich, wo das Hintergrundbild genügt.
5. **F2 als Voreinstellung für Seifenblasen** ist in der Messung ohne Aufpreis gegenüber F1.

## Empfehlung für die produktive Integration

- Die Architektur erreicht die erwarteten Vorteile **[N]**: zustandslos, ein instanzierter Aufruf, kein Compute, kein
  Blit, keine zusätzlichen Regionen durch Material, Schillern oder Zerplatzen; R2 mit einer Region und 29 MiB.
- Brechung R2 am vorhandenen Slime-Mechanismus ausrichten und die Texturen gemeinsam leasen (Backdrop-Pool), damit
  Slime und Blasen sie nicht doppelt halten **[S]**.
- Tröpfchen-Pipeline und -Puffer erst bei Bedarf anlegen.
- Nach der Integration die Grafikregionen mit dem Produktbezugswert 24 und die Präsentation auf dem physischen Mac
  prüfen; die Pause-Freigabe der R2-Texturen entscheiden.
