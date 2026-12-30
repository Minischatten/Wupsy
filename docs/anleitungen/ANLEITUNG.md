# Wupsy-Benutzeranleitung

[English](GUIDE.md)

Diese Anleitung erklärt, wie du Wupsy installierst, Hintergrundbilder abspielst und verwaltest, Playlists nutzt, Qualität und Bildschirme einstellst und was du tun kannst, wenn etwas nicht wie erwartet funktioniert. Der eingebaute Editor hat eine eigene [Editor-Anleitung](EDITOR.de.md); jeder Effekt hat eine eigene Anleitung (siehe [Anleitungen zu jedem Thema](#anleitungen-zu-jedem-thema)).

Inhalt: [Anleitungen zu jedem Thema](#anleitungen-zu-jedem-thema) · [Installieren und aktualisieren](#installieren-und-aktualisieren) · [Grundlagen](#grundlagen) · [Mediathek und unterstützte Medien](#mediathek-und-unterstützte-medien) · [Wiedergabe und Wechsel](#wiedergabe-und-wechsel) · [Qualität, Auflösung und Bildrate](#qualität-auflösung-und-bildrate) · [Playlists](#playlists) · [Bildschirme und Unterbrechungen](#bildschirme-und-unterbrechungen) · [Performance-Diagnose](#performance-diagnose) · [Sichern und Wiederherstellen](#sichern-und-wiederherstellen) · [Häufige Fragen](#häufige-fragen) · [Wenn du eine frühere Version kennst](#wenn-du-eine-frühere-version-kennst) · [Danksagung](#danksagung)

## Anleitungen zu jedem Thema

Alle Benutzeranleitungen liegen in diesem Ordner, auf Deutsch und auf Englisch.

| Thema | Deutsch | English |
| --- | --- | --- |
| Installation, Mediathek, Wiedergabe, Playlists, Bildschirme, Sicherung (diese Anleitung) | [Benutzeranleitung](ANLEITUNG.md) | [User guide](GUIDE.md) |
| Tastaturkurzbefehle der App, Mediathek, Editor und Handbuch | [Tastaturkurzbefehle](TASTENKUERZEL.md) | [Keyboard shortcuts](SHORTCUTS.md) |
| Der Hintergrundbild-Editor: Ebenen, [Bildrotation](EDITOR.de.md#bildrotation-bildebenen-drehen), Sichern, Grenzen, Sicherungsprobleme | [Editor](EDITOR.de.md) | [Editor](EDITOR.md) |
| Strömung | [Strömung](STROEMUNG.md) | [Flow](FLOW.md) |
| Wellen | [Wellen](WELLEN.md) | [Ripple](RIPPLE.md) |
| Wolken | [Wolken](WOLKEN.md) | [Clouds](CLOUDS.md) |
| Nebel | [Nebel](NEBEL.md) | [Fog](FOG.md) |
| Regen | [Regen](REGEN.md) | [Rain](RAIN.md) |
| Gewitter | [Gewitter](GEWITTER.md) | [Storm](STORM.md) |
| Sternenfeld | [Sternenfeld](STERNENFELD.md) | [Starfield](STARFIELD.md) |
| Musiknoten | [Musiknoten](MUSIKNOTEN.md) | [Music Notes](MUSIC-NOTES.md) |
| Schrift | [Schrift](SCHRIFT.md) | [Text](TEXT.md) |
| Partikel | [Partikel](PARTIKEL.md) | [Particles](PARTICLES.md) |
| Maustrail | [Maustrail](MAUSTRAIL.md) | [Cursor Trail](CURSOR-TRAIL.md) |
| Schleim und Schleimpfütze | [Schleim](SCHLEIM.md) | [Slime](SLIME.md) |
| Blasen | [Blasen](BLASEN.md) | [Bubbles](BUBBLES.md) |

Die technischen Dokumente für Entwickler sind getrennt und werden zur Nutzung von Wupsy nicht gebraucht: [Effektbeschreibungen](../effects/WSS-EFFECTS.md) und die übrigen Dokumente im Repository.

## Installieren und aktualisieren

**Voraussetzungen.** Wupsy läuft auf Macs mit **Apple-Chip (Apple silicon)** und ist für **macOS 14 oder neuer** gedacht. Getestet wurde es auf einem physischen Mac mit M4-Max-Chip und macOS 27 sowie in virtuellen Maschinen mit macOS 26 und macOS 15. Unter macOS 15 wurden einzelne Arbeitsabläufe mit Entwicklungsbuilds geprüft, darunter Updateinstallation und automatische Entwürfe. Die Updateinstallation ist bisher nur zwischen Entwicklungsbuilds geprüft. Virtuelle Maschinen erlauben keine Aussage über Leistung oder Bildausgabe auf physischen Monitoren. Für macOS 14 fehlt der praktische Nachweis. Intel-Macs werden nicht unterstützt.

**Leistung.** Wie flüssig ein Hintergrundbild läuft, hängt von der Auflösung, der Bildwiederholfrequenz, der Zahl der Ebenen und dem Aufwand der Effekte ab. Nicht jede Szene läuft auf jedem unterstützten Mac in höchster Qualität und mit voller Bildrate. Die Leistung wurde nicht mit verschiedenen Mac-Modellen verglichen, deshalb gibt es keine Empfehlung für bestimmte Geräte. Läuft eine Szene nicht flüssig, wähle ein niedrigeres [Qualitätsprofil, eine geringere Auflösung oder Bildrate](#qualität-auflösung-und-bildrate) oder vereinfache die Szene.

**Installieren.**

1. Lade die `.dmg` unter **Assets** beim neuesten Release auf der Wupsy-GitHub-Seite herunter. Auf Wunsch kannst du sie mit der danebenliegenden `.dmg.sha256`-Datei prüfen.
2. Öffne das Diskimage und kopiere `Wupsy.app` in **Programme**. Warte, bis der Kopiervorgang beendet ist, und wirf das Diskimage aus.
3. Öffne Wupsy aus **Programme**.

Der Download trägt eine Ad-hoc-Signatur, keine Apple-Developer-ID-Signatur, und ist nicht notarisiert. macOS kann den ersten Start deshalb blockieren. Öffne dann **Systemeinstellungen → Datenschutz & Sicherheit** und gib Wupsy dort frei. Schalte dafür keine Sicherheitsfunktionen von macOS ab.

**Erster Start.** Wupsy hat kein Dock-Symbol und erscheint nicht im Programmumschalter (⌘-Tab). Du findest es als Symbol in der Menüleiste. Beim Start öffnet Wupsy sein Hauptfenster mit der Übersicht. Schließt du das Fenster, laufen Wupsy und das Hintergrundbild weiter; zum Beenden wählst du im Menü der Menüleiste **Wupsy beenden**. Danach ist wieder dein macOS-Hintergrundbild sichtbar.

**Von Version 0.11.0 oder älter aktualisieren.** Diese Versionen können Updates nicht selbst installieren. Installiere die neue Version einmal von Hand: Beende Wupsy, kopiere die neue `Wupsy.app` in **Programme** und ersetze die alte. Lass eine ältere Version nicht gleichzeitig mit der neuen laufen. Ab Version 0.11.1 kann Wupsy spätere Updates selbst installieren.

**In Wupsy aktualisieren.** Wähle **Jetzt nach Updates suchen** im Menü der Menüleiste oder schalte unter **Einstellungen → Allgemein** die Option **Automatisch nach Updates suchen** ein. Wupsy sucht dann etwa einmal am Tag nach einer neuen Version, solange es läuft. Ohne deine Zustimmung wird nichts geladen oder installiert.

1. Gibt es eine neue Version, zeigt ein Fenster ihre Nummer und die Versionshinweise.
2. Wähle **Backup erstellen und Update installieren** (empfohlen) oder **Update installieren**. **Abbrechen** ändert nichts. Das Backup ist eine normale [Sicherung der Mediathek](#sichern-und-wiederherstellen), und die Datei bleibt dir erhalten. Schlägt das Backup fehl oder brichst du es ab, installiert Wupsy das Update nicht.
3. Enthält ein offener Editor ungesicherte Änderungen, fragt Wupsy zuerst, was damit geschehen soll.
4. Wupsy lädt das Update, prüft seine Signatur, beendet sich und startet neu. Danach bestätigt eine Meldung die neue Version. Sie kann hinter dem Fenster liegen, in dem du gerade arbeitest.

Brichst du bei einer angebotenen Version ab, bietet Wupsy sie frühestens nach sieben Tagen wieder automatisch an. Selbst danach suchen kannst du jederzeit.

**Ein Update abbrechen oder unterbrechen.** Während des Ladens und Vorbereitens kannst du abbrechen, und Wupsy nimmt das Update dann zurück. Lässt sich das nicht bestätigen, sagt Wupsy es dir: Das Update wird beim Beenden dann möglicherweise noch installiert. Auch wenn Wupsy kurz vor der Installation unerwartet endet, kann das Update installiert werden. Wurde ein Update nicht abgeschlossen, suche erneut nach Updates oder installiere die neue Version von Hand.

**Speicherort der App.** Wupsy kann sich nur in einem Ordner aktualisieren, den du ändern darfst, nicht auf dem Diskimage. Normalerweise braucht ein Update kein Administratorpasswort. Ändern sich die Rechte während des Updates, kann macOS trotzdem danach fragen, und Wupsy reagiert erst wieder, wenn du geantwortet hast. Brich diese Abfrage ab und gib kein Passwort ein. Lade die neue Version stattdessen von der offiziellen Downloadseite und ersetze Wupsy selbst. Wupsy zeigt dir nach dem Abbruch einen Knopf für diese Seite.

Liegt Wupsy auf einem externen Laufwerk, kann macOS beim Aktualisieren nach dem Zugriff auf Wechselmedien fragen. Beantworte die Frage, damit das Update weitergeht. Am einfachsten aktualisierst du Wupsy im Ordner „Programme“ auf dem internen Laufwerk.

Deine Hintergrundbilder, Playlists, Favoriten und Einstellungen liegen außerhalb der App, in `~/Library/Application Support/Wupsy`, `~/Library/Caches/Wupsy` und in den Einstellungen von Wupsy. Ein Update ersetzt nur die App und lässt diese Daten an ihrem Platz. Vor einer Aktualisierung ist trotzdem eine [Sicherung](#sichern-und-wiederherstellen) sinnvoll.

**Bei der Anmeldung starten.** Schalte **Einstellungen → Allgemein → Bei der Anmeldung starten** ein. Verlangt macOS eine Freigabe, nutze **In den Anmeldeobjekten erlauben …**. Beim Start stellt Wupsy das Hintergrundbild oder die Playlist wieder her, die beim Beenden aktiv waren. Eine von dir gesetzte Pause bleibt ebenfalls erhalten.

## Grundlagen

### Das Menü der Menüleiste

Das Wupsy-Symbol in der Menüleiste zeigt oben, was Wupsy gerade tut, und bietet:

- **Wupsy öffnen** öffnet das Hauptfenster.
- **Hintergrundbilder pausieren** / **Hintergrundbilder fortsetzen** hält die Wiedergabe an oder setzt sie fort.
- **Desktop-Widgets bearbeiten** ordnet die [Desktop-Widgets](../formats/WIDGETS.md) an; der Eintrag wechselt zu **Widget-Bearbeitung beenden**.
- **Offene Editoren** erscheint, solange Editoren geöffnet sind, und holt einen verdeckten oder minimierten Editor nach vorn.
- **Nicht gesicherte Entwürfe …** zeigt Änderungen, die Wupsy beim Bearbeiten [automatisch festgehalten](EDITOR.de.md#automatische-entwürfe) hat. Eine Zahl nennt die offenen Entwürfe.
- **Einstellungen …**, eine manuelle Updateprüfung, **Über Wupsy** und **Wupsy beenden**.

### Das Hauptfenster

Die Seitenleiste führt zu **Übersicht**, **Alle Hintergrundbilder**, **Favoriten**, deinen **Playlists** und **Widgets**. Ein ausgewähltes Hintergrundbild zeigt seine Vorschau. Ein einfacher Klick auf eine Karte zeigt die Vorschau, ein Doppelklick wendet das Hintergrundbild an. Mit ⌘↵ wendest du das ausgewählte Hintergrundbild an, mit ⌘O importierst du, mit ⌘N erstellst du ein neues. Die Tastenkürzel funktionieren, solange ein Wupsy-Fenster aktiv ist; Wupsy hat keine eigene Menüleiste. Alle Kurzbefehle stehen in [Tastaturkurzbefehle](TASTENKUERZEL.md).

Weiter unten enthält die Seitenleiste die [Qualitätseinstellungen](#qualität-auflösung-und-bildrate), das aktuelle Hintergrundbild mit einer Stopptaste, die **Formatübersicht** und ein Drei-Punkte-Menü mit **Performance-Diagnose**, **Video-Cache leeren** und **Einstellungen …**.

### Anwenden, pausieren, stoppen

1. Wähle ein Hintergrundbild und doppelklicke es, drücke ⌘↵ oder wähle **Hintergrundbild anwenden**. Es läuft dann auf dem Desktop.
2. **Hintergrundbilder pausieren** (Menü der Menüleiste, oder ⇧⌘P in einem aktiven Wupsy-Fenster) hält die Wiedergabe an; **Hintergrundbilder fortsetzen** setzt sie fort.
3. **Stoppen** (im Hauptfenster) nimmt das Hintergrundbild von Wupsy vom Desktop. Dein macOS-Hintergrundbild ist wieder zu sehen, und eine laufende Playlist endet.

**Pausieren und Stoppen sind verschieden.** Eine Pause behält das Hintergrundbild und deine Position; Stoppen entfernt es. Erneutes Anwenden eines Hintergrundbilds oder das Aktivieren einer Playlist beendet eine von dir gesetzte Pause.

Was eine Pause festhält, hängt von der Art ab:

| Art | Während der Pause | Beim Fortsetzen |
| --- | --- | --- |
| Native Szene, Bild, Video, animiertes GIF | Das letzte Bild bleibt auf dem Desktop stehen. | Animation, Video oder GIF laufen an der gehaltenen Position weiter. |
| Web-Hintergrundbild | Die Seite wird entladen. | Die Seite wird neu geladen und beginnt von vorn; Änderungen, die die Seite vorgenommen hatte, gehen verloren. |

Beim erneuten Start mit gesetzter Pause zeigt Wupsy nach der Vorbereitung das Bild, die ruhende Szene oder das erste Bild von GIF oder Video. Auch bei einer Playlist läuft die Wechselzeit noch nicht. Eine pausierte HTML-Seite bleibt entladen. Erst **Fortsetzen** lädt sie neu.

Die Vorschauen in der Mediathek und im Editor laufen unabhängig vom Desktop und werden durch die Pause nicht angehalten.

### Einstellungen

Wähle **Einstellungen …** im Menü der Menüleiste oder im Drei-Punkte-Menü des Hauptfensters.

| Reiter | Inhalt |
| --- | --- |
| **Allgemein** | **Bei der Anmeldung starten**, **Automatisch nach Updates suchen** |
| **Darstellung** | **Größe der Bedienoberfläche** 100 %, 125 % oder 150 % für Wupsy-Fenster; Canvas-Zoom und Wallpaper-Auflösung sind davon unabhängig |
| **Mediathek** | **Mediathek sichern …**, **Mediathek wiederherstellen …** |
| **Wiedergabe** | **Alle Bildschirme**, **Bei Batteriebetrieb pausieren**, **Energiesparen** (siehe [Bildschirme und Unterbrechungen](#bildschirme-und-unterbrechungen)) |

## Mediathek und unterstützte Medien

### Hintergrundbilder hinzufügen

Wähle **Hintergrundbild hinzufügen** oder **Hintergrundbild importieren …** (⌘O) oder ziehe Dateien oder Projektordner ins Hauptfenster. **Neues Hintergrundbild …** (⌘N) öffnet den Editor mit einer neuen nativen Szene. Beim Import wird der Inhalt in die Mediathek kopiert; deine Originale bleiben, wo sie sind. Wer dieselbe Datei erneut importiert, erhält eine eigene Kopie. Gelingt bei mehreren Elementen nur ein Teil, nennt das Ergebnis, was importiert wurde und was nicht.

| Art | Was du importierst | Hinweise |
| --- | --- | --- |
| Bild | PNG, JPEG, HEIC, TIFF | Statisches Hintergrundbild. |
| Animiertes GIF | GIF | Läuft auf dem Desktop; die Vorschau in der Mediathek zeigt das erste Bild. |
| Video | MP4, MOV, M4V | Wird wiederholt abgespielt. Es braucht einen Codec, den macOS abspielen kann, etwa H.264 oder HEVC. |
| Web | Eine einzelne HTML-Datei oder ein Projektordner mit `index.html` auf oberster Ebene | Siehe unten. |
| Native Szene | Ein Projektordner mit `scene.wss.json` oder diese Datei selbst | Öffnet im [Editor](EDITOR.de.md). Wallpaper-Engine-Projekte, PKG/TEX-Dateien und externe Shader werden nicht unterstützt. |

**Web-Hintergrundbilder.** Eine ausgewählte HTML-Datei wird **allein** importiert; sonst wird nichts aus ihrem Ordner kopiert. Verwendet die Seite weitere lokale Dateien wie Stylesheets, Skripte oder Bilder, importiere den ganzen Projektordner mit `index.html` auf oberster Ebene. Der Ordner wird vollständig kopiert; wähle daher nur einen Ordner, der zum Hintergrundbild gehört. Enthält ein Ordner ein Web-Projekt ohne `index.html` auf oberster Ebene, weist Wupsy darauf hin; benenne die Startseite in `index.html` um und importiere erneut. Web-Hintergrundbilder führen Skripte aus und dürfen das Netzwerk nutzen. Importiere nur Inhalte, denen du vertraust. Die Qualitätseinstellungen können beliebige Webseiten nicht begrenzen. Web-Hintergrundbilder zeigen in der Mediathek ein Standbild, das im Hintergrund erzeugt wird.

**Native Szenen.** Wählst du einen Szenenordner zusammen mit den Dateien aus, auf die seine `scene.wss.json` verweist, importiert Wupsy die Szene einmal. Dateien im Ordner, auf die die Szene nicht verweist, werden nicht kopiert. Eine Szene, die eine neuere Wupsy-Version gesichert hat, kann eine ältere Version ablehnen; die Meldung nennt dann die Version.

### Grenzen und ungültige Dateien

Wupsy prüft Dateien beim Importieren und Anwenden und erklärt, was nicht stimmt:

| Was | Grenze |
| --- | --- |
| Bilder | bis zu 150.000.000 Pixel insgesamt und 32.768 Pixel je Seite; keine Dateigrößengrenze |
| Animierte GIFs | eine Leinwand von bis zu 16.777.216 Pixeln (4096 × 4096) und 8192 Pixeln je Seite; bis zu 20.000 Einzelbilder |
| Web-Projektordner | bis zu 50.000 Dateien und Ordner, höchstens 29 Ebenen tief, ohne Doppelpunkte, umgekehrte Schrägstriche oder Finder-Aliasse in Namen |

Bei einem Web-Ordner ab 2.000 Dateien oder ab 1 GiB fragt Wupsy vorher nach. Außerdem braucht der Import genügend freien Speicherplatz auf dem Volume der Mediathek, einschließlich einer Reserve. Abgeschnittene oder beschädigte Dateien werden beim Import abgewiesen. Bei großen Animationen schlägt die Meldung vor, das GIF in MP4 umzuwandeln. Dateien, die schon vor Einführung einer Grenze gespeichert wurden, bleiben in der Mediathek; ihre Vorschau zeigt dann eine Warnung, und beim Anwenden nennt Wupsy den Grund, bevor das laufende Hintergrundbild angerührt wird.

Schlägt ein Import fehl, bietet die Meldung **Details** mit technischen Angaben, die du kopieren kannst. Nur eine höhere Szenenversion oder eine unbekannte Funktion deutet darauf hin, dass eine neuere Wupsy-Version helfen kann.

### Verwalten

- **Suchen** und die Filter **Alle**, **Video**, **Bilder**, **GIF**, **Web** und **Szenen** grenzen die Liste ein.
- Das Herz markiert einen **Favoriten**; **Favoriten** zeigt nur diese.
- Drücke die Eingabetaste bei einem ausgewählten Hintergrundbild oder wähle **Umbenennen …**, um es umzubenennen.
- Ziehe Karten, um die Reihenfolge zu ändern. Bei fokussiertem Raster bewegen die Pfeiltasten die Auswahl, und die Vorschau folgt.
- Das Kontextmenü einer Karte bietet außerdem **Hintergrundbild bearbeiten …** (für Szenen sowie für PNG-, JPEG-, HEIC- und TIFF-Bilder; wie der Editor ein Bild speichert, steht unter [Bilder hinzufügen und ersetzen](EDITOR.de.md#bilder-hinzufügen-und-ersetzen)), **Hintergrundbild anwenden**, **Zu Playlist hinzufügen**, **Im Finder anzeigen** und **Wallpaper aus der Mediathek entfernen**. Das Entfernen löscht die Kopie von Wupsy; deine Originaldateien bleiben erhalten.
- **Video-Cache leeren** im Drei-Punkte-Menü löscht nicht verwendete optimierte Videokopien. Dateien, die gerade laufen, bleiben erhalten.

## Wiedergabe und Wechsel

Wechselst du das Hintergrundbild von Hand, durch Aktivieren einer Playlist oder durch den automatischen Wechsel, **bleibt das bisherige Hintergrundbild sichtbar, bis das neue bereit ist**. Das gilt auch während der ersten Aufbereitung eines Videos und bei einem Vorbereitungsfehler; dann bleibt das alte Hintergrundbild stehen, und Wupsy meldet das Problem. Ein Wechsel wird nicht automatisch wiederholt.

- Die Vorbereitung mancher Medien braucht Zeit, zum Beispiel bei einem Video, das eine optimierte Kopie braucht, oder bei einem großen GIF oder einer Webseite. Ist ein Video, GIF oder Web-Hintergrundbild nach 20 Sekunden nicht bereit, schlägt der Wechsel fehl, und das alte Hintergrundbild bleibt.
- Wählst du während eines ausstehenden Wechsels etwas anderes, ersetzt das die ausstehende Auswahl.
- Eine Pause, der Ruhezustand oder ein fehlender Bildschirm verwirft deine Auswahl nicht. Wupsy bereitet sie danach erneut vor.
- Das Anwenden eines Hintergrundbilds von Hand beendet den Wechsel einer laufenden Playlist, behält aber die Playlist. **Stoppen** beendet die Wiedergabe und entfernt auch das Hintergrundbild.
- Es gibt keine Garantie, dass ein Wechsel ohne Verzögerung oder immer erfolgreich abläuft; sehr große oder aufwendige Medien können spürbar länger brauchen.

**Animierte GIFs.** Große oder lange GIFs brauchen viel Speicher, benötigen länger für die Vorbereitung und können langsamer laufen als im Original. Wie stark, hängt von der Leinwand, der Zahl der Einzelbilder und dem Qualitätsprofil ab; am meisten braucht Original. Bei sehr großen Animationen ist ein geeignetes Videoformat oft die bessere Wahl. Es gibt keine allgemeine Dateigrößengrenze, aber die oben genannten Grenzen für Leinwand und Einzelbilder gelten.

**Videoprobleme.** Stockt ein Video, versucht Wupsy selbst, es wiederherzustellen. Scheitert das wiederholt, bleibt das Hintergrundbild erhalten, und die Meldung bittet dich, **Fortsetzen** zu wählen oder eine andere Datei zu probieren.

## Qualität, Auflösung und Bildrate

Das **Qualitätsprofil** im Hauptfenster bestimmt, wie viel Aufwand Wupsy treibt:

| Profil | Szenen | Videos | Bilder und GIFs |
| --- | --- | --- | --- |
| **Original** (Standard) | höhere Rendergrenzen | laufen unverändert, ohne Neukodierung | werden innerhalb der Bildschirm- und Profilgrenzen dekodiert |
| **Ausgewogen** | Kantenlänge bis 2560 Pixel, bis 30 FPS | eine HEVC-Kopie entsteht nur, wenn die Quelle größer oder schneller ist | werden innerhalb der Grenzen dekodiert |
| **Effizient** | Kantenlänge bis 1280 Pixel, bis 24 FPS | eine HEVC-Kopie entsteht nur, wenn die Quelle größer oder schneller ist | werden innerhalb der Grenzen dekodiert |

Für Szenen erscheinen **Auflösung** (**Standard** oder **HiDPI**) und **FPS** (24, 30 oder 60), solange eine Szene ausgewählt ist oder läuft. Das Profil kann sie senken. Die tatsächlich erreichte Bildrate hängt von der Bildwiederholfrequenz deines Displays ab: Sie ist die Bildwiederholfrequenz geteilt durch eine ganze Zahl. Auf einem 60-Hz-Display ergeben 24 FPS daher etwa 20 FPS, auf einem 120-Hz-Display genau 24 FPS. Die Bildrate von Videos ändert die FPS-Einstellung nicht, und die Bildrate eines Web-Hintergrundbilds hängt von seinem Projekt ab. Optimierte Videokopien liegen in einem Cache begrenzter Größe; deine Originale werden nie verändert.

Die erste optimierte Kopie eines Videos kann während der Erstellung zusätzliche Prozessor- und Grafikleistung beanspruchen. Niedrigere Profile verringern die Last, aber Wupsy sagt keine festen Werte für Geschwindigkeit oder Speicher zu: Was du siehst, hängt von den Medien, deinem Mac und dem Bildschirm ab.

**Einstellungen ändern, während ein Hintergrundbild läuft.** Qualität, Auflösung und Bildrate ändern sich, ohne Szenen, Bilder, GIFs und Videos neu zu starten: Das aktuelle Hintergrundbild bleibt sichtbar. Bei einem Video läuft die aktuelle Datei weiter, bis die neue Kopie bereit ist; dabei kann das Bild kurz stillstehen. Während einer Pause wird die Änderung beim Fortsetzen angewendet. Web-Hintergrundbilder werden neu geladen.

## Playlists

Eine Playlist spielt mehrere Hintergrundbilder nacheinander ab, der Reihe nach oder zufällig.

### Erstellen und bearbeiten

1. Wähle in der Seitenleiste **Neue Playlist …** und gib einen Namen ein.
2. Öffne die Playlist. Rechts listet **Aus Mediathek hinzufügen** deine Hintergrundbilder auf; füge die gewünschten hinzu. **Aus Playlist entfernen** nimmt eines wieder heraus.
3. Ziehe Einträge, um die Reihenfolge zu ändern, oder nutze **Nach oben verschieben** und **Nach unten verschieben** im Kontextmenü eines Eintrags.
4. Stelle **Wechsel alle** auf 1, 5, 15 oder 30 Minuten oder 1, 2, 6 oder 24 Stunden. Die Intervalle von 5 und 10 Sekunden sind für Tests; bei sehr kurzen Intervallen bleibt wenig Zeit, das nächste Hintergrundbild vorzubereiten.
5. Stelle den **Wiedergabemodus** auf **Der Reihe nach** oder **Zufällig**. Zufällig spielt jeden Eintrag einmal pro Runde und vermeidet eine sofortige Wiederholung.

Hintergrundbilder können in mehreren Playlists vorkommen. Eine Playlist benennst du über ihr Kontextmenü in der Seitenleiste um oder löschst sie dort. Das Löschen einer Playlist löscht kein Hintergrundbild.

### Starten und beenden

Schalte **Automatischen Wechsel aktivieren** ein oder doppelklicke die Playlist in der Seitenleiste. Eine Playlist braucht mindestens zwei verschiedene Hintergrundbilder, die in der Mediathek verfügbar sind. Es wechselt immer nur eine Playlist; schaltest du eine andere ein, ersetzt sie die erste. Das Ausschalten behält das angezeigte Hintergrundbild. Eine Playlist, die beim Beenden aktiv war, startet beim nächsten Start mit einem vollen Intervall wieder.

Wird das erste Hintergrundbild einer Playlist noch vorbereitet, kann der Schalter auch die Aktivierung abbrechen. Die bisherige Playlist läuft dann weiter.

### Einen Eintrag wählen

- Ein **einfacher Klick** auf einen Eintrag markiert ihn nur. Es wird nichts abgespielt.
- Ein **Doppelklick** spielt die Playlist ab diesem Eintrag ab (VoiceOver: **Ab hier abspielen**). In einer aktiven Playlist ist das ein Sprung, in einer inaktiven startet er die Playlist bei diesem Eintrag. Doppelklickst du den Eintrag, der gerade zu sehen ist, beginnt nur sein Intervall von Neuem.
- Markierung und Beschriftung **Aktuell** sind verschieden: **Aktuell** nennt immer den Eintrag auf dem Desktop. Läuft die Playlist, folgt die Markierung dem angezeigten Eintrag. Die Liste scrollt nur beim Öffnen der Seite dorthin.
- Hintergrundbilder in der Mediathek wirken weiterhin für sich: Wendest du dort eines an, endet der automatische Wechsel.

Das **volle Intervall beginnt, wenn ein Eintrag tatsächlich angezeigt wird**, nicht bei der Auswahl. Lässt sich ein Eintrag nicht abspielen, bleibt das angezeigte Hintergrundbild stehen, die Playlist behält ihre Restzeit, und eine Meldung erscheint.

### Pausen und Unterbrechungen

Pause, Ruhezustand und ein fehlender Bildschirm halten den automatischen Wechsel und seine Restzeit an. Danach macht Wupsy ohne Aufholen weiter. Eine vorübergehende Unterbrechung beendet eine Playlist nie, ebenso wenig eine Änderung von Qualität oder Bildrate. Ein fälliger Wechsel wird nach der Unterbrechung noch einmal vorbereitet. Nur ein echter Wiedergabefehler, das Anwenden von etwas anderem, **Stoppen** oder das Beenden von Wupsy beendet den Wechsel.

Videos brauchen Vorbereitung. Eine Playlist bereitet das nächste Video vorab auf; bei sehr kurzen Intervallen kann der erste Durchlauf trotzdem länger dauern, und ein Wechsel kann dann später als zur eingestellten Zeit erfolgen.

Solange ein Wechsel aussteht, kann seine Playlist nicht gelöscht und ihr Modus nicht geändert werden; Name, Einträge, Reihenfolge und Intervall bleiben bearbeitbar. Solange eine Aktivierung aussteht, sind Einträge, Reihenfolge, Intervall, Modus und Löschen für die beteiligten Playlists gesperrt. Das Ausschalten der Playlist hebt die Sperren auf.

## Bildschirme und Unterbrechungen

**Alle Bildschirme** (**Einstellungen → Wiedergabe**, standardmäßig an) spielt dasselbe Hintergrundbild auf jedem angeschlossenen Bildschirm ab. Ausgeschaltet wird nur der Hauptbildschirm verwendet. Die Änderung gilt sofort. Wupsy ordnet verschiedenen Bildschirmen keine unterschiedlichen Hintergrundbilder zu.

Wupsy pausiert von selbst und zeigt den Grund in seinem Status, wenn:

| Grund | Statustext | Wann er gilt |
| --- | --- | --- |
| Du hast pausiert | Manuell pausiert | bis du fortsetzt |
| Ruhezustand des Bildschirms | Display im Ruhezustand | bis der Bildschirm aufwacht |
| Sitzung inaktiv | Sitzung inaktiv | zum Beispiel, wenn ein anderer Benutzer aktiv ist |
| Batterie | Batteriebetrieb | wenn **Bei Batteriebetrieb pausieren** an ist (Standard) |
| Energiesparen | Stromsparmodus, Pausiert zum Abkühlen | wenn **Energiesparen** an ist (Standard), im Stromsparmodus und bei hoher Temperatur |
| Speicher | Pausiert · kritischer Speicherdruck | wenn macOS kritisch wenig Arbeitsspeicher hat |

Sind alle Gründe weggefallen, läuft die Wiedergabe von selbst weiter. Nur eine Pause, die du selbst gesetzt hast, wartet auf dich. Auf einem Laptop ist **Bei Batteriebetrieb pausieren** der häufigste Grund, warum sich nichts bewegt; schalte es unter **Einstellungen → Wiedergabe** aus, um auch im Batteriebetrieb weiterzuspielen.

**Ruhezustand und Aufwachen.** Nach dem Aufwachen wartet Wupsy, bis sich die Bildschirme beruhigt haben, und setzt dann fort. Ein Bildschirm, der beim Aufwachen kurz verschwindet, beendet die Wiedergabe nicht. Wird ein Bildschirm abgezogen und kommt zurück, nimmt Wupsy ihn wieder in Betrieb; ohne jeden Bildschirm wartet das Hintergrundbild, bis einer zurückkehrt. Web-Hintergrundbilder werden neu aufgebaut, wenn sich die Bildschirmkonfiguration wirklich ändert. Fällt in dieser Zeit ein Wechsel an, wird er danach erneut vorbereitet.

Diese Fälle wurden mit simulierten Bildschirmen und mit einem HDMI-Aufbau getestet. Andere Aufbauten mit mehreren physischen Bildschirmen wurden nicht überprüft, und Wupsy sagt nicht zu, mit jeder Bildschirmkonfiguration zu funktionieren. Wupsy pausiert noch nicht von selbst, wenn eine andere App im Vollbild läuft; nutze dafür **Hintergrundbilder pausieren**.

## Performance-Diagnose

Wähle **Performance-Diagnose** im Drei-Punkte-Menü des Hauptfensters, um ein kleines Fenster zu öffnen, das über anderen Fenstern schwebt und bei jedem Start geschlossen beginnt. Spielen mehrere Bildschirme ab, wähle den Bildschirm aus. Es misst, solange es geöffnet ist, und hört beim Schließen auf. Es zeigt eine kompakte Ansicht und unter **Weitere Informationen** eine erweiterte. Bildmessungen gibt es nur für native Szenen; bei anderen Hintergrundbildern zeigt das Fenster nur den Wiedergabestatus.

| Wert | Bedeutung |
| --- | --- |
| **Renderer-Status** | Läuft, Pausiert, Bei Bedarf oder Renderfehler |
| **Ziel-FPS** | die vom Grafiksystem angeforderte Bildrate |
| **Präsentierte FPS** | pro Sekunde von Metal bestätigte Präsentationen; ein Strich bedeutet, dass es keine Rate gibt |
| **GPU-Abschlüsse/s** | pro Sekunde abgeschlossene Grafikaufträge |
| **CPU-Kodierdauer**, **GPU-Renderzeit** | mittlere Zeiten pro Bild |
| **Prozess-CPU-Auslastung** | Prozessorzeit von Wupsy; ein voll ausgelasteter Prozessorkern entspricht 100 %, Werte über 100 % sind daher möglich |
| **Prozessspeicher**, **Metal-Speicher** | Speicher, der Wupsy zugerechnet wird, und Grafikspeicher; sie können sich überschneiden, addiere sie daher nicht |

Ziel, Präsentation und Abschluss unterscheiden sich mit Absicht: Das Ziel ist die Anforderung, Präsentationen sind das, was Metal bestätigt hat, und Abschlüsse sind fertige Grafikaufträge. Bei einem verdeckten Desktop meldet macOS möglicherweise wenige oder keine Präsentationen, obwohl die Szene weiterläuft. Ein einzelner Wert sagt nicht, ob der Speicherverbrauch normal ist. Der Editor hat in der Live-Vorschau eine eigene Diagnose (das Tachometersymbol), die unabhängig läuft.

## Sichern und Wiederherstellen

Unter **Einstellungen → Mediathek**:

- **Mediathek sichern …** schreibt eine `.wssbackup`-Datei. Sie enthält deine Hintergrundbilder, Playlists, Favoriten, die gesicherten Wiedergabeeinstellungen und deine Widget-Einrichtung. Aufgenommen werden nur **gesicherte** Änderungen, keine [automatischen Entwürfe](EDITOR.de.md#automatische-entwürfe) aus dem Editor und kein Rückgängig-Verlauf. Die Größe der Bedienoberfläche, der Anmeldeeintrag und Bildschirmpositionen gehören nicht dazu, ebenso wenig die optimierten Videokopien.
- **Mediathek wiederherstellen …** ersetzt nach deiner Bestätigung die aktuelle Mediathek durch die Sicherung. Während der Wiederherstellung endet die Wiedergabe, offene Editoren werden zuerst geklärt (bei ungesicherten Änderungen fragt Wupsy nach), und danach muss Wupsy neu gestartet werden. Wiederhergestellte Hintergrundbilder und Playlists sind zunächst nicht aktiv.

Eine Sicherung ist **nicht verschlüsselt** und kann private Bilder, Web-Quellen und Metadaten enthalten; bewahre sie daher privat auf. Fehlen Quelldaten eines Hintergrundbilds in der Mediathek, scheitert die Sicherung. Eine optimierte Kopie reicht nicht aus. Die Schriften von [Schriftebenen](SCHRIFT.md#wenn-eine-schriftart-fehlt) sind nicht in der Sicherung, nur ihre Namen. Eine Sicherung mit neuen Szenenfunktionen wie Schriftebenen, Partikeln, Bildrotation oder verknüpften Pfaden solltest du in einer Version wiederherstellen, die diese Funktionen unterstützt. Während eine Sicherung oder Wiederherstellung läuft, warten andere Änderungen an der Mediathek.

Erstelle **vor einem Update** eine Sicherung deiner Mediathek. Installiert Wupsy ein Update selbst, bietet es dir das an. Bewahre die Sicherung auf, falls du später zur vorherigen Wupsy-Version zurückkehren möchtest. Sicherungen aus neueren Versionen lassen sich mit älteren Versionen möglicherweise nicht wiederherstellen.

## Häufige Fragen

**Ein neues Hintergrundbild erscheint nicht sofort.** Das alte bleibt, bis das neue bereit ist. Videos, große GIFs und Webseiten brauchen Zeit; nach 20 Sekunden schlägt der Wechsel fehl, und du erhältst eine Meldung. Siehe [Wiedergabe und Wechsel](#wiedergabe-und-wechsel).

**Nichts bewegt sich.** Sieh dir den Status im Menü der Menüleiste an. Pause, Batterie, Stromsparmodus, Hitze oder Ruhezustand des Bildschirms halten die Wiedergabe an, siehe [Bildschirme und Unterbrechungen](#bildschirme-und-unterbrechungen).

**Was ist der Unterschied zwischen Pausieren und Stoppen?** Pausieren behält Hintergrundbild und Position und setzt fort; Stoppen entfernt das Hintergrundbild und beendet den Playlist-Wechsel.

**Ein Web-Hintergrundbild beginnt nach einer Pause von vorn.** Webseiten werden während einer Pause entladen, um Ressourcen freizugeben, und beim Fortsetzen neu geladen.

**Eine Datei lässt sich nicht importieren.** Lies die Meldung: Sie nennt die Grenze oder die fehlende Datei. Prüfe das Format, die [Grenzen](#grenzen-und-ungültige-dateien), ob ein Web-Ordner eine `index.html` auf oberster Ebene hat und ob die Datei vollständig ist.

**Ein großes GIF braucht viel Speicher.** Das gehört zu großen oder langen Animationen, besonders im Profil Original. Wähle Ausgewogen oder Effizient, verkleinere die Animation oder wandle sie in MP4 um.

**Im Editor lässt sich kein Effekt hinzufügen.** Eine Beschriftung unter der Ebenenliste nennt die Ursache, etwa die Grenze von 32 Effekten je Bild oder 256 Effektdurchläufen je Hintergrundbild oder eine fehlende Bildebene. Siehe [Ressourcengrenzen in der Editor-Anleitung](EDITOR.de.md#ressourcengrenzen).

**Wupsy wurde beim Bearbeiten unerwartet beendet.** Nach dem nächsten Start zeigt Wupsy die automatisch angelegten Entwürfe. Stelle einen Entwurf wieder her und sichere ihn. Die Änderungen der letzten Sekunden können fehlen. Siehe [Automatische Entwürfe](EDITOR.de.md#automatische-entwürfe).

**Sind automatische Entwürfe eine Sicherung?** Nein. Sie halten nur nicht gesicherte Änderungen im Editor fest. Deine ganze Mediathek schützt [Mediathek sichern …](#sichern-und-wiederherstellen).

**Eine Szene lässt sich nicht sichern.** Die Meldung sagt dir, was passiert ist und ob dein letzter gesicherter Stand unversehrt ist. Siehe [Sicherungsprobleme und temporäre Dateien](EDITOR.de.md#sicherungsprobleme-und-temporäre-dateien).

**Die Playlist lässt sich nicht einschalten.** Sie braucht mindestens zwei verschiedene, verfügbare Hintergrundbilder. Solange ein anderer Wechsel aussteht, sind manche Aktionen gesperrt, bis er abgeschlossen ist oder du die Playlist ausschaltest.

**Wupsy kann an seinem Ort nicht aktualisiert werden.** Wupsy liegt auf einem Diskimage, oder du darfst seinen Ordner nicht ändern. Beende Wupsy, bewege es in **Programme** und öffne es von dort, siehe [Installieren und aktualisieren](#installieren-und-aktualisieren).

**Die Suche nach Updates klappt nicht.** Hast du die Prüfung selbst gestartet, nennt die Meldung die Ursache, wenn Wupsy sie sicher kennt. Es wurde nichts geladen oder verändert. Aus der Meldung heraus kannst du erneut suchen oder die Downloadseite öffnen. Automatische Prüfungen bleiben still, wenn sie fehlschlagen.

| Meldung | Was du tun kannst |
|---|---|
| macOS meldet, dass keine Internetverbindung besteht. | Prüfe deine Verbindung und suche dann erneut. |
| Der Update-Server konnte nicht erreicht werden. | Öffne eine andere Webseite. Klappt das, versuche es später erneut. |
| Der Update-Server hat nicht rechtzeitig geantwortet. | Versuche es später erneut. |
| Auf dem Server fehlen zurzeit die Updateinformationen. | Es kann trotzdem eine neue Version geben. Versuche es später erneut oder sieh auf der Downloadseite nach. |
| Der Update-Server meldet eine Störung. | Versuche es später erneut, du selbst kannst nichts daran ändern. |
| Die Updateinformationen konnten nicht gelesen werden. | Versuche es später erneut. |
| Die genaue Ursache ist nicht bekannt. | Versuche es später erneut. Bleibt es dabei, nutze die Downloadseite. |
| Wupsy konnte nicht bestätigen, dass das Update unverändert vom Entwickler stammt. | Lade Wupsy nur von der offiziellen Downloadseite. |

**macOS blockiert Wupsy beim ersten Start.** Gib es unter **Systemeinstellungen → Datenschutz & Sicherheit** frei, siehe [Installieren und aktualisieren](#installieren-und-aktualisieren).

**Wo liegen meine Daten?** In `~/Library/Application Support/Wupsy` (Hintergrundbilder, Playlists) und `~/Library/Caches/Wupsy` (optimierte Videos und Vorschaubilder). Nutze eine [Sicherung](#sichern-und-wiederherstellen), statt diese Ordner zu kopieren.

## Wenn du eine frühere Version kennst

Für Benutzer von Wupsy 0.9.0 und früher sind diese Verhaltensweisen anders oder neu:

- Ein neues Hintergrundbild löst das alte erst ab, wenn es bereit ist, auch bei Videos und zwischen Playlist-Einträgen.
- Qualität, Bildrate und Auflösung lassen sich ändern, während ein Hintergrundbild läuft, ohne dass es verschwindet.
- In Playlists spielt ein Doppelklick ab einem Eintrag; ein einfacher Klick markiert ihn nur.
- Beim Import und Anwenden werden Bilder, GIFs und Web-Ordner gegen Grenzen geprüft, und Ablehnungen werden erklärt.
- Der Editor erklärt erreichte Grenzen in verständlichen Worten, benennt fehlende temporäre Dateien und kann Farben und HEX-Werte kopieren und einfügen. Siehe die [Editor-Anleitung](EDITOR.de.md).

Wenn du Wupsy 0.11.0 oder früher benutzt hast, sind auch diese Funktionen neu:

- Wupsy kann Updates selbst installieren. Siehe [Installieren und aktualisieren](#installieren-und-aktualisieren).
- Der Editor hält nicht gesicherte Änderungen als [automatische Entwürfe](EDITOR.de.md#automatische-entwürfe) fest.
- Nach dem Sichern entfernt Wupsy ungenutzte Dateien aus dem Projekt des Hintergrundbilds, wenn es [sicher feststellen kann, dass sie nicht mehr gebraucht werden](EDITOR.de.md#sichern-sichern-unter-und-schließen). Andere Dateien bleiben erhalten.

Wenn du Wupsy 0.11.1 oder früher benutzt hast, kommen diese Funktionen hinzu:

- [Schriftebenen](SCHRIFT.md) setzen eigenen Text auf dein Hintergrundbild, fest, bewegt oder entlang eines Pfads.
- Musiknoten können einen [Farbverlauf](MUSIKNOTEN.md#noten-mit-einem-farbverlauf-färben) tragen und [plastisch mit Licht und Material](MUSIKNOTEN.md#plastische-noten-mit-licht-und-material) wirken.
- Jeder Effekt lässt sich [einzeln](EDITOR.de.md#einzelne-einstellungen-zurücksetzen) oder [im Ganzen](EDITOR.de.md#einen-ganzen-effekt-zurücksetzen) auf Standardwerte zurücksetzen.
- Schlägt eine selbst gestartete Suche nach Updates fehl, nennt Wupsy die [Ursache](#häufige-fragen), wenn es sie sicher kennt.

Hintergrundbilder und Sicherungen mit Schriftebenen oder den neuen Einstellungen der Musiknoten kannst du in Wupsy 0.11.1 und früher [nicht öffnen](MUSIKNOTEN.md#ältere-wupsy-versionen).

## Danksagung

Wupsy verwendet das Open-Source-Framework [Sparkle](https://sparkle-project.org/) für die automatische Updateinstallation. Vielen Dank an die Entwickler und Mitwirkenden des Sparkle-Projekts.
