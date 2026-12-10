# Blasen: abschließende Kompatibilitäts- und Regressionsprüfung (B5b)

Stand 2026-12-10, Arbeitsstand nach B4f und B5a (nicht committet, Basis `1e133f2`,
Version 0.9.1, Build 6).

## Ergebnis

- Im Blaseneffekt wurde **kein Produktfehler** gefunden.
- Der Release-Build läuft unter macOS 26, alle Blasenfunktionen liefen dort im produktiven
  Renderer. 562 gezielte Tests bestanden, 5 übersprungen, keine Fehler.
- **Vor einem Commit mit anschließendem CI-Lauf sind zwei Testfehler zu beheben** (beide nicht
  korrigiert):
  1. Ein neuer Blasentest lässt sich unter macOS 26 nicht übersetzen.
  2. Zwei ältere Tests sind seit der Zielpfützen-Funktion veraltet.

**Nachtrag (B5c, 2026-12-10):** Die Prüfung ist abgenommen. Beide Testfehler sind behoben,
`WSSEditorInvalidInputTests` besteht vollständig (26 Tests), und der korrigierte Metal-Probe-Test
übersetzt. Die folgenden Abschnitte beschreiben den Stand vor diesen Korrekturen. Die
Compilerwarnungen bleiben für einen eigenen Auftrag vorgemerkt.

## Geprüfte Konfigurationen

| | macOS-26-VM | Entwicklungsrechner |
|---|---|---|
| System | macOS 26.6.2 (25G83), Swift 6.3.3, paravirtuelle GPU | aktueller Stand |
| In B5b | Release-App (ARM64, ad hoc signiert), Testbuild, App-Läufe, 562 Tests | Zielpfützen-Befund, Format- und Änderungskontrolle |
| Aus früheren Aufträgen | | 1012 gezielte Tests (B4f), Leistungsprüfung (B5a) |

Der Produktcode ist seit B4f unverändert. Die dortigen Läufe wurden deshalb nicht wiederholt.
Verwendet wurden ausschließlich synthetische Wallpaper und isolierte Testordner.

## macOS-26-Kompatibilität

- Release-Build mit `scripts/build-app.sh`: erfolgreich, Mach-O arm64.
- Regulärer Start mit leerem, isoliertem Benutzerordner: lief nach 12 s noch, danach von der
  Prüfung beendet. Kein Absturzbericht.
- Testbuild: **schlug im ersten Anlauf fehl**:
  `Tests/WupsyTests/WSSBubblesMetalProbeTests.swift:59: ambiguous use of 'withUnsafeMutableBytes'`.
  Mit der Typangabe `(raw: UnsafeMutableRawBufferPointer) in`, nur in der VM-Kopie ergänzt, baut
  alles. Es ist ein Fehler in einem Test, der nur auf Anforderung läuft, kein Produktfehler.

Compilerwarnungen im Produktcode unter Swift 6.3.3:

| Stelle | Herkunft | Warnung |
|---|---|---|
| `WSSBubblesEditing.swift:28` | Blasen | Standardwert ruft eine MainActor-Methode aus nicht isoliertem Kontext auf |
| `WSSEditorLayerEditing.swift:35` | Blasen | nachgestellte Closure in einer Bedingung ist missverständlich |
| `ManualSession.swift:270` | älter | ungenutzte Konstante |
| `WSSSlimeDrainField.swift:874` | älter | Variable wird nie gelesen |

## Renderer und Metal in der VM

21 Szenen mit der Release-App im Messmodus (`--benchmark`, 1920×1200): die 6 Testwallpaper
`Test-Wallpaper/WSS-Bubbles-*` und 15 Szenen aus `scripts/benchmark-bubbles.py scenes`.

| Funktion | Szenen | Ergebnis |
|---|---|---|
| Drei Blasentypen | `decorative-40`, `air-40`, `soap-40`, Materials | läuft |
| Brechung R0, R1, R2 | `refraction-none`, `-image`, `-scene`, Refraction | läuft |
| Zwei brechende Ebenen | `refraction-scene-two` | läuft, eine gemeinsame Szenenkopie |
| R2 zusammen mit Schleim | `slime`, `slime-bubbles-scene`, Slime | läuft, gleicher Zusatzspeicher wie mit nur einem von beiden (35,19 MiB) |
| Zerplatzen mit Tröpfchen | `burst-droplets`, Burst | läuft |
| Maskenquelle | `mask-one`, Mask | läuft |
| Mehrere Ebenen, hohe Anzahl | Budget, `long-run` | läuft |
| Leerer und verteilter Beginn | `start-empty`, `start-distributed` | läuft |

In allen Läufen: kein Lade- oder Wiedergabefehler, in der Pause keine neuen Bilder und
stehende Szenenzeit, danach Fortsetzung, nach dem Stoppen alle Ressourcen freigegeben.

