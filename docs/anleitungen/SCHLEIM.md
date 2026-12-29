# Schleim in Wupsy

[English](SLIME.md)

Mit Schleim lässt du zähe Fäden von einer Decke hängen, Tropfen fallen, Schleim an einer Oberfläche entlanglaufen und in einer Pfütze landen. Die Arbeitsfläche hilft dir beim Anordnen. In der **Live-Vorschau** siehst du die Bewegung, die Treffer auf Pfützen und das Zusammenspiel der Ebenen.

> **Hinweis zur Kompatibilität.** Schleim und Schleimpfütze gibt es ab Wupsy 0.9.0. Ältere Versionen können Szenen mit diesen Ebenen nicht öffnen.

## Die Bausteine im Überblick

| Gewünschtes Bild | Was du verwendest |
| --- | --- |
| Ein Faden wächst, reißt ab und zieht sich zurück | Ebene **Schleim**, Modus **Hängender Faden** |
| Einzelne Tropfen lösen sich, ohne lange Fäden | Ebene **Schleim**, Modus **Direkter Tropfen** |
| Schleim läuft an einer Kante, einem Rohr oder einem Arm entlang | Ebene **Schleim**, Modus **Oberflächenfluss** |
| Eine Lache am Boden, die Tropfen aufnimmt | Ebene **Schleimpfütze** |

Eine Schleimebene ist eine Quelle in einem der drei Modi. Für mehrere Stellen oder verschiedene Modi legst du mehrere Ebenen an. Die Schleimpfütze ist eine eigene Ebene und funktioniert auch ohne Tropfen.

## Schleim hinzufügen und anordnen

1. Öffne dein Hintergrundbild im Wupsy-Editor. Wenn du mit einem Bild aus der Mediathek beginnst, wähle **Hintergrundbild bearbeiten …**.
2. Klicke neben **Ebenen / Effekte** auf **+** und wähle **Schleim**. Wähle die Ebene in der Liste aus, um ihre Einstellungen im Inspektor zu sehen. Eine neue Schleimebene beginnt als **Hängender Faden** in der Bildmitte, etwa auf drei Vierteln der Bildhöhe.
3. Ziehe auf der **Arbeitsfläche** den **Ansatz** dorthin, wo der Schleim austreten soll. Der Ansatz ist die kleine Materialansammlung, an der Faden oder Tropfen entstehen. Mit dem runden Griff richtest du ihn an einer schrägen Fläche aus, mit den Eckgriffen änderst du seine Größe (mit der Umschalttaste beide Richtungen einzeln).
4. Sind keine Griffe zu sehen, doppelklicke die Ebene auf der Arbeitsfläche.
5. Schau dir die Bewegung in der **Live-Vorschau** an und sichere die Szene mit **⌘S**.

Für genaue Werte gibt es **Ansatz X (px)** und **Ansatz Y (px)**. X wächst nach rechts, Y nach oben. **Horizontale Größe (px)** und **Vertikale Größe (px)** bestimmen die Größe des Ansatzes (4 bis 128, Vorgabe 64; früher angelegte Ebenen behalten ihre Größe). Die vertikale Größe wirkt auch auf das Falltempo: Ein höherer Ansatz lässt Tropfen schneller fallen.

Die Drehung des Ansatzes ändert nicht, wohin der Tropfen fällt. Dafür gibt es **Fallrichtung im Bild (°)**: `180` ist unten, `90` rechts, `270` links.

### Szenengröße und Pixelangaben

Alle Angaben in **px** sind Szenenpixel, also Pixel deines Wallpapers, nicht deines Bildschirms. Dieselbe Tropfengröße wirkt auf einem 5K-Bild deutlich kleiner als auf einem Full-HD-Bild. Prüfe die Größen deshalb in der vergrößerten Live-Vorschau. Fadenbreite und Tropfengröße haben feste Höchstwerte. Auf sehr großen Bildern bleibt Schleim daher ein eher feines Detail.

### Material, Farbe und Zusammenspiel mit anderen Ebenen

| Einstellung | Wirkung | Bereich und Vorgabe |
| --- | --- | --- |
| **Materialfarbe** | Farbe des Schleimkörpers | Vorgabe dunkles Grün |
| **Reflexionsfarbe** | Farbe der Glanzlichter | Vorgabe sehr helles Grün |
| **Deckkraft (0–1)** | `0` unsichtbar, `1` volle Deckkraft | Vorgabe `1` |
| **Glanz (Faktor)** | Stärke der Glanzlichter. Bei `0` hat die Reflexionsfarbe keine Wirkung | `0` bis `2`, Vorgabe `1` |
| **Lichtbrechung** | Verzerrt, was hinter dem Schleim liegt, wie bei einer durchsichtigen Flüssigkeit | Vorgabe aus |
| **Stärke (%)** | Wie stark sich das Bild dahinter verbiegt. Nur bei eingeschalteter Lichtbrechung bedienbar; der Wert bleibt beim Ausschalten erhalten | `0` bis `100`, Vorgabe `50` |

