# K9c – Effektunabhängige View-Erneuerung beim Fenstertransfer

## Ausgangslage und Freigabe

Der Stillstand beim Rücktransfer ist seit Release 0.9.1 für Wellen und Strömung nachgewiesen. Das Wiederaktivieren derselben MetalKit-View, auch nach bestätigter Fenstersichtbarkeit, ließ die kontinuierlichen Draw-Callbacks im regulären Editor ausbleiben. Der anschließend isoliert geprüfte View-Wechsel bestand die manuelle Sichtprüfung mit allen zehn Vergleichsszenen. Für diese Prüfung wurden keine Identitäten oder Zähler aufgezeichnet. Im Prototyp verwendeten die beiden Szenen mit bewegten Sternen noch den früheren gemeinsamen Austausch. K9c bezieht sie in die einheitliche Regel ein. Die [K9b-Analyse](Vorschau-Bildschirmsperre-K9b-Welleneffekt.md) enthält den vollständigen Verlauf und die manuelle Freigabe.

## Produktänderung

Der produktive Editor merkt sich vor dem Transfer die laufende View. Nur bei einem tatsächlichen Fensterwechsel, bei gleicher Player-/View-Zuordnung und weiterhin angeforderter, ungesperrter Wiedergabe wird eine Erneuerung vorgemerkt. Die alte View wird erst nach Feststellung des Fensterwechsels angehalten. Nach bestätigter Sichtbarkeit führt ein einmaliger MainActor-Task die Erneuerung außerhalb des Transfer- beziehungsweise Benachrichtigungsstacks aus. Er prüft erneut Fenster, View und Wiedergabe. Ein neuer Transfer, ein Playerwechsel, Pause oder das Schließen können eine anstehende Erneuerung überholen. Die Diagnose benennt die Phasen als `transferViewAwaitingVisibility` und `transferViewRenewed`.

Der Player erzeugt eine neue MTKView mit derselben Metal-Device-Instanz, derselben FPS-Vorgabe und dem bestehenden Auflösungs- und Projektionspfad. Er löst Delegate und Geometrie-Callback der alten Ansicht, entfernt sie und gibt ihre Drawables frei. Die neue View startet im kontinuierlichen Modus. Der Player, vorbereitete Renderressourcen, Renderkontexte, Command Queue, In-flight-Slots und Szenenuhr bleiben erhalten. Die Uhr wird beim laufenden Wechsel weder angehalten noch neu verankert. Bereits eingereichte Arbeit läuft regulär zu Ende. Die View-Identität in der Diagnose trennt alte Präsentationsrückmeldungen von denen der neuen View.

Die effektbezogene Liste für Transfers und das Wiederaktivieren derselben View sind entfallen. Sichtbarkeit und einmalige MainActor-Übergabe sind aus dem manuell geprüften Prototyp als Startbedingungen erhalten. Eine Umbettung innerhalb desselben Fensters behält die View. Standbilder bleiben bedarfsgesteuert. Der bestehende Pfad für bewusst pausierte Fensterwechsel nutzt weiter eine View-Erneuerung mit pausierter Einzelbildanforderung. Die separaten Wiederherstellungen bei Pause/Play und Ressourcenänderungen bleiben bestehen. Desktop- und Bibliothekswiedergabe verwenden den Editortransfer nicht. Die Änderung führt keine Renderpässe, vorbereiteten Texturen oder permanenten Timer ein.

## Prüfungen

Auf dem physischen Mac mit macOS 27.2.1 liefen gezielte Vorschau-, Transfer-, Einzelbild-, Diagnose- und Bildrotationstests mit `WUPSY_REQUIRE_METAL_PRESENTATION=1`. Im ersten Lauf bestanden 54 Tests. Der optionale A3b-Test wurde zunächst mangels gesetztem Fixture-Pfad übersprungen und anschließend mit frisch aus Repository-Ressourcen erzeugten Testdaten erfolgreich nachgeholt. Damit bestanden alle 55 ausgewählten Tests. Die vollständigen Ausgaben liegen unter `dist/K9c/Tests.log` und `dist/K9c/A3b-Test.log`.

