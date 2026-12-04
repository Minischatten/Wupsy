[English](EDITOR.md) | [Deutsch](EDITOR.de.md)

# Nativer Editor

## Erstellen oder öffnen

Erstelle in Wupsy ein natives Wallpaper oder importiere einen Projektordner mit scene.wss.json. Öffne das native Wallpaper im Editor. Bilder und Masken sind Benutzerinhalte; Wupsy liefert keine persönlichen Referenz-Wallpaper mit und konvertiert keine Projekte externer Engines. Ein ungültiges Projekt ist ein Fehler und kein Auftrag, fehlende Dateien zu rekonstruieren.

Beim Import eines WSS-Projektordners oder seiner `scene.wss.json` verwendet
Wupsy die relativen Ressourcenpfade im Manifest. Enthält dieselbe Auswahl
referenzierte Dateien oder deren Ordner, wird das Projekt einmal importiert.
Ein separat ausgewähltes Bild, auf das das Manifest nicht verweist, bleibt
ein eigener Importauftrag. Diese Regeln gelten für Dateiauswahl und
Drag-and-drop. Bei Teilerfolg nennt der Bericht die importierten Wallpaper
und die fehlgeschlagenen Quellen. Bestandteile eines fehlgeschlagenen
Projekts werden als nicht importiert gemeldet.

## Fenster und Wechseln

Wupsy hat auch beim Bearbeiten kein Dock-Symbol und erscheint nicht im
Programmumschalter (⌘-Tab). Eine eigene Menüleiste wird nicht angezeigt; dort
steht weiterhin das zuvor benutzte Programm.

- Einen verdeckten Editor findest du über Mission Control oder über das
  Wupsy-Symbol in der Menüleiste: **Offene Editoren** listet jeden geöffneten
  Editor, auch noch nie gesicherte Wallpaper. Gleiche Namen werden
  durchnummeriert. Die Auswahl holt diesen Editor nach vorn und stellt ihn aus
  dem Dock wieder her, falls er minimiert ist.
- **⌘W** schließt nur das aktive Wupsy-Fenster (Editor, vergrößerte Vorschau,
  Mediathek oder Einstellungen), genau wie der rote Knopf. Ein Editor mit
  ungesicherten Änderungen fragt vorher; Abbrechen behält ihn. Wupsy und die
  Desktop-Wiedergabe laufen weiter.

## Ebenen

Die Ebenenliste bestimmt die Zeichenreihenfolge und zeigt die vorderste Ebene oben: Obere Zeilen liegen vor den unteren. Die Effektzeilen einer Bildebene stehen eingerückt in ihrer Verarbeitungsreihenfolge darunter. Neben der Sichtbarkeitstaste zeigen nur Bildebenen ein Bildsymbol; jede Effektebene (Musiknoten, Sternenfeld, Gewitter, Regen, Maustrail, Nebel, Schleim und Schleimpfütze) zeigt das FX-Zeichen ohne Einzug, Bildeffekte zeigen es eingerückt. Eine ausgeblendete Ebene zeigt kein Symbol. Neue Ebenen erscheinen ganz oben; Pfeiltasten unter der Liste, **⌥↑/⌥↓** und Ziehen verschieben Ebenen in der sichtbaren Richtung. Beim Öffnen ist die oberste Ebene ausgewählt; nach dem Löschen die darunter, sonst die darüber. Das Zurücksetzen auf den gesicherten Stand behält die ausgewählte Ebene, wenn es sie noch gibt, und wählt sonst die oberste; der Transformmodus gehört zur ausgewählten Ebene. Die Szenendatei behält die Zeichenreihenfolge mit der hintersten Ebene zuerst. Füge Bild-, Regen- oder Maustrail-Ebenen hinzu, ordne sie um, schalte die Sichtbarkeit um oder lösche Ebenen, solange eine gültige Szene erhalten bleibt. Bildtransformationen verwenden logische Canvas-Koordinaten; das Hinzufügen oder Ersetzen eines Bildes normalisiert PNG/JPEG/HEIC/TIFF-Eingaben zu unabhängig verwalteten PNG-Daten. Beim Ersetzen bleiben die vorhandenen Transformations- und Effektregeln der Ebene erhalten; ihre Felder werden nicht automatisch neu abgetastet.

Wähle eine Ebene aus und drücke die Eingabetaste, oder doppelklicke ihren Namen,
um ihn direkt zu ändern. Der aktuelle Name ist dabei ausgewählt. Die
Eingabetaste oder ein Fokuswechsel übernimmt einen gültigen Namen, Escape bricht
ab. Namen dürfen sich wiederholen und müssen nach dem Entfernen führender und
abschließender Leerzeichen einzeilig 1 bis 256 Zeichen lang sein. Eine ungültige
Eingabe lässt den bisherigen Namen bestehen. Jede Namensänderung ist ein
Undo-Schritt. Inspektor und Ebenenauswahlen zeigen den neuen Namen, und Sichern
speichert ihn mit der Szene.

