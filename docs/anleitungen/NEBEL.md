# Nebel in Wupsy

[English](FOG.md)

Nebel ist eine Ebene aus ziehendem Dunst. Lege sie zwischen zwei Bildebenen, dann verschleiert sie den Hintergrund, während der Vordergrund scharf bleibt: Morgendunst über einem Tal, tiefe Wolken um einen Berg oder Rauch am Waldrand. Du malst, wo der Nebel erscheint.

## Nebel hinzufügen und einmalen

1. Öffne dein Hintergrundbild im Editor. Klicke neben **Ebenen / Effekte** auf **+** und wähle **Nebel**. Dafür brauchst du keine Auswahl.
2. Nebel beginnt mit einer schwarzen Maske, die Szene sieht also zunächst unverändert aus. Der aktive **Pinsel** und ein Rahmen um die ganze Szene sind schon da.
3. Male, um Nebel sichtbar zu machen. Halte beim Malen die **Wahltaste** gedrückt, um Deckung wieder zu radieren, und die **Leertaste**, um die Ansicht zu verschieben. Radieren entfernt die Bemalung vollständig, auch bei niedriger Deckkraft.
4. Eine blaue Überlagerung zeigt, wo der Nebel erscheinen wird. Sie folgt der eingestellten **Höhe** und **Weichheit**. Maske und Rahmen behalten ihre Position in der Szene.

Nebel ohne Maske zeigt beim Auswählen eine Überlagerung mit voller Deckung, ohne eine Maske anzulegen. Der erste Strich beginnt bei voller Deckung, und nur ein Strich, der die Deckung ändert, erzeugt eine Maske. Nach **Maske entfernen** ist diese Ansicht wieder da.

Das Menü **Maske** bietet Importieren, Füllen, Leeren und Entfernen der Maske. **Auf Standardwerte zurücksetzen** setzt alle Nebelparameter zurück und erhält die Maske. Eine einzelne Einstellung hat einen eigenen kleinen [Knopf zum Zurücksetzen](EDITOR.de.md#einzelne-einstellungen-zurücksetzen).

## Die Lage in der Ebenenreihenfolge wählen

Die Ebenenreihenfolge bestimmt, welche Teile deiner Szene der Nebel verdeckt. Nebel über einem Bild verschleiert es; ein Bild über dem Nebel bleibt klar. Soll nur der Hintergrund verschleiert werden, verschiebe die Nebelebene zwischen Hintergrund und Vordergrund.

## Den Nebel formen

| Einstellung | Wirkung |
| --- | --- |
| **Dichte** | Wie undurchsichtig der Nebel ist, auch bei dunklen Farben. |
| **Weichheit** | Wie weich und gleichmäßig der Nebel ist. Höhere Werte glätten die Struktur und dehnen das Ausblenden oben. |
| **Strukturgröße** | Die Größe der Muster im Nebel. |
| **Höhe (Anteil der Szenenhöhe)** | Wie hoch der Nebel vom unteren Rand aufsteigt, als Anteil der Szenenhöhe. Werte über `1` lassen das Ausblenden über die Szene hinausreichen. |
| **Nebelfarbe** | Öffnet die native macOS-Farbauswahl. Per Rechtsklick auf das Farbfeld kannst du Farben und HEX-Werte kopieren und einfügen ([Details](EDITOR.de.md#farben-kopieren-und-einfügen)). |

### Drift

Der Nebel zieht langsam. Wähle eine Richtung mit den acht **Driftrichtung**-Tasten, stelle die **Geschwindigkeit** mit Regler oder Zahlenfeld ein oder gib **Horizontale Drift** und **Vertikale Drift** direkt ein. Positive horizontale Werte bewegen nach rechts, positive vertikale nach unten. Bei Geschwindigkeit `0` ruht der Nebel. Ein Pfeil aus der Ruhe startet mit einem sanften Tempo, und eine Erhöhung der Geschwindigkeit von null ohne bekannte Richtung beginnt nach rechts.

Beim Ziehen des Reglers folgt die Anzeige sofort, und die Live-Vorschau kann Zwischenpositionen überspringen. Beim Loslassen wird die endgültige Drift als ein Rückgängig-Schritt übernommen.

## Zum Nachmachen: Talnebel hinter den Bäumen

Die folgenden Werte sind Vorschläge innerhalb der zulässigen Bereiche. Passe sie an dein Bild an.

1. Lege das Hintergrundbild ganz unten in die Ebenenliste und die Bäume darüber. Füge **Nebel** hinzu und ziehe ihn dazwischen.
2. Male mit einem großen, weichen Pinsel entlang des Talbodens.
3. Stelle **Höhe (Anteil der Szenenhöhe)** auf etwa `0,4` und **Dichte** auf etwa `0,4`.
4. Stelle eine langsame Drift ein, zum Beispiel `4` nach rechts, und wähle eine helle, leicht bläuliche **Nebelfarbe**.

## Grenzen und Wissenswertes

- Nebelmasken sind so groß wie die Zeichenfläche. Die Nebelmasken eines Hintergrundbilds belegen zusammen höchstens **32 MiB**; das Löschen einer Nebelebene oder ihrer Maske entlastet diese Grenze. Siehe [Ressourcengrenzen](EDITOR.de.md#ressourcengrenzen).
- Zwei Arten von Grenzen können eine neue Nebelebene ablehnen. Die Grenze von **32 MiB** für Nebelmasken ist eine Grenze für den Inhalt: Das Löschen einer Nebelebene oder ihrer Maske entlastet sie sofort. Die Sitzungsbudgets für temporäre Dateien und Richtungsdaten zählen, was Rückgängig und Wiederholen noch halten; Löschen entlastet sie nicht. Sichere dafür das Hintergrundbild, warte, bis das Sichern erfolgreich abgeschlossen ist, schließe dann den Editor und öffne es erneut.
- Die Meldung zu einer abgelehnten Nebelebene verschwindet nicht von selbst. Sie bleibt bis zur nächsten erfolgreichen Ergänzung stehen, auch wenn die Ursache entfallen ist.
- Nebel bewegt sich nur in der Live-Vorschau und auf dem Desktop. Die Arbeitsfläche zeigt die Anordnung und die Maskentönung.
- Eine ausgeblendete Nebelebene, die Dichte `0`, eine ganz schwarze Maske oder Drift `0` in beiden Richtungen braucht keine Animation.

## Wenn etwas anders aussieht als erwartet

- **Ich sehe keinen Nebel.** Die neue Maske ist schwarz. Male mit dem Pinsel oder prüfe **Dichte** und die Sichtbarkeit der Ebene.
- **Nebel bedeckt Dinge, die klar bleiben sollen.** Schiebe die Nebelebene in der Ebenenliste weiter nach unten, unter den Vordergrund.
- **Der Nebel bewegt sich nicht.** Prüfe **Geschwindigkeit** und die Driftwerte. Die Live-Vorschau zeigt die Bewegung.
- **Der Nebel endet zu tief.** Erhöhe **Höhe (Anteil der Szenenhöhe)**.

[Zur deutschen Editor-Anleitung](EDITOR.de.md) · [Technische Dokumentation zum Nebel](../effects/FOG.md)
