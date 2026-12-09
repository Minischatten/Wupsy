# Zielgebundene Schleimtropfen – visueller Prototyp V2, Zielpunkt zuerst (0.10.0, Auftrag T2b)

> **Hinweis (Auftrag T3):** Die Prototypschalter (Umgebungsvariablen, Varianten A bis E), die Testwallpaper `WSS-Slime-Target-Prototype-v1`, `-Budget-v1` und `WSS-Slime-Target-Thread-v1` und ihre Skripte sind entfernt. Die Varianten D und E leben als Produktfunktion „Zielpfütze“ weiter (Perspektive aus/an), siehe [Slime](../effects/SLIME.md#target-puddle); Testwallpaper ist `Test-Wallpaper/WSS-Slime-Target-v1`. Messwerte und Entscheidungen dieses Dokuments bleiben unverändert.

Grundlage sind die [Machbarkeitsanalyse T1](Zieltropfen-Analyse-T1.md) und der [Prototyp T2a mit Nachtrag T2a.1](Zieltropfen-Prototyp-T2a.md).
Dieses Dokument ist eine historische Analyse, keine technische Regel. Der Prototyp bleibt isoliert: kein Szenenformat, keine
Oberfläche, keine produktive Integration, nur Direkter Tropfen. Der Bildeindruck ist abgenommen, Variante E wurde
bevorzugt; die Entscheidungen für die Produktintegration stehen in [T2c](Zieltropfen-Prototyp-T2c.md), Abschnitt 1.

Kennzeichnung: **[Messung]** in diesem Auftrag gemessen (lokale Testläufe, Debug-Build, keine Release-Messung), **[Beleg]** im Quellcode
gelesen, **[Annahme]** nicht geprüft.

## 1. Prüfanleitung

Prüf-App: lokal gebauter ARM64-Release-Build `dist/T2b/Wupsy.app` (ad-hoc signiert, kein DMG). `dist/T2a` und `dist/T2a1` sind unverändert.
Testwallpaper wie in T2a (`Test-Wallpaper/WSS-Slime-Target-Prototype-v1` und `...-Budget-v1`, einmal importieren). Die Variante gilt für das
ganze Programm und wird **beim Start** gewählt; läuft Wupsy, zuerst beenden. Jeder Befehl im Projektordner:

| Variante | Bedeutung |
|---|---|
| A | bisheriges Verhalten (mit Shader-Korrektur T2a.1), bitgleich |
| B | V1 aus T2a, Größe unverändert |
| C | V1 aus T2a, mit perspektivischer Größenanpassung |
| **D** | **V2: Zielpunkt über die Fläche, Größe unverändert** |
| **E** | **V2 mit perspektivischer Größenanpassung** |

```bash
open dist/T2b/Wupsy.app
```

```bash
open --env WUPSY_SLIME_TARGET=B dist/T2b/Wupsy.app
```

```bash
open --env WUPSY_SLIME_TARGET=C dist/T2b/Wupsy.app
```

```bash
open --env WUPSY_SLIME_TARGET=D dist/T2b/Wupsy.app
```

```bash
open --env WUPSY_SLIME_TARGET=E dist/T2b/Wupsy.app
```

Mit Konsole (je Quelle eine Zeile `[T2b] …` mit gespeicherter, benötigter und wirksamer Fallstrecke, Intervall, unerreichtem Anteil und Tabellengröße):

```bash
WUPSY_SLIME_TARGET=E dist/T2b/Wupsy.app/Contents/MacOS/Wupsy
```

D und E verlängern das wirksame Intervall **automatisch**, wo das Budget es braucht (der Schalter `WUPSY_SLIME_TARGET_INTERVAL=1` ist dafür
nicht nötig; für B und C gilt er weiter). `WUPSY_SLIME_TARGET_NORMALIZE=1` gilt für alle Varianten.

**Was zu prüfen ist** (jede Variante etwa eine Minute, vor allem D und E):

1. Hauptszene: Die Startregion (1000 px breit) deckt die Pfütze nur zum Teil ab. D und E verteilen die Tropfen gleichmäßig über die Fläche, die
   die Region erreicht, **auch in den schmalen Randbereichen und rund um die Öffnungen**; B und C verteilen gleichmäßig je Falllinie. Wirkt
   die Fläche gleichmäßiger bedeckt (keine Häufungen an der Bucht, keine leeren Stellen)?
2. Fallen die Tropfen weiter senkrecht und ohne seitliche Bewegung? Wechselt die Startposition sichtbar nur durch das Auswählen anderer Falllinien?
3. Keine Sprünge bei der Übergabe an die Pfütze (Größe, Lage, Farbe, Glanz).
4. Budgetszene (`WSS-Slime-Target-Prototype-Budget-v1`): In D und E erreichen die Tropfen die ganze Fläche, auch vorne. Das Intervall wird dafür
   automatisch verlängert (0,45 s gespeichert, 0,54 s wirksam). Wirkt die Rate noch passend? Mit B oder C wird dieselbe Szene an der Fallstrecke gekappt.
5. Sehen Wellen und Spritzer an der Einsinkstelle weiter richtig aus; bleibt die Helligkeitskorrektur T2a.1 erhalten (kein Aufhellen um die Öffnungen)?

## 2. Umsetzung

**Zielwahl [Beleg].** Der gemeinsame `WSSSlimeTargetPlan` bekommt den Schalter `lateral` (Varianten D, E, nur bei einer Startregion als Rechteck;
eine Punktquelle hat nur eine Falllinie und bleibt V1). Je Ereignis (reine Funktion aus Ereignisnummer, Seeds und Geometrie):

1. Quer zur Fallrichtung wird die Pfütze in Zellen von etwa 3 px zerlegt (64 bis 512 Zellen) über den Streifen, den die Startregion projiziert. Für jede
   Zelle wird einmal je Quelle-Pfütze-Paar die Länge des Materials auf der Falllinie bestimmt (Randabstand wie in V1, Öffnungen sind kein
   Material) und als laufende Summe gespeichert (**Querschnittstabelle**). Die Falllinie läuft nur durch den Teil, den die gedrehte Startregion
   überdeckt (Sehne des Rechtecks).
2. Ein Punkt (u1, u2) der zweidimensionalen Folge mit niedriger Diskrepanz (Plastikzahl), um den Seed verschoben und leicht verwackelt (±1,5 %), wählt
   die Zelle über die laufenden Summen (Dichte quer ∝ Materiallänge, also **flächengleichverteilt**) und die Stelle auf der Falllinie gleichverteilt über deren
   gültige Strecken. Inseln und schmale Fortsätze erhalten ihren Flächenanteil.
3. Die Startposition liegt auf der Sehne des Rechtecks, so früh, dass der Tropfen den Punkt innerhalb der Fallstrecke erreicht, und so spät, dass
   die Mindeststrecke bleibt (Pad plus Tropfenmaß); innerhalb dieses Fensters gleichverteilt (golden gestreute dritte Zahl). Der Tropfen fällt
   **entlang der eingestellten Fallrichtung**, nichts bewegt sich seitlich; kein Start liegt außerhalb der Region.
4. Findet eine Zelle am äußersten Materialrand auf ihrer Linie keinen gültigen Punkt, kommt der nächste Versuch derselben Folge (höchstens acht), nie ein Punkt
   zu nah am Rand. Kein Punkt nach acht Versuchen: kein Ziel (kam in keiner Prüfung vor).

**Gemeinsamer Zielplan, alle Aufrufstellen [Beleg].** `WSSSlimeConfiguration.spawnOffset` fragt bei einem seitlichen Plan den Plan (die drei Aufrufstellen
`WSSSlimeDropEvents` ×2 und `WSSSlimePrototype` ×1 sowie der Plan selbst nehmen dasselbe Ergebnis). Wo die Zeichenwege die Konfiguration schon mit der
Größe des Ereignisses verwenden (`sized(event:)`), trägt diese die Startposition als nicht gespeicherten Wert `puddleSpawn` mit, damit die Größenänderung der
Perspektive den Plan nicht erneut anders befragt (das fiel im ersten Test als Abweichung bis 0,5 px auf). Größe (`sized`), Treffer (`plannedTarget`,
`hit`) und Quellenzeichnung lesen alle dieselben Zahlen; die Fallbeschleunigung, die Reaktionen und der Shader sind unverändert.

**Fallstrecke und Budget.** Die benötigte Fallstrecke ist das Maximum über die Zellen von (Ende des Materials auf der Linie − Länge der Sehne): Weil der Start
innerhalb der Region frei liegt, sinkt sie gegenüber V1 (Hauptszene: **892,4 px statt 958,6 px**). Die Planung verwendet das vorhandene Verfahren:
Die Kapazität aller anderen Quellen bleibt reserviert, die Fallstrecke wird nicht gekappt, und wenn die Quelle (acht fliegende Tropfen) oder die Szene (64)
es nicht zulässt, wächst das **wirksame** Intervall in Schritten von 3 % (die gespeicherte Szene bleibt unverändert). Ohne Bedarf bleibt das Intervall.

## 3. Ergebnisse [Messung]

**Verteilung über die Fläche** (Hauptszene, 6000 Ereignisse, 10 × 8 Zellen aus Spalte quer und Tiefe, Chi-Quadrat gegen die flächengleiche Verteilung der
Materialpunkte des Streifens mit Randabstand, Freiheitsgrade 73):

| | Chi-Quadrat | Bewertung |
|---|---|---|
| V1 (B) | 254 | abgelehnt: schmale Bereiche erhalten pro Fläche zu viel |
| V2 (D) | 15 (vor der Verwackelung 2,8) | passt (Grenze 73 + 4σ = 121) |

Tiefendrittel hinten/Mitte/vorne bei 3000 Ereignissen: B 26,1 / 39,9 / 34,0 %, D 27,6 / 39,4 / 33,0 % (Materialfläche 27,2 / 39,3 / 33,5 %).
Das Streudiagramm der Auftreffpunkte (Prüfbild) zeigt bei D eine gleichmäßige, haufenfreie Bedeckung des Streifens ohne Gitter; die Öffnungen bleiben frei.

**Weitere Geometrie** (Tests `WSSSlimeTargetAreaTests`, alle bestanden):

- **Region breiter als die Pfütze** (2800 px): keine fehlenden Ziele in 4000 Ereignissen, Punkte von x = 249 bis 1472 (Pfütze 230 bis 1490, abzüglich Randabstand).
- **Region schmal oder versetzt** (160 px mittig, 300 px links, 260 px rechts): alle Punkte liegen in der Region (z. B. 720 bis 880 bei 160 px), keine fehlenden Ziele.
- **Region neben der Pfütze**: keine Quelle im Plan, keine Treffer, definiertes Verhalten (Abschnitt 5).
- **Gedrehte Quelle und Pfütze, andere Fallrichtungen** (Drehung 0,35 / −0,5 / 0 rad, Richtung 180 / 160 / 200°, Pfütze 0 / 0,2 / −0,15 rad): alle Ziele gültig, in der
  Region, Chi-Quadrat 6 bis 9 bei 36 bis 45 Freiheitsgraden; benötigte Fallstrecke 1001 / 1229 / 930 px, Intervall unverändert.
- **Unregelmäßige Fläche** (künstliche Maske: großer Körper mit Loch, 40 px breiter Fortsatz, getrennte Insel): Chi-Quadrat 22 bei 55 Freiheitsgraden; die
  Insel erhält 2,1 % der Tropfen (Anteil an der Fläche 2,9 %, an der um den Randabstand verkleinerten Fläche 1,95 %), der Fortsatz wird bedient, im Loch landet nichts.
- **Öffnungen und Randabstand**: in 5000 Ereignissen kein Punkt in einer gemalten Öffnung, kein Punkt näher am Rand als 0,6 Radien (0,98-fach toleriert).
- **Determinismus**: gleiche Ergebnisse bei umgekehrter Abfragereihenfolge und bei einer zweiten Planung; Formationen nehmen eigene Seeds aus demselben Plan.
- **Unverändert ohne Zielplan**: Variante A bildgleich zum Stand T2a.1 (Bildvergleich der Hauptszene und der Budgetszene, Unterschied 0), `WSSSlimeTargetPrototypeTests` (V1) unverändert grün.

**Konsistenz der Zeichenwege**: Für jeden Tropfen von 60 s (D und E) stimmen Punkt des Treffers, Größe, Startposition der Quelle (Pad) und Zustand des Tropfens
überein; keine seitliche Abweichung zwischen Start und Falllinie (< 0,01 px); Übergabe vor Kontakt.

**Budgets und Intervall:**

- Hauptszene: gespeichert 700 px, 0,6 s; D und E brauchen 892,4 px; das Budget reicht, **Intervall bleibt 0,6 s** (keine unnötige Verlängerung), 0 % unerreicht.
- Budgetszene (gespeichert 560 px, 0,45 s, langsame Tropfen): D und E verwenden 892,4 px und verlängern das Intervall auf **0,54 s (+20 %, Rate −16,7 %)**, alles
  Material erreichbar; zum Vergleich B mit `INTERVAL=1` brauchte 958,6 px und 0,574 s. Quellenbudget (acht) eingehalten.
- **Mehrere Quellen, Szenenbudget 64**: 11 Quellen mit Intervall 1,4 s (gespeichert 33 Plätze): 44 von 64, nichts verlängert. 10 Quellen mit 0,7 s (gespeichert 50): 64 von 64,
  die letzten drei Quellen auf 0,864 s verlängert. 10 Quellen mit 0,58 s (gespeichert 60): 64 von 64, acht Quellen auf 0,739 s verlängert. Überall 0 % unerreicht, keine
  Überschreitung, gespeicherte Werte unverändert.

## 4. Zusätzlicher Ressourcenbedarf

- **Tabelle je Quelle-Pfütze-Paar** [Messung, Beleg]: eine Liste Gleitkommazahlen mit höchstens 513 Einträgen plus kleinem Kopf, in der Hauptszene 334 Zellen = **1404 Byte**; Obergrenze
  **2,1 KB**. Sie entsteht einmal bei der Planung (kein Aufbau je Frame oder Tropfen).
- **Zwischenspeicher der Ziele** (aus T2a): höchstens 256 Einträge, [Schätzung] unter 20 KB je Quelle; er ist nur eine Abkürzung (gleiche Eingaben, gleiche Werte).
- Vorbereitung in der Hauptszene (Debug-Build): Planung 67 ms (B: 65 ms; Anteil der Bestimmung der Höhe des Materials über die Textur überwiegt), 3000 Ziele in 86 ms
  (etwa 29 µs je Ziel mit Cache-Fehlgriff). Keine Release-Messung. Die bisherige Annahme eines geringen Mehrbedarfs trifft zu: **kein neuer Texturspeicher, keine
  neue GPU-Ressource, kein Renderpass**; der Bedarf liegt im KB-Bereich auf dem Hauptspeicher.
- Die gespeicherten Distanzfelder werden weiter genutzt, nicht kopiert.

## 5. Verbleibende Einschränkungen

1. **Dünne Strukturen**: Material, das schmaler ist als der doppelte Randabstand (0,6 × Tropfendurchmesser, bei 26 px etwa 16 px), erhält keine Tropfen, solange irgendwo im Streifen Material mit
   Randabstand existiert; das ist gewollt (der Tropfen würde überstehen), bedeutet aber, dass sehr schmale Fortsätze leer bleiben. Dazu gehört der Rand der Pfütze: Die Fläche für die
   Verteilung ist die um den Randabstand verkleinerte.
2. **Nichts erreichbar**: Erreicht die Startregion kein Material, wird die Quelle nicht geplant und verhält sich wie A (keine Treffer, wenn nichts unter ihr liegt). Ein Hinweis an
   Nutzer ist Aufgabe der späteren Produktintegration.
3. **Rangfolge bei mehreren Quellen**: Die Intervallverlängerung folgt der Ebenenreihenfolge; frühere Quellen behalten ihre Rate, spätere werden stärker gebremst. Eine gleichmäßige
   Aufteilung wäre eine Produktentscheidung. Wo das Szenenbudget auch mit dem längsten Intervall (3600 s) nicht reicht, fällt die Planung auf die gespeicherte Strecke zurück
   (nicht vorgekommen).
4. **Nur Rechteckregion**: eine Punktquelle hat eine Falllinie (V1). Hängender Faden, Oberflächenfluss und Formationsmodi neben Direktem Tropfen sind nicht Teil des Prototyps.
5. **Zellen von 3 px**: Die Zellmasse sind auf der Zellenmitte berechnet; an Materialkanten mit sehr steiler Längenänderung (Insel-, Lochrand) weicht die Dichte um wenige Prozent ab (nicht
   sichtbar, statistisch im Chi-Quadrat enthalten). Der Randabstand hängt vom Durchmesser des Ereignisses ab, die Tabelle rechnet mit dem nominalen.
6. **Visuell offen**: Wie ein Tropfen wirkt, der aus weit seitlich versetzter Startposition der Region senkrecht über die Pfütze fällt (keine Bewegung, aber
   gleichmäßige Fläche), und die endgültige Perspektivsteuerung.
7. Grenzen der Prüfung: Debug-Build für alle Zahlen, keine Release-Leistungsmessung, kein Lauf der gesamten Suite, keine VM, keine CI.

## 6. Eignung für die Produktintegration

V2 hält die Anforderung „Pfütze malen, Öffnungen malen, Quelle platzieren, verbinden; Verteilung übernimmt Wupsy“ rechnerisch ein: Alle Zeichen- und Rechenwege teilen einen reinen, zustandslosen
Plan; es gibt keine neue Simulation, keine neue GPU-Last und eine Tabelle von etwa 1 bis 2 KB. Für ein Produkt bleiben zu klären: Anzeige des wirksamen Intervalls im Inspektor, die Aufteilung
des Szenenbudgets zwischen Quellen, das Verhalten bei fehlendem Ziel (Meldung), das Format (`puddleTarget` in der Quelle, Kennung in der Pfütze, siehe T1 Abschnitt 10), die Perspektiv-Steuerung
und Hängender Faden. Eine Release-Leistungsmessung und eine VM-Prüfung fehlen noch.

## 7. Geänderte und neue Dateien (T2b)

- `Sources/Wupsy/WSSSlimeTargetPrototype.swift` (Varianten D, E, Querschnittstabelle, seitliche Zielwahl)
- `Sources/Wupsy/WSSSlimeLayer.swift` (`spawnOffset` fragt den Plan, `plainSpawnOffset`, `puddleSpawn`)
- `Tests/WupsyTests/WSSSlimeTargetAreaTests.swift` (neu, 12 Tests)
