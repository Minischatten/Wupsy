# Pfadwerkzeuge P2b – Tiefenwechsel direkt auf der Arbeitsfläche bearbeiten (0.10.0)

Stand: 2026-12-10, Ausgangscommit `1674bd9`, aufbauend auf
[P1](Pfadwerkzeuge-P1.md) und [P2a](Pfadwerkzeuge-P2a.md). Manuell geprüft und funktional abgenommen (2026-12-10).

## 1. Gewählte Bedienung

Für die ausgewählte, sichtbare Pfadebene mit aktivierten Tiefenwechseln, mit und ohne **Pfad bearbeiten**:

- **Verschieben:** Strich oder Nummer anfassen und ziehen (ab 3 Punkten Bewegung). Mauszeiger offene bzw.
  geschlossene Hand, Tooltip über der Marke, ausgewählte Marke größer mit Ring. Inspektorwert, Linienarten und
  statisches Bild folgen während des Ziehens. Ein Undo-Schritt je Ziehvorgang; **Esc** stellt den Stand davor her.
  Ein bloßer Klick hebt nur die Marke hervor.
- **Hinzufügen:** Rechtsklick oder Control-Klick auf den Pfad, **Wechselpunkt hier hinzufügen (x %)**.
- **Entfernen:** Rechtsklick auf eine Marke, **Wechselpunkt n entfernen**.
- Bei acht Punkten bzw. deaktivierten Tiefenwechseln zeigt das Menü einen gesperrten Hinweistext.

Ein Konflikt, der eine direkte Bedienung verhindert hätte, trat nicht auf: Die Arbeitsfläche hatte noch kein
Kontextmenü. Beim Linksklick gilt: Anker und Griffe (Pfadbearbeitung) sowie Größen- und Drehgriffe des
Bewegungsrahmens haben Vorrang vor Marken; Marken haben Vorrang vor dem Verschieben des Rahmens und der Auswahl
anderer Ebenen. Leertaste (Verschieben der Ansicht) und aktive Pinsel bleiben unverändert.

## 2. Wiederverwendete Komponenten

`WSSMusicNotesPathOverlay` und die Platzierung aus P2a (Trefferprüfung auf genau den gezeichneten Strichen und
Nummern); dieselbe Bogenlängen-Polylinie (`staffCenterline`), jetzt als `WSSPathPolyline` gemeinsam genutzt;
`changeMusicNotesPlacement` / `changeSlime` für Hinzufügen und Entfernen; `installMutation` und
`registerModelUndo` für das Ziehen; `WSSMusicNotesDepth.validate`-Grenzen und das Maximum von acht. Die
Seitenwahl beim Einfügen ist aus dem Inspektorknopf in `insertChange(at:)` gezogen und wird von beiden benutzt.
Neu: `WSSDepthCanvasEditing.swift`.

## 3. Selbstkreuzungen und benachbarte Abschnitte

Beim Ziehen wird nicht global die nächste Pfadstelle gesucht, sondern nur in einem Fenster von 12 Bildschirmpunkten
Bogenlänge um die bisherige Position; große Mausbewegungen werden in Schritte von 4 Punkten zerlegt. Der Griffversatz
(Zeiger zur Pfadstelle) bleibt erhalten. So läuft die Marke durch eine Kreuzung geradeaus weiter und springt nicht
auf einen nahen Rücklauf. Eine Marke kann Nachbarn nicht überholen (Abstand mindestens 0,1 %) und bleibt zwischen
0,1 und 99,9 %; auf geschlossenen Pfaden läuft sie nicht über die Naht. Werte werden auf 0,1 % gerundet; eine
eingetippte feinere Zahl bleibt, bis die Marke gezogen wird.

Beim Hinzufügen an einer Kreuzung ist die Absicht aus dem Klick nicht ablesbar, deshalb bietet das Menü beide
Stellen mit ihrem Prozentwert an. Liegen die Striche zweier Marken übereinander, greift man die gewünschte an
ihrer Nummer.

## 4. Musiknoten und Schleim

Eine gemeinsame Lösung. Einziger Unterschied: Welche Layeroperation schreibt. Schleimpfade sind immer offen;
Musiknoten haben Tiefenwechsel nur bei „Entlang der Strecke bewegen“.

## 5. Unverändert

Szenenformat, Modellgrenzen, Tiefenlogik, produktiver Renderer, Pfadform. Keine Timer oder Animationen; die Hilfen
bleiben auf der statischen Arbeitsfläche. Die Zahleneingabe im Inspektor bleibt vollständig.

## 6. Prüfungen

- Neu `WSSDepthCanvasEditingTests`, 13 Tests, bestanden. Maus- und Tastenereignisse gehen in einem echten
  Editorfenster an die View, die AppKits Hit-Test liefert: Ziehen mit Undo/Redo, Esc, Klick ohne Änderung,
  Nachbarn und Pfadenden, geschlossen und rückwärts, Selbstkreuzung, enger Rücklauf, Schleim bei drei
  Zoomstufen, Kontextmenü (Hinzufügen, Entfernen, Grenze, deaktiviert, unwirksam, ausgeblendet, Kreuzung),
  Zusammenspiel mit Ankern, Bewegungsrahmen und Leertaste, Texte Deutsch/Englisch.
- Gezielte Regression inklusive P2a-Visualisierung, Pfadeditor, Tiefenlogik, Canvas-Transformationen, Zoom,
  Lokalisierung: 190 Tests, 0 Fehler.
- Formatprüfung bestanden. Release-Build ARM64 ohne Warnungen, ad-hoc signiert, Signatur geprüft.
- Nicht ausgeführt: vollständige Testsuite, VM, CI.
- Die Ereignisse sind in den Tests erzeugt. Eine Bedienung der Prüf-App mit echter Maus hat nicht stattgefunden;
  Mauszeigerform, Trefferflächen-Gefühl und das Aussehen des Menüs sind manuell zu prüfen. Das Menü wird in den
  Tests aufgebaut und ausgelöst, aber nicht auf dem Bildschirm geöffnet.

## 7. Bekannte Einschränkungen

- Nur die ausgewählte Ebene ist bearbeitbar.
- Auf einer Marke lässt sich der Bewegungsrahmen nicht verschieben und per Doppelklick kein Anker einfügen
  (daneben schon).
- Liegt eine Marke genau auf einem Anker oder Griff, ist sie in der Pfadbearbeitung nur über ihre Nummer, das Ende
  des Strichs oder außerhalb der Pfadbearbeitung zu greifen.
- Die Seite eines Abschnitts wird weiterhin im Inspektor geändert, nicht auf der Arbeitsfläche.
- Das Menü ist nicht per Tastatur erreichbar; dafür bleibt der Inspektor.
