# GIF-Wiedergabe

## Architektur

- `GIFPlayer` (Hauptthread) führt nur die Uhr und übergibt fertige Bilder an die
  `NSImageView`.
- `GIFDecoder` besitzt die ImageIO-Quelle. Nur seine serielle
  Hintergrundwarteschlange greift darauf zu. Dort laufen Ressourcenprüfung,
  Öffnen, Lesen der Frame-Dauern, Decodieren, Skalieren und die Umwandlung in
  den Farbraum der Anzeige (8 Bit BGRA, vormultipliziert, entsprechend
  gekennzeichnet).
- Je Player ist höchstens ein Auftrag unterwegs und höchstens ein Bild
  vorbereitet. Es gibt keine Vorabdecodierung und keine wachsende Warteschlange.
  Neben dem gezeigten Bild existieren damit das vorbereitete beziehungsweise das
  gerade entstehende Bild samt dem Zwischenbild von ImageIO.
- Die Grenzen aus [Bildressourcen](ARCHITECTURE.md#picture-resource-limits) sind
  unverändert.
- Bis zum ersten Bild bleibt das Desktopfenster schwarz. Öffnen und erstes
  Decodieren blockieren den Hauptthread nicht mehr.

## Zeitsteuerung

- Das nächste Bild ist für das Ende der Anzeigedauer des gezeigten Bildes
  geplant, frühestens aber 1/FPS des Qualitätsprofils nach dessen geplantem
  Zeitpunkt. Welches Bild das ist, folgt aus der Zeitachse mit den einzelnen
  Frame-Dauern (Mindestdauer weiter 20 ms).
- FPS-Obergrenze: Das Tempo bleibt erhalten. Ein zu kurzes Bild bleibt bis zum
  erlaubten Abstand stehen, die Zeit geht vom folgenden Bild ab. Bilder, deren
  Anzeigedauer vollständig dazwischen liegt, werden planmäßig ausgelassen und
  nicht decodiert.
- Überlastung: Ist das geplante Bild nicht rechtzeitig fertig, wird es gezeigt,
  sobald es da ist. Bei mehr als 10 ms Verspätung läuft die Uhr von diesem Bild
  aus weiter. Es wird nichts ausgelassen, um aufzuholen, und es sammelt sich
  keine Verspätung an. Die Animation läuft gleichmäßig langsamer. Bilder mit
  langer Dauer behalten ihre Dauer.
- Genügt die Leistung, läuft die Animation im normalen Tempo.

## Pause, Stop, Einstellungen, Fehler

- Pause: Bild, Index, Position und Restdauer bleiben. Das vorbereitete Bild wird
  verworfen, nichts wird neu eingeplant, ein laufender Decodierauftrag läuft aus
  und sein Ergebnis wird nicht gezeigt. Ein während der Pause neu entstandener
  Player decodiert nur sein erstes Bild.
- Resume: Weiterlauf an derselben Position, ohne Neustart.
- Stop: Das Bild verschwindet sofort, der Hauptthread wartet nicht. Ein
  laufender ImageIO-Aufruf läuft aus, sein Ergebnis wird verworfen, danach wird
  die Quelle freigegeben. `Renderer` meldet diesen Abschluss an seine
  Aufgabenverwaltung, sodass Wartung darauf wartet.
- Profilwechsel (Auftrag 16): Fenster, Ansicht, Player, Position und Restdauer
  bleiben. Ergibt die neue Grenze ein anderes Bild, bleibt das alte stehen, bis
  das neu decodierte da ist. Nur die zuletzt gültige Einstellung wird
  übernommen. Während einer Pause wird nicht decodiert.
- Farbraum: Meldet das Fenster einen anderen Bildschirm oder ein anderes
  Bildschirmprofil, wird bei laufender Wiedergabe das gezeigte Bild neu
  umgewandelt, nach einer Pause beim Resume.
- Fehler beim Öffnen werden asynchron als Laufzeitfehler des Renderers gemeldet;
  Player und Ansicht werden freigegeben. Lässt sich ein einzelnes Bild nicht
  decodieren, bleibt das vorherige stehen und die Wiedergabe läuft weiter.
- Anwenden prüft den Dateikopf weiterhin synchron und lehnt unzulässige Dateien
  wie bisher sofort ab.

## Auflösung und Skalierung

Bei geänderter Displayauflösung übernimmt derselbe Player die neue
Decodiergröße. Fenster, Bild, Wiedergabeposition und verbleibende Bilddauer
bleiben erhalten. In der Pause wird erst beim Fortsetzen neu decodiert.
Siehe [Displaywechsel](ARCHITECTURE.md#display-changes-and-display-loss).

## Verbleibende Einschränkungen

- Bei großen GIFs kann die Wiedergabe langsamer werden und im Profil Original
  mehr Speicher belegen. ImageIO und CoreGraphics können nach Stop weiterhin
  Speicher für die Wiederverwendung halten.
- `Library.apply` prüft Bilddateien vor jeder Zustandsänderung synchron auf dem
  Hauptthread. Große GIFs können dabei kurz blockieren. Decoder und ImageLoader
  prüfen vor dem Gebrauch erneut, da sich die Datei inzwischen ändern kann.
  Die vollständige Integritätsprüfung gehört zum Import.
- Die Übergabe eines Frames an die Ansicht bestätigt keine tatsächliche
  Bildschirmpräsentation. Siehe [Metal-Präsentation](METAL-PRESENTATION.md)
  für die getrennte Bewertung entsprechender Metal-Ausgaben.
