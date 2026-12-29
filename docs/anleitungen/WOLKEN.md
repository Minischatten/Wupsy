# Wolken in Wupsy

[English](CLOUDS.md)

Wolken lassen weiche Wolkenmuster über ein Bild ziehen, zum Beispiel über einen Himmel, eine Bergkette oder eine Nachtszene. Wupsy erzeugt die Wolken selbst, du brauchst also kein zusätzliches Bild. Der Effekt hellt das Bild dort auf oder beschattet es, wo Wolken erscheinen. Wo sie erscheinen, bestimmst du, indem du eine Maske malst.

## Wolken hinzufügen und malen, wo sie erscheinen

1. Öffne dein Hintergrundbild im Editor und wähle die **Bildebene** aus, die Wolken bekommen soll.
2. Klicke neben **Ebenen / Effekte** auf **+** und wähle **Wolken**. Der Effekt erscheint eingerückt unter der Bildebene.
3. Ein neuer Wolkeneffekt beginnt mit einer **schwarzen Maske**, es sind also noch keine Wolken zu sehen. Klicke entweder auf **Pinsel** und male die Fläche, in der Wolken erscheinen sollen, oder wähle im Menü **Maske** den Eintrag **Maske füllen**, damit Wolken das ganze Bild bedecken.
4. Schau in die **Live-Vorschau**. Die Arbeitsfläche zeigt nur die Anordnung deiner Ebenen; die ziehenden Wolken siehst du in der Live-Vorschau und auf dem Desktop.

Halte beim Malen die **Wahltaste** gedrückt, um zu radieren, und die **Leertaste**, um die Ansicht zu verschieben. Radieren entfernt die Bemalung vollständig, auch bei niedriger Deckkraft.

## Die Wolken formen

| Einstellung | Wirkung |
| --- | --- |
| **Horizontalgeschwindigkeit (px/s)** | Wie schnell die Wolken seitwärts ziehen. Positive Werte bewegen nach rechts, negative nach links. |
| **Vertikalgeschwindigkeit (px/s)** | Wie schnell sie nach oben oder unten ziehen. Positive Werte bewegen nach unten. |
| **Intensität** | Wie stark die Wolken sichtbar sind. Bei `0` sind sie unsichtbar. |
| **Dichte** | Wie viel der gemalten Fläche die Wolken bedecken. Niedrige Werte geben wenige verstreute Wolken, hohe eine fast geschlossene Decke. |
| **Helligkeit** | Der Ton der Wolken, von dunkel (`0`) über Weiß (`1`) bis etwas heller (bis `2`). Sie ändert den Ton, nicht die Deckkraft. |
| **Primärskalierung** | Die Größe der Wolkenstrukturen. Größere Werte geben größere Wolken. |
| **Seed** | Bestimmt Form und Lage der Wolken. Der Würfel daneben ergibt ein neues Muster bei sonst gleichen Einstellungen ([Details](EDITOR.de.md#seed-und-würfel)). |

Die Regler decken alltägliche Werte ab; größere kannst du in die Zahlenfelder tippen. Eine langsame Drift von `5` bis `20` px/s ist ein ruhiger Bereich zum Einstieg. Hat ein Wolkeneffekt in einer vorhandenen Szene bereits ein zweites Wolkenfeld, erscheinen dessen Geschwindigkeiten als **Zweites Feld: Horizontalgeschwindigkeit (px/s)** und **Zweites Feld: Vertikalgeschwindigkeit (px/s)**.

## Die Maske steuern

Das Menü **Maske** bietet **Maske erstellen**, **Maske füllen**, **Maske leeren**, **Maske importieren …** und **Maske entfernen**. Nimm weiche Pinselkanten für sanfte Übergänge und eine niedrige Pinsel-**Deckkraft** für dünne Wolkenbänke. Weiße Maskenbereiche erhalten den vollen Effekt, schwarze keinen und graue einen Teil. Eine importierte Maske verwendet bei Farbbildern den Rotkanal und ignoriert Transparenz.

## Zum Nachmachen: Wolken über einem Bergpanorama

Die folgenden Werte sind Vorschläge innerhalb der zulässigen Bereiche. Passe sie an dein Bild an.

1. Füge dem Bergbild **Wolken** hinzu und klicke auf **Maske füllen**.
2. Klicke auf **Pinsel** und radiere mit gedrückter **Wahltaste** die Wolken von den Bergen selbst, damit sie nur über den Himmel ziehen.
3. Stelle **Horizontalgeschwindigkeit (px/s)** auf `10` und **Vertikalgeschwindigkeit (px/s)** auf `0`.
4. Stelle **Intensität** auf etwa `0,4` und **Dichte** auf etwa `0,5` und passe dann die **Primärskalierung** an, bis die Wolken zum Bild passen. Prüfe die **Live-Vorschau**.

## Auf Standardwerte zurücksetzen

**Auf Standardwerte zurücksetzen** am Ende des Inspektors setzt alle Werte dieses Wolkeneffekts zurück. Maske und **Seed** bleiben, ebenso die anderen Effekte des Bildes. Ein zweites Wolkenfeld aus einem älteren Hintergrundbild wird entfernt, weil neue Wolken keines haben. Ein **⌘Z** nimmt es zurück ([Details](EDITOR.de.md#einen-ganzen-effekt-zurücksetzen)).

## Grenzen und Wissenswertes

- Wolken, Wellen und Strömung teilen sich die Effektgrenzen: bis zu 32 Effekte je Bildebene und 256 Effektdurchläufe je Hintergrundbild. Ausgeblendete Ebenen zählen mit.
- Jeder Wolkeneffekt hat eine Maske in der Größe seiner Bildebene. Die Wolkenmasken eines Hintergrundbilds belegen zusammen höchstens **32 MiB**. Das Entfernen eines Wolkeneffekts oder seiner Maske entlastet diese Grenze. Siehe [Ressourcengrenzen](EDITOR.de.md#ressourcengrenzen).
- Wolken fügen dem Bild Licht und Schatten hinzu. Es ist kein physikalisches Wolkenmodell, und das Bild wird dadurch nicht durchsichtig.

## Wenn etwas anders aussieht als erwartet

- **Ich sehe keine Wolken.** Die neue Maske ist schwarz. Male mit dem **Pinsel** oder wähle **Maske füllen**. Prüfe außerdem, dass **Intensität** und **Dichte** über `0` liegen.
- **Die Wolken bewegen sich nicht.** Möglicherweise stehen beide Geschwindigkeiten auf `0`. Bewegung siehst du nur in der Live-Vorschau und auf dem Desktop.
- **Die Wolken wirken zu dunkel oder zu hell.** Ändere die **Helligkeit**. Weiß ist die Grenze dessen, was der Bildschirm darstellen kann.
- **Ich kann keine Wolken hinzufügen.** Der Eintrag im **+**-Menü ist ausgegraut, wenn keine Bildebene ausgewählt ist oder eine Grenze erreicht wurde. Eine Beschriftung unter der Ebenenliste nennt die Ursache.

[Zur deutschen Editor-Anleitung](EDITOR.de.md) · [Technische Dokumentation zu den Wolken](../effects/CLOUDS.md)
