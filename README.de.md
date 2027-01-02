[English](README.md) | [Deutsch](README.de.md)

<p align="center"><img src="Brand/Wupsy-Logo-v2.png" width="112" alt="Wupsy-Symbol"></p>
<h1 align="center">Wupsy</h1>

Wupsy ist eine native macOS-App für animierte Wallpaper, eigene Szenen und Desktop-Widgets. Spiele Videos, GIFs oder lokale Webprojekte ab, gestalte aus deinen Bildern animierte Wallpaper im eingebauten Editor und organisiere sie in einer Mediathek mit Favoriten und Wiedergabelisten. Wupsy lebt in der Menüleiste und braucht kein Dock-Symbol.

## Download und Installation

Wupsy benötigt **Apple silicon (ARM64)**. Die technische Mindestversion ist **macOS 14.0**. Geprüft wird auf einem physischen Mac mit M4-Max-Chip und macOS 27 sowie in virtuellen Maschinen mit macOS 26 und macOS 15. Die veröffentlichte App 0.12.0 wurde vor dem Release unter macOS 26 und macOS 15 von Hand geprüft. Das automatische Update von der veröffentlichten Version 0.11.1 auf 0.12.0 wurde auf dem physischen Mac mit macOS 27 durchgeführt. Unter macOS 15 und 26 ist die automatische Updateinstallation nur zwischen Entwicklungsbuilds geprüft. Die Grafik der virtuellen Maschinen erlaubt keine Aussage über die tatsächliche Bildausgabe auf physischen Monitoren oder die Leistung. Für macOS 14 fehlt der praktische Nachweis. Der aktuelle Download ist ad-hoc signiert und hat weder eine Apple-Developer-ID-Signatur noch eine Notarisierung.

