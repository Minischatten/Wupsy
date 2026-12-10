# Pfadwerkzeuge für Musiknoten – Analyse möglicher Hilfsmittel zur Pfaderstellung und -bearbeitung (0.10.0, Auftrag P1)

Stand: 2026-12-10, Ausgangscommit `1674bd9` (Arbeitsbaum sauber, `main` = `origin/main`). Reiner Analysebericht: keine
Produktänderung, kein Prototyp, keine Änderung an Szenenformat, Renderer oder Modell, kein Build, keine Tests, keine VM,
keine CI, kein Commit. Alle Aussagen zum Code stammen aus dem Quelltext dieses Stands. Beispiele sind ausschließlich
synthetisch.

Kennzeichnung: **[N]** nachgewiesen am Code oder in der Dokumentation, **[S]** technische Schlussfolgerung aus [N],
**[A]** Annahme oder Aufwandsschätzung, nicht geprüft. Zahlen aus der Hilfsrechnung in Abschnitt 5.2 stammen aus einem
kurzen Wegwerfskript außerhalb des Repositorys (synthetische Daten, kein Produktcode) und sind Größenordnungen, keine
Messungen am Produkt.

## 1. Zusammenfassung

1. **Das Pfadmodell ist für alle sieben Anwendungsfälle ausreichend; die Lücken liegen fast ausschließlich in der
   Bedienoberfläche.** Gedrehte, gespiegelte oder neu platzierte Pfade, Freihand- und Klickpfade sowie ein
   Spiralgenerator erzeugen am Ende gewöhnliche Ankerdaten im vorhandenen Format. Ein Format-, Modell- oder Rendereränderung
   ist für keinen der untersuchten Ansätze zwingend. [S]
2. **Wichtigste Beobachtung zu verdeckten Abschnitten:** Die Pfadlinie des gewählten Layers liegt als eigene Ansicht über der
   gesamten Arbeitsfläche und ist daher immer vollständig sichtbar, unabhängig von Ebenenreihenfolge und Tiefenwechseln [N].
   Es fehlt aber jede Kennzeichnung, *welcher* Abschnitt vorne oder hinten liegt. Die nummerierten gelben Wechselmarken
   gibt es **nur für Schleim-Oberflächenfluss, nicht für Musiknoten** [N] (Code und Schleim-Vertrag sagen das ausdrücklich;
   die Projektnotiz „gemeinsam mit Music Notes“ gilt nur für die Daten und Inspektor-Steuerung, nicht für die Marken).
3. **Anfang, Ende und Richtung** werden nur im Bearbeitungsmodus gezeigt, nicht bei bloßer Auswahl, und nur als kleine Symbole
   in Farbe (Quadrat, orangener Punkt, Pfeil) [N].
4. **Ganzer Pfad:** Verschieben und X/Y-Skalieren geht heute über den Bewegungsrahmen (Region), aber nur *außerhalb* des
   Pfadbearbeitungsmodus [N]. **Drehen und Spiegeln fehlen vollständig**; Musiknoten-Regionen sind achsenparallel ohne
   Drehgriff [N]. Beides lässt sich als reine Datenoperation (neue Ankerpositionen, neue Region) ohne Formatänderung umsetzen [S].
5. **Neue Pfade** entstehen heute nur aus zwei Vorlagen (Gerade, Ellipse) plus Doppelklick-Einfügen und Ziehen. Ein Pfad kann
   nicht an seinem Ende verlängert werden; es gibt keinen Zeichenstift, kein Freihandzeichnen, keine „Ecke/Glatt“-Umschaltung
   und keine gekoppelten Griffe (nur die einmalige Aktion „Anker glätten“) [N].
6. **Harte Grenzen, die jeden Ansatz prägen:** höchstens **16 Anker**, höchstens **8 Tiefenwechsel**, Pfad und alle Griffe
   müssen im Bewegungsrahmen liegen, Tiefenwechsel und Perspektive hängen an der **Bogenlänge in Prozent**, nicht an
   Geometriepunkten [N]. Folge: Eine Spirale um einen Arm verträgt rund 4 Windungen (8 Tiefenwechsel), und eine nachträgliche
   ungleichmäßige Skalierung verschiebt Tiefenwechsel entlang der Form [S].
7. **Empfehlung:** Kein Spiralgenerator als nächster Schritt. Zuerst kleine, unabhängig prüfbare Bearbeitungshilfen ohne
   Desktop-Kosten (Abschnitt 9): (P2a) Sichtbarkeitshilfen für verdeckte Abschnitte inklusive Marken für Musiknoten,
   (P2b) Pfad als Ganzes transformieren (Drehen, Spiegeln, Skalieren, Verschieben), (P2c) Zeichenstift mit Klicken und
   Ziehen sowie Verlängern an den Enden, (P2d) Freihand mit Kurvenanpassung. Ein Spiralgenerator ist danach nur noch eine
   Vorlage unter vielen und sinnvoll erst, wenn P2a bis P2c in der Praxis nicht genügen.

## 2. Bestandsaufnahme der produktiven Implementierung

### 2.1 Pfadmodell und Szenenformat

| Eigenschaft | Stand | Beleg |
|---|---|---|
| Typ | `WSSMusicNotesPath`: `enabled`, `closed`, `direction` (`forward`/`reverse`), `anchors` | `WSSMusicNotesPath.swift` [N] |
| Anker | je `position`, `incoming`, `outgoing` als normierte Paare 0…1 im Rahmen der Region, Ursprung links unten | ebd., `validateAnchors` [N] |
| Anzahl | 2…16 Anker, offen wie geschlossen (geschlossen implizit mit Rückkehrsegment) | `minimumAnchors`, `maximumAnchors` [N] |
| Segment | kubischer Bézier vom Ausgangsgriff des Ankers zum Eingangsgriff des Folgeankers | `editorSegment` [N] |
| Mindestabstand | benachbarte Anker ≥ 0,01 logische Einheiten nach X/Y-Skalierung | `minimumAnchorDistance` [N] |
| Zusatzbudget | adaptive Unterteilung höchstens 16 Stufen und 4.096 Kanten; Stützentabelle 257/513 Einträge (geschlossen bis 1025/2049), sonst Ablehnung („sampling budget“) | `prepare`, `makeTable`, MUSIC-NOTES.md [N] |
| Harte Ecken | erlaubt, indem Griffe auf den Anker zusammenfallen; Tabellenprüfung hat dafür eigene Toleranz an Anker-Verbindungen | `fits`, MUSIC-NOTES.md [N] |
| Selbstkreuzungen | erlaubt | MUSIC-NOTES.md [N] |
| Region | Rechteck in logischen Canvas-Einheiten, Ursprung links unten; 1…8192 je Seite, Fläche ≤ 32 Mi, Ursprung ±1.000.000; darf größer als die Arbeitsfläche sein | `validateRegion` [N] |
| Pfad ist an die Region gebunden | Verschieben oder Skalieren der Region verschiebt oder skaliert den ganzen Pfad; Stabbreite, Notenabstand und Notengröße bleiben in Einheiten erhalten | MUSIC-NOTES.md „Region resizing“ [N] |
| Notengrößen-Deckel | gezeichnete Größe höchstens 48 % der kleineren Regionsseite (auch bei Perspektive) | MUSIC-NOTES.md [N] |
| Format | optionales Layerfeld `path`, WSS Version 1, ältere strenge Leser lehnen es ab; Tabellen sind abgeleitet und werden nie gespeichert | WSS-SCENE-FORMAT.md [N] |

