# Ursachenanalyse: zweiter CI-Zwischenlauf (2563af6)

> Stand der ersten Analyse vom 29. November 2026, unverändert. Die Vermutung zu
> Fehler A wurde danach [in der macOS-26-VM geprüft](CI-Analyse-FehlerA-macOS26.md)
> und dort teilweise berichtigt. Entscheidungen und Umsetzung stehen im
> [Nachtrag](#nachtrag-umsetzung-und-abschluss).

## Kurzfassung

| | Fehler A (Editor) | Fehler B (Zeichenwiederholungen) |
|---|---|---|
| Einordnung | Wahrscheinlich Testfehler, **nicht abschließend belegt** | Testfehler, belegt |
| Lokal reproduziert | Nur teilweise, mit Simulation | Ja, exakt „8 statt 7“ mit Simulation |
| Produktänderung nötig | Nach heutigem Stand nein | Nein |

Beide Tests sind unabhängig voneinander. Der Test zu Fehler A stammt aus `19dc4d6` und lief damit erstmals auf CI. Der Test zu Fehler B bestand im ersten Lauf.

## Fehler A: `testControlsWorkAfterTheDraftIsCorrected` (Zeile 1192)

### Belegt

- **Betroffene Bedienelemente** (lokal ermittelt, erster Regler ohne Pinselbezug): Ripple „Wellenstärke“, Rain „Menge“, CursorTrail „Länge“. Alle drei sind stufenlose SwiftUI-Regler.
- **Bestanden in CI:** Fog und Music Notes (Regler mit Schrittweite 0,001), Starfield und Storm (Schalter), Slime (Auswahlmenü).
- **Aktionsfolge** (`operate`, Zeile 1063): Erhöhen, kurz warten, dann **zweimal Verringern ohne Pause**. Geprüft wird nur der Endstand gegen den Anfangsstand.
- **Lokal (macOS 27)** wirkt jede der drei Aktionen sofort. Bei Rain ergibt Erhöhen plus erstes Verringern **exakt den Anfangswert** (150 → 180 → 150). Nur das zweite Verringern (→ 120) lässt den Test bestehen.
- **Simulation** ohne zweites Verringern: lokal schlägt genau Rain an Zeile 1192 fehl.
- **Korrektur der Eingabe:** lokal ist der Hinweis ausgeblendet und der Feldwert wieder gültig. In CI wird das nicht geprüft und nicht protokolliert.
- **macOS 26 verhält sich bei Reglern anders** (`docs/LIBRARY-REORDER-QA.md`): native `NSSliderCell` statt SwiftUI-Knoten, normierte Werte, Rückgabewerte der Aktionen können trotz Wirkung `false` sein.

### Vermutung

Auf macOS 26 wirkt von den zwei unmittelbar folgenden Verringerungen nur eine. Dann heben sich Erhöhen und Verringern bei stufenlosen Reglern auf, und das Dokument ist wieder wie vorher. Bei Fog und Music rastet der krumme Startwert auf das Schrittraster, deshalb bleibt eine Differenz.

Das erklärt alle drei Fehler und alle bestandenen Fälle. Offen: Für Ripple und CursorTrail setzt es voraus, dass die Rückrechnung auf macOS 26 bitgenau den Anfangswert trifft. Lokal bleibt dort eine winzige Differenz.

### Weniger wahrscheinlich, nicht ausgeschlossen

- **Aktionen wirken gar nicht:** Dann hätten vermutlich auch Fog und Music versagt. Die Ripple-Toolbar-Tests zeigen zudem, dass Regler-Aktionen auf CI grundsätzlich wirken.
- **Falscher Regler** (Pinselregler ohne Beschriftung auf macOS 26): Fog hat ebenfalls Pinselregler an erster Stelle und bestand. CursorTrail hat keine.
- **Aktionssperre nicht aufgehoben:** Derselbe Korrekturablauf funktionierte bei den anderen fünf Effekten. Für die drei betroffenen ist das aber nicht belegt. Eine Ablehnung wäre „leise“ und im Test unsichtbar.
- **Produktfehler nur unter macOS 26:** nicht ausgeschlossen. Die manuelle Abnahme lief auf macOS 27.

### Empfohlene Korrektur (nur Test)

1. Vor der Aktion prüfen, dass die Korrektur übernommen wurde (Hinweis ausgeblendet, Feldwert gültig).
2. **Eine** Aktion ausführen (Erhöhen, am Maximum Verringern) und begrenzt auf die Dokumentänderung warten. Rückgabewerte nicht auswerten.
3. Aussagekräftige Fehlermeldung: Element, Klasse, Beschriftung, Wert vorher und nachher.

**Vor dem nächsten CI-Lauf** empfehle ich, diesen einen Test in deiner macOS-26-VM auszuführen. Nur so lässt sich die Vermutung bestätigen oder ein Produktfehler erkennen.

## Fehler B: `testSlotsWakeOnCompletionAndMissingSurfaceResourcesHaveBoundedRetries` (Zeile 353)

### Belegt

- **Gezählt wird** jeder Zugriff auf `currentRenderPassDescriptor` der Test-View (`passRequests`), also jeder Zeichenversuch, der bis zum Anfordern der Zeichenfläche kommt.
- **Ablauf:** Zeichenfläche fehlt, `stepEditorFrame(to: 5)`, 200 ms warten, Zähler merken, 130 ms warten, Gleichheit verlangen. Erlaubt sind bis zu 3 Versuche im Abstand von nominell 30 ms.
- **Lokal:** Ausgangsstand 5, Versuche bei 0, 34 und 69 ms, Stand 8. Danach nichts mehr bis zum nächsten Teil des Tests.
- **Simulation** mit verlangsamter Wiederholung (120 statt 30 ms): nur 2 Versuche in 200 ms (Stand 7), der dritte kommt bei 258 ms. Meldung: `("8") is not equal to ("7")`, wie in CI.
- Nach 3 Versuchen greift die Sperre in `drawFrame` vor dem Zugriff auf die Zeichenfläche. **Die Begrenzung funktioniert.**
- `isEditorFrameSettled` wird in diesem Test nicht verwendet und ist nicht beteiligt.

### Folgerung

In CI kam sehr wahrscheinlich der dritte, zulässige Versuch erst nach den 200 ms. Voraussetzung ist ein Ausgangsstand von 5 wie lokal; der CI-Log nennt ihn nicht. Die fehlende Metal-Darstellungsbestätigung spielt in diesem Abschnitt keine Rolle, weil ohne Zeichenfläche nichts eingereicht wird. Warum die Wiederholung auf dem Runner länger dauerte (Auslastung), ist nicht gemessen.

### Empfohlene Korrektur (nur Test)

Statt 200 ms fest zu warten: begrenzt auf `isEditorFrameSettled` warten, dann unverändert 1 bis 3 Versuche und 130 ms Ruhe verlangen. Probeweise in einer Kopie ausgeführt: besteht bei 30 und bei 120 ms mit jeweils genau 3 Versuchen. Die erwartete Zahl bleibt unverändert.

## Vergleichbare Verdachtsfälle

| Datei und Test | Begründung | Dringlichkeit |
|---|---|---|
| `WSSEditorInvalidInputTests.swift`, `testNoControlChangesTheDocumentWhileADraftIsRejected` | Nutzt dasselbe `operate` und prüft erst nach allen drei Aktionen. Zwei unerlaubte Änderungen könnten sich aufheben, und eine wirkungslose Aktion sieht wie eine abgelehnte aus. Besteht in CI, beweist die Sperre für Regler dort aber nur eingeschränkt. | Hoch (Aussagekraft) |
| `WSSPreviewFrameStepTests.swift`, `testSlotsWake…`, Zeilen 319 bis 340 | 140 ms fest, danach zwei direkte `draw()` mit der Erwartung zweier freier GPU-Plätze (`[2, 2]`). Auf langsamem Runner möglich: Anfangsbilder noch unterwegs. | Mittel |
| Derselbe Test, Zeile 360 | 160 ms fest für die Versuche ohne Drawable. Schlägt nicht fehl, prüft aber eventuell, bevor alle Versuche liefen. | Niedrig |

Nach Durchsicht per Textsuche fand ich keine weitere Stelle, die ich als konkreten Verdachtsfall melden würde. Die übrigen Treffer (feste Wartezeiten in `WallpaperTransitionTests`, `WSSPreviewTests`, `WSSCloudsTests`) bestanden im zweiten CI-Lauf; ich habe sie nicht einzeln tief analysiert.

## Lokale Verifikation und Grenzen

- macOS 27.2.1, Swift 6.4.2. CI: macOS 26-Image.
- Nur die zwei betroffenen Tests, in einer temporären Kopie von `2563af6` mit Protokollierung und Simulationen (inzwischen gelöscht). Testzeit deutlich unter 15 Minuten.
- **Unverändert lokal nicht reproduzierbar:** beide Tests bestehen.
- macOS 26 stand mir nicht zur Verfügung. Die Simulationen zeigen mögliche Mechanismen, nicht das Geschehen auf dem Runner.
- Die Simulation fehlender Darstellungsbestätigungen habe ich nicht erneut verwendet, weil sie für beide Abläufe nicht einschlägig ist.
- Repository unverändert (`2563af6`, sauber). Keine CI gestartet oder abgefragt.

## Nachtrag: Umsetzung und Abschluss

> Nach der Analyse ergänzt, aus PROJECT.md übernommen (englisch). „Pending“ beschreibt den damaligen Stand.

The manually triggered run on `2563af61edd1c43434cbf6284e2f97f893e17eda` failed:
1,723 test cases, 15 skipped, two failed cases with four failed assertions. The
seven tests corrected before passed, as did format check, Release and debug
builds, localization check and DMG creation. Analyses, in German:

**Failure A, `testControlsWorkAfterTheDraftIsCorrected`** (Ripple, Rain,
CursorTrail). A faulty test assumption, proven by logging in the macOS 26 VM. The
test sent two decrements directly one after the other. Under macOS 26 the second
one still started from the slider value shown before the first and set the same
target again, so increment and decrements cancelled out on these continuous
sliders. Correction of the draft, document lock and single actions worked.

**Failure B, `testSlots…BoundedRetries`** (8 instead of 7). A faulty test
assumption: the third permitted draw attempt came after the fixed 200 ms wait.
Slowing the retries reproduced the CI message exactly.

**Corrections** (tests only, no product change):

- A: checks that no rejected draft and no hint remain, performs one action per
  effect (increment, or decrement at the maximum), waits within a bound for the
  document change and reports effect, control, class and values. Returned flags
  of accessibility actions are not used as evidence.
- B: waits for `isEditorFrameSettled` instead of 200 ms and 160 ms, and flushes
  pending redraws and waits for the settled state instead of 140 ms. The limit of
  three attempts and the 130 ms silence check are unchanged. The attempts without
  a drawable are now limited to three as well.

**Stronger document lock test.** The sweep
`testNoControlChangesTheDocumentWhileADraftIsRejected` had the same flaw: it
checked only after all three actions, so unwanted changes could cancel out. It now
checks after every single action. After cancelling the draft it repeats the
actions with valid input: every switch, color well and slider direction (except an
increment at the maximum) must change the document, and buttons, menus and radio
buttons must do so at least once per kind. Each change is undone. The test takes
about 2.5 minutes.

**Verification** (Nov 29), classes `WSSEditorInvalidInputTests` and
`WSSPreviewFrameStepTests`:

- Mac Studio: 39 passed normally; the 14 frame-step tests passed with strict
  presentation.
- macOS 26 VM: 39 passed.
- Counter-proofs in temporary copies: an ineffective draft lock fails the sweep
  (Mac, all inspectors: 132 failures; VM, limited to Ripple, Rain and CursorTrail:
  49), including their sliders. Retries slowed to 120 ms (Mac and VM) and 300 ms
  (Mac) pass B. Retries that never end fail B.

The full suite was not run. Whether the corrections pass on GitHub CI is unknown
until the project maintainer triggers a run.

**Acceptance.** The project maintainer accepted the corrections for both failures on
Nov 29, based on the report and the verification on the Mac Studio and in the VM,
without manual product testing. The next GitHub CI run is pending.
