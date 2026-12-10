# Blaseneffekt: produktive Leistungsprüfung (B5a)

Stand 2026-12-10. Gemessen wurde der produktive Blaseneffekt mit dem Quellstand nach B4f
(nicht committet). Es wurde nur gemessen und bewertet, Produktcode wurde nicht geändert.
Vorgänger: [Prototypmessung B2e](Blasen-Messung-B2e.md), [Integration B3](Blasen-Integration-B3.md),
[Editor B4](Blasen-Editor-B4.md).

Kennzeichnung: **[N]** gemessen, **[S]** technische Ableitung (Quelltext oder Rechnung),
**[A]** unbestätigte Annahme.

## Ergebnis

- **Kein Produktfehler gefunden. Empfehlung: Der Effekt kann in die Kompatibilitätsprüfung (B5b)
  gehen, ohne Nacharbeit.**
- Alle gemessenen Szenen mit Blasen liefen auf dem Desktop mit bestätigten 30 Präsentationen je
  Sekunde, auch an der Grenze von 512 Plätzen und in 3840 × 2160.
- Die höchste gemessene GPU-Zeit war 2,8 ms je Bild (Slime plus brechende Blasen, 3840 × 2160),
  also unter 10 % eines 33-ms-Bildes. Ein Flächenbudget ist nach diesen Werten nicht nötig.
- Die einzige nennenswerte Speicherstufe ist die Szenenbrechung (R2): rund 29 MiB bei 2560 × 1440,
  65 MiB bei 3840 × 2160. Sie wird von allen brechenden Ebenen und Slime gemeinsam genutzt und beim
  Wechsel weg von R2 freigegeben.
- Die offenen B3-Befunde sind geklärt: Der Footprint-Anstieg 231 → 384 MiB stammt aus den
  Standbildern des damaligen Testprogramms. Die zusätzliche Grafikregion je brechender Ebene ist
  48 KiB groß.

## Messumgebung

| Punkt | Wert |
|---|---|
| Rechner | Mac Studio (Mac16,9), Apple M4 Max, 14 CPU-Kerne, 32 GPU-Kerne, 36 GB |
| System | macOS 27.2.1 (26B131), Swift 6.4.2 |
| Bildschirm | 3840 × 2160, 120 Hz |
| Programm | native ARM64-Release-Konfiguration; App ad-hoc signiert unter `dist/B5a/` |
| Profil | Balanced (2560 × 1440, 30 FPS); gezielt Original (3840 × 2160) und Eco (1280 × 720) |
| Daten | ausschließlich synthetische Szenen (Leinwand 1920 × 1080, erzeugtes Hintergrundbild, erzeugte Masken; Slime aus `WSS-Bubbles-Slime-v1`), isolierte Ordner und Einstellungen |
| Bedingungen | Bildschirmmessungen ohne andere Wupsy-Instanz und ohne Benutzung des Rechners; Messungen ohne Bildschirm danach, der Rechner durfte benutzt werden |

## Verfahren

Werkzeuge: `scripts/benchmark-bubbles.py` (erzeugt Szenen, baut und startet) und
`scripts/bubble-benchmark-harness.swift` (wird in einer Kopie der Quellen als Release gebaut und
gehört weder zur App noch zur Testsuite). Rohdaten liegen unter `dist/B5a/results/`, nicht im
Repository. Es wurde keine Diagnose in das Produkt eingebaut.

```bash
python3 scripts/benchmark-bubbles.py scenes
python3 scripts/benchmark-bubbles.py build
python3 scripts/benchmark-bubbles.py offscreen
python3 scripts/benchmark-bubbles.py lifecycle
```

Die Schritte `app`, `editor` und `desktop` brauchen zusätzlich die gebaute App
(`DIST_DIR=$PWD/dist/B5a bash scripts/build-app.sh`) und einen entsperrten Bildschirm.

