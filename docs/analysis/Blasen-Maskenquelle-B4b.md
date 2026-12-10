# Blasen: Machbarkeit einer Maskenquelle (B4b)

Stand 2026-12-10. Reine Analyse am Quelltext, nichts davon ist umgesetzt, nichts gemessen.
Gewünscht: fünfte Quelle „Maske“. Man malt, wo Blasen entstehen; danach bewegen sie sich frei.

## Ergebnis

**Machbar mit mittlerem Aufwand, ohne neue Pinsel- oder Speichertechnik und ohne GPU-Kosten.**
Auch die Maskenintensität als Gewichtung ist ohne Mehraufwand möglich.

## Wiederverwendbar

| Vorhanden | Nutzen für die Blasenmaske |
|---|---|
| `WSSMaskBitmap`, 8-Bit-Graustufen-PNG, `WSSNativeImageDefinition` | Format und Speicherung unverändert |
| `WSSMaskCanvasSession`, `WSSMaskStrokeTransaction`, Overlay | Pinsel, Radierer, Deckkraft, Größe, Anzeige auf der Arbeitsfläche |
| Nebel-Ziel (Maske über die ganze Leinwand, `WSSScalarMaskTarget`) | Vorlage für Koordinaten und Zielauflösung |
| Maskenaktionen (Anlegen, Importieren, Löschen, Leeren, Füllen) | unverändert nutzbar |
| `maskDefinitions` → `referencedPaths` | Speichern, Speichern unter, Backup, Wiederherstellung, Aufräumen |
| Unveränderliche Asset-Generationen, Modell-Undo | Undo/Redo je Pinselstrich, Duplizieren teilt das Bild |
| Prüfung der Maskenbudgets in `WSSEditorLimit` | gleiche Regel (32 MiB dekodiert) für Blasenmasken |

Neu zu schreiben ist nur die Auswertung (Maske → Entstehungspunkt) und die Verdrahtung: ein neuer
`WSSMaskSlot`, je ein Zweig in den Slot-Verzweigungen (Ziel, Verwaltung, Pinselsitzung), Codec,
Limit, Renderer-Vorbereitung, Inspektor und Texte.

## Empfohlene Architektur

1. **Format:** `source: "mask"` und ein optionales `mask` auf der Ebene (wie bei Nebel und Regen).
   `mask` bleibt erhalten, wenn eine andere Quelle gewählt ist. Ältere Wupsy-Versionen lehnen
   solche Dateien ab.
2. **Auflösung:** über die ganze Leinwand, längste Seite 512 Texel (16:9: 512 × 288, 147 456
   Texel). Für Entstehungsorte genügt das; der Pinseldurchmesser wird wie bei der Pfütze in
   Szenenpixeln angegeben. Koordinaten sind normiert, bei anderer Leinwandgröße streckt sich die
   Maske mit; die senkrechte Achse wird gedreht (Maske oben links, Szene unten links).
3. **Auswertung nur bei Änderung:** einmal je Maske eine Summentabelle (`UInt32` je Texel,
   kumulierte Grauwerte, rund 0,6 MB bei 512 × 288). Je Blasenereignis eine binäre Suche mit der
   vorhandenen Zufallszahl `posA`; der Rest der Suche gibt die Lage in x innerhalb des Texels,
   `posB` die Lage in y. Keine neuen Zufallsströme, die vier bisherigen Quellen bleiben bitgleich.
4. **Gewichtung:** Wahrscheinlichkeit proportional zum Grauwert. Halb so hell heißt halb so viele
   Blasen. Die Gewichtung ist relativ: eine überall zu 20 % bemalte Maske erzeugt genauso viele
   Blasen wie eine voll bemalte.
5. **Cache:** eine Tabelle je unterschiedlichem Masken-Asset in den Szenenressourcen; mehrere
   Ebenen mit gleicher Maske teilen sie. Ohne Quelle „Maske“ wird nichts dekodiert und nichts
   angelegt.

## Verhalten in den Sonderfällen

| Fall | Vorschlag |
|---|---|
| Leere oder fehlende Maske | gültig, keine Blasen, Hinweis im Inspektor |
| Voll bemalt | wie Quelle „Ganze Szene“ (gleiche Verteilung, andere Einzelpositionen) |
| Sehr kleine Fläche | alle Blasen entstehen dort, ähnlich Quelle „Punkt“; auch ein Texel funktioniert |
| Bereits verteilter Start | unverändert: frühere Ereignisse entstehen in der Maske und sind schon weitergezogen, Blasen können also außerhalb zu sehen sein |
| Leerer Start | unverändert |
| Änderung während der Bearbeitung | wirkt nach dem Loslassen des Pinsels; da das Modell zustandslos ist, werden **alle** Blasen neu verteilt und springen einmal |
| Undo/Redo | je Strich ein Schritt (vorhanden) |
| Duplizieren, Löschen | Referenz wird geteilt bzw. mit der Ebene entfernt |
| Backup, Wiederherstellung | über `referencedPaths` ohne Formatänderung des Backups |
| Mehrere Ebenen | je Ebene eigene Maske, höchstens 8 Ebenen |

## Kosten (Schätzung, nicht gemessen)

- CPU je Änderung: ein Durchlauf über rund 150 000 Texel, wenige Millisekunden oder weniger.
- CPU je Bild: höchstens drei binäre Suchen (etwa 18 Schritte) je Platz, bei 512 Plätzen
  vernachlässigbar.
- GPU: keine; die Maske wird nicht als Textur geladen.
- Speicher: unter 1 MB je unterschiedlicher Maske.

## Alternativen

| Variante | Bewertung |
|---|---|
| A: Summentabelle (empfohlen) | feste Kosten, exakt gewichtet, auch bei winzigen Flächen |
| B: Zufallspunkte verwerfen, bis einer trifft | kein Zusatzspeicher, aber bei kleinen Flächen teuer oder ohne Treffer |
| C: feste Punktliste aus der Maske vorberechnen | einfach, aber sichtbare Wiederholung der Orte |
| D: gekachelte Summentabelle (Quadtree) | beim Weitermalen springen weniger Blasen; mehr Code, erst bei Bedarf |
| E: Maske je Bild auf der GPU lesen | passt nicht zum CPU-Modell, laufende GPU-Kosten |

## Aufwand und Risiken

Aufwand: ein eigener Auftrag etwa in der Größe von B4, geschätzt 300 bis 450 Zeilen Produktivcode
plus Tests.

Risiken: Die Pinselsitzung enthält Sonderfälle je Slot (Pfütze, Abfluss, Nebel), dort braucht es
Sorgfalt, damit sich an bestehenden Masken nichts ändert. Das Springen nach jedem Strich kann beim
Malen stören (Gegenmaßnahme: Variante D). Pinsel und Maskenanzeige müssen verschwinden, sobald eine
andere Quelle gewählt ist.

## Erforderliche Prüfungen

Codec (mit und ohne Maske, unbekannte Schlüssel, falsche Maße); Verteilung (Gewichtung, leer, voll,
ein Texel, alle Punkte innerhalb bemalter Texel, Achsenrichtung); Determinismus bei Pause und
Sprung; die vier bisherigen Quellen unverändert; Pinselstrich mit Undo/Redo, Duplizieren, Löschen,
Speichern unter, Backup und Wiederherstellung; keine Ressourcen bei anderer Quelle; Maskenbudget;
bestehende Maskenwerkzeuge unverändert; Handprüfung auf der Arbeitsfläche.
