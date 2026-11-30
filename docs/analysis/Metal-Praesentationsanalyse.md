# Fehlende Metal-Präsentationsbestätigungen

> Historischer Bericht vom 30. November 2026, Stand `c8b7d4b`. Die Untersuchung
> ist abgeschlossen: Phasen 1, 2 und 2.1 sind abgenommen, die dokumentierten
> Einschränkungen akzeptiert. Die geltenden Regeln stehen in [METAL-PRESENTATION.md](../METAL-PRESENTATION.md).

## Phase 1: Ursachenanalyse (abgenommen)

### Ergebnis

Ist ein Wupsy-Fenster vollständig verdeckt, schließt die GPU jeden Frame ab, aber
Metal meldet `presentedTime = 0`. Damit ließen sich bekannte Testfehlermeldungen
gezielt auslösen und durch Entfernen der Verdeckung wieder beseitigen. Ein
Rendererfehler wurde nicht gefunden.

- Klasse A (erwartetes Systemverhalten): nachgewiesen.
- Klasse B (unzureichender Testaufbau): nachgewiesen.
- Klasse C (Rendererfehler): in keiner geprüften Bedingung beobachtet.
- Dass alle früheren sporadischen Fehler durch Verdeckung entstanden, ist sehr
  wahrscheinlich, aber nachträglich nicht beweisbar.

Mac Studio (M4 Max, macOS 27.2, ein Display 3840 × 2160 bei 120 Hz), aktive
Reproduktion rund 7 Minuten. Safari, Claude, Mail, Terminal und Steam liefen,
keine reguläre Wupsy.

### Vorgeschichte

- Echte Renderstillstände beim Wechsel der Vorschaugröße (MetalKit-Timer,
  umgehängte View). Sie sind korrigiert und traten nicht auf.
- Sporadisch keine bestätigte Präsentation nach Fensterwechseln (Slime hängend,
  Faden, Oberflächenfluss). Wiederholungen bestanden.
- Phase 4.6 A: zwei Läufe ohne Präsentation bei rund 30 GPU-Abschlüssen je
  Sekunde, parallel lief eine zweite Wupsy.