| Reihe | Inhalt |
|---|---|
| Desktop-App | vorhandener `--benchmark`-Modus der Release-App, je Szene ein Prozess, 3 s Aufwärmen, 10 s Messung, Pause und Fortsetzen. Liefert bestätigte Präsentationen |
| ohne Bildschirm | Produktrenderer in eine Textur, 30 FPS getaktet, je Szene ein Prozess, 2 s Aufwärmen, 8 s Messung, dazu `vmmap`. **Keine Präsentationen**, nur GPU-Abschlüsse. 7 Szenen wiederholt |
| Lebensdauer | ein Prozess, 10 Durchläufe mit je 12 Szenenwechseln; zum Vergleich 10 Durchläufe ohne Brechung |
| Editor | der echte Editor in einem Fenster: Vorschau pausiert und laufend, Änderungen, Ausblenden, Löschen, 10-mal Öffnen und Schließen |
| Desktop-Dauerlauf | Produktrenderer auf dem Schreibtisch: Start, 24 Szenenwechsel, 8 min Dauerlauf, 3 Pausen |

Einschränkungen der Instrumente:

- GPU-Zeit ist die Zeit des Command-Buffers, nicht die GPU-Auslastung.
- Prozess-CPU in Prozent eines Kerns; WindowServer und Energie sind nicht enthalten. Im Editor und
  Dauerlauf enthält sie, wo vermerkt, die Ereignisschleife des Messprogramms (rund 1,7 %).
- `vmmap` hält den Prozess kurz an und läuft deshalb erst nach der Zeitmessung.
- Zeichenaufrufe und Durchgänge sind aus dem Quelltext abgeleitet, nicht in der GPU gezählt.
- Der Footprint schwankt bei laufendem Rendern stark (siehe unten); vergleichbar sind Werte nur
  zwischen Läufen gleicher Art.

## Footprint: laufende gegen ruhende Szene

**[N]** Sobald fortlaufend gerendert wird, liegt der Footprint rund 200 MiB höher, **mit und ohne
Blasen gleich**: ohne Bildschirm Referenz 238 MiB, mit 120 Blasen 240 MiB. Davon sind laut
`footprint` 219 bzw. 220 MB „Owned physical footprint (unmapped) (graphics)“. Pausiert oder beendet
fällt der Wert (Desktop: 261 → 67 MiB, Editor: 272 → 75 MiB).

**[N]** Die Desktop-Referenz der App (nur Bild) rendert nicht (0 Bilder, 86 MiB). Der Abstand zu
rund 296 MiB bei Blasen ist deshalb der Preis dafür, dass die Szene animiert ist, nicht der Blasen.

## Referenz und Blasenarten (Balanced, 2560 × 1440)

### Desktop-App (bestätigte Präsentationen)

| Szene | Präsentiert je s | CPU % | Kodieren ms | GPU ms | Footprint MiB | Metal MiB |
|---|---|---|---|---|---|---|
| Referenz, nur Bild (ruht) | 0 | 0,1 | – | – | 86 | 26,1 |
| Dekorativ, 40 Plätze | 30,0 | 5,7 | 0,24 | 0,11 | 296 | 41,1 |
| Luftblasen, 40 | 30,0 | 5,5 | 0,23 | 0,11 | 296 | 41,1 |
| Seifenblasen F2, 40 | 29,9 | 5,6 | 0,23 | 0,12 | 296 | 41,1 |
| Seifenblasen, 120 | 30,0 | 5,9 | 0,30 | 0,15 | 297 | 41,1 |
| Seifenblasen, 512 | 30,0 | 6,6 | 0,59 | 0,36 | 297 | 41,1 |
| 5 sehr große | 30,0 | 5,5 | 0,20 | 0,17 | 296 | 41,1 |
| 512 groß (hohe Fläche) | 29,9 | 6,7 | 0,62 | 0,97 | 298 | 41,1 |
| 120, Bild-Brechung R1 | 30,0 | 6,0 | 0,31 | 0,16 | 297 | 41,1 |
| 120, Szenenbrechung R2 | 30,0 | 6,5 | 0,42 | 0,29 | 327 | 70,4 |
| 8 R2-Ebenen, 512 Plätze | 30,0 | 10,6 | 1,17 | 0,99 | 327 | 70,4 |
| Slime plus R2-Blasen | 30,0 | 13,8 | 2,20 | 1,91 | 323 | 69,1 |
| Zerplatzen mit Tröpfchen | 30,0 | 6,1 | 0,33 | 0,21 | 297 | 41,1 |
| Maskenquelle, 120 | 30,0 | 6,1 | 0,54 | 0,13 | 298 | 41,1 |

Original (3840 × 2160, 30 FPS Szenenziel):

