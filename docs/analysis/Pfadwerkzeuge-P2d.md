# Pfadwerkzeuge P2d – Transformation vollständiger Pfade (0.10.0)

Stand: 2026-12-10, Ausgangscommit `1674bd9`, aufbauend auf
[P1](Pfadwerkzeuge-P1.md) bis [P2c](Pfadwerkzeuge-P2c.md). Manuell geprüft und funktional abgenommen
(2026-12-10); Sonderfall der Notengröße in Abschnitt 6.

## 1. Vorhanden und neu

| Operation | Vorher | Jetzt auf der Arbeitsfläche | Jetzt als Zahl im Inspektor |
|---|---|---|---|
| Verschieben | im Rahmen ziehen | unverändert | Pixel nach rechts / oben |
| Breite und Höhe getrennt skalieren | Seiten und Ecken | unverändert, Tiefenwechsel bleiben jetzt am Ort | Breite %, Höhe % |
| Proportional skalieren | fehlte | **Umschalt** + Ecke | Größe % |
| Drehen | fehlte | **runder Griff** über dem Rahmen | Winkel, 90° links, 90° rechts |
| Horizontal / vertikal spiegeln | fehlte | – | zwei Knöpfe |

## 2. Bedienung

Direkt auf der Arbeitsfläche mit dem vorhandenen Bewegungsrahmen; keine neue Werkzeugleiste. Der Drehgriff ist
derselbe wie bei Bildebenen. Die Zahlen stehen in einer zugeklappten Gruppe **Ganzen Pfad transformieren**.

Abgrenzung zu anderen Modi: Griffe gibt es nur am Rahmen, also nicht während **Pfad bearbeiten** (dort Anker) und
nicht mit dem Zeichenstift. Die Zahlen wirken auch während der Anker-Bearbeitung; beim Zeichnen ist die Gruppe
gesperrt. Griffe des Rahmens haben wie bisher Vorrang vor Tiefenmarken. Eine Geste oder ein Knopfdruck ist ein
Undo-Schritt, Esc bricht eine Geste ab.

Umschalt wirkt bei Pfaden umgekehrt zu Bildebenen: Bildebenen sind ohne Umschalt proportional, Pfadrahmen waren
schon immer frei, deshalb sperrt Umschalt hier die Proportionen.

## 3. Wiederverwendet

Bewegungsrahmen samt Gesten, Transaktion und Undo der Bildebenen (`WSSCanvasGesture`, auch dessen Drehgeste),
`WSSPathLayer`, `staffCenterline` (dieselbe Unterteilung wie die Wiedergabe), `prepare` und Szenenvalidierung,
Zahlenfelder und Inspektorgruppen. Eine Drehgeste war deshalb ohne Architekturänderung möglich.

## 4. Bewegungsrahmen

Der Rahmen bleibt immer achsenparallel; gedreht wird der Pfad.

- Verschieben und Skalieren ändern nur den Rahmen, die gespeicherten Ankerzahlen bleiben.
- Spiegeln und Vierteldrehungen rechnen die Ankerzahlen exakt um; bei 90°/270° tauschen Breite und Höhe.
- Freie Winkel: neuer Rahmen um alle gedrehten Anker **und Griffe**, mittig zur bisherigen Rahmenmitte, auf ganze
  Einheiten aufgerundet. Dadurch wandert der Pfad auch bei wiederholtem Drehen nicht, und der Rahmen wächst nicht
  an. Er kann größer oder kleiner als vorher sein.
- Nichts wird abgeschnitten oder begrenzt. Pfade außerhalb des Bildes funktionieren gleich.
- Ungültige Ergebnisse (Rahmen unter 1 oder über 8192 Einheiten, Fläche, Position, Abtastgrenze der Kurve) werden
  mit Meldung abgelehnt; beim Ziehen bleibt der letzte gültige Stand.

## 5. Tiefenwechsel bei unabhängiger Skalierung

Umgesetzt, ohne Änderung der Tiefenlogik. Die Kurve liegt als Folge kurzer gerader Stücke vor; eine Streckung bildet
jedes Stück wieder auf ein gerades Stück ab und erhält die Verhältnisse darauf. Jede Stelle wird über „welches Stück,
welcher Anteil“ gefunden, nicht über den nächstgelegenen Punkt. Selbstkreuzungen können deshalb nicht verwechselt
werden (Test mit einer Acht). Dasselbe gilt für die Position eines verankerten Einzelsymbols.

Das gilt jetzt auch für das **vorhandene Ziehen am Rahmen**: Bisher blieben die Prozentwerte stehen und die Wechsel
rutschten auf der Kurve. Gerechnet wird immer vom Stand bei Beginn der Geste. Verschieben, proportionales Skalieren,
Drehen und Spiegeln ändern keine Prozentwerte. Perspektivwerte werden nie geändert.

