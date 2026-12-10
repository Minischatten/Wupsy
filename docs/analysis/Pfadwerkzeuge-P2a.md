# Pfadwerkzeuge P2a – Verbesserte Pfadvisualisierung und räumliche Zuordnung (0.10.0)

Stand: 2026-12-10, Ausgangscommit `1674bd9`. Umsetzung nach Abschnitt 11 (P2a) der
[Analyse P1](Pfadwerkzeuge-P1.md). Manuell geprüft und funktional abgenommen (2026-12-10).

## 1. Umgesetzte Bearbeitungshilfen

Alle Hilfen erscheinen nur auf der statischen Arbeitsfläche beim ausgewählten, sichtbaren Layer mit aktivem Pfad.

- **Tiefenwechselmarken auch für Musiknoten:** nummerierte gelbe Striche an der normierten Bogenlänge ab dem
  ersten Anker. Die Nummern entsprechen **Wechsel 1…8** im Inspektor.
- **Abschnitte:** vor dem Zielbild durchgezogen, dahinter gestrichelt (Linie und dunkler Hof gemeinsam). Nur bei
  *wirksamer* Tiefenkonfiguration. Ist das Ziel ausgeblendet oder fehlt es, bleiben die Marken, die Linie bleibt
  durchgezogen.
- **Start und Ende:** beschriftet („Start“/„Ende“, englisch „Start“/„End“), schon bei bloßer Auswahl. Bei
  Richtung Rückwärts tauschen sie die Enden. Geschlossene Pfade haben nur „Start“ (am ersten Anker).
- **Richtungspfeile:** gefüllte Dreiecke, einer je 160 Bildschirmpunkte, höchstens acht, keine unter 24 Punkten.
- **Inspektor:** je Wechsel eine Überschrift „Wechsel n“ mit dem Abschnitt in Worten („Abschnitt 20–40 %: Hinter
  dem Bildlayer“), ebenso für den Anfangsabschnitt; Legende zur Linienart; bei offenem Pfad mit Richtung
  Rückwärts der Hinweis, dass 0 % am Ende der Bewegung liegt.
- **Hervorhebung:** Fokus im Positionsfeld, Wahl in der Seitenauswahl, Klick auf die Überschrift oder
  „Wechselpunkt hinzufügen“ hebt die Marke hervor (längerer Strich, gefüllte Nummer mit Ring). Ein zweiter
  Klick auf die Überschrift hebt die Hervorhebung auf.

## 2. Wiederverwendete Komponenten

`WSSMusicNotesPathOverlay` mit `depthMarkPoints`; die Stützentabelle (`prepare`) für die Marken; die adaptive
Unterteilung (`staffCenterline`, dieselbe wie in der Wiedergabe) für Abschnitte und Pfeile;
`WSSMusicNotesDepth.plan` als einzige Aussage darüber, ob die Tiefe wirkt; `WSSDepthControls` und
`WSSParameterTextField` im Inspektor. Neu ist nur die Platzierungslogik in `WSSPathOverlayGuides.swift`.

## 3. Musiknoten und Schleim

Eine gemeinsame Lösung, ohne Sonderzweig im Overlay. Unterschiede kommen aus dem Modell: Schleimpfade sind immer
offen; Musiknoten haben Marken und Linienarten nur bei „Entlang der Strecke bewegen“ (Einzelsymbole kennen keine
Tiefenwechsel); „Noten und Notenlinien“ ändert die Darstellung der Pfadlinie nicht.

Gegenüber der bisherigen Schleim-Darstellung neu: Linienarten, Start/Ende, Pfeile, Hervorhebung. Die Marken
liegen an denselben Stellen wie zuvor (bestehender Test unverändert bestanden).

## 4. Gestalterische Entscheidungen

- „Start“ meint den Beginn der **Bewegung**, die Prozentwerte zählen weiterhin ab dem **ersten Anker**. Damit
  beides nicht verwechselt wird, heißt die Auswahl jetzt „Am Pfadanfang (0 %)“ und der Hinweis erscheint bei
  Rückwärts.
- Unterscheidung nie nur über Farbe: Linienart, Form (Quadrat/Punkt/Dreieck), Text, Größe und Ring.
- Vorrang bei Platzmangel: Wechselnummern, dann Start/Ende, dann Pfeile (verschoben oder weggelassen).
- Der bisherige einzelne Pfeil des Bearbeitungsmodus ist durch die verteilten Pfeile ersetzt. Anker und Griffe
  bleiben dem Bearbeitungsmodus vorbehalten.
