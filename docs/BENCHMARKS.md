# Kurzbenchmarks für Slime

`scripts/benchmark-slime.py` misst den nativen Slime-Effekt auf dem Desktop mit
dem vorhandenen `--benchmark`-Modus der Release-App und den synthetischen Szenen
aus `scripts/generate-wss-slime-performance-fixtures.py` (A bis F: Referenz und
Phase 3.4, G: Fläche, Puddles, Spritzer, Tropfquellen, Kombination, hohe Last).
Es braucht Python (ab 3.9), die gebaute App und für die Zusatzblöcke die
Swift-Werkzeuge, keine privaten Daten. Die App nutzt dabei eigene
Benchmark-Einstellungen und eine leere Benchmark-Bibliothek.

Die Regeln dazu stehen in
[PROJECT.md](../PROJECT.md#performance-measurement-rules).

## Vorbereitung

Alle Befehle im Hauptordner des Repositorys ausführen. Einmal je Stand die App
bauen (nicht in der geschätzten Messdauer enthalten):

```bash
DIST_DIR=$PWD/dist/benchmark bash scripts/build-app.sh
```

Andere Wupsy-Instanzen beenden, den Mac entsperrt und unbenutzt lassen, der
Schreibtisch muss sichtbar sein. Das Skript bricht bei gesperrtem Bildschirm
oder laufender Wupsy-App ab und hält das Display nur während der Messung wach.
Während der Messung erscheinen die Test-App und die Fenster der Zusatzblöcke.
`--ignore-running` ist nur für Funktionsprüfungen gedacht: Eine zweite Wupsy
verdeckt das Fenster der Messung, dann fehlen die bestätigten Präsentationen.

## Profile

| Profil | Zweck | Umfang | Geschätzte Dauer |
|---|---|---|---:|
| `quick` | Funktions- und Messkontrolle | 6 Szenen, 1 × 10 s, Block `analysis` | 2,8 min |
| `compare` | gezielte Vergleiche | 12 Szenen, 3 × 10 s, Block `analysis` | 14,3 min |
| `full` | abschließende Slime-Messung | 17 Szenen, 2 × 20 s, alle Blöcke | 25,4 min |

Die Schätzung wird vor dem Start angezeigt. Sie rechnet je Einzelmessung mit der
Messdauer plus 13 s für Start, Aufwärmen, Pausenprüfung und Beenden und je Block
mit einem festen Wert. Der Bau von App und Messprogramm zählt nicht mit.

```bash
python3 scripts/benchmark-slime.py --profile quick --detach
```

```bash
python3 scripts/benchmark-slime.py --profile compare --detach
```

```bash
python3 scripts/benchmark-slime.py --profile full --detach
```

Nur die Dauer anzeigen:

```bash
python3 scripts/benchmark-slime.py --profile compare --estimate
```

Einzelne Szenen gezielt messen (Namen: eine unbekannte Angabe listet alle auf):

```bash
python3 scripts/benchmark-slime.py --scenes A0b-offscreen-source,E1-complex --runs 3 --seconds 10 --detach
```

**Länger als 30 Minuten** verweigert das Skript. `--allow-long` nur nach
ausdrücklicher vorheriger Zustimmung des Projektverantwortlichen verwenden. Das gilt auch
für eine Wiederholung der Desktop-Reihe aus Phase 3.4 (alle 25 damaligen Szenen,
3 × 30 s, etwa 54 min).

## Zusatzblöcke

Was der `--benchmark`-Modus nicht erfasst, misst
`scripts/slime-benchmark-harness.swift`. Das Skript kopiert `Package.swift` und
`Sources/` nach `dist/benchmarks/slime-harness/`, legt die Datei dort als
einzigen Test ab und baut diese Kopie als Release mit `-enable-testing`. Das
Repository und seine Testsuite bleiben unverändert.

| Block | Misst |
|---|---|
| `analysis` | berechnete Last je Frame aus den Produktfunktionen: Draw Calls, Formen, Segmente, Tropfenereignisse, Wellen, Spritzer, reservierte Kapazitäten; dazu die gestoppte CPU-Zeit der Puddle-Interaktion. Ohne Zeichnen |
| `prep` | einmalige Vorbereitung gemalter Puddle-Formen (560 × 200 bis 2048 × 2048): Dauer, Wiederverwendung, PNG, ein Pinselstrich, Footprint davor, Spitze, danach, Texturgröße |
| `editor` | isolierte Vorschaufläche des Editors (640 × 360) mit der kombinierten Szene: laufend 20 s, Pause 5 s, fortgesetzt 5 s. Nicht der ganze Editorprozess |
| `stability` | Desktop-Renderer im Messprogramm mit der kombinierten Szene: 3 min laufend in 10-s-Fenstern, dann drei Pausen (20, 8, 8 s) mit Fortsetzen |

`--blocks analysis,prep` oder `--blocks none` wählt sie gezielt. Mit `--scenes`
laufen ohne `--blocks` keine Blöcke.

## Unabhängigkeit, Unterbrechung, Fortsetzen

- Mit `--detach` läuft die Messung als eigener lokaler Prozess weiter, auch wenn
  das Terminal oder eine KI-Unterhaltung endet. Ohne `--detach` läuft sie im
  Vordergrund und endet mit `Ctrl-C`.
- Ergebnisse liegen je Lauf unter `dist/benchmarks/slime/<Zeit>-<Profil>/`
  (nicht versioniert): `run.json`, `scenes/`, `results/`, `summary.md`,
  `durations.txt`, je Block ein Protokoll, bei `--detach` `run.log`. Jeder
  Befehl nennt den Ordner. `--out` legt einen anderen Ordner fest.
- Jede Einzelmessung und jeder Block wird sofort nach Abschluss gespeichert.
  Nach Abbruch, `kill`, gesperrtem Bildschirm oder Neustart setzt `--resume` bei
  der ersten fehlenden Messung fort. Nur die angefangene Einzelmessung oder der
  angefangene Block wird wiederholt.
- Unbrauchbare Messungen (Fehler, Zeitüberschreitung, unterbrochene Wiedergabe,
  keine bestätigte Präsentation) werden als `.invalid` abgelegt und beim
  Fortsetzen wiederholt.
- Ohne bestätigte Präsentation nennt das Skript GPU-Abschlüsse, kodierte Frames
  und Bestätigungen. Den Fensterzustand erfasst der App-Bericht nicht, er gilt
  als unbekannt; fehlende Bestätigungen allein belegen keine Verdeckung
  ([Metal-Präsentation](METAL-PRESENTATION.md)).
- Die Blöcke `editor` und `stability` brauchen in jedem animierten Abschnitt
  (laufend, nach dem Fortsetzen) bestätigte Präsentationen; GPU-Abschlüsse zählen
  nicht als Ersatz. Pausierte Abschnitte brauchen keine, dürfen aber nichts
  einreichen. Ein fehlender Abschnitt oder ein fehlgeschlagener Test macht den
  Block ebenfalls ungültig. `analysis`, `prep` und die statische Szene verlangen
  keine Präsentation. Die Zielbildrate wird getrennt bewertet.
- Rohdaten ungültiger Versuche bleiben erhalten: `<Name>.invalid` (Bericht),
  `<Name>.invalid-rows` (bereits fertige Abschnitte eines abgebrochenen
  `stability`-Laufs) und `<Name>.invalid.txt` (Ursache), bei weiteren Versuchen
  mit `-2`, `-3`. `summary.md` listet sie getrennt von den Tabellen. Ein
  abgebrochener `editor`-Block hinterlässt keine Rohdaten, er schreibt erst am
  Ende.
- Fortsetzen wiederholt nur fehlende Messungen und Blöcke. Ein ungültiger Block
  wird ganz wiederholt, auch seine gültigen Abschnitte. Früher abgeschlossene
  Ergebnisse werden nicht neu bewertet.
- Hat ein Abschnitt Einreichungen ohne Bestätigung, steht in
  `windowStateWithoutPresentation` der Fensterzustand. Er wird erst nach dem
  Messintervall gelesen und belegt nicht den Zustand während des Intervalls.
- Fortsetzen wird abgelehnt, wenn sich App, macOS, Chip, Display oder Szenen
  geändert haben, bei offenen Blöcken auch bei geänderten Quellen oder geändertem
  Messprogramm. Dann eine neue Reihe starten.
- Ohne `--allow-long` beginnt ein Aufruf nach 30 Minuten keine weitere Messung.

```bash
python3 scripts/benchmark-slime.py --status dist/benchmarks/slime/<Ordner>
```

```bash
python3 scripts/benchmark-slime.py --resume dist/benchmarks/slime/<Ordner> --detach
```

## Auswerten und Vergleichen

`summary.md` entsteht nach jedem Aufruf, auch nach einem Abbruch. Für einen
Vorher-Nachher-Vergleich zwei Reihen mit **demselben Profil auf demselben Mac**
messen:

```bash
python3 scripts/benchmark-slime.py --summary dist/benchmarks/slime/<neu> --compare dist/benchmarks/slime/<alt>
```

Szenen mit geändertem Inhalt werden vom Vergleich ausgenommen. Kurze Läufe
streuen stärker als die Referenzmessung: Schon dort waren Unterschiede unter etwa
0,3 Prozentpunkten CPU, 0,02 ms Kodierung und 0,01 ms GPU nicht belastbar
(3 × 30 s). Ein auffälliger Unterschied sollte vor jeder Schlussfolgerung gezielt
mit `--scenes` wiederholt werden.

## Stand der Prüfung

Das Grundverfahren wurde am 28.11.2026 abgenommen, die Erweiterung für Phase
4.6 (Szenen G, Blöcke, neue Profile) am 30.11.2026. Das Profil `full` lief dabei
einmal vollständig in 22,8 min, Ergebnisse in
[SLIME-PERFORMANCE.md](SLIME-PERFORMANCE.md#abschlussmessung-phase-46). `quick`
und `compare` liefen noch nicht vollständig, ihre Dauern sind Schätzungen.

## Grenzen

Desktop-Messungen laufen mit Balanced und 30 FPS. GPU-Zeit je Frame ist nicht
die Auslastung der GPU. Draw Calls und Formen sind aus den Produktfunktionen
berechnet, nicht in der GPU gezählt. Nicht erfasst werden WindowServer, Energie,
der vollständige Editorprozess, Langzeitverhalten über wenige Minuten hinaus und
Speicherlecks. Offscreen- und Flächenvergleiche der
[Referenzmessung](SLIME-PERFORMANCE.md) aus Phase 3.4 sind nicht Teil davon.