| Szene | Präsentiert je s | CPU % | Kodieren ms | GPU ms | Footprint MiB | Metal MiB |
|---|---|---|---|---|---|---|
| Referenz (ruht) | 0 | 0,1 | – | – | 108 | 43,9 |
| 120 Seifenblasen | 30,0 | 6,0 | 0,32 | 0,29 | 340 | 76,8 |
| 120, R2 | 30,0 | 6,7 | 0,41 | 0,55 | 404 | 141,5 |
| 512 groß | 30,0 | 6,9 | 0,62 | 2,14 | 340 | 76,8 |

### Anzahl gegen überdeckte Fläche (ohne Bildschirm)

| Szene | Blasen im Mittel | Quadfläche | GPU ms 1440p | GPU ms 2160p | Kodieren ms |
|---|---|---|---|---|---|
| Referenz | 0 | 0 % | 0,10 | 0,17 | 0,11–0,15 |
| 40 Plätze | 23 | 9 % | 0,12 | 0,22 | 0,19 |
| 120 Plätze | 75 | 45 % | 0,18 | 0,40 | 0,26–0,30 |
| 512 sehr kleine | 309 | 10 % | 0,11 | – | 0,63 |
| 512 Standardgröße | 309 | 164 % | 0,42 | – | 0,63 |
| 512 groß | 309 | 522 % | 1,14 | 2,49 | 0,60–0,65 |
| 5 sehr große | 3 | 140 % | 0,27 | – | 0,17 |

- **[N]** Die GPU-Zeit folgt der überdeckten Fläche, die CPU-Zeit der Blasenzahl (rund 1,6 µs je
  Blase beim Kodieren, davon etwa 0,3 µs Modellrechnung).
- **[N]** Blasen ohne Brechung und mit R1 brauchen keine zusätzliche Textur und keine zusätzliche
  Grafikregion (30 wie die Referenz, bei 512 Blasen 31). Instanzpuffer: 4 bis 32 KiB.
- **[S]** Je sichtbare Ebene ein instanzierter Zeichenaufruf, mit Tröpfchen ein zweiter.

## Lichtbrechung

Ohne Bildschirm, 2560 × 1440, 120 Plätze:

| Variante | GPU ms | Metal MiB | Zwischentexturen MiB | Footprint MiB | Grafikregionen (Größe) |
|---|---|---|---|---|---|
| R0 | 0,18 | 27,1 | 0 | 240 | 30 (3 616 KiB) |
| R1 | 0,21 | 27,1 | 0 | 240 | 30 |
| R2, 1 Ebene | 0,33–0,35 | 56,4 | 29,25 | 269 | 31 (3 664 KiB) |
| R2, 2 Ebenen (je 60) | 0,39 | 56,4 | 29,25 | 269 | 32 (3 712 KiB) |
| R2, 4 Ebenen (je 30) | 0,46 | 56,4 | 29,25 | 268 | 34 (3 808 KiB) |
| R2, 8 Ebenen (je 64) | 1,06 | 56,4 | 29,25 | 269 | 38 (4 000 KiB) |
| R2-Ebene ausgeblendet, daneben R0 | 0,18 | 27,1 | 0 | 240 | 30 |
| Slime mit Brechung, ohne Blasen | 1,65 | 55,1 | 29,25 | 267 | 50 |
| Slime plus R0-Blasen | 1,76 | 55,1 | 29,25 | 267 | 50 |
| Slime plus R2-Blasen | 1,82 | 55,1 | 29,25 | 267 | 51 |

Zwischentexturen in anderen Auflösungen: 7,6 MiB (1280 × 720), 64,75 MiB (3840 × 2160). Die
Regionenzahl hängt nicht von der Auflösung ab.

- **[N]** R2 legt zwei Texturen in Ausgabegröße an (Szene und Kopie), unabhängig von der Zahl der
  brechenden Ebenen. Slime und Blasen teilen sie: gleiche Belegung mit und ohne R2-Blasen.
- **[N]** Jede brechende Ebene kostet genau eine zusätzliche Grafikregion von **48 KiB**.
- **[S]** Jede brechende Ebene beendet den Durchgang, kopiert die Szene und setzt ihn fort; bei
  n Ebenen sind das 2n + 2 Durchgänge. Dass die Region zu diesem zusätzlichen Durchgang gehört,
  passt zu den Zahlen, ist aber nicht nachgewiesen **[A]**.
