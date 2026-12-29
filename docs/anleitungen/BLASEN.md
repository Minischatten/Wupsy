# Blasen in Wupsy

[English](BUBBLES.md)

Blasen ist eine Ebene mit Luftblasen, die im Wasser aufsteigen, oder Seifenblasen, die durch einen Raum treiben. Die Blasen bewegen sich, schillern und zerplatzen von selbst. Jede Blase wird aus den Einstellungen, dem **Seed** und der Szenenzeit berechnet; für denselben Zeitpunkt entsteht dasselbe Bild, und nichts wird gespeichert.

## Blasen hinzufügen

1. Öffne dein Hintergrundbild im Editor. Klicke neben **Ebenen / Effekte** auf **+**, wähle **Blasen**. Es ist keine Auswahl nötig. Eine neue Ebene beginnt als **Dekorative Blasen**.
2. Die Ebene erscheint ganz oben und zeigt in der Live-Vorschau sofort Blasen. Verschiebe sie in der Ebenenreihenfolge, um Blasen hinter oder vor andere Ebenen zu legen.
3. Wähle oben im Inspektor jederzeit die **Art**: **Dekorative Blasen**, **Luftblasen** oder **Seifenblasen**. Eine Art ändert nur das Aussehen: Aussehen, Schillern und Brechungsstärke. Quelle, Bewegung, Lebensdauer, Zerplatzen, Größe, Anzahl und **Seed** bleiben unverändert. Einzelne Werte kannst du danach unter **Aussehen und Material** ändern; die Art wird mit dem Wallpaper gespeichert und bleibt so, wie du sie gewählt hast.
4. Stelle direkt unter der Art die **Blasenanzahl** ein, im Zahlenfeld oder mit dem Regler (1 bis 512, für alle Blasenebenen des Wallpapers zusammen). Meist siehst du weniger Blasen als diese Zahl, oft weniger als die Hälfte: Jede Blase hat eine Lebensdauer mit einer Pause danach und kann das Bild verlassen. Eine kleinere **Lebensdauerstreuung** oder eine geringere Geschwindigkeit zeigt mehr davon.

Seifenblasen verwenden das Schillern **Interferenz (F2)**. Luftblasen haben einen dezenten dunklen Rand, den du auf `0` stellen oder verstärken kannst.

## Der Inspektor

Oben stehen die häufig genutzten Einstellungen: **Art**, **Blasenanzahl**, **Deckkraft**, **Seed** und **Ohne Blasen beginnen**. Der Rest liegt in Gruppen, die du bei Bedarf öffnest:

| Gruppe | Inhalt |
| --- | --- |
| **Entstehung und Quelle** | Ganze Szene, Bereich, Linie, Punkt oder Maske; Lage und Größe der Quelle. Es erscheinen nur die Felder der gewählten Quelle. |
| **Bewegung** | Richtung, Geschwindigkeit, Auftrieb, Schwanken, Richtungswechsel, Wachstum und ihre Streuung. |
| **Größe, Tiefe und Verformung** | Kleinster und größter Radius, Größenverteilung, Tiefenwirkung, Formschwingung, Abflachung durch Tempo. Der kleinste Radius darf nicht über dem größten liegen. Gibst du einen Wert ein, der das verletzt, fragt Wupsy, ob der andere Radius auf denselben Wert gesetzt werden soll; alle Blasen sind dann gleich groß. **Beide Änderungen übernehmen** setzt beide als einen Schritt für **Widerrufen**, **Abbrechen** ändert nichts. |
| **Aussehen und Material** | Körperdeckkraft, Rand, Leuchten, Tönung, Räumlichkeit, Glanzlichter, dunkler Rand. |
| **Schillern (Dünnschicht)** | Aus, Farbverlauf (F1) oder Interferenz (F2) mit Stärke, Schichtdicke, Geschwindigkeit und Dickenverlauf. Bei „Aus“ ausgeblendet. |
| **Lichtbrechung** | Aus, **Hintergrundbild** oder **Darunterliegende Szene** mit Stärke und Linsenwirkung. |
| **Lebensdauer und Zerplatzen** | Lebensdauer, Gleichmäßigkeit der Abstände, Ende einer Blase und die Zerplatzeinstellungen des gewählten Endes. |

