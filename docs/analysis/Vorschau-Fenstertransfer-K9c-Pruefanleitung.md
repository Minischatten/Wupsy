# K9c – Editorvorschau beim Fensterwechsel prüfen / Checking editor preview transfers

## Deutsch

**Bedienung.** Wenn eine Wupsy-Instanz läuft, beende sie regulär, sobald sie für die Prüfung entbehrlich ist. Öffne im Finder `dist/K9c/K9c-Testmediathek starten.command`. Der Starter zeigt die Build-Kennung und verwendet eine frische synthetische Mediathek. Öffne für jede Szene 01–14 den Editor und vergrößere die laufende Vorschau. Schließe das große Vorschaufenster und öffne es erneut. Wiederhole zweimal. Für diese Prüfung ist keine Displayruhe nötig. Pausiere Szene 01, schalte je einen Frame vor und zurück, wechsle beide Fenster und drücke Play. Wiederhole die Fensterwechsel in Szene 15 im Standbild.

**Sichtbare Erfolgskriterien.** Die Animation läuft in beiden Fenstern nach jedem Wechsel sichtbar weiter. Eine bewusste Pause bleibt beim Wechsel erhalten. Beide Einzelbildschritte aktualisieren das Bild und Play setzt an der gewählten Pose fort. Das Standbild erscheint in beiden Fenstern und bleibt unbewegt.

**Optionale Diagnose.** Starte vor dem Wechsel im Tachometer die Vorschau-Diagnosespur. Kopiere sie bei einem Fehler sofort, bevor du Größe, Wiedergabe oder Fenster änderst. Sichere dazu die Build-Kennung. Ein laufender Transfer meldet `transferViewRenewed`, dieselbe Player-ID und eine neue View-ID. Die kontinuierlichen Draw-Callbacks und GPU-Abschlüsse steigen weiter. Sichtbare Bewegung ist auch bei ungültigen Präsentationszeitstempeln maßgeblich.

## English

**Steps.** If Wupsy is running, quit it normally once it is available for testing. Open `dist/K9c/K9c-Testmediathek starten.command` in Finder. The launcher prints the build identifier and uses a fresh synthetic library. For each scene 01–14, open the editor and enlarge the running preview. Close the enlarged window and reopen it. Repeat twice. Display sleep is unnecessary for this check. Pause scene 01, step one frame forward and backward, transfer in both directions, and press Play. Repeat the transfers with still scene 15.

**Visible success criteria.** Motion continues in both windows after every transfer. An intentional pause persists across the transfer. Both frame steps update the image and Play resumes from the chosen pose. The still image appears in both windows and stays still.

**Optional diagnostics.** Start the preview trace from the gauge before transferring. If playback freezes, copy the report before resizing, using playback controls, or transferring again. Save the build identifier with the report. A running transfer records `transferViewRenewed`, the same player ID and a new view ID. Continuous draw callbacks and GPU completions keep increasing. Judge visible motion even if presentation timestamps are invalid.
