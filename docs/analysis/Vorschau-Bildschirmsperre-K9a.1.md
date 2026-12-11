# K9a.1 – Untersuchung des eingefrorenen Vorschaufensters im laufenden Prozess

11. Dezember 2026, ungefähr 18:47–18:49 Uhr MEZ. Bezug ist der aktuell gemeldete Stillstand nach erneutem Öffnen desselben Wallpapers im normalen Editor. Die vorherigen Versuche mit synthetischen Wallpaper hatten den Fehler laut Meldung nicht ausgelöst. Die Untersuchung behandelt den gemeldeten Stillstand als Ausgangslage. Sie bestätigte die Prozess- und Fenstermetadaten unabhängig und erfasste keine Bildschirmbilder.

## Direkt beobachtet

- **Prozess.** PID 17825 war während der gesamten Abfrage vorhanden und lief aus der A3b-Prüf-App. Das erklärt den ausführbaren Code, sagt für sich aber nichts über die von der Instanz verwendete Mediathek aus. macOS meldete 27.2.1, Build 26B131.
- **CPU und Threads.** Ein kurzer `top`-Ausschnitt ergab acht Threads und nach dem Initialwert 9,5 % bzw. 10,2 % Prozess-CPU. Die kumulierte CPU-Zeit stieg zwischen den beiden Folgeabfragen von 2:11,08 auf 2:11,18 und später auf 2:16,86. Der Prozess wurde dabei als `sleeping` bzw. `S` erfasst. Eine separate Threadliste zeigte bei sechs der sieben ausgegebenen Threadzeilen das Suffix `T` in der Prioritätsspalte und einmal `R`. Diese Momentaufnahmen enthalten keine Aufrufstapel. Sie belegen fortgesetzte Aktivität des Prozesses, jedoch weder den Zustand des Editor-Main-Threads über die gesamte Zeit noch laufende Vorschaubilder.
- **Fenster.** AppKit meldete die App als vorhanden, nicht verborgen und im Abfragezeitpunkt nicht aktiv. Core Graphics führte zwei besonders große normale Fenster der PID 17825 mit `kCGWindowIsOnscreen = 1`. Nr. 2979 war 3264 × 1719 groß und lag in der Liste vor Nr. 2966 mit 2835 × 1599. Diese Anordnung passt zum vergrößerten Vorschaufenster vor dem Editor. Ein weiteres normales Fenster und eine bildschirmfüllende Fläche auf Desktop-Ebene gehörten zur selben PID. Fensterrollen wurden ohne Titel nur anhand von Reihenfolge, Ebenen und Geometrie eingeordnet. `kCGWindowIsOnscreen` belegt weder vollständige Sichtbarkeit noch `NSWindow.occlusionState`, Key-Status oder die Ausgabe eines neuen Drawables.
- **Vorhandene Systemmeldungen.** Der gefilterte Unified Log enthielt fünf Einträge vom Typ **Error** für diese PID aus `com.apple.coreanimation`, Kategorie `API`, mit Bezug auf Drawables. Die Abfrage gab Zeitstempel und ausgewählte technische Begriffe aus. Sie erfasste weder Wallpaper-Namen noch Pfade oder Bilddaten. Ein knapper Suchfilter auf zusätzliche GPU-, Metal- und Preview-Begriffe lieferte keinen weiteren klassifizierbaren Befund. Das Suchergebnis schließt andere Meldungen nicht aus.

| Zeit MEZ | Gefilterte technische Merkmale |
| --- | --- |
| 18:34:05.643667 | `CAMetalLayer`, `Drawable`, `already`, `present`, `nextDrawable` |
| 18:34:05.643735 | `Presented drawable`, `presented` |
| 18:34:05.645980 | `CAMetalLayer`, `Drawable`, `presented` |
| 18:38:34.336624 | `Presented drawable`, `presented` |
| 18:44:36.181156 | `Presented drawable`, `presented` |

