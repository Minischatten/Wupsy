# Sternenfeld in Wupsy

[English](STARFIELD.md)

Das Sternenfeld fügt deinem Hintergrundbild einen Nachthimmel aus Sternen hinzu. Die Sterne können funkeln und langsam driften, hin und wieder zieht eine Sternschnuppe vorbei, und eine optionale Milchstraße ergänzt ein schwaches Lichtband. Es ist eine eigene Ebene: Du brauchst kein Bild dafür, und es funktioniert mit jedem Hintergrundbild.

## Sternenfeld hinzufügen

1. Öffne dein Hintergrundbild im Editor. Klicke neben **Ebenen / Effekte** auf **+** und wähle **Sternenfeld**. Dafür brauchst du keine Auswahl.
2. Die neue Ebene bedeckt die ganze Szene mit einem Rechteck aus Sternen. Gib unter **Ebenenname** einen Namen ein und übernimm ihn mit der Eingabetaste oder **Umbenennen**.
3. Die Arbeitsfläche zeigt Sterne und Milchstraße als unbewegtes Bild: ohne Funkeln, Drift und Sternschnuppen. Jede Änderung am Aussehen siehst du dort sofort. Die Bewegung zeigt die **Live-Vorschau**.

## Den Himmel platzieren

Wähle die Ebene aus, um ihren Rahmen auf der Arbeitsfläche zu sehen. Ziehe den Rahmen, um das Sternenfeld zu verschieben, oder eine Ecke, um seine Größe zu ändern. Mit **Umschalt** änderst du Breite und Höhe unabhängig voneinander. Drehen ist nicht möglich. Du kannst auch **Bereich X**, **Bereich Y**, **Bereichsbreite** und **Bereichshöhe** im Inspektor eingeben. Die Anzahl der Sterne bleibt beim Ändern der Größe gleich, und die Größe der einzelnen Sterne hängt nicht von der Größe des Bereichs ab; ein kleinerer Bereich wirkt daher dichter.

Damit Sterne nicht in den Vordergrund ragen, lege die Sternenfeld-Ebene hinter die Bilder, die sie verdecken sollen, zum Beispiel eine Landschaft vor einem Himmel. Ebenen über dem Sternenfeld verdecken die Sterne.

## Die Sterne formen

