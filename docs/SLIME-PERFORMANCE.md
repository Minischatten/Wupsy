# Slime-Performancemessungen

Dieser Bericht enthält zwei Messungen: zuerst die Referenz aus Phase 3.4, am
Ende die [Abschlussmessung aus Phase 4.6](#abschlussmessung-phase-46) für den
vollständigen Effekt.

Messreferenz für den nativen Slime-Effekt im Stand `b0f2524` (Phasen 3.1 bis
3.3 D.1), erhoben am 28.11.2026. Es wurde ausschließlich gemessen. Produktcode,
Effektverhalten, Version 0.8.0 und Build 4 sind unverändert.

Kennzeichnung in diesem Bericht: **Gemessen** sind Werte aus Läufen auf der
genannten Hardware. **Hergeleitet** sind Werte, die aus den produktiven
Geometriefunktionen berechnet oder aus Messwerten umgerechnet wurden.
**Vermutung** bezeichnet eine nicht geprüfte Erklärung.

## Ergebnis

- Alle 24 animierten Szenen halten auf dem Desktop (interne Renderfläche
  2560 × 1440) und in der Editor-Vorschau (640 × 360) die Zielrate von 30 FPS,
  auch nahe den Ressourcenobergrenzen. Die 25. Szene ist statisch und zeichnet
  keine Frames.
- Die realistische komplexe Szene braucht auf dem Desktop rund 3,6 % eines
  CPU-Kerns, 0,14 ms CPU-Kodierung und 0,25 ms GPU-Zeit je Frame. Die größte
  Belastungsszene braucht 3,8 %, 0,25 ms und 0,28 ms.
- Den größten Teil davon verursacht die laufende 30-FPS-Bildschleife selbst,
  nicht Slime. Dieselbe Schleife ohne sichtbaren Slime braucht bereits 3,4 %,
  0,09 ms und 0,24 ms.
- Aus den Messungen folgt **kein Optimierungsbedarf** für Slime auf dieser
  Hardware.

## Messbedingungen

| Punkt | Wert |
|---|---|
| Rechner | Mac Studio, Apple M4 Max (14 CPU-Kerne, 32 GPU-Kerne), 36 GiB |
| System | macOS 27.2.1 (26B131), Swift 6.4.2 |
| Bildschirm | AORUS FV43U, Ausgabeauflösung 3840 × 2160, 1×, 120 Hz, ein Display, Netzbetrieb |
| App | ARM64-Release aus `scripts/build-app.sh`, `dist/slime-phase-3.4/Wupsy.app` |
| Qualität | Balanced, HiDPI-Einstellung, 30 FPS Ziel |
| Interne Renderfläche Desktop | 2560 × 1440 (bestätigt am eingereichten Drawable) |
| Interne Renderfläche Vorschau | 640 × 360 (bestätigt am eingereichten Drawable) |
| Hintergrund | ein synthetisches 2560 × 1440-Bild (dunkle und helle Streifen), eine Bildebene |

Bildschirm- und Renderauflösung sind verschieden: Wupsy zeichnet den Desktop
nicht mit 3840 × 2160. Balanced begrenzt die längere Seite auf 2560 Pixel,
macOS skaliert das Ergebnis auf den Bildschirm. Alle GPU-Zeiten, Flächen und
Prozentangaben dieses Berichts beziehen sich auf die interne Renderfläche, die
Leinwand der Szenen hat ebenfalls 2560 × 1440 Einheiten. Die Skalierung durch
macOS ist nicht Teil der Messung.

### Verfahren

| Messreihe | Programm | Aufwärmen | Messdauer | Durchläufe |
|---|---|---|---|---|
| Desktop | Release-App mit `--benchmark` (vorhandene Diagnose) | 3 s | 30 s | 3, Reihenfolge im 2. umgekehrt |
| Pause je Szene | derselbe Benchmarklauf | 0,35 s | je 2 s | 3 |
| Editor-Vorschau | temporärer Release-Testprozess mit `WSSPreviewSurface` | 4 s | 20 s | 3, Reihenfolge im 2. umgekehrt |
| Offscreen | temporärer Release-Testprozess | – | 900 Frames je Szene und Größe | 5, Reihenfolge abwechselnd |
| Langzeit | temporärer Release-Testprozess mit dem Desktop-`Renderer` | 5 s | 20 min, 10-s-Fenster | 1, dazu 1 Kontrolllauf |

Der temporäre Testprozess wurde mit `-c release -Xswiftc -enable-testing` gebaut.
Er ist nicht das ausgelieferte Programm: Prozess-CPU und Footprint sind nur
innerhalb derselben Messreihe vergleichbar. Er wurde nach den Messungen aus dem
Quellbaum entfernt. Dauerhafte Diagnoseinstrumentierung wurde nicht ergänzt.

Die Offscreen-Messung zeichnet dieselbe Szene ohne Display mit durchgehend
ausgelasteter GPU. Sie dient nur dem **relativen Vergleich** kleiner
Unterschiede: Im Echtzeitbetrieb liegt die GPU-Zeit je Frame bei 2560 × 1440 etwa fünfmal höher.
**Vermutung:** niedrigerer GPU- und CPU-Takt bei kurzer Last im 30-Hz-Abstand.

### Störeinflüsse

- Wupsy und Steam waren vor den Messungen beendet. Das Menüleistenprogramm
  Stats lief durchgehend.
- Die **Desktop-Reihe** (19:23–20:17 Uhr) lief auf ruhigem System, zeitweise mit
  der Musik-App sowie kurzen Spotlight-Aktivitäten.
- **Vorschau, Offscreen, Overhead und Langzeitlauf** (20:44–21:57 Uhr) liefen,
  während zeitweise Safari, Chrome oder Systemdienste aktiv waren. Ihre
  CPU-Werte streuen stärker. Eine erste, durch das Ende der Arbeitssitzung
  abgebrochene Vorschaureihe wurde verworfen und neu gestartet.
- Der Kontrolllauf zum Speicherverlauf lief danach bei normaler Benutzung.
- Der Systemzustand wurde je Lauf protokolliert.

### Messgrößen und Grenzen

| Größe | Herkunft | Bedeutung und Grenze |
|---|---|---|
| Prozess-CPU | `getrusage` | nur der Wupsy-Prozess, 100 % = ein Kern; ohne WindowServer |
| CPU-Kodierung | `SceneMetrics` | Hostzeit um `encode`, ohne Drawable-Bezug und Submit |
| GPU-Zeit | Command-Buffer-Zeitstempel | Ausführungsdauer des Frames, **keine** GPU-Auslastung |
| Präsentationen | Metal-Presented-Handler | nur bestätigte Zeitstempel |
| Footprint | `phys_footprint` | gesamter Prozess |
| Metal-Speicher | `currentAllocatedSize` | Geräteallokation, überlappt mit dem Footprint |
| Draws, Flächen, Tropfen, Ansätze, Fäden | **hergeleitet** | aus den produktiven Frame- und Quad-Funktionen, 120 s Szenenzeit in 30-Hz-Schritten; kein Zähler im Renderer |
| System-GPU-Auslastung, Energie, WindowServer-Kosten | **nicht erfasst** | keine verlässliche Quelle in der vorhandenen Infrastruktur |
| überschattete Fragmente | **nicht erfasst** | die Fläche ist die Summe der Quads, Überlappungen zählen mehrfach |

### Diagnosebedingter Mehraufwand

Gemessen als Prozess-CPU der Vorschau mit und ohne Messsammler, je vier
20-s-Fenster:

| Szene (Vorschau) | CPU % ohne Sammler | CPU % mit Sammler |
|---|---:|---:|
| A1-point-direct | 4,64 (4,49–4,99) | 4,41 (4,23–4,53) |
| E1-complex | 4,45 (4,33–4,58) | 4,53 (4,46–4,69) |

Die Unterschiede liegen in der Streuung; ein Mehraufwand ist nicht nachweisbar.
GPU- und Kodierzeiten gibt es nur mit Sammler, ihr Eigenanteil ist daher nicht
getrennt messbar. Frühere Werte stehen in
[DIAGNOSTICS-PERFORMANCE.md](DIAGNOSTICS-PERFORMANCE.md).

## Testszenen

Erzeugt von
[`scripts/generate-wss-slime-performance-fixtures.py`](../scripts/generate-wss-slime-performance-fixtures.py)
(Ausgabe in das übergebene Verzeichnis). Alle Szenen nutzen dieselbe Leinwand,
denselben Hintergrund, dieselbe Farbe, Deckkraft 1 und Glanz 1. Keine privaten
Wallpaper.

| Szene | Inhalt |
|---|---|
| A0-background | nur Hintergrund; statisch, es werden keine Frames gezeichnet |
| A0b-offscreen-source | eine Quelle außerhalb der Leinwand: 30-FPS-Schleife ohne Slime-Pixel. **Bezugsszene** |
| A1, A2 | eine Punktquelle, direkter Tropfen bzw. hängender Faden, automatischer Zyklus |
| B1-auto | 8 direkte Punktquellen, automatischer Zyklus, Tempo 2 |
| B2-fixed | dieselben 8 Quellen, festes Intervall 0,9 s |
| B3, B4, B5 | B2 mit Zeit- ±50 %, Größen- ±50 % bzw. beiden Variationen |
| B3c, B4c | B2 mit Variation 0,0002 %: Rechenweg der Variation bei praktisch gleicher Geometrie |
| C1, C2 | 8 direkte Quellen, Region 40 × 12 bzw. 300 × 300 px, sonst identisch |
| C3, C4 | dasselbe mit hängenden Fäden, Intervall 2,4 s |
| D1 / D2 / D3 | 8 Punktquellen (4 s, versetzt) / 1 Region 2240 px (0,5 s) / 2 Regionen (je 1 s) |
| D4 / D5 | 4 hängende Punktquellen (6,4 s, versetzt) / 1 hängende Region (1,6 s) |
| E1-complex | 8 Ebenen: hängende und direkte Quellen, Punkte und Regionen, Zeit- und Größenvariation, mehrere fallende Tropfen |
| F1 | 16 direkte Regionsquellen mit je 4 reservierten Fällen (64) |
| F2 | 8 direkte Regionsquellen mit je 8 reservierten Fällen (64) |
| F3 | 16 hängende Regionsquellen, gleichphasig, je 4 reservierte Fälle |
| F4 | F3 mit Breite 36, Länge 300, Tropfen 38 px ±50 %, Ansatz 128 px |

### Sichtbare Aktivität und Renderflächen (hergeleitet)

Werte als Mittel / Maximum. Fläche und Bildanteil gelten für die interne
Renderfläche 2560 × 1440; bei 640 × 360 sind
es 1/16 der Pixel bei gleichen Draws. Zu den Slime-Draws kommt je Frame ein Draw
für das Hintergrundbild; alle liegen im selben Render-Pass, ohne
Zwischentexturen.

| Szene | Ebenen | Slime-Draws | Tropfen sichtbar | davon abgelöst¹ | Ansätze | Fäden | Quad-Fläche kpx | Bildanteil |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| A0-background | 0 | 0,0 / 0 | 0,0 / 0 | 0,0 / 0 | 0,0 / 0 | 0,0 / 0 | 0,0 / 0,0 | 0,00 % |
| A0b-offscreen-source | 1 | 1,7 / 2 | 0,0 / 0 | 0,0 / 0 | 1,0 / 1 | 0,0 / 0 | 0,0 / 0,0 | 0,00 % |
| A1-point-direct | 1 | 1,7 / 2 | 1,0 / 1 | 0,0 / 0 | 1,0 / 1 | 0,0 / 0 | 2,1 / 2,9 | 0,06 % |
| A2-point-hanging | 1 | 1,4 / 2 | 0,9 / 1 | 0,0 / 0 | 1,0 / 1 | 0,6 / 1 | 4,8 / 11,7 | 0,13 % |
| B1-auto | 8 | 13,3 / 14 | 7,9 / 8 | 0,0 / 0 | 8,0 / 8 | 0,0 / 0 | 16,8 / 17,5 | 0,46 % |
| B2-fixed | 8 | 31,0 / 32 | 30,8 / 31 | 22,8 / 23 | 8,0 / 8 | 0,0 / 0 | 48,0 / 49,0 | 1,30 % |
| B3-fixed-time50 | 8 | 31,6 / 35 | 30,8 / 34 | 22,8 / 26 | 8,0 / 8 | 0,0 / 0 | 47,9 / 52,9 | 1,30 % |
| B3c-fixed-time-calc | 8 | 31,0 / 32 | 30,8 / 31 | 22,8 / 23 | 8,0 / 8 | 0,0 / 0 | 48,0 / 49,0 | 1,30 % |
| B4-fixed-size50 | 8 | 31,1 / 32 | 30,8 / 31 | 22,8 / 23 | 8,0 / 8 | 0,0 / 0 | 51,6 / 62,3 | 1,40 % |
| B4c-fixed-size-calc | 8 | 31,0 / 32 | 30,8 / 31 | 22,8 / 23 | 8,0 / 8 | 0,0 / 0 | 48,0 / 49,0 | 1,30 % |
| B5-fixed-both50 | 8 | 31,6 / 35 | 30,8 / 34 | 22,8 / 26 | 8,0 / 8 | 0,0 / 0 | 51,6 / 62,7 | 1,40 % |
| C1-direct-small | 8 | 30,8 / 31 | 30,8 / 31 | 24,8 / 25 | 6,0 / 6 | 0,0 / 0 | 46,0 / 46,7 | 1,25 % |
| C2-direct-large | 8 | 30,8 / 31 | 30,8 / 31 | 24,8 / 25 | 6,0 / 6 | 0,0 / 0 | 46,0 / 46,7 | 1,25 % |
| C3-hanging-small | 8 | 17,3 / 18 | 14,4 / 15 | 6,4 / 7 | 8,7 / 9 | 6,8 / 7 | 58,5 / 59,3 | 1,59 % |
| C4-hanging-large | 8 | 17,3 / 18 | 14,4 / 15 | 6,4 / 7 | 8,7 / 9 | 6,8 / 7 | 58,5 / 59,3 | 1,59 % |
| D1-8points-direct | 8 | 13,1 / 14 | 6,9 / 7 | 0,0 / 0 | 8,0 / 8 | 0,0 / 0 | 16,2 / 17,3 | 0,44 % |
| D2-1region-direct | 1 | 6,9 / 7 | 6,9 / 7 | 5,5 / 6 | 1,3 / 2 | 0,0 / 0 | 10,3 / 10,8 | 0,28 % |
| D3-2regions-direct | 2 | 6,9 / 7 | 6,9 / 7 | 5,5 / 6 | 1,3 / 2 | 0,0 / 0 | 10,3 / 10,8 | 0,28 % |
| D4-4points-hanging | 4 | 5,6 / 6 | 2,4 / 3 | 0,0 / 0 | 4,0 / 4 | 0,9 / 1 | 11,5 / 16,7 | 0,31 % |
| D5-1region-hanging | 1 | 2,7 / 4 | 2,4 / 3 | 1,4 / 2 | 1,1 / 2 | 0,9 / 1 | 8,2 / 13,3 | 0,22 % |
| E1-complex | 8 | 15,5 / 20 | 12,7 / 15 | 6,3 / 9 | 7,1 / 9 | 2,2 / 4 | 30,2 / 48,7 | 0,82 % |
| F1-16direct-64falls | 16 | 70,3 / 71 | 70,3 / 71 | 58,7 / 59 | 11,6 / 12 | 0,0 / 0 | 104,6 / 105,7 | 2,84 % |
| F2-8direct-8each | 8 | 70,9 / 71 | 70,9 / 71 | 59,2 / 60 | 11,7 / 12 | 0,0 / 0 | 105,6 / 106,2 | 2,86 % |
| F3-16hanging-64falls | 16 | 65,4 / 80 | 59,6 / 64 | 43,3 / 48 | 17,6 / 32 | 13,8 / 16 | 166,1 / 262,4 | 4,51 % |
| F4-16hanging-large | 16 | 63,0 / 80 | 57,2 / 64 | 40,9 / 48 | 17,6 / 32 | 14,1 / 16 | 518,4 / 899,7 | 14,06 % |

¹ Tropfen in eigenen lokalen Quads (feste Intervalle und ausgeblendete
Regionsansätze). Im automatischen Zyklus zählt der fallende Tropfen zur Quelle.

### Erreichte Ressourcengrenzen

- 16 Ebenen und 64 reservierte fallende Tropfen (F1, F3, F4); 8 je Quelle (F2).
- Gleichzeitig sichtbar waren höchstens 59 bis 60 abgelöste Tropfen (F1, F2),
  zusammen mit den sich bildenden 71 Tropfen.
- 16 aktive Fäden und 32 Ansätze wurden in F3 und F4 als Spitzenwerte erreicht.
  Dort waren höchstens 48 abgelöste Tropfen sichtbar. Die Reservierung von 64
  rechnet mit der vollen Fallstrecke und ist deshalb höher als die sichtbare
  Zahl. Alle Höchstwerte zugleich sind mit hängenden Quellen in diesem Aufbau
  nicht erreicht worden.
- Keine Grenze wurde erhöht oder umgangen.

## Desktop, 2560 × 1440 (gemessen)

Mittel (Minimum–Maximum) aus drei Läufen der Release-App. „Δ A0b“ ist hier und
in der Vorschautabelle die Differenz der ungerundeten Mittelwerte; gegenüber den
gerundeten Spalten kann sie um eine Einheit der letzten Stelle abweichen.

| Szene | Präs./s | CPU % eines Kerns | Δ A0b | CPU-Kodierung ms | Δ A0b | GPU ms | Δ A0b | Footprint MiB | Metal MiB |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| A0-background | keine Frames | 0,05 (0,04–0,05) | – | – | – | – | – | 102,8 | 35,1 |
| A0b-offscreen-source | 30,00 | 3,39 (3,26–3,65) | ±0,00 | 0,094 (0,086–0,109) | ±0,000 | 0,241 (0,237–0,247) | ±0,000 | 314,8 | 49,9 |
| A1-point-direct | 29,99 | 3,37 (3,23–3,63) | −0,02 | 0,094 (0,085–0,107) | −0,001 | 0,249 (0,245–0,254) | +0,008 | 314,8 | 49,9 |
| A2-point-hanging | 29,99 | 3,47 (3,34–3,66) | +0,08 | 0,103 (0,094–0,114) | +0,008 | 0,250 (0,248–0,255) | +0,009 | 314,8 | 49,9 |
| B1-auto | 29,99 | 3,42 (3,27–3,66) | +0,02 | 0,111 (0,103–0,126) | +0,017 | 0,250 (0,245–0,257) | +0,009 | 314,8 | 49,9 |
| B2-fixed | 30,00 | 3,62 (3,42–3,94) | +0,23 | 0,150 (0,138–0,168) | +0,055 | 0,248 (0,244–0,257) | +0,007 | 316,3 | 49,9 |
| B3-fixed-time50 | 30,01 | 3,56 (3,41–3,69) | +0,16 | 0,149 (0,139–0,157) | +0,055 | 0,249 (0,246–0,251) | +0,008 | 316,1 | 49,9 |
| B3c-fixed-time-calc | 30,00 | 3,51 (3,39–3,70) | +0,12 | 0,145 (0,137–0,157) | +0,051 | 0,247 (0,245–0,252) | +0,007 | 316,0 | 49,9 |
| B4-fixed-size50 | 30,01 | 3,54 (3,40–3,69) | +0,14 | 0,148 (0,139–0,157) | +0,053 | 0,247 (0,245–0,251) | +0,007 | 315,9 | 49,9 |
| B4c-fixed-size-calc | 30,00 | 3,51 (3,44–3,63) | +0,11 | 0,146 (0,141–0,154) | +0,051 | 0,246 (0,244–0,249) | +0,006 | 315,8 | 49,9 |
| B5-fixed-both50 | 30,00 | 3,47 (3,40–3,56) | +0,07 | 0,144 (0,140–0,152) | +0,050 | 0,248 (0,247–0,249) | +0,007 | 316,0 | 49,9 |
| C1-direct-small | 30,00 | 3,19 (2,75–3,44) | −0,21 | 0,131 (0,113–0,141) | +0,036 | 0,230 (0,198–0,248) | −0,011 | 316,0 | 49,9 |
| C2-direct-large | 29,99 | 3,47 (3,38–3,57) | +0,07 | 0,142 (0,133–0,149) | +0,048 | 0,246 (0,244–0,248) | +0,005 | 316,1 | 49,9 |
| C3-hanging-small | 29,99 | 3,45 (3,37–3,58) | +0,06 | 0,146 (0,139–0,156) | +0,051 | 0,249 (0,249–0,250) | +0,008 | 315,0 | 49,9 |
| C4-hanging-large | 30,00 | 3,49 (3,48–3,51) | +0,10 | 0,148 (0,148–0,149) | +0,054 | 0,249 (0,248–0,250) | +0,008 | 314,9 | 49,9 |
| D1-8points-direct | 30,00 | 3,39 (3,35–3,44) | ±0,00 | 0,113 (0,108–0,118) | +0,019 | 0,248 (0,247–0,250) | +0,007 | 315,0 | 49,9 |
| D2-1region-direct | 30,00 | 3,29 (3,26–3,32) | −0,10 | 0,097 (0,094–0,101) | +0,003 | 0,247 (0,245–0,249) | +0,007 | 314,7 | 49,9 |
| D3-2regions-direct | 30,00 | 3,48 (3,30–3,81) | +0,09 | 0,108 (0,099–0,123) | +0,014 | 0,251 (0,246–0,258) | +0,010 | 314,8 | 49,9 |
| D4-4points-hanging | 29,99 | 3,37 (3,32–3,40) | −0,03 | 0,109 (0,105–0,112) | +0,015 | 0,247 (0,245–0,248) | +0,006 | 314,9 | 49,9 |
| D5-1region-hanging | 30,00 | 3,29 (3,27–3,30) | −0,11 | 0,097 (0,095–0,099) | +0,002 | 0,248 (0,246–0,251) | +0,007 | 314,9 | 49,9 |
| E1-complex | 29,99 | 3,56 (3,38–3,91) | +0,17 | 0,143 (0,132–0,164) | +0,048 | 0,250 (0,248–0,255) | +0,010 | 315,0 | 49,9 |
| F1-16direct-64falls | 30,00 | 3,69 (3,63–3,73) | +0,30 | 0,206 (0,201–0,211) | +0,112 | 0,250 (0,249–0,250) | +0,009 | 316,2 | 49,9 |
| F2-8direct-8each | 30,00 | 3,62 (3,56–3,70) | +0,22 | 0,191 (0,186–0,199) | +0,097 | 0,249 (0,249–0,250) | +0,008 | 316,4 | 49,9 |
| F3-16hanging-64falls | 30,00 | 3,78 (3,72–3,85) | +0,39 | 0,249 (0,243–0,254) | +0,155 | 0,253 (0,252–0,254) | +0,012 | 316,2 | 49,9 |
| F4-16hanging-large | 30,00 | 3,83 (3,78–3,90) | +0,44 | 0,253 (0,247–0,257) | +0,158 | 0,280 (0,279–0,282) | +0,040 | 316,1 | 49,9 |

## Editor-Live-Vorschau, 640 × 360 (gemessen)

Mittel (Minimum–Maximum) aus drei Läufen. Gemessen wurde die Renderfläche des
Editors ohne Inspector, Canvas und übrige Editoroberfläche. Prozess-CPU und
Footprint stammen aus dem Testprozess und sind nicht mit der Desktop-Tabelle
vergleichbar. Die CPU-Differenzen liegen durchweg in der Streuung.

| Szene | Präs./s | CPU % eines Kerns | Δ A0b | CPU-Kodierung ms | Δ A0b | GPU ms | Δ A0b | Footprint MiB | Metal MiB |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| A0-background | keine Frames | 0,22 (0,20–0,23) | – | – | – | – | – | 60,9 | 22,6 |
| A0b-offscreen-source | 30,00 | 4,38 (3,82–5,08) | ±0,00 | 0,105 (0,083–0,128) | ±0,000 | 0,024 (0,022–0,026) | ±0,000 | 258,7 | 22,6 |
| A1-point-direct | 30,00 | 4,12 (3,85–4,57) | −0,27 | 0,097 (0,083–0,110) | −0,008 | 0,027 (0,026–0,028) | +0,003 | 258,7 | 22,6 |
| A2-point-hanging | 30,00 | 3,92 (3,82–4,11) | −0,46 | 0,094 (0,086–0,108) | −0,011 | 0,030 (0,030–0,031) | +0,007 | 258,7 | 22,6 |
| B1-auto | 30,01 | 4,07 (3,82–4,51) | −0,32 | 0,114 (0,104–0,132) | +0,008 | 0,027 (0,027–0,028) | +0,004 | 258,8 | 22,6 |
| B2-fixed | 30,00 | 4,44 (3,98–5,25) | +0,06 | 0,149 (0,135–0,168) | +0,044 | 0,027 (0,027–0,027) | +0,003 | 258,9 | 22,6 |
| B3-fixed-time50 | 30,01 | 4,14 (3,92–4,33) | −0,25 | 0,148 (0,135–0,161) | +0,042 | 0,027 (0,027–0,027) | +0,003 | 258,9 | 22,6 |
| B3c-fixed-time-calc | 29,99 | 4,18 (4,08–4,29) | −0,21 | 0,146 (0,140–0,152) | +0,040 | 0,026 (0,026–0,027) | +0,003 | 258,9 | 22,6 |
| B4-fixed-size50 | 30,00 | 4,19 (4,13–4,24) | −0,20 | 0,146 (0,144–0,150) | +0,041 | 0,027 (0,026–0,028) | +0,004 | 259,0 | 22,6 |
| B4c-fixed-size-calc | 30,01 | 4,22 (4,08–4,40) | −0,16 | 0,149 (0,141–0,157) | +0,044 | 0,027 (0,026–0,028) | +0,003 | 259,0 | 22,6 |
| B5-fixed-both50 | 30,01 | 4,14 (4,05–4,18) | −0,25 | 0,145 (0,138–0,149) | +0,039 | 0,027 (0,027–0,027) | +0,003 | 259,0 | 22,6 |
| C1-direct-small | 29,98 | 4,07 (3,93–4,19) | −0,32 | 0,139 (0,137–0,140) | +0,034 | 0,027 (0,027–0,028) | +0,003 | 259,1 | 22,6 |
| C2-direct-large | 30,00 | 4,06 (3,91–4,26) | −0,32 | 0,143 (0,132–0,155) | +0,037 | 0,027 (0,027–0,028) | +0,004 | 259,1 | 22,6 |
| C3-hanging-small | 30,00 | 4,06 (3,85–4,34) | −0,33 | 0,147 (0,137–0,165) | +0,042 | 0,030 (0,029–0,030) | +0,006 | 258,9 | 22,6 |
| C4-hanging-large | 29,99 | 4,12 (4,02–4,21) | −0,26 | 0,149 (0,141–0,156) | +0,043 | 0,030 (0,029–0,030) | +0,006 | 258,9 | 22,6 |
| D1-8points-direct | 30,02 | 4,26 (3,91–4,56) | −0,13 | 0,124 (0,108–0,135) | +0,019 | 0,028 (0,027–0,029) | +0,004 | 258,9 | 22,6 |
| D2-1region-direct | 29,99 | 4,21 (3,96–4,54) | −0,18 | 0,115 (0,103–0,131) | +0,010 | 0,028 (0,026–0,030) | +0,005 | 258,9 | 22,6 |
| D3-2regions-direct | 29,99 | 4,19 (4,00–4,34) | −0,19 | 0,115 (0,098–0,125) | +0,009 | 0,028 (0,027–0,029) | +0,004 | 258,9 | 22,6 |
| D4-4points-hanging | 30,00 | 4,03 (3,88–4,23) | −0,35 | 0,119 (0,107–0,129) | +0,014 | 0,031 (0,029–0,033) | +0,008 | 258,9 | 22,6 |
| D5-1region-hanging | 30,00 | 4,17 (3,84–4,36) | −0,22 | 0,114 (0,094–0,124) | +0,008 | 0,031 (0,029–0,032) | +0,007 | 259,0 | 22,6 |
| E1-complex | 29,98 | 4,23 (3,93–4,39) | −0,16 | 0,150 (0,132–0,161) | +0,045 | 0,030 (0,029–0,031) | +0,006 | 259,0 | 22,6 |
| F1-16direct-64falls | 30,00 | 4,42 (4,15–4,57) | +0,04 | 0,212 (0,196–0,222) | +0,106 | 0,032 (0,031–0,033) | +0,008 | 259,2 | 22,6 |
| F2-8direct-8each | 30,00 | 4,33 (4,05–4,62) | −0,06 | 0,196 (0,179–0,208) | +0,090 | 0,031 (0,030–0,031) | +0,007 | 259,2 | 22,6 |
| F3-16hanging-64falls | 30,00 | 4,59 (4,31–4,86) | +0,20 | 0,253 (0,247–0,262) | +0,148 | 0,034 (0,033–0,035) | +0,010 | 259,3 | 22,6 |
| F4-16hanging-large | 29,98 | 4,69 (4,41–4,97) | +0,31 | 0,247 (0,234–0,255) | +0,142 | 0,048 (0,045–0,054) | +0,025 | 258,1 | 22,8 |

## Offscreen-Vergleich (gemessen)

Je Durchlauf wurde die GPU-Zeit über 900 Frames gemittelt; angegeben ist für
beide Renderflächen der Median der fünf Durchlaufmittel, bei 2560 × 1440 in
Klammern deren Spanne. „Δ A0b“ ist die Differenz der angezeigten Werte zur Zeile
A0b. CPU-Kodierung ist ebenfalls der Median der Durchlaufmittel bei
2560 × 1440.

Korrektur (Phase 3.4.1): In der ersten Fassung stammten beide Δ-Spalten und die
Spalte 640 × 360 aus dem Median der Einzelframes, die Spalte 2560 × 1440 dagegen
aus den Durchlaufmitteln. Die Tabelle wurde aus denselben Rohdaten neu
berechnet; es wurde nicht neu gemessen.

| Szene | GPU ms 2560×1440 | Δ A0b | GPU ms 640×360 | Δ A0b | CPU-Kodierung ms | Slime-Framerechnung µs² |
|---|---:|---:|---:|---:|---:|---:|
| A0-background | 0,0491 (0,0485–0,0514) | +0,0002 | 0,0100 | +0,0003 | 0,0059 | 0,00 |
| A0b-offscreen-source | 0,0489 (0,0480–0,0497) | ±0,0000 | 0,0097 | ±0,0000 | 0,0067 | 0,06 |
| A1-point-direct | 0,0513 (0,0495–0,0523) | +0,0024 | 0,0124 | +0,0027 | 0,0068 | 0,06 |
| A2-point-hanging | 0,0517 (0,0503–0,0521) | +0,0028 | 0,0142 | +0,0045 | 0,0072 | 0,32 |
| B1-auto | 0,0526 (0,0510–0,0528) | +0,0037 | 0,0131 | +0,0034 | 0,0112 | 0,49 |
| B2-fixed | 0,0546 (0,0543–0,0551) | +0,0057 | 0,0137 | +0,0040 | 0,0168 | 1,44 |
| B3-fixed-time50 | 0,0543 (0,0527–0,0554) | +0,0054 | 0,0138 | +0,0041 | 0,0171 | 1,83 |
| B3c-fixed-time-calc | 0,0552 (0,0540–0,0562) | +0,0063 | 0,0138 | +0,0041 | 0,0170 | 1,81 |
| B4-fixed-size50 | 0,0544 (0,0530–0,0556) | +0,0055 | 0,0139 | +0,0042 | 0,0169 | 1,84 |
| B4c-fixed-size-calc | 0,0542 (0,0524–0,0547) | +0,0053 | 0,0138 | +0,0041 | 0,0170 | 1,85 |
| B5-fixed-both50 | 0,0549 (0,0547–0,0554) | +0,0060 | 0,0140 | +0,0043 | 0,0171 | 1,83 |
| C1-direct-small | 0,0549 (0,0542–0,0559) | +0,0060 | 0,0141 | +0,0044 | 0,0168 | 1,87 |
| C2-direct-large | 0,0558 (0,0551–0,0568) | +0,0069 | 0,0141 | +0,0044 | 0,0168 | 1,85 |
| C3-hanging-small | 0,0595 (0,0591–0,0600) | +0,0106 | 0,0145 | +0,0048 | 0,0174 | 3,63 |
| C4-hanging-large | 0,0588 (0,0585–0,0601) | +0,0099 | 0,0147 | +0,0050 | 0,0175 | 3,62 |
| D1-8points-direct | 0,0526 (0,0504–0,0535) | +0,0037 | 0,0132 | +0,0035 | 0,0110 | 0,49 |
| D2-1region-direct | 0,0527 (0,0513–0,0529) | +0,0038 | 0,0126 | +0,0029 | 0,0086 | 0,32 |
| D3-2regions-direct | 0,0525 (0,0514–0,0531) | +0,0036 | 0,0130 | +0,0033 | 0,0090 | 0,45 |
| D4-4points-hanging | 0,0540 (0,0534–0,0546) | +0,0051 | 0,0141 | +0,0044 | 0,0104 | 1,24 |
| D5-1region-hanging | 0,0522 (0,0516–0,0530) | +0,0033 | 0,0140 | +0,0043 | 0,0081 | 0,50 |
| E1-complex | 0,0549 (0,0534–0,0566) | +0,0060 | 0,0142 | +0,0045 | 0,0146 | 2,28 |
| F1-16direct-64falls | 0,0591 (0,0584–0,0600) | +0,0102 | 0,0161 | +0,0064 | 0,0287 | 4,17 |
| F2-8direct-8each | 0,0601 (0,0593–0,0609) | +0,0112 | 0,0160 | +0,0063 | 0,0258 | 2,85 |
| F3-16hanging-64falls | 0,0675 (0,0673–0,0684) | +0,0186 | 0,0173 | +0,0076 | 0,0356 | 9,48 |
| F4-16hanging-large | 0,1272 (0,1251–0,1276) | +0,0783 | 0,0241 | +0,0144 | 0,0328 | 9,36 |

² Nur die Frame-Funktionen aller Slime-Ebenen eines Frames, ohne Metal, in enger
Schleife gemessen.

## Langzeitverhalten (gemessen)

Szene E1, 20 Minuten, Desktop-Renderer bei 2560 × 1440. Das sind je Quelle
mehr als hundert Ereignisse; die Auswertung der Slime-Zeit ist zustandslos, ein
Wachstum mit der Laufzeit müsste sich in diesem Zeitraum als stetiger Anstieg
zeigen. Das Fenster meldete sich für macOS als verdeckt, die Präsentationen
wurden dennoch bestätigt.

| Minute | Präs./s (10-s-Fenster) | CPU % | CPU-Kodierung ms | GPU ms | Footprint MiB | Metal MiB |
|---|---:|---:|---:|---:|---:|---:|
| 0–5 | 29,91–30,10 | 5,58 | 0,198 | 0,260 | 278,66 → 278,87 | 49,9 |
| 5–10 | 29,91–30,09 | 5,62 | 0,201 | 0,260 | 278,88 → 279,09 | 49,9 |
| 10–15 | 29,92–30,09 | 5,27 | 0,181 | 0,243 | 279,11 → 279,20 | 49,9 |
| 15–20 | 29,92–30,08 | 5,29 | 0,179 | 0,257 | 279,20 → 279,31 | 49,9 |

Anschließend fünf Pause-Zyklen:

| Phase | Dauer s | Einreichungen | CPU % | Footprint MiB (Mittel)³ | Metal MiB |
|---|---:|---:|---:|---:|---:|
| Pause 1 | 61 | 0 | 0,20 | 84,5 | 49,2 |
| Fortgesetzt 1 | 10 | 301 | 5,61 | 278,6 | 49,2 |
| Pause 2 | 10 | 0 | 0,21 | 103,9 | 49,2 |
| Fortgesetzt 2 | 10 | 301 | 5,46 | 278,7 | 49,2 |
| Pause 3 | 10 | 0 | 0,22 | 104,1 | 49,2 |
| Fortgesetzt 3 | 10 | 302 | 4,84 | 278,7 | 49,2 |
| Pause 4 | 10 | 0 | 0,20 | 104,1 | 49,2 |
| Fortgesetzt 4 | 10 | 302 | 4,84 | 278,7 | 49,2 |
| Pause 5 | 10 | 0 | 0,19 | 103,9 | 49,2 |
| Fortgesetzt 5 | 10 | 302 | 5,22 | 278,7 | 49,2 |

³ Der Mittelwert enthält den Übergang unmittelbar nach dem Pausieren.

### Kontrolllauf ohne Slime-Pixel

Szene A0b, gleiche Dauer, gleiches Verfahren:

| Minute | Präs./s (10-s-Fenster) | CPU % | CPU-Kodierung ms | GPU ms | Footprint MiB | Metal MiB |
|---|---:|---:|---:|---:|---:|---:|
| 0–5 | 29,89–30,08 | 5,33 | 0,141 | 0,247 | 278,66 → 278,99 | 49,9 |
| 5–10 | 29,94–30,08 | 5,54 | 0,148 | 0,245 | 279,00 → 279,14 | 49,9 |
| 10–15 | 29,92–30,08 | 5,60 | 0,150 | 0,233 | 279,14 → 279,27 | 49,9 |
| 15–20 | 29,92–30,09 | 5,82 | 0,161 | 0,228 | 279,27 → 279,49 | 49,9 |

### Bewertung des Speicherverlaufs

Kein Hinweis auf ein durch Slime verursachtes oder unbegrenztes Wachstum:

- Der Metal-Speicher blieb in beiden Läufen unverändert bei 49,9 MiB, nach den
  Pausen bei 49,2 MiB.
- Der Footprint stieg mit E1 in 20 Minuten um 0,66 MiB. Der Kontrolllauf ohne
  Slime-Pixel stieg um 0,83 MiB, also mindestens ebenso stark. **Hergeleitet**
  aus je einem Lauf: Der Anstieg hängt nicht an sichtbarer Slime-Geometrie oder
  der Zahl der Tropfen. Die Kontrollszene rechnet allerdings weiterhin eine
  Quelle.
- Nach Pause und Fortsetzen lag der Footprint in beiden Läufen wieder auf dem
  Anfangswert (278,7 bzw. 278,8 MiB).
- Die Ursache des kleinen Anstiegs ist nicht geklärt. **Vermutung:** die
  laufende Bildschleife oder die im Testprozess gesammelten Messzeilen.
  Läufe über 20 Minuten hinaus wurden nicht geprüft.
- Die Präsentationsrate blieb in allen 10-s-Fenstern zwischen 29,9 und
  30,1 FPS; wiederkehrende Ereignisse zeigten keine Ausschläge.

## Pause und Fortsetzen (gemessen)

| Desktop (Release-App), 2-s-Fenster | Fenster | Einreichungen | GPU-Abschlüsse | CPU % | Footprint MiB |
|---|---:|---:|---:|---:|---:|
| läuft | 72 | 60–64 | 60–64 | 3,47 (3,12–3,92) | 315,5 (314,3–316,6) |
| pausiert | 72 | 0–0 | 0–0 | 0,03 (0,02–0,04) | 121,5 (120,3–122,5) |
| fortgesetzt | 72 | 60–64 | 60–64 | 3,55 (3,24–4,43) | 315,8 (314,6–316,8) |

- In allen 75 Pausenfenstern der animierten und statischen Läufe gab es keine
  fortlaufenden Einreichungen; die Szenenzeit stand still.
  Die Tabelle zählt die animierten Szenen.
- Der Player blieb erhalten, das Fenster sichtbar, das Fortsetzen lieferte
  wieder 30 FPS, Stop gab die Ressourcen frei.
- In der Vorschau waren die Einreichungen während der Pause in allen 75 Läufen
  null; die Prozess-CPU lag auf dem Niveau der statischen Szene.
- Einzelbildschritte und das unterbrechungsfreie Fortsetzen wurden nicht
  verändert und hier nicht erneut geprüft.

## Antworten

Realtime-Werte beziehen sich auf den Desktop, kleine Unterschiede auf die
Offscreen-Messung bei 2560 × 1440.

1. **Eine einzelne Quelle** ist in Echtzeit kaum von der leeren Bildschleife zu
   unterscheiden: gleiche CPU-Last, Kodierung −0,001 ms (direkt) bzw. +0,008 ms
   (hängend), GPU +0,008 bzw. +0,009 ms, gleicher Speicher. Offscreen kostet sie
   etwa 0,002 bis 0,003 ms GPU-Zeit.
2. **Anzahl sichtbarer Tropfen:** Von 8 (B1) über 31 (B2) auf 71 (F2) steigt die
   Kodierung von 0,11 über 0,15 auf 0,19 ms und die Offscreen-GPU-Zeit von
   0,053 über 0,055 auf 0,060 ms. Der Zuwachs ist klein und wächst mit den
   Draws. **Hergeleitet:** etwa 1 bis 2,5 µs CPU-Kodierung je zusätzlichem Draw
   im Echtzeitbetrieb.
3. **Hängende Fäden** kosten mehr als direkte Tropfen. **Vermutung** aus dem
   Code: Ihr Fragmentshader wertet die Mittellinie aus 12 Segmenten aus, und ihre
   Quads sind größer; die Anteile wurden nicht getrennt gemessen. Eine
   Quelle: weniger als 0,001 ms GPU Unterschied zum direkten Tropfen. 14 Fäden (F3 gegen F1):
   +0,008 ms GPU offscreen und rund +0,04 ms Kodierung. Große Geometrie (F4) ist der
   teuerste Fall: +0,08 ms offscreen, +0,04 ms in Echtzeit, bei 14 % Bildanteil
   statt 4,5 %.
4. **Variation:** Der Rechenweg selbst (B3c, B4c gegen B2) erhöht die
   Framerechnung für 8 Quellen von 1,4 auf 1,8 µs; in Kodierung, GPU und
   Prozess-CPU ist er nicht messbar. Die geänderte Geometrie wirkt ebenfalls
   kaum: Größenvariation vergrößert die mittlere Fläche um 7,5 %, ohne
   messbaren Zeitunterschied. Für die Positionsvariation (C1 gegen B2, mit
   ausgeblendeten statt dauerhaften Ansätzen und etwas anderer Ankerhöhe) gilt dasselbe.
5. **Größe der Startregion:** kein Einfluss. C1/C2 und C3/C4 haben dieselben
   Draws, Flächen und Tropfenzahlen, die Messwerte liegen in der Streuung.
   Weit auseinanderliegende Ereignisse erzeugen keine größeren Renderflächen,
   **hergeleitet** aus dem Code, weil jedes Ereignis eigene lokale Quads hat.
6. **Fläche gegen Punkte:** Bei gleicher Tropfen- und Fadenzahl ist die
   Flächenquelle geringfügig günstiger (D2 gegen D1: 6,9 statt 13,1 Draws,
   −0,016 ms Kodierung, −0,1 Prozentpunkte CPU, GPU gleich; D5 gegen D4:
   −0,012 ms Kodierung). **Vermutung** zum Grund: Punktquellen zeigen dauerhaft
   ihren Ansatz (8 bzw. 4), Regionsquellen nur zeitweise (im Mittel 1,3 bzw.
   1,1). Die Bilder sind also nicht gleichwertig, und der Vorteil ist praktisch
   bedeutungslos.
7. **Komplexe Szene (E1):** komfortabel. 30 FPS, 3,6 % eines Kerns, Kodierung und
   GPU-Zeit jeweils unter 1 % des Framebudgets von 33,3 ms.
8. **Nahe den Obergrenzen:** kein Einbruch. 30 FPS in allen F-Szenen, höchstens
   3,8 % CPU, 0,25 ms Kodierung, 0,28 ms GPU, Metal-Speicher unverändert,
   Footprint etwa 1,4 MiB über der Einzelquelle.
9. **Speicherwachstum oder unnötige Arbeit:** kein Hinweis auf ein durch Slime
   verursachtes Wachstum (Kontrolllauf, siehe Speicherbewertung). Der
   Metal-Speicher blieb konstant, in der Pause wird nichts eingereicht, statische
   Szenen zeichnen keine Frames. Eine Quelle ohne sichtbares Pixel (A0b) wird
   weiterhin kodiert; das kostet praktisch nichts.
10. **Optimierungsbedarf:** nein, siehe unten.

## Bewertung des Optimierungsbedarfs

Auf dieser Hardware wird keine Slime-Optimierung empfohlen. Selbst die größte
gemessene Belastung liegt bei etwa 1 % des Framebudgets für CPU-Kodierung und
GPU-Ausführung. Denkbare Maßnahmen wie das Bündeln von Draws, engere Quads oder
das Auslassen unsichtbarer Quellen ließen nach diesen Messungen höchstens
Zehntelmillisekunden erwarten (**Vermutung**, nicht erprobt) und werden nicht
vorgeschlagen. Der Projektverantwortliche hat die Ergebnisse am 28.11.2026
akzeptiert.

Nicht auf Slime zurückzuführende Beobachtung für eine mögliche spätere
Betrachtung: Eine laufende Bildschleife (A0b) belegt auf dem Desktop rund
315 MiB Footprint gegenüber 103 MiB beim statischen Hintergrund und braucht
3,4 % statt 0,05 % CPU. Die Ursache des Speicherunterschieds wurde nicht
untersucht.

Während der Pause sinkt der Desktop-Footprint der animierten Szenen von rund
315 auf rund 121 MiB (2-s-Fenster), während der Metal-Speicher bei 49,9 MiB
bleibt. Auch das wurde nicht untersucht.

Nachtrag 0.9.1: Beide Beobachtungen wurden später weiter eingegrenzt, siehe
[Grafikregionen im laufenden Rendern](#grafikregionen-im-laufenden-rendern-091).

Nebenbefund: Der Benchmarkbericht nennt reine Slime-Szenen im Feld
`sceneShader` „WSS clouds v1“. Das betrifft nur diese Diagnosebezeichnung und
wurde nicht geändert.

## Einschränkungen

- Nur ein Mac (M4 Max) mit einem 1×-Display. Keine Aussage über andere Apple-
  Chips, Laptops im Batteriebetrieb, Retina-Displays, mehrere Displays, 60 FPS,
  die Qualität Original mit größerer Renderfläche oder VMs.
- Energie, Temperatur, WindowServer-Kosten und systemweite GPU-Auslastung wurden
  nicht gemessen.
- Drei Läufe je Szene zeigen die Streuung nur grob. CPU-Unterschiede unter etwa
  0,3 Prozentpunkten, Kodierunterschiede unter etwa 0,02 ms und
  GPU-Unterschiede unter etwa 0,01 ms in Echtzeit sind nicht belastbar.
- Draws und Flächen sind aus dem Produktcode nachgebildet, nicht im Renderer
  gezählt.

## Rohdaten und Wiederholung

Die Rohdaten (darunter 75 Benchmarkberichte der Desktop-Reihe), der damalige
Ablauf, die Auswertungsskripte und der temporäre Testprozess sind nicht Teil des
Repositorys.

Spätere Vergleiche laufen als Kurzbenchmark mit
`scripts/benchmark-slime.py`, siehe [BENCHMARKS.md](BENCHMARKS.md). Die
umfangreiche Messreihe dieses Berichts bleibt Referenz und wird nicht
standardmäßig wiederholt. Werte aus kurzen Läufen nicht direkt mit den Tabellen
oben vergleichen, sondern zwei Kurzbenchmarks gleichen Profils miteinander.

## Abschlussmessung Phase 4.6

Erhoben am 30.11.2026 für den vollständigen Slime-Effekt im Stand `173046d`
(Phasen 1 bis 5.5), abgenommen am selben Tag. Es wurde ausschließlich gemessen;
am Produktcode wurde nichts geändert. **Ergebnis: Die geplante
Slime-Entwicklung ist ohne weitere Optimierung vorerst abgeschlossen.**

### Bedingungen

| Punkt | Wert |
|---|---|
| Rechner und System | Mac Studio M4 Max, 36 GiB, macOS 27.2.1 (26B131), Swift 6.4.2 |
| Bildschirm | AORUS FV43U, 3840 × 2160, 120 Hz, Netzbetrieb |
| App | frischer ARM64-Release, Binärdatei SHA-256 `4f1fbb94e4a85114…` |
| Profil | Balanced, 30 FPS, intern 2560 × 1440; Editorfläche 640 × 360 |
| Desktop | `--benchmark`, 3 s Aufwärmen, 2 × 20 s je Szene, zweiter Durchlauf in umgekehrter Reihenfolge |
| Zusatzblöcke | berechnete Last, Editorfläche, Pause und 3 min Dauerlauf, Maskenvorbereitung |
| Dauer | 22,8 min für die Reihe, 4,3 min für die Gegenprobe; Grenze 30 min |

Vor der Reihe bestätigte ein 33-s-Test Präsentationen, Zielrate und
Renderfläche. Wupsy und Steam waren beendet. Safari (vermutlich mit
Wiedergabe), Mail, Musik und Stats liefen; der Schreibtisch war nur teilweise
sichtbar. Alle 34 Läufe und vier Blöcke waren gültig.

Szenen und Verfahren stehen in [BENCHMARKS.md](BENCHMARKS.md).

### Desktop (gemessen)

Mittel aus zwei Läufen der Release-App.

| Szene | Präs./s | CPU % eines Kerns | CPU-Kodierung ms | GPU ms | Footprint MiB | Metal MiB |
|---|---:|---:|---:|---:|---:|---:|
| A0-background (statisch) | 0 | 0,08 | – | – | 103,4 | 35,1 |
| A0b-offscreen-source | 29,98 | 5,76 | 0,198 | 0,271 | 315,6 | 49,9 |
| A2-point-hanging | 30,00 | 5,80 | 0,204 | 0,279 | 315,3 | 49,9 |
| E1-complex | 29,98 | 6,13 | 0,302 | 0,278 | 315,3 | 49,9 |
| G-B0-flow | 29,99 | 9,29 | 1,389 | 0,339 | 372,7 | 49,9 |
| G-B1-flow-perspective | 29,97 | 9,39 | 1,485 | 0,343 | 372,8 | 49,9 |
| G-B2-flow-merging | 30,00 | 11,74 | 2,192 | 0,483 | 372,9 | 50,0 |
| G-B3-flow-depth | 29,99 | 10,96 | 1,998 | 0,570 | 396,4 | 70,0 |
| G-C1-puddles-generated | 30,01 | 5,74 | 0,215 | 0,322 | 326,6 | 55,0 |
| G-C2-puddles-painted | 29,98 | 5,48 | 0,216 | 0,303 | 326,8 | 55,0 |
| G-C3-drops-no-reactions | 30,00 | 6,98 | 0,583 | 0,324 | 326,7 | 55,0 |
| G-C4-drops-reactions | 29,98 | 7,23 | 0,694 | 0,326 | 327,2 | 55,0 |
| G-C5-drops-splashes | 29,99 | 7,43 | 0,739 | 0,329 | 325,8 | 55,0 |
| G-D1-one-drip-source | 30,01 | 6,71 | 0,513 | 0,304 | 319,6 | 51,1 |
| G-D4-four-drip-sources | 29,99 | 7,84 | 0,886 | 0,351 | 320,5 | 51,1 |
| G-E-combined | 29,99 | 11,71 | 2,207 | 0,484 | 405,4 | 73,9 |
| G-F-high-load | 30,03 | 16,74 | 4,016 | 0,648 | 393,0 | 60,2 |

GPU-Zeit ist die Ausführungszeit je Frame, nicht die Auslastung der GPU.

Berechnete Last (nicht in der GPU gezählt): G-E-combined reserviert 19 fallende
Tropfen, 16 Flusssegmente und 3 Puddles. G-F-high-load reserviert die
Obergrenzen von 64 Tropfen, 32 Segmenten und 8 Puddles und zeigt im Mittel 27
Segmente, 66 Wellen und 71 Spritzertropfen je Frame.

Aufschläge gegenüber der jeweiligen Vergleichsszene (aus den Messwerten
berechnet): Oberflächenfluss mit vier Ebenen +1,19 ms Kodierung gegenüber A0b;
Perspektive +0,10 ms, Verschmelzung +0,80 ms, Tiefenwechsel +0,61 ms (jeweils
gegenüber G-B0); Tropfenaufnahme +0,37 ms, Reaktionen +0,11 ms, Spritzer
+0,05 ms; vier statt einer Tropfquelle +0,37 ms. Gemalte Puddles kosten im
laufenden Frame nicht mehr als erzeugte. Die Kosten je zusätzlichem Segment
oder Tropfen stiegen nicht sprunghaft. Die zwei Läufe mit Perspektive streuten
stark (1,21 und 1,76 ms).

### Vergleich mit Phase 3.4 (gemessen)

In der Reihe lagen A0b, A2 und E1 rund 2,4 Prozentpunkte CPU und 0,10 bis
0,16 ms Kodierung über den Werten von 3.4. Deshalb folgte eine Gegenprobe mit
der archivierten 3.4-App und der neuen App, abwechselnd, je 2 × 20 s:

| Szene | App | CPU % | CPU-Kodierung ms | GPU ms |
|---|---|---:|---:|---:|
| A0b | 3.4 (`b0f2524`) | 4,90 | 0,115 | 0,246 |
| A0b | `173046d` | 5,01 | 0,143 | 0,254 |
| E1 | 3.4 (`b0f2524`) | 5,03 | 0,163 | 0,257 |
| E1 | `173046d` | 5,44 | 0,240 | 0,273 |

Die unveränderte alte App braucht heute selbst mehr als damals (A0b damals
3,39 %). Der größere Teil des Abstands liegt also an der Messumgebung. Bestätigt
bleibt bei E1 ein kleiner Mehraufwand von 0,41 Prozentpunkten CPU und 0,077 ms
Kodierung je Frame. Bei A0b liegt nur die Kodierung knapp über der Streuung.

### Pause, Stabilität, Editorfläche und Masken

Diese Werte stammen aus dem Messprogramm und sind nicht direkt mit den Werten
der Release-App vergleichbar.

- Dauerlauf mit G-E-combined: 29,93 bis 30,10 Präsentationen je Sekunde in allen
  18 Fenstern, Footprint 368,4 → 368,7 MiB, Metal 73,9 MiB ohne Wachstum.
- Drei Pausen: keine Einreichungen, 0,3 % CPU, Szenenzeit steht, danach wieder
  30 FPS. Auch in den 34 App-Läufen gab es in der Pause keine Einreichungen.
- Isolierte Editor-Vorschaufläche: 29,98 Präsentationen je Sekunde, 14,8 % CPU,
  2,46 ms Kodierung, Pause ohne Einreichungen. Der ganze Editor wurde nicht
  gemessen.
- Maskenvorbereitung, einmalig je Änderung (Median aus fünf): 560 × 200 14,7 ms,
  1024 × 512 72,8 ms, 2048 × 1024 75,0 ms, 2048 × 2048 151,6 ms. Nach dem
  Code läuft sie nicht im Hauptthread; ob die Oberfläche dabei stockt, wurde
  nicht gemessen.

Drei Minuten erlauben keine Aussage über Speicherlecks im Langzeitbetrieb.

### Mögliche spätere Untersuchungspunkte

Keine aktuell erforderliche Arbeit.

- Der Code berechnet die Flussframes einer Ebene mit Tiefenwechsel je Frame
  zweimal. **Vermutung:** Das erklärt einen Teil des Aufschlags von G-B3; nicht
  einzeln gemessen.
- Oberflächenfluss belegt rund 57 MiB mehr Footprint bei unveränderter
  gemeldeter Metal-Belegung (gemessen). Auslöser seit 0.9.1 bekannt, siehe
  [Grafikregionen](#grafikregionen-im-laufenden-rendern-091).
- Die Vorbereitung der größten individuellen Puddle-Maske dauert rund 152 ms
  (gemessen).
- E1 braucht etwas mehr CPU als in 3.4 (gemessen, siehe oben). **Vermutung:** Die
  Quellen rechnen seit 3.4 je Frame mehr; nicht untersucht.

### Grenzen und Rohdaten

Nur ein Mac mit einem 1×-Display, zwei Läufe je Szene, Hintergrundlast während
der Reihe, Gegenprobe nur mit A0b und E1. Nicht erfasst: WindowServer, Energie,
systemweite GPU-Auslastung, der ganze Editorprozess, 60 FPS, andere Chips und
Langzeitverhalten.

Rohdaten, Bedingungsprotokolle, Prüfsummen, der gemessene Build und das
Messprogramm sind nicht Teil des Repositorys.

## Messung Phase 6.3

Kurzer Vergleich der optionalen Lichtbrechung am 01.12.2026 im ARM64-Release
(`dist/slime-phase-6.3`, Stand `639b8f9` mit den Änderungen von 6.3), Mac Studio
M4 Max, Balanced, 30 FPS, interne Renderfläche 2560 × 1440. `--benchmark`,
3 s Aufwärmen, 12 s je Szene, ein Lauf je Szene, kein weiteres Wallpaper aktiv.
Alle Werte sind **gemessen**, außer den als berechnet gekennzeichneten.

| Szene | Präsentierte FPS | CPU-Kodierung | GPU | Prozess-CPU | Metal-Speicher | Spitze Prozessspeicher | Zwischentexturen |
|---|---:|---:|---:|---:|---:|---:|---:|
| ohne Lichtbrechung | 29,9 | 0,72 ms | 0,17 ms | 7,3 % | 36,9 MiB | 292 MiB | 0 |
| eine Fläche | 30,0 | 0,95 ms | 0,27 ms | 7,6 % | 66,2 MiB | 458 MiB | 29,3 MiB |
| vier Flächen | 30,1 | 1,10 ms | 0,40 ms | 8,6 % | 66,2 MiB | 458 MiB | 29,3 MiB |
| kombiniert (Tiefenwechsel, Sturm-Beleuchtung) | 30,0 | 2,06 ms | 1,51 ms | 12,3 % | 69,1 MiB | 527 MiB | 29,3 MiB |

- Durchgänge je Frame (aus dem Code, nicht gezählt): 1 ohne Lichtbrechung;
  mit Lichtbrechung 1 Szenendurchgang, je brechender Ebene 1 Kopie und 1
  fortgesetzter Durchgang, am Ende 1 Kopie in das Ziel: 4 bei einer, 10 bei
  vier Flächen.
- Zusätzliche Texturen: zwei in Ausgabegröße (Szene und Kopie, je 14,1 MiB), je
  einmal angelegt und über die Frames wiederverwendet.
- Kopierte Fläche je Puddle (berechnet aus der Geometrie, nicht gezählt): etwa
  0,32 Mpx, bei vier Puddles etwa 1,3 Mpx von 3,7 Mpx.
- Der Prozessspeicher stieg mit Lichtbrechung um etwa 165 MiB bei einem
  ausgewiesenen Metal-Zuwachs von etwa 30 MiB; siehe [Speicheruntersuchung 6.4](#speicheruntersuchung-phase-64).
- Theoretischer Speicherverkehr (nicht gemessen): jeder Encoder-Wechsel speichert
  und lädt die Szenentextur, bei 2560 × 1440 etwa 2 × 14,1 MiB, bei 30 FPS rund
  0,85 GiB/s je brechender Ebene, bei 3840 × 2160 das 2,25-Fache.

## Speicheruntersuchung Phase 6.4

Erhoben am 01.12.2026 im ARM64-Release von 6.3 (Balanced, 2560 × 1440) mit einer
temporären Diagnosefunktion (nicht im Repository): Wallpaper wurden in einer
Sitzung nacheinander angewendet, je 6 s Wartezeit, danach Prozess-Footprint und
`vmmap -summary`. Die Messdauer war kurz (einige Zyklen, je Zustand eine
Stichprobe); daraus folgt **keine allgemeine Garantie der Leckfreiheit**.

| Zustand | Footprint | Graphikspeicher („owned unmapped (graphics)“) |
|---|---:|---:|
| Wallpaper ohne Lichtbrechung | 292 MiB | 199,5 MiB |
| erstmals mit Lichtbrechung | 501 MiB | 364,7 MiB |
| zurück ohne | 350 MiB | 199,5 MiB |
| weitere vier An/Aus-Zyklen | 357 / 523 MiB abwechselnd | 199,5 / 364,7 MiB |
| Renderer gestoppt | 112 MiB | 0 |

**Belegt**
- Rund 165 MiB zusätzlicher Graphikspeicher bei aktiver Lichtbrechung, in jedem
  Zyklus gleich groß, für Pfütze und für Tropfen identisch.
- Rund 29 MiB davon sind durch die beiden bekannten Rendertexturen (Szene und
  Kopie, je etwa 14,6 MiB wie die Textur der Sturm-Beleuchtung allein) erklärbar.
  Rund 135 MiB sind bislang nicht eindeutig zugeordnet.
- Kein fortlaufendes Wachstum innerhalb der untersuchten Zyklen.
- Der zusätzliche Graphikspeicher wird bei Deaktivierung und Wallpaper-Wechsel
  freigegeben, der gemessene Graphikspeicher beim Stoppen des Renderers
  vollständig.
- Shader- und Pipeline-Kompilierung erklären den Mehrverbrauch nicht: der erste
  Einsatz einer weiteren Form mit eigener Pipeline kostete weniger als 1 MiB.
- Davon unabhängig: Nach dem ersten Wallpaper-Wechsel bleiben etwa 58 MiB
  Prozessspeicher bestehen, auch bei der Sturm-Beleuchtung allein.

**Nicht belegt:** ein Zusammenhang der 135 MiB mit Renderdurchgängen,
Framebuffer-Fetch oder Treiberallokationen. Der Mehrverbrauch ist ausdrücklich
vorerst akzeptiert; die weitere Untersuchung ist als effektübergreifende
Speicheruntersuchung zurückgestellt (siehe PROJECT.md).

Nachtrag 0.9.1: Die rund 135 MiB wurden durch die Blit-Kopie ausgelöst und
entfallen mit der Kopie im Renderdurchgang, siehe
[Grafikregionen im laufenden Rendern](#grafikregionen-im-laufenden-rendern-091).

## Grafikregionen im laufenden Rendern (0.9.1)

Effektübergreifende Speicheruntersuchung vom 02. und 03.12.2026 (M0 bis M3 und
M9) und die beiden daraus folgenden Änderungen an der Lichtbrechung und am
Oberflächenfluss. Mac Studio M4 Max, 36 GiB, macOS 27.2.1, eine Anzeige mit
3840 × 2160, ARM64-Release. Messungen und Bildvergleiche verwenden
ausschließlich synthetische Szenen und eine isolierte Benchmark-Bibliothek;
nur die manuellen Abnahmen nutzten vorhandene Wallpaper. Alle Aussagen gelten
nur für diese Konfiguration.

### Verfahren

Gezählt werden belegte 8-MiB-Regionen der Art „owned unmapped (graphics)“
(`vmmap`) neben Prozess-Footprint und gemeldeter Metal-Belegung. Der
Prozess-Footprint fällt kurz nach dem Anhalten des Renderns, und eine
`vmmap`-Aufnahme dauert 0,7 bis 0,8 s. Pausenzustände wurden deshalb durch
kurzes externes Anhalten des Benchmarkprozesses aufgenommen. FPS-Läufe und Läufe
mit Aufnahmen im laufenden Zustand sind getrennt. Die Regionen sind in der
gemeldeten Metal-Belegung nicht enthalten.

### Gemessene Stufen (Stand 0.9.0)

| Zustand | belegte Regionen |
|---|---:|
| statisches Wallpaper nach dem Zeichnen, jede pausierte Szene | 0 |
| laufende Bildschleife, mit oder ohne sichtbaren Slime | 24 |
| zusätzlich Oberflächenfluss mit mehreren Segmenten | 31 |
| zusätzlich sichtbare Lichtbrechung | 41 |
| Oberflächenfluss und sichtbare Lichtbrechung | 48 |

- Die Zeilen mit Oberflächenfluss gelten für den Stand vor den beiden
  Änderungen unten; mit beiden bleiben alle laufenden Zustände dieser Tabelle
  bei 24 Regionen.
- Die Anzahlen sind in Eco, Balanced und Original gleich. Mit der Auflösung
  wachsen Drawables, Zwischentexturen und ein kleiner Rest.
- Aktivierte Lichtbrechung ohne sichtbare Pixel belegt keine weiteren Regionen
  (Balanced: nur 14,6 MiB mehr). Stärke 0, Deckkraft 0 oder eine verborgene
  Ebene kosten nichts.
- Der starke Rückgang des Footprints während der Pause (Balanced ohne
  Lichtbrechung 316 auf 122 MiB bei gleicher Metal-Belegung) entspricht im
  Wesentlichen diesen Regionen.
- Wird ein statisches Wallpaper neu gezeichnet, sind kurz 24 Regionen belegt;
  danach können bis zu drei Drawables bestehen bleiben (Eco, Balanced, Original
  etwa 14, 38 und 82 MiB mehr). Die Ursache ist nicht untersucht.

### Nachgewiesene Auslöser (M9)

Mit einer minimalen Metal-Anwendung ohne Wupsy-Code und einem temporären
Testbuild mit Schaltern (beides nicht im Repository):

- **24 Regionen sind kein Wupsy-Spezifikum.** Sie entstehen auch in der
  minimalen Anwendung mit laufender Renderschleife. Nur Löschen ergibt 23, nur
  Blit- oder nur Compute-Arbeit 17, leere Befehlspuffer 0. Ein einzelner
  Renderdurchgang belegt kurz 24, die nach weniger als 4 s freigegeben sind.
- **Lichtbrechung, 17 weitere Regionen:** Jede Blit- oder Compute-Arbeit neben
  dem Rendern löst sie aus, in Wupsy die Kopie des Bildbereichs. Dieselbe Kopie
  als Renderdurchgang bleibt bei 24.
- **Oberflächenfluss, 7 weitere Regionen:** Ursache ist das Array
  `Body bodies[16]` (640 Byte je Thread) in `slimeFlowSeveralFragment`. Mit 1,
  8, 16 und 32 Einträgen waren es 24, 27, 31 und 39 Regionen, also linear etwa
  96 MiB je KiB pro Thread.

**Weiterhin unbekannt:** welche interne Metal- oder Treiberstruktur diese
Regionen sind, warum es gerade diese Anzahlen sind und ob sich andere
Apple-Chips oder macOS-Versionen gleich verhalten.

### Änderung: Bereichskopie der Lichtbrechung als Renderdurchgang

Die Lichtbrechung kopiert den Bildbereich seitdem in einem eigenen
Renderdurchgang (`WSSSlimeRefractionKit.encodeCopy`) statt mit einem
Blit-Encoder. Der Oberflächenfluss blieb bei dieser Änderung unverändert.

Bildgleichheit gegen den Stand mit Blit-Kopie: 2214 Bilder aus allen
`WSS-Slime`-Testwallpapern mit erzwungener Lichtbrechung, mit wechselnden
Stärken, mit und ohne strukturiertes Hintergrundbild und Gewitterbeleuchtung, in
fünf Auflösungen von 640 × 360 bis 3840 × 2160 und zu festen Szenenzeiten waren
in jedem Byte gleich. 1497 davon zeigen sichtbare Brechung. In drei
Testwallpapern (Fallstrecke, Fallpixel, räumliche Verteilung) wurde nie eine
sichtbare Brechung erfasst.

Speicher, laufende Szene, Footprint in MiB / belegte Regionen:

| Szene | Eco vorher | Eco nachher | Balanced vorher | Balanced nachher | Original vorher | Original nachher |
|---|---:|---:|---:|---:|---:|---:|
| ohne Lichtbrechung (Kontrolle) | 293 / 24 | 293 / 24 | 316 / 24 | 316 / 24 | 356 / 24 | 356 / 24 |
| Lichtbrechung | 436 / 41 | 301 / 24 | 481 / 41 | 346 / 24 | 557 / 41 | 421 / 24 |
| Lichtbrechung und Gewitterbeleuchtung | 437 / 41 | 302 / 24 | 482 / 41 | 347 / 24 | 560 / 41 | 425 / 24 |
| Lichtbrechung und Oberflächenfluss | 494 / 48 | 358 / 31 | 539 / 48 | 403 / 31 | 616 / 48 | 481 / 31 |

Die Einsparung beträgt in jeder brechenden Szene 135 bis 136 MiB oder 17
Regionen. Gegenüber der Kontrolle bleiben bei der Lichtbrechung nur die beiden
Zwischentexturen (7,6, 29,3 und 64,8 MiB). Metal-Belegung, Anzahl der Drawables
und der Footprint in der Pause (0 Regionen) sind praktisch unverändert.

Leistung, vorher → nachher, Desktopbenchmark mit 10 s Messfenster, Median. Die
reine Lichtbrechung lief in Balanced siebenmal und in Original fünfmal, die
übrigen Szenen in Balanced dreimal, alles andere einmal:

| Szene, Profil | Präs. FPS | Prozess-CPU % eines Kerns | CPU-Kodierung ms |
|---|---:|---:|---:|
| Lichtbrechung, Eco | 24,0 → 24,0 | 4,6 → 4,4 | 0,35 → 0,29 |
| Lichtbrechung, Balanced | 30,0 → 30,0 | 5,6 → 5,2 | 0,34 → 0,27 |
| Lichtbrechung, Original | 30,1 → 30,0 | 5,4 → 5,4 | 0,33 → 0,27 |
| mit Gewitter, Balanced | 30,0 → 30,0 | 5,5 → 5,2 | 0,32 → 0,25 |
| mit Oberflächenfluss, Balanced | 30,0 → 30,0 | 9,0 → 8,6 | 1,31 → 1,19 |

Die bestätigten Präsentations-FPS sind unverändert. Die CPU-Kodierzeit ist in den
brechenden Szenen der Tabelle um etwa 0,06 bis 0,12 ms niedriger.

Die GPU-Zeit je Frame lässt keinen Unterschied erkennen. Bei der reinen
Lichtbrechung nahm sie **in beiden Ständen** eines von zwei Niveaus an: Balanced
etwa 0,26 bis 0,31 ms oder 0,48 bis 0,51 ms, Original etwa 0,34 bis 0,35 ms oder
0,53 bis 0,59 ms. Das niedrige Niveau traf in Balanced der alte Stand fünf- und
der neue zweimal (von je sieben), in Original einmal und zweimal (von je fünf).
**Vermutung:** unterschiedliche GPU-Taktstufen; nicht gemessen. Mit Gewitter
(Balanced 0,28 → 0,28 ms) und mit Oberflächenfluss (Balanced 0,81 → 0,85 ms bei überlappender Streuung, Original
1,20 → 1,18 ms) zeigt sich kein belastbarer Unterschied. Ein früherer
Vergleich in M9 **offscreen**, also ohne Präsentation, ergab für die
Renderpass-Kopie etwas weniger GPU-Zeit (0,18 → 0,15 ms, mit Oberflächenfluss
0,69 → 0,63 ms). Energie wurde nicht gemessen.

Die Messbuilds beider Stände legten das Benchmarkfenster eine Fensterebene höher,
damit es neben einer laufenden regulären Instanz sichtbar war; sonst waren sie
unverändert. Je Profil und Szene gab es nur wenige kurze Läufe, und im
Hintergrund lief die übliche Arbeitsumgebung.

### Prüfung, Abnahme und Grenzen

Zur Änderung an der Lichtbrechung:

- 461 gezielte Tests (Lichtbrechung, Slime, Gewitterbeleuchtung, Vorschauen,
  Pause, Ressourcen, Wallpaper-Wechsel) im optimierten Testbuild mit
  verpflichtender Metal-Präsentation: keine Fehler, zwei bedingte Auslassungen.
  Keine vollständige Testsuite und keine CI.
- Die manuelle Abnahme der nativen ARM64-Release-App durch den
  Projektverantwortlichen war am 03.12.2026 erfolgreich; bei der praktischen Nutzung
  wurden keine sichtbaren Verschlechterungen festgestellt.
- Energieverbrauch nicht gemessen. Speicher nur im Desktopbenchmark gemessen,
  nicht in Editorvorschau oder vergrößerter Vorschau.
- Nicht geprüft: andere Apple-Chips als der M4 Max, macOS 14, 15 und 26, mehrere
  Displays, Retina, Batteriebetrieb und Langzeitbetrieb.
- Die Einsparung beruht auf beobachtetem Metal-Verhalten mit unbekanntem
  internem Mechanismus; ein macOS-Update kann es ändern.

### Änderung: Oberflächenfluss ohne Körperliste

`slimeFlowSeveralFragment` hält seitdem keine Liste aller Körper eines Pixels
mehr. Der erste Durchgang über die Segmente behält die ersten beiden Körper in
einzelnen Variablen und merkt alle beitragenden Segmente in einer 32-Bit-Maske.
Der zweite Durchgang berechnet weitere Körper mit denselben Hilfsfunktionen
(`flowSegment`, `flowBody`) neu. Ab dem dritten Körper bestimmt der erste
Durchgang nur noch die Tiefe, ohne den Körper zu bauen. Das ändert die
Verschmelzung nicht: Ein Körper ohne Gewicht liegt außerhalb der Kontur, hat
die Tiefe 0 und steht hinter zwei anderen. Alle Segmente werden weiter
berücksichtigt, die Einsegment-Pipeline, die Lichtbrechung, die Effektgrenzen
und das Szenenformat sind unverändert, dauerhafte Ressourcen kommen nicht hinzu.
Ein `static_assert` im Shader bindet die Maske an
`WSSSlimeFlow.maximumEvents` (16), und zwei Tests prüfen, dass jedes Segment bis
zu dieser Grenze die Oberfläche formt und dass die Szenengrenzen zur Grenze
passen.

Die bisherige Funktionalität und alle Effektgrenzen bleiben vollständig
erhalten.

**Machbarkeitsprüfung davor.** Fünf isolierte Prototypen gaben alle die 7
Regionen frei: drei rechnen die Körper im zweiten Durchgang neu und behalten
dabei keinen, einen oder zwei in Variablen; zwei behalten zwei oder vier und
bauen weitere Körper im ersten Durchgang gar nicht erst. Unter hoher
Überlappung brauchten die ersten drei etwa 3,3 bis 3,45 ms GPU-Zeit je Frame,
die beiden anderen etwa 3,0 bis 3,1 ms, der damalige Stand 2,3 ms. Umgesetzt ist
die Variante mit zwei behaltenen Körpern und verkürztem ersten Durchgang.

**Bildvergleich** gegen den Stand `3030197`, beide Shader im selben Prozess,
zusammen 5872 Vergleichsbilder:

| Bilder | Anzahl | abweichende Bilder | abweichende Pixel | größte Abweichung |
|---|---:|---:|---:|---:|
| alle `WSS-Slime`-Prüfszenen mit Oberflächenfluss, Lichtbrechung und Pfützen | 1152 | 0 | 0 | 0 |
| synthetische Last- und Stapelszenen | 576 | 158 | 278 (höchstens 7 je Bild) | 1/255 |
| Szenen mit am Pfadende zurückfallenden Tropfen | 144 | 28 | 32 (höchstens 2 je Bild) | 1/255 |
| zufällig erzeugte Segmentlagen direkt im Renderer | 4000 | 91 | 93 (höchstens 2 je Bild) | 1/255 |

Die 1728 Bilder der ersten beiden Zeilen weichen exakt so ab wie beim
Prototyp. Übersetzt man beide Shader mit sicherer Fließkommarechnung
(`fastMathEnabled = false`), sind alle Bilder aller vier Zeilen in jedem Byte
gleich. Die normalen Testwallpaper (erste Zeile) sind auch mit dem produktiven
Shader byteidentisch. Abweichungen gibt es nur in synthetischen Extremfällen,
nirgends mehr als 1/255. **Ursache** ist die schnelle Fließkommarechnung,
die Metal standardmäßig verwendet: Sie darf Rechenschritte umordnen, und der
umgebaute Shader wird in den letzten Bits anders gerundet. Das Produkt
verwendet unverändert die schnelle Rechnung.

In den Szenen traten höchstens 8 beitragende Körper in einem Pixel einer Ebene
auf. Die Obergrenze von 16 gleichzeitig beitragenden Körpern (je 8 fließende
und fallende Ereignisse) wurde mit den direkt erzeugten Segmentlagen im
Renderer erreicht und verglichen. Ob eine gültige Szene mehr als 8
erreichen kann, ist nicht bewiesen; die gezielt gebauten Szenen kamen nicht
darüber.

**Speicher**, laufende Szene im Desktopbenchmark, Footprint in MiB / belegte
Regionen:

| Szene | Eco vorher | Eco nachher | Balanced vorher | Balanced nachher | Original vorher | Original nachher |
|---|---:|---:|---:|---:|---:|---:|
| ohne Oberflächenfluss (Kontrolle) | 293 / 24 | 293 / 24 | 316 / 24 | 316 / 24 | 357 / 24 | 357 / 24 |
| einfacher Oberflächenfluss | 350 / 31 | 294 / 24 | 374 / 31 | 317 / 24 | 416 / 31 | 360 / 24 |
| Oberflächenfluss mit vielen Segmenten | 315 / 31 | 260 / 24 | 339 / 31 | 284 / 24 | 381 / 31 | 326 / 24 |
| Oberflächenfluss und Lichtbrechung | 358 / 31 | 302 / 24 | 403 / 31 | 348 / 24 | 481 / 31 | 425 / 24 |
| Lastszene | 351 / 31 | 295 / 24 | 374 / 31 | 318 / 24 | 416 / 31 | 361 / 24 |

Jede Szene mit mehreren Segmenten spart 7 Regionen oder rund 56 MiB (55 bis 59
MiB). In der Editorvorschau (480 × 270, 30 FPS) sanken drei Szenen ebenfalls von
31 auf 24 Regionen (374 → 318, 315 → 259 und 375 → 319 MiB). Pausiert sind es in
beiden Ständen 0 Regionen bei gleichem Footprint, ohne Übergaben; Fortsetzen
verhält sich gleich. Metal-Belegung und Anzahl der Drawables sind praktisch
unverändert.

**Leistung**, vorher → nachher. Balanced Median aus zwei Läufen, Eco und
Original je ein Lauf mit 10 s Messfenster:

| Szene | GPU-Zeit Eco ms | GPU-Zeit Balanced ms | GPU-Zeit Original ms |
|---|---:|---:|---:|
| einfacher Oberflächenfluss | 0,14 → 0,16 | 0,32 → 0,36 | 0,55 → 0,63 |
| Oberflächenfluss mit vielen Segmenten | 0,29 → 0,35 | 0,67 → 0,81 | 1,23 → 1,49 |
| Oberflächenfluss und Lichtbrechung | 0,41 → 0,48 | 0,86 → 0,91 | 1,16 → 1,32 |
| Lastszene | 0,79 → 1,04 | 2,14 → 2,73 | 4,31 → 4,93 |

Die zusätzliche GPU-Zeit beträgt in Balanced +0,04 ms bei einfachem Fluss, +0,14
ms bei vielen Segmenten, +0,04 ms mit Lichtbrechung und +0,59 ms (+28 %) in der
Lastszene; die Kontrolle bleibt bei 0,27 ms. Beim Prototyp waren es +0,07 ms bei
einfachem Fluss und +0,76 ms unter Last. Bestätigte Präsentations-FPS (24 und
30), CPU-Kodierzeit und Prozess-CPU zeigen im Desktopbenchmark keinen
belastbaren Unterschied. In der Editorvorschau (je ein Lauf) stieg die GPU-Zeit
in der Lastszene von 0,43 auf 0,56 ms; CPU-Werte lagen dort im neuen Stand je
nach Messfenster bis etwa 30 % höher oder niedriger, was bei einem Lauf je Stand
keine Aussage erlaubt.

**Energie.** Kein belastbarer Vergleich möglich: `powermetrics` verlangt
Administratorrechte, der Mac Studio hat keine Batterie, der ohne Rechte lesbare
Energiewert eines Prozesses ist kein GPU-Messwert, und im Hintergrund lief die
übliche Arbeitsumgebung. Es ist weder eine Einsparung noch eine
Verschlechterung des Energieverbrauchs nachgewiesen.

**Prüfung und Grenzen:**

- 463 gezielte Tests im optimierten Testbuild mit verpflichtender
  Metal-Präsentation: 461 bestanden, zwei bedingt übersprungen, keine Fehler.
  Keine vollständige Testsuite und keine CI.
- Die manuelle Abnahme der nativen ARM64-Release-App durch den
  Projektverantwortlichen war am 03.12.2026 erfolgreich. Bei der praktischen Prüfung,
  insbesondere mit vorhandenen Wallpapern mit Wassereffekten, wurden keine
  sichtbaren Unterschiede zur bisherigen Darstellung festgestellt. Die
  zusätzliche GPU-Zeit und die Rundungsabweichungen sind in diesem Umfang
  akzeptiert.
- Die dabei beobachtete macOS-Speicheranzeige und der angezeigte
  Stromverbrauch liefern keine belastbaren zusätzlichen Messergebnisse.
- Nicht geprüft: andere Apple-Chips als der M4 Max, macOS 14, 15 und 26, mehrere
  Displays, Retina, Batteriebetrieb, Langzeitbetrieb und die vergrößerte
  Vorschau.
- Wenige kurze Läufe je Szene und Profil, Hintergrundlast mit schwankender
  Systemlast von etwa 2 bis 6; Messbuilds wie oben mit höher gelegtem
  Benchmarkfenster.
- Der Speichergewinn beruht auf beobachtetem Metal-Verhalten mit unbekanntem
  internem Mechanismus; ein anderes macOS oder eine andere Compilerversion kann
  Speicher, Rundung und Rechenzeit ändern.

### Beide Änderungen zusammen

Eine Szene mit sichtbarer Lichtbrechung und Oberflächenfluss aus mehreren
Segmenten belegte vor beiden Änderungen 48 Regionen und danach 24, also 24
Regionen oder 192 MiB weniger (17 Regionen durch die Lichtbrechung, 7 durch den
Oberflächenfluss). Der Footprint derselben Szene sank in Eco von 494 auf 302,
in Balanced von 539 auf 348 und in Original von 616 auf 425 MiB (191 bis 192
MiB; die Werte vorher und nachher stammen aus zwei Messreihen). Szenen mit nur
einer der beiden Funktionen sparen nur deren Anteil.

### Offene Punkte

- Die 24 Regionen jeder laufenden Bildschleife; ob und wie sie vermeidbar sind,
  ist offen.
- Zusätzliche Drawables statischer Wallpaper nach erneutem Zeichnen
  ([Speicher statischer Wallpaper](STATIC-WALLPAPER-MEMORY.md)).
- Der Prozessspeicher, der nach einem Wallpaper-Wechsel bestehen bleibt (etwa
  58 MiB, siehe 6.4), und das Übergangsbild beim Wechsel.
- Ein eigener Lebenszyklus für den Pool der Kopiertexturen.
- Die Lebenszyklusprüfung M7 und andere Chips und macOS-Versionen.

## Abschlussmessung Pfadabfluss (Auftrag S4)

Gezielter Vergleich zur Regressionsprüfung des Pfadendes „Abfließen“ (`flowEnd: "drain"`),
Referenz `9edabb9` (vor der Abflussentwicklung) gegen `e725b20`. Keine neue Messreihe und
keine Optimierung.

### Bedingungen

- Apple M4 Max, macOS 27.2.1, zwei vollständige ARM64-Release-Builds (Referenz in einem
  getrennten Arbeitsverzeichnis), Qualitätsprofil `balanced`, Desktop 2560 × 1440 bei Ziel 30 FPS.
- Vorhandenes Werkzeug `scripts/benchmark-slime.py` (App-Modus `--benchmark`) mit 3 Läufen
  zu je 10 s je Szene nach 3 s Aufwärmzeit; Mac entsperrt und unbenutzt, keine andere
  Wupsy-Instanz. Gesamtdauer der Messung etwa 12 Minuten.
- Szene: die Fläche „G-B2-flow-merging“ (vier überlappende Oberflächenflüsse, Emissionsintervall
  2 s, Schleimbreite 30 px) mit Verhalten am Pfadende Schrumpfen, Abfließen mit 2 und
  Abfließen mit 6 Schleimbreiten, jeweils ohne und mit Lichtbrechung. Die Referenz kennt nur Schrumpfen.
- Grafikregionen: je eine Momentaufnahme `vmmap -summary` nach 9 s Wiedergabe, getrennt von
  den zeitgemessenen Läufen.

### Ergebnis (Mittelwert, Spannweite der drei Läufe)

| Stand / Verhalten | Lichtbrechung | Präsentiert/s | CPU % eines Kerns | CPU-Kodierung ms | GPU ms | Footprint MiB | Metal MiB |
|---|---|---:|---:|---:|---:|---:|---:|
| `9edabb9` Schrumpfen | aus | 30,01 | 2,66 | 0,410 | 0,481 | 303,6 | 49,9 |
| `e725b20` Schrumpfen | aus | 30,02 | 2,62 | 0,405 | 0,483 | 303,7 | 49,9 |
| `e725b20` Abfließen 2 | aus | 29,99 | 2,62 | 0,399 | 0,477 | 303,7 | 49,9 |
| `e725b20` Abfließen 6 | aus | 29,98 | 2,60 | 0,396 | 0,476 | 303,5 | 49,9 |
| `9edabb9` Schrumpfen | ein | 29,95 | 3,03 | 0,455 | 0,994 | 333,2 | 79,2 |
| `e725b20` Schrumpfen | ein | 29,98 | 3,07 | 0,460 | 0,990 | 333,1 | 79,2 |
| `e725b20` Abfließen 2 | ein | 29,98 | 3,04 | 0,452 | 0,977 | 333,1 | 79,2 |
| `e725b20` Abfließen 6 | ein | 29,96 | 3,02 | 0,446 | 0,982 | 333,2 | 79,2 |

Die Ziel-Bildrate ist durchgehend 30. Bei allen Läufen wurden bestätigte Präsentationen gezählt und
keine Einreichung während der Pause.

Grafikregionen (`IOAccelerator (graphics)` / `owned unmapped (graphics)` / `IOSurface`) im
Vergleich der beiden Stände: ohne Lichtbrechung 31 / 38 / 6–7, mit Lichtbrechung 35 / 40 / 6–7,
bei jedem Verhalten gleich. Die früher beseitigten zusätzlichen Regionen treten nicht wieder auf.

### Bewertung

- Alle Abweichungen liegen innerhalb der Streuung der drei Läufe (CPU 0,03 Prozentpunkte,
  GPU höchstens 0,017 ms). Es wird weder eine Verbesserung noch eine Regression behauptet.
- Footprint, Metal-Speicher und Regionen sind gleich: Das Abfließen benötigt weder Shader noch
  zusätzliche GPU-Ressourcen.
- Grenzen: eine Szene, eine Auflösung, 3 × 10 s je Szene; Zeiten pro Frame, nicht die Energie.

## Abschlussprüfung Maskenabfluss (Auftrag G4)

Produktmessung des maskenbasierten Abflusses (`drainMask`, siehe
[Abfluss-Vertrag](effects/SLIME.md#puddle-drain)) gegen die Referenz `9c2c510` (vor G3).
Keine Produktänderung, keine Optimierung.

### Bedingungen

- Apple M4 Max, macOS 27.2.1, Release-Builds (Referenz aus `git archive 9c2c510` in einem
  getrennten Verzeichnis; Stand G3a aus dem Arbeitsbaum), `balanced`, 2560 × 1440, Ziel 30 FPS.
- Werkzeuge: App-Modus `--benchmark`, neu `scripts/measure-drain-mask.py` (ein Lauf je Szene,
  12 s Stichprobe, `vmmap -summary` nach etwa 9 s) und
  `scripts/generate-wss-slime-drain-mask-performance-fixtures.py` (24 Szenen: eine Pfütze
  800 × 400 px mit Rost aus fünf Schlitzen und rundem Loch). Szenen mit Suffix `A` halten
  die Szene durch eine Quelle außerhalb der Fläche animiert (Referenz für allgemeine
  Animationskosten), Suffix `S` hat den Abfluss als einzigen bewegten Inhalt, `r` ist mit
  Lichtbrechung.
- Eine Reihe mit allen 28 Konfigurationen, danach zwei Wiederholungen der 16 entscheidenden
  Konfigurationen (insgesamt 60 Läufe, etwa 30 Minuten). Mac entsperrt, Steam lief im
  Hintergrund (nicht beendet; Rauschen siehe Grenzen).

### Ergebnis (Mittel von 3 Läufen)

| Szene | FPS | GPU ms | CPU-Kodierung ms | CPU % | Footprint MiB | Metal MiB | Texturen MiB | Grafikregionen |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Referenz ohne Abfluss, animiert (`9c2c510`) | 28,6 | 0,26 | 0,20 | 5,6 | 319 | 53,2 | 23,4 | 33 |
| Stand ohne Abfluss, animiert | 28,7 | 0,27 | 0,22 | 5,2 | 327 | 53,2 | 23,4 | 33 |
| Statisches Absenken, animiert | 28,7 | 0,23 | 0,18 | 4,7 | 345 | 53,2 | 23,4 | 33 |
| Wellen + direkt, animiert | 28,7 | 0,31 | 0,21 | 5,3 | 344 | 54,0 | 24,2 | 34 |
| Wellen + glatt, animiert | 28,6 | 0,24–0,32 | 0,18–0,21 | 4,6–5,3 | 350 | 54,7 | 24,9 | 34 |
| Wellen mit Struktur + direkt, nur Abfluss bewegt | 28,7 | 0,30 | 0,17 | 5,2 | 344 | 54,0 | 24,2 | 34 |
| Wellen mit Struktur + glatt, nur Abfluss bewegt | 28,7 | 0,32 | 0,18 | 5,2 | 350 | 54,7 | 24,9 | 34 |
| Referenz mit Lichtbrechung | 28,6 | 0,28 | 0,28 | 5,3 | 349 | 82,5 | 23,4 | 34 |
| Stand mit Lichtbrechung | 28,7 | 0,29 | 0,28 | 5,4 | 355 | 82,5 | 23,4 | 34 |
| Struktur + glatt, Lichtbrechung | 28,7 | 0,43 | 0,28–0,33 | 6,0–6,2 | 380 | 83,9 | 24,9 | 35 |
| Struktur + direkt, Lichtbrechung | 28,6 | 0,43 | 0,33 | 6,1 | 373 | 83,2 | 24,2 | 35 |

FPS ist die gemessene Bildrate der Stichprobe (Ziel 30; die Läufe zählen etwa 28,6–28,8,
auch die Referenz). Ruhende Szenen (Pfütze ohne Abfluss, statisches Absenken ohne weitere
Animation, auch mit Lichtbrechung) zeichnen nach der Vorbereitung nicht mehr: 0 FPS, CPU
0,1 %.

### Bewertung

- Ohne Abfluss: kein Rückgang bei Zeit, CPU und Texturen gegenüber `9c2c510`. Metal-Speicher
  +0,3 MiB und Footprint +1–2 MiB bei ruhenden Szenen, in einer ruhenden Pfütze zusätzlich eine
  Grafikregion (31 → 32, in allen drei Reihen gleich); Einordnung siehe G4b unten.
  Bei animierten Szenen sind die Regionen gleich.
- Statisches Absenken braucht keine Flowtextur (Texturen 23,4 MiB wie ohne Abfluss) und
  hält eine sonst ruhende Szene ruhig. Nur Wellen bewegen: Der Mehrbedarf ist
  0,7 MiB (direkt, `r16Unorm`) bzw. 1,5 MiB (glatt, `rg16Unorm`) für die Fläche 820 × 420 und
  eine Grafikregion mehr. Das ist die vorgesehene zusätzliche Region.
- Laufkosten beider Felder sind vergleichbar; die GPU-Zeit liegt im Rauschen
  (0,1–0,33 ms je Lauf, 0,2–0,3 ms Mittel), die Kodierung etwas unter dem
  Animationsreferenzwert. Mit Lichtbrechung liegt die GPU-Zeit mit Abfluss etwa 0,15 ms über der
  Referenz; die Ursache wurde nicht getrennt (nur eine Szene).
- Der Abfluss als einziger bewegter Inhalt kostet nicht mehr als im animierten Vergleich.
- Eine zusätzliche Blit- oder Render-Pass-Region trat nicht auf (34/35 Regionen, wie die
  Referenz plus die eine Abflussregion).

### Vorbereitung und Lebensdauer

Test `testPreparationTimesReuseAndReleaseOfBothFields` (Debug-Build, Pfütze 800 × 400 px;
die Zeiten gelten nur zum Vergleich der Stufen) und `testIdleDrainStagesAreDroppedAfterTheIdleTime`;
im Release-Build dauert die gesamte Vorbereitung der Szene 0,2 s ohne Abfluss und 0,22–0,32 s mit
Abfluss (Feld direkt bzw. glatt, `preparationSeconds` der Läufe).

| Schritt | Debug-Zeit | Rechnungen |
|---|---:|---|
| Oberfläche ohne Abfluss | 1,4 s | – |
| glatt, kalt (Oberfläche + Feld) | 5,6 s | 1 Basis, 1 Feld |
| glatt, Absenken geändert | 0,96 s | keine neue |
| Bewegung aus / wieder an | 0,17 s / 0,0002 s | keine neue |
| direkt, kalt | 3,8 s | 1 Feld |
| direkt, Absenken geändert | 0,58 s | keine neue |

- Geschwindigkeit und Struktur ändern die Oberfläche nicht: keine Vorbereitung.
- Absenken, Bewegungsart und Zurückschalten nutzen die Lösung wieder; zwei Felder bleiben
  zwischengespeichert, ein Wechsel zurück rechnet nicht.
- Zwölf Maskenwechsel mit abwechselnden Feldern: höchstens 2 Felder und 1 Basis im Cache,
  Spitze 27,6 MB CPU-Arrays; `purge()` leert alles auf 0.
- Nach 30 s ohne Nutzung gibt der Cache seine Einträge frei (Test mit Wartezeit). Die
  vorbereitete Oberfläche lebt nur, solange ein Verbraucher sie hält: nach dem Loslassen
  ist sie nicht mehr abrufbar.
- Die Produktläufe melden nach `library.stop()` bei allen 28 Szenen `stoppedResourcesReleased`.

### VM (macOS 26.6.2, UTM)

Stand per `sync-vm.py --check` übereinstimmend (nicht committet). App- und Testbuild ok. Gezielte
Tests (15 Klassen: Szenenformat, Pfützen, Abfluss, Maskenbearbeitung, Vorschau, Sicherung/
Wiederherstellung, Tropfen): 190 Tests, 1 Fehlschlag `WSSSlimePuddleCustomShapeTests.
testAcceptanceWallpaperShowsItsCases`: Voraussetzung der Präsentationsprüfung nicht erfüllt, weil
der Bildschirm der VM gesperrt war (Fenster zu 100 % von `loginwindow` verdeckt). Das ist kein
Produktfehler; Metal-Darstellung der VM wird nicht behauptet.

### Grenzen

- Eine Fläche, eine Auflösung, ein Lauf je Szene und Reihe; GPU-Zeiten schwanken zwischen
  Läufen um bis zu 0,2 ms (Takt der GPU), daher keine Aussage unter etwa 0,1 ms.
- Steam lief im Hintergrund. Die Vorbereitungszeiten der Tests sind Debug-Zeiten.
- Keine Langzeitläufe und keine Aussage über Leckfreiheit allgemein.

### Zusätzliche Grafikregion bei ruhender Pfütze ohne Abfluss (Auftrag G4b)

Beobachtung aus G4: eine ruhende Pfütze ohne Abfluss hatte gegenüber `9c2c510` eine
Grafikregion mehr (`IOAccelerator (graphics)` 31 → 32, mit Lichtbrechung 33 → 34).

Nachgewiesen (vorhandene `vmmap`-Aufnahmen aller drei G4-Reihen, Quellvergleich, drei
zusätzliche Läufe):

- Größe: `IOAccelerator (graphics)` 23,9 → 24,2 MiB resident, 26,3 → 26,5 MiB virtuell, also
  etwa 0,3 MiB; der gemeldete Metal-Speicher steigt um dieselben 0,3 MiB (38,2 → 38,5 MiB).
  Die Texturbytes sind gleich (23,4 MiB), es gibt keine neue Textur.
- Reproduzierbar: in allen drei Reihen bei jedem der drei Läufe, mit und ohne Lichtbrechung.
- Nur bei ruhenden Szenen mit Pfütze: bei animierten Szenen sind Regionen, Metal-Speicher und
  dirty-Größe gleich (33/33, 53,2 MiB). Eine ruhende Szene nur mit Hintergrundbild ist in
  beiden Ständen identisch (30 Regionen, 35,1 MiB Metal, drei Läufe je Stand), die Abweichung
  hängt also an der Pfützenebene und nicht am allgemeinen Programmstand.
- Quellcode: Ohne Abfluss wird weder Flowtextur noch Zwischenstufe angelegt
  (`flowTexture` ist nil, die Haupttextur dient als nie gelesener Platzhalter an Index 2; die
  Abflussstufen laufen nur bei vorhandener Abflussmaske). Verändert hat sich für Pfützen ohne
  Abfluss nur der gemeinsame Fragment-Shader (Abflusscode, zusätzliches Texturargument) und das
  Parameterfeld (7 → 10 `float4`, bei ruhendem Abfluss null).
- Die Region bleibt während der ganzen Stichprobe erhalten; ob sie nach dem Ende der Pfütze
  freigegeben wird, wurde nicht gemessen (der Prozess endet).

Vermutung, nicht nachgewiesen: Das vergrößerte Shaderprogramm der gemeinsamen Pfützen-Pipeline
oder das größere Parameterfeld vergrößert eine Treiberallokation um 0,3 MiB. Dagegen spricht,
dass der Unterschied bei animierten Szenen mit derselben Pipeline nicht auftritt; eine
Schwankung des Treibers oder des Zeitpunkts der Allokation ist ebenfalls möglich. Eine
Gegenprobe (Pipeline- und Allokationsprotokoll) wurde nicht gemacht.

Einordnung: Kategorie C. Dem Maskenabfluss als Ressource ist die Region nicht zuzuordnen
(keine Textur, keine Vorbereitung ohne Abfluss); Ursache im geänderten gemeinsamen Shader
nicht belegt. Auswirkung: etwa 0,3 MiB Grafikspeicher (rund 0,3 % des Footprints einer
ruhenden Pfütze), kein Einfluss auf Bildrate, CPU oder GPU-Zeit. Weitere Untersuchung lohnt
angesichts dessen nicht, solange keine Korrektur geplant ist. Grenzen: eine Szene,
Messdauer der Zusatzläufe etwa 2,5 Minuten.

## Abschlussprüfung Zielpfütze (Auftrag T4)

Produktmessung der [Zielpfütze](effects/SLIME.md#target-puddle) gegen den Ausgangscommit `96f47e2`.
Keine Produktänderung, keine Optimierung.

### Bedingungen

- Apple M4 Max, macOS 27.2.1, ARM64-Release-Builds: Referenz `96f47e2` (aus `git archive` in einem
  getrennten Verzeichnis) und die Prüf-App des Standes T3. `balanced`, 2560 × 1440, Ziel 30 FPS,
  12 s Stichprobe, `vmmap` nach etwa 9 s; Werkzeug `scripts/measure-drain-mask.py`, Szenen aus
  `scripts/generate-wss-slime-target-performance-fixtures.py` (aus `WSS-Slime-Target-v1`, 1600 × 900,
  Pfütze mit zwei Abflussöffnungen, Wellen und Spritzern). Je Konfiguration drei Läufe, Mittelwert;
  insgesamt 33 Läufe, etwa 12 Minuten. Mac entsperrt, keine zweite Wupsy-Instanz, Steam lief im
  Hintergrund (nicht beendet).
- Paare ohne (`off`) und mit (`on`) Zielverknüpfung: ein direkter Tropfen, ein hängender Faden, und
  der Belastungsfall `load` mit zehn Quellen (Intervall 0,7 s, gespeicherte Fallstrecke 560 px) auf
  einer Pfütze. Die Referenz läuft nur ohne Verknüpfung, da sie die Schlüssel nicht liest.
- Der Stand T3 enthält die Shader-Korrektur T2a.1 (Wellen hellen die Fläche nicht mehr auf); die
  Referenz nicht. Ohne Verknüpfung ist der Stand T3 deshalb nicht bildgleich zur Referenz.

### Ergebnis (Mittel von 3 Läufen)

| Szene | FPS | GPU ms | CPU-Kodierung ms | CPU % | Footprint MiB | Metal MiB | Texturen MiB | Vorbereitung s |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| direct-off, Referenz | 28,77 | 0,350 | 0,487 | 6,6 | 344,6 | 42,0 | 12,2 | 0,385 |
| direct-off, T3 | 28,78 | 0,349 | 0,469 | 6,1 | 344,2 | 42,0 | 12,2 | 0,327 |
| direct-on, T3 | 28,77 | 0,343 | 0,391 | 5,7 | 344,3 | 42,0 | 12,2 | 0,324 |
| hang-off, Referenz | 28,82 | 0,245 | 0,354 | 6,1 | 344,3 | 42,0 | 12,2 | 0,326 |
| hang-off, T3 | 28,79 | 0,245 | 0,363 | 6,0 | 343,3 | 42,0 | 12,2 | 0,325 |
| hang-on, T3 | 28,79 | 0,246 | 0,359 | 5,9 | 342,0 | 42,0 | 12,2 | 0,320 |
| load-off, Referenz | 28,79 | 0,433 | 1,308 | 8,8 | 346,6 | 42,0 | 12,2 | 0,321 |
| load-off, T3 | 28,79 | 0,435 | 1,377 | 8,9 | 345,6 | 42,0 | 12,2 | 0,321 |
| load-on, T3 | 28,80 | 0,902 | 1,186 | 8,4 | 344,4 | 42,0 | 12,2 | 0,334 |

FPS ist die präsentierte Bildrate (Ziel 30; alle Läufe 28,7–28,8 wie die Referenz). Grafikregionen:
33 (eine Quelle) bzw. 34 (zehn Quellen), in allen Ständen gleich. Alle Läufe meldeten
`stoppedResourcesReleased` und keinen Wiedergabefehler.

### Bewertung

- Einzelquelle (direkt und Faden): kein messbarer Unterschied zwischen Referenz, T3 ohne und T3 mit
  Verknüpfung (GPU ±0,01 ms, Footprint ±2 MiB, im Rauschen). Auch die Reaktionen sind gleich: in
  der Simulation über 60 s 100 von 100 Tropfen (direkt) bzw. 19 von 19 (Faden) landen mit und ohne
  Verknüpfung, mittlere Wellenzahl 3,3 bzw. 0,6; der Messvergleich ist also nicht durch eine
  unterschiedliche Zahl der Pfützenreaktionen verzerrt.
- Belastungsfall: ohne Verknüpfung landen 656 von 860 Tropfen in der Pfütze, mit Verknüpfung alle 830
  (die vollständige Fläche hat Vorrang; das Intervall wird von 0,7 s auf 0,721 s verlängert, die
  Fallstrecke automatisch auf 892 px). Die Wellen steigen von im Mittel 3,3 auf 10,3 (Spitze 5 auf
  12), die GPU-Zeit von 0,43 auf 0,90 ms (etwa 3 % eines 33-ms-Bildes). Das ist die Folge der
  anderen Szene (mehr Treffer und Reaktionen), nicht der Planung: mit abgeschalteten
  Aufprallreaktionen und Spritzern bleibt ein Unterschied von 0,31 auf 0,49 ms, der von der höheren
  Zahl aufgenommener Tropfen herrührt (nicht getrennt weiter untersucht); CPU und Footprint sind
  gleich (7,7 gegen 7,6 % bzw. 345 gegen 346 MiB, drei Läufe je Seite).
- Die CPU-Kodierung der Bilder sinkt mit Verknüpfung leicht (0,47 auf 0,39 ms direkt; 1,38 auf
  1,19 ms Belastungsfall); die Ursache wurde nicht untersucht, ein Mehraufwand der CPU durch die
  Zielverknüpfung zeigt sich nicht.
- Vorbereitung (Release, `preparationSeconds`): kein Unterschied bei einer Quelle (0,324 s gegen
  0,327 s), +0,013 s bei zehn Quellen (0,334 s gegen 0,321 s). Der Debug-Build braucht für eine
  Planung 19 ms (direkt), 13 ms (Faden) und 187 ms (zehn Quellen, jeweils mit neu berechneten
  Tabellen); sie läuft nur bei Vorbereitung und nach Änderungen an Quelle oder Pfütze, nie je Bild.
- Zusätzlicher Speicher: die Tabelle der Querschnitte belegt 1 404 Byte (direkter Tropfen,
  334 Zellen), 868 Byte (Faden, 200 Zellen) bzw. 14 040 Byte für zehn Quellen; höchstens 512 Zellen
  je Plan (rund 2 KB). Dazu der Zwischenspeicher der Ziele (höchstens 256 Einträge je Plan) und
  höchstens acht gemessene Vertikalausdehnungen je Fläche. Footprint und Metal-Speicher sind
  gegenüber der Referenz unverändert; die Zielplanung erzeugt weder Texturen noch Renderdurchgänge
  (Texturen und Grafikregionen gleich).

### Prüfungen des Lebenszyklus (automatisiert)

`WSSSlimeTargetPuddleTests.testPlansAreReplacedReleasedAndBounded` und `testEveryPathPlansTheSame`:
der Plan lebt mit den vorbereiteten Ressourcen (nach dem Freigeben nicht mehr erreichbar), eine
geänderte Szene bekommt einen neuen Plan, die Pläne ohne Verknüpfung entfallen, 3000 Ereignisse
lassen den Zwischenspeicher bei höchstens 256, 40 Platzierungen halten höchstens acht Ausdehnungen,
der Plan liest die vorhandene Pfützenfläche (kein eigener Texturspeicher). Editor-Vorschau,
vorbereitete Bibliotheksressourcen, Standbild, ruhender Zustand der Pause und statische Canvas
planen gleich. Das Beenden der Wiedergabe (`stoppedResourcesReleased`) und der Wallpaperwechsel
nutzen den bestehenden Weg der Ressourcen und sind in den Läufen belegt.

### Grenzen

- Eine Szenengröße, ein Rechner, drei Läufe je Konfiguration; GPU-Zeiten schwanken um bis zu
  0,1 ms, daher keine Aussage unter diesem Wert. Steam lief im Hintergrund.
- Planungszeiten sind nur im Debug-Build einzeln gemessen; im Release zeigt nur die gesamte
  Vorbereitung den Unterschied.
- Rohdaten und Tabellen liegen lokal bei den Messdaten (nicht im Repository).