Gemeinsam genutzt wird der Pfad von Musiknoten und Schleim-Oberflächenfluss über das Protokoll `WSSPathLayer`
(`WSSPathLayer.swift`) [N]. Schleim erlaubt nur offene Pfade, hat eine eigene Region (`flowRegion`), eigene Vorlagen
(Gerade, Offener Bogen) und prüft jeden gezogenen Entwurf zusätzlich gegen die ganze Szene, weil die Pfadlänge die
Segmentzahl bestimmt [N]. Das Protokoll hat bisher **nur ein lesbares `region`**; ein Werkzeug, das Pfad *und* Region
gemeinsam ändert, bräuchte dort einen Schreibzugriff (für Schleim `flowRegion`) [N]/[S].

### 2.2 Notenlinien, Größen- und Tiefenverläufe

- **Notenlinien (Staff):** fünf Linien, Mittellinie folgt dem Pfad; Abstand und Dicke in logischen Einheiten, daher bei
  Regionsskalierung unverändert; Netz aus der Pfadunterteilung; höchstens 1,875 MiB Scheitelpunkte je Ebene [N].
- **Perspektive:** Faktor 10…200 % linear über die **normierte Bogenlänge** zwischen erstem und letztem Anker (nur offene
  Pfade, bei geschlossenen ausgesetzt); wirkt auf Notengröße sowie Linienabstand und -dicke [N].
- **Tiefenwechsel („Variante B“):** je Musiknoten- oder Schleim-Layer eine Zielbildebene (`depth.target`, über die
  `depthID` der Bildebene, nur sichtbare `sourceOver`-Bilder), Startseite und bis zu **8** Wechsel mit `position` in Prozent
  der Bogenlänge (streng aufsteigend, 0 < p < 100) und Seite `behind`/`inFront`. Die Seite wählt der **Notenmittelpunkt**;
  Linien nur mit `includesStaff`. Geschlossen gilt 100 % = 0 % [N].
- **Einziges Verdeckungsobjekt je Layer:** ein Layer kann nur *eine* Bildebene als Ziel haben. Ein Pfad hinter *zwei*
  getrennten Objekten braucht entweder ein gemeinsames Freisteller-Bild oder zwei Musiknoten-Layer [S].
- **Reihenfolge:** der Verdeckungsstoff kommt ausschließlich aus dem Alpha des Zielbildes (kein eigenes Silhouettenbild);
  Anwenderanleitung empfiehlt einen extern erzeugten Freisteller als PNG [N]. Wechselpunkte mitten in einer deckenden Fläche
  lassen Noten sprunghaft verschwinden [N].
- **Statische Arbeitsfläche:** zeigt Noten in Ruhe, aber mit denselben Tiefenwechseln, Reihenfolge, Perspektive und Linien
  wie die Wiedergabe; Effekte der Bildebenen sind dabei abgeschaltet. Die Aufbereitung (`WSSStaticComposition`) wird
  ausschließlich vom Editor benutzt [N].
- **Animierte Vorschau:** getrennt von der Arbeitsfläche, erhält Pfadentwürfe beim Ziehen mit höchstens ca. 30 Hz [N].

### 2.3 Canvas-Interaktion im Pfadbearbeitungsmodus (`WSSMusicNotesPathOverlay`, `WSSCanvasView`, `WSSMusicNotesPathEditing`)

- Der Pfad wird von einer eigenen Ansicht (`WSSMusicNotesPathOverlay`) **über** der Metal-Arbeitsfläche gezeichnet, ohne
  Klickfang (`hitTest` → `nil`). Sie zeigt nur den **ausgewählten, sichtbaren** Layer mit aktivem Pfad [N].
- Darstellung: türkise Linie mit schwarzem Hof (1,25 / 3 pt, im Bearbeitungsmodus 2 / 5 pt). Nur im Bearbeitungsmodus:
  Pfeil auf dem ersten (vorwärts) oder letzten (rückwärts) Segment in Fahrtrichtung, **Quadrat am Fahrtbeginn**, **oranger
  Punkt am Fahrtende** (nur offene Pfade), Anker als Punkte (ausgewählt weiß, größer), Griffe nur am ausgewählten Anker [N].
- Anker greifen: Trefferradius 8 pt (skaliert mit der Oberflächengröße); Ziehen verschiebt Anker samt beider Griffe, Griff
  einzeln; alles auf 0…1 der Region begrenzt (`clamp`) [N].
- **Doppelklick** auf ein Segment fügt einen Anker per Aufspaltung ein; **⌫/⌦** entfernt den gewählten Anker (nicht unter 2);
  **Escape** bricht eine laufende Geste ab oder verlässt den Modus; **Anker glätten** (einmalig, Winkelhalbierende, Griffe
  höchstens ein Drittel der Nachbarsehne) [N].
- Im Bearbeitungsmodus ist der Bewegungsrahmen nur eine **nicht bedienbare** blaue Führung; zum Verschieben oder Skalieren
  des Pfades muss der Modus verlassen werden („Pfadbearbeitung beenden“) [N].
- Außerhalb des Bearbeitungsmodus bewegt der Rahmen die ganze Kurve: Ziehen im Rahmen verschiebt, Kanten skalieren einen
  Maß, Ecken beide Maße **unabhängig** (Musiknoten-Regionen); kein Drehgriff (`allowsCanvasRotation` ist für Musiknoten
  `false`) [N].
- Magnetisches Ausrichten gilt nur für Bildebenen (Kommentar in `WSSCanvasSnapping.swift`) [N].
- Zoom über ⌘+, ⌘−, ⌘0, ⌘1; Verschieben der Ansicht mit gehaltener Leertaste [N].
- **Keine Mehrfachauswahl** von Ankern, kein Aufziehen eines Rahmens [N]. Ein neuer Anker kann nur *zwischen* zwei
  vorhandenen entstehen; das Ende eines offenen Pfades lässt sich nicht verlängern [N].

### 2.4 Undo und Redo

