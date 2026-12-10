# Pfadwerkzeuge P2e – Pfade über die Zwischenablage (0.10.0)

Stand: 2026-12-10, Ausgangscommit `1674bd9`, aufbauend auf
[P1](Pfadwerkzeuge-P1.md) bis [P2d](Pfadwerkzeuge-P2d.md). Manuell geprüft und funktional abgenommen
(2026-12-10, einschließlich der Nachträge P2e.1 und P2e.2 in den Abschnitten 11 und 12).

## 1. Bedienung

Zwei Knöpfe bei den Pfad-Bedienelementen im Inspektor, für Musiknoten und Schleim-Oberflächenfluss:
**Pfad kopieren** und **Pfad einfügen**. In einer Musiknotenebene mit linearer Bewegung gibt es nur das Einfügen;
es schaltet auf Pfadbewegung. Mit dem Zeichenstift sind beide gesperrt.

Keine Tastenkürzel und kein Kontextmenü auf der Arbeitsfläche: ⌘C und ⌘V gehören den Textfeldern, und die
Arbeitsfläche hat bisher kein Kontextmenü.

## 2. Umfang der kopierten Daten

Ankerpositionen, beide Béziergriffe, offen/geschlossen, Richtung, Breite und Höhe des Bewegungsrahmens. Nicht die
Position im Wallpaper und keine Einstellung des Effekts. Auch Tiefenwechsel, Tiefenziel, Perspektive und die Position
eines Einzelsymbols werden nicht kopiert.

## 3. Austauschformat

JSON als gewöhnlicher Text, Kennung `"type": "wupsy.path"`, eigene `"version": 1`, unabhängig vom Szenenformat.
Koordinaten als Anteile des Rahmens, Ursprung unten links. Vollständig beschrieben in
[WSS-PATH-CLIPBOARD.md](../formats/WSS-PATH-CLIPBOARD.md) mit fünf Beispielen, die ein Test einfügt. Wiederverwendet
werden der Anker-Dekoder, die Rahmen- und Pfadprüfung und die Szenenvalidierung. Kein eigener Binärtyp.

## 4. Platzierung

Der Pfad kommt in den **vorhandenen Bewegungsrahmen der Zielebene**, gleichmäßig skaliert und zentriert. Bei gleichem
Seitenverhältnis werden die gespeicherten Zahlen unverändert übernommen.

Abgeleitet aus dem vorhandenen Konzept: Auch eine Pfadvorlage ersetzt nur die Kurve im bestehenden Rahmen, und der
Auftrag verlangt ein möglichst gleiches Verhalten. Die Alternative (ursprüngliche Position und Größe übernehmen) wäre
bei anderen Wallpaper-Maßen oft außerhalb des Bildes, würde den Rahmen der Zielebene und damit bei Musiknoten
eventuell die dargestellte Notengröße ändern. Sie wurde nicht umgesetzt.

## 5. Vorhandene Einstellungen und Tiefenwechsel

Alles bleibt wie bei einer Pfadvorlage: Rahmen, Effektparameter, Perspektive, Tiefenziel, Tiefenseiten und die
**Prozentwerte** der Tiefenwechsel und des Einzelsymbols. Auf einer anderen Form liegen sie an anderen Stellen. Ein
fremdes Tiefenziel kann nicht übernommen werden, weil es nicht Teil des Formats ist.

Möglicher späterer Zusatz, nur als Vorschlag: eine Option „mit Tiefenwechseln“, die Positionen und Seiten mitkopiert,
das Tiefenziel aber weiterhin der Zielebene überlässt.

## 6. Musiknoten und Schleim

Eine gemeinsame Implementierung. Schleim weist geschlossene Pfade ab (kein stilles Öffnen) und lehnt Pfade ab, die ein
längeres Emissionsintervall bräuchten, mit dem nötigen Wert in der Meldung.

## 7. Validierung und Fehler

Geprüft werden Textgröße (64 KB), gültiges JSON, Kennung, Version, fehlende, falsch getypte, unbekannte und
`null`-Felder, Rahmengrenzen, 2 bis 16 Anker, Koordinaten 0 bis 1, Ankerabstand, Kurvenkomplexität (im eigenen Rahmen
und im Zielrahmen) und die Szenengrenzen. Jeder Fehler hat eine deutsche und englische Meldung; das Dokument und der
Undo-Verlauf bleiben unverändert.

## 8. Ressourcen

