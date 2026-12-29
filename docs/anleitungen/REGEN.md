# Regen in Wupsy

[English](RAIN.md)

Regen lässt weiße Regenstreifen über dein Hintergrundbild fallen. Der Effekt ist eine eigene Ebene, du kannst ihn also hinter einen Vordergrund legen, etwa einen Fensterrahmen oder eine Person, oder vor alles. Standardmäßig regnet es über das ganze Bild, und mit einer gemalten Maske beschränkst du den Regen auf einen Teil der Szene.

## Regen hinzufügen

1. Öffne dein Hintergrundbild im Editor. Klicke neben **Ebenen / Effekte** auf **+** und wähle **Regen**. Dafür brauchst du keine Auswahl.
2. Die neue Ebene erscheint ganz oben in der Ebenenliste und deckt die ganze Szene ab. Schau in die **Live-Vorschau**; die Arbeitsfläche zeigt nur die Anordnung deiner Ebenen, nicht den fallenden Regen.
3. Wähle die Ebene aus, um ihre Einstellungen im Inspektor zu sehen.

## Das Aussehen des Regens einstellen

| Einstellung | Wirkung |
| --- | --- |
| **Menge** | Wie viele Tropfen fallen. Die neue Ebene beginnt bei `150`. Bei `0` regnet es nicht. |
| **Geschwindigkeit** | Wie schnell die Tropfen fallen. Die neue Ebene beginnt bei `900`. |
| **Neigung (°)** | Wie schräg der Regen fällt. `0` fällt senkrecht nach unten; positive Werte neigen nach rechts, negative nach links. |
| **Tropfen 1–3: Länge** und **Tropfen 1–3: Dicke** | Der Regen verwendet drei gemischte Tropfenformen. Stelle Länge und Dicke jeder Form ein. |
| **Seed** | Bestimmt, wo die einzelnen Tropfen fallen, wie nah und wie durchsichtig sie sind und welche Form sie haben. Der Würfel daneben verteilt den Regen neu ([Details](EDITOR.de.md#seed-und-würfel)). |

Die Regler decken alltägliche Werte ab. In die Zahlenfelder kannst du größere Werte tippen, zum Beispiel für die **Menge** mehr als `300` bis `2000`. Regen hat keine Farbeinstellung: Die Streifen sind weiß und mehr oder weniger durchsichtig.

## Regen vor oder hinter andere Ebenen legen

Die Ebenenreihenfolge bestimmt, was der Regen verdeckt. Ebenen weiter oben in der Liste können den Regen verdecken. Soll es nur im Hintergrund regnen und der Regen hinter einem Fensterrahmen oder einer Person vorbeifallen, ziehe die Regenebene in der Ebenenliste unter dieses Bild. Soll er vor allem fallen, lass ihn ganz oben.

## Regen nur dort, wo du ihn willst

Standardmäßig bedeckt der Regen die ganze Szene (**Ganze Fläche**). Um ihn zu begrenzen, wähle die Regenebene aus und klicke auf **Pinsel**. Der Pinsel malt den Regenbereich. Hat die Ebene noch keine Maske, erzeugt der erste Strich eine neue, schwarze Maske, du malst also die Fläche, in der es regnen soll. Mit der **Wahltaste** radierst du. Um aus einer vollen Maske zu radieren, erstelle zuerst eine Maske und fülle sie mit **Maske füllen**.

Das Menü **Maske** bietet **Maske erstellen**, **Maske füllen**, **Maske leeren**, **Maske importieren …** und **Maske entfernen**. **Ganze Fläche** entfernt die Maske, und es regnet wieder überall. Weiße Maskenbereiche erhalten den vollen Regen, schwarze keinen, graue einen Teil. Eine importierte Maske verwendet bei Farbbildern den Rotkanal und ignoriert Transparenz.

## Zum Nachmachen: Regen vor dem Fenster

Die folgenden Werte sind Vorschläge innerhalb der zulässigen Bereiche. Passe sie an dein Bild an.

1. Lege dein Zimmerbild mit dem Fensterrahmen ganz nach oben in die Ebenenliste und das Außenbild darunter.
2. Füge **Regen** hinzu. Ziehe ihn zwischen das Außenbild und den Fensterrahmen.
3. Stelle **Neigung (°)** auf etwa `10`, damit der Regen leicht nach rechts fällt.
4. Erhöhe die **Menge**, bis es nach gleichmäßigem Regen aussieht, und prüfe die **Live-Vorschau**.

## Auf Standardwerte zurücksetzen

**Auf Standardwerte zurücksetzen** am Ende des Inspektors setzt alle Regenwerte zurück. Maske und **Seed** bleiben. Ein **⌘Z** nimmt es zurück ([Details](EDITOR.de.md#einen-ganzen-effekt-zurücksetzen)).

## Grenzen und Wissenswertes

- Ein Hintergrundbild kann insgesamt bis zu **8192 Regentropfen** enthalten. Alle Regenebenen zählen mit, auch ausgeblendete und der Randbereich knapp außerhalb ihrer Flächen. Würde eine Änderung die Grenze überschreiten, lehnt Wupsy sie ab und bittet dich, Menge, Tropfengröße oder Anzahl der Regenebenen zu verringern.
- Sehr kleine Zeichenflächen können keinen sichtbaren Regen im unterstützten Mengenbereich zeigen. Eine Meldung weist darauf hin.
- Die Masken aller Regenebenen eines Hintergrundbilds belegen zusammen höchstens **32 MiB**. Das Löschen einer Regenebene oder ihrer Maske entlastet diese Grenze. Siehe [Ressourcengrenzen](EDITOR.de.md#ressourcengrenzen).
- Regen ist ein reiner Bildeffekt. Tropfen spritzen nicht, stoßen nicht zusammen und verbiegen das Bild nicht.

## Wenn etwas anders aussieht als erwartet

- **Ich sehe keinen Regen.** Prüfe, dass **Menge** und **Geschwindigkeit** über `0` liegen, dass die Ebene sichtbar ist und dass kein undurchsichtiges Bild in der Liste über der Regenebene liegt. Hast du eine Maske gemalt, prüfe, ob sie die erwartete Fläche abdeckt.
- **Der Regen wird abgeschnitten.** Ein Bild über der Regenebene verdeckt ihn. Schiebe die Regenebene in der Liste weiter nach oben.
- **Eine Änderung wurde abgelehnt.** Möglicherweise ist die Grenze von 8192 Tropfen erreicht. Verringere die **Menge** oder die Tropfengrößen oder lösche eine andere Regenebene.
- **Ich möchte, dass der Regen schräg fällt.** Stelle die **Neigung (°)** ein.

[Zur deutschen Editor-Anleitung](EDITOR.de.md) · [Technische Dokumentation zum Regen](../effects/RAIN.md)
