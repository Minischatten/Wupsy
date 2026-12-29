# Gewitter in Wupsy

[English](STORM.md)

Gewitter fügt deinem Hintergrundbild Blitze hinzu. Ein verzweigter Blitz zuckt in regelmäßigen Abständen, und auf Wunsch leuchtet das ganze Hintergrundbild kurz auf, als hätte der Himmel geblitzt. Es ist eine eigene Ebene: Du brauchst kein Bild dafür, und es funktioniert mit jedem Hintergrundbild.

## Gewitter hinzufügen

1. Öffne dein Hintergrundbild im Editor. Klicke neben **Ebenen / Effekte** auf **+** und wähle **Gewitter**. Dafür brauchst du keine Auswahl.
2. Die neue Ebene erscheint ganz oben in der Ebenenliste, und ein Rahmen zeigt, wo der Blitz einschlägt. Blitze erscheinen nur in der **Live-Vorschau** und auf dem Desktop. Die Arbeitsfläche zeigt den Rahmen, nicht die Blitze.
3. Gib unter **Ebenenname** einen Namen ein und übernimm ihn mit der Eingabetaste oder **Umbenennen**.

## Den Blitz platzieren

Wähle die Gewitterebene aus, um ihren Rahmen auf der Arbeitsfläche zu sehen:

- Ziehe den Rahmen, um den Blitz zu verschieben.
- Ziehe eine Ecke, um Länge und Ausbreitung zu skalieren. Mit **Umschalt** skalierst du jede Richtung für sich.
- Ziehe den runden Griff, um den Rahmen zu drehen.

Zweige und Glow können über den Rahmen hinausreichen. Für genaue Platzierung nutze **Position X**, **Position Y** und **Richtung (°)** im Inspektor. `0°` zeigt senkrecht nach unten, `90°` nach rechts.

## Den Blitz formen

