# Wellen in Wupsy

[English](RIPPLE.md)

Wellen lassen ein Bild wirken, als zögen bewegte Wellen hindurch: eine Wasseroberfläche, Hitzeflimmern oder das Wabern einer fernen Aussicht. Der Effekt verschiebt die Pixel einer Bildebene ein wenig, in einem Wellenmuster, das weiterwandert. Es ist eine Verzerrung und keine Wassersimulation: Es gibt weder Uferlinie noch Schaum oder Nässe, und auch Gegenstände im Wirkungsbereich können sich verbiegen.

## Wellen hinzufügen

1. Öffne dein Hintergrundbild im Editor und wähle die **Bildebene** aus, die du verzerren möchtest.
2. Klicke neben **Ebenen / Effekte** auf **+** und wähle **Wellen**. Der Effekt erscheint eingerückt unter der Bildebene.
3. Öffne die **Live-Vorschau** und bewege die Regler. Die Arbeitsfläche zeigt nur die Anordnung deiner Ebenen; die Wellen siehst du in der Live-Vorschau und auf dem Desktop.

Standardmäßig wirken Wellen auf das ganze Bild. Mit einer Maske kannst du das begrenzen (siehe unten).

## Die Wellen formen

| Einstellung | Wirkung |
| --- | --- |
| **Wellenstärke** | Wie weit die Pixel verschoben werden. Bei `0` wird das Bild nicht verzerrt. |
| **Wellenlänge** | Der Abstand zwischen den Wellen. Große Werte geben breite, langsame Dünung, kleine Werte feine Kräuselung. |
| **Ausbreitungsgeschwindigkeit** | Wie schnell die Wellen wandern. Bei `0` steht das Muster still. |
| **Bewegungsrichtung (°)** | Die Richtung, in der die Wellen im Bild wandern. |
| **Streckung** | Streckt das Muster. `1` ist gleichmäßig; andere Werte machen die Wellen in einer Richtung länger. |

Beginne mit kleinen Werten: Eine sanfte **Wellenstärke** zwischen `2` und `8` ist ein ruhiger Bereich zum Einstieg. Die Vorgaben sind ein guter Start: **Wellenstärke** `6`, **Wellenlänge** `120`, **Ausbreitungsgeschwindigkeit** `20`, **Bewegungsrichtung (°)** `180` und **Streckung** `1`.

### Erweiterte Einstellungen

Öffne **Erweiterte Einstellungen** für feinere Kontrolle:

- **Evolution** bestimmt, wie schnell sich die einzelnen Wellen unabhängig vom Wandern über die Zeit verändern. Bei `0` zusammen mit **Ausbreitungsgeschwindigkeit** `0` steht das Muster völlig still.
- **Strukturrotation (°)** dreht das Muster selbst, ohne die Wanderrichtung zu ändern.
- **Seitliches Detail** bestimmt, wie fein der seitliche Anteil der Verzerrung ist. Höhere Werte geben feinere Strukturen, nicht grundsätzlich weniger Bewegung.
- **Seed** wählt eines von vielen Wellenmustern. Gleiche Einstellungen mit gleichem Seed sehen immer gleich aus. Neue Welleneffekte bekommen einen zufälligen Seed, der Würfelknopf daneben setzt einen neuen ([Seed und Würfel](EDITOR.de.md#seed-und-würfel)).

Die Regler decken alltägliche Werte ab. In die Zahlenfelder kannst du größere Werte tippen, zum Beispiel eine **Wellenlänge** jenseits des Reglerendes.

## Den Effekt mit einer Maske begrenzen

Eine Maske legt fest, wo die Wellen wirken: Weiße Bereiche erhalten den vollen Effekt, schwarze keinen und graue einen Teil. Zum Malen wählst du den Effekt aus, klickst auf **Pinsel** und malst über das Bild. Hat der Effekt noch keine Maske, erzeugt der erste Strich eine neue, schwarze Maske, du malst also dorthin, wo die Wellen erscheinen sollen. Mit der **Wahltaste** radierst du.

Das Menü **Maske** bietet **Maske erstellen**, **Maske füllen**, **Maske leeren**, **Maske importieren …** und **Maske entfernen**. Eine importierte Maske verwendet bei Farbbildern den Rotkanal und ignoriert Transparenz. Nimm weiche Pinselkanten, damit die Wellen sanft einsetzen. Gegenstände in einem weichen Übergang können verzerrt wirken, denn Wellen erkennen keine Uferlinie.

## Zum Nachmachen: sanftes Wasser unter einer Brücke

Die folgenden Werte sind Vorschläge innerhalb der zulässigen Bereiche. Passe sie an dein Bild an.

1. Füge dem Foto **Wellen** hinzu. Stelle **Wellenstärke** auf `4` und **Wellenlänge** auf `90`.
2. Stelle **Ausbreitungsgeschwindigkeit** auf `15` und **Bewegungsrichtung (°)** auf `180`, damit die Wellen seitlich treiben.
3. Klicke auf **Pinsel** und male nur das Wasser. Halte den Pinsel an den Brückenpfeilern weich.
4. Erhöhe in der **Live-Vorschau** die **Wellenstärke** langsam, bis das Wasser lebendig wirkt, die Pfeiler aber ruhig bleiben.

## Auf Standardwerte zurücksetzen

**Auf Standardwerte zurücksetzen** am Ende des Inspektors setzt alle Werte dieses Welleneffekts zurück, auch die erweiterten. Maske und **Seed** bleiben, ebenso die anderen Effekte des Bildes. Ein **⌘Z** nimmt es zurück ([Details](EDITOR.de.md#einen-ganzen-effekt-zurücksetzen)).

## Grenzen und Wissenswertes

- Wellen, Wolken und Strömung teilen sich die Effektgrenzen: bis zu 32 Effekte je Bildebene und 256 Effektdurchläufe je Hintergrundbild. Ausgeblendete Ebenen zählen mit.
- Die Masken aller Wellen-Effekte eines Hintergrundbilds belegen zusammen höchstens **32 MiB**. Große Bildebenen haben große Masken. Das Entfernen eines Welleneffekts oder seiner Maske entlastet diese Grenze. Siehe [Ressourcengrenzen](EDITOR.de.md#ressourcengrenzen).
- Mehrere Effekte auf einer Bildebene arbeiten nacheinander in der Reihenfolge der Liste. Probiere beide Reihenfolgen, wenn das Ergebnis überrascht.
- Die **Bewegungsrichtung** schiebt die Wellen über das Bild. Sie erzeugt nicht den Eindruck, dass Wellen auf dich zukommen. Für gerichtete Bewegung in einer gemalten Fläche nimm [Strömung](STROEMUNG.md).

## Wenn etwas anders aussieht als erwartet

- **Es passiert nichts.** Prüfe, dass **Wellenstärke** über `0` liegt, dass **Ausbreitungsgeschwindigkeit** oder **Evolution** über `0` liegt und dass Effekt und Bildebene sichtbar sind. Bewegung siehst du nur in der Live-Vorschau und auf dem Desktop.
- **Das Bild wabert zu stark.** Senke die **Wellenstärke** oder erhöhe die **Wellenlänge**.
- **Die Wellen erscheinen an der falschen Stelle.** Prüfe die Maske. Eine leere, schwarze Maske blendet den Effekt überall aus.
- **Ich kann keine Wellen hinzufügen.** Der Eintrag im **+**-Menü ist ausgegraut, wenn keine Bildebene ausgewählt ist oder eine Grenze erreicht wurde. Eine Beschriftung unter der Ebenenliste nennt die Ursache.

[Zur deutschen Editor-Anleitung](EDITOR.de.md) · [Technische Dokumentation zu den Wellen](../effects/RIPPLE.md)