Was damit belegt ist und was nicht:

- **Renderer ausgeführt:** ja. Die Metal-Pipelines wurden erzeugt und Bilder kodiert.
- **GPU-Abschlüsse:** ja, etwa 30 je Sekunde (60–64 je 2-s-Fenster).
- **Bestätigte Bildschirmpräsentationen:** **keine** (0 in allen Läufen). Die virtuelle
  Grafikkarte bestätigt sie nicht. Die sichtbare Darstellung unter macOS 26 ist damit nicht
  nachgewiesen. Auf echter Hardware ist sie aus B5a belegt (30 bestätigte Bilder/s).

Die Bildinhalte selbst prüfen die Rendering- und Standbildtests durch Auslesen der Pixel; sie
bestanden in der VM. Leistungswerte aus der VM werden nicht verwendet.

## Szenenformat und Assets

Vorhandene Tests (in der VM bestanden) plus drei einmalige Prüfungen, die nicht ins Repository
übernommen wurden:

| Prüfpunkt | Nachweis | Ergebnis |
|---|---|---|
| Vollständiger Roundtrip | einmalig: 5 Quellarten × 3 Typen, alle 64 gespeicherten Felder abweichend belegt | bestanden |
| Maske bleibt bei jeder Quellart erhalten | einmalig und `WSSBubblesMaskTests` | bestanden |
| Unbekannte und ungültige Werte werden abgelehnt | einmalig 14 Fälle, dazu `WSSBubblesTests`, Maskencodec | bestanden |
| Entwicklungsstände ohne Feld `type` | `testFilesWithoutTypeGetItOnceWithoutApplyingAPreset` | bestanden |
| Inaktive Quellparameter bleiben | `testHiddenValuesSurviveSwitchingFunctions`, Quelltests | bestanden |
| Bildverweis für R1 | `testImageReferenceFollowsEditorOperations` | bestanden |
| Szenenbudgets, Duplizieren, Löschen, Undo | `testSceneBudgetsAndDuplicate`, Maskentests | bestanden |
| Speichern, Neuöffnen, Speichern unter | `testBrushPaintsTheSourceAndTheTableFollowsAfterTheStroke` | bestanden |
| Vorhandene Wallpaper ohne Blasen | einmalig: 47 Testwallpaper gelesen und wieder geschrieben, keines verändert sich inhaltlich oder erhält Blasenfelder | bestanden |

WSS bleibt Version 1. **Ältere Wupsy-Versionen können ein Wallpaper mit Blasenebene nicht
öffnen.** Das steht in beiden Anleitungen, in `docs/effects/BUBBLES.md` und in
`WSS-SCENE-FORMAT.md`.

## Backup und Wiederherstellung

Einmalige Prüfung über den produktiven Weg (Hilfsmittel von `LibraryRestoreTests`) mit einem
Wallpaper aus drei Blasenebenen: dekorativ mit Maskenquelle, Luftblase mit Bildbrechung und
leerem Beginn, Seifenblase mit Szenenbrechung und Tröpfchen; eigene Seeds (101, 202, 303) und
geänderte Materialwerte.

Ergebnis: Szenendatei und beide Assets nach der Wiederherstellung bytegleich, Projekt ladbar,
Maske vorhanden, Seeds erhalten, Backup- und Schemaversion 1. Zusätzlich bestanden die
vorhandenen Backup- und Restore-Tests einschließlich des Maskenfalls.

## Gezielte Regressionstests (VM)

562 Tests, 5 übersprungen, 0 Fehler.

| Bereich | Testklassen |
|---|---|
| Blasen | alle `WSSBubbles*` (49 Fälle) |
| Schleim-Szenenbrechung, Schleimebenen | `WSSSlimeRefraction*`, `WSSSlimeLayerTests`, `WSSSlimePuddleLayerTests` |
| Maskenziele, Radierer, Deckkraft | `WSSMaskEraserTests`, `WSSMaskStrokeTests`, `WSSMaskCanvasTests`, `WSSMaskEditingTests`, `WSSMaskManagementTests` |
| Rahmen und Arbeitsfläche | `WSSCanvasTransformTests`, `WSSCanvasSnapping*`, `WSSCanvasZoomTests`, `WSSStormInteractionTests`, `WSSStarfieldTests` |
| Undo/Redo, Ebenen, Grenzen | `WSSEditorEditingTests`, `WSSEditorLayer*`, `WSSEditorLimitTests`, `EditorResourceMessagesTests` |
| Statische Darstellung, Vorschau, Szenenzeit | `WSSStatic*`, `WSSStillPictureMemoryTests`, `WSSPreview*`, `WSSEditorLivePreviewTests`, `WSSDesktopPauseTests` |
| Freigabe, Projekte, Speichern | `WSSLibraryWindowReleaseTests`, `WSSEditorLifecycleTests`, `WSSEditorProjectTests`, `WSSSaveAs*`, `WSSSceneCodecTests` |
| Backup, Texte, Handbuch | `LibraryBackupTests`, `LibraryRestoreTests`, Lokalisierungstests, `Manual*` |

