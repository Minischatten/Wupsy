# CI-Lauf 0c86ac3: Laufzeit, Dialogtest und Zeitlimit

Stand: 1. Dezember 2026. Die gesamte Untersuchung ist abgeschlossen: Phase 1
(Analyse), Phase 2 (Dialogtest und Zeitlimit) und die CI-Optimierung (Phasen 3.1
bis 3.3 C, [Abschluss](#abschließender-github-ci-vergleich-44fd643)). Der
unoptimierte Referenzlauf (`1ce93ea`, 1. Dezember) war erfolgreich: 1966 Tests, 22
übersprungen, 0 Fehler, Testausführung 3450 s, Job rund 69 Minuten. Der erste Lauf
mit der optimierten Testkompilierung (`44fd643`) brauchte rund 37 Minuten.

Grundlage: CI-Logs vom 30.11. (`0c86ac3`) und 28.11. (`ecb07d8`), Quellstände aus
Git, lokale Gegenproben auf `a608d3c` (M4 Max, Swift 6.4.2).

## Kurzfazit

- **Abbruch (bestätigt):** Der Job endete nach 60:12 Minuten am eigenen Limit,
  davon 12:41 Minuten bis Teststart.
- **Laufzeit (bestätigt):** Wenige Flow-Tests dominieren. Lokal liegt das an einer
  unoptimiert übersetzten Pixelschleife, nicht an einem belegten Produktproblem.
- **Testfehler:** Wettlauf im Test selbst. Phase 2 hat ihn lokal mit derselben
  Meldung nachgestellt und korrigiert.
- **Letzter Slime-Test:** kein Hänger belegt.

## Zeitlicher Ablauf

| Abschnitt (UTC, 30.11.) | von–bis | Dauer 30.11. | Dauer 28.11. |
| --- | --- | --- | --- |
| Runner, Checkout, Toolchain | 22:21:56–22:22:08 | 12 s | 12 s |
| Formatprüfung | 22:22:08–22:22:25 | 17 s | 13 s |
| Python-Abhängigkeiten | 22:22:25–22:22:30 | 5 s | 5 s |
| Release-Build (Kompilierung 378 s / 232 s) | 22:22:30–22:29:15 | 6:45 | 4:17 |
| DMG erstellen und prüfen (Prüfsumme gültig) | 22:29:15–22:30:01 | 46 s | 42 s |
| Typen registrieren | 22:30:01–22:30:02 | 1 s | unter 1 s |
| Testkompilierung (271 s / 174 s) | 22:30:02–22:34:37 | 4:35 | 2:55 |
| Testausführung | 22:34:37–23:22:08 | 47:31 bis Abbruch | 38:20 vollständig |
| Gesamter Job | | 60:12 | 46:46 |

Beide Läufe nutzten dasselbe Runner-Image (`macos-26-arm64` 20261123.0526.1). Die
Kompilierung dauerte dennoch rund 60 % länger. Mehr Code und Runner-Schwankung
lassen sich aus zwei Läufen nicht trennen.

Stand beim Abbruch: 1340 Tests bestanden, 12 übersprungen, 1 fehlgeschlagen. Ein
Test (`testFourVariantsAndExternalClient`) steht doppelt im Log, weil er einen
eigenen xctest-Unterlauf startet. Von 1935 Testmethoden in `0c86ac3` fehlt für
582 ein Ergebnis.

## Laufzeiten und Vergleich

Die Summe aller abgeschlossenen Testlaufzeiten beträgt 2664 s, davon 1246 s in
`WSSFlowResourceLifetimeTests`.

### Die 20 langsamsten Tests

| Nr. | Klasse.Test | 30.11. (s) | 28.11. (s) |
| --- | --- | --- | --- |
| 1 | FlowResourceLifetime.testUniqueHistoryTrimsToQuotaAndReopensWithoutDataLoss | 484,4 | 471,8 |
| 2 | FlowResourceLifetime.testAlternatingRealCanvasStrokesBeyondFormerGenerationQuota | 396,2 | 369,1 |
| 3 | EditorInvalidInput.testNoControlChangesTheDocumentWhileADraftIsRejected | 217,8 | neu |
| 4 | FlowResourceLifetime.testInFlightSnapshotsCannotBeEvictedForBudgetAndFailureKeepsHistory | 115,5 | 121,7 |
| 5 | FlowResourceLifetime.testQuotaWriteFailureDoesNotTrimHistoryOrChangeState | 111,9 | 108,8 |
| 6 | FlowRegionSupport.testFullWidth4K500MatchesLegacyUnionWithoutLegacyWorkOverflow | 109,6 | 97,1 |
| 7 | FlowResourceLifetime.testRepeatedPaintAndEraseNoOpsPreserveBytesAndHistory | 87,0 | 81,2 |
| 8 | RealFlowGeometry.testWallpaper7SizedAssetsWithOffsetScaleRotationZoomPanAndNativeBacking | 71,6 | 68,1 |
| 9 | BoundedDirectionUndo.test99Then100Then101Then250ChangesKeepLast100ExactStates | 53,7 | 52,8 |
| 10 | FlowPreviewDecoupling.testLargeSyntheticStrokePhaseMeasurements | 41,2 | 38,2 |
| 11 | LibraryRestoreTransaction.testCrashMatrixEverySlotAndPreferenceWrite | 38,1 | 30,3 |
| 12 | FlowRegionSupport.testRepresentativePathsMatchFrozenLegacyBytes | 31,7 | 27,7 |
| 13 | Fog.testFogMaskBudgetCountsUniqueDecodedAssetsIncludingBlack | 31,0 | 31,5 |
| 14 | FlowResourceLifetime.testManyUndoRedoAndDiscardedRedoResourcesAreReleased | 29,4 | 26,2 |
| 15 | MaskEditing.testCopyOnWriteAggregateMaskBudgetRejectsWithoutAnyDocumentMutation | 29,3 | 21,3 |
| 16 | EditorInvalidInput.testSaveAndSaveAsAreRefusedWithoutAnyWriteInEveryInspector | 28,8 | neu |
| 17 | RealFlowGeometry.testLargeIdentityImageUsesOverlayWhenOptionalGPUPreviewIsOverBudget | 28,4 | 32,3 |
| 18 | BoundedDirectionUndo.testNewBranchReusesResourcesAndTrimmingPreservesChronologicalSuffix | 21,9 | 21,8 |
| 19 | BoundedDirectionUndo.testOtherUndoManagerAndRecentParameterActionAreUnaffected | 21,8 | 21,4 |
| 20 | BoundedDirectionUndo.test100AlternatingCanvasPaintEraseActionsShareResourcesAndSurviveCap | 21,7 | 24,4 |

Nr. 1 bis 6 brauchten zusammen 1435 s (23:55 Minuten).

### Nach Bereichen (30.11.)

| Bereich | Tests | Summe (s) | Anteil |
| --- | --- | --- | --- |
| Flow-Ressourcen und Undo | 17 | 1407 | 53 % |
| Flow, übrige | 78 | 375 | 14 % |
| Editor: ungültige Eingaben | 25 | 325 | 12 % |
| Übrige Wallpaper-Szenen (WSS) | 703 | 315 | 12 % |
| Editor, übrige | 155 | 85 | 3 % |
| Bibliothek, Backup, Restore | 141 | 81 | 3 % |
| Alles Weitere | 234 | 75 | 3 % |

### Vergleich mit dem 28.11.

- Alle Tests der Tabelle außer den beiden neuen waren schon vorher langsam. Bei
  den 33 gemeinsamen Tests über 5 s liegt das mittlere Verhältnis neu zu alt bei
  1,03.
- Seit `ecb07d8` kamen 238 Testmethoden hinzu. Die bis zum Abbruch gelaufenen
  neuen Tests kosteten 379 s, davon 325 s `WSSEditorInvalidInputTests`.
- 1273 Tests liefen in beiden Läufen: 2156 s damals, 2286 s am 30.11. (plus 6 %).
- Folgerung: Der Anstieg kommt vor allem aus zusätzlicher Testabdeckung und
  langsamerer Kompilierung, nicht aus Laufzeitregressionen. Einzelne Ausreißer
  (Nr. 11 und 15, bis 38 %) sind von Runner-Schwankung nicht zu trennen.
- Es fehlen weitere vollständige Logs. Das Log des grünen Laufs zu `3b08305` lag
  nicht vor. Der Lauf vom 28.11. hatte 7 Fehler.

## Die teuren Testfälle

Ein 15-s-Profil von `testInFlightSnapshots…` fand die unoptimiert übersetzte
Funktion `WSSVectorFieldAsset.validatedNeutrality()` in rund 10 800 von 11 000
Stichproben.

| 524 288 Texel (Testfeldgröße), M4 Max | ohne Optimierung (wie in CI) | mit `-O` |
| --- | --- | --- |
| `validatedNeutrality()`, ein Aufruf | 63 ms | 0,5 ms |
| Prüfschleife des Tests (`assertContents`) | 76 ms | 29 ms |

Gemessen mit einer Kopie beider Schleifen als Einzelprogramm. Die zwei lokalen
Gegenproben liefen in 57 s und 41 s (CI: 115 s und 87 s).

- Ein Performanceproblem im Produkt ist nicht belegt.
- Offen: Pro Feldänderung läuft die Prüfung mehrfach (grob 13-mal, aus der
  Laufzeit abgeschätzt). Ob Aufrufe entfallen könnten, wurde nicht untersucht.
- Das Profil deckt nur diesen einen Test ab. Die Übertragung auf die anderen
  Flow-Ressourcentests ist plausibel, nicht gemessen.

| Test | Was er absichert | Einordnung |
| --- | --- | --- |
| `testUniqueHistoryTrims…` | 250 verschiedene Felder, Budget-Kürzung, Undo/Redo, Neuöffnen | Fachlich begründeter Belastungstest |
| `testAlternatingRealCanvasStrokes…` | 80 echte Striche über das frühere 128-MiB-Limit hinaus | Anzahl folgt aus dem alten Limit |
| `testInFlightSnapshots…` | Laufende Speicher-Snapshots werden nie verdrängt | Nötig, baut zuerst 63 Generationen auf |
| `testQuotaWriteFailure…` | Schreibfehler beim Kürzen ändert nichts | Nötig, gleicher 63er-Aufbau |
| `testNoControlChanges…` | Keine Bedienung ändert bei ungültigem Entwurf das Dokument | Bewusst umfassend; feste Pausen von mindestens 90 ms je Aktion (Anteil nicht gemessen), lokal 144 s |
| `testFullWidth4K500…` | 4K-Pinselrechnung bytegleich zur eingefrorenen Altimplementierung | Aus dem Code gelesen: reine CPU-Schleifen im Debug-Build |

## Der fehlgeschlagene Dialogtest

`WSSEditorInvalidInputTests.testWarningDefaultsToCancelForReturnAndEscape`,
Zeile 77: `XCTUnwrap failed … "NSWindow" - Expected a warning sheet`.

**Ursache:** Der Test wartete nach dem Tastendruck nur, bis der Dialog vom
Fenster gelöst war, und dann pauschal 30 ms. `resolveChanges()` kann dann noch
laufen, und `windowShouldClose` verwirft eine weitere Schließanforderung still.
Lokal endete der Vorgang erst 19 bis 25 ms nach dem Lösen. Es ist kein
Produktfehler.

**Korrektur (Phase 2):** Der Test wartet nun wie der Helfer `press`, solange ein
Dialog am Fenster hängt oder `doc.isResolvingClose` wahr ist. Beide nutzen den
gemeinsamen Helfer `waitForDismissal()` (100 Abfragen im Abstand von 10 ms). Eine
neue Assertion meldet, wenn der Abschluss in dieser Zeit ausbleibt. Alle
bisherigen Prüfungen sind unverändert.

**Gegenprobe** mit vorübergehend verzögertem Abschluss (nicht im Quelltext
verblieben):

| Wartebedingung | Verzögerung | Ergebnis |
| --- | --- | --- |
| neu | 300 ms | 3 von 3 bestanden |
| alt (`a608d3c`) | 300 ms | 3 von 3 mit der CI-Meldung in Zeile 77 gescheitert |
| neu | 3000 ms (über der Grenze) | scheitert mit „close still resolving“ |

Die Gegenprobe belegt die Eignung der Korrektur. Dass genau diese Verzögerung auf
dem GitHub-Runner auftrat, ist sehr wahrscheinlich, aber nicht direkt belegt.
Welcher der beiden Durchgänge dort scheiterte, steht nicht im Log.

## Der letzte protokollierte Slime-Test

`WSSSlimeFlowDripTests.testFixtureRendersDeterministicallyWithStillPictureAndPresentation`
ist die letzte sichtbare Startmeldung. Daraus folgt kein Hänger.

- Das Log kommt in Blöcken von rund 16 KiB an. Der letzte Block endet um
  23:19:07, der Abbruch folgte um 23:22:08; ein angefangener Block ging verloren.
- Bis 23:19:07 entspricht die Summe der Testlaufzeiten (2664 s) der verstrichenen
  Zeit (2670 s). Dahinter fehlen 3 Minuten ohne Ausgabe.
- Lokal dauert der Test 0,2 s. `MetalPresentationProbe` ist begrenzt (1 s
  Sichtbarkeit, 3 s Absenden, 2 s GPU-Abschluss). Ohne
  `WUPSY_REQUIRE_METAL_PRESENTATION` endet eine fehlende Bestätigung
  normalerweise als `XCTSkip`. Die Offscreen-Renderschritte davor wurden nicht
  auf unbegrenzte Waits geprüft.
- Offen bleibt, welcher Test in den letzten 3 Minuten lief.

## Compilerwarnungen im CI-Log

22 Warnstellen, alle in Testdateien.

| Priorität | Warnung | Stellen |
| --- | --- | --- |
| 1 | Main-Actor-Isolation (im Swift-6-Sprachmodus ein Fehler) | 7 (SlimeDepth, SlimeFlowPerspective, SharedPathEditing) |
| 2 | veraltetes `accessibilitySetValue(_:forAttribute:)` | 5 (EditorInvalidInput) |
| 3 | `Selector("…")` statt `#selector` | 10 (EditorInvalidInput) |

Ein lokaler Testbau auf `a608d3c` meldet außerdem eine Main-Actor-Warnung in
`WSSEditorKeyboardMoveTests.swift:68`.

Nachtrag vom 1. Dezember 2026: Der Testbau der
[Kompatibilitätsprüfung](../../CONTRIBUTING.md#compiler-compatibility-check) auf
`23d3c44` (VM, Swift 6.3.3) meldet 28 Warnstellen, alle in Testdateien. Das sind
die 22 Stellen oben, die Stelle in `WSSEditorKeyboardMoveTests.swift` und fünf
zusätzlich erfasste Stellen für die spätere Warnungsbereinigung:

| Datei | Zeile | Warnung |
| --- | --- | --- |
| `WSSEditorLayerListPresentationTests.swift` | 227 | veraltetes `accessibilitySetValue(_:forAttribute:)` |
| `WSSEditorLayerOrderTests.swift` | 205 | veraltetes `accessibilitySetValue(_:forAttribute:)` |
| `WSSEditorLayerOrderTests.swift` | 223, 234, 238 | `Selector("…")` statt `#selector` |

Stand der Bereinigung (1. Dezember 2026, Mac Studio, Swift 6.4.2): 21 der 28
Stellen sind beseitigt. Die sieben Aufrufe von
`accessibilitySetValue(_:forAttribute:)` sind in einem gemeinsamen Testhelfer
zusammengefasst. Damit bleibt eine bewusst akzeptierte Warnung, siehe
[Compiler warnings](../../CONTRIBUTING.md#compiler-warnings).

## Workflow und Zeitlimit

Geschätzter Bedarf eines vollständigen Laufs: 63 bis 67 Minuten (13 Minuten bis
Teststart, rund 50 Minuten Tests). Grundlage: 2664 s gelaufen, für die 582
fehlenden Methoden etwa 144 s (424 mit Messwert vom 28.11.) und geschätzt 160 s
(158 neue). `a608d3c` hat netto 31 Testmethoden mehr als `0c86ac3`.

Entschieden: 90 Minuten (rund 38 % Reserve), alle übrigen Einstellungen
unverändert. 120 Minuten würden einen echten Hänger sehr spät abbrechen.

- Ein eigener DMG-Job gäbe jedem Teil ein eigenes Limit, verkürzt aber die
  Rechenzeit nicht.
- Ein Cache spart höchstens Teile der Kompilierung; sein Nutzen ist ungeprüft.
- `--parallel` auf einem Rechner ist nicht empfohlen: Tests teilen Fenster, Fokus,
  UserDefaults, LaunchServices und GPU.
- Getrennte Runner bräuchten mehr Runner-Minuten und eine geprüfte, vollständige
  Zuordnung aller Testklassen.
- Vor einem Release bleibt der vollständige Lauf aller Tests Pflicht.

## Optimierungen und Reihenfolge

Noch offen, jeweils als eigene Phase. Geschätzte Werte sind nicht gemessen.

| Vorschlag | Nutzen | Aufwand | Risiko und Bedingung |
| --- | --- | --- | --- |
| Messversuch: optimierter Testbuild ([Phase 3.1](#phase-31-machbarkeit-eines-optimierten-testbuilds)) | geschätzt 15 bis 25 Minuten | Phase 3.2: rund 45 Minuten | Nicht mit reinem `-O`, sondern mit `-assert-config Debug`; ändert das Zeitverhalten |
| `validatedNeutrality()` auch unoptimiert schnell, abhängig vom Versuch | geschätzt mehrere bis über 10 Minuten | klein bis mittel | Produktcode; gleiche Prüfungen und Meldungen, Vergleichstest |
| `assertContents` vergleicht das ganze Datenfeld bytegenau | geschätzt unter 30 s | sehr klein | sehr gering |
| Feste Pausen in den Tests für ungültige Eingaben messen und ersetzen | unbekannt | mittel | neue Wettläufe möglich; nach jeder Aktion weiter prüfen |
| Öffentlichen Ersatz für die eine akzeptierte Accessibility-Warnung übernehmen, falls verfügbar | keine Laufzeit | klein | gering |
| CI-Zeitlimit nach belegter Beschleunigung neu bewerten | | sehr klein | |

Nicht empfohlen: weniger Striche oder Generationen, Tests überspringen oder den
63er-Aufbau zweier Tests zusammenlegen.

## Phase 3.1: Machbarkeit eines optimierten Testbuilds

Stand: 1. Dezember 2026, `4e230f3`, Mac Studio, Swift 6.4.2 (Xcode 27.2). Noch
keine Änderung an Build, CI, Produkt- oder Testcode. Die Auswertung steht aus.

### Ergebnis

- Reines `-O` ist nicht vertretbar: Es entfernt `assert`, `assertionFailure` und
  die Debug-Prüfungen der Standardbibliothek, darunter die Grenzprüfungen der
  `Unsafe…BufferPointer`.
- `-O` zusammen mit `-assert-config Debug` behält alle geprüften
  Laufzeitprüfungen. Diese Variante ist für Phase 3.2 empfohlen.
- Der Wupsy-Testbau gelingt mit beiden Varianten. Wupsy-Tests wurden nicht
  ausgeführt; Beschleunigung und gleiche Testergebnisse sind nicht belegt.

### Aktivierung und tatsächliche Compilerargumente

```sh
swift test --build-system swiftbuild --jobs 2 \
  -Xswiftc -O -Xswiftc -assert-config -Xswiftc Debug
```

Die Versuche nutzten `swift build --build-tests -v` mit eigenem `--scratch-path`
außerhalb des Projekts. Der Treiberaufruf enthält weiterhin `-Onone`; das
angehängte `-O` steht dahinter. Maßgeblich ist der Frontend-Aufruf, ermittelt
mit dem protokollierten Treiberaufruf plus `-###`:

| Argument | Debug bisher | mit `-O` | mit `-O -assert-config Debug` |
| --- | --- | --- | --- |
| Optimierung | `-Onone` | `-O` | `-O` |
| `DEBUG` | ja | ja | ja |
| `-enable-testing` | ja | ja | ja |
| `-assert-config Debug` | nein | nein | ja |
| `-enable-anonymous-context-mangled-names` | ja | nein | nein |

- Die Module `Wupsy` und `WupsyTests` erhalten dieselben Argumente. Es bleibt bei
  der Debug-Konfiguration ohne Whole-Module-Optimierung, Sprachmodus 5.
- Die entfallene Mangled-Names-Option dient dem Debugger, nicht den Tests.
- `-assert-config` führt `swiftc` nur unter `-help-hidden`. Es ist keine
  zugesicherte Schnittstelle und muss bei Toolchain-Wechseln geprüft werden.
- Getrennte Optimierung ist über `swiftSettings: [.unsafeFlags(["-O"])]` am
  Produktziel möglich (am Probepaket belegt: Produkt optimiert, Tests nicht,
  `@testable import` funktioniert). Nicht empfohlen: dauerhafte Änderung an
  `Package.swift` für alle Debug-Builds, und Testschleifen wie `assertContents`
  oder die eingefrorene Altimplementierung blieben langsam.
- Swift 6.3.3: nicht geprüft (VM in dieser Phase ausgeschlossen).

### Gegenproben

Eigenes kleines Paket und Einzelprogramme außerhalb des Projekts.

| Prüfung | `-Onone` | `-O` | `-O -assert-config Debug` |
| --- | --- | --- | --- |
| `assert`, `assertionFailure` | Abbruch | **entfällt** | Abbruch |
| Nebenwirkung in `assert(…)` | ausgeführt | **entfällt** | ausgeführt |
| `precondition`, `preconditionFailure` | Abbruch mit Meldung | Abbruch **ohne Meldung** | Abbruch mit Meldung |
| `fatalError` | Abbruch mit Meldung | gleich | gleich |
| `Unsafe(Mutable)(Raw)BufferPointer` außerhalb der Grenzen: Lesen, Schreiben, `loadUnaligned`, `storeBytes`, `copyMemory`, negative Länge | Abbruch | **läuft still weiter** | Abbruch |
| Überlauf, Array-Index, Force-Unwrap, Division durch 0, Konvertierung | Abbruch | Abbruch | Abbruch |
| `assumeIsolated` außerhalb des Main Actors | Abbruch | Abbruch | Abbruch |
| Exklusivitätsverletzung | Abbruch | Abbruch | Abbruch |
| `#if DEBUG` in Produkt- und Testmodul | enthalten | enthalten | enthalten |
| `@testable import` | funktioniert | funktioniert | funktioniert |
| Absichtlich falsche XCTest-Erwartungen (`XCTAssert`, `Equal`, `True`, `Nil`, `ThrowsError`, `XCTFail`, `XCTUnwrap`) | 7 Fehler | 7 Fehler | 7 Fehler |

Die Schleife von `validatedNeutrality()` (524 288 Texel, als Einzelprogramm
kopiert) brauchte 57 ms mit `-Onone`, 0,96 ms mit `-O` und 0,78 ms mit
`-O -assert-config Debug`. Die zusätzlichen Prüfungen kosten hier also keinen
messbaren Vorteil. Das ist kein Messwert für die Testsuite.

### Fundstellen in Wupsy

| Konstrukt | Fundstelle | Auswirkung |
| --- | --- | --- |
| `assert` (einzige Stelle in Produkt und Tests) | `WSSMusicNotesRenderer.swift:200`, `encode`: `assert(path == nil)` | Ohne Nebenwirkung. Mit reinem `-O` würde ein unvorbereiteter Pfad still ohne Pfad gezeichnet. |
| Unsafe-Zugriffe | `loadUnaligned`/`storeBytes`/`bindMemory`/`copyMemory` in `WSSVectorFieldAsset`, `WSSVectorFieldPaint`, `WSSVectorFieldFile`, `WSSFlowRegion`, `WSSDirectionArea`, `WSSDirectionCanvasSession`, `WSSStaticResources`, `WSSSlimeFlowRenderer`; `LibraryBackupIO`; dazu viele `withUnsafe…`-Blöcke in Produkt und Tests | Mit reinem `-O` blieben Grenzfehler unentdeckt. |
| `precondition`, `preconditionFailure` | `WSSImageImport.swift:249`, `WSSStormParameters.swift:51`, `WSSSlimeLayer.swift:542`; Test-Fixture in `WSSImageTestAccess` | Bleiben wirksam. |
| `fatalError` | nicht unterstützte Initialisierer; Test-Fixture in `WSSEditorEffectReorderTests` | Bleiben wirksam. |
| `MainActor.assumeIsolated` | Beobachter- und Timer-Rückrufe in Produkt und Tests | Bleiben wirksam. |
| `#if DEBUG` (einzige Stelle) | `WupsyStartup.swift`, `WupsyEntry.main`: Slime-Vorschau | Bleibt enthalten. |

`-Ounchecked` kommt nicht vor und wurde nicht verwendet. Metal-Shader und die
Systembibliothek `CArchive` sind von den Swift-Optionen nicht betroffen.

### Bewertung

**A, unverändert wirksam:** XCTest-Assertions, `fatalError`, `precondition`
(Abbruch), Sprachprüfungen wie Überlauf und Array-Grenzen, Exklusivität,
`assumeIsolated`, `DEBUG`, `@testable import`.

**B, verändert ohne erkennbare Auswirkung:** entfallene Mangled-Names-Option,
knappere Backtraces (erwartet, nicht geprüft). Nur bei reinem `-O`: fehlende
`precondition`-Meldung (nur Diagnose).

**C, mit Auswirkung auf die Aussagekraft, nur bei reinem `-O`:** entfallendes
`assert` und entfallende Unsafe-Grenzprüfungen. Lösung: `-assert-config Debug`
(am Probepaket belegt). Für die empfohlene Variante ist keine Auswirkung der
Kategorie C nachgewiesen.

**D, ungeklärt, auch bei der empfohlenen Variante:**

| Punkt | Weitere Untersuchung |
| --- | --- |
| Anderes Zeitverhalten kann Wettläufe verdecken oder zeigen. Beispiel: `UpdateCheckTests.testDisabledAndShutdownSuppressLateAutomaticResults` prüft nach 20 `Task.yield()`, dass nichts erschienen ist, und kann bei zu spätem Ergebnis leer bestehen (auch heute). | Betroffene Klassen mehrfach in beiden Varianten; solche Negativprüfungen einzeln ansehen. |
| Objekte dürfen optimiert früher freigegeben werden. Lecks werden dadurch nicht verdeckt (kein Zyklus löst sich), `XCTAssertNotNil` auf `weak` kann sichtbar scheitern, etwa in `testResourcesReleaseAfterCompletedFrames`. | Lebensdauertests in beiden Varianten. |
| Bytegleiche Vergleiche (Gleitkomma, SIMD, Altimplementierung, feste Referenzwerte). Eine kleine Gleitkommaprobe war bitgleich, das belegt Wupsy nicht. | Vergleichstests in beiden Varianten. |
| `swiftbuild` mit Swift 6.3.3 auf CI und VM | Spätere Kompatibilitätsprüfung. |
| Gleiche Testzahl, Übersprünge und Ergebnisse der ganzen Suite | Nach Phase 3.2 ein vollständiger Vergleich vor jeder CI-Änderung. |
| Die geprüfte Maschinencodefassung ist nicht mehr die unoptimierte. Sie liegt näher am Release-Build, ersetzt ihn aber nicht. | Entscheidung, ob zusätzlich unoptimiert getestet werden soll. |

Gleiche Testergebnisse allein belegen keine unveränderte Aussagekraft. Als
Schutz bietet sich für eine spätere Umsetzung ein kleiner Test an, der fehlschlägt,
wenn `assert` nicht ausgewertet wird.

### Vorschlag für Phase 3.2

Empfehlung: durchführen, nur mit `-O -assert-config Debug`. Je Variante ein
eigener `--scratch-path`, derselbe Rechner ohne andere Last.

1. **Kompilierung:** je ein sauberer Testbau, getrennt von der Ausführung.
2. **Rechenintensiv** (`swift test --skip-build --filter`, je zwei Läufe):
   `testInFlightSnapshotsCannotBeEvictedForBudgetAndFailureKeepsHistory`
   (steht für Ressourcenlebensdauer, Undo und `validatedNeutrality()`),
   `testFullWidth4K500MatchesLegacyUnionWithoutLegacyWorkOverflow`,
   `testRepresentativePathsMatchFrozenLegacyBytes`,
   `test99Then100Then101Then250ChangesKeepLast100ExactStates`.
3. **Canvas-Striche** (je ein Lauf):
   `testAlternatingRealCanvasStrokesBeyondFormerGenerationQuota`.
4. **Wartezeit und UI** (getrennt, je ein Lauf):
   `testNoControlChangesTheDocumentWhileADraftIsRejected`. Erwartet wird wenig
   Gewinn. Es öffnet Fenster.
5. **Aussagekraft** (je Variante): `UpdateCheckTests`, die Lebensdauertests,
   die Music-Notes-Rendertests und `WSSFlowRegionSupportTests`.

Zeitbudget: 45 Minuten. Abbruchkriterium: Rechenintensive Tests werden nicht
mindestens doppelt so schnell, oder ein Ergebnis weicht ab. Erst danach über den
vollständigen Vergleichslauf entscheiden.

## Phase 3.2: Vergleichsmessungen

Stand: 1. Dezember 2026, `4e230f3` (nur Dokumentation geändert), Mac Studio,
Swift 6.4.2. Freigegeben mit 45 Minuten. Die Auswertung steht aus.

### Ergebnis

- Die vier rechenintensiven Tests liefen mit B 3,2-mal so schnell, der
  Canvas-Belastungstest 17-mal. Der UI-Test wurde nicht schneller.
- Alle ausgeführten Tests bestanden in A und B, ohne Übersprünge.
- Die Testkompilierung dauerte mit B 2,7-mal so lang. Das zehrt einen Teil der
  Ersparnis auf.
- Empfehlung: Phase 3.3 als vollständiger Vergleich, noch keine CI-Änderung.

### Aufbau

- A: `--build-system swiftbuild --jobs 2`. B: zusätzlich
  `-Xswiftc -O -Xswiftc -assert-config -Xswiftc Debug`.
- Je ein leeres Scratch-Verzeichnis außerhalb des Projekts,
  `swift build --build-tests -v`, danach `swift test --skip-build`. Nacheinander,
  keine parallelen Läufe.
- Frontend-Argumente für `Wupsy` und `WupsyTests`: A `-Onone`, `DEBUG`,
  `-enable-testing`; B `-O`, `DEBUG`, `-enable-testing`, `-assert-config Debug`.
  Die Wirkung von `-assert-config Debug` selbst ist am Probepaket aus Phase 3.1
  belegt, nicht innerhalb von Wupsy ausgelöst.
- Der Rechner war nicht lastfrei (Lastmittel rund 3 bis 4 bei 14 Kernen).
- Der erste Testlauf wurde vom Berechtigungsfilter abgelehnt und lief erst nach
  ausdrücklicher Freigabe.

### Kompilierung (gemessen, je ein Lauf)

| | A | B |
| --- | --- | --- |
| Gesamtdauer | 85,8 s | 235,2 s (plus 149 s, Faktor 2,7) |
| Fehler | 0 | 0 |
| Warnungen | 1, die bekannte Accessibility-Warnung | dieselbe 1 |

### Rechenintensive Tests (gemessen, Sekunden)

Ersparnis und Faktor aus den Mittelwerten. Alle Läufe bestanden.

| Test | A 1 / 2 | B 1 / 2 | Ersparnis | Faktor | Besonderheit |
| --- | --- | --- | --- | --- | --- |
| `testInFlightSnapshots…` | 54,6 / 54,6 | 10,9 / 10,9 | 43,7 | 5,0 | |
| `testFullWidth4K500…` | 46,3 / 46,0 | 1,38 / 1,38 | 44,7 | 33 | Neu- und Altrechnung optimiert |
| `testRepresentativePaths…` | 17,5 / 17,7 | 0,28 / 0,28 | 17,3 | 64 | dito |
| `test99Then100Then101Then250…` | 35,2 / 34,5 | 34,9 / 35,2 | keine | 1,0 | Ursache nicht untersucht |
| **Summe der vier** | 153,5 / 152,8 | 47,4 / 47,8 | 105,5 | 3,2 | Kriterium „mindestens 2“ erfüllt |

### Canvas und UI (gemessen, je ein Lauf, Sekunden)

| Test | A | B | Ersparnis | Faktor | Ergebnis |
| --- | --- | --- | --- | --- | --- |
| `testAlternatingRealCanvasStrokes…` | 176,6 | 10,5 | 166,1 | 17 | beide bestanden |
| `testNoControlChanges…` (UI) | 145,2 | 144,0 | 1,2 | 1,0 | beide bestanden; wartezeitgeprägt |

### Kontrollklassen (gemessen, je ein Lauf)

139 Tests, in A und B alle bestanden, keine Übersprünge, gleiche Testliste:
126,1 s gegen 20,2 s. Kein Test war in B mehr als 0,3 s langsamer.

| Klasse | Tests | A (s) | B (s) |
| --- | --- | --- | --- |
| `WSSFlowRegionSupportTests` | 5 | 74,1 | 2,1 |
| `WSSFlowPreviewDecouplingTests` | 13 | 28,1 | 7,6 |
| `WSSFlowResourceLifetimeTests` (zwei Freigabetests) | 2 | 13,5 | 2,9 |
| `WSSPreviewPresentationTests` | 9 | 3,5 | 2,5 |
| `WSSPreviewTests` | 6 | 1,8 | 1,8 |
| `UpdateCheckTests` | 17 | 0,8 | 0,8 |
| Sieben Music-Notes-Klassen | 55 | 2,7 | 1,6 |
| `WallpaperApplyTests`, Milky Way, Shooting Star, ein Starfield-Test | 32 | 1,6 | 0,9 |

Einzelwerte aller 139 Tests: `control-compare.log` (Name, A, B). Größte Gewinne:
`testFullWidth4K500…` 46,0 auf 1,4 s, `testLargeSyntheticStrokePhaseMeasurements`
18,0 auf 1,2 s, `testRepresentativePaths…` 17,5 auf 0,3 s,
`testManyUndoRedo…` 11,2 auf 2,3 s,
`testGeometryMemoryPointStampAndActualWorkLimits…` 9,7 auf 0,3 s.

### Testaussagekraft

- **Zeitverhalten:** In `testLargeSyntheticStrokePhaseMeasurements` sinkt die
  gemessene Zeit bis zur Eingabebereitschaft von 1963 auf 78 ms. Überlappungen
  zwischen Strich und laufender Vorschau, die nur durch Langsamkeit entstehen,
  treten in B seltener auf. Beim kleinen Messfall waren `adoption` und
  `validation` in B höher (13,9 zu 18,1 und 5,8 zu 8,8 ms, Einzelwerte, Ursache
  nicht untersucht).
- **Objektlebensdauer:** Die ausgeführten `weak`- und Freigabeprüfungen
  bestanden in beiden Varianten.
- **Bytevergleiche:** Die Flow-Region- und Ressourcenvergleiche bestanden. Sie
  vergleichen innerhalb eines Testlaufs; A- und B-Ausgaben wurden nicht direkt
  gegeneinander verglichen.
- **Gleitkomma, SIMD, Renderer:** Keine Abweichung in den ausgeführten Tests.
  Ein direkter Bild- oder Datenvergleich A gegen B fehlt.
- **Negativprüfung mit 20 `Task.yield()`**
  (`testDisabledAndShutdownSuppressLateAutomaticResults`): besteht in A und B.
  Gegenprobe an einer temporären Kopie, in der beide Schutzabfragen des
  `UpdateCheckCoordinator` gegen verspätete Ergebnisse entfernt waren: Der Test
  scheiterte in A und in B an der Prüfung nach den 20 Yields (Zeile 337). Er
  erkennt diesen Fehler also in beiden Varianten. Je ein Lauf; auf einem
  langsameren oder ausgelasteten Rechner ist das nicht belegt. Die Kopie ist
  entfernt.

Gleiche Ergebnisse belegen keine unveränderte Aussagekraft der ganzen Suite.

### Mögliche CI-Ersparnis (Hochrechnung, nicht gemessen)

Bezug: grüner Lauf, 69 Minuten, 3450 s Testausführung. Einzelzeiten stammen aus
der Tabelle des Laufs vom 30.11. Die lokalen Faktoren werden unverändert auf den
Runner übertragen, was nicht belegt ist.

| Anteil | Grundlage | Testzeit |
| --- | --- | --- |
| Vier lokal gemessene Tests (Canvas, In-Flight, 4K, Pfade; CI 653 s) | gemessene Faktoren | rund 10 Minuten weniger |
| Weitere Flow-Ressourcentests (`testUniqueHistory…`, `testQuotaWrite…`, `testRepeatedPaint…`; CI 683 s) | Annahme Faktor 4 bis 5 | rund 8,5 bis 9 Minuten weniger |
| Übrige rechenlastige Tests | grobe Annahme | 0 bis 5 Minuten weniger |
| Testkompilierung | Faktor 2,7 auf 271 s | rund 8 Minuten mehr |

- Vorsichtige Untergrenze netto: rund **2 Minuten** (nur gemessene Tests).
- Plausibler Bereich netto: rund **10 bis 15 Minuten**, also etwa 55 bis 60 statt
  69 Minuten.
- Größte Unsicherheit: Kompilierfaktor auf dem Runner mit weniger Kernen und die
  nicht gemessenen Flow-Ressourcentests.

### Verbleibende Risiken

- Vollständige Suite in B nicht ausgeführt: gleiche Testzahl, Übersprünge und
  Ergebnisse sind offen.
- Swift 6.3.3 (CI, VM) nicht geprüft. `-assert-config` ist keine zugesicherte
  Schnittstelle.
- Wettläufe, die nur ohne Optimierung oder nur mit Optimierung auftreten.
- Messungen: ein Rechner, Kompilierung und die meisten Tests nur einmal.

### Empfehlungen

- **Phase 3.3: ja**, in dieser Reihenfolge: vollständiger lokaler Vergleich A
  gegen B (Testzahl, Übersprünge, Ergebnisse, Zeiten), Testbau mit B unter Swift
  6.3.3 auf der VM, erst danach Entscheidung über eine CI-Änderung. Ein kleiner
  Test, der fehlschlägt, wenn `assert` nicht ausgewertet wird, sollte Teil einer
  Umsetzung sein.
- **`validatedNeutrality()` separat optimieren: zurückstellen.** Mit B entfällt
  der Anlass für die Tests. Sinnvoll bleibt es nur, falls B verworfen wird.

### Daten und Protokolle

`dist-diagnostics/ci-phase-3-2/` (`summary.log`, `build-*.log`, `test-*.log`,
`frontend-args-*.log`, `control-compare.log`, `mutation*.log`), Skripte
`dist/ci-phase-3-2/`. Beides lokal und nicht versioniert. Die Testprogramme liegen
im temporären Sitzungsverzeichnis.

## Phase 3.3 A: Vollständiger lokaler Testvergleich

Stand: 1. Dezember 2026, Mac Studio, Swift 6.4.2. Die Auswertung steht aus.

### Ergebnis

- Die vollständige Suite lief in A und B mit identischer Testliste: 1966 Tests,
  14 übersprungen, 0 Fehler. Namen, Ergebnisse und Übersprünge stimmen überein.
- Laufzeit: A 1895 s (31,6 Minuten), B 789 s (13,2 Minuten). Ersparnis 1106 s
  (18,4 Minuten), Faktor 2,4. Die längere Kompilierung (plus 149 s) ist
  eingerechnet noch 16 Minuten netto.
- Direkter A/B-Vergleich: 155 von 157 Capture-Dateien (211 MB) und alle 54
  Flow-Datendateien (31 MB) sind bytegleich. Die zwei abweichenden Dateien sind
  Zeitdiagnosen.
- Empfehlung: Phase 3.3 B, siehe unten.

### Aufbau und Quellstand

- Quellstand `4e230f3`, nur `PROJECT.md` und die CI-Analyse sind geändert.
- Die Testprogramme aus Phase 3.2 wurden wiederverwendet. Belegt: gleiche
  SHA-256 vor und nach den Läufen, Bauzeit vor der UpdateCheck-Gegenprobe, deren
  Kopie und Builds eigene Verzeichnisse hatten und gelöscht sind, kein Verweis auf
  sie in den Binärdateien. Argumente wie in Phase 3.2: A `-Onone`, B `-O` mit
  `-assert-config Debug`, beide `DEBUG` und `-enable-testing`.
- `swift test --skip-build --build-system swiftbuild --jobs 2`, ohne Filter,
  nacheinander, mit `caffeinate`, ohne `WUPSY_REQUIRE_METAL_PRESENTATION`
  (wie CI und Phase 3.2).
- Der Rechner war nicht frei: Eine laufende Wupsy-Entwicklungs-App und Steam
  liefen in beiden Läufen mit.

### Ergebnisvergleich

| | A | B |
| --- | --- | --- |
| Ausgeführt | 1966 (1967 Ergebniszeilen, ein Test startet einen Unterlauf) | gleich |
| Bestanden / übersprungen / fehlgeschlagen | 1953 / 14 / 0 | 1953 / 14 / 0 |
| Gesamtlaufzeit | 1895 s | 789 s |
| Kompilierung (Phase 3.2) | 86 s | 235 s |

- Alle Namen sind in beiden Läufen vorhanden, kein Ergebnis weicht ab.
- Die 14 Übersprünge sind in A und B dieselben: 3 mit „Needs on-screen Metal
  presentation“ (`PresentationPreconditionTests.testWindowConditionsOnScreen`,
  `WSSDesktopPauseTests.testCoveredDesktopPauseFreezesTheCurrentState`,
  `WSSPreviewResumeImageTests.testResumeKeepsAnImageOnScreenInBothPreviewSizes`)
  und 11 optionale Diagnosetests, die eine Umgebungsvariable brauchen
  (`AMBIENT_…`, `WUPSY_…`). In der CI waren es 22.
- Kein Test war in B mehr als 1 s langsamer. 166 Tests brauchten in A mindestens
  1 s, der mittlere Faktor liegt bei 1,8. 70 davon wurden kaum schneller
  (Faktor unter 1,2).

### Laufzeiten

Sekunden, A gegen B. Alle Einzelzeiten: `compare-all.tsv`.

| Klasse | Tests | A | B |
| --- | --- | --- | --- |
| `WSSFlowResourceLifetimeTests` | 11 | 561,5 | 82,3 |
| `WSSSlimeFlowScheduleTests` | 17 | 187,4 | 1,7 |
| `WSSFlowRegionSupportTests` | 5 | 73,6 | 2,0 |
| `WSSEditorLimitTests` | 7 | 63,9 | 7,1 |
| `WSSRealFlowGeometryTests` | 2 | 43,9 | 4,1 |
| `WSSEditorInvalidInputTests` (UI) | 25 | 218,8 | 211,3 |
| `LibraryRestoreTransactionTests` | 18 | 154,6 | 144,7 |
| `WSSBoundedDirectionUndoTests` | 6 | 106,2 | 103,5 |

Auffällig:
- Größte Gewinne: `testMetalSegmentsAppearAndVanishWithinOverlapsWithoutJumps`
  184 auf 0,8 s, `testUniqueHistory…` 219 auf 44 s,
  `testAlternatingRealCanvasStrokes…` 174 auf 10 s,
  `testScalarMaskBudgetsOfFogCloudsAndRipple` 60 auf 6,5 s.
- Ohne Gewinn: der UI-Test `testNoControlChanges…` (140 s), der Absturzmatrix-Test
  der Bibliothek (98 auf 91 s) und die Undo-Tests. Sie sind wartezeit- oder
  ablaufgeprägt. Die Ursache wurde nicht untersucht.
- In B bleiben 789 s. 15 Tests über 10 s machen davon 456 s aus (in A 894 s).

### Direkte A/B-Datenvergleiche

Ohne Codeänderung über die vorhandenen Capture-Hooks der Tests
(`AMBIENT_…`, `WUPSY_…`), je Variante in eigene Ordner geschrieben und
Datei für Datei verglichen. 152 Tests liefen, in A und B mit demselben Ergebnis.

| Gruppe | Dateien | Ergebnis |
| --- | --- | --- |
| GPU-Frames der Flow-/Ripple-/Rain-Fixtures (`testCrossRevisionFrames`, Hashes) | 1 | identisch |
| Rohe Renderbilder: Flow, Ripple, Ripple-Kette, Clouds, Storm, Slime (48), Trail, Milky Way, Qualitätsbilder | 154 | bytegleich |
| `rain.png`, `storm.png` (zweiter Lauf mit Dateipfad, weil der erste Lauf einen Ordner übergab) | 2 | bytegleich |
| Zeitdiagnosen `flow/performance.json`, `trail/trail.json` | 2 | verschieden (GPU-Zeiten, Schlüsselreihenfolge) |

Außerdem ein Export in einer temporären Kopie außerhalb des Projekts: 27 Pinsel-
und Pfadschritte (drei Durchmesser, drei Operationen, drei Pfade) auf einem
Flow-Vektorfeld und einer Flow-Region mit `WSSVectorFieldPaint.paint` und
`WSSFlowRegion.painted`. Alle 54 Ausgabedateien (31 MB) sind in A und B
bytegleich. Die Schritte ergeben 27 verschiedene Vektor- und 16 verschiedene
Regionszustände, der Vergleich ist also nicht leer. Das Testprogramm steht als
`ABFlowExportTests.swift.txt` in den Daten. Die Kopie ist entfernt.

Grenzen: Der Vergleich deckt diese Fixtures und Eingaben ab, nicht jede
Rechnung der Suite. Gleitkomma und SIMD sind darüber nur indirekt belegt.

### Aktualisierte CI-Hochrechnung (nicht gemessen)

Bezug: grüner Lauf, 69 Minuten, 3450 s Testausführung, 271 s Testkompilierung.

| Annahme | Testzeit B | Kompilierung | netto |
| --- | --- | --- | --- |
| Untergrenze: Runner so schnell wie der Mac, Ersparnis 1106 s | minus 18,4 Minuten | plus 7,8 Minuten | **minus rund 11 Minuten** |
| Verhältnis des Gesamtlaufs übertragen (CI 3450 s zu lokal 1895 s, Faktor 1,8) | minus 33,5 Minuten | plus 7,8 Minuten | **minus rund 26 Minuten** |

Der Kompilierzuschlag überträgt den lokalen Faktor 2,7 (271 auf rund 740 s) und
ist auf dem Runner nicht geprüft. Damit lägen die 69 Minuten bei **rund 43 bis 58
Minuten**. Die frühere Schätzung (10 bis 15 Minuten) war vorsichtiger, weil nur
vier Tests und zwei Klassen gemessen waren. Das Zeitlimit von 90 Minuten bliebe
auch bei einer langsamen Kompilierung eingehalten.

### Verbleibende Risiken

- Swift 6.3.3 (CI) ist nicht geprüft. `-assert-config` ist keine zugesicherte
  Schnittstelle.
- Je ein Lauf pro Variante. Wettläufe, die selten auftreten, sind damit nicht
  ausgeschlossen. Die Wartezeit-Tests sind nicht schneller geworden und damit
  unkritisch, aber nicht belegt gleich.
- Drei Tests mit Metal-Präsentation wurden in beiden Läufen übersprungen. Ein
  Lauf mit `WUPSY_REQUIRE_METAL_PRESENTATION=1` für die betroffenen Klassen in B
  steht aus. Die 11 optionalen Diagnosetests liefen nicht.
- Der Datenvergleich deckt ausgewählte Fixtures ab. Er ist ein starker Hinweis,
  kein Beweis für alle Rechnungen.
- Die Kompilierzeit auf dem GitHub-Runner ist nur hochgerechnet.
- Der Rechner war durch Steam und eine Wupsy-App nicht lastfrei.

### Empfehlung

- **Phase 3.3 B: ja.** Vorschlag: Testbau mit B unter Swift 6.3.3 auf der VM und
  ein Stichprobenlauf (die Klassen mit den größten Gewinnen, UpdateCheck,
  Lebensdauertests) ohne Abweichung zu A; ein kleiner Test, der fehlschlägt, wenn
  `assert` nicht ausgewertet wird; strenger Lauf der drei Präsentationstests.
  Erst danach über die CI-Änderung (`ci.yml`) entscheiden. Die CI ist der einzige
  Weg, die Kompilierzeit auf dem Runner zu messen.
- **`validatedNeutrality()` separat optimieren: weiter zurückstellen.** Mit B
  fallen die langsamen Flow-Tests stark; der Anlass entfällt, falls B übernommen
  wird.

### Daten und Protokolle

`dist/ci-optimized-test-build/phase-3-3a/` (lokal, ignoriert, 464 MB;
Sammelordner siehe Phase 3.3 B): `run-A.log`, `run-B.log`,
`compare-all.tsv`, `skips.json`, `environment-*.log`, `binaries-before.log`,
`capture-A`, `capture-B` samt Protokollen, `flowexport-A`, `flowexport-B`,
`ab-*.log`, Skripte `compare.py`, `capture.sh`, `ABFlowExportTests.swift.txt`.
Phase 3.2: `phase-3-2-logs` und `phase-3-2-scripts` im Sammelordner.

## Phase 3.3 B: Swift 6.3.3, Schutztest und strenge Metal-Prüfung

Stand: 1. Dezember 2026, freigegeben mit 45 Minuten. Die Auswertung steht aus.

### Ergebnis

- Unter Swift 6.3.3 (VM) kompilieren beide Varianten ohne Fehler. B braucht 2,7-mal
  so lange wie A, wie auf dem Mac.
- Alle Gegenproben aus Phase 3.1 liefern unter 6.3.3 dieselben Ergebnisse wie
  unter 6.4.2: Reines `-O` entfernt `assert` und die Unsafe-Grenzprüfungen,
  `-O -assert-config Debug` behält sie.
- VM-Stichprobe: 117 Tests, in A und B gleiche Ergebnisse und derselbe eine
  Übersprung, 662 s gegen 83 s (Faktor 8,0).
- Die drei übersprungenen Präsentationstests bestehen streng
  (`WUPSY_REQUIRE_METAL_PRESENTATION=1`) in A und B.
- Der Schutztest-Prototyp besteht in A und B und scheitert bei reinem `-O`.
- Empfehlung: Phase 3.3 C (dauerhafte Umsetzung), siehe unten.

### Quellstand und Toolchains

- Quellstand `4e230f3`, geändert nur `PROJECT.md` und diese Analyse. Prüfsumme
  über alle von Git verwalteten Dateien auf Mac und VM gleich
  (`433db824…`), ebenso die Liste der Dateien in `Sources`, `Tests` und
  `Package.swift`.
- VM: macOS 26.6.2, Xcode 26.6, Swift 6.3.3 (`swiftlang-6.3.3.1.3`), 10 Kerne, 8 GB.
  Mac Studio: Xcode 27.2, Swift 6.4.2.
- Die frühere VM-Kompilierung wurde nicht wiederverwendet. Beide Varianten wurden
  mit eigenen Scratch-Verzeichnissen sauber neu gebaut, `--jobs 4` wie in der
  VM-Anleitung.

### VM-Kompilierung (je ein Lauf)

| | A | B |
| --- | --- | --- |
| Dauer | 58 s | 154 s (Faktor 2,7) |
| Fehler | 0 | 0 |
| Warnungen | 1, die bekannte Accessibility-Warnung | dieselbe 1 |
| Frontend `Wupsy` und `WupsyTests` | `-Onone`, `DEBUG`, `-enable-testing`, Sprachmodus 5 | `-O`, `DEBUG`, `-enable-testing`, `-assert-config Debug`, Sprachmodus 5 |

Die Frontend-Argumente stammen aus dem protokollierten Treiberaufruf plus `-###`.
Auf dem Mac liefen leichte Proben parallel zur VM-Kompilierung. Der Faktor 2,7
entspricht dem Mac-Wert aus Phase 3.2. Die CI-Kompilierung (271 s) war langsamer
als beide.

### Gegenproben unter 6.3.3 und 6.4.2

Eigenes Probepaket wie in Phase 3.1, beide Toolchains, Ergebnis identisch.
Spalten: bisher / reines `-O` / `-O -assert-config Debug`.

| Prüfung | bisher | reines `-O` | `-O -assert-config Debug` |
| --- | --- | --- | --- |
| `assert`, `assertionFailure` | Abbruch | **läuft weiter** | Abbruch |
| Nebenwirkung in `assert(…)` | 2 Auswertungen | **entfällt** (1) | 2 |
| `precondition`, `preconditionFailure`, `fatalError` | Abbruch | Abbruch | Abbruch |
| Überlauf, Array-Index, Force-Unwrap, Division durch 0, Konvertierung, `assumeIsolated`, ungültiger Bereich, Exklusivität | Abbruch | Abbruch | Abbruch |
| Unsafe-Puffer außerhalb der Grenzen (7 Fälle) | Abbruch | **läuft still weiter** | Abbruch |
| XCTest-Assertions (7 absichtliche Fehler) | 7 | 7 | 7 |
| `DEBUG`, `@testable import` | ja | ja | ja |
| Schleifenkopie von `validatedNeutrality()` (VM) | 65,4 ms | 0,70 ms | 0,70 ms |

Auf 6.4.2 galt dasselbe (Phase 3.1, am 1. Dezember mit dem Schutztest erneut
gelaufen).

### Gezielter VM-Vergleich A gegen B (Stichprobe, je ein Lauf)

117 Tests (Klassen und Tests siehe `vm-sample.sh`): 116 bestanden, 1 übersprungen,
0 Fehler, in A und B gleich. Übersprungen:
`WSSSlimeFlowScheduleTests.testFixtureAndStillPicturesAndPresentation`
(„Multi flow Metal presentation was not confirmed“; in der VM nicht erzwungen).

| Klasse | Tests | A (s) | B (s) |
| --- | --- | --- | --- |
| `WSSFlowResourceLifetimeTests` (5 Tests) | 5 | 351,0 | 63,1 |
| `WSSSlimeFlowScheduleTests` | 17 | 183,6 | 7,3 |
| `WSSFlowRegionSupportTests` | 5 | 91,0 | 2,0 |
| `WSSFlowPreviewDecouplingTests` | 13 | 30,8 | 7,2 |
| übrige (UpdateCheck, Preview, Music Notes, Milky Way, Shooting Star, Starfield, WallpaperApply) | 77 | 5,7 | 3,7 |
| **Summe** | 117 | **662** | **83** |

- Größte Gewinne: `testMetalSegmentsAppearAndVanishWithinOverlapsWithoutJumps`
  175 auf 1,1 s, `testUniqueHistory…` 231 auf 46 s,
  `testFullWidth4K500…` 61 auf 1,4 s.
- Kein Test war in B langsamer. `UpdateCheckTests` (17) bestehen in beiden
  Varianten, die Lebensdauer- und Freigabetests ebenfalls.
- Die strenge Mac-Prüfung lief während des VM-Laufs auf demselben Rechner. Die
  VM-Zeiten sind daher nicht lastfrei und gelten als Größenordnung.

### Strenge Metal-Präsentationsprüfung (Mac Studio, Swift 6.4.2)

`WUPSY_REQUIRE_METAL_PRESENTATION=1`, Testprogramme aus Phase 3.3 A (SHA-256
unverändert), `caffeinate`, entsperrter Bildschirm. Wupsy und Steam liefen nicht
mehr, weil Marcus sie beendet hatte. Sichtbar waren weiter Safari, Mail, Notes,
Chrome, Telegram, Terminal, Aktivitätsanzeige, UTM, Vorschau und Claude.

| Test | A (s) | B (s) |
| --- | --- | --- |
| `PresentationPreconditionTests.testWindowConditionsOnScreen` | 5,5 passed | 5,6 passed |
| `WSSDesktopPauseTests.testCoveredDesktopPauseFreezesTheCurrentState` | 10,9 passed | 10,8 passed |
| `WSSPreviewResumeImageTests.testResumeKeepsAnImageOnScreenInBothPreviewSizes` | 28,4 passed | 28,2 passed |

Alle drei bestehen streng, ohne Übersprung. Die Übersprünge aus Phase 3.3 A
kamen also vom fehlenden strengen Modus, nicht von einem Fehler.

### Schutztest für die Assertion-Konfiguration (Prototyp, nicht integriert)

Der Test wertet eine kontrollierte Nebenwirkung in `assert(…)` aus und prüft
sie mit XCTest. Er stürzt nie absichtlich ab.

```swift
func testAssertionsAreEvaluatedInTheTestModule() {
    var evaluated = false
    assert({ evaluated = true; return true }())
    XCTAssertTrue(evaluated, "assert() is compiled out: use -assert-config Debug with -O")
    XCTAssertTrue(_isDebugAssertConfiguration(), "stdlib debug checks are disabled")
}
```

Dazu ein gleichartiger Test gegen eine winzige Hilfsfunktion im Produktmodul
(`AssertionProbe.assertionsEvaluate()` mit demselben Muster).

| Variante | 6.4.2 | 6.3.3 |
| --- | --- | --- |
| Debug (A) | besteht | besteht |
| `-O -assert-config Debug` (B) | besteht | besteht |
| reines `-O` | scheitert (4 von 4 Prüfungen) | scheitert (4 von 4) |
| nur Produktmodul mit `-O` (`unsafeFlags`), Testmodul Debug | Produkttest scheitert, Testmodultest besteht | gleich |

Bewertung:
- Solange die Optimierung als globale Kommandozeilenoption gesetzt wird (wie
  vorgesehen), erfasst der Test im Testmodul beide Module.
- Würde das Produktmodul einmal getrennt optimiert, bestünde der Testmodultest
  weiter, obwohl die Assertions des Produkts fehlen. Dagegen hilft nur die
  Produktprobe. Sie kostet eine kleine interne Funktion im Produktcode; die
  Entscheidung steht aus.
- `_isDebugAssertConfiguration()` ist eine öffentliche, aber unterstrichene
  Standardbibliotheksfunktion. Der `assert`-Seiteneffekt allein genügt für die
  Assertion-Konfiguration, die Standardbibliotheksprüfung deckt die
  Unsafe-Grenzprüfungen ab.

### Zählweise 1966 und 1967

Die Quellen enthalten 1966 Testmethoden, und XCTest meldet 1966 ausgeführte
Tests. Im Protokoll stehen 1967 Ergebniszeilen, weil
`WSSSliderAccessibilityExperimentTests.testFourVariantsAndExternalClient` über
`xcrun xctest` einen eigenen Unterlauf derselben Methode startet. Die Methode
erscheint zweimal mit „passed“ (innen 0,018 s, außen 0,108 s). Die Gesamtmeldung
`Executed 1966 tests` zählt sie einmal.

### Verbleibende Risiken

- Die CI-Kompilierzeit von B auf dem Runner ist weiter nur hochgerechnet.
- Je Variante ein Lauf. Selten auftretende Wettläufe sind nicht ausgeschlossen.
- Die VM-Stichprobe ist klein und lief nicht lastfrei; die Metal-Präsentation
  wurde dort nicht erzwungen.
- Die zwei optionalen Diagnosegruppen (11 Tests mit Umgebungsvariablen) liefen
  nur zum Teil als Capture (Phase 3.3 A).
- `-assert-config` ist nicht zugesichert. Ein Toolchain-Wechsel muss den
  Schutztest und die Gegenproben wiederholen.

### Empfehlung

- **Phase 3.3 C: ja.** Dauerhafte Umsetzung in einem Schritt, vor einer
  CI-Änderung abzunehmen: Schutztest im Testmodul (plus optional die Produktprobe),
  die zusätzlichen Compilerargumente im Workflow `ci.yml` für `swift test`,
  Hinweise in `CONTRIBUTING.md` und `PROJECT.md`, danach ein vollständiger
  CI-Lauf, den du auslöst. Der Lauf liefert die einzige belastbare
  Runner-Kompilierzeit. Das Zeitlimit von 90 Minuten danach neu bewerten.
- `validatedNeutrality()` separat optimieren: weiter zurückgestellt.

### Daten und Protokolle

Sammelordner `dist/ci-optimized-test-build/` (lokal, ignoriert, 1,7 GB;
`README.txt`, `MANIFEST.sha256`): `phase-3-2-logs`, `phase-3-2-scripts`,
`phase-3-3a`, `phase-3-3b` (VM-Protokolle in `vm/`, `probes-vm-6.3.3.log`,
`strict-*.log`, Skripte), `testbuilds/` (die Testprogramme von A und B, bis zur
Entscheidung erhalten), `tools/` (Probequellen, Schutztest-Prototyp, Flow-Export).
Auf der VM liegen die Originale unter `~/WupsyVM/logs/phase-3-3b` und
`~/WupsyVM/scratch`. Vorgeschlagener dauerhafter Ort in der bisherigen Ablage:
`dist-diagnostics/ci-optimized-test-build`; dort wären nicht-`*.log`-Dateien für
Git sichtbar, deshalb wurde noch nichts verschoben.

## Phase 3.3 C: Dauerhafte Integration

Stand: 1. Dezember 2026, Mac Studio (Swift 6.4.2) und VM (Swift 6.3.3). Von
der Projektleitung abgenommen und committet. Der abschließende GitHub-CI-Vergleich
steht aus.

### Geänderte Dateien

| Datei | Änderung |
| --- | --- |
| `Sources/Wupsy/AssertionConfigurationProbe.swift` (neu) | Produktprobe, nur unter `#if DEBUG` |
| `Tests/WupsyTests/AssertionConfigurationGuardTests.swift` (neu) | zwei Schutztests |
| `.github/workflows/ci.yml` | zusätzliche Argumente im Schritt „Tests“ |
| `CONTRIBUTING.md` | Abschnitt „Optimized test build“ |
| `PROJECT.md`, diese Analyse | kompakter Stand, Ergebnisse |

Keine Produktlogik, `Package.swift` und die übrigen Workflows sind unverändert.

### Schutztests

- `AssertionConfigurationProbe` (nur Debug, im Release-Build nicht vorhanden)
  stellt `assertionsEvaluate()` und `standardLibraryDebugChecksEnabled` bereit.
  Die erste wertet eine `assert`-Bedingung mit kontrollierter Nebenwirkung aus,
  die zweite liest `_isDebugAssertConfiguration()`.
- `testAssertionsAreEvaluatedInTheTestModule` prüft dieselben beiden Dinge im
  Testmodul, `testAssertionsAreEvaluatedInTheProductModule` über die Probe im
  Modul `Wupsy`. Nichts stürzt absichtlich ab. Die Fehlermeldungen nennen die
  nötige Konfiguration („never plain -O or -Ounchecked“).
- `_isDebugAssertConfiguration()` ist eine öffentliche, aber unterstrichene
  Funktion der Standardbibliothek. Sie ist nur in der Debug-Assertion-
  Konfiguration wahr; mit reinem `-O` und `-Ounchecked` ist sie falsch, und die
  Grenzprüfungen der Unsafe-Puffer fehlen dann. Das ist in den Kommentaren der
  beiden Dateien und in `CONTRIBUTING.md` dokumentiert.

### Änderung am Workflow

Schritt „Tests“ in `ci.yml`:

```diff
-        run: swift test --build-system swiftbuild --jobs 2
+        # Optimized debug test build (CONTRIBUTING.md): -O with the debug assertion
+        # configuration. Plain -O would remove assert and the unsafe buffer checks.
+        run: swift test --build-system swiftbuild --jobs 2 -Xswiftc -O -Xswiftc -assert-config -Xswiftc Debug
```

Unverändert: Debug-Konfiguration, `DEBUG`, `-enable-testing`, `--jobs 2`,
Testauswahl, Release-Build und DMG, Runner `macos-26`, Zeitlimit 90 Minuten,
manueller Start (`workflow_dispatch`). Die YAML-Datei lässt sich laden, der
Schritt trägt genau diesen Aufruf. Die beiden anderen Workflows
(`toolbar-diagnostics.yml`, `slider-ax-experiment.yml`) bleiben unoptimiert.

### Gegenproben (nur die beiden Schutztests, `swift test --filter`)

Die Argumente kommen aus dem Frontend-Aufruf (`-###`) beider Module. Ergebnis
auf Swift 6.4.2 (Mac) und 6.3.3 (VM) identisch:

| Variante | Argumente `Wupsy` / `WupsyTests` | Produktschutztest | Testmodulschutztest |
| --- | --- | --- | --- |
| regulär | `-Onone` / `-Onone`, `DEBUG`, `-enable-testing` | besteht | besteht |
| optimiert | `-O -assert-config Debug` / gleich, `DEBUG`, `-enable-testing` | besteht | besteht |
| reines `-O` | `-O` / `-O`, `DEBUG`, `-enable-testing` | scheitert (2 Meldungen) | scheitert (2 Meldungen) |
| nur Produktmodul `-O` (isolierte Kopie, `unsafeFlags`) | `-O` / `-Onone` | **scheitert** | besteht |

Die vierte Variante entstand nur in einer Kopie außerhalb des Projekts. Der erste
Versuch scheiterte an der Reihenfolge der Manifestargumente und ist als
`*first-attempt-manifest-error.log` erhalten. Das belegt, dass beide Module
getrennt abgesichert werden müssen.

### Release-Build und Formatprüfung

- `scripts/build-app.sh`, ARM64, in `dist/phase-3-3c-release/Wupsy.app`:
  Architektur `arm64`, Mindestversion macOS 14.0, Ad-hoc-Signatur, `codesign
  --verify --deep --strict` in Ordnung (Version 0.8.0, Build 4).
- Die Probe ist nicht im Release-Produkt: 0 Symbole und 0 Zeichenketten mit
  `AssertionConfigurationProbe` im Release-Binary. Positivkontrolle: 10 Symbole im
  regulären Debug-Binary.
- `scripts/format.sh --check`: in Ordnung.

### Messdaten

Dauerhaft außerhalb von Git:
`/Volumes/Daten/Projekte/Wupsy-Messdaten/CI-Optimierung_2026-12-01_4e230f3/`
(1,7 GB, 18 723 Dateien, `README.txt` mit Zuordnung, `MANIFEST.sha256`).
Enthalten: Phasen 3.1 bis 3.3 C, Compilerargumente, Toolchain-Versionen,
Protokolle, Ergebnisvergleiche, Capture- und Flow-Daten, Testprogramme von A und
B, Probequellen und Prototypen, Skripte, die neuen Quelldateien samt Diff.
Integrität: Die Prüfsummen aller Dateien in der Sicherung stimmen mit denen der
Quelle überein, `shasum -c` meldet keine Abweichung. Die temporären Ablagen
(`dist/ci-optimized-test-build`, Sitzungsverzeichnis) wurden nicht gelöscht.

### Verbleibende Risiken

- Die tatsächliche CI-Laufzeit steht aus. Hochrechnung weiter 11 bis 26 Minuten
  netto weniger (Kompilierung auf dem Runner unbekannt).
- `-assert-config` ist keine zugesicherte Schnittstelle. Nach jedem Wechsel der
  Toolchain die Schutztests und die Sicherheitsgegenproben wiederholen.
- Die vollständige Suite lief mit den neuen Schutztests nicht erneut. Es wurden
  nur diese beiden Tests ausgeführt, wie beauftragt.
- Der Schutztest erkennt die Konfiguration von Test- und Produktmodul, nicht von
  anderen Modulen (es gibt keine).

### Empfehlung

Abgenommen. Als Nächstes der vollständige CI-Lauf, den die Projektleitung
auslöst. Dessen Laufzeit, Kompilierzeit und das Zeitlimit von 90 Minuten werden
anschließend bewertet.

## Abschließender GitHub-CI-Vergleich (`44fd643`)

Stand: 1. Dezember 2026. Ausgewertet: die vollständigen Protokolle `0_verify.txt`
des Referenzlaufs `1ce93ea` (unoptimiert, 15:18 bis 16:27 UTC) und des Laufs
`44fd643` (optimiert, 20:31 bis 21:08 UTC), je ein Lauf. Die Untersuchung ist
damit erfolgreich abgeschlossen.

### Ergebnis

- Gesamtlaufzeit 69:17 auf 36:41 Minuten: **minus 32:36 Minuten (47,0 %), Faktor
  1,89**.
- Reine Testausführung 3449,5 s auf 1174,0 s: minus 2275,5 s (66,0 %), Faktor 2,94.
- Die Testkompilierung wurde länger: 252,3 s auf 613,7 s (plus 361,4 s, Faktor 2,43).
- Alle Tests bestanden, die Testabdeckung und die Übersprünge sind unverändert.
- Die Laufzeit ist das Ergebnis eines einzelnen Laufs und keine garantierte
  Laufzeit künftiger Läufe. Der unveränderte Release-Build schwankte zwischen den
  Läufen um 9 % (338,6 s und 306,6 s).

### Gegenüberstellung

| | `1ce93ea` unoptimiert | `44fd643` optimiert | Unterschied |
| --- | --- | --- | --- |
| Runner-Image | `macos-26-arm64` 20261123.0526.1 | gleich | |
| Toolchain | Swift 6.3.3 (`swiftlang-6.3.3.1.3`), swift-driver 1.148.6 | gleich | |
| Python-Abhängigkeiten | ds-store 1.3.3, mac-alias 2.2.3 | ds-store 1.3.4, mac-alias 2.2.4 | wie vorgesehen aktualisiert |
| Checkout, Toolchain, Format, Python | 26,0 s | 25,7 s | gleich |
| Release-Kompilierung | 338,6 s | 306,6 s | minus 32,0 s (Schwankung) |
| App- und DMG-Erstellung mit Prüfung | 53,6 s | 44,2 s | minus 9,4 s |
| Testkompilierung | 252,3 s | 613,7 s | plus 361,4 s |
| Testausführung (XCTest) | 3449,5 s | 1174,0 s | minus 2275,5 s |
| Schritt „Tests“ gesamt | 61:46 | 29:51 | minus 31:55 |
| **Gesamtlaufzeit** | **69:17** | **36:41** | **minus 32:36** |
| Zeitlimit 90 Minuten ausgeschöpft | 77 % | 41 % | |

Die Schrittzeiten stammen aus den Zeitstempeln der Schrittanfänge. Die
Release-Kompilierung steht in „Build complete“ des Release-Builds, die
Testkompilierung in „Build complete“ des Testschritts.

### Tests

| | `1ce93ea` | `44fd643` |
| --- | --- | --- |
| Ausgeführt | 1966 | 1968 (1966 plus 2 Schutztests) |
| Bestanden | 1944 | 1946 |
| Übersprungen | 22 | 22 |
| Fehlgeschlagen | 0 | 0 |
| Compilerwarnungen | 29 Warnzeilen (vor der Bereinigung) | 1 (bekannte Accessibility-Warnung) |

- Beide Schutztests wurden ausgeführt und bestanden
  (`AssertionConfigurationGuardTests.testAssertionsAreEvaluatedInTheProductModule`
  und `…InTheTestModule`).
- Alle 1966 bisherigen Testnamen sind in beiden Läufen vorhanden, kein Ergebnis
  weicht ab. Die 22 Übersprünge sind dieselben mit denselben Begründungen
  (11 optionale Diagnosetests mit Umgebungsvariablen, die übrigen Metal-Präsentation
  nicht bestätigt, Tastaturnavigation in den Systemeinstellungen).
- Keine neuen Compilerwarnungen: Im neuen Lauf bleibt nur die bewusst akzeptierte
  Warnung. Die Zeilen des Referenzlaufs sind die später bereinigten.
- Die Zählweise: die Ergebniszeilen liegen mit 1969 um eins über den 1968
  ausgeführten Tests, weil `testFourVariantsAndExternalClient` einen Unterlauf
  startet (wie in Phase 3.3 B erklärt).
- Release-Build, DMG-Verifikation (`hdiutil verify` gültig, „Verified DMG: … arm64
  … one app bundle“) und der Upload des Artefakts `Wupsy-development` (2 Dateien)
  waren erfolgreich.

### Größte Unterschiede einzelner Tests (Sekunden)

| Test | `1ce93ea` | `44fd643` |
| --- | --- | --- |
| `testAlternatingRealCanvasStrokes…` | 441,7 | 18,2 |
| `testUniqueHistoryTrimsToQuota…` | 424,5 | 71,8 |
| `testMetalSegmentsAppearAndVanishWithinOverlapsWithoutJumps` | 303,9 | 3,6 |
| `testScalarMaskBudgetsOfFogCloudsAndRipple` | 124,4 | 14,4 |
| `testQuotaWriteFailure…` | 115,1 | 19,6 |
| `testInFlightSnapshots…` | 110,3 | 17,1 |
| `testFullWidth4K500…` | 104,6 | 2,5 |
| `testNoControlChanges…` (UI) | 212,5 | 220,2 |
| `test99Then100Then101Then250…` | 51,1 | 51,7 |

Die wartezeitgeprägten Tests wurden nicht schneller (UI-Test plus 7,7 s, ein
Videotest plus 1,4 s; beides im Rahmen der Schwankung). Alle 1967 Zeiten:
`ci-compare-per-test.tsv`.

### Einordnung gegenüber den Hochrechnungen

| Quelle | Erwartung netto | Gesamtlaufzeit | tatsächlich |
| --- | --- | --- | --- |
| Phase 3.2 (vier Tests, zwei Klassen) | 10 bis 15 Minuten weniger | 55 bis 60 Minuten | 32,6 Minuten weniger, 36,7 Minuten |
| Phase 3.3 A (vollständige lokale Suite) | 11 bis 26 Minuten weniger | 43 bis 58 Minuten | |

Der Lauf liegt besser als die optimistische Hochrechnung (43 Minuten). Belegt ist:
- Testausführung: erwartet höchstens minus 33,5 Minuten (Verhältnis des
  Referenzlaufs zum lokalen Lauf), erreicht minus 37,9 Minuten. Die
  rechenintensiven Tests dauerten auf dem Runner 1,9- bis 2,5-mal so lange wie auf
  dem Mac (`testUniqueHistory…` 424,5 zu 219,3 s, `testAlternatingRealCanvasStrokes…`
  441,7 zu 173,9 s), der wartezeitgeprägte UI-Test nur 1,5-mal (212,5 zu 140,3 s).
  Die Ersparnis liegt zu einem größeren Teil in den Tests, die auf dem Runner
  besonders langsam sind.
- Kompilierung: erwartet plus 470 s (lokaler Faktor 2,7), erreicht plus 361 s
  (Faktor 2,43).

Nicht belegt: ob der langsamere Runner die Rechenzeit der Tests erklärt und warum
der Kompilierfaktor kleiner ausfiel. Dafür liegt nur ein Lauf je Variante vor.

### Entscheidungen

- Das Zeitlimit bleibt bei 90 Minuten.
- Keine separate Optimierung von `validatedNeutrality()`.
- Keine weitere Optimierung bestehender Testwartezeiten ohne konkreten Anlass.
  Die Idee, `assertContents` als Ganzes zu vergleichen (geschätzt unter 30 s), wird
  nicht weiterverfolgt.
- Keine Verringerung der Testabdeckung, keine Änderung der manuellen CI-Strategie.
- Das Dependabot-Thema ist abgeschlossen.

### Einschränkungen

- Je ein CI-Lauf je Variante. Die Laufzeit des optimierten Laufs ist nicht
  garantiert.
- Nach jedem Toolchain-Wechsel die Schutztests und die Sicherheitsgegenproben
  wiederholen (`-assert-config` ist keine zugesicherte Schnittstelle).
- Der Referenzlauf ist `1ce93ea`, nicht der Lauf auf `4e230f3` (es gab keinen);
  zwischen beiden liegen die Warnungsbereinigung und das Aktualisieren der
  Python-Abhängigkeiten, die die Laufzeit nicht messbar beeinflussen.

### Daten

Dauerhaft in
`/Volumes/Daten/Projekte/Wupsy-Messdaten/CI-Optimierung_2026-12-01_4e230f3/phase-4-github-ci/`:
beide vollständigen Protokolle (`0_verify.txt` und der Ordner `verify/` je Lauf),
`analyze.py`, `analysis-output.txt`, `ci-compare-per-test.tsv`.