Eine Ziehgeste ist ein Undo-Schritt (`registerModelUndo`, Name „Pfad bearbeiten“); Escape stellt den Zustand wieder her;
strukturelle Aktionen (Einfügen, Entfernen, Glätten, Vorlage, Richtung, Offen/Geschlossen) laufen über `mutate` und sind je
ein Undo-Schritt; ungültige Entwürfe werden beim Ziehen verworfen (letzte gültige Kurve bleibt) [N]. Eine neue
Ganzpfad-Operation, die Pfad und Region gemeinsam ändert, kann denselben Weg nutzen, bräuchte aber eine Variante von
`changeMusicNotesPath`, die auch die Region schreibt [S].

### 2.5 Was fehlt – nach Ebene getrennt

| Lücke | Modell | Renderer | Bedienoberfläche |
|---|---|---|---|
| Pfad drehen / spiegeln | nein (Anker + Region neu berechnen) [S] | nein | **ja, fehlt** |
| Pfad verlängern am Ende | nein | nein | **ja, fehlt** |
| Zeichenstift / Klickpfad | nein | nein | **ja, fehlt** |
| Freihand | nein | nein | **ja, fehlt** |
| Ecke/Glatt umschalten, gekoppelte Griffe | nein (nur Positionen, kein Kopplungsfeld) | nein | **ja, fehlt** |
| Mehrfachauswahl von Ankern | nein | nein | **ja, fehlt** |
| Ganzer Pfad im Bearbeitungsmodus verschieben | nein | nein | **ja, fehlt** (Rahmen nur Führung) |
| Marken der Tiefenwechsel für Musiknoten | nein | nein | **ja, fehlt** (`WSSCanvasView` liest nur `WSSSlimeLayer.depth`) |
| Abschnitte vorne/hinten sichtbar gemacht | nein | nein | **ja, fehlt** |
| Wechselpunkt per Mausklick setzen | nein | nein | **ja, fehlt** (nur Zahlenfelder in Prozent) |
| Mehr als 16 Anker / 8 Tiefenwechsel | **Modellgrenze** | – | – |
| Pfad außerhalb der Region | **Modellgrenze** (0…1) | – | – |
| Tiefenwechsel an Geometriepunkte gebunden | **Modellentwurf** (Prozent der Bogenlänge) | – | – |
| Mehrere Verdeckungsbilder je Layer | **Modellgrenze** (ein `target`) | – | – |
| Referenzbild-Überlagerung ohne Szeneninhalt | nein | nein | **teilweise** (gewöhnliche Bildebene mit Deckkraft, siehe 7) |

## 3. Bewertung anhand der Anwendungsfälle (heutiger Stand)

Bewertung: ✔ gut machbar, ◐ machbar, aber mühsam oder unvollständig, ✘ nicht oder kaum machbar.

| Fall | Heute | Hauptgrund |
|---|---|---|
| A Spirale um einen Arm | ◐ | Es gibt nur Gerade und Ellipse. Eine offene Spirale entsteht aus vielen Doppelklicks und Ziehvorgängen (praktisch 8 bis 14 Anker, Anzahl der Windungen durch 16 Anker und 8 Tiefenwechsel begrenzt: eine Windung braucht zwei Wechsel, also höchstens rund 4 Windungen). Wechselpunkte nur als Zahl; die Wechsel sind nach dem Pfad rechenbar (je halbe Windung), aber nicht sichtbar. |
| B Pfad um rechteckigen/unregelmäßigen Gegenstand | ◐ | Ecken über zusammenfallende Griffe möglich, aber ohne „Ecke“-Schalter; Anker nur zwischen vorhandenen einfügbar. |
| C Frei geschwungenes Band, mehrere Richtungswechsel | ◐ | Funktioniert, aber jeder Richtungswechsel kostet einen Doppelklick und mehrere Ziehvorgänge; 16 Anker genügen. |
| D Teilweise hinter Person/Gegenstand | ◐ | Modell ausreichend (Tiefenwechsel mit Freisteller). Es fehlen: Marken für Musiknoten, Kennzeichnung der Abschnitte, Setzen der Wechselpunkte am Pfad statt per Prozentzahl. Der Freisteller muss extern entstehen. |
| E Perspektivisch unterschiedliche Breiten und Notengrößen | ✔ | Perspektive 10…200 % und Linienbreite mitgeführt; nur linear in Bogenlänge, keine Kurve (Annahme: für „Arm“ genügend). |
| F Nachbildung vorhandener Notenlinien einer Bildvorlage | ◐ | Mit einer Bildebene mit Deckkraft als Vorlage geht es, aber alles per Hand mit den Anker-Werkzeugen; keine Hilfen zum Nachzeichnen. |
| G Form stimmt, Lage/Größe/Ausrichtung nicht | ◐ | Verschieben und X/Y-Skalieren ✔ (Rahmen), Drehen und Spiegeln ✘, Moduswechsel nötig. |

## 4. Wirkung einer Ganzpfad-Änderung auf pfadgebundene Eigenschaften

Wichtig für P2b. Die Spalte „Bleibt gleich?“ gilt für den Entwurf, den Pfad als Daten in der Region neu zu schreiben. [S]

| Eigenschaft | Verschieben | Drehen | Spiegeln | Gleichmäßig skalieren | X/Y unabhängig |
|---|---|---|---|---|---|
| Ankerreihenfolge, Start, Ende, Richtung | gleich | gleich | gleich | gleich | gleich |
| Bogenlängen-Prozente (Tiefenwechsel, Perspektive) | gleich | gleich | gleich | gleich | **ändern sich entlang der Form** |
| Notengröße, Linienabstand und -dicke (Einheiten) | gleich | gleich | gleich | gleich | gleich |
| Gewicht des Größendeckels (48 % der kleineren Regionsseite) | gleich | **abhängig von der neuen Region** | gleich | **ändert sich** | **ändert sich** |
| Pfadlänge und damit Periode (Geschwindigkeit in Einheiten/s) | gleich | gleich | gleich | ändert sich | ändert sich |
| Schleim: Segmentzahl über Pfadlänge | gleich | gleich | gleich | **kann Szene ungültig machen** | **kann Szene ungültig machen** |
| Anker/Griffe müssen in 0…1 der Region liegen | gleich | Region muss vergrößert werden | gleich | gleich | gleich |
| Notenausrichtung am Pfad (`alignToPath`, Einzelsymbol) | gleich | folgt mit | **Orientierung der Tangente spiegelt**, Symbol nicht | gleich | gleich |

Folgerungen: (1) Starre Bewegungen (Verschieben, Drehen, Spiegeln, gleichmäßig Skalieren) verändern *keine* Tiefenwechsel
oder Perspektiven. (2) Ungleichmäßiges Skalieren verschiebt die Wechselpunkte entlang der Form; dieses Verhalten besteht schon
heute beim Skalieren des Rahmens und ist bisher nirgends dokumentiert oder hervorgehoben [N]. (3) Ein Drehwerkzeug muss die
Region so anpassen, dass sie alle gedrehten Anker *und* Griffe enthält, und dabei die Regionsgrenzen (8192 / 32 Mi) und den
Größendeckel beachten [S].

