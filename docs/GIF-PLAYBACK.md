# GIF-Wiedergabeleistung

Offener technischer Untersuchungspunkt für 0.9.1, festgehalten am 2026-12-04.
Analyse und Umsetzung benötigen eigene Aufträge. Die
[Größengrenzen](ARCHITECTURE.md#picture-resource-limits) begrenzen nur extreme
Fälle; sie sichern keine flüssige Wiedergabe zu. Die Wiedergabearchitektur ist
unverändert, `GIFPlayer` dekodiert synchron auf dem Hauptthread.

## Zu untersuchen

- Tatsächliche GIF-Wiedergabeleistung innerhalb von Wupsy.
- Auswirkungen der Dekodierung auf die Reaktionsfähigkeit der Benutzeroberfläche.
- Machbarkeit einer Dekodierung außerhalb des Hauptthreads.
- Begrenzte Vorbereitung benötigter Frames ohne unkontrollierten Speicheranstieg.
- Erhalt der Pause-, Resume-, Stop- und Profilwechsel-Semantik
  ([Profilwechsel](ARCHITECTURE.md#profile-changes-while-images-gifs-and-videos-play)).

## Ausgangswerte: synthetische Messungen außerhalb der App

Die folgenden Werte stammen aus synthetischen ImageIO-Messungen **außerhalb von
Wupsy** (M4 Max, 36 GB). Sie belegen weder Bildraten noch Speicherbedarf der App
und sind nur ein Anlass zur Untersuchung. ImageIO hielt dabei etwa zwei
Leinwandbilder.

| GIF-Leinwand | Dekodierzeit je Frame | Speicher gehalten / Spitze | Beobachtung |
| --- | --- | --- | --- |
| 1920 × 1080 | etwa 18 ms | nicht angegeben | 20 von 20 fps, etwa 35 % ausgelastet |
| 3840 × 2160 | etwa 60 ms | 69 / 129 MiB | simulierte Wiedergabe 4 von 20 fps, vollständig ausgelastet |
| 7680 × 4320 (heute abgelehnt) | etwa 220 ms | 259 / 432 MiB | etwa 1,6 fps, einzelne Schritte bis 1,3 s |

Das Lesen der Metadaten eines GIFs mit 20.000 Frames dauerte etwa 0,2 s und
belegte etwa 62 MiB; in der App geschieht dies auf dem Hauptthread.
