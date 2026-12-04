# Vorschaurenderer beim Schließen des Hauptfensters

Phase 1.7a (Analyse) und 1.7b (Umsetzung) für 0.9.1, Ausgangsstand `39030e8`.
Begriffe: Das **Hauptfenster** ist das Fenster „Wupsy“ mit Seitenleiste. Die
**Übersichtsseite** und die **Mediathekseite** sind Seiten darin.

## Ursache

SwiftUI behält die Ansichten des Hauptfensters nach dem Schließen. Der
Live-Vorschaurenderer (Player, Metal-Ansicht, eigene Texturen, Pipelines und
Befehlswarteschlange) blieb deshalb bis zum Stoppen oder Beenden bestehen. Er
teilt sich mit dem Desktop-Renderer nur das Metal-Gerät.

## Bestandsfehler

Auch in 0.9.0: Nach dem Schließen des Hauptfensters über X und dem erneuten Öffnen
über das Menüleistensymbol blieb eine animierte Vorschau stehen, bis ein anderes
Wallpaper gewählt wurde. Gemessen wurde, dass die Metal-Ansicht nicht pausiert war,
aber keine Zeichenaufrufe mehr erhielt. Der interne Grund in MetalKit ist nicht
belegt. Der Fehler entfällt, weil beim Öffnen eine neue Metal-Ansicht entsteht.

## Umsetzung

- Eine unsichtbare Ansicht an der Wurzel des Hauptfensters meldet Schließen und
  erneutes Anzeigen an den Eigentümer der Vorschau.
- Beim Schließen werden ausstehende und laufende Vorschauarbeiten verworfen und
  der Renderer abgebaut. Solange das Hauptfenster geschlossen ist, wird nichts
  geladen, auch nicht durch Wallpaperwechsel, Import, Speichern, Profilwechsel
  oder Systemereignisse.
- Beim Öffnen entsteht der Renderer für die dann gültige Auswahl und den dann
  gespeicherten Stand neu. Die Animationsposition bleibt erhalten, solange
  dieselbe Auswahl gilt. Ein anderes Wallpaper beginnt am Anfang.
- Seite, Auswahl, Suche, Filter und Scrollposition gehören zu den behaltenen
  Ansichten und werden nicht angefasst.
- Minimieren, Ausblenden und Verdecken sind unverändert. Der Desktop-Renderer ist
  unverändert. Es gibt keine zusätzliche Bildkopie; während des Neuaufbaus
  erscheint der vorhandene Platzhalter (Farbverlauf mit Bildsymbol).

Tests: `WSSLibraryWindowReleaseTests`.

## Abnahme

Die manuelle Prüfung der Release-App wurde am 2026-12-04 erfolgreich
abgeschlossen. Die animierte Vorschau läuft nach dem erneuten Öffnen des
Hauptfensters wie erwartet. Der kurz sichtbare Platzhalter während des Neuaufbaus
ist bewusst akzeptiertes Verhalten und braucht keine weitere Optimierung. Er
entspricht grundsätzlich dem Aufbau der kleinen Vorschaubilder in der Mediathek.
Die [offenen Beobachtungen](#offene-beobachtungen) bleiben bestehen.

## Messungen

M4 Max, macOS 27.2.1, Display 3840 × 2160, Balanced, synthetische Szenen, isolierte
Mess-App mit vorübergehender Instrumentierung, alter und neuer Stand gleich
gemessen, je ein Lauf. Werte in MiB. Eine reguläre Wupsy-Instanz lief währenddessen
und das Desktop-Fenster der Mess-App war überwiegend als verdeckt gemeldet.

Physical Footprint / aktueller Metal-Speicher, Übersichtsseite:

| Zustand | statisch, `39030e8` | statisch, neu | animiert, `39030e8` | animiert, neu |
| --- | --- | --- | --- | --- |
| Hauptfenster offen | 165,7 / 103,3 | 164,8 / 103,3 | 391,5 / 132,5 | 390,9 / 132,5 |
| geschlossen | 159,0 / 103,3 | 113,7 / 59,2 | 391,6 / 132,5 | 343,1 / 87,8 |
| nach 10 Zyklen geschlossen | 160,7 / 103,3 | 115,6 / 58,7 | 390,8 / 132,5 | 345,9 / 87,8 |
| Hauptfenster nie geöffnet | nicht erneut gemessen | 89,4 / 59,2 | nicht erneut gemessen | 314,3 / 87,8 |

- Gegenüber dem Ausgangsstand spart das Schließen etwa 45 MiB (statisch) und
  48 MiB (animiert).
- Mit statischem Desktop und animierter Vorschau auf der Mediathekseite sank der
  Footprint beim Schließen von 369 auf 123 MiB (nur neuer Stand gemessen).
- Zum nie geöffneten Hauptfenster bleiben etwa 25 bis 30 MiB. Sie gehören nicht zum
  Vorschaurenderer.
- Zehn Zyklen und schnelles Schließen und Öffnen: nie mehr als ein
  Vorschaurenderer, kein fortlaufender Zuwachs (statisch +2 MiB, animiert +3 MiB
  nach zehn Zyklen, am Ausgangsstand +2 und −1 MiB).

Neuaufbau ab dem Befehl zum Öffnen:

| Fall | Auftrag eingereicht | Darstellung bestätigt |
| --- | --- | --- |
| statische Vorschau | 120 bis 185 ms | 135 bis 200 ms |
| animierte Vorschau | 160 bis 215 ms | 205 bis 260 ms (zweites Bild) |

Beim animierten Fall wurde das erste eingereichte Bild nicht als dargestellt
bestätigt. Der GPU-Abschluss folgte jeweils unmittelbar auf die Einreichung und ist
kein Darstellungsnachweis.

Desktop: Beim Öffnen und Schließen des Hauptfensters lagen einzelne Abstände
zwischen zwei Desktop-Bildern bei 100 bis 160 ms, am Ausgangsstand bei 100 bis
150 ms. Das ist bestehendes Verhalten. Ob es sichtbar ist, wurde nicht gemessen.

## Offene Beobachtungen

- Ein verdecktes, nicht geschlossenes Hauptfenster rendert die Vorschau weiter.
- Minimieren und Ausblenden halten den Renderer.
- Nach dem Ausblenden der App trat in 1.7a eine zusätzliche Fläche in
  Desktopgröße von etwa 14 MiB auf. Herkunft ungeklärt; im Lauf zu 1.7b nicht
  beobachtet.
- Etwa 25 bis 30 MiB Rest nach dem Schließen (Fensteroberfläche und zugehörige
  Daten, nicht einzeln zugeordnet).
