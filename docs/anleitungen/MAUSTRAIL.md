# Maustrail in Wupsy

[English](CURSOR-TRAIL.md)

Der Maustrail zeichnet ein leuchtendes Band hinter deinem Mauszeiger. Er folgt dem Zeiger über das Hintergrundbild, in der Live-Vorschau und bei der Wiedergabe, und blendet aus, wenn der Zeiger ruht oder das Fenster verlässt. Er ist eine eigene Ebene und funktioniert mit jedem Hintergrundbild.

## Maustrail hinzufügen

1. Öffne dein Hintergrundbild im Editor. Klicke neben **Ebenen / Effekte** auf **+** und wähle **Maustrail**. Dafür brauchst du keine Auswahl.
2. Die neue Ebene erscheint ganz oben in der Ebenenliste. Wähle sie aus, um ihre Einstellungen zu sehen.
3. **Bewege den Mauszeiger über die Live-Vorschau**, um den Trail zu sehen. Die Arbeitsfläche zeigt ihn nicht, weil der Trail vom Zeiger abhängt.

Ein neuer Trail verwendet zwei Farben, ein Cyan und ein Orange, die entlang seiner Länge ineinander übergehen.

## Den Trail formen

| Einstellung | Wirkung |
| --- | --- |
| **Farbe 1** und **Farbe 2** | Die beiden Farben des Bandes. Sie gehen ineinander über, während der Trail altert. Per Rechtsklick auf ein Farbfeld kannst du Farben und HEX-Werte kopieren und einfügen ([Details](EDITOR.de.md#farben-kopieren-und-einfügen)). |
| **Länge** | Wie lang der Trail werden kann. Mit **Länge begrenzen** begrenzt du sie, mit **Unbegrenzt** entscheidet allein die Lebenszeit. |
| **Lebenszeit** | Wie lange ein Teil des Trails sichtbar bleibt, bis zu 10 Sekunden. Eine Änderung skaliert auch die Ein- und Ausblendzeit. |
| **Dicke** | Wie dick das Band ist. |
| **Kurvenauslenkung** | Wie rund die Kurven sind. `0` hält gerade Linien zwischen den Punkten; höhere Werte runden die Kurven und können bei scharfen Wendungen überschwingen. Die Vorgabe ist `0,15`. Der kleine [Knopf zum Zurücksetzen](EDITOR.de.md#einzelne-einstellungen-zurücksetzen) kehrt dorthin zurück. Das Ausklingen bleibt unverändert. |

Stammt ein Trail aus einem älteren Projekt mit anderen Farben, zeigt der Inspektor **Als Zwei-Farben-Verlauf bearbeiten**. Bis du darauf klickst, bleiben die vorhandene Palette und der Farbmodus unverändert. Ein Klick verwendet die erste und die letzte Farbe der Palette und lässt sich rückgängig machen.

Wählt ein solcher älterer Trail für jedes Teilstück zufällig eine Farbe aus seiner Palette, zeigt der Inspektor außerdem den **Seed** mit Würfel. Er bestimmt die Abfolge der Farben ([Details](EDITOR.de.md#seed-und-würfel)). Beim Farbverlauf gibt es keinen Zufall und deshalb kein Seed-Feld.

## Zum Nachmachen: ein weicher, ruhiger Trail

Die folgenden Werte sind Vorschläge innerhalb der zulässigen Bereiche. Passe sie an dein Bild an.

1. Füge einen **Maustrail** hinzu und bewege den Zeiger langsam über die **Live-Vorschau**.
2. Stelle **Lebenszeit** auf etwa `0,8` und **Dicke** auf etwa `10`.
3. Wähle für **Farbe 1** und **Farbe 2** zwei verwandte Farben, zum Beispiel ein helles Blau und ein Weiß.
4. Erhöhe die **Kurvenauslenkung** leicht, wenn der Trail bei schnellen Bewegungen eckig wirkt.

## Auf Standardwerte zurücksetzen

**Auf Standardwerte zurücksetzen** am Ende des Inspektors setzt alle Einstellungen des Trails zurück. Bei Trails aus älteren Hintergrundbildern gilt das auch für mehrere Farben und eine unbegrenzte Länge. Ein **⌘Z** nimmt es zurück ([Details](EDITOR.de.md#einen-ganzen-effekt-zurücksetzen)).

## Grenzen und Wissenswertes

- Alle Maustrails eines Hintergrundbilds halten zusammen bis zu **4096 Partikel** gleichzeitig am Leben (Lebenszeit × Ausstoßrate). Würde eine Änderung die Grenze überschreiten, lehnt Wupsy sie ab und bittet dich, eine Lebenszeit zu verkürzen oder einen Trail zu löschen. Siehe [Ressourcengrenzen](EDITOR.de.md#ressourcengrenzen).
- Der Maustrail folgt dem lokalen Mauszeiger. Er erscheint nicht auf der Arbeitsfläche, und Mausbewegungen ändern dein Hintergrundbild nicht.
- Beim Einzelbildschritt einer pausierten Vorschau werden alle Spuren geleert. Sie bauen sich nach dem Fortsetzen aus neuen Mausbewegungen wieder auf.
- Eine geänderte Einstellung kann den Trail neu starten, er kann also kurz verschwinden.
- Der Maustrail hat weder Maske noch Bereich noch Mischmodi. Ebenen weiter oben in der Liste können ihn verdecken.

## Wenn etwas anders aussieht als erwartet

- **Ich sehe keinen Trail.** Bewege den Zeiger über die **Live-Vorschau**. Die Arbeitsfläche zeigt den Trail nie. Prüfe außerdem, dass die Ebene sichtbar ist und **Dicke** und **Lebenszeit** nicht zu klein sind.
- **Der Trail ist zu kurz.** Erhöhe die **Lebenszeit** oder die **Länge**.
- **Der Trail wirkt eckig.** Erhöhe die **Kurvenauslenkung** leicht.
- **Ich möchte nur eine Farbe.** Stelle beide Farben auf dieselbe Farbe.

[Zur deutschen Editor-Anleitung](EDITOR.de.md) · [Technische Dokumentation zum Maustrail](../effects/WSS-TRAIL.md)