Der Regler **Deckkraft** einer Bildebene reicht in 1-%-Schritten von 0 % bis
100 %. Der Inspektor zeigt den aktuellen Prozentwert, und die Live-Vorschau
folgt beim Ziehen. Ein durchgehendes Ziehen ist ein Undo-Schritt. Die
Einstellung wirkt in beiden Größen der Live-Vorschau und im gesicherten
Desktop-Wallpaper.

## Magnetisches Ausrichten

Beim Verschieben einer Bildebene auf der Arbeitsfläche rastet sie am linken,
rechten, oberen und unteren Rand sowie an beiden Mittellinien der Arbeitsfläche
ein, jede Achse für sich. Sie fängt innerhalb von 7 Bildschirmpunkten und löst
sich erst jenseits von 11, bei jeder Zoomstufe. Magentafarbene Linien zeigen die
aktiven Ziele. Das Ausrichten gilt nur für das Verschieben von Bildebenen, nicht
für Skalieren, Drehen, andere Ebenentypen oder Zahlenfelder.

Der Magnetknopf neben dem Zoom-Menü schaltet das Ausrichten ein oder aus. Wird
beim Ziehen **⌘** gehalten, setzt es aus; Drücken und Loslassen der Taste wirken
auch bei ruhender Maus. Der Pfeil neben dem Magneten wählt die Grenzen:

- **Sichtbarer Inhalt** (Standard): Pixel ab einem Alpha-Wert von 8 von 255
  zählen, auch weiche Schatten und halbtransparente Bereiche ab diesem Wert.
  Transparente Außenbereiche bleiben unberücksichtigt, an den Mittellinien wird
  die Mitte des sichtbaren Inhalts ausgerichtet. Ein gedrehtes Bild rastet mit
  seinen äußersten sichtbaren Pixeln ein. Ein dünner gestrichelter Rahmen zeigt
  während des Verschiebens die verwendeten Grenzen. Ein Bild ohne sichtbare
  Pixel verwendet die ganze Bildfläche.
- **Ganze Bildfläche**: das ganze Bild einschließlich transparenter Bereiche;
  bei einem gedrehten Bild gilt das aufrechte Rechteck um seine Ecken.

Deckkraft, Effekte und Effektmasken ändern die Grenzen nicht, und Bilddateien
werden weder zugeschnitten noch verändert. Der sichtbare Inhalt wird je Bild
einmal im Hintergrund ermittelt. Beginnt ein Verschieben, bevor das fertig ist,
rastet dabei nichts ein; beim nächsten Mal greift es. Beide Einstellungen gelten
für alle Editoren und werden nicht im Wallpaper gespeichert.

## Bildeffekte

Füge der ausgewählten Bildebene **Wellen**, **Wolken** oder **Strömung** hinzu und wähle anschließend einen Effekt aus, um seine Bedienelemente zu bearbeiten. Siehe [gemeinsame Regeln für Effektreihenfolge und Validierung](effects/COMMON.md), einschließlich des Unterschieds zwischen den komfortablen Reglerbereichen und den gültigen gespeicherten Werten.

- [Wellen](effects/RIPPLE.md): Bedienelemente für Verschiebung, Bewegung und räumliche Struktur.
- [Wolken](effects/CLOUDS.md): Rauschen, Abdeckung, Tonwert und unterstützte Inspektor-Bedienelemente; die technische Beschreibung erläutert die anfängliche Maske und die erhalten bleibenden optionalen Felder.
- [Strömung](effects/FLOW.md): Transport-Bedienelemente, Malen von Richtungen und Regeln für Regionen; die technische Beschreibung erläutert den neutralen Anfangszustand beim Hinzufügen, Malen/Radieren und das atomare Rückgängigmachen.

Wähle einen Effekt aus, um seine Maske zu prüfen oder zu bearbeiten, soweit dies unterstützt wird. Das Malen skalarer Masken schreibt unabhängige Dateigenerationen, niemals die Originaldatei. Die ausgewählte Überlagerung gehört zum Editorzustand; sie ist keine dauerhaft gespeicherte sichtbare Ebene.

## Musiknoten

Mit der [Benutzeranleitung für Musiknoten](anleitungen/MUSIKNOTEN.md) lernst du,
wie du Noten animierst, eigene Kurven zeichnest und Tiefenwechsel und Perspektive einstellst.

