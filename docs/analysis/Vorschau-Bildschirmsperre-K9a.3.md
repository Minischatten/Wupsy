# K9a.3 – Instrumentierte Prüffassung für eingefrorene Editorvorschauen

Stand 11. Dezember 2026. Dieser Auftrag setzt die opt-in Diagnose aus [K9a.2](Vorschau-Bildschirmsperre-K9a.2.md) um. Die Untersuchung, die beobachteten Drawable-Meldungen und die einmalige Stack-Stichprobe sind in [K9a](Vorschau-Bildschirmsperre-K9a.md) und [K9a.1](Vorschau-Bildschirmsperre-K9a.1.md) dokumentiert. Die Prüffassung verändert die Entscheidungen über Wiedergabe und Wiederaufnahme nicht.

## Neuer Befund aus der laufenden Instanz

Der Nutzer pausierte die betroffene große Vorschau und konnte Einzelbilder vor- und zurückschalten. Er sah neue Vorschaubilder, während nach Play erneut keine kontinuierliche Bewegung sichtbar war. Damit ist der manuelle Einzelbildpfad im konkreten Fenster grundsätzlich funktionsfähig. Ein dauerhafter Totalausfall von Renderpass, Drawable oder GPU-Slots über beide Modi passt schlechter zu diesem Befund. Ein Problem erst nach dem Moduswechsel bleibt möglich.

- **Pausierter Einzelbildpfad.** Bei Pause stehen `isPaused` und `enableSetNeedsDisplay` normalerweise beide auf `true`. Für Einzelbildschritte verlangt der Editor einen pausierten, funktionsfähigen Player und eine verfügbare, sichtbare, nicht miniaturisierte Surface ohne Wiedergabesperre oder laufenden Transfer. Die Uhr wird auf den Zielzeitpunkt eingefroren. Eine begrenzte Anforderung löst explizit `view.draw()` aus. Die Anforderung endet bei bestätigter Präsentation, andernfalls greifen die bestehenden begrenzten Wiederholungen. Ein erfolgreich bedienter Schritt macht eine durchgehend gesetzte Workspace-Sperre im geprüften Zeitraum unwahrscheinlicher. Die Gates im Moment des anschließenden Play sind dadurch noch nicht belegt.
- **Play nach einem Einzelbild.** In einem animierten Player setzt Play normalerweise beide MetalKit-Flags auf `false`. Auf demselben Player wird bei `resumeAtEditorStep` die Szenenuhr bis zum ersten erfolgreich encodierten Frame am gewählten Zeitpunkt gehalten. Bleibt der erste kontinuierliche Callback aus oder kommt er nicht bis zum Encode, kann die Uhr absichtlich eingefroren bleiben, obwohl der Player als laufend gilt. Die Uhr kann damit ein Folgeindikator sein. Der laufende animierte Editorpfad erzwingt in diesem Fall keinen zusätzlichen expliziten Start-Draw.
- **Vorhandene Erneuerung.** Bei bestimmten Szenen ersetzt die Surface nach vorherigem Dauerbetrieb den Player samt MetalKit-Ansicht. Sie übernimmt den Playhead und hält bei gleicher Fensterzuordnung das alte Bild bis zur bestätigten ersten Präsentation. Ein laufender Transfer kann ebenfalls eine Erneuerung auslösen. Diese Entscheidungen hängen von Zustand und Szenentyp ab. Deshalb muss die Spur beim nächsten Treffer zuerst zeigen, ob Play blockiert wurde, dieselbe Ansicht in den Dauerbetrieb ging oder ein neuer Player ohne neue Präsentation blieb.

