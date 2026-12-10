# Fester Seed des Nebeleffekts (Auftrag K1a)

Reine Analyse, Stand 2026-12-10. Am Nebelmodell, Renderer und Szenenformat wurde nichts
geändert. Der Empfehlung wurde gefolgt: Die Erweiterung wird derzeit nicht umgesetzt und
nur bei konkretem Bedarf erneut untersucht.

## Empfehlung

**Vorerst keine einstellbare Nebel-Seed-Eingabe.** Ein anderer Seed verteilt die dichten
und dünnen Stellen anders, der Charakter des Nebels bleibt gleich. Bei den
Standardwerten ist das nur im direkten Vergleich zu erkennen. Dafür wäre ein neuer
Szenenschlüssel nötig, den ältere Wupsy-Versionen ablehnen.

Sinnvoll wird die Erweiterung, wenn ein konkreter Bedarf auftritt: mehrere
Nebelebenen mit gleichen Werten, die sich nicht decken sollen, oder ein Standbild, in
dem die Lage der Schwaden passen muss. Beides lässt sich heute teilweise anders
erreichen (andere Strukturgröße oder Drift je Ebene, gemalte Maske).

## Verwendung

- `WSSFogRenderer` erzeugt beim Anlegen genau eine Rauschtextur mit
  `WSSCloudsNoise.pixels(seed: 0x464F4721)`: ein 8×8-Raster aus Zufallswerten, weich
  auf 128×128 Pixel interpoliert, 16 KiB. Es ist dasselbe Verfahren wie bei den Wolken.
- Alle Nebelebenen einer Szene teilen diese Textur.
- Der Shader liest sie zweimal: eine breite Schicht in der Strukturgröße und eine feine
  Schicht bei 57 % davon, jeweils gedreht und mit eigener Drift.

## Was der Seed sichtbar beeinflusst

Nur die Lage und Form der dichteren und dünneren Bereiche. Dichte, Weichheit, Farbe,
Höhenverlauf, Strukturgröße, Drift und Maske hängen nicht vom Seed ab. Bei bewegtem
Nebel wandert das Muster ohnehin durch das Bild, sodass der Unterschied vor allem im
ersten Eindruck und im Standbild besteht.

## Praktischer Unterschied

Die Shader-Rechnung wurde für 1920×1080 auf der CPU nachgebildet und der heutige Seed
mit drei anderen verglichen, als weißer Nebel auf dunklem Grund (kein Bildschirmfoto
der App). Abweichung der Helligkeit in Stufen von 0 bis 255:

| Einstellung | im Mittel | maximal | Eindruck |
| --- | --- | --- | --- |
| Standard (Dichte 0,23, Weichheit 0,9, Strukturgröße 2200) | rund 9 | rund 32 | andere Verteilung, gleicher Gesamteindruck |
| kontrastreich (Dichte 0,7, Weichheit 0,2, Strukturgröße 700) | rund 37 | rund 127 | deutlich andere Flecken, gleicher Charakter |

## Änderung während der Bearbeitung

Technisch gut möglich. Nötig wären:

1. **Modell:** `seed: UInt32?` in `WSSFogConfiguration`.
2. **Szenenformat:** neuer optionaler Schlüssel `seed` im Nebelobjekt. Der Decoder
   weist heute unbekannte Schlüssel zurück, ältere Versionen könnten eine Szene mit
   diesem Schlüssel also nicht öffnen.
3. **Renderer:** statt einer festen Textur eine je verschiedenem Seed der Szene, wie bei
   den Wolken (`WSSCloudsResources`).
4. **Vorschau:** Die schnellen Wege `updatingFogDrift` und `updatingTransforms`
   übernehmen die vorhandenen Ressourcen; bei geändertem Seed müssten sie die Textur
   neu anlegen lassen.
5. **Editor:** `WSSSeedField` im Nebel-Inspektor, wie bei den anderen Effekten.

## Bestehende Wallpaper

Fehlt der Schlüssel, gilt `0x464F4721`. Geschrieben würde er nur, wenn jemand den Wert
ändert. So bleiben vorhandene Szenen im Bild und als Datei unverändert. Neue
Nebelebenen sollten aus demselben Grund keinen Zufalls-Seed automatisch bekommen,
sondern erst beim Würfeln.

## Ressourcen

Je zusätzlichem Seed 16 KiB Grafikspeicher und einmal die Berechnung der Textur
(rund 2 ms im Debug-Build auf dem Entwicklungsrechner). Im laufenden Betrieb keine Mehrarbeit:
gleiche Shader, gleiche Zahl an Texturzugriffen.
