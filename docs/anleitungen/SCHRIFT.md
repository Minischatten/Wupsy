# Schrift in Wupsy

[English](TEXT.md)

Mit einer Schriftebene setzt du eigenen Text auf dein Hintergrundbild: als stehenden Schriftzug, als ziehende Kopien, als einzelne Zeichen oder entlang eines Pfads. Die Schrift kann flach und einfarbig sein, einen Farbverlauf tragen oder plastisch wie Gold, Lack oder graviertes Metall wirken.

## Eine Schriftebene anlegen

1. Öffne dein Hintergrundbild im Editor. Bei einem Bild aus der Mediathek wählst du **Hintergrundbild bearbeiten …**.
2. Klicke neben **Ebenen / Effekte** auf **+** und wähle **Schrift**. In der Mitte der Arbeitsfläche erscheint ein Schriftzug.
3. Gib im Inspektor unter **Text** deinen eigenen Text ein. Du siehst ihn sofort auf der **Arbeitsfläche**.

Das Textfeld übernimmt genau, was du tippst. Automatische Korrekturen und Vorschläge von macOS sind dort aus. **↵** beginnt eine neue Zeile, **Tab** geht zum nächsten Bedienelement, **Esc** verlässt das Feld. Was du ohne längere Pause tippst, nimmt ein einziges **⌘Z** zurück. Eingefügter Text verliert seine Formatierung.

## Schriftart und Schriftschnitt

Wupsy verwendet die Schriftarten, die auf deinem Mac verfügbar und aktiviert sind. Dazu gehören die Schriften von macOS und alle, die du selbst installiert hast, zum Beispiel mit der App **Schriftsammlung**. Wupsy liefert keine Schriftdateien mit und lädt keine herunter.

1. Klicke auf die Taste unter **Schriftart**. Die Liste zeigt jede Schriftart in ihrer eigenen Schrift.
2. Tippe einen Teil des Namens in **Schriftart suchen**.
3. Klicke auf eine Schriftart. Sie ist sofort auf dem Hintergrundbild zu sehen, und die Liste bleibt zum Vergleichen offen. Alles, was du in einer geöffneten Liste ausprobierst, nimmt ein **⌘Z** zurück.
4. Klicke auf **Fertig**. Auch **Escape** oder ein Klick außerhalb schließt die Liste. Die gewählte Schriftart ist in jedem Fall schon übernommen.
5. Wähle unter **Schriftschnitt** zum Beispiel einen fetten oder kursiven Schnitt.

Eine Schrift, die du bei laufendem Wupsy installierst, erscheint beim nächsten Öffnen der Liste.

### Wenn eine Schriftart fehlt