Kann ein natives Wallpaper nicht geöffnet werden, zeigt die Mediathek den
Grund an. Unter „Details“ lässt sich die technische Diagnose ansehen und
kopieren. Bei einer höheren WSS-Version oder unbekannten Funktionen kann
eine neuere Wupsy-Version möglicherweise helfen.

## Live-Vorschau und Performance-Diagnose

Öffne die optionale Performance-Diagnose über das Tachometersymbol in der
Live-Vorschau. Sie erfasst Frame-Zeiten unabhängig von der Desktop-Diagnose.
Die erweiterten Details zeigen auch CPU- und Speicherwerte von Wupsy.
Beim Schließen endet die Messung.

## Nebel

Wähle „Nebel“ im Menü zum Hinzufügen von Ebenen. Nebel startet mit einer
schwarzen Maske, aktivem Pinsel und einem Rahmen um die ganze Szene. Male,
um Nebel sichtbar zu machen. Halte die Wahltaste gedrückt, um zu radieren.
Nebel ohne Maskenreferenz zeigt beim Auswählen oder nach „Maske entfernen“
die Überlagerung mit voller Deckung. Erst ein wirksamer Strich erzeugt eine Maske. Die blaue Überlagerung folgt der Höhe und Weichheit. Rahmen und
Maske behalten ihre Szenenposition. Über das Maskenmenü kannst du die Maske
importieren, füllen, leeren oder entfernen. „Auf Standardwerte zurücksetzen“
setzt die Nebelparameter zurück und erhält die Maske.
Die Ebenenreihenfolge bestimmt, welche Vordergrundelemente den Nebel verdecken.
Im Inspektor stellst du Dichte, Weichheit, Strukturgröße und Höhe ein. Die Farbe
wählst du über die native macOS-Farbauswahl. Acht Richtungstasten, der
Geschwindigkeitsregler und die numerischen X/Y-Felder steuern die Drift. Die
Geschwindigkeitsanzeige folgt dem Regler beim Ziehen. Die Live-Vorschau kann
Zwischenwerte überspringen. Beim Loslassen wird die endgültige Drift als ein
Undo-Schritt übernommen. [Nebel-Vertrag](effects/FOG.md)

## Regen und Maustrail

[Regen](effects/RAIN.md) ist eine separate rechteckige Szenenebene. Passe ihre Region und Regenparameter an und platziere sie zwischen Bildern, damit Vordergrundbilder den Regen verdecken. Die technische Regen-Beschreibung definiert Profilaktionen, Standardwerte beim Hinzufügen und die Bedeutung von Dichte beziehungsweise Tropfenanzahl.

[Maustrail](../WSS-TRAIL.md) ist eine prozedurale Ebene, die in Live-Vorschau und Wiedergabe vom lokalen Mauszeiger gesteuert wird. Ihre technische Beschreibung definiert Bedienelemente, Standardwerte, die ausdrückliche Palettenumwandlung und die proportionale Anpassung von Lebensdauer und Ein-/Ausblendzeiten.

## Zahlenfelder und Rückgängig

Zahlenfelder behalten ihre angezeigte Schreibweise, solange sie den Fokus haben. Während der Eingabe sind leere oder unvollständige Texte zulässig. Return und ein erfolgreicher Fokuswechsel übernehmen gültige, endliche Werte innerhalb des zulässigen Bereichs. Ungültiger Text behält einen Fehlerhinweis und verändert das Dokument nicht; Escape stellt den letzten Modellwert wieder her. Deutsche Dezimalkommas werden akzeptiert; die direkte Eingabe erhält die unterstützte Float/Double-Genauigkeit.

Eine gerundete Anzeige rundet nicht die gespeicherten Parameter. Ein Fokuswechsel ohne Textänderung erhält den ursprünglichen internen Wert, auch wenn die Anzeige gerundet ist. Aktualisierungen durch Regler oder Modell aktualisieren unveränderte Felder; ein bearbeiteter Entwurf bleibt editierbar, während der beim Abbrechen wiederherzustellende Ausgangswert dem neueren Modell folgt. Nur tatsächliche Modelländerungen werden in den Rückgängig-/Wiederholen-Verlauf des Dokuments aufgenommen. Sichern prüft noch ausstehende Eingaben vor der Übernahme der Daten.

## Farben kopieren und einfügen

Jedes Farbfeld des Inspektors hat ein Kontextmenü (Rechtsklick oder
Control-Klick) mit **Farbe kopieren**, **Farbe einfügen**, **HEX-Wert
kopieren** und **HEX-Wert einfügen**. Ein Linksklick öffnet wie bisher die
Farbauswahl. Das betrifft Nebel, Schleim und Schleimpfütze (Farbe und
Reflexfarbe), Musiknoten (Noten, Einzelnote und Notenlinien), Sternenfeld und
Milchstraße, Gewitter (Blitz und Aufhellung) sowie beide Farben des Maustrails.

