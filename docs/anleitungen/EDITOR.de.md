[English](EDITOR.md) | [Deutsch](EDITOR.de.md)

# Nativer Editor

Diese Anleitung behandelt den Hintergrundbild-Editor: Ebenen, Effekte, Sichern und was du tun kannst, wenn eine Grenze oder ein Sicherungsproblem dich aufhält. Installation, Mediathek, Wiedergabe und Playlists stehen in der [Wupsy-Benutzeranleitung](ANLEITUNG.md). Jeder Effekt hat eine eigene Anleitung; siehe [Effekte im Überblick](#effekte-im-überblick). Die Kurzbefehle des Editors stehen in [Tastaturkurzbefehle](TASTENKUERZEL.md#hintergrundbild-editor).

## Erstellen oder öffnen

Erstelle in Wupsy ein natives Hintergrundbild oder importiere einen Projektordner mit scene.wss.json. Öffne das native Hintergrundbild im Editor. Bilder und Masken sind Benutzerinhalte; Wupsy liefert keine persönlichen Referenz-Hintergrundbilder mit und konvertiert keine Projekte externer Engines. Ein ungültiges Projekt ist ein Fehler und kein Auftrag, fehlende Dateien zu rekonstruieren.

Beim Import eines WSS-Projektordners oder seiner `scene.wss.json` verwendet
Wupsy die relativen Ressourcenpfade im Manifest. Enthält dieselbe Auswahl
referenzierte Dateien oder deren Ordner, wird das Projekt einmal importiert.
Ein separat ausgewähltes Bild, auf das das Manifest nicht verweist, bleibt
ein eigener Importauftrag. Diese Regeln gelten für Dateiauswahl und
Drag-and-drop. Bei Teilerfolg nennt der Bericht die importierten Hintergrundbilder
und die fehlgeschlagenen Quellen. Bestandteile eines fehlgeschlagenen
Projekts werden als nicht importiert gemeldet.

Kann ein natives Hintergrundbild nicht geöffnet werden, zeigt die Mediathek den
Grund an. Unter **Details** lässt sich die technische Diagnose ansehen und
kopieren. Nur eine höhere WSS-Version oder eine unbekannte Funktion deutet darauf
hin, dass eine neuere Wupsy-Version helfen kann.

## Fenster und Wechseln

Wupsy hat auch beim Bearbeiten kein Dock-Symbol und erscheint nicht im
Programmumschalter (⌘-Tab). Eine eigene Menüleiste wird nicht angezeigt; dort
steht weiterhin das zuvor benutzte Programm.

- Einen verdeckten Editor findest du über Mission Control oder über das
  Wupsy-Symbol in der Menüleiste: **Offene Editoren** listet jeden geöffneten
  Editor, auch noch nie gesicherte Hintergrundbilder. Gleiche Namen werden
  durchnummeriert. Die Auswahl holt diesen Editor nach vorn und stellt ihn aus
  dem Dock wieder her, falls er minimiert ist.
- **⌘W** schließt nur das aktive Wupsy-Fenster (Editor, vergrößerte Vorschau,
  Mediathek oder Einstellungen), genau wie der rote Knopf. Ein Editor mit
  ungesicherten Änderungen fragt vorher; Abbrechen behält ihn. Wupsy und die
  Desktop-Wiedergabe laufen weiter.

## Ebenen

Die Ebenenliste bestimmt die Zeichenreihenfolge und zeigt die vorderste Ebene oben: Obere Zeilen liegen vor den unteren. Die Effektzeilen einer Bildebene stehen eingerückt in ihrer Verarbeitungsreihenfolge darunter. Neben der Sichtbarkeitstaste zeigen nur Bildebenen ein Bildsymbol; jede Effektebene (Musiknoten, Schrift, Partikel, Blasen, Sternenfeld, Gewitter, Regen, Maustrail, Nebel, Schleim und Schleimpfütze) zeigt das FX-Zeichen ohne Einzug, Bildeffekte zeigen es eingerückt. Eine ausgeblendete Ebene zeigt kein Symbol. Neue Ebenen erscheinen ganz oben; Pfeiltasten unter der Liste, **⌥↑/⌥↓** und Ziehen verschieben Ebenen in der sichtbaren Richtung. Beim Öffnen ist die oberste Ebene ausgewählt; nach dem Löschen die darunter, sonst die darüber. Das Zurücksetzen auf den gesicherten Stand behält die ausgewählte Ebene, wenn es sie noch gibt, und wählt sonst die oberste; der Transformmodus gehört zur ausgewählten Ebene. Die Szenendatei behält die Zeichenreihenfolge mit der hintersten Ebene zuerst. Füge Bild-, Regen- oder Maustrail-Ebenen hinzu, ordne sie um, schalte die Sichtbarkeit um oder lösche Ebenen, solange eine gültige Szene erhalten bleibt. Bildtransformationen verwenden logische Canvas-Koordinaten; das Hinzufügen oder Ersetzen eines Bildes speichert geeignete JPEG-Eingaben unverändert und normalisiert alles andere zu unabhängig verwalteten PNG-Daten (siehe [Bilder hinzufügen und ersetzen](#bilder-hinzufügen-und-ersetzen)). Beim Ersetzen bleiben die vorhandenen Transformations- und Effektregeln der Ebene erhalten; ihre Felder werden nicht automatisch neu abgetastet.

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
Desktop-Hintergrundbild.

## Bildrotation (Bildebenen drehen)

Mit dieser Bildanimation kannst du ein Motiv um seine Mitte drehen oder sanft hin und her schwingen lassen.

1. Wähle unter **Ebenen / Effekte** die Bildebene mit deinem Motiv aus.
2. Öffne im Inspektor unter den Zahlenfeldern der Bildebene die Gruppe **Animation** und schalte **Rotation aktivieren** ein.
3. Beobachte die Bewegung in der **Live-Vorschau**. Auf der statischen Arbeitsfläche bearbeitest du weiter die Grundstellung der Ebene. Auch der Startwinkel der Animation ist dort nicht zu sehen.

### Drehachse und Bewegung

Wähle unter **Drehachse**, wie sich das Bild bewegen soll.

- **X** kippt das Bild um die waagerechte Mittelachse. Es wird dabei flacher.
- **Y** dreht das Bild um die senkrechte Mittelachse. Es wird dabei schmaler.
- **Z** dreht das Bild in der Bildebene um seine Mitte. Die Vorderseite bleibt dir zugewandt.

Bei X und Y verschwindet das Bild, wenn du genau auf seine Kante schaust (90° oder 270°). Danach erscheint die Rückseite gespiegelt. Dient die Bildebene etwa für Partikel oder Musiknoten als Tiefenziel, verdecken nur ihre jeweils sichtbaren, deckenden Bereiche die dahinterliegenden Teile des Effekts. In Kantenstellung gibt die Ebene den Blick ganz frei.

| Einstellung | Wirkung |
| --- | --- |
| **Bewegungsart** | **Kontinuierlich** dreht das Bild immer weiter in dieselbe Richtung. **Pendelnd** lässt es abwechselnd zu beiden Seiten ausschlagen. |
| **Zyklusdauer (s)** | 0,25 bis 300 Sekunden für eine volle Umdrehung oder eine vollständige Hin- und Herbewegung. Je größer der Wert, desto langsamer die Bewegung. |
| **Drehrichtung** | Bei Z dreht **Positiv (+)** gegen den Uhrzeigersinn und **Negativ (−)** im Uhrzeigersinn. Beim Pendeln bestimmst du damit die erste Bewegungsrichtung. Bei X und Y können beide Richtungen mit 0° Startwinkel gleich aussehen. |
| **Startwinkel (°)** | −180° bis 180° relativ zur Grundstellung. Bei kontinuierlicher Drehung beginnt das Bild in diesem Winkel. Beim Pendeln ist er die Mittellage. |
| **Pendelhalbspanne (°)** | Nur bei **Pendelnd**. Sie bestimmt den Ausschlag zu jeder Seite der Mittellage von 1° bis 180°. Beim Wechsel zu **Pendelnd** sind 35° voreingestellt. |

Sichere das Wallpaper, um die Rotation zu behalten. Schaltest du **Rotation aktivieren** aus, entfällt die Animation beim nächsten Sichern. Erneutes Einschalten setzt die Werte auf Y, **Kontinuierlich**, 8 Sekunden, **Positiv (+)** und 0° zurück. Mit **⌘Z** kannst du das Ausschalten rückgängig machen und die vorherigen Werte zurückholen. **Auf Standardwerte zurücksetzen** stellt dieselben Werte ein und lässt die Rotation eingeschaltet. Wupsy 0.9.1 und ältere Versionen können Wallpaper mit gespeicherter Rotation nicht öffnen.

### Drei Beispiele für die Bildrotation

1. **Ein Bild um seine Mitte drehen.** Wähle Z, **Kontinuierlich**, 12 Sekunden, **Positiv (+)** und 0°. Das Bild dreht sich alle 12 Sekunden einmal gegen den Uhrzeigersinn.
2. **Ein Herz langsam wenden.** Wähle ein freigestelltes Herz auf einer eigenen Bildebene. Stelle Y, **Kontinuierlich**, 20 Sekunden, **Positiv (+)** und 0° ein. Nach 5 Sekunden verschwindet es in Kantenstellung, nach 10 Sekunden die gespiegelte Rückseite.
3. **Ein Motiv dezent schaukeln lassen.** Wähle Z, **Pendelnd**, 6 Sekunden, **Positiv (+)** und 0°. Stelle die **Pendelhalbspanne (°)** auf 4°. Das Motiv schwingt zwischen −4° und +4° und kehrt nach 6 Sekunden in die Mittellage zurück.

## Effekte im Überblick

Wupsy hat vierzehn native Effekte. Drei wirken auf eine Bildebene; die übrigen sind eigene Ebenen. Um einen Bildeffekt hinzuzufügen, wähle eine Bildebene, klicke neben **Ebenen / Effekte** auf **+** und wähle **Wellen**, **Wolken** oder **Strömung**. Die anderen Effekte stehen im selben Menü und brauchen keine Auswahl. Effektebenen lassen sich wie jede andere Ebene ausblenden, umbenennen, umordnen, duplizieren, rückgängig machen und sichern. Die Live-Vorschau zeigt die Bewegung; die Arbeitsfläche zeigt nur die Anordnung. Jeder Effekt hat eine eigene Anleitung:

| Effekt | Art | Anleitung |
| --- | --- | --- |
| **Strömung** | Bildeffekt: bewegt das Bild entlang gemalter Richtungen | [Strömung](STROEMUNG.md) |
| **Wellen** | Bildeffekt: verzerrt das Bild mit bewegten Wellen | [Wellen](WELLEN.md) |
| **Wolken** | Bildeffekt: ziehende Wolkenmuster | [Wolken](WOLKEN.md) |
| **Nebel** | Ebene: ziehender Dunst, den du einmalst | [Nebel](NEBEL.md) |
| **Regen** | Ebene: fallende Regenstreifen | [Regen](REGEN.md) |
| **Gewitter** | Ebene: Blitze und Lichtblitze | [Gewitter](GEWITTER.md) |
| **Sternenfeld** | Ebene: Sterne, Sternschnuppen und Milchstraße | [Sternenfeld](STERNENFELD.md) |
| **Musiknoten** | Ebene: Noten und Notenlinien entlang von Pfaden | [Musiknoten](MUSIKNOTEN.md) |
| **Schrift** | Ebene: eigener Text, stehend, bewegt oder entlang eines Pfads | [Schrift](SCHRIFT.md) |
| **Partikel** | Ebene: leuchtende Punkte und Sterne mit optionalem Lichtband | [Partikel](PARTIKEL.md) |
| **Maustrail** | Ebene: ein Band hinter dem Zeiger | [Maustrail](MAUSTRAIL.md) |
| **Schleim** | Ebene: Fäden, Tropfen und Flüsse aus Schleim | [Schleim](SCHLEIM.md) |
| **Schleimpfütze** | Ebene: eine Pfütze, die auf Tropfen reagiert | [Schleim](SCHLEIM.md) |
| **Blasen** | Ebene: Luft- und Seifenblasen | [Blasen](BLASEN.md) |

Wellen, Wolken und Strömung liegen gestapelt auf einer Bildebene und arbeiten nacheinander in der Reihenfolge der Liste; siehe [gemeinsame Regeln für Effektreihenfolge und Validierung](../effects/COMMON.md). Das Malen einer Maske für einen Effekt schreibt unabhängige Dateigenerationen und verändert niemals die Originaldatei. Die ausgewählte Maskenüberlagerung gehört zum Editorzustand und ist keine gespeicherte Ebene. Hat ein Effekt eine Maske, bietet das Menü **Maske** **Maske erstellen**, **Maske füllen**, **Maske leeren**, **Maske importieren …** und **Maske entfernen**. Die zentrale [Übersicht aller Anleitungen](ANLEITUNG.md#anleitungen-zu-jedem-thema) zeigt alles an einer Stelle.

## Partikel

Wähle **+ → Partikel**, um eine sofort sichtbare Ebene hinzuzufügen.
Ein Klick auf die gesamte Gruppenüberschrift öffnet oder schließt ihre Einstellungen.

- **Quelle** bietet die gesamte Szene, Rechteck, Punkt, Linie sowie offene und
  geschlossene Bézierpfade. Wähle die Ebene aus, um Rahmen, Punkt und Radius
  oder Linienendpunkte auf der Arbeitsfläche zu ziehen. Für Bézierpfade stehen die
  gemeinsamen [Zeichen- und Transformationswerkzeuge](MUSIKNOTEN.md#einen-eigenen-bézierpfad-zeichnen) bereit.
  **Pfad kopieren** und **Pfad einfügen** passen die Form proportional in den
  Bézierrahmen des Ziels ein. Partikel, Musiknoten und Schleim-Oberflächenfluss
  können Pfade austauschen. Schleim benötigt einen offenen Pfad. Die Einstellungen
  der Effekte bleiben bei ihrer jeweiligen Ebene. Über den Pfeil neben **Pfad einfügen** übernimmt **An Originalposition einsetzen** auch Position und Größe des Quellrahmens. Über **Mit Einstellungen einsetzen …** wählst du Platzierung, Perspektive und Tiefenwechsel getrennt.
- **Verteilung** bietet Anzahl, gleichmäßige oder zufällige Verteilung und
  Streuung. Auf Linien und Kurven bestimmt die **Partikelbandbreite** die
  Querstreuung. Der Seed ist eine ganze Zahl von 0 bis 4.294.967.295. Eine neue
  Ebene und der Würfel erzeugen einen Seed. Der Würfel übernimmt zuerst einen
  gültigen offenen Zahlenentwurf. Rückgängig stellt nach dem Würfeln diesen
  Wert wieder her. Duplikate behalten den gespeicherten Seed.
- **Bewegung** zeigt die Modi der aktuellen Quelle. Szene, Rechteck und Punkt
  können sich gerichtet bewegen oder sanft driften. Eine Linie unterstützt
  Pfadbewegung oder eine frei gewählte Richtung. Bézierpfade unterstützen
  Pfadbewegung. Alle Quellen können statisch bleiben. Ein Quellenwechsel setzt
  einen unzulässigen Modus auf **Statisch** und schaltet gegebenenfalls die
  Querbewegung aus. Ein Wechsel zu einer Quelle ohne Pfad entfernt Lichtband, Perspektive und Tiefenwechsel
  mit ihren Einstellungen. Rückgängig stellt die alte Quelle samt Werten wieder her.
- **Aussehen**, **Farbe** und **Leuchten und Funkeln** bieten Form, Größe,
  Deckkraft, Farbe oder Verlauf, Blendmodus, Halo und Funkeln. Auch ortsfeste
  Partikel können funkeln. Die Arbeitsfläche zeigt die Grundstellung bei Zeit
  null. Die Live-Vorschau behält ihren eigenen Playhead.
- **Lichtband** ist für Linien und Kurven verfügbar und bleibt bei Partikelanzahl
  null sichtbar. Dicke, Farbe, Deckkraft und Halo des Bandes sind unabhängig von
  der Partikelstreuung. Die Bandstruktur bietet feine Körnung und unregelmäßige
  Aussparungen mit dem Seed der Ebene.

### Perspektive und Tiefenwechsel für Partikel

Öffne **Perspektive** bei einer Linie oder einem offenen Bézierpfad und stelle
die Skalierung an beiden geometrischen Enden ein. Die Skalierung erfasst
Partikel, Streuung, Halo und das strukturierte Lichtband. Eine Umkehr der
Bewegungsrichtung lässt den Verlauf am Pfad. Geschlossene Pfade bleiben neutral.

Wähle unter **Tiefenwechsel** eine Zielbildebene im normalen Blendmodus.
Lege die Anfangsseite fest und füge bis zu acht Marken mit einer ausdrücklichen
Seite nach jeder Marke hinzu. Die Position lässt sich im Inspektor in Prozent
eingeben oder über die nummerierten Marken im Canvas ziehen. Das Kontextmenü
auf dem Pfad fügt Marken hinzu oder entfernt sie. An einer Kreuzung behalten die
Äste ihre eigenen geometrischen Positionen.

Durch transparente Stellen des Zielbilds bleiben die dahinterliegenden Partikel
sichtbar. In der Live-Vorschau folgt diese Verdeckung der Bildanimation bis zur
gespiegelten Rückseite und zur Kantenstellung. Die Arbeitsfläche zeigt die
Grundstellung der Bildebene und die Partikel bei Zeit null. Das Lichtband verwendet
dieselben Tiefenmarken auch bei Partikelanzahl null.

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
für alle Editoren und werden nicht im Hintergrundbild gespeichert.

## Live-Vorschau und Performance-Diagnose

Öffne die optionale Performance-Diagnose über das Tachometersymbol in der
Live-Vorschau. Sie erfasst Frame-Zeiten unabhängig von der Desktop-Diagnose.
Die erweiterten Details zeigen auch CPU- und Speicherwerte von Wupsy.
Beim Schließen endet die Messung.

## Bilder hinzufügen und ersetzen

Du kannst ein Bild als neue Ebene hinzufügen oder das Bild einer Ebene ersetzen. Wupsy entscheidet selbst, wie das Bild im Hintergrundbild gespeichert wird; du musst nichts auswählen.

- **PNG-, HEIC- und TIFF-Bilder** werden wie bisher als PNG-Bild gespeichert. Ein PNG bleibt ein PNG.
- **Ein geeignetes JPEG-Foto** bleibt im Hintergrundbild ein JPEG. Wupsy komprimiert es nicht erneut, es verliert also keine weitere Qualität, und die Datei ist meist deutlich kleiner als ein PNG desselben Bildes. Das gilt für vollständige JPEG-Dateien mit gewöhnlichen Farben (sRGB oder ohne Farbprofil) und ohne Drehungsangabe.
- **Andere JPEG-Dateien** werden wie bisher als PNG gespeichert: Dateien mit Drehungsangabe (die Drehung wird ins Bild eingerechnet), mit anderem Farbprofil, mit Graustufen oder CMYK-Farben, mit zusätzlichen Bildern wie den Helligkeitsdaten neuerer Handyfotos sowie Dateien, die Wupsy nicht sicher einordnen kann. So sieht das Bild so aus, wie du es kennst.
- **Persönliche und nicht benötigte Angaben** wie Kamera, Aufnahmezeit, Ort und kleine Vorschaubilder werden entfernt, wenn Wupsy ein JPEG so speichert, und ebenso bei Dateien, die als PNG gespeichert werden. Das ist keine Garantie, dass ein Bild keine persönlichen Informationen enthält: Das Bild selbst wird nicht verändert und kann erkennbare Inhalte zeigen.
- **Deine Originaldatei wird nie verändert.** Bereits vorhandene Hintergrundbilder werden nicht umgeschrieben, und Wupsy wandelt keine Bilder um, die schon in einem Hintergrundbild liegen.
- **Eine unvollständige oder beschädigte JPEG-Datei** wird mit einer Meldung abgelehnt, und es wird nichts hinzugefügt. Wupsy prüft die Struktur der Datei; es erkennt nicht jeden Fehler innerhalb der Bilddaten.
- **Der Inspektor** zeigt für die ausgewählte Bildebene das tatsächlich gespeicherte Format (JPEG oder PNG).

Drücke **⌘V** außerhalb eines Text- oder Zahlenfelds oder wähle **Einsetzen** im **+**-Menü über der Ebenenliste. Wupsy akzeptiert Bilddaten als PNG, TIFF, JPEG oder HEIC. Es verwendet das erste Element der Zwischenablage mit einer unterstützten Darstellung und bevorzugt darin PNG, gefolgt von TIFF, JPEG und HEIC. Die neue Ebene liegt ganz vorne, wird mittig platziert und ausgewählt. Ein zu großes Bild wird in die Leinwand eingepasst. Das ändert nur die Platzierungsgröße. Rückgängig und Wiederholen funktionieren wie beim Dateiimport. Beim Speichern wird das Bild Teil des Hintergrundbilds.

Der Bildimport erhält Transparenz und volle Pixelauflösung und rechnet bei Bedarf die Ausrichtung ein. Die meisten Bilder werden als verlustfrei komprimiertes 8-Bit-sRGB-PNG gespeichert. Bei Bildern mit größerem Farbraum oder HDR können Farbumfang oder Präzision abnehmen. Geeignete JPEG-Daten bleiben ohne Neukomprimierung erhalten. Verwende für Pfad-JSON weiterhin **Pfad einfügen**.

Grenzen für die Größe von Bildern stehen in den [Ressourcengrenzen](#ressourcengrenzen).

## Ebene duplizieren

Im Kontextmenü einer Ebenenzeile **Ebene duplizieren** wählen oder bei
ausgewählter Ebene außerhalb eines Textfelds **⌘D** drücken. Die Kopie erscheint
direkt über der Originalzeile, also davor, und wird ausgewählt.
Position und Einstellungen werden übernommen. Bilder, Masken und Felder
bleiben gemeinsam referenziert, bis eine Bearbeitung eine eigene
Ressourcenversion erzeugt. Undo und Redo stellen Ebene und Auswahl gemeinsam
wieder her. Die Kopie einer Ebene mit [verknüpftem Pfad](MUSIKNOTEN.md#pfade-verknüpfen)
gehört zur selben Gruppe; Verknüpfen und Lösen stehen ebenfalls im Kontextmenü
der Ebenenzeile.

## Ressourcengrenzen

Wupsy begrenzt, was ein Hintergrundbild enthalten darf, damit Bearbeiten, Vorschau und Wiedergabe zuverlässig bleiben. Eine Aktion, die eine Grenze überschreiten würde, wird nicht ausgeführt. Die Meldung nennt den Effekt, die Grenze und was du ändern kannst. Angaben in MiB sind Mebibyte (1 MiB = 1.048.576 Byte).

**Grenzen für den Inhalt** gelten für das Hintergrundbild, wie es ist. Ausgeblendete Ebenen zählen mit. Das Löschen von Inhalt entlastet diese Grenzen sofort.

| Was | Grenze |
| --- | --- |
| Ebenen | 128 je Hintergrundbild |
| Bildeffekte | 32 je Bildebene und 256 Effektdurchläufe je Hintergrundbild (einer für jeden Wellen-, Wolken- oder Strömungseffekt) |
| Ein hinzugefügtes Bild | ein einzelnes PNG-, JPEG-, HEIC- oder TIFF-Bild mit bis zu 8192 Pixeln je Seite und etwa 33,5 Millionen Pixeln, in einer Datei von bis zu 128 MiB |
| Dekodierte Bilder | die Bilder eines Hintergrundbilds teilen sich einschließlich der Daten von Strömung und Regen ein Budget von 128 MiB für dekodierte Bilder |
| Masken | die Masken aller Wellen-, aller Wolken-, aller Regen- und aller Nebelebenen belegen je Art höchstens 32 MiB je Hintergrundbild; große Bildebenen haben große Masken |
| Sternenfeld | 8 Ebenen und zusammen 65.536 Sterne |
| Gewitter | 8 Ebenen |
| Musiknoten | 16 Ebenen und zusammen 512 Noten |
| Schrift | 16 Ebenen mit je 500 Zeichen und 20 Zeilen, zusammen 4.096 dargestellte Zeichen und 128 MiB Grafikspeicher, getrennt vom Budget für dekodierte Bilder ([Einzelheiten](SCHRIFT.md#grenzen-und-speicherbedarf)) |
| Partikel | 8 Ebenen, bis zu 1.024 Partikel pro Ebene und 4.096 pro Szene. Anzahl, Größe und Halo teilen sich zusätzlich ein Abdeckungsbudget. |
| Maustrail | zusammen 4096 gleichzeitige Partikel (Lebenszeit × Ausstoßrate) |
| Regen | zusammen 8192 Regentropfen, einschließlich des Randbereichs außerhalb der Flächen |
| Blasen | 8 Ebenen und 512 Blasenplätze zusammen |
| Schleim | 16 Schleimebenen, 8 Schleimpfützen, 64 gleichzeitig fallende Tropfen und 32 gleichzeitige Flussabschnitte in der Szene |
| Sichern unter | eine Kopie von bis zu 512 MiB |

**Zwei Sitzungsbudgets** gelten für die Arbeit in einer Editorsitzung:

- **Temporäre Arbeitsdateien: 512 MiB.** Es zählt die Bilder, Masken und Richtungsfelder des aktuellen Stands **und** früherer Rückgängig- und Wiederholen-Schritte.
- **Strömungs-Richtungsfelder und -Regionen: 128 MiB**, gemeinsam für alle Strömungseffekte des Hintergrundbilds. Es zählt auch die Daten, die Rückgängig- und Wiederholen-Schritte noch halten.

Diese Budgets werden **nicht** kleiner, wenn du eine Ebene, einen Effekt oder eine Maske löschst, und Rückgängig gibt sie ebenfalls nicht frei, weil Wupsy die Daten früherer Schritte bis zum Schließen des Editors behält. Meldet eine Meldung ein erreichtes Sitzungsbudget, **sichere das Hintergrundbild, warte, bis das Sichern erfolgreich abgeschlossen ist, schließe dann den Editor und öffne es erneut**. Die neue Sitzung beginnt mit leerem Budget und dem gesicherten Stand; nicht gesicherte Änderungen gehen verloren, schließe also erst nach erfolgreichem Sichern. Schlägt das Sichern fehl, schließe den Editor nicht; siehe [Sicherungsprobleme und temporäre Dateien](#sicherungsprobleme-und-temporäre-dateien). Bei einem Hintergrundbild, das noch nie gesichert wurde, nutze zuerst **Sichern**.

**Was tun, wenn etwas abgelehnt wird**

1. Lies die Meldung. Sie nennt die erreichte Grenze.
2. Bei einer Grenze für den Inhalt verringere die Menge, verkürze eine Lebenszeit oder lösche eine Ebene, einen Effekt oder eine Maske dieser Art.
3. Bei einem Sitzungsbudget sichere erfolgreich, schließe dann und öffne erneut, wie oben beschrieben. Das Löschen von Inhalt allein hilft nicht.
4. Der Eintrag eines Effekts im **+**-Menü kann ausgegraut sein. Eine Beschriftung unter der Überschrift der Ebenenliste nennt die Ursache: Die Bildebene hat schon 32 Effekte, das Hintergrundbild belegt alle 256 Effektdurchläufe, oder es ist keine Bildebene ausgewählt. Sie verschwindet, wenn die Ursache entfällt. Nach einer abgelehnten Ergänzung eines anderen Ebenentyps verschwindet die Meldung unter der Liste, sobald dieselbe Ergänzung möglich wäre.
5. Die Meldungen beim Hinzufügen von Nebel, Wolken oder Strömung bleiben bis zur nächsten erfolgreichen Ergänzung stehen, weil die oben genannten Sitzungsbudgets durch Löschen nicht entlastet werden.

Eine Datei, die beim Öffnen ungültig oder bereits über einer Grenze ist, wird als ungültige Daten gemeldet.

## Seed und Würfel

Ein **Seed** ist die Startzahl eines Zufallsmusters. Gleiche Einstellungen mit gleichem Seed sehen immer gleich aus. Einen Seed haben **Wellen** (unter **Erweiterte Einstellungen**), **Wolken**, **Regen**, **Musiknoten**, **Schrift** (bewegte Schriftzüge und einzelne Zeichen), **Partikel**, **Sternenfeld** (Sterne und Milchstraße getrennt), **Gewitter**, **Schleim**, **Schleimpfütze**, **Blasen** und der **Maustrail** aus älteren Projekten mit zufälligen Farben. Nebel hat keinen einstellbaren Seed. Ein Feld erscheint nur, wo der Seed etwas bewirkt.

- **Zahl eingeben:** Das Feld nimmt jede ganze Zahl von `0` bis `4294967295`.
- **Würfeln:** Der Würfelknopf neben dem Feld setzt einen neuen Zufalls-Seed. Er ändert nichts anderes, die Vorschau aktualisiert sich sofort, und ein **⌘Z** stellt den vorigen Seed wieder her. Eine gültige, noch nicht bestätigte Zahl wird vorher übernommen und ist ein eigener Schritt beim Rückgängigmachen. Solange eine ungültige Eingabe offen ist, bewirkt der Würfel nichts.
- **Neu hinzufügen:** Jede Ebene und jeder Wellen- oder Wolkeneffekt, den du über **+** hinzufügst, bekommt einen zufälligen Seed. Ausnahme ist der Maustrail, dessen neuer Farbverlauf keinen Zufall verwendet. Wiederherstellen (**⇧⌘Z**) bringt denselben Seed zurück.
- **Vorhandene Seeds bleiben:** Öffnen, Duplizieren, Sichern unter, das Wiederherstellen eines Backups und der Wechsel einer Voreinstellung ändern keinen Seed.

## Zahlenfelder und Rückgängig

Zahlenfelder behalten ihre angezeigte Schreibweise, solange sie den Fokus haben. Während der Eingabe sind leere oder unvollständige Texte zulässig. Return und ein erfolgreicher Fokuswechsel übernehmen gültige, endliche Werte innerhalb des zulässigen Bereichs. Nach Return behält das Feld den Fokus, und sein Wert ist ausgewählt: Tippe gleich den nächsten Wert, oder gehe mit Tab oder Umschalt-Tab weiter. Bis du das Feld verlässt, wirken Tasten wie die Löschtaste auf seinen Text und nicht auf die Ebene. Ungültiger Text behält einen Fehlerhinweis und verändert das Dokument nicht; Escape stellt den letzten Modellwert wieder her. Deutsche Dezimalkommas werden akzeptiert; die direkte Eingabe erhält die unterstützte Float/Double-Genauigkeit.

Eine gerundete Anzeige rundet nicht die gespeicherten Parameter. Ein Fokuswechsel ohne Textänderung erhält den ursprünglichen internen Wert, auch wenn die Anzeige gerundet ist. Aktualisierungen durch Regler oder Modell aktualisieren unveränderte Felder; ein bearbeiteter Entwurf bleibt editierbar, während der beim Abbrechen wiederherzustellende Ausgangswert dem neueren Modell folgt. Nur tatsächliche Modelländerungen werden in den Rückgängig-/Wiederholen-Verlauf des Dokuments aufgenommen. Sichern prüft noch ausstehende Eingaben vor der Übernahme der Daten.

## Einzelne Einstellungen zurücksetzen

In jedem Effektinspektor und bei der Bildrotation erscheint neben einer Einstellung, die vom Standard abweicht, ein kleiner Knopf mit einem kreisförmigen Pfeil. Er setzt nur diese Einstellung zurück. Sobald der Standardwert wieder gilt, verschwindet der Knopf; sonst verschiebt sich im Inspektor nichts. Das gilt für Zahlen, Farben, Menüs und Schalter.

- **Was der Standard ist:** der Wert, mit dem ein neu hinzugefügter Effekt beginnt. Manche Standardwerte hängen von einer anderen Einstellung ab. Die Zahlen der **Blasen** kehren zum Beispiel zu den Werten des gewählten Materials zurück, und die Größe eines Rahmens richtet sich nach deiner Szene.
- **Widerrufen:** Ein **⌘Z** bringt den vorherigen Wert zurück.
- **Tastatur und VoiceOver:** Mit Tab erreichst du den Knopf wie jedes andere Bedienelement. Sein Name sagt, welche Einstellung er zurücksetzt. Danach geht der Fokus zu dieser Einstellung.
- **Abgelehnte Eingabe:** Solange in einem Zahlenfeld eine abgelehnte Eingabe steht, ändert der Knopf nichts. Korrigiere zuerst die Eingabe oder drücke Escape.

Einige Einstellungen haben bewusst keinen Knopf, weil es keinen eindeutigen Standard gibt oder weil etwas von dir verloren ginge:

- Bilder, Texturen, Masken, gezeichnete Kurven, Wechselpunkte, verknüpfte Pfade und gewählte Zielebenen
- dein Text, Ebenennamen und der **Seed**
- Auswahlen, die mehrere Einstellungen auf einmal ändern: **Materialvorlage**, die Art der **Blasen**, die **Quelle** der Partikel und die **Darstellung** der Schrift
- Schalter, die beim Ausschalten ihre Einstellungen verwerfen: **Rotation aktivieren**, **Schweben**, **Schaukeln** und **Drehen** der Schrift sowie der Farbverlauf der Partikel

## Einen ganzen Effekt zurücksetzen

Am Ende jedes Effektinspektors steht **Auf Standardwerte zurücksetzen**. Der Knopf setzt alle Einstellungen dieses Effekts auf einmal zurück, auch ausgeschaltete, gerade ausgeblendete und die anderer Modi. Andere Ebenen und andere Effekte derselben Bildebene ändern sich nicht. Ein **⌘Z** bringt alles zurück.

Deine Inhalte bleiben erhalten: Bilder, Masken, gezeichnete Pfade, Wechselpunkte, Ebenennamen und Verknüpfungen mit anderen Ebenen. Auch der **Seed** bleibt; nur Musiknoten und Schrift setzen ihn mit zurück.

| Effekt | Bleibt außerdem erhalten |
| --- | --- |
| **Wellen**, **Wolken** | die Maske |
| **Strömung** | die gemalten Richtungen und ihr Bereich |
| **Regen** | die Maske |
| **Gewitter**, **Sternenfeld**, **Maustrail** | nichts Weiteres |
| **Blasen** | die Art, die gemalten Entstehungsflächen und die Bildebene für die Lichtbrechung |
| **Partikel** | die Quellenart, die gezeichnete Kurve mit Rahmen und Verknüpfung, das Tiefenziel und die Wechselpunkte |
| **Schleim** | der gezeichnete Pfad mit Verknüpfung, die Zielpfütze, das Tiefenziel, die Wechselpunkte und der **Zyklusversatz** |
| **Schleimpfütze** | die gemalte Form und der gemalte Abfluss; mit gemalter Form auch Position, Größe und Drehung |
| **Nebel** | die Maske |
| **Musiknoten** | die gezeichnete Kurve mit Rahmen |
| **Schrift** | dein Text, sein Platz und der gezeichnete Pfad |
| **Bildrotation** | die Rotation bleibt eingeschaltet |

- **Gespeichert, aber nicht sichtbar:** Nach dem Zurücksetzen gilt wieder die Grundeinstellung des Effekts, und die zeigt manche Inhalte nicht. Eine gezeichnete Kurve erscheint wieder, sobald du bei **Musiknoten** oder **Schrift** den Pfad oder bei **Schleim** den **Oberflächenfluss** wählst. Gemalte Entstehungsflächen der **Blasen** und die individuelle Form der **Schleimpfütze** kommen mit der passenden Auswahl zurück. Pfade laufen danach vorwärts.
- **Rückfrage:** Nur **Schrift** mit einem verknüpften Pfad fragt vorher, weil das Zurücksetzen die Verknüpfung löst.
- **Ablehnung:** Würde das Zurücksetzen eine Mengengrenze überschreiten, zum Beispiel bei Regen oder Blasen, ändert sich nichts, und im Inspektor steht der Grund.

## Farben kopieren und einfügen

Jedes Farbfeld des Inspektors hat ein Kontextmenü (Rechtsklick oder
Control-Klick) mit **Farbe kopieren**, **Farbe einfügen**, **HEX-Wert
kopieren** und **HEX-Wert einfügen**. Ein Linksklick öffnet wie bisher die
Farbauswahl. Das betrifft Nebel, Schleim und Schleimpfütze (Farbe und
Reflexfarbe), Musiknoten (Noten, Einzelnote, beide Verlaufsfarben und Notenlinien), Schrift
(Schriftfarbe und beide Verlaufsfarben), Sternenfeld und Milchstraße, Gewitter (Blitz und Aufhellung) sowie beide Farben des Maustrails.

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

Ein Wert im zulässigen Bereich, den eine Schleimeinstellung wegen einer anderen
Einstellung nicht annehmen kann, zählt hier nicht als ungültige Eingabe. Nach der
Bestätigung (Return, Tab oder Verlassen des Feldes) kehrt das Feld sofort zum
bisherigen Wert zurück und lässt sich normal verlassen. Wupsy bietet dann an, das
Emissionsintervall zusammen mit deinem Wert anzupassen
([Schleim](SCHLEIM.md#emissionsintervall-und-abhängige-einstellungen)), oder nennt
den Grund in einer roten Zeile direkt unter dem Feld, das den Wert abgelehnt hat, ohne Dialog. Im
Dokument ändert sich nichts, und die Undo-Liste bleibt unverändert. Tippfehler und
Werte außerhalb des Bereichs verhalten sich wie unten beschrieben. Die Radiusfelder der Blasen funktionieren genauso: Würde der kleinste Radius den größten übersteigen (oder umgekehrt), bietet Wupsy an, beide auf den eingegebenen Wert zu setzen ([Blasen](BLASEN.md)).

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
- Ein nie gesichertes Hintergrundbild hat keine gesicherte Version, daher bleiben
  „Zurück zur gesicherten Version“ und „Sichern unter …“ nicht verfügbar.
- Ein eingegebener, noch nicht bestätigter Sternenfeld- oder Gewitter-Name wird
  beim Löschen oder Duplizieren per Maus nicht übernommen (aus dem Code
  geschlossen, nicht praktisch geprüft).

## Arbeitsfläche und Vorschau

Mit der Einzelbildsteuerung kannst du die pausierte Vorschau Bild für Bild prüfen. **Einzelbild zurück** und **Einzelbild vor** verschieben die Szenenzeit um je einen Schritt der Zielbildrate. Bei 30 Ziel-FPS sind das 1/30 Sekunde. Die Buttons stehen in der normalen und der vergrößerten Live-Vorschau jeweils neben Wiedergabe. In der aktiven, vergrößerten Live-Vorschau kannst du bei Pause auch mit ← ein Bild zurück und mit → ein Bild vor gehen. Am Szenenbeginn ist nur der Vorwärtsschritt verfügbar. Bei schnellen Klickfolgen zählt jeder Schritt, auch wenn die Vorschau einzelne Zwischenbilder überspringt. Beim ersten wirksamen Schritt wird jede Maustrail-Spur geleert. Nach dem Fortsetzen entsteht sie aus neuen Zeigereingaben. Die Wiedergabe setzt an der gewählten Zeitposition ein.

Die statische Arbeitsfläche zeigt das Bildlayout ohne Bildeffekte, Regen oder Maustrail. Schleim, Musiknoten, Schrift, Partikel, Blasen und Sternenfeld erscheinen dort als unbewegte Darstellung. Die Live-Vorschau rendert die bearbeitete native Szene mit derselben Laufzeitumgebung wie die Desktop-Wiedergabe. Mauszeigerbewegungen und Vorschauzeit sind keine Dokumentänderungen. Parameter- oder Strukturänderungen können Vorschauressourcen ersetzen und den flüchtigen Maustrail-Verlauf zurücksetzen; Pausen-, Ruhezustands- und Sitzungssteuerung schreiben das Projekt nicht um.

## Sichern, Sichern unter und schließen

Die Bearbeitung aktualisiert das Arbeitsmodell. Sichern validiert das codierte JSON, referenzierte Assets und die beim Laden erfassten Fingerabdrücke, installiert zuerst unveränderliche Assets und ersetzt scene.wss.json zuletzt atomar. Sichern wählt niemals ein anderes Desktop-Hintergrundbild aus; bei einer bereits aktiven passenden UUID wird die laufende Desktop-Wiedergabe auf den gesicherten Stand aktualisiert, ohne den Zustand der Wiedergabelisten zu ändern.

Sichern unter erstellt ein unabhängig verwaltetes Projekt in der Mediathek, begrenzt auf 512 MiB, mit neuem Titel und neuer Identität. Nach erfolgreicher Übernahme wechselt derselbe Editor zum gesicherten Projekt B ohne ausstehende Änderungen und mit leerem Rückgängig-/Wiederholen-Verlauf; A sowie die Verweise von Desktop und Wiedergabelisten bleiben unverändert. Schlägt „Sichern unter“ fehl, entfernt Wupsy die unfertige Kopie sofort oder versucht es, falls das nicht möglich ist, bei einem späteren Start erneut. A und deine Änderungen im Editor bleiben erhalten.

Nach erfolgreichem Sichern entfernt Wupsy Dateien aus dem Projekt des Hintergrundbilds, die der gesicherte Stand nicht mehr verwendet, zum Beispiel ein ersetztes Bild. Das geschieht nur, wenn Wupsy sicher feststellen kann, dass eine Datei nicht mehr gebraucht wird. Ist das noch nicht möglich, etwa weil ein weiterer Wupsy-Prozess das Hintergrundbild geöffnet hat, bleibt die Datei liegen, und Wupsy versucht es bei einem späteren Sichern oder nach dem Schließen des Editors erneut. Rückgängig und Wiederholen funktionieren weiter, bis du den Editor schließt, und erneutes Sichern nach Rückgängig legt die Dateien wieder an. Deine Originaldateien außerhalb der Mediathek werden nie berührt. Dateien, deren Herkunft Wupsy nicht nachweisen kann, bleiben dauerhaft erhalten, auch manche aus früheren Versionen.

Beim Schließen werden ungesicherte Änderungen geklärt. Eine Mediatheksicherung erfasst den gesicherten Stand, nicht die [automatischen Entwürfe](#automatische-entwürfe) oder den Rückgängig-Verlauf. Die Wiederherstellung klärt den Zustand aller Editoren und wartet vor der unumkehrbaren Übernahme auf das Ende laufender Laufzeitoperationen; anschließend muss die App beendet und erneut geöffnet werden. Siehe [Architektur](../ARCHITECTURE.md), [Sicherung](../formats/BACKUP-FORMAT.md) und [Wiederherstellung](../formats/RESTORE-TRANSACTION.md).

Verwaltete statische Bilder lassen sich über „Hintergrundbild bearbeiten …“ als unabhängige WSS-Entwürfe öffnen. Das erste Speichern bietet eine zusätzliche Szene (Voreinstellung) oder das Ersetzen des ursprünglichen Eintrags an. Erneutes Öffnen derselben Quelle fokussiert die vorhandene Editorsitzung. Akzeptiert werden nur Einzelbilder; mehrseitige TIFFs werden abgewiesen. Die Normalisierung verwendet acht Bit sRGB-PNG und erhält daher nicht den vollen HDR-/Wide-Gamut-Farbumfang. Die Herkunft bleibt Sitzungszustand und wird nicht im Szenen-JSON gespeichert.

Beim Ersetzen bleiben Quell-UUID und aktuelle Mediathekposition erhalten; Favoriten und Playlist-Verweise bleiben gültig. Datensatz und Fingerprint der beim Öffnen gelesenen Bildbytes werden erneut geprüft. Erst nach unabhängiger Projektveröffentlichung wird library.json atomar ausgetauscht. Umbenennen, Entfernen, Ersetzen oder geänderte Bildbytes führen zu einem Konflikt; zusätzliches Speichern bleibt möglich. Gleiche Anzeigenamen bleiben erlaubt. Externe und alte verwaltete Bilddateien werden nicht gelöscht. Ersetzen ist während der Hintergrundbild- und Playlist-Wiedergabe möglich. Inaktive Einträge lösen keinen Desktopwechsel aus; die Playlist verwendet die Szene beim nächsten regulären Durchlauf. Aktive Einträge erhalten zunächst verdeckt gestartete Ersatzrenderer. Nur Renderer mit derselben UUID werden ausgetauscht; Pause, Playlist-Timer und Shuffle-Zustand bleiben erhalten. Neuere Aktionen haben Vorrang. Bei einem Fehler der Desktopaktualisierung bleibt die Szene gespeichert und eine Warnung erscheint; bei synchronem Startfehler bleibt der vorherige Renderer erhalten. Laufende Apply-Anfragen werden ohne zweiten Request auf den neuen Datensatz umgestellt. Displayänderungen können die automatische Übergabe verhindern; die nächste Aktivierung verwendet die gespeicherte Szene. Ein erfolgreicher Start garantiert noch keinen ersten sichtbaren GPU-Frame. Normales Erstellen und „Sichern unter …“ behalten ihren bisherigen Namensdialog.

## Automatische Entwürfe

Während du ein Hintergrundbild bearbeitest, legt Wupsy im Hintergrund einen Entwurf deiner noch nicht gesicherten Änderungen an. Endet Wupsy unerwartet, etwa durch einen Absturz oder weil macOS beim Abmelden nicht auf deine Antwort wartet, kannst du damit weiterarbeiten. Du musst nichts einschalten, und es gibt keine Einstellung dafür.

Der Entwurf ist kein Ersatz für **Sichern**:

| | Entwurf | Sichern |
| --- | --- | --- |
| Wer löst es aus? | Wupsy, automatisch beim Bearbeiten | Du |
| Was ändert sich in der Mediathek? | Nichts. Das gesicherte Hintergrundbild bleibt, wie es ist. | Das Hintergrundbild erhält deinen Stand. |
| Wie lange gibt es das Ergebnis? | Bis du sicherst, deine Änderungen verwirfst oder alle Änderungen rückgängig machst | Dauerhaft |

Wupsy erneuert den Entwurf etwa zwei Sekunden nach deiner letzten Änderung. Bearbeitest du ohne Pause weiter, geschieht das spätestens alle zehn Sekunden. Ein neues Hintergrundbild erhält erst nach deiner ersten Änderung einen Entwurf. Jeder geöffnete Editor hat seinen eigenen.

### Anzeige im Editor

Unter der Ebenenliste steht, wie es um deine Änderungen steht:

| Anzeige | Bedeutung |
| --- | --- |
| **Alle Änderungen gesichert** | Es gibt nichts zu schützen, deshalb auch keinen Entwurf. |
| **Nicht gesichert · noch kein Entwurf** | Der erste Entwurf deiner Änderungen entsteht in wenigen Sekunden. |
| **Nicht gesichert · Entwurf wird aktualisiert …** | Es gibt einen Entwurf. Deine letzten Änderungen fehlen darin noch. |
| **Nicht gesichert · Entwurf aktuell** | Der Entwurf enthält alle übernommenen Änderungen. |
| **Automatischer Entwurf fehlgeschlagen** | Der Entwurf ließ sich nicht schreiben. Die Anzeige nennt den Grund, und der Hinweis steht auch im Fenstertitel. |

Schlägt ein Entwurf fehl, bleibt der vorherige erhalten, sofern es einen gab. Ist zu wenig **Speicherplatz** frei, gib welchen frei. Wupsy versucht es in wachsenden Abständen von höchstens fünf Minuten von selbst erneut. Meldet Wupsy eine überschrittene Grenze, versucht es das erst nach deiner nächsten Änderung wieder. Sichere das Hintergrundbild in beiden Fällen selbst, um sicherzugehen.

### Entwürfe wiederherstellen

Findet Wupsy beim Start Entwürfe, erscheint einmal das Fenster **Nicht gesicherte Entwürfe**. Danach erreichst du es jederzeit im Wupsy-Menü der Menüleiste über **Nicht gesicherte Entwürfe …**. Eine Zahl zeigt dort, wie viele Entwürfe auf deine Entscheidung warten. Für jeden Entwurf wählst du:

- **Wiederherstellen** öffnet den Entwurf im Editor. Erst **Sichern** übernimmt ihn in die Mediathek.
- **Verwerfen …** löscht den Entwurf nach einer Rückfrage endgültig. Das gesicherte Hintergrundbild bleibt, wie es ist.
- **Später** schließt das Fenster und behält alle Entwürfe. Sie verfallen nicht.

Was sich öffnet, hängt vom gesicherten Original ab:

| Original | Das öffnet sich |
| --- | --- |
| Unverändert | Das Hintergrundbild mit deinen nicht gesicherten Änderungen. **Sichern** aktualisiert es wie gewohnt. |
| Inzwischen geändert oder ersetzt | Dein Entwurf als neues Hintergrundbild. Das aktuelle Original öffnet sich zusätzlich in einem zweiten Editor, sofern es noch geöffnet werden kann. Wupsy führt beide nicht zusammen und überschreibt nichts. |
| Nicht mehr verfügbar | Dein Entwurf als neues Hintergrundbild. |
| Noch nie gesichert | Dein Entwurf als neues Hintergrundbild. |

Ein wiederhergestellter Editor trägt bis zum nächsten Sichern den Zusatz **Wiederhergestellter Entwurf** im Fenstertitel. Der frühere Rückgängig-Verlauf gehört nicht zum Entwurf; Rückgängig beginnt neu.

Öffnest du ein Hintergrundbild, zu dem es einen Entwurf gibt, fragt Wupsy, ob du den Entwurf wiederherstellen oder das gesicherte Original öffnen möchtest. Öffnest du das Original, bleibt der Entwurf erhalten.

Ein beschädigter Entwurf oder einer aus einer neueren Wupsy-Version lässt sich nicht wiederherstellen. Er wird als solcher angezeigt und bleibt, bis du ihn verwirfst.

### Was ein Entwurf nicht leistet

- Endet Wupsy plötzlich, können die Änderungen der **letzten Sekunden** fehlen. Bei einem Stromausfall oder einem Absturz des Macs kann mehr verloren gehen.
- Was noch nicht übernommen ist, gehört nicht zum Entwurf: ein unfertiger Pfad des Zeichenstifts, ein laufender Pinselstrich oder ein Wert, den du gerade eintippst.
- Entwürfe sind nicht Teil einer [Mediatheksicherung](ANLEITUNG.md#sichern-und-wiederherstellen) und werden nicht von Time Machine gesichert. Sie schützen auch nicht vor einem Defekt des Laufwerks.
- Sichere wichtige Arbeit deshalb regelmäßig selbst. Wupsy kann nicht versprechen, dass sich jeder Entwurf in jedem Fall wiederherstellen lässt.

## Sicherungsprobleme und temporäre Dateien

Beim Bearbeiten hält der Editor importierte oder ersetzte Bilder, gemalte Masken und Richtungsfelder in temporären Arbeitsdateien im temporären Ordner des Systems. Ein Hintergrundbild, das noch nie gesichert wurde, liegt bis dahin ebenfalls dort. **Sichern** kopiert die Dateien in das Projekt des Hintergrundbilds. Das Schließen des Editors oder das reguläre Beenden von Wupsy entfernt die Arbeitsdateien. Nach einem Absturz entfernt der nächste Start von Wupsy Reste, die es eindeutig als eigene erkennt. Andere bleiben liegen, auch solche aus früheren Versionen. Deine Änderungen betrifft das nicht: Du findest sie in den [automatischen Entwürfen](#automatische-entwürfe), die getrennt gespeichert sind und bleiben, bis du sie sicherst oder verwirfst.

Fehlt eine solche Datei, wurde sie verändert oder ersetzt oder lässt sie sich nicht lesen, oder gehen dem System die Ressourcen aus (offene Dateien, Speicherplatz oder Arbeitsspeicher), schlägt die Aktion mit einer Meldung fehl, statt falsche Daten zu schreiben. Wupsy weiß nicht, warum eine Datei fehlt, und behauptet nie eine Ursache. Was die Meldung über deine Arbeit sagt, hängt von der Aktion ab:

| Aktion | Stand deiner Arbeit | Was du versuchen kannst |
| --- | --- | --- |
| **Sichern** | Der zuletzt gesicherte Stand ist unverändert. Die neueren Änderungen wurden nicht gesichert. | **Rückgängig** oder **Wiederholen**, um zu einem Stand zu wechseln, dessen Dateien noch vorhanden sind, oder die betroffene Ebene, den Effekt oder die Maske entfernen. Dabei gehen Bearbeitungsschritte oder Inhalte verloren, und es gelingt nicht in jedem Fall. Schließt du ohne Sichern und öffnest das Hintergrundbild erneut, kehrst du zum zuletzt gesicherten Stand zurück und verlierst die nicht gesicherten Änderungen. |
| **Sichern unter …** | Es wurde keine Kopie angelegt. Das Original ist unverändert, und deine Änderungen bleiben im Editor. | Dasselbe wie beim Sichern. |
| Erstes **Sichern** eines nie gesicherten Hintergrundbilds | Noch nichts ist gesichert, es gibt also überhaupt keine gesicherte Fassung. | Rückgängig, Wiederholen oder Entfernen wie oben. Sind die Arbeitsdateien des Hintergrundbilds selbst weg, lässt sich nichts sichern: Erstelle es neu. |
| Eine andere Aktion (ein Maskenstrich, das Malen von Richtungen, das Hinzufügen eines Bilds) | Es wurde nichts geändert. | Dieselben Wege wie beim Sichern. |
| Systemressourcen erschöpft | Es wurde nichts geändert; Sichern lässt den zuletzt gesicherten Stand, wie er war. | Gib Ressourcen frei (zum Beispiel Speicherplatz oder andere geöffnete Programme) und versuche es erneut. |

Gut zu wissen:

- Ein gesichertes Hintergrundbild behält seinen zuletzt erfolgreich gesicherten Stand. Neuere Änderungen stehen nach einem unerwarteten Ende nur im [automatischen Entwurf](#automatische-entwürfe), sofern Wupsy ihn noch schreiben konnte.
- Rückgängig, Wiederholen oder das Entfernen einer Ebene, eines Effekts oder einer Maske kann in manchen Fällen helfen und Bearbeitungsschritte oder Inhalte kosten. Das Schließen und erneute Öffnen eines bereits gesicherten Hintergrundbilds führt zum zuletzt gesicherten Stand zurück. Beides ist kein allgemeines Mittel; nutze es nur, wenn die Meldung auf eine fehlende oder unbrauchbare Arbeitsdatei hinweist.
- Wird ein Maskenstrich oder ein Richtungsstrich wegen fehlender Ressourcen abgelehnt, bleiben die bisherige Maske oder das bisherige Feld, wie sie waren.
- Häufiges Sichern hält den Verlust klein, falls später ein Problem auftritt.

## Größe der Bedienoberfläche

Wähle **Einstellungen …** im Menü des Wupsy-Symbols in der Menüleiste oder öffne
die Einstellungen über das Drei-Punkte-Menü der Mediathek. Unter
**Darstellung** stellst du bei **Größe der Bedienoberfläche** 100 %, 125 % oder
150 % ein. Die Änderung wirkt sofort, auch bei geöffneter Mediathek, geöffnetem
Editor oder Wupsy-Panel, ohne Dokumente neu zu öffnen. Sie ist eine
App-Einstellung und gehört weder zum Hintergrundbild noch zu dessen Undo-Verlauf.

Texte, Bedienelemente und Abstände werden größer. Die Spalten der Mediathek
brechen neu um, Inspektor und Ebenenliste des Editors bleiben scrollbar, und die
Griffe auf der Arbeitsfläche werden größer. Canvas-Zoom, Wallpaper-Auflösung und
die Größe der Bildvorschau in der Mediathek sind davon unabhängig. Native Menüs,
Dateidialoge und System-Tooltips behalten die Systemgröße.
