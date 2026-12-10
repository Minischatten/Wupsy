# Blasen: Art und Anzahl (B4b)

Stand 2026-12-10, nicht committet. Aufbauend auf [B4a](Blasen-Editor-B4a.md); Vertrag:
[BUBBLES.md](../effects/BUBBLES.md). Die Maskenquelle ist nur analysiert:
[Machbarkeit](Blasen-Maskenquelle-B4b.md).

## Gespeicherte Art

- Neues Feld `type` im Objekt `bubbles` (nicht auf der Ebene, deren `type` die Ebenenart ist):
  `decorative`, `airBubble`, `soap`. WSS bleibt Version 1.
- Beim Lesen optional. Fehlt es, wird die Art einmal aus den Materialwerten abgeleitet; kein Wert
  wird verändert. Danach ist sie Teil des Modells und wird immer geschrieben.
- Unbekannter Wert, `null` oder falscher Typ macht die Datei ungültig.
- Nur ein bewusster Wechsel im Menü wendet eine Voreinstellung an; die erneute Wahl der gezeigten
  Art tut nichts. Der Renderer liest das Feld nicht.
- Kompatibilität: B3-Dateien ohne `type` öffnen unverändert. Die Prüf-Apps B3, B4 und B4a (und
  Wupsy 0.9.1) können mit B4b gespeicherte Blasendateien nicht öffnen.

## Blasenanzahl

**Ursache:** Der Inspektor baute Zeilen nur für Felder mit Nachkommastellen. `slots` ist eine ganze
Zahl und stand nicht in dieser Liste, die Zeile wurde deshalb ohne Fehlermeldung nie gezeichnet.
Dasselbe betraf die Tröpfchenzahl. Die B4-Tests änderten die Werte direkt am Modell und sahen das
nicht.

**Korrektur:** eigene Zeile für ganze Zahlen. „Blasenanzahl“ steht direkt unter der Art mit
Zahlenfeld, Regler (ein Zug = ein Undo-Schritt) und Hinweis; Ausgangswert 40. Der Regler hält am
freien Rest des Szenenbudgets (512 Plätze über alle Blasenebenen); eine zu große Eingabe wird mit
der Grenzmeldung abgelehnt. Die Tröpfchenzahl ist wieder bedienbar.

## Plätze und sichtbare Blasen

Ein Platz erzeugt nacheinander Blasen. Sein Takt ist um 15 bis 50 % länger als die längste mögliche
Lebensdauer (Lebensdauer × (1 + Streuung), plus Platzdauer), dazwischen ist er leer. Außerdem
ziehen Blasen aus dem Bild und sind beim Entstehen und Ausblenden kaum zu sehen.

Berechnet mit dem Zeitmodell (1920 × 1080, 200 Plätze, Mittel über 300 s; Anteil der Plätze):

| Einstellung (sonst Standard) | vorhanden | davon im Bild sichtbar |
|---|---|---|
| Standard (14 s, Streuung 0,3, 60 px/s, ganze Szene) | 59 % | 39 % |
| Geschwindigkeit 0 | 59 % | 57 % |
| Geschwindigkeit 200 | 59 % | 14 % |
| Lebensdauer 5 s | 59 % | 51 % |
| Lebensdauer 30 s | 58 % | 21 % |
| Lebensdauer ohne Streuung | 76 % | 51 % |
| gleichmäßig, ohne Streuung, Geschwindigkeit 0 | 87 % | 84 % |
| Ende „aus dem Bild treiben“ | 40 % | 39 % |
| Quelle Linie am unteren Rand | 59 % | 57 % |

Bei 40 Plätzen sind mit den Standardwerten also im Mittel etwa 16 Blasen zu sehen. Mehr sichtbare
Blasen bringen: mehr Plätze, geringere Lebensdauer-Streuung, höhere Gleichmäßigkeit, eine
Geschwindigkeit, die zur Lebensdauer passt. Die Obergrenze 512 bleibt; über eine Erhöhung ist nach
produktiven Messungen zu entscheiden.

## Prüfung

`WSSBubblesEditorTests` (16) und `WSSBubblesTests`: gespeicherte Art auch bei vollständig
geänderten Materialwerten; Dateien ohne `type` ohne Wertänderung; ungültige Werte; Speichern,
Undo/Redo, Duplizieren; gleiches Bild des Modells bei anderer Art; Anzahl mit Undo, Reglerzug und
Szenenbudget; Zahlenfeld und Regler für Anzahl und Tröpfchenzahl im aufgebauten Inspektor; Texte in
beiden Sprachen. Die Oberfläche ist nicht von Hand bedient.
