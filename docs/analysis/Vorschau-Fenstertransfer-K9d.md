# K9d – Diagnosebereinigung und Abschlussprüfung

## Abnahme von K9c

Die manuelle Prüfung der vereinheitlichten K9c-App ist bestanden. Alle animierten Prüfszenen liefen nach dem Fensterwechsel sichtbar weiter. Das Standbild verhielt sich erwartungsgemäß. Die Abnahme ist im [K9c-Bericht](Vorschau-Fenstertransfer-K9c.md) ergänzt. Die bisherigen K9-Analysen bleiben als Entwicklungsdokumentation erhalten.

## Bereinigung

Die temporäre Vorschau-Spur ist aus Editor, Preview-Host und Player entfernt. Das umfasst Ereignis- und Frameaufzeichnung, Verlaufsspeicher, zusätzliche View- und Surface-IDs, Slot- und GPU-Zähler der Spur, Export, Bedienelemente, Fehlerbericht-Zwischenspeicher und die drei zugehörigen DE-/EN-Lokalisierungsschlüssel. Auch die temporären Markierungen der Korrekturversuche und die ergänzenden Frame-Handler ohne aktive reguläre Messung sind entfernt.

Die reguläre Performance-Diagnose arbeitet wieder mit dem ursprünglichen Overlay, ihren regulären Sammelpunkten und ihren bisherigen Messwerten. Die bestehenden Player-Session-IDs gehören zur regulären Diagnose und wurden erhalten. `PerformanceDiagnosis.swift`, `WSSPreviewPresentation.swift` und `ProductText.swift` entsprechen nach Entfernen der temporären Ergänzungen dem Stand von `9b82c43`. Im gemeinsamen Lokalisierungskatalog bleiben die A1–A3b-Einträge erhalten.

Die produktive Transferkorrektur verwendet weiterhin die AppKit-Sichtbarkeit und einen einmaligen MainActor-Task für den tatsächlichen Fensterwechsel. Die Identitätsprüfung nutzt die echten Fenster- und View-Objekte. Player, vorbereitete Ressourcen und Szenenuhr bleiben erhalten. Standbilder bleiben bedarfsgesteuert. Pause, Einzelbild und diskrete Wiedergabeübergänge behalten ihre bestehenden Pfade. Desktop und Bibliothek sind vom Editortransfer unberührt.

## Abschlussprüfung

Die Regressionstests prüfen Identitäten, Szenenzeit, den Zustand der realen Views und die Freigabe über schwache Referenzen. Sie beobachten kontinuierlich encodierte Frames über den vorhandenen Test-Hook und nutzen den regulären Metal-Collector für GPU-Abschlüsse und Präsentationen. Es sind keine neuen dauerhaften Diagnosezähler im Produkt nötig. Die reinen Spur-Tests wurden zusammen mit der Spur entfernt.

Auf dem physischen Mac mit macOS 27.2.1 bestanden **68 gezielte Tests**, ohne Fehler. Ein optionaler Vektorfeld-Benchmark wurde planmäßig nicht aktiviert und übersprungen. Die Prüfung umfasst alle zehn synthetischen Vergleichsszenen mit wiederholtem Hin- und Rücktransfer, Slime, Musiknoten, Blasen, Starfield, Bildrotation, Pause, Einzelbilder, Standbilder und die Freigabe abgelöster Views. Die Tests bestätigen kontinuierlich encodierte und abgeschlossene Frames sowie für die Präsentationsfälle bestätigte Metal-Präsentationen. App-interne Displaybenachrichtigungen prüfen die Sperre und Wiederaufnahme ohne reale Displayruhe.

Die regulären Performance-Tests prüften Messbeginn und -ende, getrennte Messsitzungen von Editor und Desktop, Detailanzeige, Verfügbarkeit und Nullwerte. Die Transferregressionen nutzten den regulären Collector für neue GPU-Abschlüsse und bestätigte Präsentationen. Eine neue Performance-Messreihe wurde nicht durchgeführt. Die gezielten A1–A3b-Renderregressionen einschließlich der fünf synthetischen A3b-Abnahmeszenen bestanden. Das vollständige Protokoll liegt unter `dist/K9d/Tests.log`.

## Bereitstellung und Grenzen

Die getrennte ARM64-Release-Prüf-App liegt unter `dist/K9d/Wupsy.app`. Der Starter verifiziert den Binärhash und die Ad-hoc-Signatur und erzeugt eine frische synthetische Mediathek. Die Build-Kennung lautet **K9d · 971ff6247860**. Bundle, ARM64-Architektur, Ad-hoc-Signatur und Sprachressourcen wurden geprüft. Die untersuchten K9-Spurmarker fehlen im fertigen Binary.

Die [manuelle Abschlussprüfung](Vorschau-Fenstertransfer-K9d-Pruefanleitung.md) ist bestanden. Die Vorschauen liefen beim Wechsel zwischen Editor und großer Vorschau sichtbar weiter. Auch nach tatsächlicher Bildschirmsperre, Entsperren und anschließendem Fensterwechsel trat kein Stillstand auf. Der Fehler war zuvor auch ohne Sperre beim Fenstertransfer reproduzierbar. Die Beobachtungen sprechen dafür, dass die Sperre ein Begleitumstand war. Ein eigenständiger Display-Wake-Fehler wurde nicht nachgewiesen. Die Sperre wurde ausschließlich manuell ausgelöst. macOS 14 und 15, CI und VM bleiben außerhalb dieser Prüfung.

## Umfang des separaten K9-Commits

- **Produktkern:** `WSSPreviewView.swift` und `WSSStaticPlayer.swift` für die effektunabhängige Transferregel. In der gemeinsam bearbeiteten `WSSPreviewView.swift` gehört der `.image(let layer): return layer.rotates`-Zweig für die allgemeine Pause-/Play-Wiederaufnahme zu A3a.
- **Tests:** `WSSPreviewPresentationTests.swift`, `WSSPreviewTimerTransferTests.swift` und der K9-Anteil von `WSSPreviewTransferTests.swift`. Der Rotations-Transferfall in der letzten Datei hängt von A3a ab und bleibt bei den A1–A3b-Änderungen.
- **Dokumentation:** der Transferabschnitt in `docs/ARCHITECTURE.md`, der kompakte Status in `PROJECT.md` sowie die K9-Analyseberichte und Prüfanleitungen. Die temporären Diagnosequellen und -tests waren uncommittet. Sie werden deshalb in einem Commit gegen den Ausgangsstand nicht als Löschungen auftauchen.
- **Getrennte Änderungen:** Bildebenenrotation, Render- und Formatänderungen, die verbleibenden Lokalisierungen, zugehörige Tests, Effektverträge und A1–A3b-Berichte bleiben außerhalb des K9-Commits. Die Prüf-Builds, Startskripte, Testmediatheken und Protokolle unter `dist/` gehören ebenfalls nicht hinein.

Die separat abgegrenzte Vorschau des K9-Patches liegt unter `dist/K9d/K9-nur-Transfer.patch`. Sie enthält die oben genannten K9-Hunks und die K9-Dokumentation. Sie wurde gegen die unveränderten Dateien von `9b82c43` in einem temporären Verzeichnis auf Anwendbarkeit, Whitespace und Swift-Syntax geprüft. Der vollständige Build und die Abschlussprüfung wurden mit dem gemeinsam vorliegenden Entwicklungsstand ausgeführt.

`PROJECT.md` vor K9d **292 Zeilen, 19.341 Byte**. Der Abschlussstand umfasst **295 Zeilen und 19.577 Byte**.
