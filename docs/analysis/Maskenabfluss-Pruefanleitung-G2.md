# Maskenabfluss G2 – Prüfanleitung für die Vorschau

Stand: 2026-12-08. Zum Prototyp [G2](Maskenabfluss-Prototyp-G2.md). Die Vorschau ist ein
isoliertes Programm mit synthetischen Daten. Sie berührt weder die Mediathek noch Benutzerdateien noch
Einstellungen und ist nicht Teil des Produkts.

## Starten

Die Vorschau liegt als ARM64-App unter `dist/G2/DrainPreview.app` (selbst gebaut, siehe unten). Start im
Terminal im Projektordner:

```bash
open dist/G2/DrainPreview.app
```

Beim ersten Start kann macOS wegen der Ad-hoc-Signatur nachfragen; dann im Finder mit Rechtsklick auf
**Öffnen** bestätigen. Die Oberfläche folgt der Systemsprache (Deutsch oder Englisch). Erzwingen:
`dist/G2/DrainPreview.app/Contents/MacOS/DrainPreview --lang en`.

Neu bauen (nur falls nötig, dauert unter einer Minute):

```bash
bash scripts/build-drain-preview.sh
```

## Bedienung

Links die Regler, rechts die Szene. Unten links steht eine Zeile mit Vorbereitungszeit, Gittergröße, Zahl der
wirksamen Öffnungen und Texturgrößen.

| Element | Wirkung |
|---|---|
| **Variante** A bis D | A statische Absenkung (Loch, Senke, Normalen; kein Randwulst; keine Bewegung). B konvergierende Wellen aus dem Abstandsfeld. C Wellen plus bewegte Oberflächenstruktur. D Flow-Map (nur bewegte Struktur, in Fließrichtung gestreckt). |
| **Testszene** | 12 Szenen und die Bodenszene mit zwei Gitterrosten. Unter der Auswahl steht, was die Szene zeigen soll. |
| **Feld** | Geodätisches Abstandsfeld oder Poisson-Potenzial. Wechselt die gesamte Berechnung (neue Vorbereitung). |
| **Glättung der Mittelachsen** | Glättung des Abstandsfelds in Texeln (0 bis 12). Mildert die Knicke zwischen zwei Öffnungen. |
| **Anzeige** | Material (Normalansicht), Abstandsfeld (Farbverlauf mit Höhenlinien alle 25 px) oder Richtungen (Farbton = Fließrichtung, Helligkeit = Geschwindigkeit; grau = keine Strömung). |
| **Lichtbrechung** | Ein oder aus (Hintergrund wird durch den Schleim gebrochen, wie im Produkt). |
| **Abfluss wirksam** | Aus = Referenz ohne Abfluss (dieselbe Pfütze, gleiche Darstellung, keine Öffnung). |
| **Obere Gitterebene** und **Deckkraft** | Nur in der Bodenszene. Zeichnet die Roststäbe über den Schleim; der Schleim fließt dann sichtbar darunter in die Schlitze. |
| **Pause** / **Fortsetzen**, **Zurücksetzen** | Hält die Bewegung an oder setzt Zeit und Regler zurück. Ohne Bewegung (Variante A, Pause, Feldansichten) wird nur bei Änderungen gezeichnet. |
| **Geschwindigkeit (px/s)** | Wandergeschwindigkeit der Wellen und der Struktur in Szenenpixeln pro Sekunde. |
| **Absenkungsstärke (%)** | Tiefe der Senke zur Öffnung und Verdünnung des Materials dort. |
| **Strukturstärke (%)** | Höhe der Wellen und der bewegten Struktur. |
| **Standbild als PNG** | Speichert die aktuelle Ansicht (1600 × 1000). |

Hinweis zur Absenkung: Im Prototyp wird sie zur Laufzeit aus dem Abstandsfeld zugerechnet, damit der Regler wirkt.
Im Produkt würde Stufe 1 fest in die Normalen gebacken (ohne Laufzeitkosten, ohne Regler); die Darstellung
wäre bei gleichem Wert dieselbe.

## Was zu prüfen ist

Für jede Szene mit jeder Variante, mit und ohne Lichtbrechung:

1. **Szenen 1 bis 3 und 11 (rund, Schlitz, Gitter, unregelmäßig):** Laufen die Fronten formtreu zur
   Öffnung? Beim Schlitz parallele Bänder, nicht kreisförmig um einen Mittelpunkt.
2. **Szene 4 (zwei nahe Abflüsse):** Trennlinie zwischen den Trichtern. Stört die Knickstelle? Mit dem Regler
   Glättung und mit dem Poisson-Feld vergleichen.
3. **Szene 5 (am Rand):** Kerbe in der Kontur, Schleim fließt hinein, nichts läuft außerhalb.
4. **Szene 6 (ohne Kontakt):** Die Öffnung rechts oben außerhalb des Schleims bleibt ohne jede Wirkung und ohne
   Darstellung; nur die Öffnung links wirkt.
5. **Szene 7 (zwei Flächen):** Die rechte Fläche ohne Öffnung bleibt ruhig (Anzeige „Richtungen“: grau).
6. **Szene 8 (Engstelle):** Fließt die rechte Kugel durch den schmalen Hals nach links, ohne durch die Wand?
   Anzeige „Abstandsfeld“ zeigt, wie die Höhenlinien um die Engstelle laufen.
7. **Szene 9 (sehr kleine Öffnungen, Radius 4, 2 und 1 px):** Wie sichtbar sind sie? Die kleinste wird auf einen
   Mindestradius angehoben.
8. **Szene 10 (sehr große Öffnung):** Reicht der Rest, um als Fluss zu lesen?
9. **Szene 12 (3000 px):** Gitterschlitze bei grobem Feld (etwa 3 px je Texel); Feinstruktur wirkt in der
   verkleinerten Darstellung dichter als in 1:1.
10. **Bodenszene:** Obere Gitterebene ein und aus, Deckkraft ändern. Liest sich der Schleim, der unter den
    Stäben in die Schlitze fließt, als Abfluss?
11. **Zentrale Frage:** Wirkt die Bewegung (B bis D) wie fließender Schleim oder wie wandernde Wellen? Welche
    Variante überzeugt, welche stört (Wiederholung, Knicke, Flimmern der Lichtbrechung)?

Stellen, die zu beachten sind: Variante C und D wiederholen ihre Struktur in einem Zyklus von 90 px
Wanderstrecke (zwei überblendete Phasen); ein sichtbares Pulsieren dieses Zyklus wäre ein Befund.

## Nachprüfen der Messungen

Alle Werte stehen im [G2-Dokument](Maskenabfluss-Prototyp-G2.md). Die Vorschau enthält dafür Betriebsarten ohne
Fenster (Ausgabe im Terminal):

```bash
dist/G2/DrainPreview.app/Contents/MacOS/DrainPreview --check
dist/G2/DrainPreview.app/Contents/MacOS/DrainPreview --measure-prep
dist/G2/DrainPreview.app/Contents/MacOS/DrainPreview --measure-opening
```

Die GPU-Kurzläufe (Fenster sichtbar, etwa vier Minuten) macht `bash scripts/drain-preview/measure.sh <Ordner>`.
Standbilder: `DrainPreview --stills <Ordner> --scenes 1,8 --variants BC --views material,distance`.