- Frühere Beobachtungen stehen in der
  [Slime-Entwicklungshistorie](../history/SLIME-DEVELOPMENT.md#observations-for-the-metal-investigation).

### Messwerte

Ein temporärer Test steuerte die Editor-Vorschaufläche (Surface Flow) und den
Desktop-Renderer, mit eigenen Abdeckfenstern aus demselben und aus einem zweiten
Prozess. „Null“ heißt Callback mit `presentedTime = 0`.

| Editor-Vorschau, laufend | Eingereicht | GPU fertig | Bestätigt | Null |
|---|---:|---:|---:|---:|
| sichtbar, App inaktiv | 74 | 74 | 73 | 0 |
| sichtbar, App aktiv | 75 | 75 | 76 | 0 |
| halb verdeckt | 76 | 76 | 75 | 0 |
| voll verdeckt, eigener Prozess (5 s) | 153 | 153 | 0 | 153 |
| wieder sichtbar | 77 | 77 | 77 | 0 |
| voll verdeckt, anderer Prozess (4 s) | 121 | 121 | 0 | 121 |
| normale Ebene, fremdes Fenster darüber | 77 | 77 | 0 | 77 |
| Wechsel zur großen Vorschau, sichtbar | 75 | 75 | 74 | 1 |
| Wechsel zur großen Vorschau, verdeckt | 135 | 135 | 0 | 135 |
| Rückwechsel, verdeckt | 136 | 136 | 0 | 136 |

| Desktop-Renderer | Eingereicht | Bestätigt | Null |
|---|---:|---:|---:|
| allein | 76 | 76 | 0 |
| zweiter Renderer darüber, derselbe Prozess | 120 | 0 | 120 |
| fremdes Fenster auf gleicher Ebene darüber | 121 | 0 | 121 |
| teilweise verdeckt | 79 | 78 | 0 |
| normales App-Fenster darüber | 78 | 0 | 78 |
| wieder frei | 76 | 75 | 0 |

- Draw-Callbacks liefen in allen laufenden Phasen weiter, Drawables und
  Renderpässe fehlten nie. Abweichungen von ±1 sind Frames an der Messgrenze.
- Erste Bestätigung 17 bis 61 ms nach dem Aufdecken. Ein pausierter
  Einzelschritt unter Verdeckung wurde beim Aufdecken nachgezeichnet.
- Callbacks trafen höchstens 2 ms verzögert ein.
- Unveränderte strenge Tests scheiterten allein durch ein fremdes Abdeckfenster
  („No confirmed Metal presentation after transfer“, „Metal did not confirm
  presentation for forward in the normal preview“, „All callbacks were zero
  before the window lifecycle check“) und bestanden ohne es.
- Ohne Verarbeitung der AppKit-Ereignisse meldete `occlusionState` im Testprozess
  jedes Fenster als nicht sichtbar, und es kamen keine Occlusion-Meldungen an.

### Nebenbefunde und Grenzen

- Pause bei verdecktem Desktop: Szenenzeit 27,20 s → 23,98 s (letztes bestätigtes
  Bild). Später entschieden: siehe
  [verbindliches Ziel](../ARCHITECTURE.md#native-desktop-pause).
- Nur Codelesen, nicht reproduziert: Eine Sichtbarkeitsmeldung während des dritten
  offenen Versuchs eines pausierten Bildes würde ignoriert.
- Produktklassen im Testprozess statt in der gestarteten App; bewertet wurde
  `presentedTime`, nicht das Monitorbild.
- Nicht geprüft: Spaces, Vollbild-Apps, Bildschirmschlaf, Sperre, mehrere
  Displays, Safari selbst. VM nicht gestartet.
- Zwischen zwei Desktop-Phasen wechselte die Occlusion-Meldung zweimal für etwa
  0,4 s schnell hin und her. Ursache unbekannt.

Probeprogramm und Protokolle liegen außerhalb des Repositorys im
Messdatenordner `Metal-Praesentation-Phase-1_c8b7d4b`.

## Phase 2: Testaufbau und Diagnose (abgenommen)

Umgesetzt wurden nur Tests und Benchmark-Werkzeuge; der App-Code blieb
unverändert. Strenger Lauf auf demselben Mac.

| Gegenprobe | Ergebnis |
|---|---|
| sichtbare Vorschau, App inaktiv | bestanden |
| gewöhnliches Fenster davor (eigenes und fremder Prozess) | bestanden |
| vollständig verdeckt vor der Prüfung | Fehler „test window is occluded“, 36 GPU-Abschlüsse, 0 bestätigt |
| während der Prüfung verdeckt | Fehler „test window is occluded“ |
| wieder sichtbar, groß, zurückgewechselt, pausierter Einzelschritt | bestanden |
| geeignetes Fenster, aber nichts gezeichnet | Fehler „No GPU work: no draw callback“ |
| fremdes Fenster auf höherer Ebene über echten Transfer-, Einzelschritt- und Probe-Tests | Fehler „test window is occluded“ |
| 55 betroffene und neue Tests, streng | bestanden |
| dieselben Klassen mit `WallpaperTransitionTests` und `SceneMetricsTests`, nicht streng (86 Tests) | bestanden, 2 Prüfungen auf dem Bildschirm ausgelassen |

Während der Gegenproben bestand die erste Fassung der Vorabprüfung bei einem
gerade verdeckten Fenster, weil der Occlusion-State noch veraltet war. Sie
verlangt seitdem einen etwa 100 ms stabilen Zustand.

Dass GPU-Arbeit bei sichtbarem Fenster ohne Bestätigung bleibt, ließ sich nicht
herstellen; diese Einordnung ist durch einen Test der Klassifikation belegt.

## Phase 2.1: Benchmark-Validierung (abgenommen)

Die animierten Abschnitte der Blöcke `editor` und `stability` verlangen jetzt
bestätigte Präsentationen. Die Fensterzustandserfassung des Messprogramms lief
einmal real (Debug-Build, 3-s-Abschnitte, fremdes Abdeckfenster):

| Zustand | Einreichungen / bestätigt je laufendem Abschnitt | Erfasst |
|---|---|---|
| Editorfläche sichtbar | 91 / 91, 90 / 90 | nicht gelesen (bestätigt) |
| Editorfläche verdeckt | 91 / 0, 90 / 0 | nach dem Intervall: Occlusion nicht sichtbar, `isVisible` wahr |
| wieder sichtbar | 91 / 90, 91 / 91 | nicht gelesen; Kontrolllesung: sichtbar |
| Desktop sichtbar / verdeckt / wieder | 91 / 91, 91 / 0, 91 / 90 | verdeckt: Occlusion nicht sichtbar |

Pausierte Abschnitte hatten in allen Fällen keine Einreichung. Gegenproben mit
diesen und künstlichen Berichten sowie die Fortsetzung mit Ersatzprozessen
anstelle der Messblöcke bestanden. Kopien liegen im Messdatenordner
`Metal-Praesentation-Phase-2.1_c8b7d4b`.