**Farbe kopieren/einfügen** überträgt den gespeicherten Farbwert ohne Umweg
über Pipette oder HEX, auch zwischen Editorfenstern und Szenen. Wupsy speichert
Farben je nach Effekt in sRGB oder linearem sRGB. Innerhalb desselben Modells
bleibt der Wert bei gleicher Speichergenauigkeit unverändert; ein Wert mit
doppelter Genauigkeit (Sternenfeld, Gewitter) wird in Feldern mit einfacher
Genauigkeit entsprechend gerundet. Zwischen den Modellen wird die
sRGB-Kennlinie angewendet, mit Abweichungen höchstens im Rahmen der einfachen
Genauigkeit.

**HEX-Werte** dienen dem Austausch mit anderen Programmen und stehen immer für
sRGB mit 8 Bit je Kanal; die genauere gespeicherte Farbe wird dabei gerundet.
Eingefügt werden `#RRGGBB`, `RRGGBB` und `#RGB`. Werte mit Alphakanal werden
nicht angenommen, denn die Farbfelder haben keine Transparenz.

Einfügen ändert nur die Farbe, nie Deckkraft, Glanz, Lichtbrechung oder
Intensität, und ist ein Rückgängig-Schritt. Kopieren ändert nichts. Passt die
Zwischenablage nicht, sind die Einfügen-Einträge deaktiviert.

## Ungültige Eingaben

Solange ein Zahlenfeld eine ungültige Eingabe enthält, wird das Dokument nicht
verändert. Möglich sind die Korrektur, Textbearbeitung in diesem Feld und das
Verwerfen der Änderungen. Wiedergabe, Einzelbildschritte, Vorschaugröße,
Scrollen, Fenster- und Oberflächengröße sowie Pinselgröße und -deckkraft
bleiben bedienbar.

- Sichern und Sichern unter melden, dass nicht gesichert werden kann, und
  schreiben nichts.
- Beim Schließen (Schaltfläche, ⌘W, Beenden, Wiederherstellung) erscheint eine
  Warnung mit Abbrechen und Ohne Sichern schließen. Return und Escape brechen
  ab; Entwurf, Fokus und Änderungen bleiben erhalten.
- „Zurück zur gesicherten Version“ verwirft den Entwurf und stellt den
  gesicherten Stand als widerrufbaren Schritt ohne Rückfrage wieder her.
- Andere Ebenen-, Effekt-, Regler-, Auswahl- und Ressourcenaktionen werden
  ohne Ton abgelehnt. Bild- und Maskenaktionen melden vor jedem Dateidialog,
  dass sie nicht möglich sind. Tab und der Klick in ein anderes Eingabefeld
  erzeugen den üblichen Warnton.
- Bei gültigem Wert im fokussierten Feld übernehmen Papierkorb und Kontextmenü
  der Ebene zuerst den Wert und löschen oder duplizieren dann.

Unverändertes bekanntes Verhalten:

- ⌘D erzeugt im Textfeld den Warnton; ⌘D und Löschbefehle bleiben bei der
  Textbearbeitung.
- Zahlenfelder haben kein eigenes Text-Undo; ⌘Z ist der Dokumentbefehl.
- Ein nie gesichertes Wallpaper hat keine gesicherte Version, daher bleiben
  „Zurück zur gesicherten Version“ und „Sichern unter …“ nicht verfügbar.
- Ein eingegebener, noch nicht bestätigter Sternenfeld- oder Gewitter-Name wird
  beim Löschen oder Duplizieren per Maus nicht übernommen (aus dem Code
  geschlossen, nicht praktisch geprüft).

## Arbeitsfläche und Vorschau

Im pausierten Zustand verschieben **Einzelbild zurück** und **Einzelbild vor** die Szenenzeit um je einen Schritt der Zielbildrate. Bei 30 Ziel-FPS sind das 1/30 Sekunde. Die Buttons stehen in der normalen und der vergrößerten Live-Vorschau jeweils neben Wiedergabe. Am Szenenbeginn ist nur der Vorwärtsschritt verfügbar. Bei schnellen Klickfolgen zählt jeder Schritt, auch wenn die Vorschau einzelne Zwischenbilder überspringt. Beim ersten wirksamen Schritt wird jede Maustrail-Spur geleert. Nach dem Fortsetzen entsteht sie aus neuen Zeigereingaben. Die Wiedergabe setzt an der gewählten Zeitposition ein.

