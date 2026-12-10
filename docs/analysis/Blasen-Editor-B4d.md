# Blasen: Regionsrahmen und Maskenradierer (B4d)

Stand 2026-12-10, nicht committet.

## Regionsrahmen

Verträge: [BUBBLES.md](../effects/BUBBLES.md). Verwendet werden die vorhandenen Mechanismen der
anderen Rahmen: `canvasTransform` als Rechteck für die Bearbeitung (wie bei Sternenhimmel und
Musiknoten), `WSSCanvasInteractionGeometry` für Anfasser und Treffer, `WSSCanvasGesture` für
Verschieben und Skalieren, `WSSCanvasTransformTransaction` für einen Undo-Schritt und Escape,
`WSSCanvasOutline` für die Darstellung (gestrichelt wie das Entstehungsrechteck von Slime). Neu
ist nur die Umrechnung Bereich ↔ Rechteck (`regionTransform`, `applyingRegion`) und das Ein- und
Ausblenden beim Wechsel der Quelle. Keine eigene Rahmenimplementierung, keine Rotation.

Der Rahmen ist eine Ansicht über der Editor-Arbeitsfläche. Renderer, Desktop und Szenenformat
kennen ihn nicht.

## Radierer: Befund vorher

Ursache in `WSSMaskStrokeTransaction.stamp`: Radieren rechnete `alt × (1 − Deckkraft × Abdeckung)`.
Das war so dokumentiert („relative Löschstärke“), nicht zufällig.

Gemessen auf Wert 255, Pinselmitte, drei Striche nacheinander:

| Deckkraft | Radieren vorher | Radieren jetzt |
|---|---|---|
| 100 % | 0, 0, 0 | 0, 0, 0 |
| 50 % | 128, 64, 32 | 0, 0, 0 |
| 5 % | 242, 230, 219 | 0, 0, 0 |
| 0 % | 255 (wirkungslos) | 0, 0, 0 |

Jetzt gilt `alt × (1 − Abdeckung)`. Im weichen Rand (Abdeckung unter 1) bleibt ein Anteil stehen,
wiederholtes Radieren verringert ihn weiter (halbe Abdeckung: 128, 64, 32).

## Betroffene Maskenziele

Alle skalaren Masken nutzen dieselbe Funktion:

| Ziel | Vorher | Jetzt |
|---|---|---|
| Wellen, Wolken, Regen, Nebel, Blasenquelle | nach Deckkraft | vollständig |
| Slime-Pfütze und Abfluss | schon vollständig (harter Pinsel, Deckkraft fest 100 %) | unverändert |

Abweichend ist nur die Richtungsmalerei der Wasserströmung. Sie ist keine Skalarmaske und nutzt
eigenen Code ohne Deckkraft: Ihr Löschen setzt Region und Vektoren bereits vollständig auf 0;
„Neutralisieren“ (und die Wahltaste ohne Region) wirkt nach den Regeln des Richtungspinsels. Nicht
geändert.

## Normales Übermalen (unverändert)

Malen rechnet `alt + (Deckkraft − alt) × Abdeckung`: Der Wert wird in der Pinselmitte **ersetzt**,
nicht addiert. 100 % mit 50 % übermalt ergibt 50 % (255 → 128), wiederholt bleibt es 128; das
gewünschte Verhalten ist also vorhanden. Innerhalb eines Strichs summiert sich nichts. Nur im
weichen Rand nähern mehrere Striche den Wert schrittweise dem Ziel an (von 255: 191, 159, 143,
135, 131). Eine Entscheidung zur Maltechnik ist nicht erforderlich.

## Automatisch geprüft

- `WSSBubblesRegionTests`: Rahmen nur bei Quelle Bereich und gewählter Ebene; Verschieben, Kante,
  zwei Ecken mit echten Mausereignissen auf der Arbeitsfläche bei 1920 × 1080 und 900 × 1600 mit
  Zoom 25 %, 50 %, 150 %; ein Undo-Schritt je Geste, Redo; Zahlen ↔ Rahmen; Grenzen; Escape;
  Speichern und Öffnen; Texte in beiden Sprachen.
- `WSSMaskEraserTests`: alle sieben Maskenziele bei Deckkraft 100 %, 50 %, 1 %, 0 %: Mitte wird 0,
  außerhalb unverändert, Deckkraft bleibt eingestellt, Undo/Redo, anschließendes Malen wie bisher.
- `WSSMaskStrokeTests`: Kern und weicher Rand, wiederholtes Radieren; die vorhandenen Tests zum
  Malen sind unverändert.

Gespeicherte Masken werden beim Öffnen nicht umgerechnet; geändert wurde nur der Pinselstrich.

Gezielter Lauf einschließlich der anderen Rahmen (Slime, Pfütze, Sternenhimmel, Gewitter,
Musiknoten, Arbeitsfläche) und Masken: 738 Tests, 3 übersprungen, 4 Fehlschläge in den zwei
bekannten Tests von `WSSEditorInvalidInputTests`. `scripts/format.sh --check` ohne Befund.

## Bekannte Einschränkungen

- Wie bei den anderen Rahmen schließen Esc oder ein Klick daneben den Rahmen; ein Klick auf die
  Ebene zeigt ihn wieder.
- Ein Bereich außerhalb der Leinwand hat auch seinen Rahmen außerhalb; gegebenenfalls
  herauszoomen oder die Zahlen verwenden. Der Standardbereich passt zu großen Leinwänden.
- Die Wahltaste gilt wie bisher für den ganzen Strich, den sie beginnt.

## Nur von Hand prüfbar

Aussehen des Rahmens, Mauszeiger, Gefühl beim Ziehen und Radieren, Desktopdarstellung ohne Rahmen.
