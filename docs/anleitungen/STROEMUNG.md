# Strömung in Wupsy

[English](FLOW.md)

Strömung bewegt ein Bild entlang von Richtungen, die du malst. Wasser kann einen Hang hinabfließen, Rauch aufsteigen oder eine Fahne wehen: Wo du malst, fließt das Bild in diese Richtung, und überall sonst bleibt es ruhig. Strömung wirkt auf eine Bildebene. Es ist keine physikalische Simulation: Der Effekt wiederholt eine kurze Bewegung und blendet sie weich über, deshalb können feine Details beim Wandern weicher oder doppelt aussehen.

## Strömung hinzufügen und die erste Richtung malen

1. Öffne dein Hintergrundbild im Editor und wähle die **Bildebene** aus, die sich bewegen soll.
2. Klicke neben **Ebenen / Effekte** auf **+** und wähle **Strömung**. Der Effekt erscheint eingerückt unter der Bildebene.
3. Ein neuer Strömungseffekt hat noch keine Bewegung. Wähle den Strömungseffekt in der Liste aus. Der Pinsel ist auf der Arbeitsfläche sofort aktiv, und über der Arbeitsfläche erscheint eine **Pinsel**-Zeile mit **Größe** (in Pixeln) und **Bewegungsstärke** (0 bis 100 %). Die Arbeitsfläche zeigt dein Bild mit den gemalten Richtungen darüber.
4. Ziehe über das Bild in die Richtung, in die sich das Bild bewegen soll. Die Richtung des Strichs ist die Bewegungsrichtung. Stelle die **Größe** des Pinsels ein und senke die **Bewegungsstärke**, um die gemalte Bewegung schwächer zu machen.
5. Schau in die **Live-Vorschau**. Wähle eine andere Ebene aus, wenn du fertig bist.

Halte die **Leertaste** gedrückt, um die Ansicht beim Malen zu verschieben. Jeder Strich ist ein Rückgängig-Schritt.

## Fehler korrigieren

- Halte die **Wahltaste** gedrückt, wenn du einen Strich beginnst (die Pinsel-Zeile zeigt **⌥ Löschen**), um die gemalte Fläche samt ihrer Bewegung unter dem Pinsel zu löschen.
- **Rückgängig** und **Wiederholen** arbeiten Strich für Strich.

## Geschwindigkeit, Stärke und ruhige Ränder einstellen

Diese Regler gelten für den ganzen Strömungseffekt:

| Einstellung | Wirkung |
| --- | --- |
| **Geschwindigkeit** | Wie schnell sich das Bild entlang der gemalten Richtungen bewegt. Bei `0` bewegt sich nichts. |
| **Stärke** | Wie weit das Bild wandert, bevor es von vorn beginnt. Bei `0` bewegt sich nichts. |
| **Randberuhigung (px)** | Hält das Bild nahe seinen Rändern ruhig, damit es an den Seiten nicht reißt. `0` schaltet sie aus. |

Die Regler decken alltägliche Werte ab; größere Werte kannst du in die Zahlenfelder tippen. Auch die gemalten Richtungen zählen mit: Eine niedrigere **Bewegungsstärke** beim Malen bewegt das Bild dort weniger. Senke zuerst Geschwindigkeit und Stärke, wenn die Bewegung unruhig wirkt.

## Strömung mit anderen Effekten kombinieren

Strömung kann mit **Wellen** und **Wolken** im selben Stapel einer Bildebene liegen. Jeder Effekt arbeitet mit dem Ergebnis des darüberstehenden in der Verarbeitungsreihenfolge; probiere beide Reihenfolgen und vergleiche. Dafür brauchst du keine eigene Ebene für Strömung.

## Zum Nachmachen: treibendes Wasser in einem Teich

Die folgenden Werte sind Vorschläge innerhalb der zulässigen Bereiche. Passe sie an dein Bild an.

