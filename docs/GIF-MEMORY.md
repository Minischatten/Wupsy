# GIF-Speicher nach Stoppen und Medienwechseln

Untersuchung zu Arbeitsauftrag 28 auf dem Stand `ca9bc47` (macOS 27.2.1, M4 Max,
2026-12-06), abgenommen am 2026-12-06 **ohne produktive Änderung**. Die
Messdaten und die temporäre Instrumentierung (eine Kopie des Quelltexts mit
Zählern, ein Minimalprogramm) liegen außerhalb des Repositorys und sind nicht
Teil dieser Dokumentation. Einordnung kurz in
[GIF-Wiedergabe](GIF-PLAYBACK.md#verbleibende-einschränkungen).

## Entscheidung

Die bestehende GIF-Implementierung bleibt unverändert (Variante A); ein
Umsetzungsauftrag 28b wird nicht angelegt.

- Nach dem Stoppen und nach Medienwechseln waren alle instrumentierten
  Wupsy-Objekte (Player, Decoder, Bildquelle, Dekodierauftrag, Renderer)
  freigegeben.
- Der verbleibende Speicher blieb über die untersuchten Wiederholungen auf einem
  Plateau.
- Die großen Allokationen stammen laut Allokationsstapel aus ImageIO und
  CoreGraphics; dasselbe Verhalten tritt in einem Minimalprogramm ohne
  Wupsy-Code auf.
- In den untersuchten Fällen wurde **kein Speicherleck nachgewiesen** (`leaks`
  fand keine unerreichbaren Blöcke) und kein kontinuierliches Wachstum. Das ist
  die Grenze des Nachweises, keine allgemeine Zusicherung.
- Die untersuchten Lösungsvarianten stehen in keinem Verhältnis von Aufwand und
  Regressionsrisiko zum Nutzen (siehe unten). Auf Verdacht wird nichts
  eingebaut: keine zusätzlichen Stop-Aufrufe, keine erzwungene Bereinigung.
- Spätere Wiederaufnahme bei konkreten Nutzerberichten über kontinuierliches
  Speicherwachstum, tatsächliche Speicherprobleme oder nicht freigegebene
  GIF-Ressourcen. Eine gezielte Untersuchung unter Speicherdruck kann dann
  sinnvoll sein, ohne Zusage für eine bestimmte Version. Die zurückgestellte
  zweite Optimierungsstufe bleibt zurückgestellt.

## Messgrößen

Nicht miteinander vermischen:

- **Physical Footprint:** `phys_footprint` (`TASK_VM_INFO`, `footprint`). Der vom
  System dem Prozess zugerechnete Speicher (unter anderem dirty Seiten und
  komprimierter Speicher); er ist weder die Summe lebender Allokationen noch der
  virtuellen Größe.
- **Lebende Allokationen:** `malloc_zone_statistics` beziehungsweise
  `heap`/`vmmap` je Zone (Anzahl und Bytes lebender Blöcke).
- **Virtueller Speicher:** reservierte Größe in `vmmap` (virtual), unabhängig
  davon, ob Seiten belegt sind.

Die Anzeige der Aktivitätsanzeige oder der Wupsy-Performanceanzeige ist eine
weitere Messgröße. Werte aus anderen Messungen (22b, 25g) sind nicht unmittelbar
vergleichbar.

## Ressourcenlebenszyklus

- `Renderer` besitzt den `GIFPlayer`; dieser besitzt `NSImageView`, gezeigtes und
  höchstens ein vorbereitetes Bild und den `GIFDecoder`; der Decoder besitzt die
  `CGImageSource` und seine serielle Warteschlange.
- Höchstens ein Dekodierauftrag je Player. `stop()` löscht gezeigtes und
  vorbereitetes Bild und die Ansichtsbilder und schließt den Decoder; ein
  laufender ImageIO-Aufruf läuft aus, sein Ergebnis wird verworfen, danach wird
  die Quelle freigegeben. `Renderer` verfolgt den Abschluss.
- Bei Medienwechseln bleibt der alte Player bis zur Übernahme; danach wird der
  alte Renderer beendet. Playlist, Look-ahead (nur Videoexporte) und
  Display-Wiederherstellung haben keine zusätzlichen Halter für GIF-Bilder oder
  -Quellen eingeführt.

## Messergebnisse

Footprint in MiB, Ausgangszustand des Messprozesses 48 MiB, synthetische GIFs aus
Auftrag 22b und 25g.

| Fall | Spiel | Stop +1 s | +20 s | +60 s | über Ausgang |
| --- | --- | --- | --- | --- | --- |
| 4096² Original (3 Zyklen) | 1182 bis 1231, Spitze 1326 | 1035 | 1034 bis 1035 | 1034 bis 1035 | ≈ 987 |
| 4096² Balanced (2) | 215 / 307 | 203 / 204 | 203 / 204 | 203 / 204 | ≈ 155 |
| 3840 × 2160 Balanced (2) | 185 / 177 | 129 / 130 | 128 / 129 | 128 / 129 | ≈ 80 |
| 1920 × 1080 Balanced (2) | 87 / 104 | 87 / 86 | 87 / 86 | 87 / 86 | ≈ 39 |
| 3200 × 1800 Original (1) | 108 | 108 | 108 | – | ≈ 60 |

- Bei 4096² Original blieben Footprint und lebende Blöcke (28 große Blöcke,
  1708 MiB lebende Allokationen) auch 240 s nach dem Stoppen konstant. Beim
  erneuten Start sanken die lebenden Allokationen zunächst (1708 auf 1227 MiB)
  und stiegen im Spiel auf denselben Spitzenwert (1992 MiB): Wiederverwendung,
  kein Wachstum.
- Medienwechsel Balanced (GIF zu GIF, Bild, Szene, Video, HTML, Abbruch beim
  Start, Ersetzen eines vorbereiteten GIFs, Qualitätswechsel, nachgestellte
  automatische Wechsel): Bei GIF-zu-GIF-Wechseln bleiben nach der Übernahme
  jeweils ein Player, ein Decoder und eine Bildquelle für das neue GIF
  bestehen, während der Übernahme kurz zwei. Null gilt für die Ressourcen des
  abgelösten GIFs, nach dem Stoppen und nach dem Wechsel zu einem anderen
  Medientyp.

## Große Allokationen

Nach dem Stoppen (4096² Original): `Malloc Large`, 28 lebende Blöcke, 1,6 GiB
virtuell, 896 MiB dirty (14 × 64 MiB). Allokationsstapel
(`MallocStackLogging`, nur in einem Zusatzlauf):

| Blöcke | Größe | Stapel |
| --- | --- | --- |
| 14 | 64 MiB (voller 4096²-Canvas) | `CGImageSourceCreateThumbnailAtIndex` → ImageIO `GIFReadPlugin::copyImageBlockSetImp` → `GIFBufferInfo` |
| 14 | 56 MiB (3840²-Bild) | `GIFDecoder.converted` → `CGContextDrawImage` → CoreGraphics `create_image_data_handle` |

Die Zuordnung zu ImageIO und CoreGraphics ist durch diese Stapel gestützt.
`leaks` meldet keine Lecks, alle Blöcke sind erreichbar. Die Referenzkette
(`leaks --trace`) führt über `CGColorTransform` → `CGCMSConverter` →
CoreGraphics-Cache → `ripc_AcquireRIPImageData`. Wegen der konservativen
Zeigersuche ist das eine gut gestützte, aber nicht formal bewiesene Erklärung.
Dateigestützter Speicher spielt keine Rolle (`mapped file` 26 MiB resident,
„Image IO“ 0 MiB resident).

## Minimalprogramm ohne Wupsy-Code

Nur ImageIO und CoreGraphics mit denselben Aufrufen wie der Decoder; nach dem
Loslassen aller Objekte (Footprint des Programms in MiB, über Wartezeit konstant,
kein Wachstum über drei Zyklen):

| Fall | im Spiel (MiB) | danach (MiB) |
| --- | --- | --- |
| 4096²-GIF, Grenze 3840, mit Farbumwandlung | 1096 | 1096 |
| 4096²-GIF, Grenze 3840, ohne Farbumwandlung | 2120 | 2120 |
| 4096²-GIF, Grenze 2560, mit Farbumwandlung | 135 | 135 |
| 3840 × 2160, Grenze 2560 | 70 | 70 |
| 1920 × 1080, Grenze 1920 | 20 | 20 |

Das Verhalten hängt damit nicht an Wupsys Lebenszyklus. Der Rückhalt wächst mit
Canvasgröße und Dekodiergrenze.

## Untersuchte Lösungsvarianten (nicht umgesetzt)

- **Anderer Weg für Skalierung oder Farbumwandlung:** verändert die
  Farbdarstellung und den Dekodierpfad, Vorteil nicht belegt.
- **Niedrigere Dekodiergrenze:** ändert die Qualitätsprofile.
- **Erzwungene Speicherrückgabe (Cache leeren, Druckentlastung):** nach
  Auftragsregeln ausgeschlossen; der tatsächliche praktische Nutzen wurde nicht
  untersucht.
- **Dekodierung in einem Hilfsprozess:** würde die Rückgabe sicherstellen, ist
  aber für 0.9.1 unverhältnismäßig aufwendig und riskant.

Ob eine Verringerung des Restspeichers auf Systemen mit wenig Arbeitsspeicher
praktisch etwas bringt, ist denkbar, aber nicht nachgewiesen.

## Offene Beobachtungen

Keine Umsetzungsaufträge für 0.9.1:

- Ungeklärter Unterschied zwischen den früheren 839 MiB (Auftrag 22b) und den
  hier gemessenen rund 1035 MiB nach dem Stoppen.
- Ein weiterer `stop()`-Aufruf bei bereits gestoppter Wiedergabe gab in den
  Messläufen jeweils etwa 240 MiB lebender Allokationen frei; Ursache nicht
  bestimmt.
- Verhalten unter tatsächlichem Speicherdruck nicht untersucht; nicht belegt,
  dass die Systembibliotheken den Speicher dann zuverlässig freigeben.
- Gemischte Medienfolge aus Auftrag 25g nicht identisch nachgestellt (nur das
  große GIF einzeln).
- `CGImage`-Objekte nicht einzeln gezählt.
- Automatische Medienwechsel nur nachgestellt, nicht über die echte
  Playlist-Steuerung.
- Ältere macOS-Versionen, mehrere physische Bildschirme und Anzeigewechsel nicht
  geprüft; Pausenverhalten nicht erneut untersucht.