[Wiedergabegates und Playerwechsel](../../Sources/Wupsy/WSSPreviewView.swift), [Einzelbild und Resume](../../Sources/Wupsy/WSSStaticPlayer.swift#L218).

## Instrumentierung

| Messbereich | Erfasste Daten |
| --- | --- |
| Zugehörigkeit | Laufzeitkennung der Surface, vorhandene Player-`sessionID`, laufzeitlokale Kennung der MetalKit-Ansicht und Fensternummer. Eingebettete und große Vorschau werden über die Fensterbindung unterschieden. Beim Wechsel bleiben die letzten sechs Player in derselben Spur zugänglich. |
| Zustand und Verlauf | Aktueller Wiedergabewunsch, Sollrichtung, Surface-`running`, Playerstatus, MetalKit-Flags, Sperrmenge, Sichtbarkeit, Verdeckung, Key-Status, Miniaturisierung, Zielgröße und Szenenuhr. Der Ring hält die letzten 64 Übergänge, darunter Workspace-Paare, Pause/Play, Einzelbild und Fenstertransfer. |
| Draw und Moduswechsel | Explizite Draw-Versuche nach Ursache und dabei synchron eintretende Delegate-Callbacks sind getrennt von Callbacks im kontinuierlichen bzw. bedarfsgesteuerten Modus. Die Moduskennzeichnung beruht auf den MetalKit-Flags. `playFromStep`, ein eventueller Playerersatz und `clockResumedAfterStep` markieren unterschiedliche Stufen. |
| Vor dem Encode | Frühe Abbrüche unterscheiden gestoppten Player, unpassenden Modus, Einzelbild-Gates, Slotmangel, fehlenden Renderpass, fehlenden Drawable, fehlenden Command Buffer und Encode-Fehler. Separate Eintritts- und Rückkehrzähler zeigen, in welcher vorhandenen Ressourcenabfrage der letzte Fortschritt liegt. Es wird keine zweite Abfrage ausgelöst. |
| Encode bis Präsentation | Erfolgreicher Encode, Eintritt in `commit()`, Rückkehr von `commit()`, Completion nach Status und bestätigte Präsentation werden getrennt gezählt. Slotbelegung unterscheidet den noch nicht eingereichten Anteil und ausstehende Completions. Ungültige Präsentationszeiten und Rückmeldungen alter Ansichten oder Player sind erkennbar. Ausbleibende Präsentationscallbacks werden als offene Differenz sowie für die jüngsten 32 Einreichungen ab einer Sekunde als überfällig gezeigt. Das ist eine diagnostische Altersmarke ohne Eingriff. |

Die Diagnose verwendet die vorhandenen Editor-Performance-Bedienelemente, denselben Sampling-Takt und die bestehenden GPU-/Präsentationscallback-Stellen. Die Berichtsausgabe enthält den aktuellen Zustand, Zählerstände beim Zustandswechsel und die jüngsten acht Zählerdifferenzen, solange das Panel abtastet. Schließen des Panels stoppt dessen Abtastung. Eine weiterhin aktive Spur hält Frame-Zähler und Zustandsübergänge auch bei geschlossenem Panel fest. Kopieren verwendet die Zwischenablage. Bei einem gemeldeten Rendererfehler wird die Spur vor dem regulären Abbau als Kopie im Fehlerfeld des Editors angeboten.

[Recorder und Bericht](../../Sources/Wupsy/WSSPreviewTrace.swift), [Editor-Anbindung](../../Sources/Wupsy/WSSPreviewPresentation.swift), [Bestehende Diagnose](../../Sources/Wupsy/PerformanceDiagnosis.swift).

## Grenzen und mögliche Beeinflussung

- Die Spur ist pro Editor standardmäßig aus. Sie verwendet begrenzte Historien, Zähler und Zeitpunkte. Sie schreibt keine Frame-Logs auf die Platte und nutzt keine zusätzlichen Renderpässe, Texturen, GPU-Puffer oder Slot-Proben. Sie enthält weder Titel, Pfade, Bilddaten noch Bildschirminhalte.
- Bei aktiver Spur kosten die Zähler, kurze Locks und zusätzliche Zeitabfragen CPU-Zeit. Ein zusätzlicher Präsentationscallback wird nur für die Spur registriert, wenn an dieser Stelle keiner durch die vorhandene Performance-Diagnose genutzt werden kann. Das kann die zeitliche Lage eines seltenen Fehlers beeinflussen. Die Spur löst keine Draws, Resumes oder Reparaturen aus. Auch das manuelle Öffnen des Panels kann einen Layoutdurchlauf auslösen. Aktivieren vor dem Versuch ist daher vorzuziehen.
- Bei Aktivierung bereits ausstehende Arbeit wird nicht nachträglich zugeordnet. Slotzahlen beschreiben die ab Aktivierung beobachteten Acquire-/Completion-Pfade. Ein noch älterer Slot kann zeitweise fehlen. Ein Commit-Eintritt ohne Rückkehr kann ein laufender Aufruf sein. Erfolgreicher GPU-Abschluss bedeutet weiterhin keine Darstellung.
- Die Übergangsspur zeigt die tatsächlich zugestellten Workspace- und Fenstermeldungen. Eine reine Sperrbildschirmaktion ohne entsprechende Meldung erhält keinen eigenen Nachweis.
- Ein vollständig blockierter Main Thread kann auch die Kopiertaste und den Diagnose-Tick blockieren. Die App fügt dafür keinen zusätzlichen Watchdog und keinen Rettungsthread ein.

## Prüfartefakte

Die native ad hoc signierte ARM64-Prüf-App liegt unter `dist/K9a.3/Wupsy.app`. Das Bundle, die Signatur, der Architekturtyp und die eingebettete Lokalisierung auf Deutsch und Englisch wurden geprüft. Das Deployment-Target ist macOS 14. Der separate Starter `dist/K9a.3/Testmediathek starten.command` verwendet eine isolierte synthetische Mediathek mit Wellen, Sternenfeld und reiner Bildrotation. Beim regulären Start bleibt der normale persönliche Mediathekspfad verfügbar. Die laufende Wupsy-Instanz wurde nicht beendet, gestartet oder bedient. [Manuelle Prüfanleitung](Vorschau-Bildschirmsperre-K9a.3-Pruefanleitung.md).

## Gezielte Validierung

Der abschließende gezielte Lauf bestand mit **15 Tests, ohne Fehler oder übersprungene Tests**. Er umfasste sechs neue Spurtests, sieben bestehende SceneMetrics-Tests, einen Einzelbild-Zeitindextest und den produktiven Metal-Regressionstest zur Bildlinse.

Die neuen Testfälle verwenden synthetische Szenen und injizierte Beobachtungen. Sie prüfen die unterscheidbare Ausgabe für frühe Abbrüche einschließlich Slotmangel, Renderpass, Drawable, Command Buffer und Encode. Separate Tests speisen erfolgreiche Einreichungen, nicht abgeschlossene Einreichungen, GPU-Fehler, gültige und ausbleibende Präsentationen sowie verspätete Rückmeldungen alter Ansichten ein. Ring, Playeridentität und periodische Deltas werden mit überprüft.

Ein Player-Test setzt über den normalen API-Pfad einen Einzelbildzeitpunkt und schaltet auf Play. Er injiziert einen Delegate-Callback mit einem fehlenden Renderpass. Die Spur weist den kontinuierlichen Modus, Eintritt und Rückkehr der Renderpass-Abfrage sowie den Abbruch aus. Sie zeigt gleichzeitig die bei 4 s gehaltene Uhr, fehlende Commit-Aktivität und einen zurückgegebenen Slot. Ein separater Surface-Test prüft bewusstes Pausieren, gesetzt bleibende Sessionsperre, fehlende Draws und dass Aktivieren, Lesen und Verwerfen der Spur weder Player noch Uhr starten oder austauschen.

Die GPU wurde für diese Diagnosetests nicht absichtlich blockiert. Der bestehende Metal-Test zur Bildlinse wurde mit synthetischen Assets als Regression ausgeführt. Eine erneute tatsächliche Bildschirmsperre und eine manuelle Prüfung der laufenden Fensterpräsentation gehören zur nächsten Nutzerprüfung. Es gab keine praktischen Prüfungen auf macOS 14 und 15.

`PROJECT.md` blieb vor und nach dem Auftrag bytegleich bei **292 Zeilen und 19.341 Bytes**. Produktkorrektur, K9b und A4a warten auf einen tatsächlichen Diagnosebefund und ausdrückliche Freigabe.