Eine Einstellung, die für deine Wahl keine Rolle spielt, wird nicht angezeigt, zum Beispiel die Bereichsfelder bei der Quelle „Ganze Szene“ oder die Tröpfchenzahl, solange keine Blase mit Tröpfchen aufreißt. Ausgeblendete Werte bleiben erhalten und kehren zurück, wenn du die Funktion wieder wählst.

## Farbe und Zerplatzen

Wähle unter **Aussehen und Material** die **Tönung** und erhöhe die **Tönungsstärke**, um die Farbe deutlicher zu sehen. Für wechselnde Farben auf der Haut öffne **Schillern (Dünnschicht)**.

Unter **Lebensdauer und Zerplatzen** wählst du bei **Ende der Blase** zwischen **Aus dem Bild treiben**, **Ausblenden** und vier Arten des Zerplatzens. **Aufweiten** vergrößert die Blase, **Ring** lässt einen Ring zurück und **Aufreißen** öffnet die Hülle. Nur **Aufreißen mit Tröpfchen** bietet **Tröpfchen je Blase** (2–12).

**Zerplatzdauer (s)** bestimmt, wie lange der Vorgang sichtbar bleibt (0,05–1,5 s). Senke **Anteil zerplatzender Blasen**, damit die übrigen sanft verschwinden. Dann erscheint wie bei **Ausblenden** der **Ausblendanteil der Lebensdauer**. Je größer er ist, desto früher beginnt die Blase zu verblassen.

## Blasen auf der Arbeitsfläche

Die große Arbeitsfläche zeigt die Blasen als unbewegtes Bild: Du siehst, wo sie entstehen und wie sie aussehen. Jede Änderung an Art, Aussehen, Anzahl, Größe, Quelle oder **Seed** wird sofort sichtbar; Bildebenen darüber verdecken die Blasen wie im Hintergrundbild.

- Jede Blase steht an ihrem Entstehungsort, auch bei **Ohne Blasen beginnen**. Bewegung und Zerplatzen siehst du in der Live-Vorschau.
- In der laufenden Animation sind meist weniger Blasen gleichzeitig zu sehen.
- Bei der Quelle **Punkt** zeigt die Arbeitsfläche eine kleine Wolke aus einem Teil der Blasen.
- Bei der Quelle **Maske** erscheinen die Blasen erst, wenn etwas bemalt ist, und ordnen sich nach jedem Pinselstrich neu an.

## Entstehungsbereich im Bild einstellen

Wähle unter **Entstehung und Quelle** die Quelle **Bereich**. Im Bild erscheint ein gestrichelter Rahmen um den Bereich:

- Im Rahmen ziehen verschiebt den Bereich.
- Die Anfasser an Ecken und Kanten ändern seine Größe.
- Die Zahlen im Inspektor ändern sich mit, und umgekehrt folgt der Rahmen deinen Zahlen.
- Jedes Ziehen ist ein Rückgängig-Schritt.

Der Rahmen zeigt nur, wo Blasen entstehen. Danach bewegen sie sich auch aus ihm hinaus. Im Hintergrundbild selbst ist er nicht zu sehen. Hast du ihn mit **Esc** geschlossen, klicke die Ebene in der Ebenenliste an.

## Linie und Punkt im Bild einstellen

Bei der Quelle **Linie** erscheint im Bild eine blaue Linie mit zwei Endpunkten:

- Ziehe einen Endpunkt, um Länge und Richtung zu ändern. Der andere Endpunkt bleibt stehen.
- Ziehe die Linie selbst, um sie als Ganzes zu verschieben.

Bei der Quelle **Punkt** erscheint ein blaues Kreuz mit Punkt, das du mit der Maus verschiebst.

Wie beim Bereich ändern sich die Zahlen im Inspektor mit, jedes Ziehen ist ein Rückgängig-Schritt, und **Esc** bricht ein laufendes Ziehen ab.