Das Hintergrundbild speichert deinen Text und den **Namen** der Schrift, nicht die Schriftdatei. Auch eine [Sicherung der Mediathek](ANLEITUNG.md#sichern-und-wiederherstellen) enthält keine Schriften. Auf einem anderen Mac oder nach dem Entfernen einer Schrift kann sie deshalb fehlen.

- **Schriftart oder Schriftschnitt fehlt:** Wupsy zeigt einen möglichst ähnlichen Ersatz und nennt ihn im Inspektor. Deine Auswahl bleibt gespeichert. Installiere und aktiviere die Schrift wieder. Bleibt der Ersatz sichtbar, öffne das Hintergrundbild neu.
- **Einzelne Zeichen fehlen:** macOS leiht sie aus einer anderen Schrift. Der Inspektor nennt die Zeichen und die Schrift.
- **Emojis** und andere farbige Zeichen lassen sich nicht darstellen. Der Inspektor weist darauf hin.

Bewahre besondere Schriften deshalb selbst auf, wenn du deine Mediathek sicherst oder auf einen anderen Mac umziehst.

## Größe, Zeilen und Abstände

- **Schriftgröße:** von `4` bis `1024`, gemessen in Pixeln der Szene.
- **Mehrere Zeilen:** Wupsy bricht den Text nur dort um, wo du **↵** drückst.
- **Ausrichtung:** **Links**, **Mitte** oder **Rechts**. Du siehst den Unterschied, wenn die Zeilen verschieden lang sind.
- **Zeilenabstand:** `100` % ist der Abstand, den die Schrift selbst vorgibt.
- **Zeichenabstand:** Positive Werte ziehen den Text auseinander, negative rücken die Zeichen zusammen.
- **Ligaturen:** verbindet bestimmte Buchstabenfolgen wie „fi“ zu einer Form, wenn die Schrift das vorsieht.

**Ausrichtung** und **Zeilenabstand** gibt es bei **Fester Schriftblock** und **Bewegte Schriftzüge**. Bei **Einzelne Zeichen** entfallen auch **Zeichenabstand** und **Ligaturen**.

## Darstellung und Bewegung

Unter **Darstellung** legst du fest, wie dein Text auftritt.

| Darstellung | Ergebnis |
| --- | --- |
| **Fester Schriftblock** | Der ganze Text steht an einer Stelle. |
| **Bewegte Schriftzüge** | Der ganze Text zieht mehrfach durch den Bewegungsrahmen. |
| **Einzelne Zeichen** | Zeichen aus deinem Text bewegen sich unabhängig voneinander. |
| **Am Pfad** | Der Text folgt in einer Zeile einer Kurve. |

Die Arbeitsfläche zeigt die Schrift als ruhendes Bild. Wie sie sich bewegt, siehst du in der **Live-Vorschau**.

### Fester Schriftblock und statische Drehung

Auf der Arbeitsfläche verschiebst du den Text durch Ziehen. An einer Ecke änderst du die Schriftgröße, am runden Griff drehst du den Text. Genaue Werte gibst du unter **Position X**, **Position Y** und **Drehung** ein. Position bedeutet hier die Mitte des Texts, gemessen von links und von unten.

Positive Werte bei **Drehung** drehen gegen den Uhrzeigersinn, von `-180` bis `180`°. Diese Drehung steht still. Schweben, Schaukeln und kontinuierliches Drehen kommen bei Bedarf dazu. Das Licht einer plastischen Schrift behält seine Richtung. In den anderen Darstellungen bleibt der Wert gespeichert, wirkt aber nicht.

### Bewegte Schriftzüge und einzelne Zeichen

- **Anzahl der Schriftzüge** oder **Anzahl der Zeichen** bestimmt, wie viele gleichzeitig unterwegs sind, höchstens `128`. Mit `1` bleibt ein einzelner übrig.
- **Bewegungsrichtung** und **Geschwindigkeit** legen fest, wohin und wie schnell sie ziehen. `0`° zeigt nach rechts, `90`° nach oben.
- Der Rahmen auf der Arbeitsfläche ist der Bewegungsrahmen. Ziehe ihn an die gewünschte Stelle und Größe. Die Schriftgröße bleibt dabei gleich.
- Der **Seed** bestimmt die zufällige Verteilung. Der Würfel daneben mischt neu ([Einzelheiten](EDITOR.de.md#seed-und-würfel)).

Viele lange Schriftzüge überdecken sich. Beginne mit wenigen.

### Schweben, Schaukeln und Drehen

**Sanftes Schweben**, **Sanftes Schaukeln** und **Kontinuierlich drehen** gibt es in allen Darstellungen außer **Am Pfad**. Sie lassen sich verbinden. Beim Drehen wählst du **Drehachse**, **Dauer einer Umdrehung** und **Drehrichtung**. Um die vertikale Achse gedreht wird Schrift von der Seite gesehen kurz zu einer Linie, denn sie hat keine echte Dicke.

### Schrift am Pfad

1. Wähle **Am Pfad**. Beim ersten Mal entsteht eine einfache Linie.
2. Zeichne oder bearbeite den Pfad mit denselben Werkzeugen wie bei Noten. Sie sind unter [Einen eigenen Bézierpfad zeichnen](MUSIKNOTEN.md#einen-eigenen-bézierpfad-zeichnen) beschrieben.
3. Schiebe den Text mit **Position am Pfad** an seine Stelle. Mit einer **Geschwindigkeit** über `0` läuft er von dort aus weiter.

Unter **Zeichen am Pfad** wählst du die Form der Zeichen:

- **Mit dem Pfad gebogen:** Die Zeichen selbst folgen der Kurve. Das passt besonders zu Schreibschriften, deren Buchstaben verbunden sind.
- **Starr:** Jedes Zeichen behält seine Form und wird nur gedreht. Zeichen, die sich berühren, drehen sich gemeinsam.

Zeilenumbrüche werden am Pfad zu Leerzeichen und bleiben im Text erhalten. Auf einem offenen Pfad kannst du mit **Perspektive** die Größe am Anfang und am Ende verschieden einstellen.

In engen Kurven können Zeichen sich überlappen oder verzerrt wirken. Wupsy verändert deinen Pfad nie von selbst. Hilfreich sind eine weitere Kurve, eine kleinere Schriftgröße, etwas mehr **Zeichenabstand** oder das Glätten der Pfadanker, um abrupte Richtungswechsel zu reduzieren. Wähle dazu unter **Pfad bearbeiten** den Anker aus und klicke auf **Anker glätten** ([Anker und Griffe bearbeiten](MUSIKNOTEN.md#anker-und-griffe-bearbeiten)).

### Pfad mit anderen Ebenen verknüpfen

Eine Schrift **Am Pfad** kann ihren Pfad mit anderen Schriftebenen, Musiknoten, Partikeln mit Bézierpfad und Schleim teilen. So folgen zum Beispiel ein Schriftzug und eine Notenreihe derselben Kurve. Verknüpfen und Lösen wählst du im Kontextmenü der Ebenenliste. Formänderungen gelten dann für alle Ebenen der Gruppe. Text, Schriftart, Oberfläche, **Zeichen am Pfad**, **Geschwindigkeit** und **Perspektive** stellst du weiter für jede Ebene einzeln ein.

- **Länge des Pfads:** **Position am Pfad** ist ein Anteil der Pfadlänge. Beim Strecken oder Verlängern rechnet Wupsy den Wert um, damit die Schrift an ihrem Platz auf der Kurve bleibt. Ist ein Schriftzug länger als ein offener Pfad, läuft er gerade über dessen Ende hinaus.
- **Offen und geschlossen:** Ist Schleim in der Gruppe, bleibt der Pfad offen. Auf einem geschlossenen Pfad wirkt **Perspektive** nicht. Ihre Werte bleiben gespeichert und gelten wieder, sobald der Pfad offen ist.
- **Darstellung wechseln:** Eine verknüpfte Schrift bleibt **Am Pfad**. Wählst du eine andere **Darstellung**, fragt Wupsy zuerst, ob die Verknüpfung gelöst werden soll. Der Pfad bleibt gespeichert, und du findest ihn wieder, wenn du zu **Am Pfad** zurückkehrst. Die Verknüpfung stellst du danach bei Bedarf neu her.
- **Zurücksetzen:** **Auf Standardwerte zurücksetzen** stellt die Schrift wieder an einen festen Platz und fragt deshalb ebenfalls zuerst.

Mit **Abbrechen** bleiben alle Einstellungen und die Verknüpfung, wie sie sind. Alles Weitere steht unter [Pfade verknüpfen](MUSIKNOTEN.md#pfade-verknüpfen).

## Farbe und Farbverlauf

Mit **Schriftfarbe** und **Deckkraft** stellst du eine einzelne Farbe ein. Schaltest du **Farbverlauf** ein, treten zwei Farben an ihre Stelle.

1. Wähle **Erste Farbe** und **Zweite Farbe**. **Farben tauschen** kehrt den Verlauf um.
2. Wähle die **Verlaufsart**.
3. Lege mit **Position des Übergangs** fest, wo sich beide Farben zu gleichen Teilen mischen. Höhere Werte geben der ersten Farbe mehr Raum.

| Verlaufsart | Ergebnis |
| --- | --- |
| **Linear** | von einer Seite zur anderen |
| **Radial** | von der Mitte nach außen |
| **Gespiegelt** | von der Mitte zu beiden Seiten |

Die **Verlaufsrichtung** gibt an, wo die zweite Farbe liegt: `0`° rechts, `90`° oben. Beim radialen Verlauf entfällt sie.

### Jedes Zeichen oder ganzer Schriftblock

Unter **Verlauf gilt für** entscheidest du, ob der Verlauf bei **Jedes Zeichen** neu beginnt oder über den **Ganzen Schriftblock** läuft. Dieselbe Wahl gibt es unabhängig davon für das Oberflächenbild (**Bild gilt für**) und das Muster (**Muster gilt für**). So kann ein Farbverlauf über den ganzen Text laufen, während sich ein Muster in jedem Zeichen wiederholt. Bei **Einzelne Zeichen** entfällt die Wahl, denn dort trägt jedes Zeichen sein eigenes Bild.

Zeichen, die sich berühren, zählen gemeinsam als eines. Das betrifft vor allem verbundene Schreibschriften und einen negativen **Zeichenabstand**.

## Oberfläche und plastische Wirkung

Beide Bereiche funktionieren wie bei den Musiknoten. Die ausführliche Beschreibung steht dort unter [Noten mit einer Textur gestalten](MUSIKNOTEN.md#noten-mit-einer-textur-gestalten) und [Plastische Noten mit Licht und Material](MUSIKNOTEN.md#plastische-noten-mit-licht-und-material).

- **Oberfläche** legt ein Bild auf die Schrift, etwa Marmor oder ein eigenes Foto.
- **Plastische Wirkung** gibt ihr Kanten, Licht und Material. Dazu gehören Materialvorlagen, Kantenprofile, Schatten, ein dickerer Umriss und Muster, die erhaben auf der Schrift liegen (Relief) oder in sie vertieft sind (Gravur).

Bei Schrift ist Folgendes anders:

- **Kantenbreite automatisch** passt die Kante an die Strichstärke der Schrift an. Schalte es aus, um die **Kantenbreite** selbst festzulegen. Wo ein Strich zu schmal ist, wird die Kante rund.
- Gold, Silber und Kupfer setzen auch die Schriftfarbe. Ein eingeschalteter **Farbverlauf** behält seine Farben und bekommt nur die Wirkung des Materials.
- Alle Größen beziehen sich auf die Schriftgröße. Sehr kleine Schrift und sehr feine Striche zeigen Kanten und Muster kaum. Ein kräftigerer Schriftschnitt, eine größere Schrift oder **Dickerer Umriss** helfen.

## Werte zurücksetzen

- **Eine Einstellung:** Neben jeder Einstellung, die vom Standard abweicht, erscheint ein kleiner Knopf, der nur diese Einstellung zurücksetzt ([Details](EDITOR.de.md#einzelne-einstellungen-zurücksetzen)).
- **Plastische Wirkung zurücksetzen** betrifft nur diesen Bereich. Farbe, Farbverlauf, Bild und Bewegung bleiben.
- **Auf Standardwerte zurücksetzen** betrifft die ganze Ebene. Dein Text, sein Platz und ein gezeichneter Pfad bleiben erhalten; der Pfad läuft wieder vorwärts. Bei einem [verknüpften Pfad](#pfad-mit-anderen-ebenen-verknüpfen) fragt Wupsy zuerst.

Jedes Zurücksetzen lässt sich mit **⌘Z** widerrufen.

## Grenzen und Speicherbedarf

Diese Grenzen gelten je Hintergrundbild. Ausgeblendete Ebenen zählen mit.

| Was | Grenze |
| --- | --- |
| Schriftebenen | 16 |
| Text einer Ebene | 500 Zeichen und 20 Zeilen |
| Dargestellte Zeichen | 4.096 in allen Schriftebenen zusammen, jeder Schriftzug zählt einzeln |
| Grafikspeicher für Schrift | 128 MiB für alle Schriftebenen zusammen, getrennt vom Budget für Bilder |

Für jede unterschiedliche Zeichenform berechnet Wupsy eine Vorlage. Gleiche Formen teilen sich eine. Viel Speicher brauchen deshalb:

- viele **unterschiedliche** Zeichen, vor allem aus mehreren Schriftarten
- große Schrift und sehr feine Schriftschnitte
- verbundene Schreibschriften, weil ein zusammenhängendes Wort eine einzige große Form ist
- breite Kanten und dicke Umrisse

Überschreitet eine Änderung die Grenze, führt Wupsy sie nicht aus und nennt den Grund. Dein bisheriger Text und alle Einstellungen bleiben. Auch ein Zeichen, das schon vorkommt, kann abgelehnt werden, wenn es sich mit einem anderen verbindet oder eine andere Form annimmt. Verwende dann weniger unterschiedliche Zeichen, eine kleinere Schriftgröße oder einen kräftigeren Schnitt.

Braucht eine **Ersatzschrift** mehr Speicher als die ursprüngliche, zeigt Wupsy alle Schriftebenen etwas gröber und weist im Inspektor darauf hin. Mehr dazu steht unter [Ressourcengrenzen](EDITOR.de.md#ressourcengrenzen).

## Was noch nicht geht

- Schrift am Pfad kann nicht abschnittsweise vor und hinter einem Bild verlaufen. Tiefenwechsel gibt es nur bei Musiknoten und Partikeln.
- Es gibt keinen automatischen Zeilenumbruch und keine unterschiedliche Formatierung innerhalb einer Ebene. Lege für ein Wort in anderer Schrift oder Farbe eine eigene Ebene an.
- Plastische Schrift hat keine echte Dicke.
- Wupsy 0.11.1 und ältere Versionen können ein Hintergrundbild mit einer Schriftebene nicht öffnen, auch wenn die Ebene ausgeblendet ist. Das gilt ebenso für Sicherungen, die ein solches Hintergrundbild enthalten. Hebe bei Bedarf vorher eine Kopie auf.

## Beispiel: ein goldener Schriftzug auf einer Kurve

1. Füge eine Schriftebene hinzu, gib ein kurzes Wort ein und wähle eine kräftige Schrift.
2. Wähle **Am Pfad** und bei den **Pfadvorlagen** **Offener Bogen**. Setze **Position am Pfad** auf etwa `50` %, bis das Wort mittig sitzt.
3. Öffne **Plastische Wirkung**, schalte **Plastische Wirkung verwenden** ein und wähle die Materialvorlage **Gold**.
4. Schalte **Schatten** ein, damit sich die Schrift vom Bild löst.

## Wenn etwas anders aussieht als erwartet

- **Es ist keine Schrift zu sehen.** Prüfe, ob ein Text eingegeben ist, die Ebene sichtbar ist und die **Deckkraft** über `0` liegt. Prüfe auch die Reihenfolge der Ebenen.
- **Die Schrift sieht anders aus als gewählt.** Lies den Hinweis unter der Schriftart. Wahrscheinlich fehlt die Schrift auf diesem Mac.
- **Die Schrift bewegt sich nicht.** Prüfe die **Live-Vorschau** und die **Geschwindigkeit**. Bei **Fester Schriftblock** und **Am Pfad** steht der Text am Anfang still.
- **Der Verlauf umfasst zwei Buchstaben zugleich.** Sie berühren sich. Erhöhe den **Zeichenabstand** ein wenig.