Die lesbare Energiehistorie meldete Display-Aus/Ein-Paare um 18:33:51/18:34:00, 18:35:10/18:38:29 und 18:44:09/18:44:31. In der gefilterten Stunde erschien kein entsprechender Eintrag zu tatsächlichem Systemruhezustand oder Aufwachen daraus. Bei allen drei Display-Ein-Ereignissen folgte etwa **5–6 Sekunden später** mindestens ein Drawable-Fehler derselben PID. Zeitpunkt und Folge sind gemessen. Die zeitliche Nähe identifiziert weder den betroffenen Drawable noch das Fenster. Ein separat belegter Zeitpunkt für reine Sperre, Entsperren oder Beginn des aktuellen Stillstands liegt in den abgefragten Daten nicht vor.

## Begründete Einordnung

Die wiederholte Abfolge erhöht das Gewicht der K9a-Hypothese „Drawable- oder Präsentationsproblem beim Wiederanlauf nach Displayruhe“. Sie erklärt aber noch nicht, warum die große Vorschau dauerhaft stehen blieb. Der Editor, die Bibliotheksvorschau und der Desktop können in derselben PID Metal-Flächen betreiben. Ein Fehler einer dieser Flächen kann deshalb in derselben Prozesshistorie erscheinen. Die Meldungen sind auch mit einzelnen verworfenen oder doppelt zur Präsentation gelangten Drawables vereinbar, nach denen die jeweilige Fläche wieder normal zeichnet.

Eine weiterhin gesetzte Workspace-Sperre bleibt möglich. Die Leistungsmessung des ganzen Prozesses und die Core-Graphics-Fensterliste prüfen diese Bedingung nicht. Ein reiner Prozessstillstand ist mit der steigenden CPU-Zeit unvereinbar. Ein festhängender einzelner Thread oder eine fortschrittlose Metal-Ansicht bleibt damit vereinbar. Für eine durch die Bildrotation verursachte Regression ergibt sich kein neuer Nachweis. [K9a-Quellcodeanalyse](Vorschau-Bildschirmsperre-K9a.md).

## Ohne Eingriff derzeit nicht zugänglich

| Gesuchte Information | Grenze der lesenden Bestandsaufnahme |
| --- | --- |
| Interner Wiedergabezustand und Sperren | `document.playing`, `wantsPlayback`, `running`, `playbackBlocks` und der interne Fenstergate sind im laufenden Swift-Prozess gekapselt. |
| Szenenuhr | Offset, Startzeit und letzter verarbeiteter Szenenzeitpunkt werden in den abgefragten externen Daten nicht ausgegeben. Prozesslaufzeit und CPU-Zeit erlauben darüber keinen Rückschluss. |
| Player und MetalKit | Player-Identität, Delegate, Timerstatus, `isPaused`, Drawable-Größe und Zuordnung der Logmeldung zur Vorschau sind extern nicht bestimmt. |
| Frame-Ausgabe und GPU | Anzahl gegenwärtig belegter In-flight-Slots, letzter Draw, letzter Encode, GPU-Abschluss und bestätigte Präsentation der Vorschau ließen sich nicht einzeln abfragen. Die Fehlermeldungen belegen API-Fehler, keine noch ausstehende GPU-Arbeit. |
| Threadstapel und genaue Sichtbarkeit | Die Prozessliste zeigt nur Zustandsstichproben. Framebezogene Threadstapel und AppKits Sichtbarkeits-/Verdeckungszustand des Vorschaufensters wurden nicht aus dem Prozess gelesen. |

## Freigegebene Stack-Stichprobe um 18:52 Uhr MEZ

Die einzelne Stichprobe von PID 17825 lief ungefähr eine Sekunde mit einem Sollintervall von 10 ms. Der Sampler verzeichnete 79 Stack-Beobachtungen je erfasstem Thread. Die Rohdatei und die Fenstermetadaten vor und nach der Stichprobe wurden in einem nur für den ausführenden Nutzer zugänglichen temporären Diagnoseverzeichnis außerhalb des Repositorys gesichert. SHA-256 der Rohdatei `d34247bc1be75fcc9b5668ff00f1d915619324e3e9fcc6f5787b389ef01262c4`.