## 5. Ansätze zur Formerstellung

### 5.1 A – Grundformgenerator (Spirale, eckige Spirale, Kreis/Ellipse, Welle, Polygonzug)

- **Ergebnis:** gewöhnliche Anker (kein neues Format) [S].
- **Nachträgliche Anpassbarkeit:** hoch, wenn der Generator die Anker ordentlich verteilt (je 90° bis 120° ein Anker). Der
  Fehler eines einzelnen Bézier-Segments für einen Kreisbogen beträgt (Hilfsrechnung) bei 90° 0,027 %, bei 120° 0,15 %, bei
  180° 1,8 % des Radius. Mit 16 Ankern ergeben sich bei 4 Ankern je Windung rund 3,75 Windungen, bei 3 je Windung rund 5, bei 2
  je Windung rund 7 (mit sichtbarem Radiusfehler) [S].
- **Unregelmäßige Objekte:** Ein Generator beschreibt ein *ideales* Objekt. Ein gekrümmter Arm mit wechselnder Breite führt
  entweder zu vielen Parametern (Achsenkurve, Breite am Anfang und Ende, Windungszahl, Phasenlage) oder zu einem Ergebnis, das
  ohnehin von Hand nachgezogen werden muss. Sinnvoll ist er daher vor allem als *Vorlage* mit wenigen Parametern. [S]
- **Tiefenwechsel:** Das eigentliche Aufwandsargument für Spiralen sind nicht die Anker, sondern die zwei Wechsel je Windung
  samt Wechselpunkten. Ein Generator könnte sie mit erzeugen, würde damit aber Tiefenmodell und Pfadmodell koppeln (siehe
  5.5). [S]
- **Aufwand [A]:** klein bis mittel für Anker einer Spirale (geschlossene Formel, Dialog mit 4 bis 6 Parametern), mittel mit
  Tiefenwechseln. Beides ohne Format- oder Rendereränderung.
- **Risiko:** mittel für die Bedienung (viele Parameter, Erwartung „passt auf jeden Arm“), gering technisch.

### 5.2 B – Freihandzeichnen mit Kurvenanpassung

Vorgehen: Mausverlauf aufnehmen, grob ausdünnen, mit Kurvenanpassung (Schneider-Verfahren) in kubische Bézier-Segmente
umrechnen, Anfang und Ende exakt behalten, Ecken erkennen und als harte Anker setzen, Ergebnis als gewöhnlichen Pfad einsetzen
(ein Undo-Schritt). [S]

Hilfsrechnung (synthetisch, Mausschritt 4 px, Arbeitsfläche 1920 × 1080, Handjitter ca. 1,5 px tiefpassgefiltert, Schneider-
Anpassung; Anzahl der Bézier-Segmente = Anker − 1) [A]:

| Verlauf | Toleranz 2 px | 4 px | 8 px | 16 px |
|---|---|---|---|---|
| Spirale, 2 Windungen, ca. 470 Abtastpunkte | 30 | 16 | 7 | 7 |
| Spirale, 3 Windungen, ca. 550 Punkte | 24 | 13 | 11 | 7 |
| Spirale, 5 Windungen, ca. 720 Punkte | 43 | 26 | 17 | 14 |
| frei geschwungene S-Linie mit 3 Richtungswechseln, ca. 550 Punkte | 5 | 4 | 4 | 3 |

Lesart: Einfache geschwungene Verläufe (Fall C) kommen mit 4 bis 6 Ankern aus. Windungsreiche Verläufe (Fall A) überschreiten
mit engen Toleranzen **sofort das Limit von 16 Ankern** (15 Segmente). Ein Freihandwerkzeug muss die Toleranz deshalb
**automatisch hochsuchen, bis höchstens 16 Anker** entstehen, und dem Nutzer sagen, wenn dafür die Genauigkeit sinkt. [S]

- **Glättung/Vereinfachung:** Abstandsfilter vor der Anpassung; Toleranz in Bildschirmpunkten, damit verschiedene Zoomstufen
  gleich wirken (analog zur vorhandenen Trefferlogik in Bildschirmpunkten). [S]
- **Erhalt wichtiger Richtungswechsel und bewusst gezeichneter Ecken:** über Winkelschwelle der Tangente; Ecken bekommen
  zusammenfallende Griffe (im Modell schon möglich). Die Kurvenanpassung teilt ohnehin an der größten Abweichung. [S]
- **Anfang und Ende:** werden als erste und letzte Anker fest übernommen. [S]
- **Zoomstufen:** Aufnahme in Szeneneinheiten, Toleranz in Bildschirmpunkten umgerechnet in Szeneneinheiten, so dass
  Heranzoomen feinere Anpassung bedeutet. [S]
- **Grenzen:** alle Punkte müssen in die Region fallen (sonst Region vergrößern oder Eingabe abweisen); Selbstkreuzungen sind
  erlaubt; Mindestabstand 0,01 Einheiten und Tabellenbudget sind für Mausdaten kein praktisches Problem, werden aber durch
  `prepare` ohnehin geprüft. [S]
- **Aufwand [A]:** mittel (neue Canvas-Geste, Anpassungsalgorithmus mit Tests, Hinweis „Genauigkeit reduziert“).
- **Risiko:** gering bis mittel; Qualität schwankt je nach Handführung, deshalb Nacharbeit mit den vorhandenen Griffen
  einplanen.

### 5.3 C – Punktweises Zeichnen (Zeichenstift)

- **Verhalten:** Klick = Eckanker (Griffe zusammenfallend); Klick und Ziehen = glatter Anker (Griffe symmetrisch); Klick auf
  den ersten Anker schließt (nur Musiknoten); Verlängern am Ende; Escape bricht ab. [S]
- **Unterschied zum Bestand:** Heute entsteht ein Pfad aus einer Vorlage durch *Teilen* und Verschieben. Der Stift erzeugt
  Anker dort, wo man hinzeigt, und löst die Kernlücke „Ende verlängern“. Für Fälle B und C ist das der größte Gewinn an
  Bedienbarkeit je Aufwand. [S]
- **Wiederverwendbar:** Hit-Test, Entwurfsprüfung, Undo-Pfad (`changeMusicNotesPath`), Region-Umrechnung des Overlays
  (`viewport(regionPoint:)`). Neu: Zeichenmodus mit Vorschau des nächsten Segments, Griff-Ziehen beim Klicken, Modus-Wechsel
  im Canvas. [S]
- **Aufwand [A]:** mittel. **Risiko:** gering (rein UI, ungültige Entwürfe werden schon heute verworfen).

