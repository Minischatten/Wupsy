# CI-Lauf 0c86ac3: Laufzeit, Dialogtest und Zeitlimit

Stand: 1. Dezember 2026. Phase 1 (Analyse) ausgewertet, Phase 2 (Dialogtest und
Zeitlimit) abgenommen und abgeschlossen. Der CI-Lauf mit der Korrektur
(`1ce93ea`, 1. Dezember) war erfolgreich: 1966 Tests, 22 übersprungen, 0 Fehler,
Testausführung 3450 s, Job rund 69 Minuten.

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
| Messversuch: optimierter Testbuild (Debug-Konfiguration plus `-O`) | geschätzt 15 bis 25 Minuten | 1 bis 2 h | `-O` entfernt `assert` und ändert das Zeitverhalten; nur mit gleicher Testzahl, gleichen Ergebnissen und ohne Abhängigkeit von `assert` |
| `validatedNeutrality()` auch unoptimiert schnell, abhängig vom Versuch | geschätzt mehrere bis über 10 Minuten | klein bis mittel | Produktcode; gleiche Prüfungen und Meldungen, Vergleichstest |
| `assertContents` vergleicht das ganze Datenfeld bytegenau | geschätzt unter 30 s | sehr klein | sehr gering |
| Feste Pausen in den Tests für ungültige Eingaben messen und ersetzen | unbekannt | mittel | neue Wettläufe möglich; nach jeder Aktion weiter prüfen |
| Öffentlichen Ersatz für die eine akzeptierte Accessibility-Warnung übernehmen, falls verfügbar | keine Laufzeit | klein | gering |
| CI-Zeitlimit nach belegter Beschleunigung neu bewerten | | sehr klein | |

Nicht empfohlen: weniger Striche oder Generationen, Tests überspringen oder den
63er-Aufbau zweier Tests zusammenlegen.
