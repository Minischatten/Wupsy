# Ursachenanalyse: fehlgeschlagener CI-Zwischenlauf (ecb07d8)

> Stand der Analyse vom 29. November 2026, vor jeder Korrektur. Der Text ist
> unverändert; „nicht umgesetzt“ beschreibt den damaligen Stand. Die
> Entscheidungen und die Umsetzung stehen im
> [Nachtrag](#nachtrag-umsetzung-und-abschluss).

## Ergebnis

Alle 7 Fehler haben dieselbe Wurzel: Auf dem GitHub-Runner wird die Darstellung eines Metal-Drawables nicht bestätigt, beide Testgruppen setzen diese Bestätigung aber stillschweigend voraus. Ich halte beides für **fehlerhafte Testannahmen, nicht für Produktfehler**. Weder Phase 3.3 D.1 noch die A1-Korrektur verursachen die Fehler.

## Stände

| | Commit |
|---|---|
| Von CI getestet | `ecb07d8` |
| Lokaler Entwicklungsstand | `19dc4d6` (Editor-Korrekturen, bereits gepusht) |

Die beteiligten Dateien (`WSSPreviewView`, `WSSStaticPlayer`, `Renderer` und beide Testdateien) sind in beiden Ständen identisch.

## Beleg im CI-Log

- Gerät: `Apple Paravirtual device`.
- `WUPSY_METAL_PROBE result=notConfirmed`: 3 erfolgreiche GPU-Abschlüsse, nur Zeitstempel 0, keine bestätigte Darstellung.
- Weitere Tests wurden deshalb übersprungen, z. B. `Needs on-screen Metal presentation` und `Slime Metal presentation was not confirmed`.

Der Probe-Test nutzt einen eigenen Aufbau. Dass auch in den 7 Tests keine Bestätigung kam, ist aus ihrem Verhalten und der Simulation unten geschlossen, nicht direkt protokolliert.

## Gruppe A: `WSSPreviewFrameStepTests.swift:179` (6 Tests)

**Was geprüft wird.** Nach `host.restore()` ist die Vorschau pausiert. Der Test wartet 500 ms, merkt sich die Zahl der GPU-Abschlüsse, wartet weitere 420 ms und verlangt, dass kein Abschluss dazukommt (eine pausierte Vorschau zeichnet nicht dauerhaft).

**Zusätzliches Ereignis.** Eine dritte, vorgesehene Wiederholung desselben pausierten Bildes. `WSSStaticPlayer` versucht ein Einzelbild bis zu dreimal. Ohne Bestätigung greift nach 350 ms ein Wächter, 30 ms später folgt der nächste Versuch. Die Versuche liegen also bei etwa 0, 380 und 760 ms. Bei 500 ms sind 2 abgeschlossen, bei 920 ms 3. Danach ist Schluss.

**Bewertung.** Zulässig. Die Wiederholung ist begrenzt und wird von `testSlotsWakeOnCompletionAndMissingSurfaceResourcesHaveBoundedRetries` ausdrücklich verlangt. Die Szenenzeit bleibt unverändert (die Folgezeile prüft das und schlug nicht fehl). Der Test nimmt an, dass nach 500 ms Ruhe herrscht. Das gilt nur, wenn die Darstellung bestätigt wird.

**Der hängende Regionstest (2 statt 1)** zeigt dasselbe Muster mit einem Abschluss weniger. Vermutung, nicht belegt: Ein Versuch bekam kein Drawable und zählte deshalb ohne GPU-Abschluss, oder der erste Versuch startete verspätet. In der lokalen Simulation lieferte er 3 statt 2.

**Phase 3.3 D.1 (`b0f2524`)** ist nicht beteiligt. D.1 ändert den Weg beim Fortsetzen. Zeile 179 liegt vor dem ersten Fortsetzen im Test (ab Zeile 186). Die Prüfungen danach, einschließlich „erstes Bild nach Resume zur gewählten Zeit“, bestanden auch in CI.

## Gruppe B: `WallpaperTransitionTests.swift:150`

**Was geprüft wird.** Nicht die Zahl der Occlusion-Meldungen, sondern `player.view.superview?.subviews.count`: Nach dem Übergang soll nur noch die Player-View im Container liegen, das Standbild also entfernt sein.

**Zusätzlicher Zustand.** Das Standbild liegt noch darunter (2 Views statt 1). Es wird erst entfernt, wenn ein Frame mit `presentedTime > 0` bestätigt wurde. Der Test wartet bis zu 3 s und prüft dann ohne Rücksicht darauf, ob eine Bestätigung überhaupt möglich ist.

**Bewertung.** Zulässig und beabsichtigt: Das Standbild schützt das Bild, bis wirklich etwas dargestellt wurde.

**A1 (`0ce20b4`)** hat diesen Test neu eingeführt, die Annahme steckt also in dem Test aus A1. Die Produktänderung ist nicht die Ursache: Die Bedingung zum Entfernen des Standbilds ist dieselbe wie vorher. Die eigentlichen A1-Prüfungen (Zeile 173, Occlusion erreicht den eingefrorenen Player, in beiden Durchläufen) bestanden in CI.

## Gemeinsamer Zusammenhang

Ja: fehlende Darstellungsbestätigung. Beide Prüfungen sind neuer als der letzte dokumentierte erfolgreiche CI-Lauf (0.8.0): Die Ruheprüfung kam mit `4506efc`, der Occlusion-Test mit `0ce20b4`. Sie liefen dort also noch nicht mit.

Es ist kein allgemeines „Timingproblem“: Das Verhalten folgt deterministisch aus dem Ausbleiben der Bestätigung. Nur die genaue Anzahl im Zeitfenster hängt vom Takt ab.

## Lokale Reproduktion

Mac mit macOS 27.2.1, Swift 6.4.2, ARM64. Nur die 7 betroffenen Tests, auf einer Kopie von `ecb07d8` (per `git archive` in einen temporären Ordner, inzwischen gelöscht). Der Projektordner blieb unverändert.

| Lauf | Ergebnis |
|---|---|
| `ecb07d8` unverändert | 7 von 7 bestanden |
| mit `WUPSY_REQUIRE_METAL_PRESENTATION=1` | 7 von 7 bestanden |
| Kopie mit simuliert fehlender Bestätigung | 7 von 7 fehlgeschlagen, an Zeile 179 bzw. 150 |

In der Simulation stimmen 6 Meldungen exakt mit CI überein: fünf aus Gruppe A (`3` statt `2`) und die aus Gruppe B (`2` statt `1`). Der hängende Regionstest weicht wie oben beschrieben ab.

Ohne Simulation lassen sich die Fehler lokal nicht reproduzieren.

**macOS und Toolchain.** CI: macOS 26.7.2, Swift 6.3.3. Entscheidend ist nach den Belegen das virtuelle Grafikgerät. Einen zusätzlichen Einfluss der OS-Version kann ich nicht ausschließen.

## Korrekturvorschläge (nicht umgesetzt)

Eine Änderung am Verhalten der App ist nicht nötig.

**Gruppe A.** Vor der Ruheprüfung warten, bis die Einzelbild-Anforderung abgeschlossen ist: bestätigt oder alle 3 Versuche verbraucht.

- Empfohlen: eine kleine, nur lesende Eigenschaft am Player („keine Zeichnung mehr geplant oder unterwegs“). Das ist eine Ergänzung im Produktcode ohne Verhaltensänderung, dafür deterministisch.
- Zusätzlich prüfen, dass im Messfenster höchstens 3 Abschlüsse entstanden sind. Danach bleibt die bisherige Gleichheitsprüfung über 420 ms unverändert.
- Alternative ohne Produktcode: warten, bis die Anzahl länger als ein Wiederholzyklus (z. B. 600 ms) stabil ist. Das hängt stärker vom Takt ab.

**Gruppe B.** Dem vorhandenen Muster folgen (`b0f2524`, Starfield-Test):

- Mit `WUPSY_REQUIRE_METAL_PRESENTATION=1`: unverändert genau 1 View verlangen.
- Sonst: entweder ist das Standbild entfernt, oder es liegt als einzige weitere View unter dem Player.
- Die Occlusion-Prüfungen laufen in jedem Fall weiter. Kein Überspringen des Tests.

**Abwägung zu B:** Das lockert die Prüfung in Umgebungen ohne Bestätigung. CI prüft das Entfernen des Standbilds dann nicht mehr; abgesichert ist es nur durch einen strikten Lauf auf einem echten Mac. Das sollte eine bewusste Entscheidung sein.

## Verbleibende Unsicherheiten

- Ob auf dem Runner der Darstellungs-Handler gar nicht, verspätet oder mit 0 kommt, ist für die 7 Tests nicht protokolliert. Die Zahlen in Gruppe A sprechen dafür, dass er innerhalb von 350 ms ausbleibt.
- Die Abweichung beim hängenden Regionstest ist nur als Vermutung erklärt.
- Ob die Korrekturen in CI greifen, zeigt erst ein von dir gestarteter Lauf.
- `PROJECT.md` habe ich nicht geändert. Der Befund kann bei der Umsetzung dort nachgetragen werden.

## Nachtrag: Umsetzung und Abschluss

> Nach der Analyse ergänzt, aus PROJECT.md übernommen (englisch). „Pending“ beschreibt den damaligen Stand.

**Decisions of the project maintainer** (Nov 29): product behavior stays unchanged,
including the bounded retries, the unchanged scene time, the retained still,
3.3 D.1 and A1. Only the tests are corrected, plus one read-only property.

**Corrections.**

- `WSSStaticPlayer.isEditorFrameSettled` is true when no editor draw is
  scheduled, waiting for a slot or awaiting presentation, and both GPU slots are
  free. It takes the two semaphore slots without waiting and returns them at once;
  only the main actor takes slots. Draw scheduling and rendering are unchanged.
  A request that used up its three attempts counts as settled although it stays
  pending, and a later surface or size change can revive it. A plain AppKit
  redraw that is requested but not yet encoded is not visible to the property.
- The six frame-step tests wait for this state with a bounded timeout, require
  one to three completed draws, then keep the 420 ms silence, scene time and
  resume checks.
- The transition test counts confirmed presentations through the existing
  performance collector. With a confirmation, or in strict mode, only the player
  view may remain. Without one, the only other view allowed is the visible still
  directly below the player. The occlusion checks always run.

**Verification** on the physical Mac: the 7 tests passed normally, with
`WUPSY_REQUIRE_METAL_PRESENTATION=1`, and with missing confirmation simulated in
a temporary copy (once with no editor callback, once with zero timestamps; all
other presentation timestamps zero in both). Negative controls in that copy
failed as intended: a still that is never removed, an unexpected extra view, and
endless redraws. 51 tests of the frame-step, preview resume, desktop transition,
renderer readiness and Starfield authoring classes passed normally (1 skipped, it
needs strict presentation) and strictly (none skipped). Format and diff checks
passed. The full suite was not run.

**Remaining limits.** CI cannot check that the still is removed after a
presented frame, or that a paused frame is confirmed. Other presentation checks
are skipped or relaxed there too. Run the affected classes with
`WUPSY_REQUIRE_METAL_PRESENTATION=1` on a physical Mac to cover them. Whether
the corrections pass in CI is unknown until the project maintainer triggers a run.

**Acceptance.** The project maintainer accepted the corrections on Nov 29, based on the
test results and the three negative controls (still never removed, unexpected
extra view, endless redraws), without further manual testing or a Release build.
A final review of `isEditorFrameSettled` found no blocking wait, every acquired
slot returned on all paths including a partial acquisition, and no lasting change
of render state. The next GitHub CI run is still pending.
