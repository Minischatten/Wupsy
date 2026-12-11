# K9a.3 – Diagnosebericht bei stillstehender Vorschau sichern

## Deutsch

1. Beende eine bereits laufende Wupsy-Instanz bei Gelegenheit selbst über den normalen Beenden-Befehl. Öffne für synthetische Wallpaper im Finder `dist/K9a.3/Testmediathek starten.command`. Verwende für die persönliche Mediathek den regulären Start von `dist/K9a.3/Wupsy.app`. Die Prüffassung übernimmt dabei das normale Mediatheksverhalten.
2. Öffne das Wallpaper im Editor und vergrößere die laufende Vorschau. Klicke auf das Tachometersymbol und dann auf **Vorschau-Diagnosespur starten**. Das Tachometer kann anschließend geschlossen werden. Die Spur zeichnet weiter auf, solange sie aktiv ist und der Editor geöffnet bleibt.
3. Wenn die Vorschau stehen bleibt, öffne gegebenenfalls das Tachometer und klicke **Vorschau-Diagnosebericht kopieren**. Füge den Bericht in eine Textdatei ein. Sichere diese erste Momentaufnahme vor Pause/Play, Einzelbildschritten, Größenänderung, Rückkehr zur eingebetteten Vorschau, Wallpaper-Wechsel oder Schließen des Editors. Verwirf die Diagnosespur erst nach der Sicherung.
4. Wenn es im selben Fehlerzustand möglich ist, danach einmal **Pause**, einen Einzelbildschritt und **Play** versuchen. Kopiere einen zweiten Bericht und notiere separat, ob der Einzelbildschritt sichtbar war und ob die kontinuierliche Wiedergabe zurückkehrte. Bei einem gemeldeten Rendererfehler bleibt die Kopiertaste gegebenenfalls unter der Fehlermeldung im Editor verfügbar. Der Bericht enthält technische Laufzeitkennungen und Zähler.

## English

1. Quit an existing Wupsy instance yourself using the normal Quit command when convenient. Open `dist/K9a.3/Testmediathek starten.command` in Finder to use synthetic wallpapers. Open `dist/K9a.3/Wupsy.app` normally to use your personal library.
2. Open the wallpaper in the editor and enlarge its running preview. Open the gauge panel and select **Start preview trace**. You can close the panel while the trace stays active in that editor.
3. If playback freezes, open the gauge panel if needed and select **Copy preview trace report**. Paste it into a text file. Capture this first snapshot before pausing or playing, stepping, resizing, returning to the embedded preview, selecting another wallpaper, or closing the editor. Discard the trace only after saving the report.
4. If the freeze is still present, try **Pause**, one frame step, and **Play**. Copy a second report and note separately whether the frame step visibly updated the preview and whether continuous playback resumed. If the renderer reports an error, the editor may offer a copy button below the error. The report contains technical runtime identifiers and counters.
