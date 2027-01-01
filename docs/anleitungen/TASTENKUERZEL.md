# Tastaturkurzbefehle

[English](SHORTCUTS.md)

Dieses Kapitel listet die Tastaturkurzbefehle, die Wupsy selbst bereitstellt, nach dem Ort geordnet, an dem sie wirken. Die meisten gelten nur in einem bestimmten Fenster oder Zustand; die letzte Spalte nennt die Bedingung. Die Menüleiste von macOS wird nicht genutzt: Wupsy lebt in der Menüleiste und hat keine eigene Menüleiste, daher wirken die Kurzbefehle, solange ein Wupsy-Fenster aktiv ist. Grundlagen stehen in der [Benutzeranleitung](ANLEITUNG.md#grundlagen), der Editor in der [Editor-Anleitung](EDITOR.de.md).

Inhalt: [Symbole](#symbole) · [Überall in Wupsy](#überall-in-wupsy) · [Mediathek und Wiedergabe](#mediathek-und-wiedergabe) · [Hintergrundbild-Editor](#hintergrundbild-editor) · [Handbuch und Suche](#handbuch-und-suche) · [Der Handbuch-Kurzbefehl auf anderen Tastaturen](#der-handbuch-kurzbefehl-auf-anderen-tastaturen)

## Symbole

| Symbol | Taste |
| --- | --- |
| ⌘ | Befehl (Command) |
| ⌥ | Wahl (Option) |
| ⌃ | Control |
| ⇧ | Umschalt (Shift) |
| ↑ ↓ ← → | Pfeiltasten |
| ↵ | Return |
| ⌫ / ⌦ | Löschen (Rückschritt) / Vorwärts löschen |
| Esc | Escape |

Eine Kombination wie ⇧⌘P bedeutet: Umschalt und Befehl halten und P drücken.

## Überall in Wupsy

| Tasten | Funktion | Kontext |
| --- | --- | --- |
| ⌘? | Öffnet das Handbuch oder holt es nach vorn, wenn es schon offen ist | Ein Wupsy-Fenster ist aktiv; siehe [der Handbuch-Kurzbefehl auf anderen Tastaturen](#der-handbuch-kurzbefehl-auf-anderen-tastaturen) |
| ⌘W | Schließt das aktive Wupsy-Fenster | Ein Editor mit ungesicherten Änderungen fragt vorher nach |
| ⌘Q | Beendet Wupsy | Nur bei geöffnetem Menü der Menüleiste |
| ↵ / Esc | Bestätigt / bricht einen Dialog ab | Ein Dialog oder Blatt ist offen; bei Warnungen ist die harmlose Taste die, die deine Arbeit erhält |
| Esc | Schließt die vergrößerte Vorschau | Die vergrößerte Vorschau ist offen |

## Mediathek und Wiedergabe

| Tasten | Funktion | Kontext |
| --- | --- | --- |
| ⌘↵ | Wendet das gewählte Hintergrundbild an | Hauptfenster; nicht in einem Editor |
| ⇧⌘P | Pausiert oder setzt Hintergrundbilder fort | Hauptfenster; braucht ein aktives Hintergrundbild; nicht in einem Editor |
| ⌘O | Importiert Hintergrundbilder | Nicht in einem Editor und nicht während die Mediathek wiederhergestellt wird |
| ⌘N | Erstellt ein neues Hintergrundbild im Editor | Hauptfenster |
| ← → ↑ ↓ | Bewegt die Auswahl zwischen den Karten; die Vorschau folgt | Das Raster der Hintergrundbilder hat den Fokus |
| ↵ | Benennt das gewählte Hintergrundbild um | Das Raster hat den Fokus |
| ⌫ oder ⌦ | Entfernt das gewählte Hintergrundbild aus der Mediathek, wie **Wallpaper aus der Mediathek entfernen** im Kontextmenü | Das Raster hat den Fokus; deine Originaldateien bleiben |
| ⌫ oder ⌦ | Öffnet die Bestätigung zum Löschen der gewählten Playlist | Die gewählte Playlist in der Seitenleiste hat den Fokus; ihre Hintergrundbilder bleiben in der Mediathek |
| ⌫ oder ⌦ | Entfernt das markierte Hintergrundbild aus der Playlist | Der markierte Eintrag in der Playlist-Reihenfolge hat den Fokus; das Hintergrundbild bleibt in der Mediathek und in anderen Playlists |
| Esc | Bricht das Verschieben einer Karte ab | Während des Ziehens |

Für **Stoppen** und **Zurück zur gesicherten Version** gibt es keine Kurzbefehle; nutze die Tasten und Menüs. Siehe [Verwalten](ANLEITUNG.md#verwalten) und [Anwenden, pausieren, stoppen](ANLEITUNG.md#anwenden-pausieren-stoppen).

## Hintergrundbild-Editor

Der Editor hat ein eigenes Fenster. Manche Kurzbefehle hängen davon ab, welcher Teil den Fokus hat.

| Tasten | Funktion | Kontext |
| --- | --- | --- |
| ⌘S | Sichert | Aktiver Editor |
| ⇧⌘S | Sichert unter neuem Namen (**Sichern unter**) | Aktiver Editor |
| ⌘Z / ⇧⌘Z | Rückgängig / Wiederholen | Aktiver Editor; in einem Textfeld hat dessen eigenes Rückgängig Vorrang |
| ⌘V | Fügt ein Bild als neue Ebene ein | Außerhalb von Text- und Zahlenfeldern |
| ↵ / Esc | Schließt die Zeichnung ab oder verwirft sie | Bei aktivem Zeichenstift nimmt ⌫ oder ⌘Z den letzten Punkt zurück |
| ↵ / Tab / Esc | Beginnt eine neue Zeile / geht zum nächsten Bedienelement / verlässt das Feld | Beim Tippen im Textfeld einer [Schriftebene](SCHRIFT.md#eine-schriftebene-anlegen) |
| ⌘D | Dupliziert die gewählte Ebene | Nicht beim Tippen in einem Textfeld |
| Tab / ⇧Tab | Geht zum nächsten oder vorigen Bedienelement: Ebenenliste, Augensymbol der gewählten Ebene, Tasten unter der Liste, Fläche mit ihren Werkzeugen, Inspektor, Vorschau | Ist die Tastaturnavigation in den macOS-Tastatureinstellungen ausgeschaltet, hält Tab nur in der Liste, der Fläche und den Zahlenfeldern |
| ↵ | Benennt die gewählte Ebene um | Die Ebenenliste hat den Fokus; ↵ oder Verlassen des Felds übernimmt, Esc bricht ab |
| ⌥↑ / ⌥↓ | Bewegt die gewählte Ebene nach vorn oder hinten | Die Ebenenliste hat den Fokus |
| ⌫ oder ⌦ | Löscht die gewählte Ebene | Die Ebenenliste hat den Fokus |
| ⌘+ / ⌘- | Zoomt die Fläche hinein oder heraus | Die Fläche hat den Fokus, oder über das Menü |
| ⌘0 | Passt die ganze Fläche ins Fenster | Wie bei ⌘+ und ⌘- |
| ⌘1 | Zeigt die Fläche in tatsächlicher Größe | Wie bei ⌘+ und ⌘- |
| Leertaste + Ziehen | Verschiebt den Ausschnitt der Fläche | Die Fläche hat den Fokus; die Leertaste in einem Textfeld bleibt unberührt |
| Esc | Bricht einen laufenden Pinselstrich, eine Verschiebung, Größenänderung oder Drehung ab | Während des Ziehens |
| ⌫ oder ⌦ | Entfernt den gewählten Ankerpunkt eines Bézierpfads, sofern genug Punkte bleiben | Ein Ankerpunkt des Pfads ist gewählt; Esc bricht das Ziehen ab |
| ← → ↑ ↓ | Ändert den Wert um einen Schritt (← ↓ weniger, → ↑ mehr) | Ein Schieberegler hat den Fokus |
| ← → | Geht ein Einzelbild zurück oder vor | Die große Live-Vorschau ist aktiv und pausiert. Am Anfang geht es nur vorwärts. |

### Gehaltene Tasten bei einer Mausaktion

| Tasten | Funktion | Kontext |
| --- | --- | --- |
| ⌥ gehalten | Radiert statt zu malen | Beim Beginn eines Pinselstrichs einer Schleim-Ebene |
| ⇧ gehalten | Ändert die Größe frei, ohne die Proportionen zu halten | Beim Ziehen an einem Eckgriff einer Schleimpfütze |
| ⌘ gehalten | Setzt das magnetische Ausrichten beim Ziehen aus | Beim Ziehen; auch wenn du ⌘ bei ruhender Maus drückst oder loslässt |

Einzelheiten stehen in [Schleim](SCHLEIM.md), [Musiknoten](MUSIKNOTEN.md) und, für das Ausrichten, in der [Editor-Anleitung](EDITOR.de.md#magnetisches-ausrichten).

## Handbuch und Suche

| Tasten | Funktion | Kontext |
| --- | --- | --- |
| ⌘[ oder ⌘← | Zurück im Navigationsverlauf | Handbuchfenster |
| ⌘] oder ⌘→ | Vor im Navigationsverlauf | Handbuchfenster |
| ⌘F | Setzt den Fokus ins Suchfeld | Handbuchfenster |
| ↓ / ↑ | Wählt das nächste oder vorige Ergebnis | Das Suchfeld hat den Fokus und es gibt Ergebnisse |
| ↵ | Öffnet das gewählte Ergebnis, ohne Auswahl das erste | Das Suchfeld hat den Fokus |
| Esc | Beendet die Suche und verlässt das Suchfeld | Das Suchfeld hat den Fokus |
| ⌘W | Schließt das Handbuch | Handbuchfenster |

Das Handbuch hat zwei Seitenleisten, eine für die Kapitel und eine für die Überschriften des geöffneten Kapitels. Beide lassen sich ausblenden; die Suche funktioniert in jedem Fall.

Die eckigen Klammern tippst du wie in einem Text und hältst dazu ⌘ gedrückt, auf einer deutschen Mac-Tastatur also ⌘⌥5 und ⌘⌥6. Im Suchfeld bewegen ⌘← und ⌘→ die Einfügemarke. Ein Klick außerhalb von Suchfeld und Ergebnissen verlässt das Feld, die Suche bleibt dabei erhalten.

## Der Handbuch-Kurzbefehl auf anderen Tastaturen

Auf einer deutschen Tastatur öffnest du das Handbuch mit ⌘⇧ß (⌘?). Bei anderen Tastaturbelegungen orientiere dich an dem im Hilfemenü angezeigten Kurzbefehl.

macOS stellt außerdem eigene Standardkurzbefehle bereit, etwa ⌘C und ⌘V in Textfeldern, ⌘H oder ⌘M für Fenster und die Funktionen der Tastaturnavigation. Sie sind hier nicht aufgeführt, weil sie zu macOS gehören und nicht zu Wupsy.
