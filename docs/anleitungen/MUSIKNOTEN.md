# Musiknoten in Wupsy

[English](MUSIC-NOTES.md)

Mit einer Musiknotenebene kannst du Noten über dein Hintergrundbild schweben lassen, sie einer Kurve folgen lassen oder einen einzelnen Violinschlüssel platzieren. Die Arbeitsfläche zeigt die Noten und Notenlinien als ruhendes Bild entlang ihres Wegs, auch wenn die Ebene nicht ausgewählt ist, und hilft dir so beim Anordnen. In der **Live-Vorschau** siehst du die Bewegung und das Zusammenspiel der Ebenen.

## Musiknoten hinzufügen und Symbole auswählen

1. Öffne dein Hintergrundbild im Wupsy-Editor. Wenn du mit einem Bild aus der Mediathek beginnst, wähle **Hintergrundbild bearbeiten …**.
2. Klicke neben **Ebenen / Effekte** auf **+** und wähle **Musiknoten**. Wähle die neue Musiknotenebene in der Liste aus, um ihre Einstellungen im Inspektor zu sehen.
3. Wähle unter **Platzierung** den Modus **Entlang der Strecke bewegen**. Aktiviere die Symbole, die vorkommen sollen. Zur Auswahl stehen **Viertelnote**, **Achtelnote**, **Doppelnote** und **Violinschlüssel**. Mindestens eines bleibt ausgewählt. Der Violinschlüssel ist bei einer neuen Ebene zunächst ausgeschaltet.
4. Stelle **Anzahl der Noten**, **Größe**, **Farbe** und **Deckkraft** ein. Bei der Deckkraft steht `1` für volle Sichtbarkeit und `0` für vollständig durchsichtig. Mit einer Anzahl von `0` kannst du die Notenlinien allein zeigen. Die Größe reicht von `4` bis `1024`.

Ein Wallpaper kann bis zu 16 Musiknotenebenen mit zusammen 512 Noten enthalten; ausgeblendete Ebenen zählen mit. Wupsy 0.9.1 und älter öffnet höchstens 8 und lehnt ein Wallpaper mit mehr Ebenen ab.

### Die Noten neu mischen

