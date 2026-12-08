# Zeitsprung der verdeckten Desktop-Pause

> Historischer Bericht vom 30. November 2026, Ausgangsstand `77731b4`. Die
> geltende Semantik steht in
> [ARCHITECTURE.md](../ARCHITECTURE.md#native-desktop-pause). Die Korrektur ist
> abgenommen und abgeschlossen.

## Ursache (Phase 1, abgenommen)

`WSSStaticPlayer.pauseDesktop` und `finishDesktopPause` froren den letzten
**bestätigt präsentierten** Frame ein. Ein voll verdeckter Desktop bestätigt
nichts, spielt aber weiter. Der Sprung entsprach der gesamten Verdeckungsdauer,
auch über frühere Pausen hinweg. Das Fenster zeigte dabei schon den neuen Frame,
die Uhr die alte Zeit.

Betroffen waren animierte native WSS-Wallpaper auf dem Desktop in jeder Pause,
die die Szene behält (manuell, Display- und Systemschlaf, inaktive Sitzung).
Andere Wallpaper-Typen, freigebende Pausen und die Vorschauen waren nicht
betroffen. Zustandsbehaftet ist nur der CursorTrail; die übrigen Effekte folgen
aus der Szenenzeit.

| Zustand | Sprung vorher | mit Prototyp |
|---|---:|---:|
| sichtbar | 0,002–0,011 s | 0,005 s |
| 0,5 s verdeckt | 0,53 s | 0,008 s |
| 3,3–4 s verdeckt | 3,3–4,0 s | 0,007 s |
| CursorTrail, 4 s verdeckt | 4,04 s | 0,003 s |

Der Fensterinhalt entsprach nach 3,3 s Verdeckung pixelgenau dem zuletzt
eingereichten Zeitpunkt (rund 7.000 abweichende Pixel zum alten Stand).

Verworfen: bestätigten Frame nur bei sichtbarem Desktop behalten (hängt von
Callbacks ab), nach Occlusion-State entscheiden (verzögert), aktuelle logische
Zeit einfrieren (Bild und Trail können älter sein).

## Korrektur (Phase 2, abgenommen)

Umgesetzt wurde die freigegebene Variante: `WSSDesktopFrameHistory` merkt sich in
`submit` den zuletzt eingereichten Frame mit Zeit und Trail-Stand, die Pause
friert ihn ein. Der nicht mehr genutzte bestätigte Frame wurde entfernt.
Präsentationsbestätigungen bleiben für Bereitschaft und Übergänge unverändert.
Auch während der Verdeckung aufgezeichnete Trail-Punkte bleiben erhalten
(Produktentscheidung).

Regressionstests: `WSSDesktopFrameHistoryTests` und `WSSDesktopPauseTests` (zwei
CursorTrail-Ebenen; der Verdeckungstest verlangt den strengen Modus). Gegen die
alte Implementierung scheiterte der Verdeckungstest mit den Rücksprüngen, die
beiden Tests ohne Verdeckung bestanden dort wie erwartet.

Grenzen: Bildinhalt über das Fensterbild des Window Servers geprüft, nicht auf dem
Monitor. Display- und Systemschlaf, mehrere physische Displays und die gestartete
App sind nicht automatisiert geprüft. Wird bei sichtbarem Desktop ein Frame
verworfen, liegt die eingefrorene Zeit einen Frame vor dem Bild (akzeptiert).
Die Bereitschaftsmeldung eines unter Verdeckung pausierten Wallpaper-Wechsels
bleibt bis zum Fortsetzen offen (unverändertes Verhalten).

## Manuelle Abnahme

Der Projektverantwortliche prüfte den ARM64-Release-Build am 30. November 2026 mit der
Testszene `WSS-Desktop-Pause-v1`. Alle drei Prüfungen bestanden:

- sichtbare Desktop-Pause und Fortsetzung,
- Pause bei vollständig verdecktem Desktop, Aufdecken und Fortsetzung ohne
  zeitlichen Rücksprung,
- Erhaltung des CursorTrail einschließlich der unter Verdeckung erzeugten Punkte.

Damit ist auch das Bild auf dem Monitor nach dem Aufdecken manuell bestätigt. Die
übrigen genannten Grenzen sind akzeptiert.