| Beobachtung | Einordnung |
| --- | --- |
| Der Main Thread lag in 75 von 79 Beobachtungen in der normalen AppKit-Ereignisschleife beim Warten auf Nachrichten. Drei Beobachtungen gingen über den MetalKit-Dispatch-Callback und `MTKView.draw` in `WSSStaticPlayer.drawFrame`. | Mindestens eine Wupsy-MetalKit-Ansicht erhielt Draw-Callbacks. Ein dauerhaft blockierter Main Thread ist für diesen Ausschnitt nicht belegt. Die Stacks enthalten keine Player- oder Fensterkennung. Die Befunde können daher auch zur Bibliothek oder zum Desktop gehören. |
| Zwei Beobachtungen im Draw-Pfad erreichten `encodeComposition` und die Anlage eines AGX-Renderencoders. Eine lag im Pfad `beginRenderPass → IOGPUMetalCommandBufferStorageAllocResourceAtIndex`. | Das ist CPU-seitige Vorbereitung von Metal-Arbeit. Sie beweist weder das Einreichen oder Abschließen eines Command Buffers noch die Präsentation oder ausstehende GPU-Arbeit. |
| Eine Beobachtung im Draw-Pfad erreichte `currentRenderPassDescriptor → currentDrawable → CAMetalLayer.nextDrawable`. Der Stack führte über Core Animations Image-Queue, Freigabe und Compositing bis `pthread_mutex_lock`. | Die Stichprobe belegt eine Berührung dieses Synchronisationspfads, jedoch keine Dauer des Lock-Zugriffs, keinen Lock-Inhaber und keinen Wartezyklus. Zusammen mit den früheren Drawable-Fehlern bleibt der Pfad relevant. Eine dauerhafte Blockade oder ein Deadlock ist nicht nachgewiesen. |
| Der erfasste `CVDisplayLink`-Thread wartete in sämtlichen Beobachtungen über `CVDisplayLink::waitUntil` auf einer Condition Variable. Der AppKit-Ereignisthread wartete im Runloop. Die drei übrigen erfassten Threads waren überwiegend im Workqueue-Rückkehrpfad. | Die beobachteten Wartezustände allein geben keinen Hinweis auf einen ungewöhnlichen Zyklus zwischen Threads. Die Zuordnung des Display Links zur großen Vorschau und der Zustand ihrer In-flight-Slots bleiben offen. |

Drei Stack-Beobachtungen im Draw-Pfad sind keine Zählung dreier Frames. Sie schließen einen Totalausfall aller MetalKit-Callbacks im Prozess während der Stichprobe aus. Sie entscheiden nicht, ob die große Vorschau Draw-Callbacks erhielt, an einem Gate pausierte oder Frames ohne bestätigte Präsentation erzeugte. Interne Wiedergabesperren, Uhr und optimierte Swift-Objektzustände wurden nicht ausgelesen.

### Nicht invasive Kontrolle danach

PID 17825 blieb erhalten. Vor und nach der Stichprobe meldete `ps` den Zustand `S`. Die kumulierte CPU-Zeit stieg zwischen 18:52:23 und 18:52:25 Uhr von 2:29,60 auf 2:29,71. Die Fenster-IDs, Geometrien und On-Screen-Markierungen der mutmaßlichen Vorschau und des Editors blieben gleich. Ihre relative Reihenfolge blieb erhalten, während sich absolute Positionen in der systemweiten Fensterliste verschoben. Die App blieb vorhanden, nicht verborgen und inaktiv. Damit ist keine Wiederöffnung, kein Fenstertausch und keine sichtbarkeitsbezogene Änderung anhand dieser Metadaten erkennbar. Ob wieder neue Vorschaupixel erschienen, lässt sich daraus nicht bestimmen. Es wurde kein Bildschirmbild erfasst und keine Bedienaktion versucht.

## Erhalt des Fehlerzustands und Freigabegrenze

Über die einmalig freigegebene Stichprobe hinaus erfolgte kein Eingriff in Wupsy. Es gab keinen Debugger-Attach, kein separates Prozesssignal, keine Bedienaktion, keinen Neustart und keinen Zugriff auf Wallpaper-Dateien. Die persönliche Mediathek und der Produktcode blieben unverändert. Eine weitere invasive Untersuchung erfordert eine eigene ausdrückliche Freigabe. K9b und A4a bleiben zurückgestellt.