Die statische Arbeitsfläche zeigt das Bildlayout ohne Effekte, Regen oder Maustrail. Die Live-Vorschau rendert die bearbeitete native Szene mit derselben Laufzeitumgebung wie die Desktop-Wiedergabe. Mauszeigerbewegungen und Vorschauzeit sind keine Dokumentänderungen. Parameter- oder Strukturänderungen können Vorschauressourcen ersetzen und den flüchtigen Maustrail-Verlauf zurücksetzen; Pausen-, Ruhezustands- und Sitzungssteuerung schreiben das Projekt nicht um.

## Sichern, Sichern unter und schließen

Die Bearbeitung aktualisiert das Arbeitsmodell. Sichern validiert das codierte JSON, referenzierte Assets und die beim Laden erfassten Fingerabdrücke, installiert zuerst unveränderliche Assets und ersetzt scene.wss.json zuletzt atomar. Sichern wählt niemals ein anderes Desktop-Wallpaper aus; bei einer bereits aktiven passenden UUID wird die laufende Desktop-Wiedergabe auf den gesicherten Stand aktualisiert, ohne den Zustand der Wiedergabelisten zu ändern.

Sichern unter erstellt ein unabhängig verwaltetes Projekt in der Mediathek, begrenzt auf 512 MiB, mit neuem Titel und neuer Identität. Nach erfolgreicher Übernahme wechselt derselbe Editor zum gesicherten Projekt B ohne ausstehende Änderungen und mit leerem Rückgängig-/Wiederholen-Verlauf; A sowie die Verweise von Desktop und Wiedergabelisten bleiben unverändert. Scheitert die Übernahme in die Mediathek, kann ein vollständiges, aber nicht referenziertes Projekt zurückbleiben; es findet keine automatische Speicherbereinigung statt.

Beim Schließen werden ungesicherte Änderungen geklärt. Eine native Sicherung erfasst den gesicherten Stand, nicht ungesicherte Editorentwürfe oder den Rückgängig-Verlauf. Die Wiederherstellung klärt den Zustand aller Editoren und wartet vor der unumkehrbaren Übernahme auf das Ende laufender Laufzeitoperationen; anschließend muss die App beendet und erneut geöffnet werden. Siehe [Architektur](ARCHITECTURE.md), [Sicherung](../BACKUP-FORMAT.md) und [Wiederherstellung](../RESTORE-TRANSACTION.md).

Verwaltete statische Bilder lassen sich über „Hintergrundbild bearbeiten …“ als unabhängige WSS-Entwürfe öffnen. Das erste Speichern bietet eine zusätzliche Szene (Voreinstellung) oder das Ersetzen des ursprünglichen Eintrags an. Erneutes Öffnen derselben Quelle fokussiert die vorhandene Editorsitzung. Akzeptiert werden nur Einzelbilder; mehrseitige TIFFs werden abgewiesen. Die Normalisierung verwendet acht Bit sRGB-PNG und erhält daher nicht den vollen HDR-/Wide-Gamut-Farbumfang. Die Herkunft bleibt Sitzungszustand und wird nicht im Szenen-JSON gespeichert.

Beim Ersetzen bleiben Quell-UUID und aktuelle Mediathekposition erhalten; Favoriten und Playlist-Verweise bleiben gültig. Datensatz und Fingerprint der beim Öffnen gelesenen Bildbytes werden erneut geprüft. Erst nach unabhängiger Projektveröffentlichung wird library.json atomar ausgetauscht. Umbenennen, Entfernen, Ersetzen oder geänderte Bildbytes führen zu einem Konflikt; zusätzliches Speichern bleibt möglich. Gleiche Anzeigenamen bleiben erlaubt. Externe und alte verwaltete Bilddateien werden nicht gelöscht. Ersetzen ist während der Hintergrundbild- und Playlist-Wiedergabe möglich. Inaktive Einträge lösen keinen Desktopwechsel aus; die Playlist verwendet die Szene beim nächsten regulären Durchlauf. Aktive Einträge erhalten zunächst verdeckt gestartete Ersatzrenderer. Nur Renderer mit derselben UUID werden ausgetauscht; Pause, Playlist-Timer und Shuffle-Zustand bleiben erhalten. Neuere Aktionen haben Vorrang. Bei einem Fehler der Desktopaktualisierung bleibt die Szene gespeichert und eine Warnung erscheint; bei synchronem Startfehler bleibt der vorherige Renderer erhalten. Laufende Apply-Anfragen werden ohne zweiten Request auf den neuen Datensatz umgestellt. Displayänderungen können die automatische Übergabe verhindern; die nächste Aktivierung verwendet die gespeicherte Szene. Ein erfolgreicher Start garantiert noch keinen ersten sichtbaren GPU-Frame. Normales Erstellen und „Sichern unter …“ behalten ihren bisherigen Namensdialog.