1. Wähle das Teichbild aus und füge **Strömung** hinzu.
2. Wähle den Strömungseffekt aus. Ziehe ein paar lange, sanfte Striche über das Wasser in die Richtung, in die es treiben soll. Male nur im Wasser und halte den Pinsel vom Ufer fern.
3. Probiere **Geschwindigkeit** um `30` und **Stärke** um `10` und prüfe die **Live-Vorschau**.
4. Erhöhe **Randberuhigung (px)**, wenn sich die äußeren Bildränder bewegen. Sie schützt nur die Ränder des Bildes. Ein Ufer innerhalb des Bildes bleibt ruhig, weil du es nicht bemalt hast. Bewegt sich das Ufer trotzdem, radiere die Striche in seiner Nähe mit der **Wahltaste**.

## Auf Standardwerte zurücksetzen

**Auf Standardwerte zurücksetzen** am Ende des Inspektors setzt Geschwindigkeit, Stärke und Randberuhigung zurück. Die gemalten Richtungen bleiben. Ein **⌘Z** nimmt es zurück ([Details](EDITOR.de.md#einen-ganzen-effekt-zurücksetzen)).

## Grenzen und Wissenswertes

- Die gemalten Richtungen werden mit deinem Hintergrundbild gesichert und gehören einer duplizierten Ebene gemeinsam, bis du sie änderst.
- Alle Strömungseffekte eines Hintergrundbilds teilen sich ein Ressourcenbudget von **128 MiB** für Richtungsfelder und Regionen; auch die Daten, die Rückgängig und Wiederholen halten, zählen mit. Das Löschen eines Strömungseffekts gibt diese Daten nicht sofort frei. Weist eine Meldung auf das erreichte Budget hin, **sichere das Hintergrundbild, warte, bis das Sichern erfolgreich abgeschlossen ist, schließe dann den Editor und öffne es erneut**. Schließe erst nach erfolgreichem Sichern, sonst gehen ungesicherte Änderungen verloren. Siehe [Ressourcengrenzen](EDITOR.de.md#ressourcengrenzen).
- Eine Bildebene kann bis zu 32 Effekte tragen, ein Hintergrundbild insgesamt bis zu 256 Effektdurchläufe. Ausgeblendete Ebenen zählen mit.
- Beim Ersetzen des Bilds einer Ebene werden die gemalten Richtungen nicht neu abgetastet. Prüfe das Ergebnis, wenn das neue Bild eine andere Größe hat.
- Wird ein Strich abgelehnt, bleiben die bisherigen Richtungen unverändert. Die Meldung sagt, ob der Strich zu lang war, eine Grenze erreicht wurde oder eine temporäre Datei nicht geschrieben werden konnte.

## Wenn etwas anders aussieht als erwartet

- **Nichts bewegt sich.** Prüfe, dass **Geschwindigkeit** und **Stärke** über `0` liegen, dass du bei ausgewähltem Strömungseffekt auf das Bild gemalt hast und dass die Bildebene sichtbar ist. Bewegung siehst du nur in der Live-Vorschau und auf dem Desktop.
- **Das Bild wirkt verschmiert.** Strömung blendet wiederholte Bewegung über. Senke **Stärke** oder male kürzere, ruhigere Striche.
- **Die Ränder bewegen sich.** Erhöhe **Randberuhigung (px)**.
- **Ich kann keine Strömung hinzufügen.** Der Eintrag im **+**-Menü ist ausgegraut, wenn keine Bildebene ausgewählt ist, die Ebene schon 32 Effekte hat oder das Hintergrundbild alle 256 Effektdurchläufe belegt. Eine Beschriftung unter der Ebenenliste nennt die Ursache.
- **Ein Strich wird abgelehnt.** Nennt die Meldung ein Budget, sichere zuerst, warte auf ein erfolgreiches Sichern, schließe dann den Editor und öffne ihn erneut.

[Zur deutschen Editor-Anleitung](EDITOR.de.md) · [Technische Dokumentation zur Strömung](../effects/FLOW.md)
