# Musiknoten: Ebenengrenze von 8 auf 16 (K4)

Stand 2026-12-11. Historischer Bericht; der gültige Vertrag steht in
[MUSIC-NOTES](../effects/MUSIC-NOTES.md#layer-limit).

Status: manuell geprüft und vollständig freigegeben am 2026-12-11, einschließlich des praktischen
Einsatzes mit zehn Musiknotenebenen. Nicht durch einen VM- oder CI-Lauf abgedeckt.

## Anlass und Ursache

Ein Wallpaper brauchte zehn Musiknotenebenen mit eigenen Pfaden und Perspektiven. Die Grenze von
acht war eine gesetzte Modellgrenze (`WSSMusicNotesLayer.maximumLayers`), eingeführt mit dem Effekt
(`b03d63a`). Eine Begründung ist nicht dokumentiert.

| Bereich | Befund |
|---|---|
| Szenenvalidierung | prüft die Konstante, auch für ausgeblendete Ebenen |
| Editor | keine eigene Grenze; die Meldung beim Hinzufügen und Duplizieren liest dieselbe Konstante |
| Renderer | keine festen Arrays oder Plätze je Ebene; Ressourcen nur für vorhandene Ebenen, ein Zeichenaufruf je sichtbarer Ebene |
| Budgets | 512 Noten je Szene, 128 je Ebene, 128 Ebenen insgesamt, 128 MiB dekodierte Bilder: unverändert |
| Speichern, Backup | kein eigener Zähler; beide prüfen über die Szenenvalidierung. Formatversion 1 unverändert |
| Ältere Versionen | bis 0.9.1 wird eine Szene mit mehr als acht Notenebenen als ungültig abgelehnt |

## Messung

Vorhandener `--benchmark`-Modus der Release-App, Profil Balanced (2560 × 1440, 30 FPS), 10 s je
Lauf, je Fall 3 Läufe im Wechsel, ein Prozess je Lauf. Mac Studio M4 Max, macOS 27.2.1, ohne andere
Wupsy-Instanz und ohne Steam. Synthetische Szenen aus
`scripts/make-music-notes-layer-wallpapers.py` (Leinwand 1920 × 1080, Hintergrund, Vordergrundbild
für Tiefenwechsel; je Ebene 12 Noten, eigener Pfad, jede zweite Ebene mit Notenlinien). „Vorher“
ist `452ff45` mit der Grenze 8, aus denselben Werkzeugen gebaut. Alle 18 Läufe waren gültig und
ununterbrochen. Mittelwerte:

| Fall | Präsentationen/s | GPU-Abschlüsse/s | GPU ms/Bild | CPU-Kodierung ms | Prozess-CPU % | Footprint MiB | Metal MiB |
|---|---:|---:|---:|---:|---:|---:|---:|
| 1 Ebene, vorher | 30,00 | 30,00 | 0,31 | 0,18 | 5,6 | 312,2 | 53,02 |
| 1 Ebene, K4 | 30,02 | 29,98 | 0,30 | 0,17 | 5,3 | 313,6 | 53,02 |
| 8 Ebenen, vorher | 30,02 | 29,99 | 0,31 | 0,23 | 5,5 | 317,2 | 53,64 |
| 8 Ebenen, K4 | 30,00 | 30,00 | 0,30 | 0,24 | 5,5 | 318,7 | 53,64 |
| 10 Ebenen, K4 | 30,01 | 29,98 | 0,30 | 0,26 | 5,5 | 319,1 | 53,89 |
| 16 Ebenen, K4 | 29,98 | 29,99 | 0,32 | 0,31 | 6,0 | 319,8 | 54,64 |

- Bei gleicher Ebenenzahl ist die Metal-Belegung bytegleich; Bildrate, GPU- und CPU-Zeit liegen in
  der Streuung der Läufe.
- Der Footprint lag mit K4 in beiden Vergleichen rund 1,4 MiB höher. Die Änderung ist eine
  Konstante ohne zugehörige Belegung; die Ursache wurde nicht untersucht (die beiden Apps sind
  getrennte Builds aus verschiedenen Ordnern).
- Von 8 auf 16 Ebenen: +1,0 MiB Metal, +0,08 ms CPU-Kodierung je Bild, GPU-Zeit praktisch gleich.
- Pausiert wurde in allen Läufen nichts eingereicht.

Nicht gemessen: Profil Original, sehr große Notenlinien auf allen 16 Ebenen, der Editorprozess.
Rechnerisch kann die Abdeckungsmaske je Notenlinien-Ebene bei 3840 × 2160 rund 7,9 MiB belegen,
bei 16 bildfüllenden Ebenen also rund 127 MiB (bisher bei 8: rund 63 MiB).

## Prüfung

`WSSMusicNotesLayerLimitTests`: 1, 8, 9, 10 und 16 Ebenen, Ablehnung der 17., Notenbudget, GPU-Bild
jeder einzelnen von 16 Ebenen mit eigenem Pfad, Perspektive und Tiefenwechsel, Hinzufügen,
Duplizieren, Löschen, Undo/Redo, Sichern und Öffnen, gleiches Bild in Desktop- und
Vorschauvorbereitung, Backup und Wiederherstellung bytegleich.