Die Zwischenablage wird nur beim Klick gelesen oder geschrieben. Keine Überwachung, kein Netzwerk, nichts im
Desktopbetrieb. Szenenformat, Renderer und Modellgrenzen sind unverändert.

## 9. Prüfungen

- Neu `WSSPathClipboardTests`, 13 Tests: Kopieren ohne Dokumentänderung; Einfügen exakt und als ein Undo-Schritt mit
  Redo; andere Rahmen (hoch, außerhalb des Bildes, sehr klein) mit Vergleich aller Anker und Griffe; unveränderte
  Parameter, Tiefenwechsel, Perspektive, Symbolposition; zweites Wallpaper mit Speichern und Öffnen; Musiknoten ↔
  Schleim; geschlossener Pfad beim Schleim; lineare Ebene; Sperre beim Zeichnen; über 30 ungültige Inhalte;
  Szenengrenze beim Schleim; alle fünf dokumentierten Beispiele; Texte in beiden Sprachen.
- Alle Tests nutzen eine eigene benannte Zwischenablage und prüfen, dass die allgemeine unverändert bleibt.
- Gezielte Regression (Pfadwerkzeuge P2a bis P2e, Musiknoten, Schleim, Canvas, Inspektor, Farb-Zwischenablage,
  Anleitungen, Lokalisierung): 568 Tests, 0 Fehler, 2 übersprungen.
- Formatprüfung und `git diff --check` bestanden. Release-Build ARM64, ad-hoc signiert.
- Nicht ausgeführt: vollständige Testsuite, VM, CI. Die beiden Knöpfe wurden nicht angeklickt (getestet ist die
  Funktion dahinter), und die Prüf-App wurde nicht mit echter Maus bedient.

## 10. Bekannte Einschränkungen

- Keine Tastenkürzel.
- Kopieren zeigt keine Bestätigung.
- Bei anderem Seitenverhältnis bleibt im Zielrahmen ein Rand; mit den Werkzeugen aus P2d anpassbar.
- Wird ein Pfad oft zwischen sehr verschiedenen Rahmen hin- und herkopiert, wird er jedes Mal kleiner, weil der Rand
  Teil der Form wird.
- Tiefenwechsel wandern nicht mit der Form.
- Text um das JSON herum (etwa Markdown-Zäune) wird nicht akzeptiert.
- Wupsy übernimmt beim Einfügen nur Version 1.

## 11. Nachtrag P2e.1: Meldungen beim Einfügen waren nicht sichtbar

### Befund

Bei der manuellen Prüfung geschah bei geschlossenem Pfad im Schleim, bei `"version": 2` und bei beliebigem Text
scheinbar nichts.

### Ursache

Der Knopf löste die Operation aus, die Prüfung lehnte richtig ab, und `EditorErrorPresentation` lieferte die richtige
Meldung. Sie wurde aber nur als kleine rote Zeile **am unteren Ende des Inspektors** angezeigt. Der Inspektor einer
Schleimebene ist rund viermal so hoch wie sein sichtbarer Ausschnitt; die Zeile lag etwa 1.200 Punkte unter dem Knopf.
Nachgestellt mit einem Mausklick im Editorfenster: kein Fenster, keine Änderung im sichtbaren Ausschnitt, die Meldung
erst nach Scrollen ans Ende. Betroffen waren **alle** Ablehnungen beim Einfügen, bei Schleim und Musiknoten.

### Warum die Tests es nicht erkannten

Die Tests aus P2e riefen die Einfügeoperation direkt auf und prüften den geworfenen Fehler und seinen Text. Wo und ob
der Inspektor ihn anzeigt, prüfte keiner; der Knopf wurde nie angeklickt.

### Korrektur

Eine abgelehnte Einfügung öffnet das vorhandene Hinweisfenster des Editors (Warnung am Fenster mit einem **OK**-Knopf,
auch mit Return oder Esc schließbar): Titel „Pfad wurde nicht eingefügt“ / „Path Not Pasted“, darunter der Grund. Die
Prüfregeln sind unverändert, Dokument und Undo-Verlauf bleiben bei Ablehnung unberührt.

### Prüfungen

- Neu `WSSPathPasteMessageTests`: Der Knopf wird im gerenderten Inspektor per Texterkennung gesucht und mit
  Mausereignissen angeklickt. Elf Ablehnungen (geschlossen beim Schleim, Version, kein JSON, Kennung, fehlendes Feld,
  zu viele Anker, Koordinaten, Emissionsintervall, wiederholte Versuche, leere Zwischenablage) öffnen je ein sichtbares
  Fenster mit dem Grund; **OK** wird angeklickt. Danach funktioniert gültiges Einfügen ohne Fenster. Eigene
  Zwischenablage.
