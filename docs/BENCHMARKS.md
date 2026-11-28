# Kurzbenchmarks für Slime

`scripts/benchmark-slime.py` misst den nativen Slime-Effekt auf dem Desktop mit
dem vorhandenen `--benchmark`-Modus der Release-App und den synthetischen Szenen
aus `scripts/generate-wss-slime-performance-fixtures.py`. Es braucht nur Python
(ab 3.9) und die gebaute App, keine privaten Daten. Die App nutzt dabei eigene
Benchmark-Einstellungen und eine leere Benchmark-Bibliothek.

Die Regeln dazu stehen in
[PROJECT.md](../PROJECT.md#performance-measurement-rules).

## Vorbereitung

Alle Befehle im Hauptordner des Repositorys ausführen. Einmal je Stand die App
bauen (nicht in der geschätzten Messdauer enthalten):

```bash
DIST_DIR=$PWD/dist/benchmark bash scripts/build-app.sh
```

Andere Wupsy-Instanzen beenden, den Mac entsperrt und möglichst unbenutzt
lassen, der Schreibtisch soll sichtbar sein. Das Skript bricht bei gesperrtem
Bildschirm oder laufender Wupsy-App ab und hält das Display nur während der
Messung wach. Während der Messung erscheint die Test-App für jede Einzelmessung.

## Profile

| Profil | Umfang | Geschätzte Dauer |
|---|---|---:|
| `quick` | 6 Szenen, 1 × 10 s: statisch, Bezugsszene, je eine Punktquelle, komplex, größte Last | 2,3 min |
| `compare` | 11 Szenen, 3 × 10 s: zusätzlich mehrere Tropfen, Variation, große Region, Grenzszenen | 12,7 min |
| `full` | alle 25 Szenen, 2 × 18 s | 25,8 min |

Die Schätzung wird vor dem Start angezeigt. Sie rechnet je Einzelmessung mit der
Messdauer plus 13 s für Start, Aufwärmen, Pausenprüfung und Beenden.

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
ausdrücklicher vorheriger Zustimmung der Projektleitung verwenden. Das gilt auch
für die Wiederholung der Desktop-Reihe aus Phase 3.4
(`--profile full --runs 3 --seconds 30`, etwa 54 min).

## Unabhängigkeit, Unterbrechung, Fortsetzen

- Mit `--detach` läuft die Messung als eigener lokaler Prozess weiter, auch wenn
  das Terminal oder eine KI-Unterhaltung endet. Ohne `--detach` läuft sie im
  Vordergrund und endet mit `Ctrl-C`.
- Ergebnisse liegen je Lauf unter `dist/benchmarks/slime/<Zeit>-<Profil>/`
  (nicht versioniert): `run.json`, `scenes/`, `results/`, `summary.md`,
  bei `--detach` `run.log`. Jeder Befehl nennt den Ordner.
- Jede Einzelmessung wird sofort nach ihrem Abschluss gespeichert. Nach Abbruch,
  `kill`, gesperrtem Bildschirm oder Neustart setzt `--resume` bei der ersten
  fehlenden Messung fort. Nur die angefangene Einzelmessung wird wiederholt.
- Unbrauchbare Messungen (Fehler, Zeitüberschreitung, unterbrochene Wiedergabe,
  keine bestätigte Präsentation) werden als `.invalid` abgelegt und beim
  Fortsetzen wiederholt.
- Fortsetzen wird abgelehnt, wenn sich App, macOS, Chip oder Szenen geändert
  haben. Dann eine neue Reihe starten.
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

Abgenommen am 28.11.2026 mit diesem Umfang: Syntax, Argumentprüfung,
Dauerschätzung und ein kurzer Funktionsnachweis mit vier Einzelmessungen
einschließlich Unterbrechung und Fortsetzen. Die Dauern der Profile sind
Schätzungen, kein Profil lief bisher vollständig. Die Vergleichsfunktion wurde
nur mit derselben Messreihe gegen sich selbst geprüft.

## Grenzen

Gemessen wird nur der Desktop (Balanced, 30 FPS): Präsentationen, Prozess-CPU,
CPU-Kodierung, GPU-Zeit, Footprint, Metal-Speicher und Einreichungen in der
Pause. Editor-Vorschau, Offscreen-Vergleich, Draw- und Flächenanalyse und
Langzeitverhalten sind nicht enthalten. Diese Teile der
[Referenzmessung](SLIME-PERFORMANCE.md) brauchten einen temporären Testprozess,
der bewusst nicht Teil des Repositorys ist.