| Einstellung | Wirkung |
| --- | --- |
| **Sichtbarer Blitz** | Schaltet den Blitz ein oder aus. |
| **Blitzfarbe** | Öffnet die native macOS-Farbauswahl. Per Rechtsklick auf das Farbfeld kannst du Farben und HEX-Werte kopieren und einfügen ([Details](EDITOR.de.md#farben-kopieren-und-einfügen)). |
| **Länge** | Wie lang der Hauptblitz ist. |
| **Ausbreitung** | Wie weit sich die Zweige seitlich auffächern. |
| **Blitzdicke** | Die Dicke des hellen Kerns. |
| **Glow-Breite** | Wie weit der Schein um den Blitz reicht. |
| **Helligkeit** | Wie hell der Blitz ist. |
| **Verzweigungstiefe (0–3)** | Wie viele Verzweigungsstufen der Blitz hat. `0` zeichnet nur die Hauptlinie. |
| **Seed** | Wählt eine von vielen Blitzformen. Derselbe Seed zeichnet immer denselben Blitz. Neue Ebenen bekommen einen zufälligen Seed, der Würfelknopf daneben setzt einen neuen ([Seed und Würfel](EDITOR.de.md#seed-und-würfel)). |

## Den Rhythmus einstellen

| Einstellung | Wirkung |
| --- | --- |
| **Ereignisabstand (s)** | Die Zeit zwischen zwei Blitzereignissen. |
| **Impulsdauer (s)** | Wie lange jeder Blitzimpuls dauert. |
| **Aufflackern (1–3)** | Aus wie vielen Impulsen ein Ereignis besteht. |
| **Impulspause (s)** | Die Pause zwischen den Impulsen eines Ereignisses. |

Jeder Impuls wird mindestens 0,05 Sekunden gezeigt, und ein ganzes Ereignis muss in 75 % des Ereignisabstands passen. Passen deine Einstellungen nicht, verkürze Impulse oder Pausen oder erhöhe den Abstand. Der erste Blitz jedes Abstands kommt etwas nach dessen Beginn.

## Das ganze Hintergrundbild aufleuchten lassen

Die **Gewitterbeleuchtung** ist ein eigener Schalter. Bei neuen Ebenen ist sie ausgeschaltet. Schalte sie ein, um mit jedem Blitz das gesamte Hintergrundbild aufzuhellen, auch Ebenen vor der Gewitterebene. Sie folgt demselben Ereignisablauf wie der Blitz, auch wenn **Sichtbarer Blitz** ausgeschaltet ist, du kannst also Lichtblitze ohne sichtbaren Blitz haben.

| Einstellung | Wirkung |
| --- | --- |
| **Lichtfarbe** | Die Farbe des Lichts. Per Rechtsklick kannst du Farben und HEX-Werte kopieren und einfügen. |
| **Lichtintensität (EV)** | Wie stark das Hintergrundbild aufleuchtet. |
| **Schattenanhebung** | Wie stark dunkle Bereiche aufgehellt werden. |

## Zum Nachmachen: ein fernes Gewitter

Die folgenden Werte sind Vorschläge innerhalb der zulässigen Bereiche. Passe sie an dein Bild an.

1. Füge **Gewitter** hinzu. Ziehe den Rahmen in den Himmelsbereich und skaliere ihn, bis der Blitz zum Horizont hinabreicht.
2. Stelle **Ereignisabstand (s)** auf `6`, **Aufflackern (1–3)** auf `2` und **Impulsdauer (s)** auf `0,12`.
3. Schalte die **Gewitterbeleuchtung** ein, behalte eine helle, bläuliche **Lichtfarbe** und erhöhe die **Lichtintensität (EV)** langsam, bis der Blitz natürlich wirkt.
4. Füge **Regen** und **Wolken** für die Stimmung hinzu.

## Hinweis zu Lichtblitzen

Wiederholte Blitze und eine starke Beleuchtung des ganzen Hintergrundbilds können unangenehm sein, besonders für Menschen, die empfindlich auf Lichtblitze reagieren. Wähle einen langen **Ereignisabstand (s)**, eine niedrige **Lichtintensität (EV)** und wenige Blitze unter **Aufflackern (1–3)**, oder schalte die **Gewitterbeleuchtung** aus. Wupsy prüft den Effekt nicht auf Lichtempfindlichkeit.

## Auf Standardwerte zurücksetzen

**Auf Standardwerte zurücksetzen** am Ende des Inspektors setzt Blitz, Rhythmus und Gewitterbeleuchtung samt Position zurück, auch wenn sie ausgeschaltet sind. Der **Seed** und der Ebenenname bleiben. Ein **⌘Z** nimmt es zurück ([Details](EDITOR.de.md#einen-ganzen-effekt-zurücksetzen)).

## Grenzen und Wissenswertes

- Ein Hintergrundbild kann bis zu **8 Gewitterebenen** haben, ausgeblendete eingeschlossen.
- Die Blitze sind festgelegt: Gleiche Einstellungen und gleicher Seed ergeben dieselben Blitze zu denselben Zeiten. Bei pausierter Wiedergabe bleibt der aktuelle Moment stehen.
- Die Blitze sind auf die Helligkeit des Bildschirms begrenzt und kein HDR.
- Ebenen vor der Gewitterebene verdecken den Blitz. Die Beleuchtung hellt das ganze Hintergrundbild einschließlich dieser Ebenen auf.
- Sind mehrere Bildschirme angeschlossen, läuft jeder mit seiner eigenen Uhr, die Blitze können sich also zwischen ihnen unterscheiden.

## Wenn etwas anders aussieht als erwartet

- **Ich sehe keinen Blitz.** Er erscheint nur in der Live-Vorschau und auf dem Desktop. Prüfe, dass **Sichtbarer Blitz** eingeschaltet und die Ebene sichtbar ist und dass keine undurchsichtige Ebene den Rahmen verdeckt.
- **Die Blitze sind zu selten oder zu häufig.** Ändere den **Ereignisabstand (s)**.
- **Meine Einstellungen werden abgelehnt.** Prüfe, dass das ganze Ereignis in 75 % des Abstands passt.
- **Ich kann keine weitere Gewitterebene hinzufügen.** Die Grenze liegt bei 8 Ebenen. Lösche zuerst eine.

[Zur deutschen Editor-Anleitung](EDITOR.de.md) · [Technische Dokumentation zum Gewitter](../effects/STORM.md)