Übersprungen: 3 Tests, die eine bestätigte Bildschirmpräsentation brauchen (Desktop-Pause bei
verdecktem Fenster, Vorschau-Fortsetzung, Schleim auf dem Bildschirm), und 2 Tests, die nur auf
Anforderung laufen (Metal-Probe, Prüfbilder).

## Zielpfützen-Tests

Status: **weiterhin 4 Fehlermeldungen in 2 Tests** von `WSSEditorInvalidInputTests`
(Entwicklungsrechner, 26 Tests der Klasse).

- In den Läufen zu B4c und B4d waren sie enthalten. Die Läufe zu B4e und B4f enthielten aus
  dieser Klasse nur einen anderen Test. Dass dort keine Fehler standen, heißt nicht, dass sie
  behoben waren.
- Ursache: Commit `1e133f2` (Zieltropfen) hat dem Schleim-Inspektor ein viertes Auswahlmenü
  „Zielpfütze“ gegeben. Ohne Pfütze in der Szene ist es deaktiviert und zeigt „Keine“.
  - `testPickersThatRemoveFieldsAreRefusedAndKeepShowingTheModel` erwartet genau drei Menüs.
  - `testNoControlChangesTheDocumentWhileADraftIsRejected` versucht jedes Menü zu öffnen, auch
    das deaktivierte.
- Bewertung: **veraltete Tests, kein Produktfehler.** Alle übrigen Prüfungen der beiden Tests
  bestehen.
- Vorschlag für den gesonderten Auftrag: im ersten Test vier Menüs erwarten und wie bisher die
  ersten drei bedienen; im zweiten Test deaktivierte Menüs auslassen.

## Abschlusskontrolle des Änderungsumfangs

| Punkt | Ergebnis |
|---|---|
| Änderungen außerhalb des Auftragsumfangs | keine gefunden. Gemeinsame Dateien enthalten nur Blasen-Anbindung und die freigegebenen Änderungen (Radierer unabhängig von der Deckkraft, ganze Kopfzeile klickbar und breite Meldung im Blasen-Inspektor) |
| Texte Deutsch und Englisch | 114 neue und 1 geänderter Katalogeintrag, alle in beiden Sprachen |
| Handbuch und Formatdokumentation | vorhanden und passend. In B5b angepasst: der nicht umgesetzte Vorschlag eines Flächenbudgets in `docs/effects/BUBBLES.md` ist entfernt |
| Testwallpaper und Generatoren | synthetisch; vier enthalten denselben Hintergrund (1,9 MB, in Git nur einmal gespeichert) |
| Messwerkzeuge | `benchmark-bubbles.py` mit Harness (produktiv), `bubble-preview/`, `build-bubble-preview.sh`, `measure-bubbles.py` (Prototyp, im B2e-Bericht verwendet) |
| Private Daten, absolute Pfade, Rollenbezeichnungen | keine Treffer |
| Rohdaten, temporäre Dateien, Build-Ergebnisse | keine im Änderungsumfang; alles unter `dist/` ist ignoriert |
| Format und Leerraum | `git diff --check` und `scripts/format.sh --check` bestanden |

## Grenzen und offene Punkte

- Keine bestätigte Bildschirmpräsentation unter macOS 26 (VM). Kein physischer Mac mit
  macOS 26 geprüft.
- Keine vollständige Testsuite und kein CI-Lauf.
- Die Messgrenzen aus B5a gelten unverändert.
- Zu beheben vor einem CI-Lauf: Typangabe im Metal-Probe-Test, die zwei veralteten Tests.
- Optional: die zwei neuen Compilerwarnungen.
- Unabhängig davon offen: kleine Klickfläche der Gruppenüberschriften im Wellen-Inspektor.

## Empfehlung

Der Blaseneffekt kann **fachlich freigegeben** werden. Für den Commit (B5c):

1. Die Typangabe im Metal-Probe-Test ergänzen (eine Zeile, nur Test).
2. Die zwei veralteten Zielpfützen-Tests anpassen (nur Tests), im selben Schritt oder als
   eigener Commit davor.
3. Danach den gesamten Blasenstand als einen Commit übernehmen, einschließlich Testwallpapern,
   Werkzeugen und Berichten, z. B. `Add air and soap bubble layer`.

Testprotokolle liegen lokal unter `dist/B5b/logs/` (nicht versioniert). Eine neue Test-App war
nicht nötig; `dist/B5b/` enthält nur Protokolle.
