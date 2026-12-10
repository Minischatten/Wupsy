# Blasen: Bedienungskorrekturen (B4a)

Stand 2026-12-10, nicht committet. Aufbauend auf [B4](Blasen-Editor-B4.md); Vertrag:
[BUBBLES.md](../effects/BUBBLES.md#editor).

## Änderungen

- **Hinzufügen-Menü:** ein Eintrag „Blasen“ / „Bubbles“; die neue Ebene nutzt die Art „Dekorative
  Blasen“. Die Auswahl der Art erfolgt nur im Inspektor.
- **Art:** das frühere „Material“ heißt „Art“ / „Type“; der Eintrag „Voreinstellung anwenden …“ ist
  entfernt. Das Menü enthält nur die drei Arten, nach Namen sortiert (DE: Dekorative Blasen,
  Luftblasen, Seifenblasen; EN: Air Bubbles, Decorative Bubbles, Soap Bubbles). Der Erklärungstext
  darunter beschreibt das neue Konzept. Beim Wechsel gelten unverändert nur die materialbezogenen
  Parameter aus B4; unabhängige Parameter bleiben.
- **Klickflächen:** alle sieben Gruppen des Blaseninspektors nutzen `WSSFullWidthDisclosureStyle`
  (nach dem Muster der Leistungsanzeige): Chevron, Beschriftung und der freie Raum bis zum rechten
  Rand sind ein einziger Button, ein Klick ein Zustandswechsel, Tastaturfokus und Zustandsansage
  („Aufgeklappt“/„Zugeklappt“) bleiben. Die Kopfzeile misst jetzt die volle Zeilenbreite (vorher
  rund 172 von 320 pt). Andere Inspektoren nutzen weiter die bisherige Darstellung.

## Befund: dauerhafte Art ohne Formatänderung

Das Szenenmodell speichert keine Art, nur die einzelnen Werte. Ohne Formatänderung lässt sich die
Art daher nicht dauerhaft festhalten. Zwischenlösung: Das Menü zeigt die Art, deren Materialwerte
den gespeicherten am nächsten liegen (`nearestPreset`). Geprüft: Auswahl jeder Art, kleine
Änderungen verändern die Anzeige nicht und wenden nichts erneut an, Speichern, Undo/Redo und
Duplizieren erhalten die Werte. Grenzfall: Verändert man die Materialwerte weit, kann die Anzeige
auf die nähere Art springen; eine selbst gewählte Art ist nach Neustart nicht von einer ähnlichen
Mischung unterscheidbar.

**Entscheidung (Freigabe nötig):** ein optionales, additives Feld im Ebenenobjekt (zum Beispiel
`type` mit den drei Werten, fehlend gleich „aus den Werten abgeleitet“). Bestehende B3-Dateien
bleiben gültig; ältere Wupsy-Versionen lehnen Dateien mit dem Feld ab, wie bei allen additiven
Feldern. Bis zur Freigabe bleibt die Zwischenlösung.

## Offener Befund: Welleninspektor

Die aufklappbaren Gruppen des Welleninspektors haben eine zu kleine Klickfläche (nur das Chevron).
Betroffen ist `WSSInputDisclosureGroup` ohne `fullWidthHeader`, das auch andere Inspektoren nutzen
können. Für eine spätere effektübergreifende Korrektur steht `fullWidthHeader: true` bereit. In
B4a nicht geändert.

## Prüfung

`WSSBubblesEditorTests` (11): ein Hinzufügen mit Ausgangsart dekorativ; Anzeige und Wechsel aller
drei Arten mit erhaltenen unabhängigen Werten; Bearbeiten, Speichern, Undo/Redo, Duplizieren;
Texte und Sortierung in Deutsch und Englisch; Kopfzeilenbreite aller sieben Gruppen
(Zugänglichkeitsbaum; die alte Darstellung fällt durch). Der Hinzufügen-Eintrag selbst ist nur im
Quelltext geprüft, die Oberfläche nicht von Hand bedient.
