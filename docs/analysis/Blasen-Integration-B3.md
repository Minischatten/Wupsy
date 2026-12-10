# Blasen: produktive Integration (B3)

Stand 2026-12-09, nicht committet. Vertrag und Format: [BUBBLES.md](../effects/BUBBLES.md).
Grundlagen: [B1](Blasen-Analyse-B1.md), [B2e](Blasen-Messung-B2e.md).

## Umfang

Eigener Ebenentyp `bubbles` (Szenenmodell, Codec, Validierung, Budgets, Animationserkennung,
Sichtbarkeit, Zähler), zustandsloses Zeitmodell in Y-aufwärts-Koordinaten
(`WSSBubblesModel`), prozeduraler Renderer (`WSSBubblesRenderer`) in der bestehenden
Kompositionskette, R2 über Szenentextur, Flächenkopie und Leases der Slime-Brechung
(`hasSceneRefraction`). Der Editor behandelt die Ebene sicher (Name „Blasen“/„Bubbles“,
Sichtbarkeit, Öffnen, Speichern, Duplizieren, Grenzprüfung); Hinzufügen und Inspektor gehören
zu B4. Es gibt keine Format- oder Versionsänderung außer der additiven Ebene.

## Prüfung

Gezielte Tests (`WSSBubblesTests`): Roundtrip und strikte Dekodierung, Bereiche und
Budgets, Determinismus und sehr lange Szenenzeiten, verteilter und leerer Start, Tröpfchen nur
mit `tearDroplets`, keine Ressourcen ohne Blasenebene, Rendering aller Material- und
Brechungsvarianten (Pipelines nur bei Bedarf, kein Tröpfchenpuffer ohne Tröpfchen),
synthetische Testwallpaper. Bestehende Suiten zu Fog, Slime-Brechung, Sturmlicht, Codec und
Statik laufen unverändert grün.

Metal-Prüfung auf dem physischen Mac (opt-in:
`WUPSY_BUBBLES_PROBE=<Ordner> swift test --filter WSSBubblesMetalProbeTests`), 2560×1440,
Szene mit Bildebene, 90 Bilder je Variante, 120 Plätze Größe 30…120, Seifenmaterial F2:

| Variante | Grafikregionen | GPU ms/Bild | CPU-Encode ms/Bild | Blasen |
|---|---:|---:|---:|---:|
| Referenz ohne Blasen | 27 | 0,064 | 0,015 | 0 |
| R0 | 27 | 0,149 | 0,184 | 71 |
| R1 | 27 | 0,190 | 0,716 | 71 |
| R2 | 28 | 0,459 | 0,222 | 71 |
| R2, zwei Ebenen | 30 | 0,597 | 0,399 | 136 |
| Platzen mit Tröpfchen | 30 | 0,172 | 0,190 | 68 |
| zurück zu R0 | 30 | 0,178 | 0,180 | 71 |
| Referenz erneut | 30 | 0,052 | 0,011 | 0 |

R0 und R1 erzeugen keine zusätzliche 8-MiB-Region, R2 eine (+1), eine zweite R2-Ebene weitere
(+1). Die Regionen bleiben nach dem Verlassen von R2 gezählt, wie in B2e (Zähler des
Prozesses, kein Beleg für ein Leck). Das Footprint wuchs in der Messfolge mit (231 → 384 MiB);
die Ursache ist nicht getrennt (Zwischenspeicher des Testprozesses, Kopien der Brechung), ein
Leck ist nicht belegt und nicht ausgeschlossen. Die Kodierzeit von R1 im ersten Lauf enthält den
Pipelineaufbau. Nicht gemessen: bestätigte Präsentationen gegen GPU-Abschlüsse (nur der
Testprozess ohne Fenster), Dauerlauf. Beides gehört zur Leistungsmessung nach B4.

## Offen: Flächenbudget (Vorschlag, nicht umgesetzt)

Siehe Abschnitt „Limits“ in [BUBBLES.md](../effects/BUBBLES.md). Eine erzwungene Grenze
könnte Dateien ablehnen und braucht deshalb eine Freigabe.
