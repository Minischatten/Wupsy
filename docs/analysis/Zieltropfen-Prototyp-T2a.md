# Zielgebundene Schleimtropfen – visueller Prototyp V1, Stufe 1 (0.10.0, Auftrag T2a)

> **Hinweis (Auftrag T3):** Die Prototypschalter (Umgebungsvariablen, Varianten A bis E), die Testwallpaper `WSS-Slime-Target-Prototype-v1`, `-Budget-v1` und `WSS-Slime-Target-Thread-v1` und ihre Skripte sind entfernt. Die Varianten D und E leben als Produktfunktion „Zielpfütze“ weiter (Perspektive aus/an), siehe [Slime](../effects/SLIME.md#target-puddle); Testwallpaper ist `Test-Wallpaper/WSS-Slime-Target-v1`. Messwerte und Entscheidungen dieses Dokuments bleiben unverändert.

Ausgangscommit: `96f47e2`. Grundlage ist die [Machbarkeitsanalyse T1](Zieltropfen-Analyse-T1.md). Der Prototyp ist
isoliert: kein Szenenformat, keine Oberfläche, keine Änderung des Verhaltens ohne Schalter. Dieses Dokument ist eine
historische Analyse, keine technische Regel. Die Abnahme des Bildeindrucks steht aus.

Alle Aussagen sind gekennzeichnet:

- **[Messung]**: in diesem Auftrag gemessen oder im Test erzeugt (Zahlen aus lokalen Testläufen auf dem Entwicklungsrechner,
  Debug-Build, keine Release-Messung).
- **[Beleg]**: im Quellcode gelesen.
- **[Annahme]**: nicht geprüft.

## 1. Prüfanleitung

Die Prüf-App ist ein lokal gebauter ARM64-Release-Build (`dist/T2a/Wupsy.app`, kein DMG, ad-hoc signiert). Sie ist
sonst eine normale Wupsy-App und verwendet wie diese die normale Mediathek.

**Testwallpaper** (Ordner `Test-Wallpaper/`, einmal wie jedes andere Wallpaper importieren):

| Ordner | Zweck |
|---|---|
| `WSS-Slime-Target-Prototype-v1` | Hauptszene. Eine rechteckige Tropfenquelle liegt vollständig oberhalb des Bildes (Region 1000 × 60 px, etwa 130 px über dem oberen Rand). Darunter liegt eine große, perspektivisch wirkende Pfütze: schmaler hinterer Bereich oben, breiter vorderer unten, eine Bucht rechts, eine kleine Insel, **zwei Abflussöffnungen**. Wellen und Spritzer sind an, die Wellenperspektive der Pfütze ist 30 %. Die gespeicherte Fallstrecke (700 px) endet mitten in der Pfütze. |
| `WSS-Slime-Target-Prototype-Budget-v1` | Dieselbe Szene mit kurzem Intervall (0,45 s) und langsam fallenden Tropfen. Das Fallbudget der Quelle erreicht den vorderen Teil nicht. Nur für den Budgetfall (Abschnitt 6). |

Die Zuordnung ist im Prototyp fest: **Die Zielpfütze einer Quelle ist die nächste sichtbare Pfütze unterhalb der Quelle
in der Ebenenreihenfolge.** Nur Quellen im Modus Direkter Tropfen sind betroffen. Die Variante gilt für das ganze
Programm und wird **beim Start** gewählt (Umgebungsvariablen, nicht gespeichert):

| Variable | Wert | Wirkung |
|---|---|---|
| `WUPSY_SLIME_TARGET` | fehlt oder `A` | **A**: bisheriges Verhalten, bitgleich |
| | `B` | **B**: Einsinkpunkte gleichverteilt über die gesamte Materiallänge der Falllinie, abgeleitete Fallstrecke, Tropfengröße unverändert |
| | `C` | **C**: wie B, plus Tropfengröße nach der Tiefe des Einsinkpunkts |
| `WUPSY_SLIME_TARGET_NORMALIZE` | `1` | Reaktionsstärke mit einer festen Bezugsgeschwindigkeit statt der Aufprallgeschwindigkeit |
| `WUPSY_SLIME_TARGET_INTERVAL` | `1` | Wo das Budget die Fallstrecke begrenzt, wird stattdessen das Intervall verlängert |

Vergleich A, B, C: Läuft Wupsy, zuerst beenden (über das Menüleistensymbol), denn die Variable wirkt nur beim Start. Dann im Projektordner starten.
Die Zeit ist in allen Varianten gleich (gleiche Szenenzeit, gleiche Seeds), derselbe Moment lässt sich also vergleichen.

```bash
open dist/T2a/Wupsy.app
```

```bash
open --env WUPSY_SLIME_TARGET=B dist/T2a/Wupsy.app
```

```bash
open --env WUPSY_SLIME_TARGET=C dist/T2a/Wupsy.app
```

Zusatzschalter (kombinierbar):

```bash
open --env WUPSY_SLIME_TARGET=C --env WUPSY_SLIME_TARGET_NORMALIZE=1 dist/T2a/Wupsy.app
```

Für Budgetszene und Intervall:

```bash
open --env WUPSY_SLIME_TARGET=B --env WUPSY_SLIME_TARGET_INTERVAL=1 dist/T2a/Wupsy.app
```

Mit Konsole (zeigt je Quelle eine Zeile `[T2a] …` mit gespeicherter, benötigter und wirksamer Fallstrecke und Intervall):

```bash
WUPSY_SLIME_TARGET=C dist/T2a/Wupsy.app/Contents/MacOS/Wupsy
```

**Was zu prüfen ist** (in der Hauptszene, jede Variante mindestens eine Minute):

1. Landen Tropfen hinten **und** vorne? A: nur hinten und Mitte. B und C: überall.
2. Bleiben die Tropfen bis zum Auftreffpunkt als frei fallende Tropfen erkennbar, auch wenn sie schon über dem hinteren Pfützenteil fallen?
3. Gibt es Sprünge bei der Übergabe (Größe, Lage, Farbe, Glanz) kurz vor dem Eintauchen?
4. Sitzen Wellen und Spritzer an der Stelle, an der der Tropfen eintaucht?
5. Wirken die Größen in C natürlich (hinten klein, vorne groß, Verhältnis etwa 0,69 : 1)? Bei Bedarf in den Pfützeneinstellungen die Wellenperspektive ändern: sie bestimmt das Verhältnis (0,55 + 0,45 · Wellenperspektive : 1).
6. Landet nie ein Tropfen in einer Abflussöffnung oder genau am Rand?
7. Reagiert die Pfütze vorne unverhältnismäßig stark? Mit und ohne `WUPSY_SLIME_TARGET_NORMALIZE=1` vergleichen.
8. Stört die Gleichmäßigkeit (Cluster, leere Stellen, immer dasselbe Muster)? Das Muster wiederholt sich nach einem Neustart exakt.

## 2. Umsetzung

**Neu** [Beleg]:

- `WSSSlimeTargetPrototype.swift`: `WSSSlimeTargetSettings` (Schalter aus der Umgebung, einmal beim Start gelesen),
  `WSSSlimeTargetPlan` (Zielplan einer Quelle, eine unveränderliche Referenzklasse) und `WSSSlimeTargetPrototype`
  (Planung einer Szene: Zielpfütze, abgeleitete Fallstrecke, Budget).
- `WSSSlimePuddleStretch.all`: alle Materialstrecken einer Linie (bisher nur `first`, unverändert).
- `WSSSlimeSchedule.Stream.target`: Versatz der Zielfolge (neuer Strom, die bestehenden bleiben).
- Tests: `WSSSlimeTargetPrototypeTests`. Testwallpaper und Erzeuger: `scripts/generate-wss-slime-target-prototype-fixtures.py`.

**Geändert** (jeweils nur zusätzlich, der Zweig ohne Plan ist der alte Code):

- `WSSSlimeConfiguration.puddleTarget`: der Plan, **nie gespeichert** (`Codable` bleibt eigenhändig und kennt den Wert nicht);
  `sized(event:)` wendet die Perspektivgröße an (ohne Plan: `baseSized`, der alte Code); `usesSeed` ist mit Plan wahr, damit
  Quelle und Ereignisse jedes Ereignis einzeln behandeln.
- `WSSSlimeDropSources`: `Source.targetPlan`, `plannedTarget(for:)` (Auftreffpunkt in Wegen ab dem Tropfenursprung).
- `WSSSlimePuddleInteraction`: Kandidat einer Quelle mit Plan ist nur die Zielpfütze; `hit` verzweigt zu `plannedHit`; der
  Rest von `hit` (Kontakt, Übergabe, Geschwindigkeit) ist unverändert in `finish` ausgelagert; bei `NORMALIZE` rechnet die
  Reaktionsstärke mit `referenceSpeed`.
- `WSSStaticResources`: die Pfützenvorbereitung ist nach `preparePuddles` ausgelagert (gleicher Code, früher aufgerufen), danach
  plant `targetPlanned` die Szene. Parameter `targetSettings` (Standard: Umgebung). Für die statische Editor-Canvas wird nicht geplant.

**Wiederverwendet** [Beleg]: Abstandsfeld und Öffnungen der Pfütze (`signedDistance`), `WSSSlimePuddleInteraction.frame`
(Wellen, Spritzer, Übernahme `takes`, Eintauchen), `sized(event:)` als Kanal der Größe, `spawnOffset`, Fallgesetz und
Beschleunigung, Budgetprüfung `fallingCapacity`. Keine neue GPU-Ressource, kein Renderpass, keine Simulation.

**Ablauf der Zielwahl** (`WSSSlimeTargetPlan.target`, zustandslos, gleiche Eingabe gleiches Ergebnis):

1. Fallinie ab dem Ereignisursprung (Startregion unverändert, `spawnOffset`).
2. Alle Materialstrecken der Linie, bei denen das Abstandsfeld um `0,6 · Tropfenradius` nach innen verschoben ist. Der Randabstand
   gilt dadurch **exakt** (T1 sah Wiederholversuche vor; die Verschiebung des Feldes verzerrt die Verteilung nicht und kommt ohne
   Versuche aus). Öffnungen sind im Feld Außenbereich und damit ausgeschlossen. Hält keine Strecke den Abstand, gilt das ganze Material.
3. Der Auftreffpunkt liegt bei einem Anteil `u` der Gesamtlänge dieser Strecken, `u = Bruchteil(Versatz(Seed) + (Ereignis + 1) · 0,618…)`:
   eine Folge mit niedriger Diskrepanz je Ereignisindex.
4. Tiefe `t` = Lage in Szenenhöhe zwischen höchstem (0, hinten) und tiefstem (1, vorne) Materialpunkt. Größenfaktor
   `hinten + (1 − hinten) · t` mit `hinten = 0,55 + 0,45 · wavePerspective` (nur C). [Annahme] Diese Zahlen sind der Vorschlag aus T1.
5. Ein kleiner Zwischenspeicher (256 Einträge) spart nur Rechenzeit; er ändert kein Ergebnis.

**Fallstrecke**: je Quelle eine Zahl, abgeleitet aus dem entferntesten Material über einem Raster von 17 × 17 Startpositionen
der Region, nicht gespeichert. Quelle, Ereignisse und Treffer lesen sie aus derselben Szene. Fallbeschleunigung unverändert.

## 3. Verteilung [Messung]

Hauptszene, Variante B (C ist in der Verteilung gleich, nur die Größe kommt hinzu).

| Prüfung | Ergebnis |
|---|---|
| Anteil der Einsinkpunkte hinten / Mitte / vorne (Drittel der Materialhöhe, 500 Tropfen) | A: 18,4 / 81,6 / 0,0 %. B und C: 25,6 / 41,4 / 33,0 % |
| Anteil der Materialfläche in diesen Dritteln | 27,2 / 39,3 / 33,5 % |
| Chi-Quadrat, 6000 Ereignisse, 10 Spalten × 8 Tiefenbänder gegen das **Modell** (je Linie gleichverteilt über das gültige Material) | 77,8 bei 73 Freiheitsgraden (bestanden) |
| Chi-Quadrat gegen **Flächengleichverteilung** | 344,1 bei 76 Freiheitsgraden (**abgelehnt**, siehe unten) |
| Kolmogorov-Smirnov entlang einer festen Linie, 2000 Ereignisse, `x` = 800 / 1000 / 1420 (die letzte trifft nur die Insel) | D = 0,0030 / 0,0038 / 0,0129, Grenze (1 %) 0,0364 |
| Punkte in Abflussöffnungen (Abflussmaske der Szene, 3000 Ereignisse) | 0 |
| Randabstand `0,6 · Radius` eingehalten (4000 Ereignisse) | alle |
| Wiederholbarkeit (zweite Vorbereitung, umgekehrte Reihenfolge, 3000 Ereignisse; gleiche Frames bei anderer Abfragereihenfolge) | identisch |
| Tropfen gleichzeitig in der Luft, Höchstwert / Mittel | A: 5 / 4,5. B, C: 6 / 5,3 (Grenze 8 je Quelle) |

**Folgerung zur Fläche**: Die Tiefenverteilung folgt der Fläche gut (Drittel auf wenige Prozentpunkte genau). Seitlich gilt die
Gleichverteilung der Startregion, nicht der Pfützenfläche, wie T1 für V1 vorhergesagt hat: Die Spalten am Rand der Pfütze,
wo die Linien kurz sind, bekommen je Fläche mehr Tropfen. Verhältnis Tropfenanteil zu Flächenanteil, links nach rechts:
1,23 · 0,94 · 0,94 · 0,87 · 0,94 · 0,91 · 0,84 · 0,97 · 1,16 · 1,43. Das ist ein Argument für V2 (seitliche Wahl zuerst).

## 4. Die Varianten im Vergleich [Messung]

| | A | B | C |
|---|---|---|---|
| Einsinkpunkt | Mitte der ersten Strecke (±15 %) | gleichverteilt über alles Material der Linie | wie B |
| Fallstrecke | gespeichert (700 px) | abgeleitet (958,6 px) | abgeleitet (958,6 px) |
| Tropfengröße | wie gespeichert | wie gespeichert | `0,685 … 1` · Größe nach Tiefe |
| mittlere Reaktionsstärke hinten / Mitte / vorne | 0,88 / 0,95 / – | 0,90 / 0,95 / 0,99 | 0,58 / 0,74 / 0,90 |
| dasselbe mit `NORMALIZE` | – | 0,96 / 0,96 / 0,95 | 0,62 / 0,74 / 0,87 |

**Bitgleichheit von A** [Messung]: Ein vorübergehender Differenztest (nicht im Repository) hat für zehn vorhandene Wallpaper
(Pfützen-Treffer, Einschläge, Spritzer, Reaktionen, Abflussboden, Oberflächenfluss-Tropfen, Startregion, Größenvariation,
Formationen, Lichtbrechung) Ereignisse, Zustände, Quellenbilder, Wellen, Übernahmen, Treffer und Tropfen für rund 40 Zeitpunkte
bis 30 s als Text bilden und per SHA-256 vergleichen lassen: Ausgangscommit `96f47e2` und Prototypstand ergeben
**identische** Werte. Dazu prüft ein dauerhafter Test, dass die Szene mit Variante A unverändert bleibt und `sized` ohne Plan
den alten Wert liefert.

## 5. Beobachtungen zu Übergabe, Perspektive und Reaktionen

- **Übergabe** [Messung]: Quelle (`fixedFrames`), Ereignisse und Treffer rechnen dieselbe Größe: Radien von `state(of:)` und
  Quellenzeichnung sind gleich (Test). Ein Metal-Test (Variante C, vier Tropfen) zeigt an Übergabe und Kontakt keinen Schritt über
  der Schwelle von 14 Stufen (wie im bestehenden Übergabetest). Die Übergabe beginnt wie bisher bei der ersten Berührung des Materials; bei Zielen weit
  vorne fällt der Tropfen also ein Stück über der Pfützenfläche, gezeichnet von der Pfütze (ohne Verschmelzen). In den Einzelbildern
  (Kontaktbogen eines vorderen und eines hinteren Tropfens) bleibt er als freier, ovaler Tropfen mit Glanz erkennbar. Das Urteil über
  den Bildeindruck steht aus.
- **Perspektive** [Messung]: Größenfaktor und Tiefe stimmen im Test auf 1e-4 überein; Extremwerte des Faktors 0,69 und 1,0.
  Reaktionen skalieren über die Größe mit (Durchmesser^1,5), in C hinten 0,58 gegen vorne 0,90.
- **Reaktionen vorne** [Messung]: Die Aufprallgeschwindigkeit wächst mit der Fallstrecke (424 px/s am hinteren, 588 px/s am
  vorderen Rand der Hauptszene). Wegen der Wurzel in der Stärkeformel bleibt der Einfluss in dieser Szene klein (B: 0,90 → 0,99);
  die Größe wirkt in C viel stärker. `NORMALIZE` gleicht B fast vollständig aus (0,96 / 0,96 / 0,95). [Annahme] Bei Szenen mit
  viel längeren Fallstrecken (ein Vielfaches der Bildhöhe) wird der Geschwindigkeitseinfluss größer. Eine Normierung ist billig
  (eine Zahl je Quelle), aber nicht nötig, wenn die Stärke ohnehin begrenzt (0,35 bis 1,5) ist; Entscheidung nach Bildeindruck.
- **Kosten** [Messung, Debug-Build]: Ein Aufruf von `frame(at:)` braucht in A 0,25 ms, in B und C 0,09 ms (der alte Weg sucht
  die erste Strecke je Tropfen und Frame, der neue liest einen Zwischenspeicher). Ohne Zwischenspeicher waren es 1,7 ms. Das ist keine
  Messung des Release-Builds und kein Ersatz für eine Leistungsmessung; Speicher: wenige hundert Byte je Quelle.

## 6. Fallstrecke und Budgets [Messung, Beleg]

- [Beleg] Die Budgetprüfung (`fallingCapacity`) lässt je Quelle höchstens acht fliegende Tropfen zu: Die Fallzeit
  `sqrt(Strecke / (96 · Längenskala))` darf höchstens das Achtfache der kürzesten Lücke zwischen zwei Ereignissen sein, und die
  Lücke ist mindestens die Freigabezeit `0,85 s / Tempo`. Damit begrenzt das Budget die Strecke zu
  `96 · Längenskala · (8 · Lücke)²`: bei Skala 1 und Lücke 0,85 s etwa 4400 px, bei der Skala 0,5 etwa 2200 px. Das Budget schneidet
  also vor allem langsam fallende Tropfen (kleine Fläche der Quelle) und sehr lange Strecken. In der Hauptszene (Strecke 958,6 px, Fallzeit
  3,2 s, Lücke 0,48 s) werden sieben von acht Plätzen gebraucht; die Szene wird nicht abgelehnt.
- Die Planung rechnet das Szenenbudget (64) mit: Die Kapazität aller anderen Quellen bleibt reserviert, die wirksame Strecke ist
  `min(benötigt, Grenze, die beide Budgets einhalten)`, bestimmt durch Bisektion mit derselben Prüfung, die beim Speichern gilt.
- **Budgetszene** [Messung]: gespeichert 560 px, benötigt 958,6 px. Standard (nur begrenzen): wirksame Strecke 622,1 px, **69,9 %** des
  Materials entlang der Linien liegen dahinter und werden nie angesteuert (so wie die vordere Fläche in T1 beschrieben); Linien, deren erstes Material
  hinter der Grenze beginnt, bekommen gar keinen Treffer (37 von 1500 Ereignissen): Der Tropfen fällt, blendet aus und trifft nicht (wie bisher
  ein Fehlschlag). Mit dem Schalter `INTERVAL=1`: Strecke 958,6 px, Intervall 0,45 → **0,574 s**
  (+27,6 %, die Tropfenrate sinkt um 21,6 %), alles Material erreichbar, Kapazität höchstens acht.
- **Einschätzung** (keine Produktentscheidung): Die automatische Intervallanpassung ist technisch einfach, deterministisch und billiger als
  eine unerreichte Pfützenfläche; sie verändert aber die Menge der Tropfen und damit das, was Nutzer eingestellt haben. Beim automatischen
  Zyklus (ohne festes Intervall) wächst die Zykluslänge mit der Strecke von selbst; das Budget greift dort nicht, die Rate sinkt ebenfalls. Für
  ein Produkt wäre ein sichtbarer Hinweis nötig („Intervall wurde angepasst“), und es braucht eine Regel, ob gespeichert oder nur wirksam gerechnet wird.

## 7. Eignung als Grundlage für V2

Gut geeignet. Alle Stellen, die V2 braucht, liegen bereits an einem Ort: Der Zielplan ist ein Wert, den Quelle (`sized`), Ereignisse
(`plannedTarget`) und Treffer gemeinsam befragen; die Startposition des Ereignisses wird in `target` über `anchor(event:)` bestimmt.
V2 ersetzt dort die seitliche Position durch eine aus der Querverteilung der Pfütze gewählte und leitet die Startregion-Position ab.
Offen bleibt, die drei Aufrufstellen von `spawnOffset` (Quelle, Ereignisse, Zustand) auf diese abgeleitete Position umzustellen.
Der Prototyp zeigt, dass die Gleichheit der Zeichenwege (Größe, Radien) mit einem gemeinsamen Plan prüfbar ist (Tests).

## 8. Einschränkungen und Abgrenzung

- Nur Direkter Tropfen. Hängender Faden und Oberflächenfluss sind unverändert. Keine seitliche Zielwahl (V2).
- Die Planung läuft bei der Vorbereitung der Wiedergabe, nicht beim Bearbeiten im Editor (statische Canvas ungeplant); eine bearbeitete
  Szene wird erst nach erneutem Anwenden neu geplant.
- Liegt keine zulässige Stelle auf einer Linie (kein Material innerhalb der Strecke), ist der Tropfen ein Fehlschlag.
- Die seitliche Verteilung folgt der Startregion, nicht der Fläche (Abschnitt 3). Die Startregion muss zur Pfütze passen.
- Mehrere Quellen für eine Pfütze und mehrere Pfützen sind nicht bewertet; die Zuordnung ist die nächste Pfütze darunter.
- Die Ergebnisse sind Testwerte im Debug-Build ohne reale Leistungsmessung; keine Vollsuite, keine VM, keine CI.
- Der Prototyp ist Code im Produktbaum, aber ohne Wirkung ohne Umgebungsvariable. Ob er so bleibt, entscheidet die Abnahme.

## 9. Nachtrag T2a.1: Helligkeitsveränderung der Pfütze

Bei der manuellen Abnahme von T2a fiel in A, B und C auf: Die Pfütze hellt lokal auf, besonders um die Abflussöffnungen,
und die Aufhellung verschwindet kurz nach der Welle schlagartig wieder (Eindruck: lokales Texturflimmern).

**Reproduktion [Messung].** Gerenderte Bilder (Szene `WSS-Slime-Target-Prototype-v1`, 800 × 450, Szenenzeiten
8,00 bis 9,95 s in 0,05-s-Schritten) wurden mit derselben Pfütze ohne Tropfenquelle verglichen (mittlerer Helligkeitsunterschied
über die Pfützenpixel einer Zone, 0 bis 255). Mit dem Stand vor T2a.1:

| Zeit | Öffnung 1 | Öffnung 2 | Ereignis |
|---|---|---|---|
| 8,10 s | 1,6 | 1,0 | Wellen früherer Einschläge aktiv |
| 8,15 s | 0,0 | 0,5 | Sprung nach unten, vermutlich läuft eine Welle aus (Lebensdauer 2 s) |
| 9,10 s / 9,15 s | −0,0 / 2,7 | 0,6 | Kontakt eines Tropfens, Sprung um 2,7 |
| 9,60 s / 9,65 s | 2,7 | 0,6 / 2,3 | Kontakt eines Tropfens, Sprung in Öffnung 2 um 1,7 |

Die Sprünge liegen genau am Kontakt und am Ende der Wellenlebensdauer und sind unabhängig von der sichtbaren Welle: Sie bleiben
stehen, auch wenn der sichtbare Ring längst abgeklungen ist. Die Reaktion nach dem Einsinken ist also nicht
die Welle, sondern ein zweiter, flächiger Effekt. Der Eindruck „beginnt kurz vor dem Auftreffen" ist damit nicht im Detail erklärt: Der Sprung liegt im ersten
gemessenen Bild nach dem Kontakt; vorangegangene Wellen halten eine Zone zudem bereits aufgehellt, und der Tropfen ist
selbst im Bild. Eine eigene Aufhellung vor dem Kontakt wurde nicht gefunden: In den Bildern 0,05 s vor dem Kontakt
unterscheiden sich Pfütze und Vergleichsbild nur im Tropfen selbst.

**Ausgangscommit [Messung].** Derselbe Lauf auf einem frischen Arbeitsbaum von `96f47e2` liefert in allen Zonen und Zeitpunkten
dieselben Werte (zwei Dezimalstellen). Der Fehler ist keine Folge von T2a, sondern bestand bereits dort. Die Zielwahl von T2a
verändert nur Ort und Zeit der Wellen.

**Ursache [Beleg, Messung].** Im Fragment-Shader der Pfütze mit Reaktionen (`slimePuddleTakingFragment` in
`WSSSlimePuddleRenderer.swift`) gilt die Regel „Ist irgendeine Welle über diesem Pixel von null verschieden, so ist die
Dicke mindestens die einer Kante": `thickness = max(value.w, smoothstep(−1, 6, −merged))` bei `bulge != 0`. Gedacht war das
für den Rand der Pfütze, wenn eine Welle die Kontur um einige Pixel hinausschiebt. Die Bedingung `bulge != 0` ist aber an jedem
Pixel erfüllt, auf den die Gauß-Glocke der Welle noch nicht auf null gefallen ist (etwa 280 px Umkreis, während der ganzen
Lebensdauer von 2 s). Im Inneren der Pfütze (mehr als 6 px tief) ergibt die Rampe 1. Wo die gespeicherte Dicke kleiner ist, also
um die Abflussöffnungen, wird sie dadurch auf 1 gehoben: Die Fläche wird dicker, damit heller und deckender, solange die
Welle lebt, und fällt am Ende der Lebensdauer schlagartig zurück. In den bisherigen Szenen ohne Abfluss ändert sich das
Bild durch die Korrektur nur um höchstens 2 Stufen, die Wirkung war dort also kaum sichtbar.

Andere Hypothesen wurden geprüft und sind nach den Messungen nicht die Ursache: Die Aufhellung bleibt nach der Korrektur
(die nur die Dicke ändert) in allen Zonen bei 0 ± 0,1, obwohl Glanz, Normalen, Delle, Ring, Tropfenübernahme und Brechung
unverändert sind; die Welle selbst (Normalenverschiebung) bleibt sichtbar.

**Korrektur.** Nur diese Dickenregel. Bei `bulge != 0` (ohne Berührung eines einsinkenden Tropfens) wird nicht mehr auf die
Randrampe angehoben, sondern nur um das addiert, was die Randrampe durch die Konturverschiebung gewonnen hat:
`value.w + max(0, Rampe(neue Kontur) − Rampe(ursprüngliche Kontur))`. Im Inneren und an unberührten Rändern bleibt die gespeicherte
Dicke erhalten; am hinausgeschobenen Rand bekommt die Kontur weiterhin ihre Dicke. Der Zweig für einsinkende Tropfen
(`merged < distance`) bleibt unverändert. Keine Änderung an Glanz, Wellenstärke, Material, Spritzern, Abfluss, Budgets oder
Szenenformat.

**Prüfungen [Messung].**

- Nach der Korrektur liegen die Zonenmittel (Öffnung 1, Öffnung 2, hinten, vorn) im ganzen Zeitraum bei 0 ± 0,3 (nur das
  Tropfenbild selbst); die Sprünge sind weg.
- Regressionstest `WSSSlimePuddleBrightnessTests` (A, B, C, fünf Zeitpunkte, beide Öffnungen, Schwelle 0,35 gegen
  vorher 0,5 bis 3,4): schlägt mit dem alten Shader fehl (viele Werte über der Schwelle), besteht mit dem neuen.
- Alle bisherigen Slime-Szenen mit Pfütze, 6 Zeiten je Szene (800 × 450), alter gegen neuer Shader: Szenen ohne Abfluss
  unterscheiden sich um höchstens 2 von 255 Stufen (kein Pixel über 8); Szenen mit Abfluss ohne Wellen und Szenen ohne
  Reaktionen sind unverändert. Die Szene `WSS-Slime-Target-Prototype-v1` ändert sich nur in Bildern mit aktiven Wellen
  (bis 39 von 255 Stufen an 1 bis 2 % der Pixel, ausschließlich um die Öffnungen); bei Zeit 2 s (noch keine Welle) ist sie
  bitgleich. A ist gegen `96f47e2` und gegen den Stand vor T2a.1 identisch verglichen.
- Die gespeicherte Referenz `S2-Ausgangsstand.json` (vier Bilder der Szene `WSS-Slime-Refraction-Puddles-v1`) musste nachgeführt werden, weil
  sich diese Bilder um höchstens 2 Stufen ändern. Alle übrigen Einträge bleiben unverändert. Der Test sagt nun, dass der Ausgangsstand
  bis auf diese beabsichtigte Korrektur gilt.

**Abgrenzung.** Die Korrektur gilt für jede Pfütze mit Wellen und gespeicherter Dicke unter 1, auch außerhalb des Prototyps; sie ist
eine Fehlerkorrektur am gemeinsamen Pfützen-Shader und ändert damit auch die bisherigen Szenen mit Abfluss und Aufprall
sichtbar zum Besseren. Offen bleibt: Die Beobachtung „vorne deutlicher als hinten" ließ sich als Unterschied der beiden
Öffnungen (Öffnung 2 liegt weiter vorn und ist größer) nur teilweise bestätigen (beide Öffnungen springen ähnlich stark);
eine eigene Tiefenabhängigkeit wurde nicht gefunden.

**Prüf-App.** `dist/T2a1/Wupsy.app` (ARM64, Release, ad-hoc signiert, Quellstand `96f47e2` mit allen Änderungen in
Arbeitsbaum, kein Commit); `dist/T2a/Wupsy.app` ist unverändert. Prüfung: Wie in Abschnitt 1 starten, die Hauptszene
je Variante etwa eine Minute beobachten und auf die Aufhellung um die beiden Abflussöffnungen achten.