- Kurze gestrichelte Abschnitte bekommen kürzere Striche, damit Lücken sichtbar bleiben.

## 5. Zugänglichkeit

**Automatisch geprüft:** Fokus eines Positionsfelds (programmatisch gesetzt) hebt die richtige Marke hervor.
**Nur aus dem Code abgeleitet, nicht geprüft:** Tastaturbedienung mit Tab und Leertaste, VoiceOver-Ansage der
Überschrift (Schaltfläche mit Auswahlzustand und Hinweis), Wechselnummer als Hilfetext des Positionsfelds.
Die Zeichnung auf der Arbeitsfläche hat keine Barrierefreiheitselemente; die textliche Entsprechung ist der
Inspektor.

## 6. Bekannte Einschränkungen

- Gestrichelt heißt „als hinten konfiguriert“, nicht „verdeckt“.
- Bei sehr kleinem Zoom, sehr kurzen oder dicht gekreuzten Pfaden können sich Nummern und Beschriftungen
  dennoch überlappen; Pfeile entfallen dort teilweise.
- An Selbstkreuzungen kann eine durchgezogene Linie die Lücken einer gestrichelten füllen.
- Prozentwerte wirken nach Bestätigung des Felds (Return oder Fokuswechsel), nicht bei jedem Tastendruck.
- Die Hervorhebung bleibt, bis ein anderer Wechsel gewählt, sie abgeschaltet oder ein Wechsel entfernt wird.
- Direktes Setzen oder Ziehen der Wechsel mit der Maus ist nicht Teil dieses Auftrags.

## 7. Ressourcen und produktive Darstellung

Keine Änderung an Szenenformat, Pfaddaten, Tiefenlogik, Renderer, Vorschau, Desktop oder Export. Das Overlay
rechnet nur, wenn die Arbeitsfläche ohnehin neu zeichnet; keine Zeitgeber, keine Animation, keine Texturen. Die
Hervorhebung ist reiner Editorzustand ohne Undo-Eintrag.

## 8. Tests

- Neu: `WSSPathGuideTests`, 9 Tests: ohne Tiefe; beide Startseiten mit 0, 1 und 8 Wechseln; Abschnittslängen
  gegen die Bogenlänge; offen/geschlossen; beide Richtungen; kurzer Pfad, Selbstkreuzung, Zoom 25 %, 100 %,
  400 %; deutsche und englische Texte; Zeichnen in beiden Modi; Aktualisierung bei Wert- und Formänderung,
  Undo/Redo, Auswahlwechsel, ausgeblendete Ebene und ausgeblendetes Ziel, Schleim, unveränderte Szenendaten;
  Fokus → Hervorhebung.
- Gezielter Regressionslauf (Pfadeditor, Pfadmodell, Musiknoten-Authoring und -Tiefe, Schleimtiefe, gemeinsame
  Pfadbearbeitung, Canvas-Zoom, -Verschieben, -Transformieren, Schleimgriff, ungültige Eingaben, Oberflächengröße,
  Lokalisierung): 177 Tests, 0 Fehler.
- Nach den Doku-Änderungen (Filter `Manual|WSSPathGuideTests|Localization`): 214 Tests, 0 Fehler, 2 übersprungen
  (`testOptionalGeneratedManualProjects`, `testRealVideoRecoversUnrequestedPauseButRespectsManualPause`; beide
  passen nur über den Namen zum Filter).
- `scripts/format.sh --check`: bestanden.
- Nicht ausgeführt: vollständige Testsuite, VM, CI. Die Prüf-App wurde gebaut und verifiziert, aber nicht von Hand
  bedient. Die Darstellung wurde an gerenderten Bildern der Overlay-Ansicht und des Inspektors kontrolliert.

## 9. Prüf-App

`dist/P2a/Wupsy.app` (ARM64, Release, ad-hoc signiert, Version unverändert), Testmediathek unter
`dist/P2a/Test-Mediathek`, Anleitung auch unter `dist/P2a/PRUEFANLEITUNG.md`. Keine DMG.

## 10. Geänderte Dateien