## Ebene duplizieren

Im Kontextmenü einer Ebenenzeile **Ebene duplizieren** wählen oder bei
ausgewählter Ebene außerhalb eines Textfelds **⌘D** drücken. Die Kopie erscheint
direkt über der Originalzeile, also davor, und wird ausgewählt.
Position und Einstellungen werden übernommen. Bilder, Masken und Felder
bleiben gemeinsam referenziert, bis eine Bearbeitung eine eigene
Ressourcenversion erzeugt. Undo und Redo stellen Ebene und Auswahl gemeinsam
wieder her.

## Ressourcengrenzen

Ebenen, Sterne, Noten, Maustrail-Partikel, Regentropfen, Durchläufe der
Bildeffekte und Maskenspeicher sind je Wallpaper begrenzt. Eine Aktion, die eine
solche Grenze überschreiten würde, wird nicht ausgeführt; die Meldung nennt den
Effekt, die Grenze und was du ändern kannst. Wo sinnvoll, folgen technische
Details. Eine ungültige oder bereits zu große Datei gilt beim Öffnen weiterhin
als ungültig.

## Schleim

Die [Benutzeranleitung für Schleim](anleitungen/SCHLEIM.md) erklärt alle Modi,
die Schleimpfütze und Beispiele zum Nachmachen.

Über das Hinzufügen-Menü der Ebenen **Schleim** wählen. Die Ebene auswählen
und den ruhenden Ansatz im Canvas verschieben. Die Transformationsgriffe
ändern die Größe und Drehung des Ansatzes passend zur Oberfläche. Die
Fallrichtung bleibt am Szenenbild ausgerichtet. Für genaue Platzierung Ansatz X
und Y im Inspector eingeben. X wächst nach rechts, Y nach oben. In der
Live-Vorschau lässt sich der ganze Zyklus beim Einstellen von Farbe,
Deckkraft, Glanz, Größe, Fadenbreite und -länge, Zyklusgeschwindigkeit,
Tropfengröße, Fallrichtung und Fallstrecke beobachten. Die Fallstrecke reicht vom Ansatzmittelpunkt bis zur Projektion des
Tropfenendpunkts auf die Fallachse. Fadenlänge, Fadenbreite am Ansatz und
Tropfendurchmesser beim Abriss sind ebenfalls in Szenenpixeln angegeben. Umbenennen,
Sichtbarkeit, Ebenenreihenfolge, Undo/Redo und Speichern verwenden die
gewohnten Ebenenwerkzeuge. Wertebereiche stehen im [Slime-Vertrag](effects/SLIME.md).

