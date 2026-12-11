# K9d – Fenstertransfer nach Bildschirmsperre / Preview transfer after screen lock

## Deutsch

1. Beende eine laufende Wupsy-Prüfinstanz regulär. Öffne im Finder `dist/K9d/K9d-Testmediathek starten.command`. Der Starter zeigt die Build-Kennung und lädt eine frische synthetische Mediathek.
2. Öffne **01 · Wellen** im Editor und öffne die große Vorschau. Warte auf sichtbare Bewegung. Schließe das Vorschaufenster, prüfe die Animation im Editor und öffne die große Vorschau erneut. Das Bild soll in beiden Fenstern weiterlaufen.
3. Lasse die große Vorschau laufen und sperre den Bildschirm selbst über das macOS-Menü. Entsperre, prüfe die Bewegung in der großen Vorschau und wiederhole beide Fensterwechsel. Falls das Display während der Sperre abgeschaltet wurde, halte das getrennt fest. Der Test benötigt keine Änderung an den Systemeinstellungen.
4. Öffne den Tachometer. Prüfe, dass die regulären FPS- und Detailanzeigen verfügbar sind und sich während der Animation aktualisieren. Pausiere, schalte je ein Einzelbild vor und zurück und drücke Play. Die Animation soll an der gewählten Pose fortsetzen. Prüfe bei **15 · Standbild**, dass es in beiden Fenstern sichtbar und unbewegt bleibt.

Bei einem Stillstand halte Build-Kennung, Szene, Fensterrichtung und den ersten fehlgeschlagenen Schritt fest. Der temporäre K9-Diagnoseexport ist aus dieser Fassung entfernt.

## English

1. Quit any running Wupsy test instance normally. Open `dist/K9d/K9d-Testmediathek starten.command` in Finder. The launcher prints the build identifier and loads a fresh synthetic library.
2. Open **01 · Ripple** in the editor and enlarge its preview. Wait for visible motion. Close the enlarged window, check the animation in the editor and enlarge it again. Motion should continue in both windows.
3. Keep the enlarged preview playing and lock the screen yourself from the macOS menu. Unlock, check motion in the enlarged preview and repeat both transfers. Record separately if the display turned off while locked. The test requires no changes to system settings.
4. Open the gauge. Check that the normal FPS and detail views are available and update while the animation plays. Pause, step one frame in each direction and press Play. Motion should resume from the chosen pose. Check that **15 · Still** stays visible and motionless in both windows.

If playback stalls, record the build identifier, scene, window direction and first failing step. This build removes the temporary K9 diagnostic export.