Quellen: `WSSMusicNotesPathOverlay.swift`, `WSSPathOverlayGuides.swift` (neu), `WSSMusicNotesDepthControls.swift`,
`WSSEditorParameterControls.swift`, `WSSEditorDocument.swift`, `WSSCanvasView.swift`,
`Resources/Localizable.xcstrings`. Tests: `WSSPathGuideTests.swift` (neu). Doku: `docs/anleitungen/MUSIC-NOTES.md`,
`MUSIKNOTEN.md`, `SLIME.md`, `SCHLEIM.md`, `docs/effects/MUSIC-NOTES.md`, `SLIME.md`, `PROJECT.md`, dieser Bericht.

Git: `main`, nichts committet, nichts gepusht. `docs/analysis/Pfadwerkzeuge-P1.md` war schon vorher unversioniert
und ist unverändert.

`PROJECT.md`: vorher 422 Zeilen / 24.863 Bytes, nachher 427 Zeilen / 25.211 Bytes.

## 11. Manuelle Prüfanleitung

Andere Wupsy-Instanzen beenden. Start aus dem Repo-Ordner:

    dist/P2a/start-Test-Mediathek.sh dist/P2a/Wupsy.app

Die Testmediathek ist synthetisch und wird bei jedem Start frisch kopiert.

### A. „P2a 1 Pfad um eine Säule“ bearbeiten, Ebene „Noten um die Säule“ wählen

1. Ohne **Pfad bearbeiten** sichtbar: „Start“ unten, „Ende“ oben, Pfeile in Laufrichtung, Marken 1–4,
   abwechselnd durchgezogene und gestrichelte Abschnitte. Gestrichelte laufen hinter der Säule.
2. Im Inspektor in das Positionsfeld von **Wechsel 3** klicken: Marke 3 wird groß mit Ring. Mit Tab weiter zum
   nächsten Feld: die Hervorhebung wandert. Klick auf die Überschrift schaltet sie ein und aus.
3. Position von Wechsel 1 von 20 auf 30 ändern, Return: Marke und Strichgrenze wandern sofort, die Abschnittstexte
   passen sich an. Cmd-Z, Shift-Cmd-Z.
4. **Am Pfadanfang (0 %)** auf **Hinter dem Bildlayer** stellen: der erste Abschnitt wird gestrichelt. Cmd-Z.
5. **Pfadrichtung** auf Rückwärts: „Start“ und „Ende“ tauschen, Pfeile drehen, Marken bleiben, der Hinweis zu
   0 % erscheint. Cmd-Z.
6. **Wechselpunkt hinzufügen** bis acht: Nummern lesbar, Knopf danach gesperrt. Cmd-Z.
7. Die Säule ausblenden: Linie durchgehend, Marken bleiben. Wieder einblenden.
8. **Tiefenwechsel aktivieren** ausschalten: Marken und Strichelung verschwinden, Start/Ende und Pfeile bleiben.
9. Ebene „Vergleich ohne Tiefenwechsel“ wählen: normale Linie mit Start, Ende, Pfeil. Die Säule wählen: keine
   Pfadhilfen. Musiknotenebene ausblenden: keine Pfadhilfen.
10. **Pfad bearbeiten:** Anker und Griffe ziehen, Doppelklick fügt einen Anker ein, ⌫ entfernt ihn, Escape bricht
    ab, Undo/Redo. Auch auf Marken und Beschriftungen klicken: sie fangen nichts ab.
11. Zoom (⌘+, ⌘−, ⌘0) und Verschieben mit gehaltener Leertaste. Bewegungsrahmen ziehen und skalieren.
12. Animierte Vorschau ansehen: dort keine Linien, Marken oder Beschriftungen.

### B. „P2a 2 Geschlossener Pfad“

Nur „Start“, kein „Ende“; oben gestrichelt, unten durchgezogen, Marke 1 links. Richtung umkehren: Pfeile drehen.

### C. „P2a 3 Schleim mit Tiefenwechseln“

Schleimebenen durchklicken: Marken an gewohnter Stelle, dazu Strichelung, Start/Ende, Pfeile und Hervorhebung.

### D. Optional

In englischer Sprache „Start“/„End“ und „Change n“. VoiceOver: Überschrift „Wechsel n“ ansteuern und auslösen.
Oberflächengröße 150 %.
