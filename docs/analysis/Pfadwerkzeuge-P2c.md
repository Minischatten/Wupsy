# Pfadwerkzeuge P2c – Zeichenstift und Verlängerung vorhandener Pfade (0.10.0)

Stand: 2026-12-10, Ausgangscommit `1674bd9`, aufbauend auf
[P1](Pfadwerkzeuge-P1.md), [P2a](Pfadwerkzeuge-P2a.md) und [P2b](Pfadwerkzeuge-P2b.md). Manuell geprüft und
funktional abgenommen (2026-12-10, einschließlich P2c.1).

## 1. Bedienung des Zeichenstifts

Zwei neue Knöpfe im Inspektor bei **Pfad**: **Neuen Pfad zeichnen** und (nur bei offenem Pfad) **Pfad verlängern**.
Solange der Stift aktiv ist, steht über der Arbeitsfläche eine schmale Leiste mit Titel, Punktzahl, Kurzanleitung,
**Letzten Punkt entfernen**, **Abschließen** und **Abbrechen**. Mauszeiger: Fadenkreuz. Außerhalb des Zeichnens ist
die Leiste nicht vorhanden; eine Werkzeugleiste gibt es nicht.

| Aktion | Wirkung |
|---|---|
| Klick | Eckpunkt |
| Klicken und Ziehen | glatter Anker, Griffe gespiegelt |
| Mausbewegung | gestrichelte Vorschau des nächsten Abschnitts |
| Ziehen am letzten Punkt | dessen Griffe neu ziehen |
| Return, Doppelklick, **Abschließen** | offen abschließen (ab 2 Punkten) |
| Klick auf den ersten Punkt | schließen (ab 3 Punkten, nur Musiknoten) |
| ⌫, ⌘Z, **Letzten Punkt entfernen** | letzten Punkt zurücknehmen |
| Esc, **Abbrechen** | verwerfen, voriger Modus (Rahmen oder Pfadbearbeitung) kehrt zurück |

## 2. Neue Pfade

Der Entwurf ist reiner Editorzustand; das Dokument ändert sich erst beim Abschließen, in **einem** Undo-Schritt.
Der bisherige Pfad bleibt bis dahin blass sichtbar. Unvollständige oder vom Layer bzw. der Szene abgelehnte Pfade
werden nicht übernommen; die Zeichnung bleibt mit Begründung offen. Auswahlwechsel, Ausblenden, eine Änderung des
Pfads oder Rahmens und der Wechsel in einen anderen Canvas-Modus verwerfen den Entwurf; andere Einstellungen nicht.
Richtung (vorwärts/rückwärts) bleibt erhalten. Tiefenwechsel eines ersetzten Pfads behalten ihre Prozentwerte, wie
beim Anwenden einer Vorlage.

Pfadgrenzen: Punkte sind auf das Bild begrenzt (bzw. den Bewegungsrahmen, wo er weiter reicht). Liegt ein Punkt oder
Griff außerhalb des Rahmens, wächst der Rahmen auf ganze Einheiten mit; er schrumpft nie. Folge: Ein größerer
Rahmen kann die Begrenzung der Notengröße (48 % der kleineren Rahmenseite) anheben.

## 3. Verlängern

**Pfad verlängern**, dann eines der beiden markierten Enden anklicken (oder **Am Anfang/Am Ende verlängern** in der
Leiste). Das Wählen erzeugt nie einen Griff; ein zweites Ziehen am gewählten Ende ergibt einen weichen Übergang,
sonst entsteht eine Ecke (Stand P2c.1). Vorhandene Anker behalten ihre
gespeicherten Zahlen exakt; geändert wird nur der bisher unbenutzte Griff am gewählten Ende. Wächst der Rahmen,
werden sie umgerechnet und bleiben an derselben Stelle im Bild. Ein Undo-Schritt, Esc bricht ab. Geschlossene Pfade
haben den Knopf nicht; ein Pfad mit 16 Punkten zeigt den Grund.

## 4. Tiefenwechsel und Perspektive

**Tiefenwechsel: räumliche Position bleibt erhalten.** Gespeichert sind Prozente der Bogenlänge. Die alten
Abschnitte ändern ihre Länge nicht, deshalb ist die Umrechnung eindeutig: neu = (alt × alte Länge + angefügte Länge
am Anfang) / neue Länge. Am Ende angefügt ist der Zusatz null. Die Bedeutung der Werte ändert sich nicht, nur ihre
Zahl; die neuen Abschnitte übernehmen die Seite des angrenzenden Abschnitts. Dasselbe gilt für die Pfadposition
eines verankerten Einzelsymbols (`anchorPosition`).

**Perspektive: Variante A, entschieden und abgeschlossen (P2c.1).** Anfangs- und Endgröße bleiben beim Verlängern
unverändert, gehören weiterhin zum ersten und letzten Anker und gelten damit für die gesamte neue Länge. Keine
Abfrage beim Abschließen, keine automatische Änderung der Werte; die Leiste weist wie bisher darauf hin. Die
Größen auf dem alten Teil verschieben sich dadurch.

## 5. Wiederverwendete Komponenten

Bestehendes Pfadmodell und seine Prüfung (`prepare`, Regionsgrenzen), Overlay samt P2a-Darstellung,
`WSSPathControls`, `mutate`/Undo, Szenenvalidierung. Keine Änderung an Szenenformat, Renderer, Tiefenlogik oder
Modellgrenzen; keine Timer; nichts im Desktopbetrieb.

## 6. Musiknoten und Schleim

Eine gemeinsame Implementierung. Unterschiede: Schleim bleibt offen (Klick nahe dem ersten Punkt setzt einfach einen
weiteren Punkt) und prüft die ganze Szene. Ein deutlich längerer Pfad kann ein längeres Emissionsintervall
verlangen; dann zeigt die Leiste den nötigen Wert, und die Zeichnung bleibt erhalten, während man ihn ändert.

