# Darstellungs-Prüfseite

[English](FIXTURE-EN.md)

Diese Seite dient nur der visuellen Prüfung und den Tests des Handbuch-Renderers. Sie enthält die Markdown-Elemente, die die Datenschicht unterstützt, die aber in den echten Anleitungen noch nicht vorkommen. Ein Absatz mit **fett**, *kursiv*, ***beidem***, `Inline-Code`, einem weichen Zeilenumbruch
innerhalb des Absatzes und einem harten Zeilenumbruch\
genau hier. Links: [diese Seite](#listen), [anderes Kapitel](FIXTURE-EN.md#lists), [technisches Dokument](../../WSS-EFFECTS.md), [Webadresse](https://example.invalid/page), [defekt](NOPE.md).

## Listen

- Erster Punkt mit einem **fetten** Wort
- Zweiter Punkt, der lang genug ist, um bei schmalem Fenster über mehrere Zeilen umzubrechen, damit der hängende Einzug des Markers bei jeder Größe geprüft werden kann
  - Verschachtelter Punkt
  - Noch ein verschachtelter Punkt
    - Dritte Ebene
- Eintrag mit zwei Absätzen

  Der zweite Absatz gehört zum selben Eintrag und muss eingerückt bleiben.
- Letzter Punkt

5. Nummerierte Liste, die bei fünf beginnt
6. Zweite Nummer
7. Dritte Nummer

9. Neun
10. Zehn mit zwei Ziffern
11. Elf

1. Schritt eins

   Weiterer Text zu Schritt eins.

   - Verschachtelter Punkt in einem Schritt
2. Schritt zwei

## Zitate

> **Ein Hinweis zur Kompatibilität.** Der erste Absatz eines Zitats mit `Code` darin.
>
> Der zweite Absatz desselben Zitats, der ebenfalls lang genug ist, um in schmalen Fenstern in eine zweite Zeile umzubrechen.
>
> - Eine Liste im Zitat
> - Mit zwei Einträgen

### Überschrift dritter Ebene

Text unter einer Überschrift dritter Ebene.

#### Überschrift vierter Ebene

Text unter einer Überschrift vierter Ebene.

## Tabellen

| Einstellung | Beschreibung | Bereich |
| --- | --- | ---: |
| **Tempo** | Wie schnell sich der Effekt bewegt; eine lange Zelle mit `Inline-Code`, einem [Link](#listen) und genug Wörtern, um bei schmalen Breiten über viele Zeilen umzubrechen. | 0–100 |
| Farbe | Kurz. | RGB |
| Ein sehr langer unteilbarer Wert | `monospaced_bezeichner_der_ziemlich_lang_ohne_leerzeichen_ist` | 1 |

| Name | Typ | Während der Pause | Beim Fortsetzen | Hinweise | Grenze |
| :--- | :---: | --- | --- | --- | ---: |
| Szene | Nativ | Das letzte Bild bleibt auf dem Schreibtisch. | Die Animation läuft von der gehaltenen Stelle weiter. | Gilt für jede Ebene der Szene. | 24 |
| Webseite | Web | Die Seite wird entladen. | Die Seite wird neu geladen und beginnt von vorn; ihre Änderungen gehen verloren. | Braucht `index.html` auf oberster Ebene. | – |
| Video | MP4, MOV | Das letzte Bild bleibt stehen. | Die Wiedergabe läuft weiter. | Braucht einen Codec, den macOS abspielen kann. | 150 |
| Bild | PNG, JPEG | Nichts ändert sich. | Nichts ändert sich. | Bis zu 150.000.000 Pixel. | 32.768 |