## 6. Größenbegrenzung der Noten (48 % der kleineren Rahmenseite)

- Spiegeln und Vierteldrehungen: Die kleinere Seite bleibt gleich, die dargestellte Größe also auch.
- Freie Winkel: Der neue Rahmen behält mindestens so viel kleinere Seite, wie die bisher dargestellte Größe braucht.
  Solange die Begrenzung nicht griff, ändert sich nichts.
- **Ein Fall bleibt:** Die Begrenzung greift (flacher Rahmen), und der gedrehte Pfad braucht in beiden Richtungen
  mehr als die alte kleinere Seite. Beispiel: Rahmen 800 × 60, Notengröße 100, dargestellt 28,8; nach 45° sind beide
  Seiten groß und die Noten erscheinen in der eingestellten Größe 100. Nie kleiner, nie größer als eingestellt.
- **Entschieden (Projektleitung, mit dem Auftrag P2e): Das Verhalten bleibt so.** Die eingestellte Notengröße wird
  nicht automatisch geändert und das Szenenformat bleibt. Wer die kleinere Darstellung behalten will, senkt nach dem
  Drehen selbst die Notengröße.
- Verworfen: (b) beim Drehen die eingestellte Größe auf die dargestellte senken (ändert einen Effektparameter);
  (c) eigenes Feld im Szenenmodell für die Begrenzung (Formatänderung).

## 7. Musiknoten und Schleim

Eine gemeinsame Implementierung. Schleim bleibt offen, hat keine Notenbegrenzung und prüft die ganze Szene: Ein
deutlich längerer Pfad kann das Emissionsintervall verletzen; dann wird die Änderung mit dem nötigen Wert
abgelehnt, kein Parameter wird automatisch angepasst.

## 8. Ressourcen

Einmalige Berechnung je Aktion bzw. Mausbewegung im Editor, keine Timer, nichts im Desktopbetrieb. Ein vom Nutzer
vergrößerter Pfad kostet bei der Wiedergabe wie jeder längere Pfad (bei Schleim ggf. mehr Segmente).

## 9. Prüfungen

- Neu `WSSPathTransformTests`, 15 Tests: alle Operationen mit Vergleich jedes Ankers, Griffs und Tiefenorts
  (offen/geschlossen, vorwärts/rückwärts, nicht quadratisch, harte Ecke, Selbstkreuzung, außerhalb des Bildes),
  90°/180°/270°/freie Winkel, wiederholtes Drehen, Einzelsymbol und Perspektive, Notengröße, ungültige Ergebnisse,
  Schleim samt Intervallgrenze, Undo/Redo, Speichern und Öffnen, Texte Deutsch/Englisch.
- Mausereignisse an der Arbeitsfläche eines echten Editorfensters: Drehgriff (drei Zoomstufen, Schleim), Esc während
  der Geste, Ecke frei und mit Umschalt, Hin- und Herziehen, Verschieben, kein Griff beim Anker-Bearbeiten.
- Gezielte Regression (Pfadwerkzeuge P2a bis P2c.1, Musiknoten, Schleim-Fluss, Canvas, Inspektor, Anleitungen,
  Lokalisierung): 546 Tests, 2 übersprungen. Zwei Fehler in einem alten Test, der ausdrücklich „kein Drehen“ beim
  Schleimfluss erwartete; angepasst und danach bestanden.
- Formatprüfung und `git diff --check` bestanden. Release-Build ARM64 ohne Warnungen, ad-hoc signiert.
- Nicht ausgeführt: vollständige Testsuite, VM, CI. Die Knöpfe und Felder der Inspektorgruppe wurden nicht angeklickt
  (getestet ist die Operation dahinter); die Prüf-App wurde nicht mit echter Maus bedient.

## 10. Bekannte Einschränkungen

- Drehpunkt und Skalierungsmitte sind immer die Rahmenmitte.
- Beim Drehen mit der Maus kein Einrasten auf feste Winkel; für genaue Winkel das Zahlenfeld benutzen.
- Die Zahlenfelder wirken relativ (jeder Klick dreht oder skaliert erneut), sie zeigen keinen absoluten Zustand.
- Während des Drehens ändert sich die Größe des Rahmens mit.
- Sehr starke Streckungen eng gekrümmter Pfade können an der vorhandenen Abtastgrenze scheitern.
- Der Drehgriff kann außerhalb der Ansicht liegen, wenn der Rahmen das ganze Bild füllt: herauszoomen, scrollen
  oder das Zahlenfeld benutzen.