- **[N]** Beim Wechsel weg von R2, beim Ausblenden und beim Stoppen werden die Texturen frei
  (Zwischentexturen 0; Desktop nach dem Stoppen 16 MiB Metal und 7 Regionen).
- **[N]** In der Pause behält der Desktop die R2-Texturen (Metal unverändert, keine Einreichungen,
  CPU praktisch 0). Das ist der Aufbau, den auch die Slime-Brechung nutzt.

## Zerplatzen und Tröpfchen

Je ein eigener Prozess ohne vorheriges R2, 120 Plätze, Lebensdauer 4 s:

| Ende | GPU ms | Kodieren ms | Puffer Blasen / Tröpfchen KiB | Pipelines | Metal MiB | Regionen |
|---|---|---|---|---|---|---|
| Ausblenden | 0,19–0,20 | 0,25–0,28 | 8 / 0 | plain | 27,1 | 30 |
| Zerreißen | 0,20 | 0,28 | 8 / 0 | plain | 27,1 | 30 |
| Zerreißen mit Tröpfchen (im Mittel 59) | 0,20 | 0,27–0,28 | 12 / 4 | plain, droplet | 27,1 | 30 |
| Tröpfchen-Ebene ausgeblendet | 0,19 | 0,29 | 8 / 0 | plain | 27,1 | 30 |

**[N]** Tröpfchen-Pipeline und -Puffer entstehen nur, wenn Tröpfchen gezeichnet werden. Zusatzkosten
liegen unter der Messstreuung; keine zusätzliche Region. Die im B3-Lauf bei den Tröpfchen gezählten
30 Regionen stammten aus den vorherigen R2-Schritten.

## Maskenquelle

| Messung | Wert |
|---|---|
| Auswertungstabelle 512 × 288 | 576 KiB **[N]** |
| Auswertungstabelle 512 × 512 (größte Maske) | 1 024 KiB **[N]**; die Schätzung „höchstens 1 MiB“ stimmt |
| Aufbau der Tabelle | 0,32 ms (512 × 288), 0,58 ms (512 × 512) **[N]** |
| Arbeitsfläche vollständig neu vorbereiten (wie nach einem Pinselstrich) | 22 ms, p95 24 ms **[N]** |
| 3 Ebenen mit derselben Maske / drei Masken | 1 Tabelle / 3 Tabellen **[N]** |
| Metal-Belegung Maske gegen Bereich | gleich (27,1 MiB), keine GPU-Textur für die Geburtsorte **[N]** |
| Kodieren je Bild, 120 Plätze | 0,51–0,53 ms gegen 0,27 ms bei Quelle „Bereich“ **[N]** |

- **[N]** Je Bild wird nicht die Maske ausgewertet: Der Mehraufwand (rund 0,25 ms) ist kleiner als
  ein Tabellenaufbau. **[S]** Er entsteht durch die Suche in der Tabelle je Blase.
- **[S]** Die Tabelle wird nur behalten, solange eine sichtbare Ebene die Quelle „Maske“ nutzt; beim
  Quellenwechsel, Ausblenden und Löschen entfällt sie mit den Szenenressourcen.
- Die Masken-Überlagerung zum Malen im Editor ist eine eigene Ressource und wurde nicht getrennt
  gemessen.

## Editor und statische Arbeitsfläche

CPU über 8 s ohne Eingaben; „Bild“ ist eine Szene nur mit Bild, „3 Blasenebenen“ enthält R2, Maske
und Linie.

| Zustand | CPU % Bild / 1 Ebene / 3 Ebenen | Footprint MiB | Metal MiB |
|---|---|---|---|
| Vorschau pausiert, statische Arbeitsfläche | 0,25 / 0,26 / 0,25 | 72 / 74 / 77 | 25,0 / 24,3 / 25,6 |
| Vorschau läuft | 0,25 (ruht) / 6,3 / 7,4 | 73 / 272 / 275 | 25,5 / 24,8 / 26,1 |
| erneut pausiert | 0,25 / 0,24 / 0,25 | 76 / 75 / 81 | wie davor |
| Editor geschlossen | 0,3 | 56 / 59 / 60 | 11,8 |

- **[N] Die statische Blasendarstellung verursacht keine laufende Renderaktivität:** CPU wie vor dem
  Öffnen des Editors (0,3 %).