## Ohne Blasen beginnen

Mit **Ohne Blasen beginnen** ist das Bild beim Start leer, und die Blasen entstehen nach und nach. Schaltest du die Option beim Bearbeiten ein, startet die Ebene in der Live-Vorschau sofort neu und leer; alles andere läuft weiter. Bis die ersten Blasen erscheinen, können je nach Anzahl und Lebensdauer einige Sekunden vergehen. Ohne die Option sind von Anfang an Blasen unterwegs.

## Eigene Entstehungsflächen malen

Wähle unter **Entstehung und Quelle** die Quelle **Maske** und male im Bild, wo Blasen entstehen sollen. Der Pinsel ist sofort aktiv; **Größe** und **Deckkraft** des Pinsels stellst du über der Arbeitsfläche ein, mit gedrückter Wahltaste radierst du. Radieren entfernt die Bemalung vollständig, auch bei niedriger Deckkraft. Im Menü **Maske** kannst du die Maske anlegen, ein Bild als Maske importieren, sie leeren, füllen oder löschen. Jeder Pinselstrich ist ein Rückgängig-Schritt.

- Kräftiger bemalte Stellen bringen mehr Blasen hervor als schwach bemalte. Die Gesamtzahl bleibt deine **Blasenanzahl**.
- Die Maske bestimmt nur den Startpunkt. Danach bewegen sich die Blasen frei, auch aus der bemalten Fläche hinaus.
- Ohne Bemalung entstehen keine Blasen.
- Nach jedem Pinselstrich verteilen sich alle Blasen einmal neu.
- Wählst du eine andere Quelle, bleibt die Maske erhalten.

## Seed und Würfel

Eine neue Blasenebene bekommt einen zufälligen Seed. Das Feld **Seed** nimmt jede ganze Zahl von `0` bis `4294967295`. Der Würfelknopf daneben würfelt einen neuen Seed und ändert nichts anderes; die Live-Vorschau aktualisiert sich sofort, und Rückgängig stellt den vorigen Seed wieder her. Blasen, die sich nur im Seed unterscheiden, sehen anders aus, verhalten sich aber gleich.

## Lichtbrechung

- **Hintergrundbild** verzerrt das Bild einer Bildebene hinter den Blasen. Wähle die Bildebene in der Liste. Die Szene braucht dafür eine Bildebene. Löschst du diese Bildebene, brechen die Blasen kein Licht mehr; Rückgängig bringt beides zurück. Ersetzt du das Bild dieser Ebene, bleibt die Wahl erhalten.
  Dreht sich das Quellbild, folgt die Linse seiner dargestellten Lage. Beim Durchgang durch die Kantenstellung blendet die Brechung aus und wieder ein.
- **Darunterliegende Szene** verzerrt alles, was unter der Blasenebene gezeichnet wird, auch andere Effekte. Das braucht zusätzlichen Grafikspeicher und Rechenzeit; nutze es dort, wo du den Effekt willst.

## Auf Standardwerte zurücksetzen

**Auf Standardwerte zurücksetzen** am Ende des Inspektors setzt alle Einstellungen der Blasenebene zurück. Die Zahlen, der Farbfilm und die Lichtbrechung kehren zu den Werten der gewählten **Art** zurück; die Art selbst bleibt. Der **Seed**, gemalte Entstehungsflächen und die Bildebene für die Lichtbrechung bleiben gespeichert, auch wenn die Grundeinstellung sie nicht zeigt. Ein **⌘Z** nimmt es zurück ([Details](EDITOR.de.md#einen-ganzen-effekt-zurücksetzen)).

## Grenzen und Gutes zu wissen

- Ein Hintergrundbild enthält bis zu **8** Blasenebenen und zusammen **512** Blasenplätze. Eine Meldung nennt die Grenze, wenn eine Änderung sie überschreiten würde.
- Blasen, die das Bild verlassen oder zerplatzen, machen Platz für neue; du siehst also höchstens so viele Blasen wie Plätze.
- Ältere Wupsy-Versionen können ein Hintergrundbild mit einer Blasenebene nicht öffnen.