- Gegenprobe: Ohne die Korrektur schlagen beide Tests fehl („No warning“).
- Geprüft wurde das tatsächlich geöffnete Fenster und der Text seiner sichtbaren Textfelder. Ein Bildschirmfoto davon
  war aus der Testumgebung nicht möglich; das Aussehen prüft die manuelle Abnahme.
- Gezielte Regression (Pfadwerkzeuge samt gültigem Kopieren und Einfügen, Editorfenster, Fehlermeldungen,
  Musiknoten, Schleim, Canvas, Anleitungen, Lokalisierung): 611 Tests, 0 Fehler, 2 übersprungen.
- Formatprüfung und `git diff --check` bestanden.

### Nicht geändert

Andere Pfadaktionen (Transformieren, Vorlagen, Richtung) melden Fehler weiterhin in der Zeile am Ende des Inspektors
und haben damit dieselbe Schwäche. Das war nicht Teil des Auftrags.

## 12. Nachtrag P2e.2: Einheitliche Fehlerdarstellung der Pfadwerkzeuge

P2e.1 wurde manuell geprüft und freigegeben. P2e.2 überträgt das Hinweisfenster auf die übrigen ausdrücklich
ausgelösten Pfadoperationen, die ihre Ablehnung nur am Ende des Inspektors zeigten.

### Umgestellt

Titel „Pfad wurde nicht geändert“ / „Path Not Changed“, darunter der bisherige Meldungstext, bei Musiknoten und
Schleim:

- alle Knöpfe unter **Ganzen Pfad transformieren** (Drehen, 90°, Spiegeln, beide Skalierungen, Verschieben);
- alle Einträge unter **Pfadvorlagen**.

Gemeinsame Funktion `showingRefusal`, die auch **Pfad einfügen** nutzt. Prüfregeln, Effektparameter, Szenenformat
und Undo-Verhalten sind unverändert.

### Geprüft und bewusst nicht geändert

| Stelle | Verhalten | Grund |
|---|---|---|
| Zeichenstift: Pfad nicht übernehmbar | Hinweis in der Zeichenleiste | während der Bearbeitung sichtbar |
| Rahmen ziehen oder drehen | letzter gültiger Stand bleibt | keine Fenster während einer Mausgeste |
| Anker ziehen, abgelehnt beim Loslassen | Signalton | Geste; älter als P2 |
| Anker einfügen (Doppelklick) oder löschen (Taste) | Signalton | Arbeitsfläche; älter als P2 |
| Tiefenmarken im Kontextmenü | Signalton | nicht mögliche Einträge sind ausgegraut |
| Zahlenfelder | Hinweis direkt am Feld | sofort sichtbar |
| Tiefenwechsel im Inspektor | rote Zeile unter dem Abschnitt | kein Pfadwerkzeug aus P2 |
| Pfadart, Richtung, Anker glätten, Pfad löschen | rote Zeile am Ende des Inspektors | älter als P2 und nicht beauftragt |

Die letzte Zeile hat grundsätzlich dieselbe Schwäche; eine Umstellung bräuchte einen eigenen Auftrag.

### Prüfungen

- `WSSPathPasteMessageTests`, drei neue Tests, mit Mausereignissen im Editorfenster: Skalieren beim Schleim
  (Emissionsintervall, zweimal), Skalieren bei Musiknoten (Rahmengrenze) und eine Pfadvorlage beim Schleim. Jeweils:
  sichtbares Fenster mit Titel und Grund, Klick auf **OK**, Dokument und Undo-Verlauf unverändert, danach gültiger
  Versuch ohne Fenster. Das Vorlagenmenü wird per Klick geöffnet; der Eintrag wird im geöffneten Menü programmatisch
  ausgelöst.
- Geprüft sind das geöffnete Fenster und seine sichtbaren Texte, nicht ein Bildschirmfoto.
- Bei Musiknoten wurde keine Vorlage gefunden, die sich im normalen Rahmen ablehnen ließe; sie nutzen denselben Weg.
- Gezielte Regression (wie P2e.1): 614 Tests, 0 Fehler, 2 übersprungen. Formatprüfung und `git diff --check` bestanden.