- **[N]** 40 Änderungen am Bereich, 40 an der Linie und 40 am Punkt: Metal unverändert (28,5 MiB),
  also keine neuen Texturen; danach wieder 0,23–0,28 % CPU.
- **[N]** 10 Wechsel zwischen Maske und ganzer Szene: Metal 28,5 → 40,5 MiB, Grafikregionen 49 → 79,
  Footprint kurzzeitig 464 MiB, nach Ruhe 121 MiB. Der Wert bleibt bei weiteren Änderungen ungefähr
  gleich. **[S]** Wird eine noch nicht gelesene Maske gebraucht, werden die Ressourcen vollständig
  neu vorbereitet, mit eigener Bildtextur (11,3 MiB).
- **[N]** 20 Wechsel der Brechung: 42,8 MiB. Ausblenden aller Blasenebenen gibt 2,6 MiB frei,
  Löschen weitere 1,7 MiB.
- **[N]** 10-mal Öffnen und Schließen: Metal jedes Mal 36,1 MiB, nach 10 s Ruhe 24,8 MiB;
  Regionen konstant 78; Footprint 105,8 → 107,1 MiB. **[S]** Beim Messen hielt das Messprogramm noch
  das jeweils letzte Dokument und das Dokument der Änderungsreihe fest (je rund 11,3 MiB).
- Gegenüber der Szene nur mit Bild kosten die Blasen im Editor in Ruhe höchstens wenige MiB.

## Szenenstart „Ohne Blasen beginnen“

**[N]** Desktop, 120 Plätze:

| Szenenzeit | 2 s | 7 s | 12 s | 16 s | 21 s | 26 s |
|---|---|---|---|---|---|---|
| verteilter Start, Blasen | 70 | 74 | 60 | 66 | 74 | 78 |
| leerer Start, Blasen | 7 | 32 | 48 | 64 | 74 | 78 |

Die Blasenzahl ist mit dem Produktmodell zur gemessenen Szenenzeit berechnet. Beide Starts laufen
mit 30 bestätigten Bildern je Sekunde und gleicher, konstanter Metal-Belegung. In der Pause steht die
Szenenzeit (26,0 s), danach läuft sie weiter, ohne Neustart.

**[N]** Editorvorschau (ohne Fenster): 20-mal Umschalten verwendete jedes Mal die vorhandenen
Ressourcen, Metal unverändert (11,8 MiB). 20 andere Änderungen lösten keinen weiteren Neustart aus.
Die statische Arbeitsfläche zeigt unabhängig vom Schalter dasselbe Ruhebild (Tests aus B4e/B4f).

## Ressourcenlebensdauer und Dauerverhalten

**Szenenwechsel ohne Bildschirm** (120 Wechsel: ohne Blasen, R0, R1, R2, ausgeblendet, 8 Ebenen,
Tröpfchen, Slime, drei Masken):

- **[N]** Am Ende jedes Durchlaufs: 15,1 MiB Metal (Ausgangswert), Footprint 220, 203, 219, 221 MiB
  (Durchlauf 1, 2, 5, 10), kein Anstieg.
- **[N]** Nach Freigabe und 8 s Ruhe: 34,7 MiB Footprint, 6 Grafikregionen wie beim Start.
  Vergleichslauf ohne Brechung: 29,1 MiB, 6 Regionen.

**Desktop** (6 × Referenz → 2 R2-Ebenen → Tröpfchen → R0):

- **[N]** Metal bei R0 jedes Mal 40,4 MiB, Referenz 26,1 MiB; nach dem Stoppen 0,45 MiB,
  20,9 MiB Footprint, 6 Regionen.

**Dauerlauf** (R2, Tröpfchen und Maske, 8 min, 16 Fenster zu 30 s):

- **[N]** Durchgehend 30,0 Präsentationen je Sekunde, Metal konstant 85,7 MiB, 30 Regionen,
  Footprint 307,3 → 307,7 MiB.
- **[N]** Drei Pausen: keine Einreichungen, Footprint 109 MiB, danach wieder 307,8 MiB.

Einordnung:

- **Tatsächlich benötigt:** Bildtexturen, R2-Zwischentexturen, Instanzpuffer, Masken-Tabellen.
- **Einmalig:** Pipelines und Bibliothek beim ersten Gebrauch.
- **Vom System verwaltet:** der große unmapped-Grafikanteil bei laufendem Rendern; er verschwindet
  im Ruhezustand.