### 5.4 D – Kombination kleinerer Hilfsmittel

Eine Kombination aus Stift (5.3), Ganzpfad-Transformation (6), Ecke/Glatt-Umschalter, Verlängern und den
Verdeckungshilfen (7) deckt die Fälle A bis G ohne Generator ab, weil jeder einzelne Schritt klein und prüfbar ist und alle
Ergebnisse gewöhnliche Pfaddaten sind. Eine Spirale entsteht dann als Freihandlinie *um* den Arm (Fall A, Abschnitt 5.2)
oder als Ellipse, die mit „Verlängern“ und Verschieben zur Spirale wird. Zusätzlich sinnvoll und klein:

- **Pfad kopieren/einfügen** zwischen Layern (auch Musiknoten ↔ Schleim, mit Prüfung offen/geschlossen): erlaubt, eine
  gelungene Form für Noten *und* Schleim zu verwenden. Wiederverwendbar über `WSSPathLayer`. [S]
- **Pfad umkehren** (Anfang/Ende tauschen) – heute nur über `direction`, das die Anker nicht umsortiert und damit auch
  Perspektive und Tiefenmarken *nicht* vertauscht; ein echtes „Anker-Reihenfolge umkehren“ ist eine kleine Datenoperation. [S]
- **Anker ein-/ausschalten als Ecke bzw. glatt** (Umschalter statt nur „Anker glätten“). [S]

### 5.5 Weitere erwogene Ansätze

- **Pfad aus Bildvorlage nachzeichnen (Hilfslinien):** setzt Bilderkennung voraus; ausgeschlossen (Abgrenzung). Nicht
  untersucht.
- **Tiefenwechsel an Geometriepunkte binden** (statt Bogenlängenprozent): würde das Verhalten bei Ankerverschiebung und
  X/Y-Skalierung robust machen, ist aber eine Modell- und Formatänderung und deshalb nicht empfohlen. [S]
- **Wechselpunkte mit dem Mauszeiger setzen und ziehen** (Klick auf den Pfad setzt Wechsel; Ziehen der Marke): reine
  Bedienung, schreibt die vorhandene Prozentzahl; Umrechnung Bildschirmpunkt → Bogenlängenprozent über die schon vorhandene
  Tabelle (`depthMarkPoints` rechnet die Gegenrichtung). Wirkt für A, D und F. [S]
- **Mehrfachauswahl und Rahmenauswahl von Ankern:** erlaubt lokale Formänderung („mehrere Anker verschieben“, „Bereich
  weicher machen“); eher später. [A]

## 6. Bearbeitung vollständiger Pfade

**Vorhandene Mittel:** Rahmen der Region verschiebt und skaliert (Kante: ein Maß; Ecke: beide Maße unabhängig) außerhalb des
Pfadbearbeitungsmodus [N]. Die Region ist eine Hülle um den Pfad; sie kann größer als der Pfad sein [N].

**Was fehlt:** Drehen, Spiegeln, „Pfad an seine Hülle anpassen“, Skalieren um den Pfadmittelpunkt, Zahleneingaben für diese
Operationen und das Arbeiten *im* Bearbeitungsmodus [N]/[S].

**Entwurf [S]:** Eine Transformation ist eine reine Funktion `T` auf alle Ankerpositionen **und** Griffe in Canvas-Einheiten
(Anker/Griffe sind normiert; Umrechnung mit der Regionsgröße). Das Ergebnis wird in eine neue Region eingepasst:
Hüllrechteck aller transformierten Punkte plus bisheriger Rand, danach Renormierung auf 0…1. Dies ist immer ein *gültiger
gewöhnlicher Pfad* im bestehenden Format. Bedienung: Befehle in einem Menü (zum Beispiel „Pfad transformieren ▸ 90° links,
90° rechts, Horizontal spiegeln, Vertikal spiegeln, Drehen um …°“) mit Zahlenfeld für Winkel, Skalierungsfaktoren und
Verschiebung, jeweils ein Undo-Schritt. Optional später: Drehgriff am Rahmen (der Rahmen ist heute achsenparallel; eine echte
Drehung des Rahmens braucht entweder ein Feld im Modell oder die Neuberechnung des Hüllrechtecks bei jedem Zug, deshalb nicht
empfohlen). Wiederverwendbar: `WSSPathLayer`, `changePath`-Muster, Undo, Pfadvalidierung (`prepare`). Neu: Schreibzugriff auf
die Region im Protokoll, Hüllen- und Renormierungsfunktion, Prüfung der Regionsgrenzen.

**Schutz der übrigen Eigenschaften:** starre Operationen ändern Tiefenwechsel, Perspektive, Linien, Geschwindigkeit nicht
(Abschnitt 4). Bei X/Y-Skalierung weist das Werkzeug darauf hin, dass sich Wechselpunkte entlang der Form verschieben
(oder rechnet sie optional so um, dass sie an derselben Stelle der Form bleiben – das kann ohne Modelländerung aus der
Stützentabelle geschehen, ist aber zusätzlicher Aufwand [A]). Der Größendeckel (48 %) kann die gezeichnete Notengröße ändern,
wenn die Region kleiner wird; das Werkzeug sollte die Region nie kleiner als nötig machen. Schleim prüft zusätzlich die
Szene; ein ungültiges Ergebnis wird abgewiesen, der Layer bleibt unverändert (bestehendes Muster). [S]

**Lokale Formanpassung:** (a) Mehrfachauswahl von Ankern und gemeinsames Verschieben, (b) proportionales Bearbeiten (Anker in
der Nähe ziehen mit), (c) Glätten des ganzen Pfades. Sinnvoll, aber nicht zuerst. [A]

## 7. Verdeckte Pfadabschnitte und räumliche Zuordnung

### 7.1 Tatsächliches Verhalten des Editors

- Die Linie des gewählten Layers ist **immer vollständig sichtbar**, auch in Abschnitten, in denen die Noten hinter einem Bild
  verschwinden, weil die Linie in einer Ansicht über der Metal-Arbeitsfläche liegt [N].
- Die Noten selbst erscheinen in der statischen Arbeitsfläche in Ruhe und mit den echten Tiefenwechseln; verdeckte Noten sind
  also tatsächlich nicht zu sehen. Eine „Röntgenansicht“ gibt es nicht [N].
- **Anfang/Ende/Richtung** nur im Bearbeitungsmodus; bei bloßer Auswahl nur die Linie [N].
- **Tiefenwechsel:** Zahlenfelder in Prozent; gelbe, nummerierte Marken auf dem Pfad **nur für Schleim** [N].
- **Seite vorne/hinten:** nur über Auswahlfelder im Inspektor, nicht auf dem Pfad [N].

