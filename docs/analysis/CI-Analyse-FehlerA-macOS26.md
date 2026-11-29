# Fehler A: Untersuchung in der macOS-26-VM

> Stand der Untersuchung vom 29. November 2026 vor der Korrektur, unverändert.
> „Noch nicht umgesetzt“ und „noch nicht eingefügt“ beschreiben den damaligen
> Stand, siehe den
> [Nachtrag zur CI-Analyse](CI-Analyse-2563af6.md#nachtrag-umsetzung-und-abschluss).
> Die gültige VM-Anleitung steht in [CONTRIBUTING.md](../../CONTRIBUTING.md#macos-26-test-vm).

## Ergebnis

**Fehlerhafte Testannahme, kein Produktfehler.** Das ist jetzt durch Protokolle belegt. Der Test führt zwei Verringerungen unmittelbar nacheinander aus und nimmt an, dass sich beide addieren. Auf macOS 26 rechnet die zweite noch mit dem alten Reglerwert und setzt denselben Zielwert erneut. Erhöhen und Verringern heben sich dann auf.

Umgebung: `2563af6`, macOS 26.6.2, Xcode 26.6, Swift 6.3.3. CI lief mit macOS 26.7.2 und meldet dieselben drei Fehler (Ripple, Rain, CursorTrail).

## Belege

### Eingabevalidierung und Sperre (alle drei Effekte)

| Zeitpunkt | Feld | Hinweis | Entwurf abgelehnt | `interactionLocked` |
|---|---|---|---|---|
| vor der Eingabe | gültiger Wert | verborgen | nein | nein |
| nach `999999999999` | ungültig | sichtbar | ja | nein |
| nach Korrektur | gültiger Wert | verborgen | nein | nein |

`permitsStructureEditing` war durchgehend wahr. Beim Bedienen nach der Korrektur gab es **keine einzige Ablehnung** durch die Sperre. Ohne vorherige ungültige Eingabe ist der Ablauf identisch: Der Fehler hat mit der Eingabekorrektur nichts zu tun.

### Bedienelement

Jeweils `CustomMarkedSliderCell` (native Reglerzelle), über alle drei Aktionen dasselbe Objekt und weiterhin im Accessibility-Baum. Ripple „Wellenstärke“ (0 bis 64), Rain „Menge“ (0 bis 300), CursorTrail „Länge“ (1 bis 90,5).

### Originalfolge: Erhöhen, Pause, zweimal Verringern

| Effekt | Start | nach Erhöhen | Verringern 1 | Verringern 2 | Ende | Abstand 1 → 2 |
|---|---|---|---|---|---|---|
| Ripple | 6,0 | 9,2 | setzt 6,0 | setzt **erneut 6,0** | 6,0 | unter 1 ms |
| Rain | 150 | 165 | setzt 150 | setzt **erneut 150** (ohne Änderung) | 150 | unter 1 ms |
| CursorTrail | 16 | 20,475 | setzt 16 | setzt **erneut 16** | 16 | unter 1 ms |

- Jede Aktion wird ausgelöst und erreicht den Schreibweg im Dokument.
- Während beider Verringerungen zeigt die Zelle noch den Wert nach dem Erhöhen (z. B. 165, obwohl das Dokument schon 150 hat). Sie wird erst nach einem Oberflächendurchlauf nachgeführt.
- Der Rückgabewert der Aktionen ist `false`, obwohl sie wirken.

### Dieselbe Folge mit Pause nach jeder Aktion

| Effekt | Ende | Dokument geändert |
|---|---|---|
| Ripple | 2,8 | ja |
| Rain | 135 | ja |
| CursorTrail | 11,52 | ja |

Jede Aktion wirkt, und die Verringerungen addieren sich. Ob schon eine deutlich kürzere Pause als etwa 230 ms genügt, habe ich nicht gemessen.

### Gegenprobe: Sperre während ungültiger Eingabe

Je Effekt eine einzelne Erhöhung und eine einzelne Verringerung: Der Schreibweg wird erreicht und abgelehnt, das Dokument bleibt unverändert, die Anzeige zeigt den alten Wert, der Entwurf und der Hinweis bleiben. Bei Music Notes blieb das Dokument ebenfalls unverändert. **Die Eingabesperre funktioniert unter macOS 26.**

### Korrektur meiner früheren Erklärung

Beim Music-Regler (Schrittweite 0,001) addieren sich die beiden Verringerungen trotz veraltet angezeigtem Wert (0,700 → 0,698). Dass er in CI bestand, liegt also nicht nur am Einrasten auf das Raster. Warum sich der gestufte Regler anders verhält, habe ich nicht untersucht. Fog habe ich nicht gemessen.

## Empfehlung (nur Tests, noch nicht umgesetzt)

1. `testControlsWorkAfterTheDraftIsCorrected`:
   - nach der Korrektur prüfen: Hinweis verborgen, kein abgelehnter Entwurf;
   - **eine** Aktion ausführen (Erhöhen, am Maximum Verringern), begrenzt auf die Dokumentänderung warten;
   - Rückgabewert nicht auswerten; Fehlermeldung mit Element, Klasse und Wert.
2. `testNoControlChangesTheDocumentWhileADraftIsRejected` (**gleicher Mangel, wichtiger**): Er prüft erst nach Erhöhen und zweimal Verringern. Würde die Sperre für stufenlose Regler versagen, höbe sich das auf macOS 26 auf und der Test bestünde trotzdem. Künftig nach **jeder einzelnen** Aktion warten und prüfen.
3. Keine Produktänderung.

Fehler B bleibt wie analysiert; nichts Neues stellt das in Frage.

## Grenzen

- VM mit 26.6.2, CI mit 26.7.2.
- Je Effekt nur der erste Regler, den der Test wählt.
- Echte Bedienung mit VoiceOver oder Tastatur nicht geprüft. Zwei Aktionen innerhalb von 1 ms kommen dabei nach meiner Einschätzung nicht vor.

## Zustand nach der Untersuchung

Die Diagnoseänderungen sind entfernt, die VM-Kopie stimmt per Prüfsumme mit den versionierten Dateien des Host-Repositorys überein und ist neu gebaut. Protokolle liegen in `~/WupsyVM/logs`. Host-Repository unverändert, VM weder gestartet noch beendet.

## Entwurf für PROJECT.md (noch nicht eingefügt)

```markdown
### macOS 26 test VM

A UTM virtual machine on the Mac Studio runs targeted tests under macOS 26.

- Access: SSH alias `wupsy-vm`. Keys and the SSH configuration stay outside the
  repository.
- Separate working copy under `~/WupsyVM` in the VM, filled from the versioned
  files of the host repository, which is only read.
- Graphical AppKit, SwiftUI and Metal tests run directly over SSH while the user
  is logged in and the screen unlocked. A run in the Aqua session gave the same
  results.
- Check the environment before a run: `sw_vers`, `xcodebuild -version`,
  `swift --version`. On Nov 29: macOS 26.6.2, Xcode 26.6, Swift 6.3.3.
- The virtual GPU confirms no on-screen Metal presentation, as on GitHub CI.
- Only the project lead starts and shuts down the VM.
- Both software departments may use it, but never edit the same working copy at
  the same time.
- It complements GitHub CI and does not replace the final complete CI run.
```