Der **Seed** unten im Inspektor entscheidet, welche Note welches Symbol zeigt und wie versetzt die Noten schweben und schaukeln. Bei **Linear** bestimmt er außerdem, wo die einzelnen Noten fliegen; auf einem Pfad bleiben die Abstände gleichmäßig. Der Würfel daneben mischt neu ([Details](EDITOR.de.md#seed-und-würfel)). Bei einem einzelnen Symbol erscheint das Feld nur mit eingeschaltetem Schweben oder Schaukeln, weil der Seed dort nur den Startpunkt dieser Bewegung verschiebt. **Auf Standardwerte zurücksetzen** setzt auch den Seed zurück.

## Noten mit einem Farbverlauf färben

Mit **Farbe** stellst du eine einzelne Farbe ein. Schaltest du darunter **Farbverlauf** ein, treten zwei Farben an ihre Stelle. Jede Note trägt den ganzen Verlauf von einem ihrer Ränder zum anderen. Er wandert, dreht sich und wächst mit der Note. Das gilt für bewegte Noten ebenso wie für ein einzelnes Symbol. Notenlinien behalten ihre eigene Farbe.

1. Wähle **Erste Farbe** und **Zweite Farbe**. Beim ersten Mal beginnt der Verlauf mit der bisherigen Notenfarbe. **Farben tauschen** kehrt den Verlauf um.
2. Wähle die **Verlaufsart**.
3. Lege mit **Position des Übergangs** fest, wo sich beide Farben zu gleichen Teilen mischen. Höhere Werte geben der ersten Farbe mehr Raum.

| Verlaufsart | Ergebnis |
| --- | --- |
| **Linear** | von einer Seite zur anderen |
| **Radial** | von der Mitte nach außen |
| **Gespiegelt** | von der Mitte zu beiden Seiten |

Die **Verlaufsrichtung** gibt an, wo die zweite Farbe liegt: `0`° rechts, `90`° oben. Beim radialen Verlauf entfällt sie.

Der Verlauf tritt überall an die Stelle der Notenfarbe. Oberflächenbild, Muster, Licht und Material wirken auf ihn genauso wie auf eine einzelne Farbe. Schaltest du ihn aus, kehrt die einzelne Farbe zurück, und deine Verlaufseinstellungen bleiben erhalten.

## Noten mit einer Textur gestalten

1. Um die Musiknotenoberfläche zu gestalten, wähle die Musiknotenebene und öffne im Inspektor **Oberfläche** → **Textur auswählen …**.
2. Vergleiche die kleinen Vorschaubilder und wähle **Farbwellen**, **Gebürstetes Metall**, **Gewebe**, **Gitter**, **Marmor** oder **Transparenzverlauf**. Über **Eigenes Bild / eigene Textur …** kannst du ein einzelnes PNG-, JPEG-, HEIC- oder TIFF-Bild öffnen.
3. Prüfe Vorschau, Namen und Pixelmaße im Inspektor. Die Textur bewegt sich mit jedem Symbol der Ebene. Die Notenlinien bleiben unverändert.

Unter **Modus** legst du fest, wie das Bild wirkt.

| Modus | Wirkung |
| --- | --- |
| **Abdunklung** | Dunkle Bildstellen dunkeln die Notenfarbe ab. Weiß lässt sie unverändert. |
| **Helligkeitsmodulation** | Mittleres Grau erhält die Farbe. Dunklere und hellere Stellen verringern oder verstärken ihre Helligkeit. |
| **Licht und Schatten** | Verschiebt die Farbe je nach Helligkeit in Richtung Schwarz oder Weiß. |
| **Bildfarben** | Übernimmt die Farben des Bildes. |
| **Alphamaske** | Durchsichtige Bildstellen lassen die Note verschwinden. Ein deckendes Bild hat keine Wirkung. |
| **Helligkeitsmaske** | Dunkle oder durchsichtige Bildstellen machen die Note durchsichtiger. |

Mit **Intensität (%)** regelst du die Wirkung von 0 bis 100 %. Unter **Abbildung** behält **Zentriert füllen** die Proportionen bei und schneidet bei Bedarf die Ränder ab. **Strecken** passt das ganze Bild an das Symbolrechteck an und kann es verzerren.

**Bildgröße** (25 bis 400 %) und **Bilddrehung** (−180 bis 180°) verändern nur das Bild auf der Note, nicht die Note selbst. Unter 100 % wiederholt sich das Bild gespiegelt.

Schalte **Oberfläche verwenden** zum Vergleichen aus und wieder ein. **Textur ersetzen …** behält den Schaltzustand, Modus, Intensität und Abbildung bei. Beim Duplizieren übernimmt die Kopie alle Einstellungen. Danach kannst du die Texturen getrennt ersetzen. **Oberfläche entfernen** löscht die Zuordnung. **Auf Standardwerte zurücksetzen** entfernt sie ebenfalls und setzt die Noteneinstellungen zurück.

Das Wallpaper speichert eine eigene Bildkopie. Der ursprüngliche Dateiname bleibt bei eigenen Bildern sichtbar. Große Bilder können das Speicherlimit der Szene überschreiten. Ältere Versionen ohne Oberflächenunterstützung lehnen solche Szenen auch bei ausgeschalteter Oberfläche ab. Bewahre bei Bedarf eine Kopie ohne Oberflächen auf.

## Plastische Noten mit Licht und Material

Mit **Plastische Wirkung** bekommen die Noten erhabene Kanten, Licht und ein Material. Alles gilt für die ganze Ebene. Mehrere Musiknotenebenen können also verschieden aussehen, auch mit Licht aus verschiedenen Richtungen.

1. Wähle die Musiknotenebene, öffne im Inspektor **Plastische Wirkung** und schalte **Plastische Wirkung verwenden** ein. Beim ersten Mal werden die Noten golden.
2. Wähle eine **Materialvorlage**: **Gold**, **Silber**, **Kupfer**, **Lack** oder **Matt**.
3. Passe Material, Kante und Licht an. Die Wirkung siehst du auf der Arbeitsfläche und in der **Live-Vorschau**.

Beim Ausschalten bleiben deine Einstellungen erhalten.

### Material und Farbe

Eine Vorlage ist nur ein Ausgangspunkt. Sie setzt **Metallische Wirkung** und **Glanz**; Gold, Silber und Kupfer setzen auch die Notenfarbe. Danach änderst du alles frei, und das Menü zeigt **Individuell**. Die **Farbe** stellst du wie bisher weiter unten bei den Noten ein. Ein eingeschalteter [**Farbverlauf**](#noten-mit-einem-farbverlauf-färben) behält seine Farben und bekommt nur die Wirkung des Materials.

- **Metallische Wirkung:** Bei 0 % wirken die Noten wie Kunststoff oder Lack, bei 100 % wie Metall.
- **Glanz:** Niedrige Werte ergeben weiche, breite Lichter, hohe Werte scharfe.

### Kante, Licht, Schatten und Umriss

| Kantenprofil | Aussehen |
| --- | --- |
| **Rund** | Weich gewölbte Noten |
| **Abgeschrägt** | Ebene Fläche mit schräger Kante |
| **Randleiste** | Ebene Fläche mit einem erhöhten Rand |

- **Kantenbreite** und **Kantenhöhe** bestimmen, wie breit und wie stark sich die Kante erhebt. Wo eine Linie zu schmal ist, wird die Kante rund.
- **Linien des Violinschlüssels** erscheint, wenn ein Violinschlüssel ausgewählt ist. Bei **Getrennt** laufen die Linien sichtbar über- und untereinander hinweg. Bei **Verschmolzen** bilden sie einen Körper.
- **Lichtrichtung** legt fest, woher das Licht kommt: `0°` von rechts, `90°` von oben. Das Licht bleibt stehen, wenn sich die Noten drehen. **Lichtstärke** und **Spiegelung** regeln die Helligkeit und die gespiegelte Umgebung.
- **Schatten** zeigt einen weichen Schatten, der vom Licht weg fällt.
- **Dickerer Umriss** macht alle Linien dicker. Das hilft vor allem bei kleinen Noten.

### Oberflächenmuster: Relief und Gravur

Schalte **Oberflächenmuster verwenden** ein und wähle ein **Muster**: **Rillen**, **Gewebe**, **Hammerschlag**, **Rauten**, **Texturhelligkeit** oder **Eigenes Bild**. Unter **Darstellung** legst du fest, ob das Muster auf der Note liegt (**Erhaben (Relief)**) oder in sie eingraviert ist (**Vertieft (Gravur)**).

**Musterstärke** regelt Höhe oder Tiefe. **Mustergröße** und **Musterausrichtung** gibt es bei allen Mustern außer **Texturhelligkeit**.

Sehr kleine Noten werden von selbst glatt, damit nichts flimmert. Auch Linien, die schmaler als eine Wiederholung sind, bleiben bei den festen Mustern glatt. Ist ein Muster kaum zu sehen, vergrößere die Noten oder das Muster.

**Texturhelligkeit** nutzt das Bild unter **Oberfläche**. Dieses Bild muss ausgewählt und eingeschaltet sein. Seine Größe und Drehung stellst du dort ein. Mit einer **Intensität** von 0 % bleibt nur die Struktur sichtbar, ohne die Farben des Bilds.

### Ein eigenes Bild als Muster

1. Wähle bei **Muster** den Eintrag **Eigenes Bild**. Ist noch kein Musterbild gespeichert, öffnet sich gleich die Bildauswahl.
2. Wähle eine der sechs mitgelieferten Texturen oder über **Eigenes Bild / eigene Textur …** eine PNG-, JPEG-, HEIC- oder TIFF-Datei. Brichst du ab, bleibt das bisherige Muster.
3. Passe **Darstellung**, **Musterstärke**, **Mustergröße** und **Musterausrichtung** an.

Die Helligkeit des Bilds bestimmt die Höhe: Helles liegt hoch, Dunkles und Durchsichtiges tief. Die Farben spielen keine Rolle.

- **Gut geeignet** sind Höhenkarten in Graustufen und Bilder mit klaren Formen und deutlichen Helligkeitsunterschieden, etwa Ornamente, Schrift oder Stoffstrukturen. Bei Fotos zählt nur die Helligkeit, nicht die tatsächliche Tiefe.
- **Weniger geeignet** sind sehr weiche oder fast gleichmäßige Bilder. Normal-Maps, also die meist bläulichen Bilder aus 3D-Programmen, wertet Wupsy nicht als solche aus.
- **Wiederholung:** Ein kleines Bild wiederholt sich gespiegelt, damit an den Rändern keine Kanten entstehen. Schrift steht deshalb in jeder zweiten Wiederholung spiegelverkehrt. Verläuft ein Bild von einer Seite zur anderen von hell nach dunkel, ist an der Spiegelstelle ein Knick im Licht zu sehen.
- **Einzelnes Motiv:** Ab einer **Mustergröße** von etwa 100 % ist das Bild nur einmal zu sehen. Seine Mitte liegt auf der Mitte der ganzen Note. Bei Viertel- und Achtelnoten ist dort neben dem Hals nichts, das Motiv ist also nur zum Teil zu sehen.

Musterbild und Bild unter **Oberfläche** sind unabhängig. Du kannst also ein Bild für die Farbe und ein anderes für die Struktur verwenden, jeweils mit eigener Größe und Drehung. Wechselst du zu einem anderen Muster und zurück, sind das Musterbild und seine Werte noch da. **Musterbild ersetzen …** behält die Werte, **Musterbild entfernen** löscht das Bild.

Beide Bilder zählen zum Speicherlimit der Szene. Ist ein Bild zu groß, meldet Wupsy das und ändert nichts. Verkleinere das Bild dann vor dem Import.

### Werte zurücksetzen

- **Eine Einstellung:** Neben jeder Einstellung, die vom Standard abweicht, erscheint ein kleiner Knopf, der nur diese Einstellung zurücksetzt ([Details](EDITOR.de.md#einzelne-einstellungen-zurücksetzen)).
- **Plastische Wirkung zurücksetzen** stellt alle Werte dieses Bereichs wieder her und entfernt Muster und Musterbild. Farbe, Farbverlauf, Oberfläche und Bewegung bleiben.
- **Auf Standardwerte zurücksetzen** setzt die ganze Musiknotenebene zurück, auch ausgeschaltete Einstellungen und die der anderen Platzierungen, und entfernt dabei Farbverlauf, Oberfläche und plastische Wirkung.

Jedes Zurücksetzen lässt sich mit **Widerrufen** (⌘Z) zurücknehmen.

### Ältere Wupsy-Versionen

Wupsy 0.11.1 und älter öffnet ein Wallpaper nicht, wenn eine Musiknotenebene einen Farbverlauf, plastische Wirkung, eine veränderte **Bildgröße** oder **Bilddrehung** oder eine **Größe** über `512` enthält. Das gilt auch, wenn Farbverlauf oder plastische Wirkung ausgeschaltet sind oder die Ebene ausgeblendet ist. Backups mit solchen Wallpapern lassen sich dort ebenfalls nicht wiederherstellen. Bewahre bei Bedarf vorher eine Kopie auf. Deine bisherigen Wallpaper sehen unverändert aus.

## Geradeaus, auf einer Linie oder im Kreis

| Gewünschte Bewegung | Einstellung im Inspektor |
| --- | --- |
| Frei durch den rechteckigen Bewegungsbereich | Wähle **Linear**. Bestimme mit den Pfeiltasten im Richtungsfeld oder mit **Richtung (°)**, wohin sich die Noten bewegen. Der Pfeil nach rechts entspricht `0°`. Am Rand tauchen die Noten auf der Gegenseite wieder auf. |
| Auf einer festen geraden Strecke | Wähle **Pfad**. Beim ersten Einschalten entsteht eine waagerechte Linie. Mit **Pfadvorlagen** → **Gerade Linie** kannst du diese Vorlage erneut einsetzen. |
| Auf einer ovalen Runde | Wähle **Pfad** und dann **Pfadvorlagen** → **Ellipse**. Die Vorlage ist **Geschlossen**. Die Noten laufen ohne Ausblenden am Übergang vom Ende zum Anfang weiter. |

Auf einem offenen Pfad blenden bewegte Noten am Ende aus und am anderen Ende wieder ein. Mit **Vorwärts** und **Rückwärts** kehrst du die Laufrichtung um. Die **Geschwindigkeit** stellst du per Regler oder Zahlenfeld ein. Mit `0` bleiben die Noten an ihren Stellen, können aber weiterhin schweben oder schaukeln.

Die **Pfadvorlagen** ersetzen die aktuelle Kurve. Wenn du eine eigene Kurve vorübergehend ausblenden möchtest, schalte auf **Linear**. Beim Wechsel zurück zu **Pfad** ist sie wieder da. **Pfad löschen** entfernt die gespeicherte Kurve.

## Einen eigenen Bézierpfad zeichnen

### Einen Pfad mit dem Zeichenstift zeichnen

Am schnellsten kommst du zu einer neuen Form, wenn du sie auf der **Arbeitsfläche** zeichnest.

1. Wähle **Pfad** und klicke auf **Neuen Pfad zeichnen**. Eine Leiste über der Arbeitsfläche zeigt, dass der Zeichenstift aktiv ist.
2. **Klicken** setzt eine Ecke. **Klicken und Ziehen** setzt einen glatten Punkt, die Griffe folgen der Maus. Beides lässt sich mischen. Eine gestrichelte Linie zeigt, wohin der nächste Abschnitt führt.
3. Schließe mit **Return**, einem **Doppelklick** oder **Abschließen** ab. Um den Pfad zu einer Schleife zu schließen, klicke noch einmal auf den ersten Punkt (mindestens drei Punkte).

**⌫**, **⌘Z** oder **Letzten Punkt entfernen** nimmt den letzten Punkt zurück. **Esc** oder **Abbrechen** lässt alles, wie es war. Der bisherige Pfad wird erst beim Abschließen ersetzt, und ein **⌘Z** holt ihn zurück. Ein Pfad hat höchstens 16 Punkte; zeichnest du über den Bewegungsrahmen hinaus, wächst der Rahmen mit.

### Einen Pfad verlängern

Einen offenen Pfad kannst du an beiden Enden weiterzeichnen. Klicke auf **Pfad verlängern** und dann auf eines der beiden markierten Enden (oder in der Leiste auf **Am Anfang verlängern** oder **Am Ende verlängern**). Der Klick auf das Ende wählt es nur aus. Für einen weichen Übergang ziehe danach noch einmal an diesem Ende: ein gelber Griff erscheint und biegt den neuen Abschnitt. Setze dann neue Punkte wie oben. Der vorhandene Teil behält seine Form, und die Tiefenwechsel bleiben an ihrer Stelle, ihre Prozentwerte ändern sich also. Bei **Perspektive** gelten die Größen für Anfang und Ende an den neuen Enden. Ein geschlossener Pfad lässt sich nicht verlängern.

### Pfad kopieren und einfügen

**Pfad kopieren** legt die Form des Pfads als Text in die Zwischenablage. **Pfad einfügen** übernimmt sie in eine andere Musiknotenebene, einen Schleim-Oberflächenfluss, eine [Schrift](SCHRIFT.md) am Pfad oder eine Partikelebene mit Bézierquelle, auch in einem anderen Wallpaper.

- **Pfad einfügen** zentriert die Form proportional im vorhandenen Zielrahmen.
- Wähle am Pfeil daneben **An Originalposition einsetzen**, damit etwa Noten und Lichtband dieselbe Kurve nutzen. Der Rahmen wird in Szenenpixeln ab links unten übernommen. Bei anderer bekannter Szenengröße oder einer Kurve außerhalb der Arbeitsfläche fragt Wupsy nach. Auch ein vollständig außerhalb liegender Pfad bleibt nach Bestätigung dort.
- Beide Aktionen übertragen Anker, Griffe, Richtung und Pfadtyp. Die Effekte bleiben unabhängig. Schweben und Partikelstreuung können die sichtbaren Abstände verändern. Farbe, Geschwindigkeit, Perspektive und Tiefenziel bleiben beim Ziel.
- Für die Originalposition muss die Zwischenablage auch den Rahmen enthalten. Kopiere den Pfad direkt in Wupsy. Bei anderer Auflösung werden die Pixelwerte nicht umgerechnet.
- Unter **Mit Einstellungen einsetzen …** kannst du einpassen oder die Originalposition wählen. Perspektive und Tiefenwechsel lassen sich einzeln anwählen. Beide Häkchen sind anfangs aus. Auch deaktivierte Einstellungen behalten ihre Werte. Geschlossene Pfade speichern die Perspektive ohne sichtbare Wirkung. Einzelsymbole können diese Einstellungen nicht übernehmen.
- Prüfe bei Tiefenwechseln das Zielbild. Kann Wupsy es nicht sicher zuordnen, wähle auch bei deaktivierter Route ein sichtbares Bild mit normaler Überlagerung, entferne das Häkchen für Tiefenwechsel oder brich ab. Das gilt auch bei einer Wallpaper-Kopie. Nur zwischen Musiknotenebenen wird die Notenlinienoption übertragen.
- Tiefenwechsel behalten ihre Prozentwerte und liegen auf einer anderen Form deshalb an anderen Stellen.
- Ein Einfügen ist ein Schritt für **Widerrufen** (⌘Z).
- Ein geschlossener Pfad kann nicht in eine Schleimebene eingefügt werden.

Mit **⇧⌘Z** wiederholst du eine rückgängig gemachte Änderung. Prüfe bei einer Ablehnung den Pfadtyp und die angezeigte Grenze. [Partikel](PARTIKEL.md) brauchen eine Bézierquelle, [Oberflächenfluss](SCHLEIM.md#oberflächenfluss) einen offenen Pfad.

### Den ganzen Pfad verändern

Beende **Pfad bearbeiten**, damit der Bewegungsrahmen auf der Arbeitsfläche erscheint.

- **Verschieben:** im Rahmen ziehen.
- **Größe ändern:** an einer Seite oder Ecke ziehen. Mit gehaltener **Umschalttaste** an einer Ecke bleiben die Proportionen.
- **Drehen:** am runden Griff über dem Rahmen ziehen.

Für genaue Werte öffne unter den Pfad-Knöpfen **Ganzen Pfad transformieren**. Dort gibst du einen Winkel ein, drehst um 90°, spiegelst horizontal oder vertikal, skalierst proportional oder Breite und Höhe getrennt und verschiebst um Pixel.

Jede Aktion ist ein Schritt für **Widerrufen** (⌘Z); **Esc** bricht ein laufendes Ziehen ab. Die Tiefenwechsel bleiben an ihrer Stelle auf der Kurve, auch wenn du sie streckst; ihre Prozentwerte können sich dabei ändern. Perspektivgrößen, Notengröße und Geschwindigkeit bleiben; die Symbole selbst werden nicht gespiegelt. Eine starke Drehung kann die Noten größer zeichnen, wenn der alte Rahmen so flach war, dass er ihre Größe begrenzt hat.

### Anker und Griffe bearbeiten

Ein **Anker** ist ein Punkt, durch den die Kurve verläuft. Die **Griffe** am ausgewählten Anker bestimmen, in welche Richtung die Kurve in den Punkt hinein- und wieder herausläuft.

1. Wähle **Pfad** und dann **Pfad bearbeiten**. Die Kurve mit ihren Ankern erscheint auf der **Arbeitsfläche**. Schon bei ausgewählter Ebene sind **Start** (Quadrat) und **Ende** (orangefarbener Punkt) eines offenen Pfads beschriftet, und Pfeile zeigen die Laufrichtung. Ein geschlossener Pfad hat nur **Start**.
2. Doppelklicke auf die Kurve, um dort einen Anker einzufügen. Die Form bleibt zunächst gleich. Ziehe den neuen Anker zum Beispiel nach oben, um aus der geraden Linie einen Bogen zu machen.
3. Klicke einen Anker an und ziehe seine Griffe, bis die Kurve weich in die nächste Strecke übergeht. Zum Verschieben des ganzen Punkts ziehst du den Anker selbst. Anker und Griffe bleiben im Bewegungsrahmen.
4. Wähle einen überflüssigen Anker aus und drücke **⌫** oder **⌦**. Mindestens zwei Anker müssen erhalten bleiben. **Escape** bricht ein laufendes Ziehen ab.
5. Klicke auf **Pfadbearbeitung beenden**, um wieder den Bewegungsrahmen zu bearbeiten. Ziehe in den Rahmen, um ihn zu verschieben. Seiten ändern jeweils eine Abmessung, Ecken beide. So kannst du die Kurve als Ganzes im Bild ausrichten.

Lässt du einen Anker oder Griff an einer Stelle los, die Wupsy nicht übernehmen kann, behält der Pfad seine letzte gültige Form. Ein Hinweis über der Arbeitsfläche erklärt den Grund und schlägt eine Lösung vor.

Wenn eine Kurve an einem Punkt knickt, wähle in **Pfad bearbeiten** den
betroffenen Anker aus und klicke auf **Anker glätten**. Wupsy richtet die
wirksamen Griffe entlang einer gemeinsamen Linie aus und kürzt zu lange
Griffe. Der Anker selbst bleibt an seinem Platz. Die Aktion ist freiwillig
und lässt sich rückgängig machen. Wölbungen, die von Griffen der
Nachbaranker ausgehen, können bestehen bleiben.

## Pfade verknüpfen

Mit einer Pfadverknüpfung folgen mehrere Ebenen derselben Kurve, zum Beispiel Noten, ein Lichtband aus Partikeln und ein Schleimfluss. Änderst du die Form an einer Ebene, ändert sie sich an allen verknüpften Ebenen gleich. Die Effekte selbst bleiben getrennt einstellbar.

Verknüpfen lassen sich Musiknoten, [Partikel](PARTIKEL.md#pfad-mit-anderen-ebenen-verknüpfen) mit **Offener Bézierpfad** oder **Geschlossener Bézierpfad**, [Schleim](SCHLEIM.md#pfad-mit-anderen-ebenen-verknüpfen) mit einem Pfad und [Schrift](SCHRIFT.md#pfad-mit-anderen-ebenen-verknüpfen) in der Darstellung **Am Pfad**. Die Ebene braucht einen gespeicherten Pfad. Ausgeblendete Ebenen, Musiknoten auf **Linear** und Schleim in einem Tropfmodus mit erhaltenem Pfad kannst du ebenfalls verknüpfen.

### Eine Verknüpfung erstellen

1. Klicke in der Ebenenliste mit der rechten Maustaste (oder bei gedrückter **ctrl**-Taste) auf die Ebene, die eine andere Form übernehmen soll.
2. Wähle **Mit anderem Pfad verknüpfen**. Über der Liste steht „*Name* übernimmt Form und Rahmen des Pfads von:“.
3. Wähle die Ebene, deren Pfad gelten soll.

Die angeklickte Ebene übernimmt Anker, Griffe, offen oder geschlossen und den Bewegungsrahmen der gewählten Ebene. Die gewählte Ebene bleibt unverändert. Welche Ebene gerade ausgewählt ist, spielt keine Rolle.

Weitere Ebenen fügst du genauso hinzu: Wähle als Quelle eine Ebene, die schon verknüpft ist. Sie steht im Untermenü als „*Name* (Gruppe *n*, *m* Ebenen)“. Kommt ein Name mehrfach vor, nennt das Menü zusätzlich die Position in der Liste. Eine Ebene, die schon zu einer Gruppe gehört, bietet **Mit anderem Pfad verknüpfen** nicht an. Löse sie zuerst, wenn sie in eine andere Gruppe wechseln soll. Zwei Gruppen werden nie zusammengelegt.

### Gemeinsam bearbeiten, einzeln einstellen

Diese Änderungen gelten für alle Ebenen einer Gruppe:
- Anker und Griffe ziehen, einfügen, entfernen und glätten
- **Pfadvorlagen** und der **Pfadtyp** **Offen** oder **Geschlossen**
- **Neuen Pfad zeichnen** und **Pfad verlängern**
- **Ganzen Pfad transformieren** sowie Verschieben, Größe ändern und Drehen des Bewegungsrahmens auf der Arbeitsfläche
- **Pfad einfügen**
- bei Partikeln der Wechsel zwischen offenem und geschlossenem Bézierpfad

Jede dieser Änderungen ist ein gemeinsamer Schritt für **Widerrufen** (⌘Z) und **Wiederholen** (⇧⌘Z).

Jede Ebene behält ihre eigenen Einstellungen: Richtung, **Linear** oder **Pfad**, Farbe, Anzahl, Tempo, Perspektive, Tiefenwechsel und Sichtbarkeit. Bei Schrift gilt das auch für Text, Schriftart, Oberfläche und die Form der **Zeichen am Pfad**. Tiefenwechsel, ein am Pfad befestigtes Symbol und die Stelle einer Schrift bleiben beim Strecken und Verlängern an ihrer Stelle auf der Kurve, wie bei einer einzelnen Ebene. Ein frei platziertes Symbol bewegt sich nicht mit dem Rahmen.

Ein kopierter Pfad ist immer ein einfacher Pfad ohne Verknüpfung. Einfügen erstellt oder löst keine Verknüpfung. Die Einstellungen aus **Mit Einstellungen einsetzen …** gelten nur für die Zielebene.

### Gruppen erkennen

Verknüpfte Ebenen zeigen in der Ebenenliste ein farbiges Kettensymbol mit einer Gruppennummer. Oben in den Pfadeinstellungen des Inspektors steht „Verknüpfter Pfad (Gruppe *n*)“ mit der Zahl und den Namen der übrigen Ebenen. Im Kontextmenü steht die Gruppe als Text, zum Beispiel „Gruppe 2, 3 Ebenen“.

Nummern und Farben dienen nur der Übersicht im Editor und werden nicht gespeichert. Nach dem erneuten Öffnen kann eine Gruppe eine andere Nummer haben. Nach acht Gruppen wiederholen sich die Farben, die Nummern bleiben eindeutig.

### Eine Verknüpfung lösen

Klicke mit der rechten Maustaste auf die Ebene und wähle **Verknüpfung lösen (Gruppe *n*)**. Die Ebene behält ihren Pfad, ihren Rahmen und ihre Einstellungen und lässt sich danach wieder einzeln bearbeiten. Bleibt nur eine Ebene in der Gruppe übrig, wird auch ihre Verknüpfung gelöst.

- **Ebene duplizieren:** Die Kopie gehört zur selben Gruppe.
- **Ebene löschen:** Die übrigen Ebenen bleiben verknüpft. Bleibt nur eine übrig, ist sie danach wieder einzeln.
- **Pfad löschen** bei einer verknüpften Musiknotenebene fragt zuerst „Verknüpfung lösen und Pfad löschen?“.
- Bei Partikeln fragt eine **Quellenart** ohne Pfad zuerst „Verknüpfung lösen und Quellenart ändern?“.
- Bei Schrift fragt eine andere **Darstellung** als **Am Pfad** zuerst „Verknüpfung lösen und Darstellung ändern?“, **Auf Standardwerte zurücksetzen** fragt „Verknüpfung lösen und auf Standardwerte zurücksetzen?“.

In allen Fragen ist **Abbrechen** vorausgewählt; dann bleibt alles, wie es ist. **Lösen und löschen**, **Lösen und ändern** oder **Lösen und zurücksetzen** löst die Ebene und ändert sie in einem Schritt für **Widerrufen**. Die Pfade der anderen Ebenen bleiben erhalten.

### Schleim und geschlossene Pfade

Schleim folgt nur offenen Pfaden. Eine Gruppe mit Schleim bleibt deshalb offen. Ihr fehlen der Pfadtyp **Geschlossen** und die geschlossenen Vorlagen. Im Untermenü einer Schleimebene steht ein geschlossener Pfad mit dem Zusatz „geschlossener Pfad, hier nicht möglich“ und lässt sich nicht wählen. Umgekehrt darf eine geschlossene Partikelebene den offenen Pfad einer Schleimgruppe übernehmen.

### Wenn eine Änderung nicht passt

Wupsy prüft jede gemeinsame Änderung für alle Ebenen der Gruppe. Passt die neue Form zu einer Ebene nicht, wird keine Ebene geändert. Das ist etwa der Fall, wenn ein längerer Schleimpfad ein längeres Emissionsintervall braucht oder die Ebenen zusammen eine Grenze der Szene überschreiten. Die Meldung nennt die betroffene Ebene oder die gemeinsame Grenze. Beim Ziehen bleibt die letzte gültige Form stehen, und ein Hinweis über der Arbeitsfläche erklärt den Grund.

Jede Ebene speichert ihren vollständigen Pfad. Bei der Wiedergabe gleicht Wupsy nichts ab. Szenen mit verknüpften Pfaden und Backups, die solche Szenen enthalten, lassen sich mit älteren Wupsy-Versionen (bis 0.10.0) nicht öffnen.

## Notenlinien, Schweben und Drehung

### Fünf Notenlinien gestalten

Aktiviere unter **Notenlinien** den Schalter **Notenlinien anzeigen**. Bei **Pfad** folgt die mittlere Linie deiner Kurve. Bei **Linear** verläuft sie durch die Mitte des Bewegungsrahmens in der gewählten Richtung.

- **Linienabstand** regelt den Abstand der fünf Linien. **Linienstärke** muss kleiner als der Abstand sein.
- **Linienfarbe** und **Liniendeckkraft** gelten unabhängig von Farbe und Deckkraft der Noten. Per Rechtsklick auf ein Farbfeld kannst du Farben und HEX-Werte kopieren und einfügen ([Details](EDITOR.de.md#farben-kopieren-und-einfügen)).
- Bei engen Bögen können sich Linien überschneiden. Ziehe die Kurve weiter oder verringere den Linienabstand.

### Linien bis zum Bildrand verlängern

Endet ein Pfad schräg am Bildrand, hören einzelne der fünf Linien schon im Bild auf. Dafür gibt es bei einem **offenen** Pfad zwei Schalter, die du unabhängig voneinander einschalten kannst:

- **Linien am Pfadanfang bis zum Bildrand verlängern**
- **Linien am Pfadende bis zum Bildrand verlängern**

Die Linien laufen geradeaus in der Richtung weiter, in der der Pfad endet, bis zum Rand des Hintergrundbilds, auch über den Bewegungsrahmen hinaus. Das gilt auch, wenn das Pfadende mitten im Bild liegt. Abstand, Stärke, Farbe und Tiefenwechsel entsprechen dem jeweiligen Pfadende. Verlängert werden nur die Linien: Die Noten bewegen sich weiter genau auf deinem Pfad. „Anfang“ und „Ende“ richten sich nach der Bewegungsrichtung, wie die Markierungen **Start** und **Ende** auf der Arbeitsfläche: Dort, wo die Noten loslaufen, ist der Anfang. Stellst du die Richtung um, bleiben die Schalter, wie sie sind, und die Verlängerung wechselt zum anderen Ende der Kurve.

Liegt ein Pfadende schon außerhalb des Bildes und zeigt wieder hinein, wird dort nichts verlängert. Bei starker **Perspektive** auf einem kurzen Pfad kann am Übergang ein leichter Knick der äußeren Linien sichtbar sein.

Ein Wallpaper mit einem eingeschalteten Schalter lässt sich mit Wupsy 0.9.1 und älter nicht öffnen.

### Sanftes Schweben und Schaukeln

Unter **Sanfte Bewegung** schiebt **Sanftes Schweben** die Symbole leicht quer zur Bewegung hin und her. Mit **Schwebestärke** bestimmst du, wie weit sie ausschwingen, und mit **Schwebegeschwindigkeit**, wie schnell sich die Bewegung wiederholt.

**Sanftes Schaukeln** kippt das Symbol abwechselnd in beide Richtungen. **Schaukelstärke** bestimmt, wie weit es kippt, und **Schaukelgeschwindigkeit**, wie oft es schaukelt. Du kannst Schweben und Schaukeln zusammen verwenden.

### Ein einzelnes Symbol platzieren oder drehen

- **Frei platzieren** zeigt ein einzelnes **Symbol**. Ziehe es auf der Arbeitsfläche an seinen Platz oder gib **X (Canvas)** und **Y (Canvas)** ein.
- **Am Pfad befestigen** hält das Symbol an der eingestellten **Pfadposition (%)**. Mit **An Pfadtangente ausrichten** folgt seine Ausrichtung der Kurve an dieser Stelle. Ohne aktiven Pfad bleibt es in der Mitte des Bewegungsrahmens.

Für ein einzelnes Symbol bietet **Drehmodus** die Auswahl **Keine Drehung**, **Sanftes Schaukeln** oder **Kontinuierlich drehen**. Bei kontinuierlicher Drehung kannst du die **Drehrichtung** und **Sekunden pro Umdrehung** einstellen. Je größer die Zeit, desto langsamer die Drehung. **Bildebene (2D)** dreht das Symbol wie einen Zeiger auf dem Bild. **Vertikale Achse (2,5D)** lässt es wie eine sich wendende Karte schmal werden und zeigt dann die gespiegelte Rückseite. Dabei können beide Drehrichtungen gleich aussehen. Schweben kannst du unabhängig vom Drehmodus einschalten.

## Noten vor und hinter einem Bildlayer

Für eine durchgehende Verdeckung reicht die Ebenenreihenfolge. Eine Bildebene, die vor den Noten gezeichnet wird, also in der Ebenenliste über der Musiknotenebene steht, verdeckt sie an ihren deckenden Stellen. Für einen Wechsel entlang der Strecke verwende **Tiefenwechsel**.

1. Wähle **Entlang der Strecke bewegen** und aktiviere **Pfad**.
2. Wähle unter **Tiefenwechsel** bei **Vordergrund-Layer** die gewünschte Bildebene. Die Auswahl führt die Bildebenen in derselben Reihenfolge wie die Ebenenliste, die vorderste zuerst. Heißen mehrere Bildebenen gleich, steht ihre Position dahinter, zum Beispiel „Foto (1 von 2, von oben)“. Prüfe, dass **Tiefenwechsel aktivieren** eingeschaltet ist. Für eine Person brauchst du eine eigene Vordergrundebene mit freigestellter Person und transparentem Umfeld, etwa eine PNG-Datei. Ein flaches Foto verdeckt die Noten überall dort, wo es deckend ist. Eine über **Bild hinzufügen …** hinzugefügte Vordergrundebene eignet sich als Ziel.
3. Wähle bei **Am Pfadanfang (0 %)** die erste Position, **Vor dem Bildlayer** oder **Hinter dem Bildlayer**.
4. Klicke auf **Wechselpunkt hinzufügen**. Gib eine **Pfadposition (%)** zwischen Anfang und Ende ein und wähle bei **Nach diesem Punkt** die gewünschte Seite. Du kannst bis zu acht Wechselpunkte setzen. Setze jeden Punkt auf einen eigenen Wert größer als `0` und kleiner als `100`.
5. Wenn auch die fünf sichtbaren Linien hinter dem Bild verschwinden sollen, wähle bei **Tiefenwechsel anwenden auf** den Eintrag **Noten und Notenlinien**. Mit **Nur Noten** behalten die Linien ihre normale Position in der Ebenenreihenfolge.

Auf der Arbeitsfläche markieren nummerierte Striche die Wechselpunkte, mit denselben Nummern wie **Wechsel 1**, **Wechsel 2** und so weiter im Inspektor. Eine **durchgezogene** Linie läuft vor dem Bildlayer, eine **gestrichelte** dahinter. Die Striche zeigen die eingestellte Seite; wo das Bild durchsichtig ist, bleibt ein gestrichelter Abschnitt sichtbar. Um eine Marke zu finden, klicke auf die Überschrift des Wechsels oder in sein Feld **Pfadposition (%)**: Der Strich wird größer, und die Nummer bekommt einen Ring. Der Inspektor nennt außerdem jeden Abschnitt in Worten, zum Beispiel „Abschnitt 20–40 %: Hinter dem Bildlayer“. `0 %` ist der erste Anker, auch bei der Richtung **Rückwärts**; dort endet dann die Bewegung.

Du kannst die Wechselpunkte auch direkt auf der Arbeitsfläche setzen, wenn die Ebene ausgewählt ist:

- **Verschieben:** Ziehe einen Strich oder seine Nummer am Pfad entlang. Prozentwert, Linienarten und Bild folgen sofort. Ein Punkt hält kurz vor seinen Nachbarn und den Pfadenden an, die Reihenfolge bleibt also erhalten. **Esc** während des Ziehens stellt den vorigen Stand wieder her. Wo sich der Pfad selbst kreuzt, bleibt der Strich auf dem Abschnitt, von dem er kommt.
- **Hinzufügen:** Klicke mit der rechten Maustaste (oder mit gedrückter Control-Taste) auf den Pfad und wähle **Wechselpunkt hier hinzufügen**. Der neue Punkt wechselt auf die andere Seite. An einer Kreuzung bietet das Menü beide Stellen mit ihren Prozentwerten an.
- **Entfernen:** Rechtsklick auf einen Strich, dann **Wechselpunkt entfernen**.

Jede dieser Aktionen ist ein Schritt für **Widerrufen** (⌘Z). Die Tiefenwechsel müssen dafür aktiviert sein; die Form des Pfads ändert sich nie. Das geht mit und ohne **Pfad bearbeiten**; liegt ein Strich auf einem Anker oder Griff, hat der Anker oder Griff Vorrang.

Durchsichtige Bildbereiche lassen die Noten sichtbar. Teiltransparenz oder eine geringere Deckkraft der Bildebene verdeckt sie nur teilweise. Liegt ein Wechselpunkt mitten in einer deckenden Fläche, können Noten dort abrupt verschwinden oder erscheinen. Für einen natürlichen Übergang platziere ihn möglichst knapp außerhalb der Silhouette.

## Perspektive von Groß zu Klein und Klein zu Groß

Mit **Perspektive** wirken Noten so, als bewegten sie sich in die Ferne oder auf dich zu. Die Einstellung gilt für **Entlang der Strecke bewegen** auf einem aktiven **offenen** Pfad. Sie verändert die sichtbare Größe entlang der Strecke bei gleichbleibendem Tempo. Bei eingeschalteten Notenlinien ändern sich auch Linienabstand und Linienstärke entlang des Pfads.

1. Wähle **Pfad** und **Offen**. Schalte **Perspektive** ein.
2. Für **Groß → Klein** stelle **Größe am Anfang (%)** auf `100` und **Größe am Ende (%)** auf `30`. Das sind auch die Vorgabewerte.
3. Für **Klein → Groß** klicke **Anfang und Ende tauschen**. Jetzt beginnt die Strecke bei `30` und endet bei `100`. Beide Felder erlauben Werte von `10` bis `200`.

Anfang und Ende beziehen sich auf die gezeichnete Kurve. Bei **Rückwärts** durchlaufen die Noten den Größenverlauf in umgekehrter Richtung. **Anfang und Ende tauschen** ändert nur den Größenverlauf. Auf einem **geschlossenen** Pfad setzt Wupsy die Perspektive aus, damit die Größe am Übergang nicht springt. Die Werte werden wieder wirksam, sobald du zu einem offenen Pfad mit bewegten Noten zurückkehrst.

## Drei Beispiele zum Nachmachen

### 1. Noten schweben von links nach rechts

1. Füge eine Musiknotenebene hinzu. Wähle **Entlang der Strecke bewegen** und **Linear**.
2. Klicke auf den Rechtspfeil bei **Richtung (°)**. Beginne mit **Anzahl der Noten** `8`, **Größe** `48` und **Geschwindigkeit** `24`.
3. Aktiviere **Sanftes Schweben** und lass **Sanftes Schaukeln** zunächst aus. Prüfe in der **Live-Vorschau**, ob das Tempo zum Bild passt.

### 2. Noten verschwinden hinter einer Person

1. Verwende ein Hintergrundbild und füge über **Bild hinzufügen …** eine freigestellte Person mit transparentem Umfeld hinzu.
2. Füge **Musiknoten** hinzu. Wähle **Pfad** → **Pfadvorlagen** → **Gerade Linie**, dann **Pfad bearbeiten**. Füge per Doppelklick einen Anker nahe der Bildmitte ein und ziehe ihn etwas nach oben. Forme mit seinen Griffen einen weichen Bogen, der die Person auf Höhe der Schultern kreuzt.
3. Wähle die Personenebene als **Vordergrund-Layer**. Aktiviere **Tiefenwechsel** und setze **Am Pfadanfang (0 %)** auf **Vor dem Bildlayer**.
4. Setze zwei Wechselpunkte, als Startwerte etwa bei `35` und `65`. Wähle nach dem ersten Punkt **Hinter dem Bildlayer** und nach dem zweiten **Vor dem Bildlayer**. Passe beide Prozentwerte an den tatsächlichen Verlauf vor der Person an. Wenn du die Linien mit verdecken möchtest, aktiviere sie und wähle **Noten und Notenlinien**.

### 3. Noten wachsen auf dich zu

1. Wähle **Entlang der Strecke bewegen**, **Pfad**, **Gerade Linie**, **Offen** und **Vorwärts**. Ziehe bei Bedarf in **Pfad bearbeiten** den Endanker etwas nach unten. So führt die Strecke von einem höheren Bildbereich in den Vordergrund.
2. Aktiviere **Perspektive** und klicke bei den Standardwerten auf **Anfang und Ende tauschen**. Prüfe, dass **Größe am Anfang (%)** auf `30` und **Größe am Ende (%)** auf `100` steht.
3. Lass die **Live-Vorschau** laufen. Die Noten beginnen klein und werden auf dem Weg zum Pfadende allmählich größer. Wenn sie in der Vorschau kleiner werden, prüfe **Vorwärts** und die beiden Prozentwerte.

## Wenn etwas anders aussieht als erwartet

- **Es sind keine Noten zu sehen.** Prüfe, ob die Musiknotenebene sichtbar ist, die **Anzahl der Noten** über `0` liegt und die **Deckkraft** hoch genug ist. Prüfe auch, ob eine deckende Ebene davorliegt, also in der Liste darüber steht.
- **Die Noten bewegen sich nicht.** Prüfe die **Live-Vorschau**, die **Geschwindigkeit** und die **Platzierung**. Ein frei platziertes oder befestigtes Symbol bleibt an seinem Ort. Die Arbeitsfläche ist immer ein ruhendes Bild: ohne Bewegung, Schweben und Schaukeln, bei einem einzelnen Symbol in der neutralen Darstellung.
- **Große Noten wachsen kaum weiter.** Bei bewegten und am Pfad befestigten Symbolen begrenzt ein kleiner Bewegungsrahmen die sichtbare Größe. Vergrößere den Rahmen oder probiere eine kleinere Grundgröße für einen deutlicheren Perspektivverlauf.
- **Der Neustart am Pfadende wirkt abrupt.** Bei einer kurzen Strecke und hohem Tempo kann die Blende kaum zu sehen sein. Senke die **Geschwindigkeit** oder verlängere den Pfad. Bei **Geschlossen** gibt es keine Endblende. Unterschiedliche Tiefen am Anfang und Ende können an der Verbindungsstelle trotzdem einen sichtbaren Wechsel erzeugen.
- **Das Ziel für den Tiefenwechsel fehlt.** Wähle eine geeignete sichtbare Bildebene. Ist das gewählte Ziel ausgeblendet oder fehlt es, gilt wieder die normale Ebenenreihenfolge. **Tiefenwechsel** und **Perspektive** stehen für einzelne Symbole nicht zur Verfügung.
- **Eine Note verschwindet beim Drehen kurz.** Bei **Vertikale Achse (2,5D)** ist auch eine plastische Note ohne echte Dicke. Von der Seite gesehen wird sie zu einer Linie.
- **Du möchtest neu anfangen.** **Auf Standardwerte zurücksetzen** stellt die Vorgaben wieder her und wechselt zu **Linear**. Die gezeichnete Kurve und der Bewegungsrahmen bleiben erhalten; die Kurve läuft wieder vorwärts. Mit **Sichern** speicherst du deine fertige Szene.

[Zur deutschen Editor-Anleitung](EDITOR.de.md) · [Technische Dokumentation zum Musiknoten-Effekt](../effects/MUSIC-NOTES.md)