Es lösen also schon teilweise: die immer sichtbare Linie; die Notenansicht mit echter Verdeckung (zeigt, *wo* Noten
tatsächlich ausgeblendet sind). Nicht gelöst: Zuordnung Wechselpunkt ↔ Stelle am Pfad (bei Musiknoten), Kennzeichnung der
Abschnitte, deutliche Start-/Endmarken außerhalb des Bearbeitungsmodus. [N]

### 7.2 Mögliche Hilfsmittel (nur Bearbeitung, kein Desktopbetrieb)

Alle folgenden Hilfen leben im Overlay oder im Inspektor oder im statischen Editor-Modell; keine betrifft Renderer,
Szenenformat oder Desktopwiedergabe (`WSSStaticComposition` und das Overlay sind nur im Editor in Verwendung) [N].

1. **Marken der Tiefenwechsel auch für Musiknoten** (gelbe nummerierte Striche, vorhandener Code in `drawDepthMarks`; die
   Auswertung `(layer as? WSSSlimeLayer)?.depth` müsste auf `WSSMusicNotesLayer.depth` erweitert werden). [S]
2. **Abschnitte kennzeichnen, nicht nur färben:** Abschnitt „vorne“ durchgezogen, Abschnitt „hinten“ gestrichelt oder
   punktiert, zusätzlich Beschriftung am Rand des Abschnitts („hinter“/„vor“). Nur Form und Text, damit die Unterscheidung
   nicht an Farbe oder räumlichem Sehen hängt. Berechnung aus Tiefenkonfiguration und Stützentabelle (vorhanden). [S]
3. **Beschriftete Endpunkte:** „Start“ und „Ende“ als Text am Quadrat bzw. Punkt, auch ohne Bearbeitungsmodus bei
   ausgewähltem Layer; Pfeile in regelmäßigen Abständen statt nur ein Pfeil. [S]
4. **Abschnittsliste im Inspektor:** „1 – 0 bis 38 %: hinter Bild X; 2 – 38 bis 71 %: vor Bild X …“, jeweils mit Klick, der
   Abschnitt am Pfad hervorhebt. Textlich zugänglich für VoiceOver. [S]
5. **Temporäre Bearbeitungsansicht „Tiefe ignorieren“:** Schalter, der in der statischen Aufbereitung die Tiefenkonfiguration
   der Noten wegnimmt (`notes.depth = nil`, derselbe Mechanismus, mit dem `WSSStaticComposition` bereits Geschwindigkeit
   abschaltet), so dass alle Noten sichtbar sind; die gespeicherte Szene und die Wiedergabe bleiben unverändert. Alternativ
   „Zielbild halbtransparent“. Zustand nur in der Sitzung. [S]
6. **Wechselpunkt am Pfad setzen und ziehen** (siehe 5.5): Klick auf die Linie (zum Beispiel mit Modifikator) setzt einen
   Wechsel an dieser Stelle, Ziehen der Marke verschiebt ihn, Undo wie beim Zahlenfeld. [S]

Zugänglichkeit [A]: Es ist **nicht geprüft**, ob das Overlay für VoiceOver sichtbar ist (gezeichnete Ansicht ohne
Barrierefreiheitselemente, Test-Kennung `wss.musicNotes.pathOutline` vorhanden); die Abschnittsliste im Inspektor (4) wäre
die zugängliche Entsprechung und deshalb das wichtigste Hilfsmittel für eingeschränktes räumliches Sehen.

### 7.3 Grenzen

Keine echte 3D-Szene: die Reihenfolge ergibt sich nur aus dem Alpha des Zielbildes und den Wechselpunkten. Ein Pfad hinter
zwei getrennten Objekten braucht ein gemeinsames Freistellerbild (extern erzeugt) oder zwei Layer. Ein Freisteller aus dem
Hintergrundbild selbst kann in Wupsy nicht erzeugt werden (kein Maskenwerkzeug für Bildebenen gefunden; nicht vollständig
geprüft). [A]

## 8. Vorlagen und externe Pfaderstellung

### 8.1 Arbeitsablauf „Vorlagenbild → bereinigtes Bild“

**Eignung des bestehenden Editors:**

- Das annotierte Bild kann als normale Bildebene unter den Effekten liegen; Pfade werden darüber gezeichnet; die Overlay-Linie
  liegt über allem [N].
- **Austausch des Bildes:** „Bild ersetzen…“ (`chooseImage(replacing:)`) ersetzt nur Asset und Bilddefinition des
  vorhandenen Layers; Transformation, Name, Effekte, Deckkraft, Sichtbarkeit, `depthID` und damit alle Tiefenziele und alle
  Pfadlayer bleiben erhalten; eine Verknüpfung auf Blasenbilder wird mit umgehängt [N]. Das Ergebnis ist ein
  Undo-Schritt („Bild ersetzen“) [N].
- **Ungeprüft/offen:** Die Transformationsgröße wird nicht an das neue Seitenverhältnis angepasst; das bereinigte Bild sollte
  deshalb dieselbe Pixelgröße haben, sonst entsteht Verzerrung. Nicht am laufenden Produkt geprüft. [A]
- **Temporäre Referenz:** Eine zweite Bildebene mit der Vorlage und der Deckkraft-Regelung ist möglich; im Pfad-
  Bearbeitungsmodus gehen Klicks nicht an Bilder (Hit-Test liefert dort `nil`), so dass eine Referenzebene obenauf das
  Zeichnen nicht stört [N]. Nachteile: sie ist normaler Szeneninhalt (wird gespeichert, belastet Speicher- und
  Ebenenbudget von 128 Layern, ändert Rendereinstellungen und Bildeffekte), und die Ebene muss vor dem Sichern manuell
  gelöscht oder versteckt werden; ein versteckter Layer bleibt in Projekt und Backup [N].
- **Alternative [A]:** ein *sitzungsbezogenes* Referenzbild nur im Editor (nicht im Szenenmodell, nicht gespeichert), mit
  Deckkraftregler und Position am Canvas. Es erzeugt keinen Szeneninhalt, bräuchte aber eine neue Editoransicht und eine
  Entscheidung zur Bildverwaltung (Import, Speicher, Verlust bei Schließen). Nicht notwendig, solange der Weg über die
  Bildebene mit „Bild ersetzen“ ausreicht; zuerst dokumentieren und die Praxis abwarten.

### 8.2 Konzeptionell: externes Werkzeug oder KI-Agent liefert Pfaddaten

Nur konzeptionell, nichts davon wird umgesetzt, und Wupsy bleibt ohne Agent voll nutzbar.

- **Datenstruktur:** vorhanden und strikt (`path`-Objekt mit `enabled`, `closed`, `direction`, `anchors[2…16]` mit
  `position`/`incoming`/`outgoing`, alle 0…1 relativ zur Region; unbekannte Felder und `null` werden abgewiesen). Der Leser
  `WSSMusicNotesPath.init(from:)` prüft Anzahl und Koordinaten, `prepare(in:)` prüft Mindestabstand, Unterteilung und
  Tabellenbudget [N].