## 7. Prüfungen

- Neu `WSSPathDrawingTests`, 17 Tests, bestanden. Maus- und Tastenereignisse gehen in einem echten Editorfenster an
  die View, die AppKits Hit-Test liefert: Polygon, Kurven und Ecken, Schließen, Doppelklick, Esc, unvollständige
  Zeichnung, ⌫/⌘Z, 17. Punkt, vier Zoomstufen mit verschobener Ansicht, wachsender Rahmen, Verlängern an beiden
  Enden (Ankerzahlen identisch, Tiefenwechsel an derselben Stelle), Perspektive und Einzelsymbol, Schleim mit
  Tiefenwechseln samt Intervallgrenze, Speichern und erneutes Öffnen, andere Werkzeuge und Auswahlwechsel,
  Texte Deutsch/Englisch.
- Gezielte Regression (Pfadeditor, P2a, P2b, Tiefenlogik, Schleim-Fluss, Canvas, Lokalisierung): 324 Tests,
  0 Fehler.
- Formatprüfung und `git diff --check` bestanden. Release-Build ARM64 ohne Warnungen, ad-hoc signiert, geprüft.
- Stift-Darstellung und Leiste als Bild gerendert und angesehen.
- Nicht ausgeführt: vollständige Testsuite, VM, CI. Die Prüf-App wurde nicht mit echter Maus bedient; Gefühl beim
  Ziehen, Mauszeiger und Vorschau sind manuell zu prüfen.

## 8. Bekannte Einschränkungen

- Höchstens 16 Ankerpunkte.
- Punkte lassen sich nicht per Tastatur setzen, und während des Zeichnens nicht verschieben (nur zurücknehmen oder
  danach mit **Pfad bearbeiten**).
- Beim Verlängern kein Schließen durch Klick auf das andere Ende; dafür **Offen/Geschlossen** im Inspektor.
- Griffe sind nach dem Ziehen nicht gekoppelt (wie bisher im Pfadeditor).
- Schleim: nach dem Abschließen kann eine Szenengrenze greifen (siehe Abschnitt 6).

## 9. Nachtrag P2c.1: die gelbe Linie am Pfadende (2026-12-10)

Manuelle Prüfung: P2c funktioniert grundsätzlich. Auffällig: Drückt man beim Verlängern auf das Pfadende und zieht,
bleibt nach dem Loslassen eine gelbe Linie mit Punkt stehen, bis man abschließt.

**Ursache.** Die Linie ist der ausgehende Béziergriff des gewählten Endankers. Der Druck, der das Ende wählt, beginnt
zugleich ein Ziehen (`penDown`, ab 3 pt Bewegung `dragLast`). Das war so beabsichtigt („Ziehen am gewählten Ende
ergibt einen weichen Übergang“). Gezeichnet wird er wie die Griffe neuer Anker, aber nur einseitig, weil der Griff
zum vorhandenen Abschnitt unverändert bleibt.

**Nachgestellt** mit Mausereignissen im Editorfenster (temporärer Test, wieder entfernt), Musiknoten und
Schleim-Oberflächenfluss, jeweils beide Enden, einmal mit Klick und einmal mit Ziehen:

| Frage | Befund |
|---|---|
| Wirksamer Griff? | Ja. Mit Ziehen verläuft der erste neue Abschnitt anders (Mitte im Testfall um etwa 53 Szenenpixel versetzt), ohne Ziehen als Gerade. |
| Nur temporärer Zustand? | Nein. Er wird mit dem Pfad gespeichert. |
| Ziehzustand beim Loslassen beendet? | Ja. Spätere Mausbewegung ändert den Griff nicht. |
| Beide Enden, beide Effekte? | Ja, gleich. |
| Alte Abschnitte, Tiefenwechsel, Perspektivwerte | Alte Anker und Tiefenwechsel bleiben an ihrer Stelle, Perspektivwerte unverändert, mit und ohne Ziehen. |
| Abschließen, Abbrechen, Undo/Redo | Wie erwartet. |

Bei einem reinen Klick entsteht keine Linie. Schon eine Bewegung von 3 pt beim Anklicken erzeugt aber einen sehr
kurzen Griff.

**Entscheidung und Umsetzung.** Vor der Änderung wurde angehalten; gewählt wurde: Das Auswählen erzeugt nie einen
Griff.

- Der Druck, der das Ende wählt, wählt nur noch. Weder Ziehen noch Verrutschen erzeugt einen Griff.
- Ein zweites Ziehen am gewählten Ende erzeugt den Griff wie bisher. Das gilt auch, wenn es so schnell folgt, dass
  macOS es als Doppelklick zählt; solange kein Punkt angefügt ist, schließt ein Doppelklick dort nicht ab.
- Nach Wahl über die Knöpfe der Leiste genügt ein Ziehen am Ende.
- Neue Anker per Klicken und Ziehen, Eckpunkte, Vorschau, Abschließen, Abbrechen, Undo, Tiefenwechsel und
  Perspektive sind unverändert.
- Hinweistext der Leiste (Deutsch/Englisch), Anleitungen und Effektvertrag angepasst.

**Prüfung.** Neuer Regressionstest `testOnlyASecondDragOnTheChosenEndPullsAGrip` (Musiknoten und Schleim, beide
Enden, Verrutschen um 5 pt, langes Ziehen, zweites Ziehen als Einzel- und Doppelklick). Er schlägt mit dem alten
Verhalten fehl und besteht mit der Änderung. Prüf-App: `dist/P2c.1/Wupsy.app`.