- **Unbegrenztes Wachstum:** in keinem Lauf beobachtet. Das ist kein Nachweis der Leckfreiheit über
  Stunden oder Tage.

## Offene Befunde aus B3

### Footprint 231 → 384 MiB: Ursache gefunden, kein Produktverhalten

**[N]** Das unveränderte B3-Testprogramm liefert die Werte erneut genau (231,1 → 383,4 MiB). Mit
einer temporären Kopie:

| Variante | Footprint Anfang → Ende |
|---|---|
| unverändert | 231 → 383 MiB |
| mit Autorelease-Pool je Variante | 231 → 258 MiB |
| ohne Standbilder | 231 → 233 MiB |

Die Stufen folgen jeweils auf ein Standbild. **[S]** Der Test erzeugt dafür Textur, Pixelpuffer und
PNG in voller Größe und gibt sie in seiner synchronen Methode nicht frei. Mit Blasen oder Brechung
hat der Anstieg nichts zu tun.

### Zusätzliche Grafikregionen

**[N]** Eine je brechender Ebene, 48 KiB groß, unabhängig von der Auflösung. Sie verschwindet mit den
Ressourcen (nach Freigabe wieder 6 Regionen). Praktisch ohne Bedeutung.

### Tröpfchen gegen R2-Ressourcen

**[N]** Isoliert gemessen: Tröpfchen erzeugen weder Textur noch Region.

## Vergleich mit dem Prototyp (B2e)

Beide ohne Bildschirm bei 2560 × 1440, aber mit anderem Programm und Hintergrund; vergleichbar sind
nur Unterschiede.

| Größe | Prototyp | Produkt |
|---|---|---|
| R2-Zwischentexturen | 29,25 MiB | 29,25 MiB |
| zusätzliche Regionen bei R2 (1 Ebene) | 1 | 1 |
| GPU-Aufschlag R2 bei kleiner Fläche | 0,12–0,16 ms | 0,16 ms |
| Seifenblasen F2, rund 500 % Fläche | 1,14 ms | 1,14 ms (522 %) |
| Zusatzkosten R1 | keine Textur, kein Durchgang | ebenso |
| Tröpfchen | ein Aufruf zusätzlich, beim Start immer angelegt | nur bei Bedarf angelegt |

## Auffälligkeiten und ungeklärte Punkte

Keine davon ist nach diesen Messungen ein Produktfehler.

| Befund | Bedeutung | offen |
|---|---|---|
| Beim Wechsel der Szenen liegt Metal zeitweise 4–16 MiB über dem ersten Durchlauf | begrenzt (nie mehr als 16 MiB), kehrt zum Ausgangswert zurück | Ursache nicht untersucht; **[A]** noch nicht freigegebene Texturen des Vorgängers |
| Nach Wechseln der Maskenquelle im Editor bleiben mehr Grafikregionen gezählt (39 → 78) | kein weiterer Anstieg in 10 weiteren Öffnungen | wie lange sie bleiben, nicht gemessen |
| R2-Texturen bleiben in der Pause erhalten | 29 MiB (Balanced); Verhalten wie bei Slime | – |
| Rund 200 MiB höherer Footprint bei jeder animierten Szene | nicht durch Blasen verursacht | Zusammensetzung des Grafikanteils nicht untersucht |

## Grenzen der Messung

- Nur dieser eine Mac; kein Intel-Mac, kein schwächerer Apple-Chip, kein macOS 26.
- Ein Bildschirm; Mehr-Display-Betrieb und Profilwechsel im Betrieb nicht gemessen.
- Eco nur ohne Bildschirm.
- Energie, Temperatur und WindowServer nicht erfasst.
- Längster zusammenhängender Lauf 8 Minuten.
- Bildschirmmessungen je einmal; Unterschiede unter etwa 0,5 Prozentpunkten CPU oder 0,05 ms sind
  nicht belastbar.

## Empfehlung

1. **Freigeben für die Kompatibilitäts- und Regressionsprüfung (B5b). Keine Nacharbeit nötig.**
2. Die Grenze von 512 Plätzen beibehalten; **kein Flächenbudget** einführen. Selbst die
   Extremfälle bleiben unter 3 ms GPU je Bild.