- **Koordinatenformat:** normiert, Ursprung **links unten**; Bildkoordinaten (oben links) brauchen eine Spiegelung der y-Achse
  und die Division durch Regionsbreite/-höhe (`x_norm = (px − region.x) / region.width`, `y_norm = (region.y + region.height −
  py_top_origin) / region.height` in Canvas-Einheiten, nach Umrechnung der Pixel in Canvas-Einheiten). [S]
- **Szenengrenzen:** Region ±1.000.000 Ursprung, 1…8192, Fläche ≤ 32 Mi; maximal 8 Musiknoten-Layer und 512 Noten je Szene;
  höchstens 16 Anker; Schleim zusätzlich Szenenprüfung [N].
- **Tiefeninformation:** `depth` mit `target` (UUID des Bildes, nicht der Name), `start`, `changes[≤8]` in Prozent der
  Bogenlänge; das Ziel braucht eine `depthID` in der Bildebene [N]. Ein externes Werkzeug müsste Prozent aus Bogenlänge
  berechnen – die Berechnung ist Wupsy-spezifisch (adaptive Unterteilung) und sollte besser in Wupsy erfolgen. [S]
- **Heute mögliche Übernahme:** ein Projektordner oder eine `.wss.json` (Beispiel: `Test-Wallpaper/WSS-Music-Notes-Paths/`
  mit dem Testfixture) wird als *neues* Wallpaper importiert; es gibt **keine** Funktion, Pfaddaten in eine *bestehende*
  Szene einzufügen. Ein manuelles Zusammenführen von Manifest-Dateien wäre fehleranfällig und umgeht das Undo des Editors. [N]
- **Sichere Übernahme (Konzept):** ein Editor-Befehl „Pfad aus Zwischenablage einfügen“, der JSON vom *vorhandenen* Pfadformat
  (nur das `path`-Objekt, optional `depth.changes`) mit dem **vorhandenen Dekoder** liest, gegen die Region der gewählten
  Ebene prüft und als **ein Undo-Schritt** einsetzt; Fehler erscheinen mit den vorhandenen Meldungen. Derselbe Befehl dient
  auch dem Kopieren zwischen Layern (5.4), das heißt kein agentenspezifischer Pfad im Produkt. Nicht empfohlen vor P2a bis P2c.
  [S]

## 9. Architektur und Ressourcen je Ansatz

| Ansatz | Wiederverwendung | Modelländerung | Formatänderung | Rendereränderung | Zusatzressourcen im Editor | Statische Szenen | Animierte Vorschau | Desktopbetrieb | Kompatibilität alter Wallpaper |
|---|---|---|---|---|---|---|---|---|---|
| P2a Verdeckungshilfen (Marken, Abschnittsdarstellung, beschriftete Enden, Abschnittsliste) | Overlay, `depthMarkPoints`, Stützentabelle | keine | keine | keine | Overlay-Zeichnung, kleine Tabellenberechnung | keine | keine | **keine** | vollständig |
| P2a „Tiefe ignorieren“ | `WSSStaticComposition.model` | keine (Sitzungsschalter) | keine | keine | Neuaufbau der statischen Ressourcen beim Umschalten | nur Editoransicht | keine | **keine** | vollständig |
| P2b Ganzpfad-Transformation | `WSSPathLayer`, `changePath`, `prepare`, Undo | keine (Region-Schreibzugriff im Protokoll) | keine | keine | Berechnung einmalig | Ergebnis gewöhnliche Region + Pfad | keine | **keine** | vollständig; Ergebnis liest jeder Leser, der den Pfad kennt |
| P2c Zeichenstift | Hit-Test, `insertAnchor`, Entwurfsprüfung, Undo | keine | keine | keine | Overlay-Vorschau des nächsten Segments | keine | keine | **keine** | vollständig |
| P2d Freihand + Anpassung | `prepare` als Prüfung, Overlay | keine | keine | keine | Punktliste bis Loslassen | keine | keine | **keine** | vollständig |
| Generator Spirale/Vorlagen | Vorlagenmenü (`EditorTemplate`) | keine (Parameter nur im Dialog) | keine | keine | keine | keine | keine | **keine** | vollständig |
| Sitzungsreferenzbild | – | keine | keine | keine | zusätzliche Bildtextur im Editor | keine | keine | **keine** | vollständig |
| Externe Pfaddaten einfügen | Dekoder, `prepare`, Undo | keine | keine | keine | keine | keine | keine | **keine** | vollständig |
| Tiefenwechsel an Geometrie binden (abgelehnt) | – | **ja** | **ja (additiv)** | **ja** | – | – | – | ja | neue Felder; ältere Leser lehnen ab |

Alle empfohlenen Ansätze erzeugen oder verändern ausschließlich gewöhnliche Pfaddaten und Hilfsdarstellungen des Editors;
die Wiedergabe sieht keine Unterschiede. Hinweis: Zusätzliche Menüeinträge und Strings sind DE und EN zu lokalisieren
(Projektregel). Die Handbuch- und Anleitungstexte (`docs/anleitungen/MUSIC-NOTES.md`, `SLIME.md`) wären mit anzupassen.

## 10. Vergleich

Bewertung 1 (schwach) bis 5 (stark); Aufwand und Risiko: niedriger ist besser. Alle Zahlen sind Einschätzungen [A], gestützt
auf die Befunde der Abschnitte 2 bis 9.

| Kriterium | A Generator | B Freihand | C Zeichenstift | D1 Ganzpfad-Transformation | D2 Verdeckungshilfen | D3 Pfad kopieren/einfügen |
|---|---|---|---|---|---|---|
| Gestalterische Flexibilität | 2 | 5 | 4 | 3 | – | 3 |
| Bedienbarkeit | 3 | 4 (nach Nacharbeit 3) | 4 | 4 | 5 | 4 |
| Präzision | 4 | 2 | 4 | 5 | – | 5 |
| Eignung für unregelmäßige Formen | 1 | 4 | 4 | 2 | – | 1 |
| Eignung für verdeckte Abschnitte | 2 (nur mit Tiefenwechseln) | 2 | 2 | 1 | 5 | 1 |
| Implementierungsaufwand (niedriger besser) | mittel | mittel | mittel | klein bis mittel | klein | klein |
| Technisches Risiko | gering | gering bis mittel | gering | gering bis mittel (Regionsgrenzen, Schleim) | gering | gering |
| Ressourcenbedarf Desktop | 0 | 0 | 0 | 0 | 0 | 0 |
| Wiederverwendbarkeit (Schleim mit nutzen) | hoch | hoch | hoch | hoch | mittel (Schleim hat Marken) | hoch |
| Kompatibilität | vollständig | vollständig | vollständig | vollständig | vollständig | vollständig |

