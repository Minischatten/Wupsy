# Maskenabfluss G2a – Prüfanleitung für die Vorschau

Stand: 2026-12-09. Zum Abschnitt „G2a“ des [G2-Dokuments](Maskenabfluss-Prototyp-G2.md). Die Vorschau ist ein
isoliertes Programm mit synthetischen Daten. Sie berührt weder die Mediathek noch Benutzerdateien noch
Einstellungen und ist nicht Teil des Produkts. Die G2-Vorschau unter `dist/G2/` bleibt unverändert; die
[Anleitung zu G2](Maskenabfluss-Pruefanleitung-G2.md) gilt für die Szenen, Varianten und Regler unverändert weiter.

## Starten

Die Vorschau liegt als ARM64-App unter `dist/G2a/DrainPreview.app`. Start im Terminal im Projektordner:

```bash
open dist/G2a/DrainPreview.app
```

Diese Anleitung öffnen (auch als Kopie neben der App):

```bash
open dist/G2a/PRUEFANLEITUNG.md
```

Beim ersten Start kann macOS wegen der Ad-hoc-Signatur nachfragen; dann im Finder mit Rechtsklick auf **Öffnen**
bestätigen. Sprache erzwingen: `dist/G2a/DrainPreview.app/Contents/MacOS/DrainPreview --lang en`. Neu bauen (nur
falls nötig, unter einer Minute; überschreibt nur `dist/G2a`):

```bash
bash scripts/build-drain-preview.sh
```

## Was neu ist: Datenformat

Neu gegenüber G2 ist die Gruppe **Datenformat**. Sie schaltet direkt um, auf derselben Szene mit denselben Reglern:

| Eintrag | Bedeutung |
|---|---|
| **G2 Original (8 B, Absenkung im Shader)** | Das G2-Aussehen unverändert: Strömungstextur mit 8 Byte je Texel, die Absenkung wird im Shader zugerechnet. Voreinstellung. |
| **8 B, Absenkung eingebacken** | Gleiche Strömungstextur, aber die Absenkung steckt in der Haupttextur. Zeigt, was das Einbacken allein ändert (erwartet: nichts Sichtbares). |
| **4 B (Phase + Tempo), eingebacken** | Strömungstextur mit 4 Byte: Phase und Tempo (beim Poisson-Feld: Phase und Potenzial); die Richtung wird im Shader aus der Phase abgeleitet. |
| **2 B (nur Phase), eingebacken** | Strömungstextur mit 2 Byte: nur die Phase; Richtung abgeleitet, Tempo fest 1. |

Bei den eingebackenen Formaten braucht **Variante A (statische Absenkung) keine Strömungstextur**; die Zeile unten
links zeigt dann 0,0 MB für die zweite Textur. Der Regler **Absenkungsstärke** backt neu (einige Millisekunden). Die
dritte Textur („Öffnungsabstand“) gibt es nur im Prototyp, in Szenen mit schlichtem Hintergrund, um die Öffnung dort
zu zeichnen; im Produkt entfiele sie, und die Bodenszene kommt ohne sie aus.

Die Zeile unten links zeigt, was die letzte Änderung berechnen musste: `Basis ✓/·`, `Fluss ✓/·` (✓ = aus dem Zwischenspeicher
übernommen, · = neu berechnet), die Zeiten je Stufe, das Gitter und die Texturgrößen (Haupt + Strömung + Öffnungsabstand).

## Was zu prüfen ist

Für jede der Vergleichsszenen jeweils **Variante B und C**, **beide Felder** und das Datenformat wechseln; dabei auf
Unterschiede zu „G2 Original“ achten (Pause drücken hilft für den genauen Blick):

1. **Szene 1 (rund)** und **2 (länglich, Schlitz):** Sind Fronten und Richtung wie im Original?
2. **Szene 4 (zwei nahe Abflüsse)** und **13 (Bodenszene, zwei Roste):** Trennlinie zwischen den Trichtern, Verhalten
   unter den Stäben.
3. **Szene 8 (schmale Verbindung):** Die rechte Kugel hinter dem Hals. Im Original ist sie ruhig (das Tempo ist dort
   klein). Beim Poisson-Feld im Format **2 B** wird sie unruhig (kein Tempo, Richtung aus der Phase) – das ist
   erwartet und der Grund, warum das Poisson-Feld 4 B braucht. Das geodätische Feld sieht in 2 B aus wie das Original.
4. **Szene 11 (unregelmäßig):** Feine Strukturen an der Öffnung.
5. **Anzeige „Richtungen“** im Format 2 B und 4 B: Streifen oder Sprünge in den Farben wären Bandbildung.
6. **Absenkungsstärke** langsam ziehen: Ruckelt oder flimmert die Absenkung? (Jede Reglerstellung backt neu; schnelle
   Änderungen werden zusammengefasst.)
7. **Feld und Glättung wechseln** und die Zeile unten links beobachten: Bei Glättung bleibt die Lösung (Poisson-Potenzial
   oder Abstand) im Zwischenspeicher; beim Wechsel des Felds hin und zurück kommt das zweite Mal alles aus dem Speicher.
8. **Bewegung:** Läuft B/C in allen Formaten gleich ruhig? Pulsiert der Zyklus (90 px) bei C?

Dauerprüfung der Ressourcen (Fenster sichtbar, etwa eine Minute): Der Prototyp kann Szene, Feld, Format, Variante,
Maske und Absenkung im Wechsel schalten und danach Texturen und Grafikregionen ausgeben:

```bash
dist/G2a/DrainPreview.app/Contents/MacOS/DrainPreview --churn 30 --churn-hold 8
```

## Nachprüfen der Messungen

Alle Werte stehen im [G2-Dokument](Maskenabfluss-Prototyp-G2.md), Abschnitt „G2a“. Betriebsarten ohne Fenster
(Ausgabe im Terminal):

```bash
dist/G2a/DrainPreview.app/Contents/MacOS/DrainPreview --check
dist/G2a/DrainPreview.app/Contents/MacOS/DrainPreview --measure-stages --scenes 1,8,12,0
dist/G2a/DrainPreview.app/Contents/MacOS/DrainPreview --measure-reuse --scenes 1,8,12
dist/G2a/DrainPreview.app/Contents/MacOS/DrainPreview --compare-solver
dist/G2a/DrainPreview.app/Contents/MacOS/DrainPreview --compact-accuracy --scenes 1,8,13,12
```

Bildvergleich der Formate (Standbilder und Pixelabweichung):

```bash
A=dist/G2a/DrainPreview.app/Contents/MacOS/DrainPreview
$A --stills /tmp/g2a-original --scenes 1,8,13 --variants BC --field poisson --size 640x400 --layout original
$A --stills /tmp/g2a-dual4 --scenes 1,8,13 --variants BC --field poisson --size 640x400 --layout dual4
$A --diff-dirs /tmp/g2a-dual4 --against /tmp/g2a-original
```

Die GPU-Kurzläufe (Fenster sichtbar, etwa sechs Minuten) macht `bash scripts/drain-preview/measure-g2a.sh <Ordner>`.
