# Blasen: unbewegte Darstellung auf der Arbeitsfläche (B4e)

Stand 2026-12-10, nicht committet. Vertrag: [BUBBLES.md](../effects/BUBBLES.md#static-editor-canvas).

## Architektur

Die Arbeitsfläche rendert bereits dieselbe Szenenpipeline wie die Wiedergabe, mit einem von
`WSSStaticComposition` vereinfachten Modell (Slime: Geschwindigkeit 0 und Beispielposen). Blasen
wurden dort bisher entfernt. Jetzt bleiben sie erhalten und tragen die Markierung `showsStill`,
wie Slime `showsExamplePoses`. Neu ist nur `WSSBubblesModel.still` (welche Blasen wo ruhen);
gezeichnet wird mit dem unveränderten `WSSBubblesRenderer`. Keine zweite Darstellung, kein neuer
Shader. Der Wiedergabepfad hat eine zusätzliche Abfrage der Markierung, die dort nie gesetzt ist.

## Quellenarten

| Quelle | Darstellung |
|---|---|
| Ganze Szene | alle Plätze über die Leinwand verteilt |
| Bereich | alle Plätze innerhalb des Bereichs |
| Linie | alle Plätze entlang der Linie einschließlich Streuung |
| Punkt | Wolke um den Punkt, min(n, 2,5·√n): 4 → 4, 40 → 16, 512 → 57 |
| Maske | alle Plätze auf der Bemalung, gewichtet wie in der Wiedergabe; ohne Bemalung keine |

Eine allgemeine Begrenzung ist nicht nötig: Die Szene hat höchstens 512 Plätze.

## Eigenschaften und Abweichungen

Wie in der Wiedergabe: Art, Größen, Seed, Farbe und Tönung, Deckkraft, Rand und dunkler Rand,
Glanz, Glühen, Schillern, Verformung, Tiefe, Lichtbrechung (Bildebene und ganze Szene),
Ebenenreihenfolge.

Abweichungen:

- Blasen ruhen am Entstehungsort; die Wiedergabe zeigt sie unterwegs.
- Alle sind voll sichtbar. In der Wiedergabe ist nur ein Teil gleichzeitig zu sehen (Messung aus
  B4b mit Standardwerten: rund 60 % am Leben, 40 % im Bild), die Arbeitsfläche wirkt dichter;
  bei kleinen Quellflächen überlappen sich Blasen deutlich.
- Kein Entstehen, Ausblenden, Zerplatzen, keine Tröpfchen. Verformung und Schillern haben eine
  feste Phase.
- Brechung der ganzen Szene sieht nur, was die Arbeitsfläche zeigt (keine Bildeffekte, Nebel,
  Regen und so weiter).

## Ressourcen

- Keine Schleife, kein Timer: Die Ansicht bleibt pausiert und zeichnet nur auf Anforderung
  (automatisch geprüft).
- CPU für 512 ruhende Blasen: rund 0,2 ms je Zeichnung (einmalig im Debug-Build gemessen).
- GPU: ein Zeichenaufruf je Blasenebene; bei Brechung der Szene kurzzeitig Szenentexturen wie
  bei Slime.
- Speicher (abgeleitet, nicht gemessen): eigener Renderer der Arbeitsfläche, bei Quelle Maske
  eine zweite Tabelle bis 1 MiB je Maske.
- Parameteränderungen verwenden die vorbereiteten Ressourcen weiter. Nach einem Maskenstrich wird
  die Arbeitsfläche einmal neu vorbereitet, einschließlich erneutem Lesen der Bilder, wie bei
  gemalten Slime-Pfützen. Die Dauer ist nicht gemessen.

## Automatisch geprüft

`WSSBubblesStillTests` (6): alle fünf Quellen mit Lage und Gewichtung (80 : 20 getroffen), leere
und volle Maske; Reproduzierbarkeit, Zeitunabhängigkeit, leerer Start; gerenderte Bilder der drei
Arten und von Tönung, Rand, dunklem Rand, Glühen, Glanz und beiden Brechungen; Undo/Redo;
Sichtbarkeit, Verdeckung durch eine Bildebene, mehrere Ebenen, Duplizieren, Löschen, Auswahl;
Pinselstrich (Änderung erst danach); echte Arbeitsfläche ohne Renderschleife, Weiternutzung der Ressourcen
und bedienbarer Regionsrahmen.

Zusätzlich vier synthetische Wallpaper unbewegt und animiert gerendert und von Auge verglichen.

## Nur von Hand prüfbar

Wirkung als Gestaltungshilfe, Zusammenspiel mit Maskenanzeige und Pinsel, Ziehen des
Regionsrahmens, Verhalten beim Zoomen in der laufenden App.

## Prüfstand

Gezielter Lauf (Blasen, Masken, Slime, Musiknoten, Arbeitsfläche, Editor-Vorschau und -Ebenen,
Mediathek-Wiederherstellung, Anleitungen, Lokalisierung): 925 Tests, 5 übersprungen, 0 Fehler.
Danach nur Formatkorrektur in `WSSBubblesStillTests`, erneut 6 von 6. Formatprüfung sauber. Keine
vollständige Testsuite. Die beiden bekannten Zielpfützen-Tests in `WSSEditorInvalidInputTests`
waren nicht Teil des Laufs und sind unverändert.