Bewertung je Anwendungsfall nach Umsetzung [S]: A ◐→✔ mit D1+C+B und D2 (Tiefenwechsel bleiben von Hand, aber sichtbar und
setzbar); B ✔ mit C; C ✔ mit C/B; D ✔ mit D2; E ✔ schon heute; F ◐ (Referenzebene, C/B); G ✔ mit D1.

## 11. Empfohlene Reihenfolge kleiner, unabhängig prüfbarer Schritte

Nur Vorschläge; jeder Schritt braucht einen eigenen Auftrag und die Freigabe des Projektverantwortlichen.

| Schritt | Inhalt | Warum zuerst | Aufwand [A] | Risiko [A] |
|---|---|---|---|---|
| **P2a** | Verdeckungshilfen: Marken für Musiknoten, Abschnittsdarstellung (durchgezogen/gestrichelt) mit Text, beschriftete Start-/Endmarken auch ohne Bearbeitungsmodus, Abschnittsliste im Inspektor; optional „Tiefe ignorieren“ | löst das konkrete Bedienproblem (Abschnitt 6 der Aufgabe) ohne Modell und Format; hilft Fall D, A und F; zugänglich | klein bis mittel | gering |
| **P2b** | Ganzpfad-Transformation: Drehen, Spiegeln, Skalieren (gleichmäßig und X/Y), Verschieben mit Zahlenfeldern, Hinweis zu Wechselpunkten bei X/Y; Reihenfolge der Anker umkehren | Fall G, danach Wiederverwendbarkeit gelungener Formen | klein bis mittel | gering bis mittel |
| **P2c** | Zeichenstift: Klick/Klick-Ziehen, Verlängern am Ende, Ecke/glatt umschalten, optional gekoppelte Griffe; Wechselpunkt per Klick am Pfad setzen | Fälle B, C und Teile von A; größter Bedienkomfort je Aufwand | mittel | gering |
| **P2d** | Freihand mit Kurvenanpassung, automatische Toleranz bis höchstens 16 Anker, Ecken erkennen, Hinweis „Genauigkeit reduziert“ | Fälle A und C schnell; baut auf C auf | mittel | gering bis mittel |
| **P2e** | Pfad kopieren/einfügen (auch Zwischenablage-JSON im vorhandenen Format) und dokumentierter Ablauf „Vorlagenbild → Bild ersetzen“ in den Anleitungen; Sitzungsreferenz nur bei nachgewiesenem Bedarf | Wiederverwendung, Brücke für externe Werkzeuge ohne eigene Schnittstelle | klein | gering |
| **P2f** | Spiralvorlage im Vorlagenmenü (eine Parametergruppe) – **erst, wenn P2a bis P2d nicht genügen** | ein Generator liefert nur eine Vorlage; die Abdeckung unregelmäßiger Formen leisten Freihand, Stift und Transformation | klein bis mittel | gering |

**Spiralgenerator:** Ich rate davon ab, ihn *zuerst* zu bauen. Er deckt nur Fall A in seiner idealisierten Form ab, löst
das Verdeckungsproblem nicht und verlangt zusätzliche Parameter, die ein unregelmäßiger Arm doch wieder von Hand korrigiert.
Er wird zur kleinen Vorlage (P2f), wenn die Praxis zeigt, dass Freihand und Stift für Spiralen zu mühsam sind.

## 12. Beobachtungen und Dokumentationsbefunde (nicht korrigiert)

1. **Marken fehlen für Musiknoten:** `WSSCanvasView.updateMusicNotesPath` liest nur `WSSSlimeLayer.depth`; der Schleim-Vertrag
   bestätigt ausdrücklich, dass Musiknoten diese Marken nicht haben. In `docs/FUTURE-IDEAS.md`/Projektnotiz wird die Marke
   teils als „gemeinsam“ geführt – das gilt nicht für die Marken. Kein Fehler, aber ein dokumentarisches Missverständnis.
2. **Moduswechsel für Verschieben/Skalieren:** im Pfadbearbeitungsmodus ist der Rahmen nur Führung (dokumentiert), sinnvoll
   nur als Beobachtung.
3. **Wechselpunkte hängen an Prozent der Bogenlänge:** Verschieben eines Ankers oder X/Y-Skalierung verändert die Lage der
   Wechsel entlang der Form; im Handbuch nicht erwähnt. Prüfen, ob ein Satz in den Anleitungen genügt.
4. **Pfad liegt außerhalb der Region:** nicht möglich; Pfad und Griffe werden auf 0…1 begrenzt (bewusste Modellgrenze).
5. **Ersetzen des Bildes:** Seitenverhältnis wird nicht angepasst (Beobachtung aus dem Code, nicht am Produkt geprüft).
6. Kein Produktfehler im engeren Sinn festgestellt.

## 13. Offene technische Fragen

1. Ist das Pfad-Overlay für VoiceOver nutzbar (gezeichnete Ansicht ohne Barrierefreiheitselemente)? Antwort entscheidet über
   die Gewichtung der Abschnittsliste im Inspektor. Unbestätigt.
2. Wie wirkt eine Rotation auf den Größendeckel der Noten (48 % der kleineren Regionsseite), wenn die Hüllregion schmal wird?
   Vorschlag: Hülle nie kleiner machen als die bisherige Region in der kleineren Seite. Ungeprüft.
3. Soll die Wechselpunkt-Umrechnung bei X/Y-Skalierung automatisch geschehen oder nur als Hinweis? Bedienentscheidung.
4. Soll „Anker-Reihenfolge umkehren“ auch Tiefenwechsel und Perspektive vertauschen (Prozentwerte spiegeln: p → 100−p, Start
   und Ende)? Das Modell erlaubt es als Datenoperation; Verhalten entscheiden.
5. Wie verhält sich das Bearbeitungsmodus-Overlay bei sehr großen Regionen (größer als die Arbeitsfläche) mit Ankern außerhalb
   des sichtbaren Bildes? Nicht geprüft.
6. Reicht der Weg über Bildebene + „Bild ersetzen“ für Fall F, oder wird ein sitzungsbezogenes Referenzbild gebraucht?
   Hängt von der Praxis mit P2a bis P2c ab.
7. Qualität der Freihandanpassung am echten Mausverlauf (Abschnitt 5.2 ist synthetisch): Prototyp erst nach Freigabe.

## 14. Abgrenzung dieses Auftrags

Es wurden nur Dokumentation und Quelltext gelesen und eine kurze numerische Hilfsrechnung außerhalb des Repositorys
ausgeführt. Nicht geändert: Produktcode, Szenenformat, Renderer, `PROJECT.md`, Version. Nicht ausgeführt: Build, Tests, VM,
CI, Messungen. Kein Commit, kein Push. Die einzige neue Datei im Repository ist dieser Bericht.
