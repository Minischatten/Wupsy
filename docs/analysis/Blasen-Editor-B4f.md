# Blasen: Linie und Punkt auf der Arbeitsfläche, leerer Start in der Vorschau (B4f)

Stand 2026-12-10, nicht committet. Vertrag: [BUBBLES.md](../effects/BUBBLES.md#editor).

## Linienquelle

Das Quellenmodell bleibt: Mittelpunkt, Länge, Winkel (−90° bis 90°). Die Arbeitsfläche zeigt eine
blaue Linie mit zwei runden Endpunkten.

- Endpunkt ziehen: der andere bleibt stehen; Mittelpunkt, Länge und Winkel folgen.
- Linie ziehen: nur der Mittelpunkt ändert sich.
- Sehr kurze Linien werden mit mindestens 32 pt Abstand der Anfasser gezeichnet.
- Treffbereiche: Endpunkt 10 pt, Linie 8 pt Abstand (mit der Oberflächengröße skaliert).
- Mauszeiger: Fadenkreuz über Endpunkten, Hand über der Linie.

## Punktquelle

Blauer Kreis mit Kreuz, Treffbereich 14 pt Radius, Hand als Mauszeiger. Kein Rahmen, keine
Größen- oder Drehanfasser.

## Wiederverwendete Mechanismen

- Anzeige, Schließen mit Esc und Wiederöffnen wie beim Regionsrahmen (Bearbeitungsmodus).
- Dieselbe Ziehtransaktion wie beim Rahmen: ein Undo-Schritt, Abbruch mit Esc, Abschluss bei
  Fokusverlust, Sperren während des Ziehens.
- Dieselbe Koordinatenumrechnung der Arbeitsfläche; dieselben Wertebereiche des Dokuments. Ein
  Ziehen außerhalb behält den letzten gültigen Wert.
- Neu sind nur die Überlagerung (Zeichnen), die Treffprüfung und die Umrechnung der Ziehstrecke.

Der Inspektor liest dasselbe Arbeitsmodell, deshalb folgen sich Zahlen und Bild in beide
Richtungen.

## Ursache beim leeren Start

Das Animationsmodell war richtig: `emptyStart` lässt nur Blasen weg, die vor Szenenzeit 0
entstanden wären. Die Live-Vorschau behält beim Ändern eines Werts ihre laufende Zeit. Nach
einem Lebenszyklus (mit Standardwerten rund 20 bis 30 s) lebt keine Blase von vor dem Start
mehr, das Umschalten ändert dann am Bild nichts. Kurz nach dem Öffnen umgeschaltet, verschwinden
dagegen sichtbar Blasen. Das erklärt wahrscheinlich die frühere Beobachtung; nachweisen lässt
sich das nicht. B4e ist nicht beteiligt: Die ruhende Darstellung liegt in einem eigenen Modell.

## Korrektur

Wird die Option eingeschaltet (Bearbeitung, Undo, Redo, Zurücksetzen), merkt sich das Dokument
für genau diese Ebene einen neuen Start. Die Ebene zählt ihre Zeit ab dem ersten danach
gezeichneten Bild; Szenenzeit und alle anderen Ebenen laufen weiter. Die Markierung wird nie
gespeichert, es gibt kein zweites Animationsmodell. Desktop und neu geöffnete Szenen beginnen wie
bisher bei Zeit 0.

## Bekannte Grenzen

- Wird eine Linie über die Senkrechte gedreht, springen die einzelnen ruhenden Blasen in die
  gespiegelte Anordnung (gleiche Verteilung), weil der Winkel auf ±90° begrenzt ist.
- Die Streuung (Breite der Linie, Radius um den Punkt) hat keinen Anfasser.
- Nach einem leeren Start dauert es bei wenigen Blasen mit langer Lebensdauer einige Sekunden bis
  zur ersten Blase.
- Eine neu angelegte oder duplizierte Ebene, bei der die Option schon an ist, startet nicht neu.
- Einzelbild zurück vor den neuen Start zeigt die Ebene leer.

## Nur von Hand prüfbar

Erscheinungsbild und Mauszeiger der Anfasser, Treffgefühl, der Neustart in der laufenden und der
pausierten Live-Vorschau am Bildschirm, Verhalten auf dem echten Desktop.

## Automatisch geprüft

`WSSBubblesSourceEditingTests` (7):

- Linie: beide Endpunkte, kürzer, länger, Länge 0, Winkel über die Senkrechte, Verschieben ohne
  Änderung von Länge und Winkel; Treffbereiche auch bei sehr kurzer Linie.
- Mausereignisse in der echten Arbeitsfläche für Linie und Punkt bei 1920 × 1080 und 900 × 1600,
  Zoom 25 %, 50 % und 150 %: Ziehen, Undo, Redo, Abbruch, Wertegrenze.
- Bedienelemente bei Auswahlwechsel, Quellenwechsel, Zahleneingabe, ausgeblendeter Ebene; zwei
  Blasenebenen; Sichern und erneutes Laden.
- Leerer Start in gerenderten Bildern für alle fünf Quellen: sofort leer, danach neue Blasen, auch
  nach vielen Lebenszyklen; Ausschalten, Undo, Redo; ruhende Darstellung unverändert; andere
  Blasenebene unverändert; gespeicherte Szene beginnt bei Zeit 0 leer.

Der pausierte Fall ist nur über die Zeitrechnung und das Rendern bei fester Zeit abgedeckt, nicht
mit einem pausierten Player auf dem Bildschirm.

Angepasst: `WSSBubblesRegionTests` erwartet jetzt auch bei Linie und Punkt eine Bearbeitung auf
der Arbeitsfläche.

Gezielter Lauf (Blasen, Masken, Slime, Musiknoten, Storm, Sternenfeld, Arbeitsfläche,
Editor-Vorschau und -Ebenen, Mediathek-Wiederherstellung, Anleitungen, Lokalisierung): 1012 Tests,
5 übersprungen, 2 Fehler, weil während des Laufs die beiden Blasen-Anleitungen geändert wurden und
das gebaute Paket noch die alte Fassung enthielt. Nach neuem Build liefen Anleitungs-,
Lokalisierungs- und neue Tests ohne Fehler. Formatprüfung sauber. Keine vollständige Testsuite.