| Einstellung | Wirkung |
| --- | --- |
| **Grundfarbe** | Öffnet die native Farbauswahl. Per Rechtsklick auf das Farbfeld kannst du Farben und HEX-Werte kopieren und einfügen ([Details](EDITOR.de.md#farben-kopieren-und-einfügen)). |
| **Sternanzahl** | Wie viele Sterne die Ebene enthält. |
| **Sterngröße** | Wie groß jeder Stern ist. |
| **Helligkeit** | Wie hell die Sterne sind. |
| **Farbvariation (0–1)** | Wie stark die Sterne leicht von der Grundfarbe abweichen. `0` macht alle Sterne gleichfarbig. |
| **Seed** | Wählt eine andere Anordnung der Sterne. Derselbe Seed ergibt immer denselben Himmel. Neue Ebenen bekommen einen zufälligen Seed, der Würfelknopf daneben setzt einen neuen ([Seed und Würfel](EDITOR.de.md#seed-und-würfel)). |
| **Horizontale Drift (Einheiten/s)** und **Vertikale Drift (Einheiten/s)** | Lassen den ganzen Himmel langsam driften. Positive horizontale Werte bewegen nach rechts, positive vertikale nach oben. Ein Stern, der den Bereich an einer Seite verlässt, erscheint an der gegenüberliegenden Seite wieder, der Himmel behält also seine Sterne. Sterne werden nur innerhalb des Bereichs gezeigt. |

### Funkeln

Schalte **Funkeln** ein, damit die Sterne flimmern. **Funkelintensität** bestimmt, wie stark, und **Funkelgeschwindigkeit (Hz)**, wie oft.

## Sternschnuppen hinzufügen

**Sternschnuppen** sind standardmäßig ausgeschaltet. Sind sie eingeschaltet, zieht von Zeit zu Zeit eine Sternschnuppe durch den Bereich.

- **Sternschnuppen pro 10 Minuten** stellt die mittlere Häufigkeit ein, von `0` bis `120`, auch Bruchteile. `1` bedeutet im Mittel eine in zehn Minuten, `10` eine pro Minute, `0` keine. Die Abstände zwischen den Ereignissen variieren.
- **Geschwindigkeit (Einheiten/s)**, **Schweiflänge** und **Helligkeit** formen jede Spur.
- **Richtung (°)** bestimmt, wohin sie fliegen. Klicke eine der acht Pfeiltasten für eine Himmelsrichtung oder gib einen genauen Winkel ein. `0°` ist rechts, `90°` oben, `180°` links und `270°` unten. Der mittlere Pfeil zeigt den tatsächlichen Winkel. **Richtungsvariation (±°)** lässt jede Spur nach beiden Seiten abweichen.

Sternschnuppen verwenden die Grundfarbe und bewegen sich unabhängig von der Sternendrift. Zwei Ebenen mit demselben Seed haben dieselben Sternschnuppen zu denselben Zeiten; wähle verschiedene Seeds für unabhängige Himmel.

## Eine Milchstraße hinzufügen

Die **Milchstraße** ist standardmäßig ausgeschaltet. Schalte sie ein, um hinter den Sternen ein schwaches Lichtband zu ergänzen.

- **Milchstraßenfarbe** und **Milchstraßen-Seed** bestimmen Farbe und Muster. Der Milchstraßen-Seed ist unabhängig vom Seed der Sterne und hat einen eigenen Würfel.
- **Position X (0–1)** und **Position Y (0–1)** platzieren das Band als Anteile des Bereichs. **Bandbreite (0,03–1)** ist ein Anteil der kürzeren Seite des Bereichs.
- **Bandwinkel (°)** dreht das Band gegen den Uhrzeigersinn: `0°` ist waagerecht, `90°` senkrecht.
- **Intensität**, **Strukturstärke** und **Staubbänder** wirken nur auf die Milchstraße.

Die Milchstraße lässt Sterne und Sternschnuppen unverändert. Sie folgt der Sternendrift, und ohne Drift oder andere Animation bleibt sie unbewegt.

## Zum Nachmachen: stille Nacht mit gelegentlicher Sternschnuppe

Die folgenden Werte sind Vorschläge innerhalb der zulässigen Bereiche. Passe sie an dein Bild an.

1. Füge ein **Sternenfeld** hinzu, ziehe den Rahmen über den Himmelsbereich deines Bilds und stelle die **Sternanzahl** auf etwa `800`.
2. Schalte **Funkeln** ein und stelle die **Funkelintensität** auf etwa `0,3`.
3. Schalte die **Milchstraße** ein, stelle den **Bandwinkel (°)** auf etwa `30` und die **Intensität** niedrig.
4. Schalte **Sternschnuppen** ein und stelle **Sternschnuppen pro 10 Minuten** auf `3`.

## Auf Standardwerte zurücksetzen

**Auf Standardwerte zurücksetzen** am Ende des Inspektors setzt Sterne, Funkeln, Sternschnuppen, Milchstraße und die Fläche zurück, auch ausgeschaltete Bereiche. Beide **Seeds** und der Ebenenname bleiben. Ein **⌘Z** nimmt es zurück ([Details](EDITOR.de.md#einen-ganzen-effekt-zurücksetzen)).

## Grenzen und Wissenswertes

- Ein Hintergrundbild kann bis zu **8 Sternenfeld-Ebenen** und zusammen **65.536 Sterne** enthalten, ausgeblendete Ebenen eingeschlossen. Würde eine Änderung die Grenze überschreiten, lehnt Wupsy sie ab und bittet dich, die Sternanzahl zu verringern oder eine Ebene zu löschen. Siehe [Ressourcengrenzen](EDITOR.de.md#ressourcengrenzen).
- Ein eingegebener, noch nicht bestätigter Name wird beim Löschen oder Duplizieren per Maus nicht übernommen. Bestätige den Namen vorher mit der Eingabetaste.
- Gelegentlich übergibt das macOS-Farbpanel eine neu gewählte Farbe nicht an den Editor. Wähle die Farbe dann erneut.
- Ohne Funkeln, Drift oder Sternschnuppen ist die Ebene statisch.

## Wenn etwas anders aussieht als erwartet

- **Ich sehe keine Sterne.** Sie erscheinen nur in der Live-Vorschau und auf dem Desktop. Prüfe **Sternanzahl** und **Helligkeit**, die Sichtbarkeit der Ebene und ob ein Bild über der Ebene sie verdeckt.
- **Die Sterne wirken zu dünn oder zu dicht.** Ändere die **Sternanzahl** oder die Größe des Bereichs.
- **Es gibt keine Sternschnuppen.** Prüfe, dass **Sternschnuppen** eingeschaltet und die Häufigkeit über `0` ist. Bei niedriger Häufigkeit erscheinen sie selten.
- **Ich kann kein weiteres Sternenfeld hinzufügen.** Die Grenze liegt bei 8 Ebenen oder zusammen 65.536 Sternen.

[Zur deutschen Editor-Anleitung](EDITOR.de.md) · [Technische Dokumentation zum Sternenfeld](../effects/STARFIELD.md)