**Lichtbrechung** und **Stärke (%)** in den Materialeinstellungen einer
Schleim- oder Schleimpfützen-Ebene verzerren den dahinterliegenden Szeneninhalt
entsprechend der Oberflächenform (Vorgabe aus, Stärke 0–100 %, Vorgabe 50 %).
Die Stärke ist bei ausgeschalteter Lichtbrechung nicht bedienbar und behält ihren
Wert. Verzerrt wird nur, was in der Ebenenliste hinter der Ebene liegt. Siehe
[Lichtbrechung](effects/SLIME.md#light-refraction).

In beiden Modi wählt „Startregion“ zwischen Punkt und Rechteck. Im Rechteck
beginnt jeder Faden oder Tropfen an einer eigenen, vom Seed bestimmten Position
mit eigenem Ansatz, der ein- und ausgeblendet wird. Ein hängender Faden zieht
sich zurück, bevor sein Ansatz verschwindet. Der Canvas zeigt die Region
gestrichelt: Ziehen verschiebt sie, die Eckgriffe ändern Breite und Höhe, der
Drehgriff dreht Region und Ansatz. Die Ansatzgröße wird dann nur im Inspector
eingestellt.

Für einen unregelmäßigeren Rhythmus bei „Emissionsintervall“ die
Intervallvariation (±%) und beim automatischen Zyklus die Zusätzliche
Wartezeit, max. (s) einstellen. Der Inspector zeigt das nötige Mindestintervall
und die tatsächlichen Abstände. Solange die Zeitsteuerung variiert, erscheint
das Feld Seed. Gleiche Einstellungen mit gleichem Seed, auch duplizierte
Ebenen, laufen identisch; für ein anderes Muster den Seed ändern.

Die Tropfengrößenvariation (±%) gibt jedem Tropfen in beiden Modi und
Zeitsteuerungen einen eigenen Durchmesser um die Tropfengröße. Der Inspector
zeigt den tatsächlichen Bereich und dasselbe Seed-Feld. Fadenbreite und
Tropfzeiten bleiben unverändert.

„Oberflächenfluss“, der dritte Modus, lässt einen Materialabschnitt einen Pfad
entlanglaufen. Beim ersten Wechsel entsteht eine gerade Linie über das ganze
Bild. Außerhalb der Pfadbearbeitung das Bewegungsrechteck durch Ziehen
verschieben und an Ecken oder Kanten in der Größe ändern. Mit „Pfad bearbeiten“
Anker und Griffe ziehen, per Doppelklick auf die Kurve einen Anker hinzufügen,
mit ⌫ oder ⌦ löschen oder „Anker glätten“ verwenden. Die Pfadrichtung legt
fest, an welchem Ende das Material entsteht. Möglich sind nur offene Pfade.
„Pfadvorlagen“ bietet eine gerade Linie und einen offenen Bogen, einen
Dreiviertelkreis. Flussgeschwindigkeit, Flussbreite, Abschnittslänge,
Kopfverdickung, Verjüngung und Unregelmäßigkeit formen den Abschnitt. Bei
Geschwindigkeit 0 ruht er in der Pfadmitte. Der Bearbeitungs-Canvas zeigt
diesen ruhenden Abschnitt; die Bewegung ist in der Live-Vorschau zu sehen.

„Perspektive“ unter den Pfadbedienelementen verändert die Größe vom Anfang bis
zum Ende des Pfades. Breite, Abschnittslänge und Fließgeschwindigkeit werden
gemeinsam kleiner oder größer, ebenso der Tropfen. Mit „Material größenabhängig
abschwächen“ werden kleine Teile durchsichtiger und matter; ausgeschaltet
bleiben sie wie bei 100 %. Der Bearbeitungs-Canvas zeigt Beispielabschnitte
entlang des Pfades.

„Tiefenwechsel“ funktioniert wie bei Musiknoten: Vordergrund-Layer, Seite am
Pfadanfang und bis zu acht Wechselpunkte wählen, und der Schleim läuft hinter und
vor dem Bild entlang. Auf dem Bearbeitungs-Canvas markieren nummerierte Striche
die Wechselpunkte der ausgewählten Ebene.

„Verhalten am Pfadende“ legt fest, was dort geschieht. Bei „Schrumpfen“ zieht
sich das Material zusammen und verschwindet. Bei „Tropfen“ entsteht daraus ein
fallender Tropfen, einstellbar über Tropfengröße, Fallrichtung und „Fallstrecke
ab Pfadende“. Mit Breitenvariation variiert der Tropfen mit seinem Abschnitt.

Die Zeitsteuerung arbeitet wie bei den fallenden Modi. Der automatische Zyklus
zeigt einen Abschnitt zur Zeit, auf Wunsch mit zusätzlicher Wartezeit. Bei
„Emissionsintervall“ beginnt nach jedem Intervall ein neuer Abschnitt, so
laufen mehrere den Pfad entlang. Der Inspector zeigt das Mindestintervall für
den aktuellen Pfad und das Tempo. Intervallvariation, Breitenvariation und Seed
machen Rhythmus und Breiten unregelmäßiger.

## Gewitter

Wähle **Gewitter** im Menü zum Hinzufügen von Ebenen, um Blitze zu erzeugen.
Gib unter **Ebenenname** einen Namen ein und übernimm ihn mit der Eingabetaste
oder **Umbenennen**. **Sichtbarer Blitz** schaltet den Blitz, **Blitzfarbe**
öffnet die native macOS-Farbauswahl. Zahlenfelder steuern **Position X** und
**Position Y**, **Richtung (°)** (0° zeigt nach unten, 90° nach rechts),
**Länge**, **Ausbreitung**, **Blitzdicke**, **Glow-Breite**, **Helligkeit**,
**Verzweigungstiefe (0–3)**, **Ereignisabstand (s)**, **Impulsdauer (s)**,
**Aufflackern (1–3)**, **Impulspause (s)** und **Seed**. Impulse werden
mindestens 0,05 s dargestellt, und ein ganzes Ereignis muss in 75 % seines
Intervalls passen. Übernommene Änderungen gehen in Undo/Redo des Dokuments ein.

**Gewitterbeleuchtung** ist ein unabhängiger Schalter, bei neuen Ebenen und
alten Projekten ausgeschaltet, mit eigener **Lichtfarbe**,
**Lichtintensität (EV)** und **Schattenanhebung**. Sie folgt demselben
Ereignisablauf wie der Blitz, auch wenn **Sichtbarer Blitz** ausgeschaltet ist,
und hellt das gesamte Wallpaper einschließlich der Vordergrundebenen auf.

Ein ausgewähltes Gewitter zeigt auf der statischen Arbeitsfläche einen Rahmen:
Ziehen verschiebt ihn, die Eckgriffe skalieren Länge und Ausbreitung (mit
Umschalt unabhängig), der runde Griff dreht ihn. Blitze erscheinen nur in der
Live-Vorschau und in der Desktop-Wiedergabe; Zweige und Glow können über den
Rahmen hinausreichen. Wertebereiche, Zeitablauf und Kompatibilität stehen in der
[Gewitter-Beschreibung](effects/STORM.md).

## Sternenfeld

Wähle **Sternenfeld** im Menü zum Hinzufügen von Ebenen. Es entsteht ein vom
Seed bestimmter rechteckiger Sternenhimmel, der zunächst die ganze Szene
bedeckt. Gib unter **Ebenenname** einen Namen ein und übernimm ihn mit der
Eingabetaste oder **Umbenennen**. **Grundfarbe** öffnet die native Farbauswahl,
**Funkeln** schaltet das Flimmern, das **Funkelintensität** und
**Funkelgeschwindigkeit (Hz)** bestimmen. Zahlenfelder steuern **Bereich X**,
**Bereich Y**, **Bereichsbreite**, **Bereichshöhe**, **Sternanzahl**,
**Sterngröße**, **Helligkeit**, **Farbvariation (0–1)**, **Seed**,
**Horizontale Drift (Einheiten/s)** und **Vertikale Drift (Einheiten/s)**.

Bei ausgewählter Ebene lässt sich ihr Rahmen auf der Arbeitsfläche verschieben
und in der Größe ändern (mit Umschalt unabhängige Achsen); Drehen ist nicht
möglich. Die Sterne erscheinen in der Live-Vorschau und in der
Desktop-Wiedergabe, die Arbeitsfläche zeigt nur Bilder und den Rahmen.

Der Abschnitt **Milchstraße** ist standardmäßig ausgeschaltet und hat eine
eigene **Milchstraßenfarbe** und einen **Milchstraßen-Seed**.
**Position X (0–1)** und **Position Y (0–1)** sind Anteile des Bereichs,
**Bandbreite (0,03–1)** ist ein Anteil seiner kürzeren Seite, und
**Bandwinkel (°)** zählt gegen den Uhrzeigersinn (0° waagerecht, 90° senkrecht).
**Intensität**, **Strukturstärke** und **Staubbänder** wirken nur auf die
Milchstraße. Sie lässt die Verteilung der Sterne und Sternschnuppen unverändert
und folgt periodisch der Sternendrift; ohne andere Animation bleibt sie
unbewegt.

**Sternschnuppen** sind standardmäßig ausgeschaltet.
**Sternschnuppen pro 10 Minuten** nimmt 0…120 an, auch Bruchteile: 1 bedeutet im
Mittel ein Ereignis in zehn Minuten, 10 eines pro Minute und 0 keines. Die
Szenendatei speichert die Häufigkeit weiterhin je Minute. Weitere Felder sind
**Geschwindigkeit (Einheiten/s)**, **Schweiflänge**, **Helligkeit**,
**Richtung (°)** und **Richtungsvariation (±°)**, die nach beiden Seiten gilt.
Acht Pfeiltasten wählen Himmelsrichtungen; das Gradfeld und der mittlere Pfeil
zeigen Zwischenwinkel genau an: 0° rechts, 90° oben, 180° links, 270° unten.
Sternschnuppen verwenden die Grundfarbe und bewegen sich unabhängig von der
Sternendrift. Siehe die [Sternenfeld-Beschreibung](effects/STARFIELD.md).

## Größe der Bedienoberfläche

Wähle **Einstellungen …** im Menü des Wupsy-Symbols in der Menüleiste oder öffne
die Einstellungen über das Drei-Punkte-Menü der Mediathek. Unter
**Darstellung** stellst du bei **Größe der Bedienoberfläche** 100 %, 125 % oder
150 % ein. Die Änderung wirkt sofort, auch bei geöffneter Mediathek, geöffnetem
Editor oder Wupsy-Panel, ohne Dokumente neu zu öffnen. Sie ist eine
App-Einstellung und gehört weder zum Wallpaper noch zu dessen Undo-Verlauf.

Texte, Bedienelemente und Abstände werden größer. Die Spalten der Mediathek
brechen neu um, Inspektor und Ebenenliste des Editors bleiben scrollbar, und die
Griffe auf der Arbeitsfläche werden größer. Canvas-Zoom, Wallpaper-Auflösung und
die Größe der Bildvorschau in der Mediathek sind davon unabhängig. Native Menüs,
Dateidialoge und System-Tooltips behalten die Systemgröße.