Wie flüssig ein Hintergrundbild läuft, hängt von der Auflösung, der Bildwiederholfrequenz, der Zahl der Ebenen und dem Aufwand der Effekte ab. Nicht jede Szene läuft auf jedem unterstützten Mac in höchster Qualität und mit voller Bildrate. Die Leistung wurde nicht mit verschiedenen Mac-Modellen verglichen, deshalb gibt es keine Empfehlung für bestimmte Geräte. In der Mediathek kannst du [Qualität, Auflösung und Bildrate](docs/anleitungen/ANLEITUNG.md#qualität-auflösung-und-bildrate) einstellen.

1. Lade unter **Assets** die `.dmg` und die zugehörige Datei `.dmg.sha256` herunter. [Aktuelles GitHub-Release](https://github.com/Minischatten/Wupsy/releases/latest)
2. Wechsle im Terminal in den Ordner mit beiden Dateien und führe den folgenden Befehl aus. Ersetze `<version>` durch die Version im heruntergeladenen Dateinamen. Fahre fort, sobald die Prüfung `OK` meldet.

   ```sh
   shasum -a 256 -c "Wupsy-<version>.dmg.sha256"
   ```

3. Öffne das Disk-Image, kopiere `Wupsy.app` nach **Programme** und warte, bis der Kopiervorgang abgeschlossen ist. Wirf dann das Disk-Image aus und öffne die kopierte App. Falls macOS den Start blockiert, kannst du die App unter **Systemeinstellungen → Datenschutz & Sicherheit** freigeben.

Du kannst Wupsy auch [aus dem Quellcode bauen](#build).

### Updates

Ab Version 0.11.1 kann Wupsy Updates selbst installieren. **Version 0.11.0 und ältere Versionen können das nicht. Installiere die neue Version deshalb einmal von Hand:** Beende Wupsy und ersetze die App in **Programme** wie oben beschrieben. Deine Mediathek und deine Einstellungen liegen außerhalb der App und bleiben erhalten.

Wähle **Jetzt nach Updates suchen** im Menü der Menüleiste oder schalte unter **Einstellungen → Allgemein** die Option **Automatisch nach Updates suchen** ein. Wupsy zeigt die Versionshinweise und lädt das Update erst, wenn du zustimmst. Du kannst im selben Schritt deine [Mediathek sichern](#daten-und-sicherungskopien), ohne Sicherung installieren oder abbrechen. Danach prüft Wupsy die Signatur des Updates, beendet sich und startet neu.

Liegt Wupsy auf einem externen Laufwerk, kann macOS beim Aktualisieren nach dem Zugriff auf Wechselmedien fragen. Beantworte die Frage, damit das Update weitergeht. Am einfachsten aktualisierst du Wupsy im Ordner „Programme“ auf dem internen Laufwerk. [Mehr zu Updates](docs/anleitungen/ANLEITUNG.md#installieren-und-aktualisieren)

## Benutzeranleitungen

Das **eingebaute Handbuch** enthält 16 Kapitel auf Deutsch und Englisch. Öffne **Handbuch …** über das Menüleistensymbol oder drücke in einem Wupsy-Fenster **⌘?** (deutsche Tastatur **⌘⇧ß**). Du kannst alle Kapitel durchsuchen, über die Gliederung zu einem Abschnitt springen und die Sprache wechseln. Das Handbuch folgt der Oberflächengröße und funktioniert unabhängig von Editor und Wiedergabe. [Tastaturkurzbefehle](docs/anleitungen/TASTENKUERZEL.md) · [Keyboard shortcuts](docs/anleitungen/SHORTCUTS.md)

Die Anleitungen behandeln Installation, Mediathek, Wiedergabe, Wiedergabelisten, Displays, Sicherungen und alle 14 Effekte. Beginne mit der [Übersicht aller Anleitungen](docs/anleitungen/ANLEITUNG.md#anleitungen-zu-jedem-thema) oder gehe direkt zur [Editor-Anleitung](docs/anleitungen/EDITOR.de.md). Die englischen Anleitungen beginnen bei [Guides](docs/anleitungen/GUIDE.md#guides-for-every-topic).

## Offene Editoren: jeder Editor in der Menüleiste

Wähle im Wupsy-Symbol der Menüleiste **Offene Editoren**, um direkt zu jedem geöffneten Editor zu springen. Das Menü listet verdeckte und minimierte Editoren ebenso wie noch nie gesicherte Wallpaper, nummeriert gleiche Namen durch, holt deine Auswahl nach vorn und stellt sie wieder her, falls sie minimiert ist.

Wupsy läuft ohne Dock-Symbol, auch beim Bearbeiten. Es erscheint nicht im Programmumschalter (⌘-Tab), und die Menüleiste zeigt weiterhin das zuvor benutzte Programm. **⌘W** schließt nur das aktive Wupsy-Fenster, genau wie der rote Knopf. Ein Editor mit ungesicherten Änderungen fragt vorher, und die Desktop-Wiedergabe läuft weiter.

## Mediathek und Desktop-Wiedergabe

- **Importieren und organisieren.** Wähle **Hintergrundbild hinzufügen** oder ziehe Dateien in die Mediathek. Durchsuche und filtere deine Sammlung, markiere Favoriten, benenne ein ausgewähltes Wallpaper mit der Eingabetaste um und ändere die gespeicherte Reihenfolge durch Ziehen der Karten. Wenn das Raster den Fokus hat, ändern die Pfeiltasten die Auswahl und aktualisieren die Vorschau. Das Raster scrollt mit, damit die Auswahl sichtbar bleibt. Der Import kopiert Inhalte in die verwaltete Mediathek. Wupsy prüft Bilder und GIFs beim Import und erneut beim Anzeigen und Anwenden gegen Größengrenzen, Webprojektordner beim Import. Es erklärt in verständlichen Worten, warum eine Datei abgelehnt wird. Web-Wallpaper erhalten in der Mediathek ein Vorschaubild. Ein WSS-Projekt, das du zusammen mit von ihm verwendeten Dateien auswählst, wird einmal importiert, und bei einem teilweisen Import siehst du, was gelungen und was fehlgeschlagen ist. Ein erneuter Import legt eine separate Kopie an. Beim Entfernen eines verwalteten Eintrags wird seine lokale Kopie gelöscht.
- **Wiedergabelisten.** Erstelle benannte Listen mit eigenem Intervall und sequenzieller oder zufälliger Wiedergabe. Zur Aktivierung müssen mindestens zwei verschiedene Wallpaper verfügbar sein. Pausieren hält die verbleibende Zeit an. Das ausdrückliche Aktivieren einer Wiedergabeliste hebt die manuelle Pause auf. Systembedingte Pausen gelten weiterhin. Manuelles Anwenden oder Stoppen beendet die Rotation und erhält die Liste. Eine Wiedergabeliste bereitet das nächste Video im Voraus auf; bei sehr kurzen Intervallen kann der erste Durchlauf trotzdem länger dauern. Ein Doppelklick auf einen Eintrag spielt die Liste ab diesem Wallpaper ab, ein einfacher Klick markiert ihn nur, und während der Wiedergabe folgt die Markierung dem angezeigten Wallpaper. Das Ausschalten einer Liste behält das angezeigte Wallpaper. Mit **⌫** oder **⌦** entfernst du je nach Fokus einen Eintrag aus der Liste oder löschst nach Bestätigung die Liste in der Seitenleiste. Beim Löschen einer Liste bleiben ihre Wallpaper in der Mediathek.
- **Wiedergabe.** Wende ein Wallpaper in der Mediathek an und nutze Pause oder Fortsetzen über die Menüleiste. Die Pause hält bei nativen WSS-Szenen, statischen Bildern, Videos und animierten GIFs das sichtbare Desktop-Bild fest. Animationen und Videos laufen ab der eingefrorenen Position weiter. Lokale Web-Wallpaper werden beim Pausieren entladen und beim Fortsetzen neu geladen. Mediathek- und Editor-Vorschau laufen unabhängig davon. Beim Neustart stellt Wupsy das aktive Wallpaper oder die Playlist samt manueller Pause wieder her. Pausierte Bilder und Szenen sind sichtbar, Videos und GIFs zeigen ihr erstes Bild. HTML bleibt bis zum Fortsetzen entladen. **Stoppen** entfernt das Wallpaper vom Desktop und behält es in der Mediathek. Beim Schließen der Mediathek läuft die Wiedergabe weiter. Beende Wupsy über die Menüleiste, um sie zu stoppen. Beim Wechseln bleibt das bisherige Wallpaper stehen, bis das neue bereit ist, auch während der ersten Aufbereitung einer Videokopie, und es bleibt bei einem Vorbereitungsfehler erhalten. Eine Pause oder der Ruhezustand verwirft deine Wahl nicht; sie wird danach angewendet. Unterbrechungen wie Ruhezustand oder ein Display-Wechsel beenden keine Wiedergabeliste. GIFs werden im Hintergrund dekodiert. Das Ändern von Videoqualität, WSS-Auflösung oder Bildrate lässt das laufende Wallpaper weiterlaufen. Bei Problemen kann die Videowiedergabe begrenzte Wiederherstellungsversuche ausführen.
- **Displays und Einstellungen.** Nutze das Hauptdisplay oder aktiviere **Alle Displays**. Die Wiedergabe reagiert auf Ruhezustand, Aufwachen und Display-Wechsel, auch wenn Displays beim Aufwachen vorübergehend verschwinden. In den Einstellungen findest du die Pause bei Batteriebetrieb, den Energiesparmodus, den Start bei der Anmeldung, die Updateprüfung und Oberflächengrößen von 100 %, 125 % und 150 %. In der Mediathek kannst du Videoqualität, WSS-Auflösung und Bildrate einstellen.
- **Performance-Diagnose.** Öffne die **Performance-Diagnose** im Drei-Punkte-Menü der Mediathek, um die native WSS-Wiedergabe auf einem ausgewählten Display zu prüfen. Sie zeigt Bildraten und Frame-Zeiten, in den erweiterten Details auch CPU-Auslastung und Speicherbedarf des Wupsy-Prozesses sowie Metal-Speicher. Die Messung läuft bei geöffnetem Fenster.

## Unterstützte Wallpaper-Formate

| Typ | Dateien und Projekte | Wiedergabe |
| --- | --- | --- |
| Statisches Bild | PNG, JPEG / JPG, HEIC, TIFF | Statisches Wallpaper |
| Animiertes GIF | GIF | Animiertes Wallpaper |
| Video | MP4, MOV, M4V | Endloswiedergabe mit Original, Ausgewogen und Effizient |
| Lokales Webprojekt | Eine einzelne eigenständige HTML-Datei oder ein Projektordner mit `index.html` auf oberster Ebene | HTML, CSS und JavaScript; lokale Ressourcen beim Ordnerimport |
| Native WSS-Szene | Projektordner mit `scene.wss.json` oder die Manifestdatei mit ihren Projektressourcen | Nativer Editor, Live-Vorschau und statische oder animierte Desktop-Wiedergabe |

GIF-Animationen, MP4-Wiedergabe mit Qualitätsstufen und lokale Web-Wallpaper wurden unter macOS 26 und 27 geprüft. PNG und JPEG wurden auch beim automatischen Wallpaperwechsel getestet. Videos benötigen einen von macOS unterstützten Codec wie H.264 oder HEVC. Der Import akzeptiert MOV und M4V, deren Wiedergabe bisher praktisch ungeprüft ist. Die Stufen Ausgewogen und Effizient können optimierte Kopien in einem größenbegrenzten Cache ablegen.

Eine ausgewählte HTML-Datei wird **allein** importiert; aus ihrem Ordner wird nichts weiter kopiert. Verwendet ein Web-Wallpaper weitere lokale Dateien wie Stylesheets, Skripte oder Bilder, importiere den ganzen Projektordner mit `index.html` auf oberster Ebene. Der Ordnerimport kopiert alles darin, wähle also nur einen Ordner, der zum Wallpaper gehört.

Web-Wallpaper spielen lokale Projekte auf dem Desktop ab. Ihre Skripte können auf das Netzwerk zugreifen. WSS-Projekte benötigen ihre referenzierten Ressourcen. WSS-Fehlermeldungen beim Import, beim Vorbereiten der Wiedergabe oder beim Öffnen im Editor geben Hinweise und bieten kopierbare technische Details. Wallpaper-Engine-Projekte, PKG/TEX-Dateien und beliebige externe Shader werden nicht unterstützt. Ältere Wupsy-Versionen können Szenen mit neueren Funktionen ablehnen. Verwende nur Inhalte, zu deren Nutzung du berechtigt bist. Persönliche Wallpaper-Fotos und Masken sind nicht enthalten. [Szenenunterstützung](docs/formats/SCENE-SUPPORT.md) · [WSS-Format](docs/formats/WSS-SCENE-FORMAT.md)

## Eingebauter Wallpaper-Editor

Erstelle eine WSS-Szene, öffne ein vorhandenes Projekt oder bearbeite ein verwaltetes statisches Wallpaper als Entwurf. Der Editor akzeptiert PNG-, JPEG-, HEIC- und TIFF-Dateien, die genau ein Bild enthalten. Geeignete JPEGs speichert Wupsy ohne erneute Komprimierung und entfernt dabei Metadaten wie Kamera, Aufnahmezeit und Ort. Das ist keine umfassende Datenschutzgarantie. Andere unterstützte Bilder werden in Standard-sRGB-PNG umgewandelt, wobei HDR und erweiterter Farbumfang verloren gehen. Unvollständige JPEGs lehnt der Editor ab. Beim ersten Sichern eines Entwurfs kannst du eine neue Szene hinzufügen oder den bisherigen Mediathekseintrag ersetzen. Beim Ersetzen bleiben Reihenfolge, Favoritenstatus und Verweise in Wiedergabelisten erhalten. Importierte Originale bleiben unverändert.

Ordne Ebenen an, benenne oder dupliziere sie und blende sie ein oder aus. Die Ebenenliste zeigt die vorderste Ebene oben: Obere Zeilen liegen vor den unteren. Verschiebe, skaliere und drehe Bildebenen, passe ihre Deckkraft an und kombiniere Bildeffekte in einer festgelegten Reihenfolge. Male Masken, um die Wirkungsbereiche unterstützter Effekte festzulegen. Für Strömung kannst du zusätzlich Bewegungsrichtungen und Regionen malen. Kopiere und füge Farben zwischen Farbfeldern und Szenen ein, als HEX-Werte oder im eigenen Wupsy-Format, das die exakte Farbe erhält. Der Editor zeigt eine verständliche Meldung, wenn eine Ressourcengrenze das Hinzufügen oder Sichern verhindert. Nutze die statische Arbeitsfläche für das Layout und die Live-Vorschau zum Prüfen der Animation; angehalten kannst du sie Bild für Bild durchgehen. Rückgängig und Wiederholen helfen beim Überarbeiten. Sichern aktualisiert das Projekt. Ungenutzte Dateien entfernt Wupsy danach nur, wenn es sicher feststellen kann, dass sie nicht mehr gebraucht werden; andere bleiben vorerst oder dauerhaft liegen. Sichern unter erstellt eine unabhängige Kopie, und Zurücksetzen stellt den zuletzt gesicherten Stand wieder her. Gelegentlich übergibt das macOS-Farbpanel eine neu gewählte Sternenfeld-Farbe nicht an den Editor. [Editor-Anleitung](docs/anleitungen/EDITOR.de.md)

**Vorschau und Eingaben.** In der pausierten großen Live-Vorschau gehst du mit ← und → ein Einzelbild zurück oder vor. Bei voneinander abhängigen Schleimwerten und Blasenradien bietet Wupsy passende gemeinsame Änderungen an oder erklärt, warum eine Eingabe nicht möglich ist.

**Zurücksetzen.** In jedem Effekt setzt du [einzelne Einstellungen](docs/anleitungen/EDITOR.de.md#einzelne-einstellungen-zurücksetzen) oder den [ganzen Effekt](docs/anleitungen/EDITOR.de.md#einen-ganzen-effekt-zurücksetzen) auf die Standardwerte zurück. Ein **⌘Z** nimmt es zurück.

**Automatische Entwürfe.** Während du bearbeitest, hält Wupsy deine nicht gesicherten Änderungen im Hintergrund als Entwurf fest. Endet Wupsy unerwartet, kannst du den Entwurf nach dem nächsten Start wiederherstellen. Die Änderungen der letzten Sekunden können fehlen. Ein Entwurf ändert das gesicherte Wallpaper nie und ersetzt weder das Sichern noch eine Sicherung der Mediathek. [Automatische Entwürfe](docs/anleitungen/EDITOR.de.md#automatische-entwürfe)

**Bildebenen.** Außerhalb von Text- und Zahlenfeldern fügst du mit **⌘V** ein kopiertes Bild als neue Ebene ein. Unter **Animation** lässt du es kontinuierlich oder pendelnd um X, Y oder Z rotieren. Die [Bildrotation](docs/anleitungen/EDITOR.de.md#bildrotation-bildebenen-drehen) gehört zur Bildebene.

**Pfadwerkzeuge.** Zeichne und verlängere Bézierpfade, glätte Anker, verschiebe, skaliere, drehe oder spiegle die Kurve und ziehe Tiefenmarken direkt am Pfad. [Übertrage Pfade](docs/anleitungen/MUSIKNOTEN.md#pfad-kopieren-und-einfügen) zwischen Musiknoten, Partikeln und Schleim-Oberflächenfluss. Passe die Form proportional ein oder übernimm die Originalposition, auf Wunsch mit Perspektive und Tiefenwechseln. Schleim benötigt einen offenen Pfad. Über das Kontextmenü der Ebenenliste kannst du [Pfade verknüpfen](docs/anleitungen/MUSIKNOTEN.md#pfade-verknüpfen), auch mit Schrift am Pfad. Änderungen der Form gelten dann für die ganze Gruppe. Jede Ebene behält ihre eigenen Effekteinstellungen.

**Magnetisches Ausrichten** hilft beim Platzieren von Bildern: Beim Verschieben rastet eine Bildebene an den Rändern und Mittellinien der Arbeitsfläche ein. Standardmäßig zählt nur der sichtbare Inhalt, transparente Ränder bleiben also außen vor. Du kannst auf die ganze Bildfläche umstellen, das Ausrichten mit der Magnettaste abschalten oder es beim Ziehen mit gedrückter **⌘**-Taste aussetzen.

Über das Tachometersymbol in der Live-Vorschau kannst du die optionale Diagnose für Frame-Zeiten, CPU und Speicher öffnen. Sie misst unabhängig von der Desktop-Diagnose und endet beim Schließen.

| Nativer Effekt oder Ebene | Funktion |
| --- | --- |
| **Strömung** | Gerichtete Bewegung auf einem Bild mit bearbeitbaren Richtungen und Regionen |
| **Wellen** | Animierte Wellenverzerrung in einem Bild |
| **Wolken** | Animierte Wolkenmuster auf einem Bild |
| **Nebel** | Eigenständige Nebelebene zwischen anderen Ebenen mit einstellbarer Dichte, Weichheit, Struktur, Höhe, Farbe und Drift. Mit einer gemalten oder importierten Maske lässt sich der Nebel bereichsweise einblenden, ausblenden oder abschwächen |
| **Regen** | Animierter Regen in einem einstellbaren Szenenbereich |
| **Gewitter** | Blitze mit optionaler Aufhellung der gesamten Szene |
| **Sternenfeld** | Funkelnde, driftende Sterne, optionale Sternschnuppen und eine prozedurale Milchstraße |
| **Musiknoten** | Animierte Noten und optionale Notenlinien auf geraden, elliptischen oder bearbeitbaren Bézierpfaden mit Tiefe relativ zu einer Bildebene und Perspektive entlang offener Pfade. Bis zu 16 Ebenen mit insgesamt 512 Noten. Auf offenen Pfaden lassen sich die Notenlinien bis zum Bildrand verlängern. Gib den Noten einen Farbverlauf, eine von sechs Texturen, ein eigenes Bild oder eine plastische Wirkung mit Licht, Material und Relief- oder Gravurmustern |
| **Schrift** | Eigener, auch mehrzeiliger Text in den Schriftarten deines Macs: fest, bewegt, als einzelne Zeichen oder entlang eines Pfads. Mit Farbverläufen, Oberflächenbildern und plastischer Wirkung wie bei den Musiknoten |
| **Partikel** | Verteile Punkte und Sterne in der Szene, in einem Rechteck, um einen Punkt oder entlang einer Linie oder Kurve. Lass sie ruhen, driften, gerichtet fliegen oder dem Pfad folgen. Ergänze Farbverlauf, Halo und Funkeln. Nutze Tiefenwechsel auf Pfaden und Perspektive auf offenen Strecken. Ein Lichtband mit optionaler Struktur funktioniert auch ohne Partikel |
| **Blasen** | Dekorative Blasen, Luft- oder Seifenblasen aus der ganzen Szene, einem Bereich, einer Linie, einem Punkt oder einer Maske. Die Blasen können schillern, Licht brechen und beim Zerplatzen Tröpfchen versprühen |
| **Schleim** | Zähe hängende Fäden, einzelne fallende Tropfen oder Schleim, der einem eigenen Pfad folgt |
| **Schleimpfütze** | Eine Lache mit generierter oder gemalter Form, die Tropfen aufnimmt und auf sie reagiert |
| **Maustrail** | Eine Spur, die dem Mauszeiger in der Live-Vorschau oder bei der Wiedergabe folgt und auf ihrem Display ausblendet, sobald der Zeiger es verlässt |

### Schleim und Schleimpfütze

- **Schleim** hat drei Modi. **Hängender Faden** lässt einen Faden wachsen, der abreißt und sich zurückzieht, mit ausblendbarem Ansatz. **Direkter Tropfen** lässt einzelne Tropfen fallen. **Oberflächenfluss** läuft an einem bearbeitbaren Pfad entlang, mit Perspektive, Wechseln vor und hinter eine Bildebene und Schrumpfen, Tropfen oder Abfließen am Ende.
- Gestalte Aussehen und Rhythmus mit Farben, Deckkraft, Glanz, Größen, Zeitsteuerung und Zufallsvariation. Tropfen entstehen an einem Punkt oder verteilt in einem Rechteck mit mehreren unabhängigen Tropfquellen. Für hängende Fäden und direkte Tropfen kannst du eine Zielpfütze wählen.
- Eine **Schleimpfütze** nimmt fallende Tropfen auf, die sie treffen, wenn sie in der Ebenenliste unter deren Quelle steht. Male eine eigene Form oder nutze eine generierte, wähle eine weiche, schwere oder klingende Reaktion und ergänze auf Wunsch Spritzer. Bei einer gemalten Form kannst du Abflussöffnungen in einer eigenen Maske einzeichnen.
- Die optionale **Lichtbrechung** mit einstellbarer Stärke verbiegt, was hinter Schleim und Pfützen liegt. Sie ist standardmäßig aus, wirkt am besten mit durchscheinendem Material vor strukturiertem Hintergrund und braucht zusätzlichen Grafikspeicher.

Ältere Versionen können Szenen mit Abfluss oder Zielpfütze auch dann ablehnen, wenn sie Schleim bereits unterstützen.

[Alle Anleitungen](docs/anleitungen/ANLEITUNG.md#anleitungen-zu-jedem-thema) · [Partikel](docs/anleitungen/PARTIKEL.md) · [Blasen](docs/anleitungen/BLASEN.md) · [Schleim-Anleitung](docs/anleitungen/SCHLEIM.md) · [Musiknoten-Anleitung](docs/anleitungen/MUSIKNOTEN.md) · [Effektindex](docs/effects/WSS-EFFECTS.md) · [Maustrail](docs/effects/WSS-TRAIL.md)

## Desktop-Widgets

Füge Widgets für Uhrzeit, Datum, CPU-Auslastung, geschätzte Speichernutzung und Netzwerkaktivität hinzu. Wähle **Desktop-Widgets bearbeiten**, ordne die aktivierten Widgets an und wähle **Widget-Bearbeitung beenden**. Du kannst auch ein eigenes HTML/CSS-Widget erstellen und sein Paket importieren oder exportieren. Eigene Widgets laufen offline. [Anleitung zum Widget-Paketformat](docs/formats/WIDGETS.md)

## Daten und Sicherungskopien

Wupsy verwendet `~/Library/Application Support/Wupsy`, `~/Library/Caches/Wupsy` und die Einstellungsdomain `com.wirdschonsoftware.wupsy`. Ambient-Daten werden weder gesucht noch migriert. Native Szenen liegen unter `Wallpapers/WSS/`, Medien unter `Wallpapers/Media/` und Web-Wallpaper unter `Wallpapers/Web/`.

Erstelle und lade Mediathekssicherungen über die Einstellungen. Sicherungen sind unverschlüsselt und können private Medien, Web-Quelldateien und Metadaten enthalten. Bewahre sie vertraulich auf. Die Wiederherstellung ersetzt die Mediathek nach Bestätigung, klärt den Zustand offener Editoren und erfordert einen Neustart von Wupsy. Gesicherte Wallpaper und Wiedergabelisten bleiben inaktiv. Die Sicherung erfasst gespeicherte Projekte ohne ungesicherte Entwürfe oder Rückgängig-Verlauf. Zum Wiederherstellen muss Wupsy auch die enthaltenen Szenenfunktionen unterstützen. [Sicherungsformat](docs/formats/BACKUP-FORMAT.md) · [Sicherheit der Wiederherstellung](docs/formats/RESTORE-TRANSACTION.md)

Sichere deine Mediathek vor einem Update und bewahre diese Sicherung auf, falls du zur vorherigen Version zurückkehren möchtest. Wupsy 0.11.1 und ältere Versionen lehnen Szenen und Sicherungen mit Schriftebenen sowie mit Farbverläufen, plastischer Wirkung oder [weiteren neuen Einstellungen der Musiknoten](docs/anleitungen/MUSIKNOTEN.md#ältere-wupsy-versionen) ab, auch wenn diese ausgeschaltet sind. Wupsy 0.10.0 und ältere Versionen können außerdem Sicherungen mit verknüpften Pfaden oder Musiknotenoberflächen ablehnen. Bei Dateinamen mit zerlegbaren Zeichen wie ä oder é können 0.10.0 und ältere Versionen neue Sicherungen weder prüfen noch wiederherstellen.

## Build

Verwende für den Selbstbau Xcode mit einer über xcode-select ausgewählten Swift-6-Toolchain. Der Build nutzt `swiftbuild`, um die Lokalisierungsressourcen zu kompilieren:

```sh
swift test --build-system swiftbuild --jobs 2
bash scripts/build-app.sh
open dist/Wupsy.app
```

Das Paket verwendet den Swift-5-Sprachmodus, macOS-Systemframeworks einschließlich der systemeigenen libarchive und eine fest vorgegebene Version des Sparkle-Frameworks, die der erste Build herunterlädt. Die Paketierung zielt auf arm64; die Bereitstellung für Intel ist nicht getestet. Die Version wird aus VERSION gelesen; die Buildnummer wird in scripts/config.sh festgelegt.

Für die optionale Paketierung als Disk-Image werden Python 3.11+ und die auf feste Versionen gesetzten Layout-Werkzeuge benötigt:

```sh
python3 -m venv .venv
.venv/bin/pip install -r scripts/requirements-dmg.txt
LAYOUT_PYTHON="$PWD/.venv/bin/python" bash scripts/build-dmg.sh
```

Siehe [Bereitstellung und Signierung](docs/releases/DISTRIBUTION.md). Entwicklungsbuilds benötigen keine geheimen Signierungsdaten. [Mitwirken](CONTRIBUTING.md) beschreibt Prüfungen und die Code-Struktur; die [Sicherheitshinweise](SECURITY.md) erläutern das Melden von Problemen und den vertrauenswürdigen Umgang mit Inhalten.

[Projektwegweiser](PROJECT.md) · [Architektur](docs/ARCHITECTURE.md)

## Lizenz und Herkunft

Wupsy ist ein unabhängig weiterentwickelter Fork von [Ambient](https://github.com/Claude-Reverser/Ambient), ursprünglich von Claude-Reverser und weiteren Mitwirkenden. Die ursprüngliche [MIT-Lizenz samt Copyright-Hinweisen](LICENSE) bleibt erhalten. Die [Drittanbieterhinweise](THIRD-PARTY-NOTICES.md) nennen aktuelle Quellenangaben und historische Grenzen des Herkunftsnachweises.

Wupsy verwendet das Open-Source-Framework [Sparkle](https://sparkle-project.org/) für die automatische Updateinstallation. Vielen Dank an die Entwickler und Mitwirkenden des Sparkle-Projekts.

Für die drei ausdrücklich aufgeführten WSS-Branding-Grafiken und ihre technischen Darstellungen als Symbole beziehungsweise Hintergründe gelten gesonderte Nutzungsregeln: [Deutsch](BRANDING.md) / [English](BRANDING.en.md), mit [Brand/LICENSE](Brand/LICENSE). Unveränderte offizielle Apps, DMGs und unveränderte offizielle Quellcodekopien dürfen mit ihren Grafiken und Hinweisen weitergegeben werden. Veränderte Builds/Forks müssen diese offiziellen Grafiken ersetzen oder entfernen, sofern keine gesonderte Erlaubnis vorliegt; bereits bestehende Rechte bleiben vorbehalten. Dies schränkt weder MIT-lizenzierten Code ein noch nachträglich die Nutzung von Ambient-Assets; es werden weder exklusive Urheberrechte an KI-Grafiken noch eingetragene Markenrechte behauptet.