Auch bei Deckkraft `1` schimmert der Hintergrund ganz leicht durch. Die Glanzlichter sind Teil des Materials. Sie spiegeln nicht dein Hintergrundbild. Wähle deshalb eine Reflexionsfarbe, die zur Beleuchtung im Bild passt. Per Rechtsklick auf ein Farbfeld kannst du Farben und HEX-Werte kopieren und einfügen, auch zwischen Szenen ([Details](EDITOR.de.md#farben-kopieren-und-einfügen)).

#### Lichtbrechung

Mit eingeschalteter **Lichtbrechung** verbiegt der Schleim, was hinter ihm liegt, entsprechend seiner eigenen Oberfläche: Ein Tropfen wirkt wie eine kleine Linse, eine Pfütze verbiegt das Bild dort stärker, wo ihre Oberfläche gekrümmt ist, und Wellen der Pfütze lassen das Bild wabern. Die Verzerrung läuft zur Kontur hin aus, es gibt also keine sichtbare Kante, und außerhalb des Schleims ändert sich nichts. Das Bild selbst wird nie verändert.

- Sie funktioniert in allen Modi und bei der Schleimpfütze, nicht aber bei Spritzern, die unverzerrt bleiben.
- Sie verbiegt nur, was in der Ebenenliste **hinter** dem Schleim liegt. Ebenen darüber bleiben scharf. Bei Tiefenwechseln verbiegt ein Abschnitt hinter einem Bild, was hinter diesem Bild liegt, ein Abschnitt davor auch das Bild.
- Die Wirkung zeigt sich besonders bei durchscheinendem Schleim vor einem strukturierten Hintergrund, etwa mit Linien, Mustern oder Text. Auf einer einfarbigen Fläche ist nichts zu sehen, weil es nichts zu verbiegen gibt.
- Farbe, Deckkraft und Glanz bleiben unverändert wirksam: Die Materialfarbe tönt das verbogene Bild, die Deckkraft bestimmt, wie viel davon durchscheint, und die Glanzlichter liegen darüber.
- Sie braucht ein durchscheinendes Material. Bei Deckkraft `1` ist der Körper fast undurchsichtig und es zeigt sich kaum etwas; probiere `0,4` bis `0,7`.
- `100 %` verbiegt um bis zu 30 Szenenpixel, `50 %` um die Hälfte. Ein dünner Faden verbiegt entsprechend weniger, damit er nie einen weit entfernten Bildteil zeigt. Die Verzerrung sieht bei jeder Renderauflösung und Vorschaugröße gleich aus.
- Bei ausgeschalteter Lichtbrechung oder bei `0 %` rendert Wupsy genau wie bisher und braucht weder zusätzlichen Speicher noch Zeit.
- Aktive Lichtbrechung braucht zusätzlichen Grafikspeicher für Zwischenpuffer. Weitere brechende Ebenen erhöhen die Grafikarbeit, nutzen aber dieselben Zwischenpuffer gemeinsam, der Speicherbedarf wächst also nicht mit der Ebenenzahl. Besonders auf großen Bildschirmen lohnt es sich, sie nur dort einzuschalten, wo du sie brauchst.

Die Ebenenliste bestimmt, was vorne liegt: **Obere Ebenen liegen vor den unteren.** Weiter oben in der Liste heißt also weiter vorne im Bild. Du verschiebst Ebenen durch Ziehen in der Liste oder bei markierter Zeile mit **⌥↑** und **⌥↓**. Soll Schleim hinter einem Balken hervorkommen, brauchst du den Balken als eigene Bildebene mit transparentem Umfeld (**Bild hinzufügen …**), die in der Liste über der Schleimebene steht.

## Hängender Faden

Ein Zyklus läuft so ab: Am Ansatz wächst ein Faden mit einem Tropfen am Ende. Er wird länger und dünner, der Tropfen reißt ab und fällt, und der Rest des Fadens zieht sich in den Ansatz zurück. Das passt zu Decken, Mäulern, Rohrenden oder Ästen, an denen etwas zäh herunterhängen soll.

| Einstellung | Wirkung | Bereich und Vorgabe |
| --- | --- | --- |
| **Fadenbreite (px)** | Dicke des Fadens am Ansatz | `9` bis `36`, Vorgabe `18` |
| **Maximale Fadenlänge (px)** | Wie lang der Faden höchstens wird, bevor er reißt | `24` bis `300`, Vorgabe `97` |
| **Tropfengröße (px)** | Breite des Tropfens beim Abriss | `9,5` bis `38`, Vorgabe `19` |
| **Fallstrecke ab Ansatz (px)** | Weg von der Mitte des Ansatzes bis dorthin, wo der Tropfen ganz verschwunden ist | ab `24`, Vorgabe `258` |
| **Fallrichtung im Bild (°)** | Richtung von Faden und Fall | `0` bis `360`, Vorgabe `180` |
| **Zyklusgeschwindigkeit (Faktor)** | Tempo des Wachsens und Zurückziehens. Bei `0` ruht der Ansatz | `0` bis `3`, Vorgabe `1` |

Der Tropfen blendet kurz vor dem Ende der Fallstrecke weich aus. Stelle die Fallstrecke so ein, dass er hinter einem Gegenstand, in einer Pfütze oder außerhalb des Bildes endet, wenn er nicht sichtbar verblassen soll. Ist die Fallstrecke für den Faden zu kurz, verkürzt Wupsy den Faden. Wie weit sich die Fallstrecke erhöhen lässt, hängt von Bildgröße und Fallrichtung ab. Mindestens `450` sind immer möglich.

### Ansatz anzeigen oder ausblenden

Mit **Ansatz anzeigen** (Vorgabe: ein) legst du fest, ob die Materialansammlung am Ursprung gezeichnet wird. Schalte sie aus, wenn der Schleim aus einer unsichtbaren Decke, aus einer Bildstruktur oder hinter einem Gegenstand hervorkommen soll. Den Schalter gibt es nur beim hängenden Faden.

- Der Faden beginnt weiterhin an derselben Stelle und endet oben rund, etwa eine halbe Fadenbreite über dem Ansatz. Soll diese Rundung nicht zu sehen sein, setze den Ansatz etwas hinter die Kante, zum Beispiel knapp über den oberen Bildrand oder hinter eine davorliegende Bildebene.
- Zwischen zwei Zyklen ist dann nichts zu sehen, auch nicht auf der Arbeitsfläche. Auswahlrahmen und Griffe bleiben bedienbar.
- Position und Größe des Ansatzes wirken weiterhin, ebenso Zeitsteuerung und Treffer auf Pfützen.

## Direkter Tropfen

Am Ansatz schwillt ein Tropfen an, löst sich und fällt. Es entsteht kein langer Faden, und nichts zieht sich zurück. Das passt zu nassen Oberflächen, undichten Stellen und überall dort, wo es öfter und leichter tropfen soll.

**Tropfengröße**, **Fallstrecke**, **Fallrichtung** und **Zyklusgeschwindigkeit** wirken wie beim hängenden Faden. **Fadenbreite**, **Maximale Fadenlänge** und **Ansatz anzeigen** werden ausgeblendet. Ihre Werte bleiben erhalten, wenn du zum hängenden Faden zurückwechselst. Ein direkter Tropfen kann in kürzeren Abständen fallen als ein hängender Faden.

## Zeitsteuerung und Variation

### Wann ein neuer Faden oder Tropfen beginnt

Unter **Zeitsteuerung** wählst du:

- **Automatischer Zyklus** (Vorgabe): Ein Ablauf folgt auf den nächsten. Bei Zyklusgeschwindigkeit `1` dauert er beim hängenden Faden mindestens 7 Sekunden und beim direkten Tropfen mindestens 2,4 Sekunden. Lange Fallstrecken verlängern ihn. Mit **Zusätzliche Wartezeit, max. (s)** (`0` bis `3600`) folgt nach jedem Zyklus eine wechselnde Pause von null bis zu diesem Wert.
- **Emissionsintervall**: Du bestimmst mit **Intervall (s)** (`0,1` bis `3600`, Vorgabe `7`), wie oft etwas Neues beginnt. Frühere Tropfen dürfen dabei noch fallen. Mit **Intervallvariation (±%)** (`0` bis `50`) werden die Abstände unregelmäßig.

Beim Emissionsintervall nennt der Inspektor das kleinste Intervall, das mit den aktuellen Einstellungen möglich ist. Es hängt unter anderem vom Modus, von der Zyklusgeschwindigkeit, der Fallstrecke und der Anzahl der Tropfquellen ab. Bei aktiver Variation zeigt er auch die tatsächlichen Abstände. Direkt nach dem Start der Szene kann beim Emissionsintervall noch nichts fallen.

Die Zyklusgeschwindigkeit verändert beim automatischen Zyklus alles, auch den Fall. Beim Emissionsintervall verändert sie nur Wachsen und Zurückziehen, der Fall behält sein Tempo.

#### Emissionsintervall und abhängige Einstellungen

Manche Werte passen nur zu einem längeren Intervall, etwa eine kleinere Zyklusgeschwindigkeit, eine größere Intervallvariation, eine längere Fallstrecke, mehr Tropfquellen oder beim Oberflächenfluss eine kleinere Flussgeschwindigkeit. Bestätigst du einen solchen Wert in einem Zahlenfeld, öffnet Wupsy einen Dialog. Er zeigt deinen Wert und das dafür nötige Intervall, jeweils mit altem und neuem Wert. **Beide Änderungen übernehmen** setzt beide als einen Schritt für **Widerrufen** um, **Abbrechen** (auch **Return** und **Escape**) ändert nichts. Wupsy erhöht das Intervall nur so weit wie nötig und ändert nie etwas anderes.

Keinen Dialog gibt es, wenn kein einzelnes Intervall passt: wenn du selbst ein zu kurzes Intervall eingibst, wenn andere Schleimebenen die Tropfengrenzen schon ausschöpfen oder wenn das Intervall über 3600 s liegen müsste. Das Feld kehrt dann zum bisherigen Wert zurück, und eine rote Zeile direkt unter dem Feld, das deine Eingabe abgelehnt hat, nennt den eingegebenen Wert und den Grund und sagt, dass der bisherige Wert wiederhergestellt wurde. Liegt der Grund im gemeinsamen Tropfen- oder Flussbudget der Szene, nennt die Zeile die bearbeitete Ebene und das Budget und rät, bei dieser oder einer anderen Ebene ein Intervall zu verlängern oder Tropfquellen zu senken; sie macht nie eine einzelne andere Ebene allein verantwortlich. Sie bleibt bis zur nächsten erfolgreichen Änderung stehen; der Inspektor scrollt gerade so weit, dass sie sichtbar ist. Die graue Zeile **Aktuell zulässiges Mindestintervall** bleibt unter dem Intervallfeld. Es ändert sich nichts. Dasselbe gilt für die Menüs **Modus** und **Zeitsteuerung**: Funktioniert die gewählte Option nur mit einem längeren Intervall, zeigt Wupsy den Dialog mit der bisherigen und der gewünschten Auswahl; hilft kein Intervall, bleibt die bisherige Auswahl, und eine rote Zeile direkt unter dem Menü nennt den Grund. Andere Menüs, etwa der Tropfquellenbereich, und das Ziehen auf der Zeichenfläche bieten diesen Dialog noch nicht an; sie lehnen wie bisher ab.

### Größe, Versatz und Zufallsmuster

- **Tropfengrößenvariation (±%)** (`0` bis `50`) gibt jedem Tropfen eine eigene Größe um die Tropfengröße. Der Inspektor zeigt den tatsächlichen Bereich. Die Zeiten bleiben dabei praktisch gleich.
- **Zyklusversatz** (`0` bis `99 %`) verschiebt den Ablauf einer Ebene gegen die anderen. Bei `50 %` ist sie einen halben Zyklus voraus. Neue Schleimebenen bekommen automatisch verschiedene Werte.
- **Seed** ist die Startzahl für das Zufallsmuster (`0` bis `4294967295`). Neue Schleimebenen bekommen einen zufälligen Seed. Gleiche Einstellungen mit gleichem Seed ergeben immer denselben Ablauf. Für ein anderes Muster klicke auf den Würfel daneben oder gib eine andere Zahl ein ([Seed und Würfel](EDITOR.de.md#seed-und-würfel)). Das Feld erscheint nur, wenn etwas variiert oder die Startregion ein Rechteck ist.

## Tropfquellen: Punkt oder Rechteck

Unter **Startregion** wählst du für hängende Fäden und direkte Tropfen:

- **Punkt** (Vorgabe): Alles beginnt am Ansatz.
- **Rechteck**: Jeder Faden oder Tropfen beginnt an einer anderen Stelle innerhalb der Fläche, jeweils mit eigenem Ansatz, der ein- und ausgeblendet wird. Geeignet für eine feuchte Decke, eine Kante oder ein Maul.

Beim Rechteck stellst du **Regionsbreite (px)** und **Regionshöhe (px)** ein (`4` bis `8192`, Vorgabe `120 × 24`). Auf der Arbeitsfläche erscheint die Region gestrichelt: Ziehen verschiebt sie, die Eckgriffe ändern Breite und Höhe, der runde Griff dreht sie. Die Größe des einzelnen Ansatzes stellst du dann nur im Inspektor ein. Die Fallstrecke gilt ab der jeweiligen Startstelle.

### Anzahl der Tropfquellen

Mit **Anzahl der Tropfquellen** (`1` bis `4`, Vorgabe `1`) laufen innerhalb eines Rechtecks mehrere unabhängige Abläufe. Jede Tropfquelle verwendet die eingestellte Zeitsteuerung mit eigenen Zufallswerten und eigenem Versatz. Das Emissionsintervall gilt also **je Tropfquelle**: Vier Quellen lassen ungefähr viermal so oft etwas entstehen.

Die Zahl begrenzt, wie viele Fäden oder Tropfen gleichzeitig entstehen oder sich zurückziehen. Bereits fallende Tropfen zählen nicht mit. Es müssen auch nicht immer alle sichtbar sein. Fäden mehrerer Quellen weichen einander nicht aus und verschmelzen nicht. Bei Zyklusgeschwindigkeit `0` und auf der Arbeitsfläche ist nur eine Quelle zu sehen.

Mehr Tropfquellen können ein längeres Emissionsintervall verlangen. Wupsy meldet das und übernimmt die Änderung erst, wenn sie passt. Senke dann die Anzahl oder erhöhe das Intervall.

## Oberflächenfluss

Beim **Oberflächenfluss** wandert ein Schleimabschnitt entlang einer Kurve, dem **Pfad**. Am Anfang quillt er hervor, läuft mit gleichmäßigem Tempo den Pfad entlang und sammelt sich am Ende. Du zeichnest den Pfad so, dass er einer Oberfläche in deinem Bild folgt. Wupsy erkennt die Oberfläche nicht selbst.

### Pfad anlegen und platzieren

1. Wähle bei **Modus** den Eintrag **Oberflächenfluss**. Beim ersten Wechsel entsteht eine waagerechte Linie über das ganze Bild.
2. Mit **Pfadvorlagen** wählst du **Gerade Linie** oder **Offener Bogen**, einen Dreiviertelkreis. Eine Vorlage ersetzt deine aktuelle Kurve.
3. Passe außerhalb der Pfadbearbeitung das **Bewegungsrechteck** an: Ziehen verschiebt es, Ecken und Kanten ändern die Größe. Die Kurve wird mitverschoben und mitskaliert. Drehen lässt sich das Rechteck nicht, dafür verschiebst du die Anker.

Pfade für Schleim sind immer offen. Du kannst sie nicht schließen und nicht löschen.

### Einen Pfad mit dem Zeichenstift zeichnen oder verlängern

- **Neuen Pfad zeichnen:** **Klicken** auf der Arbeitsfläche setzt eine Ecke, **Klicken und Ziehen** einen glatten Punkt. Schließe mit **Return**, einem **Doppelklick** oder **Abschließen** ab.
- **Pfad verlängern:** Klicke auf eines der beiden markierten Enden und setze dann neue Punkte. Für einen weichen Übergang ziehe vorher noch einmal am gewählten Ende. Die alten Abschnitte behalten ihre Form, die Tiefenwechsel bleiben an ihrer Stelle. Bei Perspektive gelten die Größen für Anfang und Ende an den neuen Enden.
- **⌫** nimmt den letzten Punkt zurück, **Esc** bricht ab. Das Abschließen ist ein Schritt für **Widerrufen** (⌘Z). Ein Pfad hat höchstens 16 Punkte.

Schleimpfade bleiben offen. Ein längerer Pfad braucht manchmal ein längeres Emissionsintervall; die Leiste nennt dann den Wert, und deine Zeichnung bleibt erhalten, während du ihn änderst.

### Pfad kopieren und einfügen

Mit **Pfad kopieren** und **Pfad einfügen** überträgst du eine Pfadform zwischen Schleim-Oberflächenfluss, Musiknoten und Partikelebenen mit Bézierquelle, auch zwischen Wallpapern. Der Pfad wird ohne Verzerrung in deinen Bewegungsrahmen eingepasst; alle Schleimeinstellungen bleiben. Geschlossene Pfade sind beim Schleim nicht möglich, und ein deutlich längerer Pfad braucht manchmal ein längeres Emissionsintervall. Wupsy fügt dann nichts ein und nennt den Grund. Mehr dazu in der [Anleitung der Musiknoten](MUSIKNOTEN.md#pfad-kopieren-und-einfügen). Über den Pfeil neben **Pfad einfügen** übernimmt **An Originalposition einsetzen** auch Position und Größe des Quellrahmens. Über **Mit Einstellungen einsetzen …** wählst du Platzierung, Perspektive und Tiefenwechsel getrennt.

### Pfad mit anderen Ebenen verknüpfen

Der Pfad eines Oberflächenflusses kann mit Musiknoten, Schrift am Pfad und Partikeln mit Bézierquelle oder mit weiteren Schleimebenen verknüpft werden. Verknüpfen und Lösen wählst du im Kontextmenü der Ebenenliste. Formänderungen gelten dann für alle Ebenen der Gruppe, alle Schleimeinstellungen bleiben bei jeder Ebene. Eine Gruppe mit Schleim bleibt immer offen. Wechselt die Ebene in einen Tropfmodus, bleibt ihr Pfad gespeichert und verknüpft; der Inspektor zeigt die Gruppe dann über den Tropfeinstellungen. Braucht der gemeinsame Pfad ein längeres Emissionsintervall, ändert Wupsy keine Ebene und nennt den Grund. Alles Weitere steht unter [Pfade verknüpfen](MUSIKNOTEN.md#pfade-verknüpfen).

### Den ganzen Pfad verändern

Solange der Bewegungsrahmen sichtbar ist, verschiebst du den Pfad durch Ziehen im Rahmen, änderst die Größe an Seiten und Ecken (mit **Umschalt** an einer Ecke bleiben die Proportionen) und drehst ihn am runden Griff. **Ganzen Pfad transformieren** im Inspektor bietet genaue Winkel, 90°-Drehungen, Spiegeln, Skalieren und Verschieben. Die Tiefenwechsel bleiben an ihrer Stelle auf der Kurve. Ein deutlich längerer Pfad braucht manchmal ein längeres Emissionsintervall; Wupsy lehnt die Änderung dann ab und nennt den Grund.

### Anker und Kurvengriffe bearbeiten

Ein **Anker** ist ein Punkt, durch den die Kurve läuft. Die **Griffe** am ausgewählten Anker bestimmen, aus welcher Richtung sie in den Punkt hinein- und wieder herausläuft.

1. Klicke auf **Pfad bearbeiten**.
2. Doppelklicke auf die Kurve, um einen Anker einzufügen. Die Form bleibt zunächst gleich.
3. Ziehe den Anker an die gewünschte Stelle. Ziehe an seinen Griffen, bis die Rundung zur Oberfläche passt.
4. Zum Löschen wählst du einen Anker aus und drückst **⌫** oder **⌦**. Mindestens zwei Anker bleiben erhalten. **Escape** bricht ein laufendes Ziehen ab.
5. Bei einem unschönen Knick wähle den Anker aus und klicke auf **Anker glätten**.
6. Klicke auf **Pfadbearbeitung beenden**.

Setze so wenige Anker wie möglich. Ein Bogen mit zwei oder drei Ankern und langen Griffen läuft meist ruhiger als viele kurze Stücke. Mit **Pfadrichtung** (**Vorwärts** oder **Rückwärts**) bestimmst du, an welchem Ende das Material entsteht.

### Tempo und Form

| Einstellung | Wirkung | Bereich und Vorgabe |
| --- | --- | --- |
| **Flussgeschwindigkeit (px/s)** | Tempo entlang des Pfads. Bei `0` ruht ein Abschnitt in der Pfadmitte | `0` oder `1` bis `600`, Vorgabe `60` |
| **Flussbreite (px)** | Dicke des Schleims | `6` bis `96`, Vorgabe `24` |
| **Breitenvariation (±%)** | Jeder Abschnitt bekommt eine eigene Breite | `0` bis `50`, Vorgabe `0` |
| **Abschnittslänge (px)** | Länge eines Abschnitts | `24` bis `2000`, Vorgabe `220` |
| **Kopfverdickung (%)** | Wie dick die Spitze gegenüber der Breite ist | `100` bis `200`, Vorgabe `135` |
| **Verjüngung (%)** | Wie stark das hintere Ende schmaler wird. Bei `100` läuft es spitz aus | `0` bis `100`, Vorgabe `60` |
| **Unregelmäßigkeit (%)** | Wie ungleichmäßig und organisch der Abschnitt aussieht | `0` bis `100`, Vorgabe `25` |

Dazu kommen **Materialfarbe**, **Reflexionsfarbe**, **Deckkraft**, **Glanz** und **Zyklusversatz** wie oben. Die Einstellungen der fallenden Modi, die hier keine Rolle spielen, werden ausgeblendet und bleiben gespeichert.

### Mehrere Abschnitte gleichzeitig

- **Automatischer Zyklus** zeigt immer nur einen Abschnitt, auf Wunsch mit **Zusätzliche Wartezeit, max. (s)**.
- **Emissionsintervall** startet nach jedem Intervall einen neuen Abschnitt. Ist das Intervall kürzer als die Laufzeit, sind mehrere Abschnitte unterwegs. Mit **Intervallvariation** wird der Rhythmus unregelmäßig.

Treffen sich Abschnitte **derselben Ebene**, verschmelzen sie optisch zu einer Fläche. Das ist nur eine Darstellung: Jeder Abschnitt behält Tempo und Lebensdauer, und die Menge wird nicht addiert. Verschiedene Ebenen verschmelzen nicht, sondern liegen übereinander. An Verbindungsstellen können gelegentlich kleine Knicke im Umriss sichtbar sein.

Das kleinste mögliche Intervall hängt von Pfadlänge, Tempo, Abschnittslänge und Perspektive ab. Lässt sich **Emissionsintervall** nicht auswählen, erscheint das Intervallfeld trotzdem. Erhöhe den Wert und wähle dann erneut.

### Was am Pfadende geschieht

Unter **Verhalten am Pfadende** wählst du:

- **Schrumpfen** (Vorgabe): Das gesammelte Material zieht sich zusammen und verschwindet.
- **Tropfen**: Aus dem Material bildet sich ein Tropfen, der sich löst und fällt. Dafür erscheinen **Tropfengröße (px)**, **Fallrichtung im Bild (°)** und **Fallstrecke ab Pfadende (px)**.
- **Abfließen**: Der Schleim wird auf dem letzten Stück des Pfades stetig dünner und läuft in einer feinen Spitze aus, als flösse er in einen Abfluss. Es bleibt weder ein Wulst noch ein Tropfen zurück. Dafür erscheint **Einzugslänge (Schleimbreiten)**.

Die Fallrichtung gilt unabhängig davon, wie der Pfad am Ende verläuft. Das Flusstempo ändert den Fall nicht. Mit **Breitenvariation** wird der Tropfen zusammen mit seinem Abschnitt größer oder kleiner.

**Abfließen einrichten.** Setze den letzten Ankerpunkt des Pfades genau in die Mitte des Abflusses, zum Beispiel eines Gullys, eines Siebs oder einer Öffnung. Dort läuft der Schleim aus. Wähle dann unter **Verhalten am Pfadende** den Eintrag **Abfließen**.

- **Einzugslänge (Schleimbreiten)** bestimmt, auf welcher Strecke vor dem Pfadende der Schleim dünner wird. Sie zählt in Breiten des Schleims, nicht in Pixeln: Bei `2` beginnt die Verjüngung zwei Schleimbreiten vor dem Ende, und ein breiterer Schleim braucht entsprechend mehr Weg. Die Vorgabe ist `2`, möglich sind `1` bis `8`.
- Eine **kurze** Einzugslänge ergibt einen kompakten Übergang, der erst kurz vor dem Abfluss spitz wird. Eine **lange** Einzugslänge ergibt einen ausgedehnten, weichen Übergang. Probiere zum Beispiel `6`, wenn der Schleim langsam und breit in den Abfluss laufen soll.
- Mit **Perspektive** wird die Einzugslänge zusammen mit dem Schleim kleiner oder größer. Ein kleiner, ferner Abfluss bekommt dadurch automatisch einen kurzen Übergang.
- Mit **Tiefenwechsel** kann der Schleim kurz vor dem Ende hinter einer eigenen Bildebene verschwinden, etwa hinter einem Gitterrost oder einem Rand, in dem nur die Öffnung durchsichtig ist. Die Verjüngung läuft dann unter dem Gitter weiter.
- Die Einzugslänge wird nur bei **Abfließen** angezeigt. Dein Wert bleibt erhalten, wenn du kurz zu **Schrumpfen** oder **Tropfen** wechselst. Bei diesen beiden Verhalten ändert sich nichts.
- Schleimpfützen nehmen beim Abfließen nichts auf, und die Durchsichtigkeit des Schleims ändert sich nicht.

Ein Wallpaper, in dem **Abfließen** gewählt ist, öffnet sich nur in Wupsy-Versionen, die diese Funktion kennen. Wupsy 0.9.1 lehnt es mit einer Fehlermeldung ab.

## Perspektive: näher und ferner

Mit **Perspektive** wirkt der Schleim, als liefe er in die Tiefe oder auf dich zu.

1. Schalte unter den Pfadeinstellungen **Perspektive** ein.
2. **Größe am Anfang (%)** und **Größe am Ende (%)** erlauben `10` bis `200`. Vorgabe ist `100` und `30`, also kleiner werdend.
3. **Anfang und Ende tauschen** dreht den Verlauf um.

Anfang und Ende meinen den ersten und letzten Anker der gezeichneten Kurve. Bei **Rückwärts** startet das Material also bei der Größe, die für das Ende eingestellt ist.

- **Breite, Abschnittslänge und Flussgeschwindigkeit** ändern sich gemeinsam. Deine Werte gelten bei `100 %`. In kleinen Bereichen läuft der Schleim langsamer über das Bild, deshalb dauert der Weg länger und das Mindestintervall kann steigen.
- Der **Tropfen** am Pfadende übernimmt die Größe des Pfadendes, an dem er sich löst. Fallstrecke und Falltempo ändern sich nicht.
- **Material größenabhängig abschwächen** (Vorgabe: ein) macht kleine, ferne Teile durchsichtiger und matter. Schalte es aus, wenn der Schleim auch in der Ferne so kräftig bleiben soll wie bei `100 %`.

Die Arbeitsfläche zeigt bei aktiver Perspektive ruhende Beispielabschnitte am Anfang, in der Mitte und am Ende. Auf kurzen Pfaden sind es weniger.

## Tiefenwechsel: vor und hinter einem Bild

Mit **Tiefenwechsel** läuft der Schleim streckenweise hinter einem Gegenstand und dann wieder davor, etwa um einen Arm oder ein Rohr. Du brauchst dafür eine **Zielebene**: eine eigene Bildebene, auf der nur der Gegenstand deckend ist und der Rest transparent, zum Beispiel eine PNG-Datei.

1. Füge den freigestellten Gegenstand über **Bild hinzufügen …** hinzu und lege ihn passend über dein Hintergrundbild.
2. Wähle die Schleimebene im Oberflächenfluss aus. Wähle unter **Tiefenwechsel** bei **Vordergrund-Layer** diese Bildebene. Prüfe, dass **Tiefenwechsel aktivieren** eingeschaltet ist.
3. Wähle bei **Am Pfadanfang (0 %)** entweder **Vor dem Bildlayer** oder **Hinter dem Bildlayer**.
4. Klicke auf **Wechselpunkt hinzufügen**. Trage bei **Pfadposition (%)** ein, wo gewechselt wird, und bei **Nach diesem Punkt**, auf welcher Seite es weitergeht. Mit **Wechselpunkt entfernen** löschst du ihn wieder.

So findest du die richtigen Positionen:

- `0 %` ist der erste Anker, `100 %` der letzte, auch bei **Rückwärts**. Die Prozente messen die Länge der gezeichneten Kurve.
- Bei ausgewählter Ebene zeigen nummerierte Striche auf der Arbeitsfläche die Wechselpunkte, mit denselben Nummern wie **Wechsel 1**, **Wechsel 2** und so weiter im Inspektor. Ziehe einen Strich oder seine Nummer am Pfad entlang, um ihn zu verschieben; **Esc** während des Ziehens bricht ab. Ein Klick auf die Überschrift eines Wechsels oder in sein Positionsfeld hebt seinen Strich hervor.
- Ein Rechtsklick (oder Control-Klick) auf den Pfad bietet **Wechselpunkt hier hinzufügen** an, ein Rechtsklick auf einen Strich entfernt ihn. Jede Aktion ist ein Schritt für **Widerrufen** (⌘Z). Die Form des Pfads ändert sich nie.
- Der Pfad ist **durchgezogen**, wo er vor dem Bildlayer läuft, und **gestrichelt**, wo er dahinter läuft. **Start**, **Ende** und Pfeile zeigen, wohin der Schleim fließt.
- Lege einen Wechsel möglichst **knapp neben** den Gegenstand. Mitten auf einer deckenden Fläche entsteht dort eine gerade Schnittkante.
- Bis zu acht Wechselpunkte sind möglich, jeder mit eigenem Wert zwischen `0` und `100`, in aufsteigender Reihenfolge.

**Grenzen der räumlichen Darstellung.** Es gibt vor und hinter genau einer Bildebene, keine echte Umschlingung. Die Wirkung entsteht aus Pfadform, Tiefenwechseln und gegebenenfalls Perspektive. Ebenen, die zwischen Schleim und Zielebene liegen, können den Schleim dadurch anders verdecken als gewohnt. Teile auf verschiedenen Seiten verschmelzen nicht, und wo sie sich überlappen, wirkt der Schleim dichter. Ein Tropfen am Pfadende bleibt auf der Seite, auf der er sich gelöst hat. Ist die Zielebene ausgeblendet oder entfernt, gilt wieder die normale Ebenenreihenfolge.

## Schleimpfütze

Klicke auf **+** und wähle **Schleimpfütze**. Sie erscheint im unteren Bildbereich und ruht, solange nichts hineintropft. Soll sie Tropfen aufnehmen, achte auf die Reihenfolge in der Liste: Die Pfütze muss **unter** der Schleimquelle stehen (siehe [Tropfen auffangen](#tropfen-auffangen)).

### Position, Größe und Drehung

Ziehe die Pfütze auf der Arbeitsfläche. Ecken und Kanten ändern die Größe (an den Ecken proportional, mit der Umschalttaste frei), der runde Griff dreht. Im Inspektor findest du unter **Form und Platzierung**:

- **Position X (px)** und **Position Y (px)**: Mittelpunkt, Y zählt vom unteren Bildrand.
- **Breite (px)** und **Höhe (px)**: `16` bis `4096`.
- **Drehung** in Grad.

Eine flache Form (deutlich breiter als hoch) wirkt wie eine Pfütze auf dem Boden, die man schräg von oben sieht. Liegt der Drehgriff außerhalb des Bildes, verschiebe die Pfütze kurz oder gib den Winkel ein.

### Generierte Form

Unter **Form** ist **Generierte Form** voreingestellt. Wupsy erzeugt einen unregelmäßigen Umriss.

- **Unregelmäßigkeit der Kontur** (`0` bis `40 %`, Vorgabe `22 %`): von fast oval bis stark gelappt.
- **Seed**: Eine andere Zahl ergibt eine andere Form. Er beeinflusst auch die Wellung der Oberfläche. Neue Pfützen bekommen einen zufälligen Seed, der Würfel daneben setzt einen neuen.

### Individuelle Form malen

Wähle **Individuelle Form**. Beim ersten Wechsel ist die Fläche leer und der Pinsel bereits eingeschaltet.

1. Schiebe und skaliere die noch leere Fläche zuerst an ihren Platz. Ziehe dafür am Rahmen oder an den Griffen. Sobald Material gemalt ist, beendest du zum Verschieben das Malen.
2. Male mit dem **Pinsel** über der Arbeitsfläche. Mit **Größe** stellst du den Durchmesser in Szenenpixeln ein.
3. Zum Wegnehmen aktivierst du den **Radierer** oder hältst beim Beginn eines Strichs die **Wahltaste** gedrückt.
4. Das Menü **Maske** bietet **Maske leeren**, **Maske füllen** und **Maske importieren …**.
5. Beende das Malen mit **Escape** oder durch erneutes Klicken auf **Pinsel**.

Während des Malens siehst du eine Einfärbung der Fläche. Das fertige Material erscheint nach dem Strich, bei großen Flächen mit kurzer Verzögerung.

**Maske importieren.** Verwende eine PNG- oder JPEG-Datei mit höchstens 2048 Pixeln je Seite. Helle Bereiche werden Schleim, dunkle bleiben frei. Bei Farbbildern zählt der Rotkanal, Transparenz wird ignoriert. Die Maske wird auf das Pfützenrechteck gestreckt. Am zuverlässigsten ist eine weiße Form auf schwarzem Grund mit demselben Seitenverhältnis wie die Pfütze.

**Malfläche erweitern.** Brauchst du Platz neben dem Gemalten, trage den gewünschten Zuwachs in Szenenpixeln ein und wähle bei **Malfläche erweitern** die Seite: **Links**, **Rechts**, **Oben** oder **Unten**. Die Seiten drehen sich mit der Pfütze. Das Gemalte behält Größe und Platz. Die Grenze liegt bei 4096 Szenenpixeln und 2048 Maskenpixeln je Seite.

Vergrößerst du dagegen die Pfütze mit den Griffen, wird das Gemalte mitgestreckt und nicht detailreicher. Sehr dünne Striche können verschwinden und sehr schmale Lücken zulaufen.

Beide Formen bleiben gespeichert. Du kannst zwischen **Generierte Form** und **Individuelle Form** wechseln, ohne die gemalte Fläche zu verlieren.

### Abfluss einer individuellen Form

Bei einer individuellen Form kannst du eine **Abflussöffnung** malen: etwa den Schlitz eines Gitterrosts oder ein Loch im Boden. Dort endet das Material, und der Schleim sinkt in einem Trichter zur Öffnung und fließt darauf zu. Bei der generierten Form wirkt kein Abfluss; die gemalte Öffnung bleibt aber gespeichert.

1. Wähle die Pfütze mit **Individuelle Form**. Über den Werkzeugen steht **Zeichnen: Schleimfläche | Abfluss**.
2. Wähle **Abfluss**. Beim ersten Mal entsteht eine leere Abflussmaske. Male die Öffnung mit **Pinsel** und **Radierer** wie die Schleimfläche. Sie erscheint orange und gestreift über dem Schleim.
3. Wechsle zurück auf **Schleimfläche**, um das Material weiter zu bearbeiten. Beide Masken haben eigene Striche und eigene Schritte zum Zurücknehmen.
4. **Abfluss entfernen** (bei gewähltem Abfluss) löscht die Öffnung samt Einstellungen. Die Schleimfläche bleibt unverändert.

Nur eine Öffnung, die den Schleim berührt, wirkt. Liegt sie daneben, bleibt die Pfütze wie ohne Abfluss und ruht. Mehrere Öffnungen sind möglich, auch rund und länglich gemischt.

Sobald eine Abflussmaske besteht, erscheinen im Inspektor die Einstellungen **Abfluss**:

| Einstellung | Wirkung | Bereich und Vorgabe |
| --- | --- | --- |
| **Bewegung** | **Keine**: nur die Absenkung zur Öffnung, ohne Bewegung. **Wellen**: Fronten laufen zur Öffnung. **Wellen mit Oberflächenstruktur**: zusätzlich eine laufende Struktur | Vorgabe: Wellen mit Oberflächenstruktur |
| **Strömung** | **Direkte Strömung**: kürzester Weg zur Öffnung. **Weiche Strömung**: gleichmäßigerer Zulauf, auch um Hindernisse | Vorgabe: Weiche Strömung |
| **Absenkung** | Tiefe des Trichters zur Öffnung | `0` bis `150 %`, Vorgabe `100 %` |
| **Fließgeschwindigkeit** | Tempo von Wellen und Struktur (nicht bei „Keine“) | `0` bis `200` px/s, Vorgabe `60` |
| **Stärke der Oberflächenstruktur** | Nur bei „Wellen mit Oberflächenstruktur“ | `0` bis `200 %`, Vorgabe `100 %` |

Die Einstellungen bleiben beim Umschalten der Bewegung erhalten. Mit **Keine** bleibt die Pfütze für die Arbeitsfläche und für den Desktop ruhig; mit Bewegung läuft sie in der Live-Vorschau und auf dem Desktop. Ein Wechsel von Pause friert sie ein.

**Gitterrost.** Wupsy hat kein eigenes Gitter. Lege über die Pfütze eine Bildebene mit durchsichtigen Zwischenräumen (die Stäbe des Rosts): Der Schleim fließt dann sichtbar unter den Stäben in die Öffnung.

**Beachte:** Ein Tropfen, der über der Öffnung fällt, wird dort nicht aufgenommen (die Öffnung ist kein Material); er sinkt erst in Material weiter auf seinem Weg. Erweiterst du die Malfläche, wächst die Abflussmaske mit. Importierst du eine Schleimmaske mit anderer Auflösung, wird die Öffnung über dasselbe Rechteck mitgestreckt; sehr dünne Öffnungen können dabei verschwinden. Eine eigene Importfunktion für die Abflussmaske gibt es nicht.

### Oberfläche und Material

| Einstellung | Wirkung | Bereich und Vorgabe |
| --- | --- | --- |
| **Oberflächenwölbung** | `0 %` flache Mitte mit rundem Rand, `100 %` durchgehend gewölbt | Vorgabe `0 %` |
| **Randbreite (px)** | Breite des gerundeten Rands | `4` bis `80`, Vorgabe `22` |
| **Oberflächenwellung** | Sanfte, unbewegte Unebenheiten | `0` bis `200 %`, Vorgabe `100 %` |
| **Materialfarbe**, **Reflexionsfarbe** | Wie beim Schleim | Gleiche Vorgaben |
| **Deckkraft (0–1)**, **Glanz (Faktor)** | Wie beim Schleim | `0` bis `1` und `0` bis `2`, Vorgabe `1` |
| **Lichtbrechung**, **Stärke (%)** | Wie beim Schleim, siehe [Lichtbrechung](#lichtbrechung). Dellen und Wellen verbiegen das Bild mit der Oberfläche | Aus, `50` |

Damit Tropfen und Pfütze zusammengehören, gib beiden dieselben Material- und Reflexionsfarben.

### Tropfen auffangen

Pfützen nehmen passende Tropfen von selbst auf; du verknüpfst eine Quelle nur dann mit einer Pfütze, wenn du ihre Tropfen gezielt lenken willst, siehe [Zielpfütze wählen](#zielpfütze-wählen). Das gilt für hängende Fäden, direkte Tropfen und die Tropfen am Ende eines Oberflächenflusses. Dafür müssen diese Bedingungen erfüllt sein:

- **Reihenfolge:** Die Pfütze steht in der Ebenenliste **unter** der Schleimebene, wird also dahinter gezeichnet. Da neue Ebenen ganz oben angelegt werden, lege am einfachsten die Pfütze zuerst an oder ziehe sie nach unten.
- **Weg:** Die Flugbahn trifft Material der Pfütze, und die **Fallstrecke** reicht weit genug hinein.
- **Sichtbarkeit:** Beide Ebenen sind sichtbar, ihre Deckkraft ist über `0`, und die Quelle bewegt sich.
- Der Tropfen startet nicht schon über derselben Materialfläche, auf die er treffen soll.

Verwendet der Oberflächenfluss **Tiefenwechsel**, entscheidet für seine Tropfen stattdessen die Tiefe: Löst sich der Tropfen hinter dem Bild, kann ihn nur eine Pfütze aufnehmen, die in der Liste unter der Zielebene steht. Löst er sich davor, nur eine, die darüber steht.

Jeder Tropfen landet in höchstens einer Pfütze. Er sinkt nahe der Mitte der getroffenen Fläche ein und verschwindet. Die Pfütze wird dadurch nicht größer. Tropfen, die vorbeifallen, verhalten sich wie ohne Pfütze. Liegt eine andere Ebene zwischen Pfütze und Quelle genau über der Landestelle, verdeckt sie den Tropfen kurz vor dem Eintauchen.

### Zielpfütze wählen

Wupsy 0.9.1 und älter können Wallpaper mit einer Zielpfützenverknüpfung oder einer Abflussmaske nicht öffnen.

Normalerweise landet ein Tropfen dort, wo seine Flugbahn Pfützenmaterial trifft. Bei **Hängender Faden** und **Direkter Tropfen** kannst du die Tropfen stattdessen gezielt in eine Pfütze schicken. Im Inspektor der Quelle listet **Zielpfütze** den Eintrag **Keine** und jede Pfütze der Szene unter ihrem Ebenennamen.

1. Male oder füge die Pfütze hinzu (und, wenn du magst, ihre Abflussöffnungen), und füge die Quelle in der Liste darüber hinzu.
2. Wähle die Quelle und unter **Zielpfütze** die Pfütze.

Jetzt landen die Tropfen verteilt über die **ganze** bemalte Fläche der Pfütze, nie in einer Abflussöffnung, und die **Fallstrecke** ist automatisch (das Feld ist durch einen Hinweis mit der verwendeten Strecke ersetzt). **Perspektive** (standardmäßig an) macht Tropfen, die weiter hinten landen, kleiner; schalte sie aus, damit alle Tropfen gleich groß bleiben. Würden ein sehr kurzes **Intervall (s)** oder viele Quellen die Tropfengrenzen überschreiten (8 je Quelle, 64 je Szene), wird das Intervall verlängert, und der Inspektor nennt den verwendeten Wert. Dein eigener Wert bleibt gespeichert.

Die Verknüpfung folgt der Pfütze selbst, nicht ihrem Namen oder ihrer Position: Du kannst sie frei umbenennen oder verschieben, und Pfützen mit gleichem Namen bleiben unterscheidbar („… (1 von 2, von oben)“). Duplizierst du die Quelle, bleibt die Verknüpfung; eine duplizierte Pfütze ist eine neue Pfütze. Wird die Pfütze gelöscht oder ausgeblendet, liegt die Quelle in der Liste **unter** der Pfütze oder ist die Pfütze von der Quelle aus nicht erreichbar, fallen die Tropfen ohne eine Pfütze zu treffen, und der Inspektor nennt den Grund. Es wird nichts für dich geändert: Verschiebe die Quelle über die Pfütze, blende die Pfütze wieder ein oder wähle **Keine**. Mit **Keine** verhalten sich die Tropfen wie bisher. Der Oberflächenfluss hat keine Zielpfütze.

### Auf Tropfen reagieren

Unter **Aufprallreaktionen** ist **Auf Tropfen reagieren** eingeschaltet. Treffer erzeugen eine Delle, eine Welle und eine kurze Verformung am Rand. Ausgeschaltet werden Tropfen weiterhin aufgenommen, nur ohne diese Reaktion.

- **Reaktion**: **Weich** (Vorgabe) für normalen Schleim, **Schwer** für sehr zähe Masse, **Klingend** für dünnflüssigeres, fast wässriges Material.
- **Reaktionsstärke** (`25` bis `200 %`, Vorgabe `100 %`): Außerdem reagieren große und schnelle Tropfen stärker.
- **Wellenperspektive** (`25` bis `100 %`, Vorgabe `100 %`): `100 %` ergibt kreisförmige Wellen wie bei Aufsicht. Kleinere Werte stauchen sie in der Höhe der Pfütze zu Ellipsen. Für eine flach gesehene Bodenpfütze passen oft `40` bis `60 %`.

Wellen enden nach etwa zwei Sekunden. Bei sehr dichtem Tropfen löst nicht jeder Treffer eine eigene Welle aus.

### Spritzer

Schalte **Spritzer erzeugen** ein (Vorgabe: aus). Den Schalter gibt es nur bei eingeschaltetem **Auf Tropfen reagieren**.

| Einstellung | Wirkung |
| --- | --- |
| **Spritzervariante** → **Dezent** | Wenige kleine Tröpfchen, niedrig und nah (Vorgabe) |
| **Spritzervariante** → **Kräftig** | Größere Tröpfchen, höher und weiter |
| **Spritzervariante** → **Länglich** | Tröpfchen, die anfangs fadenartig in die Länge gezogen sind |
| **Spritzstärke (%)** | `25` bis `200`, Vorgabe `100`. Höhe, Weite und etwas auch die Größe |
| **An Reaktionsvariante anpassen** | Vorgabe: ein. **Schwer** spritzt flacher und träger, **Klingend** höher und feiner. Aus: nur die Spritzervariante zählt |

Spritzer sind reine Zierde: Sie lösen keine weiteren Treffer oder Wellen aus. Sie dürfen über den Pfützenrand hinausfliegen. Bei dichtem Tropfen spritzt nicht jeder Treffer. Auf sehr dunklem oder stark durchsichtigem Material sind Wellen und Spritzer schwer zu erkennen. In sehr schmalen Teilen einer Form fallen Reaktionen schwach aus, und Wellen laufen auch an Löchern und Buchten geradlinig vorbei.

## Auf Standardwerte zurücksetzen

**Auf Standardwerte zurücksetzen** am Ende des Inspektors gibt es für Schleim und für die Schleimpfütze.

- **Schleim:** Alle Einstellungen aller Modi kehren zurück, auch Position, Größe und Perspektive, und die Ebene zeigt wieder den Modus einer neuen Ebene. **Seed**, **Zyklusversatz**, Zielpfütze, Tiefenziel und Wechselpunkte bleiben. Der gezeichnete Pfad bleibt samt Verknüpfung gespeichert, ist aber erst wieder sichtbar, wenn du **Oberflächenfluss** wählst; er läuft dann vorwärts.
- **Schleimpfütze:** Material, Spritzer und Abflusswerte kehren zurück, und die Pfütze zeigt wieder die **Generierte Form**. Der **Seed** bleibt, und Schleimebenen treffen sie weiterhin. Eine gemalte Form und ein gemalter Abfluss bleiben gespeichert und kommen mit **Individuelle Form** zurück. Hast du eine Form gemalt, bleiben auch Position, Größe und Drehung, denn ein anderer Rahmen würde die Malerei verzerren.

Ein **⌘Z** nimmt es zurück ([Details](EDITOR.de.md#einen-ganzen-effekt-zurücksetzen)).

## Ebenen duplizieren, prüfen und Änderungen zurücknehmen

- **Duplizieren:** Wähle im Kontextmenü der Ebene **Ebene duplizieren** oder drücke **⌘D** außerhalb eines Textfelds. Die Kopie erscheint in der Liste direkt über dem Original und ist ausgewählt. Sie hat eigene Einstellungen. Sie übernimmt aber auch **Seed** und **Zyklusversatz** und läuft deshalb zunächst deckungsgleich. Ändere den Zyklusversatz, den Seed (bei Variation) oder die Position. Bei einer Pfütze ergibt ein neuer Seed eine andere Form. Eine gemalte Maske ändert sich in der Kopie unabhängig vom Original.
- **Pausieren:** Mit den Schaltflächen **Live-Vorschau pausieren** und **Live-Vorschau wiedergeben** hältst du die Bewegung an.
- **Einzelbilder:** Bei angehaltener Vorschau gehst du mit **Einzelbild zurück** und **Einzelbild vor** genau durch Abriss, Treffer oder Tiefenwechsel.
- **Vergrößern:** **Live-Vorschau vergrößern** zeigt Details wie Glanzlichter und Spritzer. **Live-Vorschau in den Editor zurückholen** stellt die normale Ansicht wieder her.
- **Rückgängig:** **⌘Z** nimmt eine Änderung zurück, **⇧⌘Z** stellt sie wieder her. Jeder Pinselstrich ist ein eigener Schritt.

Die Arbeitsfläche zeigt ruhende Zustände: den Ansatz, den ruhenden Abschnitt eines Flusses und die Pfütze ohne Wellen. Bewegung siehst du in der Live-Vorschau und auf dem Desktop. Näheres zu Zahlenfeldern, ungültigen Eingaben und Sichern steht in der [Editor-Anleitung](EDITOR.de.md).

## Fünf Beispiele zum Nachmachen

Die Werte sind Ausgangspunkte für ein Bild von etwa 1920 × 1080 Pixeln, keine allgemein richtigen Einstellungen. Passe Größen, Strecken und Farben an dein Wallpaper an. Nicht genannte Einstellungen bleiben auf der Vorgabe.

### 1. Schleim tropft von der Decke

1. Füge **Schleim** hinzu. Der Modus ist **Hängender Faden**, die **Startregion** **Punkt**.
2. Ziehe den Ansatz an den oberen Bildrand. Setze **Ansatz Y (px)** auf die Bildhöhe plus `10`, hier `1090`.
3. Schalte **Ansatz anzeigen** aus.
4. Stelle **Fadenbreite** `20`, **Maximale Fadenlänge** `140`, **Tropfengröße** `20` und **Fallstrecke ab Ansatz** `600` ein.
5. Lass den **Automatischen Zyklus** gewählt und setze **Zusätzliche Wartezeit, max. (s)** auf `4`.

Der Faden scheint nun von oberhalb des Bildes zu kommen. Soll er an einem Balken im Bild beginnen, setze den Ansatz knapp hinter dessen Unterkante und lege den freigestellten Balken als Bildebene davor.

### 2. Unregelmäßig tropfende Fläche

1. Füge **Schleim** hinzu und wähle **Direkter Tropfen**. Ziehe den Ansatz an die Unterseite der Fläche, die tropfen soll.
2. Wähle **Startregion** → **Rechteck**, **Regionsbreite** `600`, **Regionshöhe** `20`.
3. Wähle **Zeitsteuerung** → **Emissionsintervall**, dann **Intervall (s)** `3` und **Intervallvariation** `30`.
4. Stelle **Fallstrecke ab Ansatz** `500`, **Tropfengröße** `18` und **Tropfengrößenvariation** `30` ein.
5. Setze **Anzahl der Tropfquellen** auf `3`.
6. Gefällt dir das Muster nicht, klicke bei **Seed** auf den Würfel.

Meldet Wupsy ein zu kurzes Intervall, etwa nach einer längeren Fallstrecke, erhöhe das **Intervall (s)** oder verringere die Anzahl.

### 3. Schleim läuft an einer Oberfläche entlang

1. Füge **Schleim** hinzu und wähle **Oberflächenfluss**.
2. Ziehe das Bewegungsrechteck über den Bereich, den der Schleim überqueren soll.
3. Klicke auf **Pfad bearbeiten**. Setze den linken Anker an den Beginn der Oberfläche und den rechten ans Ende, etwas tiefer. Füge per Doppelklick in der Mitte einen Anker ein und forme mit seinen Griffen den Bogen. Klicke auf **Pfadbearbeitung beenden**.
4. Stelle **Flussgeschwindigkeit** `40`, **Flussbreite** `28` und **Abschnittslänge** `200` ein.
5. Schalte **Perspektive** ein, mit **Größe am Anfang** `100` und **Größe am Ende** `60`.
6. Optional: Wähle **Verhalten am Pfadende** → **Tropfen**, **Tropfengröße** `18`, **Fallrichtung** `180` und **Fallstrecke ab Pfadende** `250`.
7. Lass den **Automatischen Zyklus** gewählt und setze **Zusätzliche Wartezeit** auf `3`.

Läuft der Schleim in die falsche Richtung, wähle bei **Pfadrichtung** **Rückwärts** und tausche bei Bedarf **Anfang und Ende** der Perspektive.

### 4. Tropfen landen in einer Pfütze

1. Füge **zuerst** eine **Schleimpfütze** hinzu. Bei einem Bild von 1920 × 1080 liegt sie bei **Position X** `960`, **Position Y** `270`, mit `480 × 240`.
2. Füge danach **Schleim** hinzu und wähle **Direkter Tropfen**. So steht die Pfütze in der Liste unter der Quelle.
3. Setze **Ansatz X** `960` und **Ansatz Y** `620`, **Fallrichtung** `180`, **Fallstrecke ab Ansatz** `400` und **Tropfengröße** `24`.
4. Lass den **Automatischen Zyklus** gewählt und setze **Zusätzliche Wartezeit** auf `1`.
5. Wähle die Pfütze. Lass **Reaktion** auf **Weich** und stelle **Wellenperspektive** auf `50 %`.
6. Schalte **Spritzer erzeugen** ein, mit **Spritzervariante** **Dezent**.
7. Prüfe in der **Live-Vorschau**, ob der Tropfen etwa in der Mitte der Pfütze eintaucht. Wenn nicht, verschiebe Ansatz oder Pfütze oder ändere die Fallstrecke. Oder wähle die Quelle und unter **Zielpfütze** die Pfütze: Die Tropfen landen dann über die ganze Pfütze, egal bei welcher Fallstrecke.

### 5. Transparente Schleimpfütze mit Lichtbrechung

1. Lege ein Hintergrundbild mit klarer Struktur an, etwa Text, Streifen oder ein Muster. Auf einer einfarbigen Fläche wäre die Wirkung nicht zu sehen.
2. Füge eine **Schleimpfütze** hinzu, bei einem Bild von 1920 × 1080 mit **Position X** `960`, **Position Y** `540` und `640 × 320`.
3. Stelle die **Materialfarbe** auf ein helles Grün und die **Deckkraft (0–1)** auf `0,5`. Bei `1` wäre kaum etwas zu sehen.
4. Schalte **Lichtbrechung** ein. Das Bild hinter der Pfütze verbiegt sich nun mit ihrer Oberfläche, am stärksten dort, wo sie gekrümmt ist.
5. Vergleiche die Stärke: Setze **Stärke (%)** nacheinander auf `20`, `50` und `100` und schaue jeweils in die vergrößerte **Live-Vorschau**. Bei `0` ist die Wirkung ausgeschaltet.
6. Optional: Füge danach **Schleim** mit **Direkter Tropfen** hinzu (**Ansatz X** `960`, **Ansatz Y** `890`, **Fallrichtung** `180`, **Fallstrecke ab Ansatz** `400`; der Tropfen trifft die Pfütze dann etwa in der Mitte). So steht die Pfütze unter der Quelle. Beobachte, wie die Wellen nach jedem Treffer das Bild dahinter wabern lassen.

Wähle für den Alltag eher mittlere Werte. Schalte die Lichtbrechung nur bei den Ebenen ein, bei denen du sie siehst.

## Sinnvoll dosieren und Grenzen kennen

Wenige gut platzierte Quellen wirken oft natürlicher als viele. Wie viel Leistung eine Szene braucht, hängt von deinem Mac, der Bildschirmauflösung und der gesamten Szene ab. Prüfe anspruchsvolle Szenen mit der Performance-Diagnose (Tachometersymbol in der Live-Vorschau).

Aufwendiger wird eine Szene vor allem durch:

- viele Schleimebenen, Tropfquellen und kurze Emissionsintervalle,
- lange Fallstrecken, bei denen viele Tropfen gleichzeitig unterwegs sind,
- viele gleichzeitige Flussabschnitte, besonders mit Verschmelzung und Tiefenwechsel,
- große oder zahlreiche Pfützen mit Reaktionen und Spritzern,
- eingeschaltete Lichtbrechung, besonders bei mehreren brechenden Ebenen auf großen Bildschirmen.

Eine ruhende Pfütze ohne Treffer und eine Quelle mit Geschwindigkeit `0` bewegen sich nicht.

Feste Grenzen je Wallpaper:

| Was | Grenze |
| --- | --- |
| Schleimebenen | 16, auch ausgeblendete |
| Schleimpfützen | 8 |
| Gleichzeitig fallende Tropfen | 8 je Schleimebene, 64 in der Szene |
| Gleichzeitige Flussabschnitte | 8 je Ebene, 32 in der Szene |
| Tropfquellen je Rechteck | 4 |

Wupsy rechnet vorsorglich mit dem, was gleichzeitig vorkommen kann, auch bei ausgeblendeten Ebenen. Überschreitet eine Einstellung eine Grenze, wird sie mit einem Hinweis abgelehnt. Das gilt auch beim Hinzufügen und Duplizieren von Ebenen: Die Meldung nennt die erreichte Grenze, und am Hintergrundbild ändert sich nichts. Sichtbarer Schleim wird nicht stillschweigend weggelassen.

## Wenn etwas anders aussieht als erwartet

- **Es ist kein Schleim zu sehen.** Prüfe **Sichtbar**, **Deckkraft** und ob eine deckende Ebene weiter oben in der Liste davorliegt. Bei ausgeblendetem Ansatz ist zwischen den Zyklen nichts zu sehen. Direkt nach dem Szenenstart können Rechteckquellen, Emissionsintervall und Oberflächenfluss noch leer sein, auch im Vorschaubild der Mediathek.
- **Nichts bewegt sich.** Prüfe, ob die Live-Vorschau läuft und **Zyklusgeschwindigkeit** oder **Flussgeschwindigkeit** über `0` liegt. Die Arbeitsfläche zeigt immer nur ruhende Zustände.
- **Die Ebene lässt sich nicht verschieben.** Doppelklicke sie auf der Arbeitsfläche. Beende vorher die Pfadbearbeitung oder den Pinsel.
- **Wie verschiebe ich eine sehr flache Quellregion?** Wähle die Ebene aus und ziehe nahe ihrer Mitte: Bei jeder Zoomstufe verschiebt sie eine unsichtbare Fläche von mindestens 24 × 24 Bildschirmpunkten. Die Griffe haben Vorrang. Ist die Region auf dem Bildschirm auch sehr schmal, ziehe knapp über oder unter ihrer Mitte, zoome hinein oder gib **Ansatz X (px)** und **Ansatz Y (px)** ein.
- **Das Drehen des Ansatzes ändert die Fallrichtung nicht.** Stelle **Fallrichtung im Bild (°)** ein.
- **Der Faden ist kürzer als eingestellt.** Erhöhe die **Fallstrecke**.
- **Tropfen fallen durch die Pfütze oder liegen hinter ihr.** Die Pfütze muss in der Liste unter der Quelle stehen. Prüfe auch Flugbahn, Fallstrecke, Sichtbarkeit und bei Tiefenwechsel die Seite.
- **Es gibt keine Wellen oder Spritzer.** Prüfe **Auf Tropfen reagieren** und **Spritzer erzeugen** und schau in die Live-Vorschau. Probiere eine hellere Material- oder Reflexionsfarbe.
- **Eine individuelle Pfütze ist unsichtbar.** Die Maske ist noch leer. Male Material oder wähle **Maske füllen**.
- **Wupsy lehnt eine Einstellung ab.** Lies den Hinweis: Meist hilft ein längeres Intervall, eine kürzere Fallstrecke, weniger Tropfquellen oder beim Oberflächenfluss ein höheres Tempo.
- **Der Tiefenwechsel wirkt nicht.** Wähle eine sichtbare Bildebene als **Vordergrund-Layer** und prüfe **Tiefenwechsel aktivieren** und die Wechselpunkte.
- **Zwei Kopien laufen exakt gleich.** Ändere **Zyklusversatz** oder **Seed**.

[Zur deutschen Editor-Anleitung](EDITOR.de.md) · [Technische Dokumentation zum Slime-Effekt](../effects/SLIME.md)
