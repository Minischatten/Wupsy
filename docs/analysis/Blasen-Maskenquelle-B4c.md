# Blasen: Maskenquelle, Start-Seed, Meldung zur Anzahl (B4c)

Stand 2026-12-10, nicht committet. Umgesetzt ist Variante A der
[Analyse B4b](Blasen-Maskenquelle-B4b.md). Vertrag: [BUBBLES.md](../effects/BUBBLES.md#mask-source).

## Maskenquelle

- Fünfte Quelle „Maske“ / „Mask“; `source: "mask"` und optionales `mask` auf der Ebene, WSS v1.
- Maske über die ganze Leinwand, längste Seite 512 Texel (16:9: 512 × 288; quadratische Leinwand:
  512 × 512). Importierte größere Bilder werden gemittelt, jede Bemalung bleibt mindestens mit
  Wert 1 erhalten.
- `WSSBubblesMaskDistribution`: kumulierte Grauwerte, binäre Suche mit `posA`, `posB` für die
  zweite Richtung. Keine neuen Zufallsströme, keine GPU-Textur.

## Wiederverwendet

Maskenformat und Generationen, Pinselsitzung, Strich-Transaktion, Overlay, Maskenmenü,
Pinselleiste, Modell-Undo, `referencedPaths` (Speichern, Speichern unter, Backup,
Wiederherstellung). Neu ist nur der Slot `bubbleSource`, dessen Pinselgröße wie bei der Pfütze in
Szenenpixeln gilt.

## Pinselstrich

Die vorhandene Architektur übernimmt einen Strich erst beim Loslassen ins Dokument. Während des
Strichs ändern sich nur die Pixel der Anzeige; Modell, Revision und vorbereitete Szene bleiben
dieselben (automatisch geprüft). Danach wird die Szene einmal neu vorbereitet, wie bei Nebel- und
Regenmasken, und alle Blasen verteilen sich neu.

## Ressourcen

- Tabelle: 4 Byte je Texel, 16:9 rund 0,6 MB, höchstens 1 MiB je unterschiedlicher Maske
  (berechnet, nicht gemessen). Dazu die vorhandene PNG-Datei.
- Nur für sichtbare, wirksame Ebenen mit Quelle „Maske“; gemeinsam je Asset; freigegeben, sobald
  keine Ebene sie braucht (geprüft über die vorbereiteten Ressourcen).
- Maskenbudget: Bei höchstens 8 Ebenen mit je höchstens 256 KiB Pixeln kann die 32-MiB-Grenze der
  Masken nicht erreicht werden; es gibt deshalb keine eigene Grenzprüfung.
- Eine neue Maske liest bei der Neuvorbereitung alle Tabellen der Szene neu (einmalig).

## Zufälliger Start-Seed

`WSSSeedField.randomSeed` liefert den Seed für Würfel und neue Ebenen. Er entsteht nur in
`addBubbles`; Modellstandard (1), Dateien und Zufallsströme sind unverändert. Offen für den
effektübergreifenden Seed-Auftrag: alle anderen Effekte mit Seed-Eingabe.

## Meldung zur Blasenanzahl

Ursache: Das Zahlenfeld zeigte seine Meldung in einem eigenen Textfeld unter sich, nur 100 pt
breit; sie brach in viele Zeilen um und schob alles darunter weg. Jetzt kann das Feld die Meldung
an den Inspektor abgeben (`showMessage`, nur für die Blasenanzahl genutzt). Sie erscheint in voller
Breite an der Stelle des Hinweistextes, kürzer als dieser, deshalb bewegt sich nichts. Zwei eigene
Texte: Bereich (1 bis 512) und freier Rest des Szenenbudgets.

## Automatisch geprüft

`WSSBubblesMaskTests` (7), `WSSBubblesEditorTests`, `WSSBubblesTests`, ein Test in
`LibraryRestoreTests`: Codec mit/ohne Maske und ungültige Beschreibungen; Gewichtung (Verhältnis
5 : 1 getroffen), leere, volle und Ein-Texel-Maske, Achsenrichtung; Start in der Maske und freie
Bewegung, verteilter und leerer Start, Determinismus; Pinselstrich mit Koordinaten und Größe in
Szenenpixeln, keine Änderung während des Strichs, Undo/Redo; Quellenwechsel, Duplizieren, Löschen,
Leeren, Füllen, Import, Speichern, Öffnen, Speichern unter, Backup und Wiederherstellung; Seed;
Meldung ohne Verschieben der Zahlenfelder bei erhaltenem Fokus.

Einmalig zusätzlich: Die vier bisherigen Quellen ergeben gegenüber dem Modell ohne Maskencode
bitgleiche Blasen (9569 verglichene Blasen).

Gezielter Lauf (Blasen, Masken, Regen, Nebel, Pfütze, Backup, Wiederherstellung, Grenzen,
Handbuch, Codec, ungültige Eingaben): 552 Tests, 3 übersprungen, 4 Fehlschläge in den zwei
bereits bekannten Tests von `WSSEditorInvalidInputTests` (Zielpfützen-Auswahl aus T3, separat zu
behandeln). `scripts/format.sh --check` ohne Befund.

## Bekannte Grenzen

- Nach jedem Strich springen alle Blasen an neue Startpunkte (zustandsloses Modell).
- Mit der Maskenquelle gesicherte Dateien öffnen ältere Prüf-Apps und Versionen nicht.
- Nicht gemessen: Speicherbedarf der laufenden App und Dauer der Neuvorbereitung nach einem Strich.

## Nur von Hand prüfbar

Malgefühl und Anzeige auf der Arbeitsfläche, das einmalige Neuverteilen nach einem Strich,
Aussehen der Meldung in der laufenden App, Reglerbedienung.
