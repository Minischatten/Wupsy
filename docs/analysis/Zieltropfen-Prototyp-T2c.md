# Zielgebundene Schleimtropfen – hängende Fäden im Prototyp (0.10.0, Auftrag T2c)

> **Hinweis (Auftrag T3):** Die Prototypschalter (Umgebungsvariablen, Varianten A bis E), die Testwallpaper `WSS-Slime-Target-Prototype-v1`, `-Budget-v1` und `WSS-Slime-Target-Thread-v1` und ihre Skripte sind entfernt. Die Varianten D und E leben als Produktfunktion „Zielpfütze“ weiter (Perspektive aus/an), siehe [Slime](../effects/SLIME.md#target-puddle); Testwallpaper ist `Test-Wallpaper/WSS-Slime-Target-v1`. Messwerte und Entscheidungen dieses Dokuments bleiben unverändert.

Grundlage sind die [Machbarkeitsanalyse T1](Zieltropfen-Analyse-T1.md), der [Prototyp T2a mit Nachtrag T2a.1](Zieltropfen-Prototyp-T2a.md) und der
[Prototyp V2 aus T2b](Zieltropfen-Prototyp-T2b.md). Dieses Dokument ist eine historische Analyse, keine technische Regel. Der Prototyp bleibt
isoliert: kein Szenenformat, keine Oberfläche, keine produktive Zielverknüpfung, kein Oberflächenfluss. Die Abnahme des Bildeindrucks steht aus.

Kennzeichnung: **[Messung]** in diesem Auftrag gemessen (lokale Testläufe, Debug-Build, keine Release-Messung), **[Beleg]** im Quellcode gelesen,
**[Annahme]** nicht geprüft.

## 1. Produktentscheidungen für T3 (nur festgehalten, nicht implementiert)

T2b ist visuell abgenommen. Variante E wurde ausdrücklich bevorzugt: Die perspektivisch kleineren Tropfen im hinteren Bereich erzeugen
besonders als Desktop-Wallpaper einen überzeugenden räumlichen Eindruck. Für die spätere Produktintegration (T3) gilt:

1. **Zielwahl:** flächenbezogen nach V2 (Zielpunkt zuerst, gleichverteilt über die erreichbare Fläche).
2. **Perspektive:** die perspektivische Größenanpassung ist standardmäßig aktiv (Variante E) und über eine Checkbox abschaltbar (Variante D).
3. **Zielpfütze:** wird im Inspektor der Quelle ausdrücklich ausgewählt. **Standard: keine Zielverknüpfung** (die Quelle verhält sich wie bisher).
4. **Anzeige:** der Inspektor zeigt den aktuell vergebenen Ebenennamen der Pfütze.
5. **Verknüpfung:** intern über eine dauerhafte, eindeutige ID der Pfütze, unabhängig vom Ebenennamen. Umbenennen aktualisiert nur den angezeigten
   Namen und beeinträchtigt die Verknüpfung nicht.
6. **Fallstrecke:** bei aktiver Zielverknüpfung automatisch (aus der erreichbaren Fläche).
7. **Intervall:** das wirksame Emissionsintervall wird bei Bedarf automatisch verlängert; **die gespeicherten Benutzereinstellungen bleiben erhalten**.

Offen für T3 (hier nicht entschieden): Format und Migration der Verknüpfung, Texte (Deutsch und Englisch), Anzeige des wirksamen Intervalls und der
automatischen Fallstrecke, Verhalten bei gelöschter Zielpfütze (Verknüpfung entfällt oder wird gemeldet), Verteilung des Szenenbudgets auf mehrere Quellen.

## 2. Prüfanleitung

Prüf-App: lokal gebauter ARM64-Release-Build `dist/T2c/Wupsy.app` (ad-hoc signiert, kein DMG). `dist/T2a`, `dist/T2a1` und `dist/T2b` sind unverändert.
Testwallpaper: `Test-Wallpaper/WSS-Slime-Target-Thread-v1` (einmal in Wupsy importieren und als Wallpaper wählen). Die Variante gilt für das ganze Programm
und wird **beim Start** gewählt; läuft Wupsy, zuerst beenden. Jeder Befehl im Projektordner:

| Variante | Direkte Tropfen | Hängende Fäden |
|---|---|---|
| A | bisheriges Verhalten | bisheriges Verhalten |
| B, C | V1 aus T2a (B ohne, C mit Perspektive) | unverändert (kein Ziel) |
| **D** | V2, Größe unverändert | **V2, Größe unverändert** |
| **E** | V2 mit Perspektive | **V2, Tropfengröße mit Perspektive** |

```bash
open dist/T2c/Wupsy.app
```

```bash
open --env WUPSY_SLIME_TARGET=D dist/T2c/Wupsy.app
```

```bash
open --env WUPSY_SLIME_TARGET=E dist/T2c/Wupsy.app
```

Zusatzschalter für den Faden (nur mit E sinnvoll): die **Fadenbreite folgt der Tropfengröße**:

```bash
open --env WUPSY_SLIME_TARGET=E --env WUPSY_SLIME_TARGET_THREAD=1 dist/T2c/Wupsy.app
```

Mit Konsole (je Quelle eine Zeile `[T2c] … hanging source …` mit Fallstrecke, Intervall, unerreichtem Anteil, Tabelle):

```bash
WUPSY_SLIME_TARGET=E dist/T2c/Wupsy.app/Contents/MacOS/Wupsy
```

**Was zu prüfen ist** (die direkten Tropfen sind abgenommen und müssen nicht erneut geprüft werden):

1. Die **grünere Quelle** hat ihren Ansatz sichtbar am oberen Bildrand (Fläche gezeichnet, Startregion 600 px, schmaler als die Pfütze). Wächst der Faden aus dem Ansatz,
   bildet sich der Tropfen am Fadenende, und löst er sich ohne Sprung ab (Lage, Größe, Form)? Zieht sich der Faden danach zurück?
2. Fällt der gelöste Tropfen **senkrecht** unter dem Fadenende bis in die Pfütze (keine seitliche Bewegung, kein Versatz zur Stelle, an der er einsinkt)?
3. Die **gelbere Quelle** hat ihren Ansatz vollständig über dem Bild (Startregion 1000 px, breiter als die Pfütze, Ansatz ausgeblendet): Es erscheinen nur die
   fallenden Tropfen, ohne dass etwas an der falschen Stelle auftaucht.
4. Verteilung der Auftreffpunkte: gleichmäßig über die Fläche, auch hinten und vorne, nie in einer Abflussöffnung, auch nicht in der Insel am Rand zu nah an der Kante.
5. Mit E: die Tropfen sind hinten kleiner (Faden unverändert, nur der Tropfen). Mit dem Zusatzschalter wird der Faden dünner, wenn sein Tropfen weit hinten
   landen wird. Welche Darstellung wirkt stimmiger? (Der Unterschied ist klein; er ist am deutlichsten bei den hintersten Zielen.)
6. Wellen und Spritzer am Einsinkpunkt wie bei den direkten Tropfen, keine Sprünge bei der Übergabe an die Pfütze.

## 3. Untersuchung: Faden und Tropfenbildung heute

[Beleg] aus `WSSSlimePrototype` (Faden), `WSSSlimeDropEvents` (Tropfenereignisse) und `WSSSlimePuddleInteraction` (Treffer):

| Phase | Zeit (Animationssekunden) | Verhalten |
|---|---|---|
| Wachsen | 0,3 bis 3,4 | Der Faden wächst aus dem Ansatz, `bend` und `sway` formen ihn |
| Strecken | 2,45 bis 3,8 | Der Tropfen bildet sich am Fadenende (Hals, Größe wächst) |
| Ablösen | 3,8 (`release`) | Der Tropfen löst sich an der Spitze, `Centerline(reach: length)` ist die Ablöselage |
| Fallen | ab 3,8 | freier Fall entlang der Fallrichtung, Beschleunigung wie beim direkten Tropfen |
| Rückbildung | 3,8 bis 4,72 | Der Faden zieht sich in den Ansatz zurück (`retractionDuration` 0,92 s) |
| Ansatzfläche | 0 bis 5,2 | die Fläche am Ansatz blendet ein und nach der Rückbildung aus |

Wesentliche Unterschiede zum direkten Tropfen, die für das Ziel zählen:

- **Der Tropfen löst sich nicht am Ansatz, sondern an der Fadenspitze.** Die Spitze liegt um `vector(d)` unter und neben dem Ansatz (`HangingRelease`): in Fallrichtung um etwa
  120 px, seitlich um die Neigung des Fadens (`bend` 6, `sway` 2,5, Neigung des Ansatzes). In der Testszene liegt der seitliche Versatz bei **6,4 bis 6,8 px**, bei
  geneigtem Ansatz entsprechend mehr. Der Tropfen fällt entlang der Linie durch die **Fadenspitze**, nicht durch den Ansatz.
- Die Spitzenlage hängt linear von der Tropfengröße ab (`dropOffset = 13,5 · d / 19`): Ein kleinerer Tropfen sitzt näher an der Spitze.
- `HangingRelease.fit` verkürzt den Faden, wenn die Fallstrecke kürzer als der Faden ist. Bei den automatischen Strecken ist `fit` 1.
- Die Mindestzeit eines Ereignisses (`readyTime` = (3,8 + 0,92) / Geschwindigkeit) begrenzt das kleinste Intervall: Mit Geschwindigkeit 2 sind das 2,36 s, mit 20 % Variation 2,95 s.
- Die Ansatzposition ist die Startposition des Ereignisses (`spawnOffset`), die Fläche am Ansatz und der ganze Faden wandern mit ihr (ein reiner Versatz `origin` des Bildes).
  Die perspektivische Größe aus `sized(event:)` gilt vom ersten Moment des Ereignisses an: Es gibt keinen Größensprung beim Ablösen.
- Sichtbarer und ausgeblendeter Ansatz (`showsAnchor`) ändern nur die Zeichnung (der Rest am Ansatz dünnt aus), nicht Geometrie, Zeit und Tropfen.

## 4. Umsetzung

**Wiederverwendung [Beleg].** Der gemeinsame `WSSSlimeTargetPlan` aus T2b bleibt der einzige Träger der Zielwahl; hinzu kommt nur die Ablösegeometrie des Fadens
(`Hanging`: `HangingRelease` der Zeichnung und die Achse der Neigung). Tabelle, Zwischenspeicher, `spawnOffset`, `puddleSpawn`, `sized(event:)`, Trefferberechnung, Budgetplanung
und Ereignisfenster sind dieselben wie bei den direkten Tropfen. Zwei Größen des Plans sind jetzt Funktionen:

- `begin(d)`: ab welchem Weg ab Ansatz ein Tropfen einsinken darf: **ein Durchmesser unter der Ablösestelle**. Beim direkten Tropfen unverändert `padExtent + 1,175 d`, beim Faden
  `vector(d).y · fit + d` (bei d = 26 rund 151 px).
- `shift(d)`: der seitliche Versatz der Falllinie gegen die Ansatzlinie (0 beim direkten Tropfen).

**Zielwahl mit Versatz.** Der Zielpunkt P wird wie in V2 über die Fläche gewählt, aber auf den **Falllinien** (nicht den Ansatzlinien): Die Querschnittstabelle bedeckt den
um den nominalen Versatz verschobenen Streifen der Startregion. Nach der Wahl von P steht seine Tiefe und damit der Perspektivfaktor und die tatsächliche Größe des Ereignisses
fest (`d_ist = d · Faktor`; es gibt keine Rückkopplung, weil P nicht von `d_ist` abhängt). Daraus folgt der Versatz `shift(d_ist)`, die **Ansatzlinie = Falllinie − Versatz**, und auf
ihr der Ansatz in der Sehne der Startregion (früh genug für die Fallstrecke, spät genug für `begin(d_ist)`). Dadurch geht die Falllinie des gelösten Tropfens exakt durch P, und der
Ansatz liegt in der Region. Kann die Ansatzlinie die Region knapp verfehlen (am Rand des Streifens, wenn `d_ist` stark vom nominalen abweicht, höchstens wenige Pixel), kommt der nächste
Versuch derselben Folge; es gibt keinen ungültigen Punkt.

**Punktquelle (kein Rechteck).** Der Faden fällt auf einer Linie; P wird wie in V1 auf der um `shift(d)` verschobenen Linie gewählt. Weil `d_ist` erst nach P feststeht, wird geprüft, ob P
auf der tatsächlichen Linie noch mit Randabstand im Material liegt; sonst kommt der nächste Versuch der Folge (höchstens acht).

**Freigabe.** Hängende Fäden werden nur mit D und E geplant; A bis C lassen sie wie bisher (kein Ziel).

**Konsistenz [Messung, Tests].** Für alle Tropfen von 120 s (D und E): Auftreffpunkt der Zeichnung = Zielpunkt (< 0,01 px), seitlicher Versatz der Falllinie = `shift(d)` (< 0,001 px), Tropfengröße im Ereignis =
Größe der Zeichnung, Zustand des gelösten Tropfens (Radien) in der Zeichnung = Zustand, den die Pfütze übernimmt (< 1e-4), Ansatz im Bild = Ansatz des Plans (< 0,001 px) in jeder Phase der Fadenbildung.

## 5. Perspektive: Tropfen oder auch Faden

Die perspektivische Größe wirkt in E auf den **Tropfen**. Was geschieht mit dem Faden?

- **Länge**: unverändert. Der Ansatz ist die Decke; wie weit der Tropfen unter ihr entsteht, hängt nicht von der Stelle ab, an der er einsinken wird. Eine verkürzte Länge würde zudem die Ablösegeometrie (`fit`,
  Versatz, Fallstrecke) je Ereignis ändern; das bleibt aus dem Prototyp.
- **Breite**: wäre proportional sinnvoll denkbar (ein dünnerer Faden für ein weiter hinten einsinkendes Ziel). Der Prototypschalter `WUPSY_SLIME_TARGET_THREAD=1` skaliert die Fadenbreite mit dem
  Faktor des Ereignisses (`sized(event:)`, rein darstellend, ohne Einfluss auf Ziel, Fallstrecke und Budget). Im Bildvergleich (Faktor 0,70 gegen 1,0) ist der Unterschied klein: Der Faden bleibt in seiner
  Hauptausdehnung (Länge) gleich, nur die Wurzel ist dünner. **Empfehlung** bis zur Abnahme: Tropfen allein (Schalter aus), weil die Wirkung gering ist und der Faden ohnehin am Rand bzw. oberhalb des
  Bildes steht; der Schalter bleibt, bis Du entschieden hast.
- Der Tropfen ist ab dem ersten Moment des Ereignisses perspektivisch verkleinert (seine Größe wächst mit dem Faden von klein auf `d_ist`): Es gibt keinen Größensprung beim Ablösen und keinen bei der Übergabe.

## 6. Ablösen, Fall und Einsinken [Messung]

- **Ablösen**: Zwischen zwei Bildern (0,02 s) um die Ablösung ändert sich die Lage des Tropfens um weniger als 3,5 px und seine Radien um weniger als 0,8 / 1,5 px (Prüfschwellen; das ist die Bewegung der Ablösung selbst); der Plan verändert nichts daran,
  denn die Bildinhalte vor der Ablösung sind in D bis auf den Versatz **bitgleich** zu denen ohne Plan (`testVariantDOnlyMovesTheFilament`).
- **Fall**: senkrecht entlang der eingestellten Richtung, auch bei gedrehter Quelle und anderer Fallrichtung (Drehung 0,35 rad, Richtung 160°; Richtung 200°).
- **Einsinken**: der Treffer (`plannedHit`) nimmt den Punkt des Plans; Kontakt, Übergabe und Reaktion unverändert. Die Übergabe geschieht vor dem Kontakt (`handover < contactTime`).

## 7. Budget

Die Planung ist dieselbe wie bei den direkten Tropfen (Abschnitt 2 und 3 aus T2b) mit den Kenngrößen des Fadens:

- **Fallstrecke**: automatisch aus der Querschnittstabelle (Ende des erreichbaren Materials ab Sehne), nie gekürzt. Testszene: grüne Quelle 717,4 px, gelbe Quelle 902,4 px (gespeichert 700 px).
- **Kapazität**: `fallingCapacity` zählt Tropfen im freien Fall (konservativ mit der vollen Strecke) und setzt als kleinstes Intervall die Zeit des Fadens (`readyTime`): Die Zeit der Faden- und Tropfenbildung
  macht das Intervall länger, aber keinen Tropfen „fliegend“; sie wird im Zeitfenster der Ereignisse (`longestLife = release / Geschwindigkeit + Fallzeit`) berücksichtigt. Daher ist bei Fäden die Kapazität je Quelle klein (1 bis 2).
- **Intervall**: bleibt, wo das Budget reicht (Testszene: 3,2 s und 3,0 s bleiben); wo nicht, wächst das wirksame Intervall in Schritten von 3 %. Gespeicherte Werte bleiben unverändert.
- **Mehrere Quellen** [Messung]: 40 Quellen, die gespeichert zusammen 40 von 64 Plätzen brauchen, brauchen mit der automatischen Strecke 80: die Planung verlängert die Intervalle der späteren Quellen
  (längstes wirksames Intervall 4,34 s) auf 64 von 64; 60 Quellen ebenso. Gemessene gleichzeitig fallende Tropfen über 60 s: höchstens 64 in der Szene, 2 je Quelle (Grenzen 64 und 8). Der gesamte Bereich bleibt erreichbar (0 % unerreicht).

## 8. Gezielte Prüfungen [Messung]

`WSSSlimeTargetThreadTests` (11 Tests, alle bestanden), dazu der gezielte Lauf `WSSSlime` (386 Tests, 0 Fehler, 1 übersprungen; Protokoll in `dist/T2c/logs`):

- **Verteilung**: Chi-Quadrat gegen die flächengleiche Verteilung (6000 Ereignisse, 73 Freiheitsgrade): D 14,1, E 14,3 (Grenze 121). Keine fehlenden Ziele.
- **Gültigkeit**: 4000 Ereignisse je Variante: jeder Punkt im Material, Randabstand ≥ 0,6 Radien (mit Toleranz), nie in einer Öffnung, Wege zwischen `begin` und Fallstrecke.
- **Punktquelle, gedrehte Quelle, andere Fallrichtung**: alle Ziele gültig, jeder Tropfen trifft, unerreichter Anteil unter 5 %.
- **Determinismus**: gleiche Ziele bei umgekehrter Abfragereihenfolge und bei zweiter Planung; Fenster der Tropfen unabhängig von der Aufteilung.
- **Ohne Zielplan**: `sized`, `spawnOffset` und die Bilder des Fadens bildgleich; Variante A unverändert.
- **Direkte Tropfen aus T2b unverändert**: die Prüfwerte von T2b stimmen auf alle ausgegebenen Stellen überein (Chi-Quadrat B 253,99503397579664; D 15,064225947396526; Inseln 21,971208648863957; Drehung
  6,395325939279506), alle 29 Tests aus T2a bis T2b grün; die Anpassungen am Plan wirken nur bei `hang != nil`.
- **Shader-Korrektur T2a.1** erhalten (`WSSSlimePuddleBrightnessTests` und die Hashes der Ausgangsbilder grün).
- **Gemischte Szene**: Faden und direkter Tropfen werden nebeneinander geplant.

## 9. Zusätzlicher Ressourcenbedarf

- **Tabelle**: dieselbe Querschnittstabelle wie bei den direkten Tropfen, je Quelle-Pfütze-Paar höchstens 513 Gleitkommazahlen (2,1 KB); Testszene 200 Zellen (868 Byte) und 334 Zellen (1404 Byte).
- **Ablösegeometrie**: eine `HangingRelease` je Plan (wenige Gleitkommazahlen).
- **Zwischenspeicher**: derselbe Zielspeicher (höchstens 256 Einträge).
- Keine neue GPU-Ressource, kein Renderpass, keine Simulation, kein Format. Die Planung je Quelle dauert wie bei T2b rund 65 ms (Debug-Build, Pfützenhöhe über die Textur; [Messung] aus T2b).

## 10. Verbleibende Einschränkungen

1. Alle Einschränkungen aus T2b gelten (dünne Strukturen, kein Ziel bei unerreichbarer Fläche, Reihenfolge der Intervallverlängerung bei mehreren Quellen, Zellen von 3 px).
2. **B und C** planen keine Fäden (nur D und E); Punktquellen planen mit der V1-Methode auf einer Linie.
3. Die Ablösegeometrie des Plans entspricht der Zeichnung nur, solange der Faden beim Planen schon seine endgültigen Eigenschaften hat (Länge, Größe, Neigung); das Planen geschieht beim Laden der
   Szene, ändert sich später nichts. Für T3 (Bearbeitung im Editor) muss der Plan bei jeder Änderung dieser Werte neu entstehen.
4. Ein sehr kurzer Faden oder eine kürzere Fallstrecke als der Faden (`fit < 1`) verändert den Versatz; der Plan nimmt den Wert der endgültigen Strecke (geprüft), der Bedarf der ersten Planung (`fit` 1) kann dadurch
   um wenige Pixel abweichen.
5. Die Fadenbreite nach Perspektive ist nur ein Prototypschalter; die Länge des Fadens wird nicht skaliert.
6. Hängender Faden mit **Oberflächenfluss** (Tropfen am Ende des Flusses) ist nicht Teil dieses Prototyps.
7. Grenzen der Prüfung: Debug-Build, keine Release-Messung, keine VM, kein CI, keine Gesamtsuite.

## 11. Eignung für die gemeinsame Produktintegration beider fallenden Modi

Beide Modi teilen jetzt einen Plan, eine Tabelle, einen Zwischenspeicher und dieselbe Budgetplanung; der Unterschied ist die Ablösegeometrie (`begin`, `shift`). Für T3 gilt damit: **eine** Zielverknüpfung
(ID der Pfütze) je Quelle genügt für Direkter Tropfen und Hängender Faden, **eine** Planungsstufe beim Laden und bei Änderungen, **ein** Inspektorabschnitt. Offen bleiben die in Abschnitt 1 genannten Punkte,
der Oberflächenfluss und eine Release-Leistungsmessung.

## 12. Geänderte und neue Dateien (T2c)

- `Sources/Wupsy/WSSSlimeTargetPrototype.swift` (Fadenplan: `Hanging`, `begin`, `shift`, Zielwahl mit Versatz, Planung für Fäden, Schalter, Ausgabe)
- `Sources/Wupsy/WSSSlimeLayer.swift` (`sized(event:)`: Fadenbreite nach Prototypschalter)
- `Tests/WupsyTests/WSSSlimeTargetThreadTests.swift` (neu, 11 Tests)
- `Test-Wallpaper/WSS-Slime-Target-Thread-v1/` (neu, Szene, README, Bilder aus dem Testwallpaper der Zieltropfen)
- `scripts/generate-wss-slime-target-thread-fixtures.py` (neu)
- `docs/analysis/Zieltropfen-Prototyp-T2c.md` (neu), `docs/analysis/Zieltropfen-Prototyp-T2b.md` (Kopfzeile: Abnahme)