| Prüfung | Beobachtung |
| --- | --- |
| Zehn Vergleichsszenen 01–10 | Je vier Transfers in beide Richtungen. Alle Szenen lieferten danach mehrere kontinuierliche Draw-Callbacks und neue GPU-Einreichungen. Dieselben Player und Ressourcen, neue Views und weiterlaufende Szenenzeit wurden geprüft. |
| Historischer Austauschpfad | Sternenfeld, Musiknoten, mehrere Schleimvarianten einschließlich Ablaufbewegung und Brechung, Blasen sowie Bildrotation wurden mit der einheitlichen Regel geprüft. Die gezielten Effekt-Transferfälle bestätigten Präsentationen nach Hin- und Rücktransfer. |
| Zustandsgrenzen | Tests für Wechsel im selben Fenster, wartende oder überholte Erneuerung, Standbild, Pause, Einzelbild und Fortsetzen bestanden. Displayereignisse wurden im Test nur app-intern ausgelöst. |
| Abgelöste Views | Nach vier laufenden Ripple-Transfers wurden die alten Views über schwache Referenzen als freigegeben bestätigt. Delegate und Superview waren jeweils bereits beim Wechsel gelöst. |
| A1–A3b | Die ausgewählten Rotationseffekt- und Renderregressionen bestanden, einschließlich der synthetischen A3b-Abnahmeszenen. |

### Kurze Ressourcenprüfung

Im Ripple-Test blieben Ressourcenidentität und vorbereitete Texturbytes über alle Wechsel gleich. Die geräteweite Metal-Allokation betrug 6.881.280 Byte zu Beginn, höchstens 51.478.528 Byte an den Stichprobenpunkten nach Wechseln und wieder 6.881.280 Byte nach der Rückkehr zur Ausgangsgröße und Freigabe der alten Views. Der Zwischenwert enthält die Drawables der größeren Vorschau sowie mögliche Überlappung noch auslaufender Arbeit. Die Stichproben trennen diese Anteile nicht und erfassen keinen garantierten Spitzenwert. Ein verbleibender Zuwachs war in diesem kurzen Lauf nicht sichtbar.

## Prüffassung und verbleibende Prüfung

Die App unter `dist/K9c/Wupsy.app` ist ein nativer ARM64-Release, Build 6, mit verifizierter Ad-hoc-Signatur und unveränderter Versionsangabe. Build-Kennung dieser Prüf-App **K9c · 8ea3e6f7564f**. Der gesonderte Starter prüft den vollständigen Binärhash und die Signatur vor dem Start und setzt eine frische synthetische Mediathek mit 15 Szenen auf. Die zusätzliche Vorschau-Diagnose bleibt aktivierbar. Der Prüf-App-Build, die Lokalisierungsprüfung, die Syntax des Starters, die Prüfdaten-Referenzen sowie Swift-Formatierung der bearbeiteten Dateien und `git diff --check` sind geprüft.

Die [manuelle Prüfanleitung](Vorschau-Fenstertransfer-K9c-Pruefanleitung.md) trennt Bedienung, sichtbaren Erfolg und optionale Diagnosesicherung. Die vereinheitlichte K9c-Prüf-App ist manuell freigegeben. Alle bereitgestellten animierten Szenen liefen im regulären Editor nach dem Fensterwechsel sichtbar weiter. Das Standbild blieb sichtbar unbewegt und verhielt sich erwartungsgemäß. Die sichtbaren Testfenster lieferten Metal-Präsentationen, decken aber nicht jede SwiftUI- und Fensteraktivierungsfolge des regulären Editors ab. macOS 14 und 15, reales Display-Wake, VM und CI wurden in diesem Auftrag nicht geprüft.

`PROJECT.md` umfasste vor und nach K9c **292 Zeilen und 19.341 Byte**.
