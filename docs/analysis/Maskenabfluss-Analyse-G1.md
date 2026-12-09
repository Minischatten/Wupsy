# Maskenbasierter Schleimabfluss – Machbarkeitsanalyse (0.10.0, Auftrag G1)

Stand: 2026-12-08, Ausgangscommit `9c2c510`. Reiner Analysebericht: keine Produktänderung, keine Shader-, Editor- oder
Formatänderung, kein Prototyp, kein Build, keine Tests, keine Messungen, nichts committet. Alle Aussagen zum Code stammen
aus dem Quelltext dieses Stands.

Kennzeichnung: **[N]** nachgewiesen am Code oder in der Dokumentation, **[S]** technische Schlussfolgerung, **[A]**
unbestätigte Annahme oder Schätzung (im Prototyp G2 zu prüfen). Zahlen mit „gemessen“ stammen aus bestehenden Messberichten,
nicht aus diesem Auftrag.

## 1. Zusammenfassung

1. **Machbar, aber nicht „klein“.** Ein Abflusspinsel für gemalte Schleimpfützen lässt sich mit der vorhandenen
   Maskenarchitektur sauber umsetzen: eine zweite, optionale Maske am Pfützen-Layer, im Editor mit demselben Pinsel,
   Radierer und Undo/Redo wie die Schleimmaske. Die Form und Anordnung der Öffnungen kann ohne Mittelpunkte und ohne
   Richtungsfelder aus der Maske abgeleitet werden. [S]
2. **Die Frage „Absenken oder Bewegen?“ trennt zwei Stufen mit sehr verschiedenem Preis.**
   - **Stufe 1, statisch (Loch und Senke):** Die Öffnung wird aus der Schleimform herausgeschnitten, die Oberfläche fällt
     zur Öffnung hin ab. Das lässt sich vollständig auf der CPU in die vorhandene Pfützentextur einrechnen. Es braucht **keine
     zusätzliche GPU-Ressource, keinen Shader-Eingriff und keine Animation**; eine Pfütze ruht weiter ohne laufendes
     Rendern. [N]/[S]
   - **Stufe 2, Bewegung:** Sichtbar „fließender“ Schleim braucht zeitabhängige Darstellung. Mit dem vorhandenen
     Pfützenrenderer geht das nur als **animierte Oberflächenstruktur** (zur Öffnung wandernde Wellen oder verschobenes
     Oberflächenrauschen), nicht als echter Materialtransport. Das verlangt einen zusätzlichen Shaderzweig, eine kleine
     zusätzliche Textur (2 Kanäle) und vor allem: **die Szene wird animiert** (`requiresAnimation` liefert für Pfützen
     bisher `false`). Das ist der dominierende Ressourceneffekt (Abschnitt 10). [N]/[S]
3. **Empfehlung:** Ansatz **B+** (Abschnitt 6): zweite Maske `drainMask`, geodätisches Abstandsfeld zur nächsten Öffnung
   (innerhalb des Schleims), Öffnung als Loch, gebackene Senke in der Höhenkarte (Stufe 1), darauf aufbauend Stufe 2 als
   konvergierende, formabhängige Wellen/Strömung mit der Abstandsphase. Stufe 2 nur nach Prototyp und mit eigenem Schalter
   zur Bewegung. Echter Materialtransport (Ansatz F) und Zustandssimulation (Ansatz G) werden nicht empfohlen.
4. **Der pfadbasierte Abfluss S1–S4 und der Flow-Bildeffekt sind nicht wiederverwendbar** (kein gemeinsamer Code mit
   Masken, keine Kopplung an Schleim). Wiederverwendbar sind: Maskenpipeline und Editor (Pinsel, Radierer, Undo,
   Mask-Overlay), `WSSSlimePuddleField` (Abstandstransformation, Gauß, Höhenlösung, Flächenmarken), die Pfützenvorbereitung
   mit Cache, das Material (`shadeMaterial`) und die Lichtbrechungsvarianten. [N]
5. **Kompatibilität:** WSS-Version 1 bleibt, neu wäre nur ein optionaler Layer-Schlüssel. Ältere Versionen lehnen ein
   Projekt mit diesem Schlüssel als Ganzes ab (strikter Leser), wie bei `drain`/Lichtbrechung; bestehende Projekte bleiben
   unverändert. [N]/[S]
6. **Vorschlag G2:** isolierter Prototyp außerhalb des Produktpfads (Vorschau-Programm wie beim Handbuch, ausschließlich
   synthetische Masken), der die entscheidenden visuellen Fragen (Lesbarkeit der Bewegung, Formtreue bei Schlitz und
   mehreren Öffnungen) und drei technische Fragen (Vorbereitungszeit, Auflösung kleiner Öffnungen, Speicherregionen)
   beantwortet (Abschnitt 14). **Weiteres Vorgehen nur nach Freigabe.**

## 2. Anforderung und Abgrenzung

Gewünscht: In einer gemalten Schleimfläche markiert der Benutzer nur die Abflussöffnung (rund, Schlitz, Gitterrost,
mehrere). Der Schleim soll sich sichtbar auf die Öffnung zubewegen, die Oberfläche sich absenken und im Abfluss verschwinden;
kein Pfad, keine Fließrichtung, keine Flüssigkeitssimulation, keine Bewegung außerhalb des Schleims, Tiefe und
Lichtbrechung erhalten, Öffnungen auch hinter einem Gitterrost darstellbar.

Nicht Teil von G1: Implementierung, Messung, Format- oder Editoränderung. Der Pfadabfluss (`flowEnd: drain`) bleibt
unverändert.

## 3. Untersuchte Komponenten

Alle unter `Sources/Wupsy/`; Shader liegen als Metal-Quelltext in Swift-Strings.

| Bereich | Datei | Befund |
|---|---|---|
| Layer, Konfiguration, Schlüssel | `WSSSlimePuddleLayer.swift` | `WSSSlimePuddleLayer` mit `shape` (`generated`/`custom`) und `mask: WSSNativeImageDefinition?`; `surface`-Schlüssel (`WSSSlimePuddleSurfaceKey`) bestimmt die Vorbereitung; Maske max. 2048 px je Seite |
| Feldberechnung | `WSSSlimePuddleField.swift` | Maske → bilinear auf Textur (≤1024 je Seite + 10 px Rand) → exakte Abstandstransformation (Felzenszwalb) → Vorzeichenabstand → Höhe (gedämpfte Poisson-Lösung) → Normalen; Flächenmarken (`areas`, `reach` 14 Texel) |
| Vorbereitung und Cache | `WSSSlimePuddleRenderer.swift` (`WSSSlimePuddlePrepared`) | eine Textur `rgba16Snorm` (Normal x, y, Abstand/64, Dicke) + eine `r8Uint`-Flächentextur je eindeutiger Oberfläche; schwacher Cache über Schlüssel + SHA-256 der Maske; Höhen-/Normalen-/Masken-Arrays werden nach der Vorbereitung freigegeben, nur der Abstand bleibt |
| Rendern | `WSSSlimePuddleRenderer.swift` (Shader) | **ruhend:** ein Quad, ein Textur-Sample, `shadeMaterial`; **mit Tropfen/Wellen:** `slimePuddleTakingFragment` (Dellen, Wellenringe, Konturwulst, Tropfenaufnahme); Splashes eigene Pipeline; je Variante ein `SLIME_REFRACT`-Kompilat |
| Material | `WSSSlimePrototype.swift` (`materialSource`) | `shadeMaterial(Surface{distance,radius,slope}, …, thickness, …)`: Neigung → Licht, **Dicke → Transparenz und Glanz** |
| Lichtbrechung | `WSSSlimeRefraction.swift` | Szenentextur + Kopie je brechender Ebene, Framebuffer-Fetch, Versatz = Neigung × Stärke, zur Kontur ausgeblendet; Pfützenbereich wird aus der Geometrie berechnet |
| Animation der Szene | `WSSScene.swift` (`requiresAnimation`) | `case .slimePuddle: return false` – „Without impacts a puddle rests“; Tropfen anderer Quellen machen die Szene animiert |
| Maskenmodell | `WSSMaskModel.swift`, `WSSScalarMaskTarget.swift`, `WSSMaskManagement.swift` | `WSSMaskSlot` (ripple, clouds, rain, fog, puddle); ein Ziel = Layer + Slot; `maskContext`, `settingMask`, `canManageMask` je Slot |
| Maskenbearbeitung | `WSSMaskCanvasSession.swift`, `WSSMaskStroke.swift`, `WSSMaskCanvasOverlay.swift`, `WSSMaskCanvasTools.swift` | Pinsel/Radierer in Szenenpixeln für `.puddle`, Strich als Transaktion, Overlay zeigt Maske in einer Farbe (`WSSEditorOverlayAccent.selected`) |
| Formbearbeitung | `WSSSlimePuddleShapeEditing.swift` | Formwechsel, **„Malfläche erweitern“ (ganze Maskenpixel, Layer wächst mit)**, `replaceSlimePuddleMask` = ein Undo-Schritt für Maske + Layerwerte |
| Dateiformat | `WSSSceneDocument.swift`, `WSSSceneEncoding.swift` | strikte Schlüsselliste je Layertyp (`decoder.fields`), `maskDefinitions` und `referencedPaths` sammeln Maskenressourcen für Prüfung, Speichern, Backup |
| Treffer/Aufnahme | `WSSSlimePuddleInteraction.swift` | Tropfentreffer auf Basis des behaltenen Vorzeichenabstands und der Flächenmarken |
| Pfadabfluss (nur Wiederverwendungsprüfung) | `WSSSlimeFlowRenderer.swift`, `WSSSlimeFlow.swift` | Körper aus Kapselketten entlang eines Pfades; **bindet keine Maskentextur**; Verjüngung auf der CPU |
| Flow-Bildeffekt (nur Wiederverwendungsprüfung) | `WSSFlowEffect.swift`, `WSSVectorField*.swift`, `WSSFlowRegion*.swift` | Richtungsfelder für Bilder, kein Bezug zu Schleim |

## 4. Erkenntnisse aus dem Bestand

1. **Die Pfütze ist ein ruhender Körper.** Ein Quad, eine statische Textur, kein Zeitbezug; nur fallende Tropfen
   (`WSSSlimePuddleInteraction`, analytisch aus der Szenenzeit) bringen Bewegung. Alle Frames folgen allein aus der Szenenzeit
   und gespeicherten Werten, es gibt keinen Zustand zwischen Frames. [N] Eine Zustandssimulation (Flüssigkeitsgitter,
   Ping-Pong-Texturen) passt nicht zu dieser Projektregel. [S]
2. **Die Textur trägt vier Werte je Texel:** Normale x, y, Vorzeichenabstand/64 und Dicke. Die Dicke ist eine reine Funktion
   des Abstands (`smoothstep(-1, 6, -signed)`, bei der Erzeugung berechnet). [N] Ein Kanal ist also im Prinzip
   frei; ihn zu nutzen würde das Aussehen der Kontur minimal ändern (Interpolation vor statt nach der Glättung) und die
   byteidentische Wiedergabe bestehender Pfützen verlieren. Nicht empfohlen, nur als Speicheroption vermerkt. [S]
3. **Alle Formeigenschaften entstehen auf der CPU bei Maskenänderung.** Höhe und Normalen werden aus der Maske gerechnet
   (Poisson-Dämpfung, 2×Glättung) und als Normalentextur gebacken; der Shader zeichnet nur noch. Ein zusätzlicher Einfluss
   auf die Höhe (etwa eine Senke) kostet im Betrieb nichts. [N]
4. **Materialdarstellung:** Die Neigung (`slope`) steuert Licht, Glanz und – über `rim` – Alpha; die Dicke (`thickness`)
   steuert Transparenz (0,45…1,0 der Materialdeckkraft) und Glanz. „Absenkung“ ist darstellbar als zur Öffnung geneigte
   Normale, abnehmende Dicke und ein Herausschneiden der Kontur (`coverage` aus dem Vorzeichenabstand). [N]
5. **Ein Konturversatz im Shader existiert schon:** Der Wellen-/Treffer-Fragmentshader verschiebt `distance` um einen
   Wulst, verändert die Normale um eine Wellenableitung (`push`) und begrenzt beides. Dieselbe Technik trägt animierte
   Wellen zur Öffnung. [N]
6. **Masken sind Einzel-Slot-Ziele:** `WSSMaskTarget` = Layer + Slot; jede Maskenaktion löst über `maskContext` und
   `settingMask` auf. Eine zweite Maske braucht einen neuen Slot und je einen Zweig in `maskContext`, `settingMask`,
   `maskManagementTarget`, Pinselgrößen- und Overlay-Logik. Überschaubar, aber mehrere Stellen. [N]
7. **Ressourcenbesitz:** Maskenressourcen laufen über `maskDefinitions` (Prüfung der Verträge, `referencedPaths`,
   Speichern unter, Backup). Eine zweite Maske muss dort zusätzlich eingetragen werden, sonst würde sie beim Speichern
   unter oder im Backup fehlen. Duplikate teilen sich die Maskendatei, bis eine geändert wird; gespeicherte Masken werden nie
   überschrieben. [N]
8. **„Malfläche erweitern“ verändert Layergröße und Maske gemeinsam** und rechnet in ganzen Maskenpixeln des jeweiligen
   Maskenschritts. Eine zweite Maske mit anderen Abmessungen würde dabei gebrochene Pixelanzahlen erzeugen. Beide Masken
   müssen deshalb dieselben Abmessungen behalten (Abschnitt 11). [S]
9. **Aufwand der Vorbereitung ist bekannt:** größte individuelle Maske rund 152 ms (gemessen, Slime-Performance-Dokument).
   Vorbereitung läuft nach dem Strich, nicht je Zeigerereignis, wird bei neuer Maske abgebrochen/ersetzt und bis zu dreimal je
   Änderung ausgeführt (Prüfung, Canvas, Live-Vorschau), wo sich Lebensdauern überlappen wiederverwendet. [N]
10. **Auflösungsgrenzen:** Pfützenfläche bis 4096 px je Seite, Maske bis 2048, vorbereitete Textur bis 1024 je Seite. Striche
    schmaler als etwa zwei Texel können verschwinden, Lücken schließen sich. Das gilt ebenso für kleine Öffnungen. [N]

## 5. Drei Arten von Bewegung

Die Vorgabe verlangt, zu unterscheiden:

| Art | Was geschieht | Mit der Pfützendarstellung möglich? |
|---|---|---|
| **Optische Absenkung (statisch)** | Normale und Dicke zeigen eine Senke, die Öffnung ist ein Loch | Ja, vollständig auf der CPU in die Textur gebacken; ohne Laufzeitkosten |
| **Animierte Oberflächenstruktur** | Wellen, Streifen oder verschobenes Oberflächenrauschen laufen zur Öffnung; das Material selbst bleibt, nur seine Zeichnung wandert | Ja, mit zusätzlichem Shaderzweig und Abstandsphase; liest sich als „es fließt“, wenn die Zeichnung deutlich genug ist [A] |
| **Materialtransport** | Schleimmasse (Körper) bewegt sich nachweisbar zur Öffnung | Nur durch zusätzliche, getrennt gezeichnete Körper (Ansatz F) oder Simulation (G); mit den Projektregeln schlecht vereinbar |

Wichtig: Die glatte Schleimoberfläche hat kaum Zeichnung (Normale + niederfrequente Welligkeit mit 78/37 px Wellenlänge,
[N]). Reine Welligkeit erzeugt den Eindruck von Wellen, nicht den von fließendem Schleim. Ob verschobene Welligkeit
(entlang der Abstandsphase) genügt, ist die zentrale **visuelle Frage von G2**. [A]

## 6. Lösungsansätze

### A – Maskenabfluss nur als Loch ohne Senke

Öffnung wird aus der Schleimmaske herausgerechnet (Schleim ∧ ¬Abfluss), das vorhandene Feld erzeugt Rand und Normale wie
bei einem inneren Konturrand. **Nachteil:** Das vorhandene Höhenprofil erhebt sich zum Rand hin (Randwulst, wie bei jeder
Kontur); die Öffnung wirkt wie ein Loch im Teig, nicht wie ein Abfluss. Keine Bewegung. Nur als Zwischenschritt von B sinnvoll.

### B – Geodätisches Abstandsfeld zur Öffnung, Senke gebacken, Bewegung aus der Abstandsphase (empfohlen)

Aus den Öffnungsmasken wird ein Abstandsfeld D berechnet, das **innerhalb der Schleimfläche** läuft (geodätisch: um
Buchten und Engstellen herum, nicht durch Leere; z. B. Fast Sweeping auf der Texturgitter, CPU). Daraus:

1. **Loch:** Öffnungstexel gehören nicht zum Material; Kontur wird antialiasiert wie die Schleimkontur.
2. **Senke (Stufe 1):** Die Höhe wird vor der Normalenberechnung um einen glatten Abfall in D vermindert; die Normalen zeigen
   dann zur Öffnung. Die Dicke nimmt zur Öffnung ab. Alles gebacken, keine Zusatztextur.
3. **Bewegung (Stufe 2):** Im Shader läuft eine Phase `φ = D·k + t·v` (v in Szenenpixeln/Sekunde): zur Öffnung konvergierende
   Wellenfronten, ergänzt um verschobenes Oberflächenrauschen. Rund ergibt Ringe, ein Schlitz parallele Bänder, mehrere Öffnungen
   treffen sich an den natürlichen Grenzlinien (Voronoi-artig). Die Richtung ist −∇D (aus D oder gespeichert).

Stärken: formabhängig ohne Mittelpunkte, mehrere Öffnungen automatisch, nicht zusammenhängende Flächen ohne Öffnung bleiben
ruhig, Richtungs- und Pfadangaben entfallen. Schwächen: D hat an den Mittelachsen zwischen Öffnungen Knicke (Glättung nötig);
Bewegung ist Zeichnung, kein Transport.

### B′ – wie B, aber Poisson-Potenzial statt Abstand

Statt D wird ein glattes Potenzial gelöst (jede Schleimfläche „regnet“, Öffnungen sind Senken, Ränder ohne Fluss). Der
Fluss ist glatt über Einzugsgebiete, Geschwindigkeit wächst zur Öffnung. Passt gut zum vorhandenen Löser (`inflate`),
braucht aber eine Neumann-Randbedingung (neu) und eine Umrechnung der Phase (die Wellenlänge schrumpft sonst zur Öffnung,
die Fronten werden dort langsamer – entgegen dem Wunsch). Bessere Übergänge, höherer Aufwand. Option für G2 als Vergleich.

### C – Flow-Map-Verschiebung eines prozeduralen Details

Eine Geschwindigkeitstextur (2 Kanäle) verschiebt prozedurales Oberflächenrauschen mit zwei überblendeten Phasen
(Flow-Map-Technik). Wirkt am ehesten wie fließendes Material und folgt beliebigen Strömungen, kostet aber je Pixel mehrere
Rauschauswertungen, braucht Phasenrücksetzung (sichtbare Zyklen) und die beschriebene Geschwindigkeitstextur. Teil von
Stufe 2 in B, falls reine Abstandswellen nicht überzeugen.

### D – Erkennung zusammenhängender Abflussbereiche, je ein Mittelpunkt/Radius

Je Öffnung eine Zielposition (Schwerpunkt) und radiale Bewegung. Einfach, aber **Schlitze und Gitter wirken wie
Punktabflüsse**; unregelmäßige Formen und Anordnungen werden verfälscht. Genau das, was die Vorgabe vermeiden will.
Nicht empfohlen.

### E – Zusätzliche Renderdurchläufe oder Rechenpass

Zusätzlicher Pass für Fluss/Absenkung (z. B. Vorberechnung eines Geschwindigkeitsfeldes je Frame). Nicht nötig: Die
Berechnung hängt nur von statischen Feldern und der Szenenzeit ab und passt in das Pfützenfragment. Ein weiterer Pass
würde Zwischentexturen und Encoder-Wechsel kosten und widerspricht den bisherigen Speicherergebnissen (Phase 1.4, 1.5b).
Nicht empfohlen.

### F – Materialkörper entlang automatisch erzeugter Strömungslinien

Aus D werden Stromlinien abgeleitet und mit dem vorhandenen Oberflächenfluss (Kapselketten, `flowEnd: drain`) gezeichnet.
Würde echten Körpertransport zeigen und den S1–S4-Code wiederverwenden. **Aber:** zusätzliche Schleimkörper liegen
halbtransparent auf der Pfütze (doppelte Deckung), sind nicht an die Maske gebunden, unterliegen den Segment- und
Kapselbudgets (32 Segmente je Szene), brauchen automatische Pfaderzeugung und Verschmelzung mit der Pfütze, und erzeugen
viele Randfälle (Engstellen, Mehrfachöffnungen). Aufwand und Risiko hoch, Ergebnis ungewiss. Nicht empfohlen; als Rückfall
nur denkbar.

### G – Zustandssimulation (Gitter-Flüssigkeit)

Widerspricht der Regel „alle Frames folgen allein aus der Szenenzeit“, braucht Ping-Pong-Texturen und dauerhaften Speicher.
Ausgeschlossen.

### Vergleich

| Kriterium | A Loch | **B/B+ Abstand** | B′ Potenzial | C Flow-Map | D Mittelpunkt | F Körper |
|---|---|---|---|---|---|---|
| Visuelle Qualität (Erwartung) | gering | mittel bis gut [A] | gut [A] | gut [A] | schwach bei Schlitzen | gut, riskant |
| Formabhängigkeit | nur Kontur | ja | ja | ja | nein | begrenzt |
| Mehrere Öffnungen/Übergänge | – | Knicke, glättbar | glatt | glatt | schlecht | schwer |
| Bedienung | Pinsel | Pinsel | Pinsel | Pinsel | Pinsel + Punkte | Pinsel |
| Wiederverwendung | hoch | hoch (Löser, Cache, Material) | hoch | mittel | mittel | S1–S4, aber unpassend |
| Komplexität | klein | mittel | mittel bis hoch | hoch | klein | sehr hoch |
| Zusatzressourcen (GPU) | keine | Stufe 1 keine, Stufe 2 klein | wie B | wie B + Rechenlast | klein | Körperbudgets |
| Risiko für Bestehendes | klein | klein bis mittel | mittel | mittel | klein | hoch |

## 7. Empfohlene Architektur (Ansatz B+, zweistufig)

**Datenmodell.** Layer-Schlüssel `drainMask` (Bilddefinition wie `mask`, 8-Bit-Graustufen/opak, `linear`/`clamp`, ≤2048 px);
nur wirksam bei `shape == custom` (bei erzeugter Form wie `mask` behalten und geprüft, aber nicht angewandt). Eine leere
Abflussmaske wird beim Schreiben entfernt (Schlüssel fehlt, keine verwaiste Datei).

**Vorbereitung** (`WSSSlimePuddleField`, erweitert um die Abflussmaske; Schlüssel und Cache um deren Pfad/Prüfsumme):
Abflussmaske bilinear auf dasselbe Gitter wie die Schleimmaske → Sitz der Öffnung (nur Texel in oder neben Schleim zählen
als Keim) → geodätisches D innerhalb Schleim ∪ Öffnung → leichte Glättung an den Mittelachsen → Loch, Senke in der Höhe,
Dicke → Normalen. Danach unverändert Textur, Flächenmarken, Cache.

**Stufe 1 (Loch + Senke):** nur Vorbereitung; Rendern und Szenenlogik unverändert.

**Stufe 2 (Bewegung):** zusätzliche Textur `rg16Snorm` (Phase/D und ggf. Richtung) nur für Pfützen mit Abfluss, ein
zusätzlicher Fragmentzweig, per Funktionskonstante je Pipeline zugeschaltet (kein dauerhafter Kosten für Pfützen ohne
Abfluss), Variante mit Lichtbrechung entsprechend; `requiresAnimation` wird für sichtbare Pfützen mit Abfluss und
eingeschalteter Bewegung wahr. Bewegung wirkt nur auf Pixel mit Deckung; außerhalb des Schleims gibt es keine Bewegung. [S]

**Zusammenspiel mit Tropfen:** Tropfen- und Wellenlogik arbeiten mit demselben Vorzeichenabstand; ein Loch ist dort einfach
kein Material. Einen Tropfen, der auf die Öffnung fällt, würde die Pfütze nicht aufnehmen. Ob das gewünscht ist, ist offen
(Abschnitt 13). [S]

**Gitterrost:** Der Rost ist Teil des Hintergrundbildes oder einer Bildebene. Liegt er **über** der Pfütze (normale
Ebenenreihenfolge, bestehende Funktion), fließt der Schleim sichtbar unter den Stäben ab; die Abflussmaske muss die
Schlitze nur grob treffen. Liegt er darunter, gibt das Loch den Blick auf ihn frei. Beides ohne neue Funktion. [S]

## 8. Problemfälle und automatische Behandlung

| Fall | Behandlung (Empfehlung) |
|---|---|
| runde, rechteckige, längliche, unregelmäßige Öffnung | D bildet die tatsächliche Form ab; Schlitz → parallele Fronten, rund → Ringe [S] |
| mehrere nahe Öffnungen | gemeinsames D; Knicke an Mittelachsen werden leicht geglättet; Sehr kleine Zwischenstege können sich schließen (Auflösungsgrenze) |
| nicht zusammenhängende Schleimflächen | je Fläche eigenes D; Fläche ohne Öffnung bleibt ruhig (kein Keim) |
| Öffnung am Rand der Schleimfläche | Kerbe in der Kontur, der Schleim läuft zu ihr; kein Sonderfall |
| Öffnung teilweise außerhalb | nur der Teil in/neben Schleim wirkt; Rest ohne Wirkung |
| Öffnung ganz außerhalb, ohne Kontakt | keine Wirkung; im Editor kenntlich machen (andere Overlayfarbe), keine Fehlermeldung |
| sehr kleine Öffnung (<~2 Texel) | auf einen Mindestradius angehoben (Schätzung 1,5 Szenenpixel); sonst verschwindet sie wie dünne Striche [A] |
| sehr große Öffnung | Loch groß, Rest fließt zu ihr; vollständige Entleerung ist Entscheidung des Benutzers, keine Sonderbehandlung |
| schmale Verbindungen | geodätisches D läuft hindurch; unter ~2 Texel Breite kann die Verbindung in der Vorbereitung abreißen (bestehende Grenze) |
| nachträgliche Änderung/Löschen der Abflussmaske | eigener Undo-Schritt, Schleimmaske bleibt unberührt; Löschen = Schlüssel entfällt |
| unterschiedliche Auflösungen | beide Masken werden auf die Pfützenfläche gestreckt und aufs Texturgitter abgetastet; Abmessungen der Masken gleich halten (Abschnitt 11) |

## 9. Bedienung und Editor

Vorschlag: Im Pinselbereich der Individuellen Form kommt eine Umschaltung **„Zeichnen: Schleimfläche | Abfluss“**
(`Picker`, segmentiert) hinzu. Pinsel, Radierer, Größe, Strichlogik, Undo/Redo und Abbruch bleiben dieselben. Die Schleimmaske wird
beim Abfluss-Zeichnen nicht verändert; der Abfluss erscheint im Overlay in zweiter Farbe, die Schleimfläche bleibt sichtbar.
Maskenmenü: „Abfluss entfernen“; **kein** Füllen, **kein** Import für den Abfluss (kein Nutzen, mehr Randfälle). [S]

Parameter: **keine** zwingend. Kandidaten, die erst nach G2 begründet werden können: ein Schalter „Bewegung“ (Ressourcengrund,
Abschnitt 10), ein Regler „Stärke (%)“ für Senke und Bewegungsamplitude, „Geschwindigkeit (px/s)“ (Einheitenregel). Ohne
G2-Ergebnis nicht festlegen. Texte DE/EN und VoiceOver-Beschriftungen sind Pflicht (Lokalisierungsregel). Ebenso müssen die
Anleitung und das integrierte Handbuch (Schleim-Kapitel) ergänzt werden.

Wiederverwendbar: gesamte Strichtransaktion, Overlay-Shader (nur Farbe parametrieren), Pinselgröße in Szenenpixeln, Undo über
`replaceSlimePuddleMask`/Maskenaktionen. Neu: Slot `.puddleDrain`, Zweige in `maskContext`/`settingMask`/Verwaltung,
Umschaltung, Texte.

## 10. Ressourcen und Leistung (Schätzungen, nicht gemessen)

**Stufe 1.** CPU nur bei Maskenänderung nach dem Strich: geodätisches D (Fast Sweeping, 4 Durchläufe × wenige Iterationen,
bis ~1 Mpx) etwa **+50 bis +150 ms** zur bestehenden Vorbereitung (bisher rund 152 ms gemessen für die größte Maske) [A].
Temporär zusätzlich etwa 4 bis 8 MB Arbeitsspeicher während der Vorbereitung (Float-Felder), danach freigegeben [A]. GPU je
Frame: **keine Änderung**, Pfützen ohne Animation bleiben ohne laufendes Rendern. Texturen: keine neuen. Die zweite Maske kostet
bis zu 4 MB Rohdaten (2048²) während der Vorbereitung bzw. beim Malen; Pinseltransaktion wie bisher (~5 Byte/Texel, nur für die
aktive Maske).

**Stufe 2.** Zusätzlich:

- **Szene wird animiert.** Das ist der größte Posten und nicht abflussspezifisch: Eine Szene, die nur aus ruhenden Pfützen
  besteht, kostet heute praktisch nichts (Standbild: 0 Präsentationen/s, 0,08 % eines Kerns; gemessen, „A0-background“).
  Laufendes Rendern mit 30 FPS in vergleichbaren Schleimszenen: etwa 5,5 bis 5,8 % eines Kerns, rund 0,2 ms CPU-Kodierung,
  rund 0,3 ms GPU je Frame und rund 210 MiB mehr Footprint (gemessen, Szenen „A0b“, „G-C1/G-C2“; die Szenen sind nicht
  identisch, nur Größenordnung). Ein Schalter „Bewegung“ erlaubt, Stufe 1 ohne diese Kosten zu behalten.
- **GPU je Frame:** Zusatzaufwand je Pixel der Pfütze (1 Textur-Sample, wenige trigonometrische Terme, optional zwei
  Rauschauswertungen); bei sehr großen Pfützen im Bereich von einigen Zehntel ms [A]. Mit Lichtbrechung zusätzlich die
  bestehenden Kopier- und Fortsetzungsdurchgänge (unverändert; gemessen 0,17 → 0,27 ms GPU mit einer brechenden Fläche).
- **Texturen:** je Pfütze mit Abfluss eine `rg16Snorm`-Textur, 4 Byte/Texel; typisch unter 1 MB, höchstens ~4,2 MB bei 1024²;
  zusammen mit der bestehenden 8 Byte/Texel-Textur. Maximal 8 Pfützen je Szene begrenzen die Summe. [S]
- **Grafikregionen:** Metal legt Regionen zu 8 MiB an; ob eine kleine zusätzliche Textur eine neue Region öffnet, ist ungeprüft
  (Grundlast 24 Regionen laut Speicheruntersuchung). Prüfpunkt G2. [A]
- **Mehrere Pfützen/Öffnungen:** Kosten wachsen mit der Pfützenfläche, nicht mit der Zahl der Öffnungen (D ist ein Feld).
- **Freigabe:** Texturen hängen am schwach gehaltenen Cache `WSSSlimePuddlePrepared` und werden wie bisher mit der
  letzten haltenden Szene freigegeben; Pause hält die Szenenzeit an, Stopp und Schließen des Editors geben Szene und
  Texturen frei (bestehende Mechanismen). Nichts Neues zu verwalten, wenn die Textur in `WSSSlimePuddlePrepared` liegt. [S]
- **Frühere Speicheroptimierungen:** Stufe 1 berührt sie nicht. Stufe 2 darf weder Zwischenrenderziele noch Blit-Kopien
  einführen (Phase 1.4/1.5b); der Fragmentzweig nutzt die bestehende Renderpass-Kopie der Lichtbrechung.

## 11. Dateiformat und Kompatibilität

(Keine Änderung in G1; nur Konzept.)

- **Neuer optionaler Layer-Schlüssel `drainMask`**, ausgelassen, wenn kein Abfluss existiert. WSS-Version 1 bleibt. Bestehende
  Projekte laden und speichern unverändert (Schlüssel fehlt). [S]
- **Ältere Versionen:** Der Leser ist strikt (`decoder.fields`), ein unbekannter Schlüssel lässt das Projekt als Ganzes
  scheitern, wie bei `flowEnd: drain` und den Lichtbrechungsschlüsseln. Keine stillschweigende Deutung. Die Alternative,
  den Abfluss als zweiten Kanal in dieselbe PNG zu legen, wird **abgelehnt**: Ältere Versionen läsen den Rotkanal und
  ignorierten den Rest stillschweigend. [N]/[S]
- **Validierung:** gleiche Bildvertrags-Prüfung wie `mask` (8 Bit, linear, clamp, nicht gemipmappt, `uvScale` [1, 1], ≤2048
  je Seite); fehlende, beschädigte oder anders große Datei → Laden schlägt fehl (wie bei `mask`). Empfehlung: **gleiche
  Abmessungen wie `mask`** verlangen (Erweiterung der Malfläche rechnet in ganzen Maskenpixeln); beim Import einer neuen
  Schleimmaske mit anderer Größe müssen beide Masken gemeinsam behandelt werden (Abfluss mitskalieren oder verwerfen mit
  Rückfrage; offen, Abschnitt 13).
- **Ressourcenbesitz:** `maskDefinitions` und `referencedPaths` um `drainMask` ergänzen; dadurch folgen Speichern unter,
  Backup (`BACKUP-FORMAT.md` beschreibt Assets über Pfadreferenzen) und Wiederherstellung automatisch. Prüfen: Teilen von
  Duplikaten und „Gespeicherte Masken werden nie überschrieben“ auch für den Abfluss. [N]/[S]
- **Limits:** Anzahl Pfützen (8) unverändert; Budgetprüfung (128-MB-Bild-Budget, 4-MB-Maskenbyte-Grenze je Pfütze) um die
  zweite Maske erweitern.
- **Undo/Redo:** Jeder Strich, „Abfluss entfernen“ und „Malfläche erweitern“ ein Schritt, bei Erweiterung beide Masken im
  selben Schritt (`replaceSlimePuddleMask` liefert nur eine Maske zurück und muss erweitert werden).

## 12. Risiken

1. **Visuelle Überzeugungskraft der Bewegung** (Abschnitt 5) ist unbewiesen. Falls Abstandswellen nicht als „Fließen“ gelesen
   werden, bleiben Flow-Map-Details (C) oder nur Stufe 1. [A]
2. **Animation der Szene** ändert das Ruheverhalten von Pfützen-Wallpapern; Mitigation: Schalter, Standard offen.
3. **Auflösung kleiner Öffnungen** (Gitter mit schmalen Schlitzen, große Pfützen): Texturgitter ≤1024 → mehrere Szenenpixel je
   Texel; Gitterrost-Ebene darüber verdeckt Randfehler.
4. **Knicke in D an Mittelachsen** (Wellenfronten laufen sichtbar zusammen); Glättung kann Monotonie schwächen.
5. **Mehrere Stellen am Maskenmodell** (Slot, Kontext, Management, Overlay, Erweiterung, Backup-Referenzen): Gefahr, eine
   Stelle zu vergessen. Gegenmaßnahme: Tests je Stelle.
6. **Lichtbrechung:** Wellen im Normalenfeld verstärken das Flimmern des gebrochenen Hintergrunds; Stärke begrenzen.
7. **Shader-Kompilate:** je Variante (ruhend/nehmend, mit/ohne Lichtbrechung, mit/ohne Abfluss) ein weiteres Kompilat;
   Funktionskonstanten statt Makros halten die Zahl klein. [A]
8. **Gemeinsames Risiko aller Schleimarbeiten:** Speicherstände aus 0.9.1 (−136/−56/−45 MiB) dürfen nicht zurückfallen;
   Abschlussmessung nach Stufe 2 nötig.

## 13. Offene technische Fragen

1. Trägt reine Abstandsphase mit verschobenem Rauschen sichtbar „fließenden Schleim“, oder braucht es Flow-Map (C)?
2. Geodätischer Abstand (B) oder Poisson-Potenzial (B′): Welcher Look an Einzugsgrenzen und Engstellen?
3. Vorbereitungszeit des geodätischen D bei 1024²; reicht Fast Sweeping auf der CPU (ohne Mehrfachvorbereitung zu spüren)?
4. Kleinster noch sichtbarer Abfluss bei Pfützen 1000 px und 4000 px; Mindestradius.
5. Öffnet die Zusatztextur eine neue 8-MiB-Region?
6. Was geschieht mit Tropfen, die auf die Öffnung fallen (durchfallen lassen oder „einsinken“ wie in die Pfütze)?
7. Verhalten beim Import einer neuen Schleimmaske mit abweichender Größe, wenn schon ein Abfluss existiert.
8. Soll ein Abfluss auch bei erzeugter Form möglich sein (Abfluss ohne Malen der Form)? Empfehlung: nein, vorerst nur bei
   Individueller Form.
9. Ein Schalter „Bewegung“ und seine Voreinstellung; Verhalten in Standbildern, Vorschaubildern und Pause (Zeit 0 oder
   eingefrorene Phase).
10. Funktioniert der Abfluss im Handbuch/Anleitung als eigenes Kapitel oder im Schleimkapitel?

## 14. Vorschlag für den isolierten G2-Prototyp

**Ziel:** die Fragen 1 bis 5 und 9 beantworten, ohne Produktpfad, Format oder Editor zu berühren.

- **Rahmen:** eigenständiges Vorschauprogramm außerhalb des Produktziels (wie `ManualPreview` bei H3), nur synthetische
  Masken, keine Benutzerdateien, keine Bibliothek.
- **Umfang:**
  1. CPU: geodätisches D (Fast Sweeping) und Potenzial B′ auf einem Gitter bis 1024², Loch, gebackene Senke; Ausgabe als
     Textur im vorhandenen Texturformat; Wiederverwendung von `WSSSlimePuddleField` durch Kopie der benötigten Teile.
  2. Metal: minimaler Fragmentzweig mit Phase aus D (Wellen) und Variante mit verschobenem Rauschen; ein Schalter für Flow-Map
     zum Vergleich; mit und ohne Lichtbrechung.
  3. Testmasken: runder Abfluss, Schlitz, Gitter mit 5 Schlitzen, zwei nahe Abflüsse, Abfluss am Rand, Abfluss ohne Kontakt,
     zwei getrennte Flächen (eine ohne Abfluss), schmale Engstelle, sehr kleine und sehr große Öffnung, unregelmäßige Form,
     Pfütze 400 px und 3000 px.
  4. Ausgabe: Standbildreihen (Stufe 1) und kurze Schleifen (Stufe 2) zur Bewertung durch den Projektverantwortlichen.
- **Messungen (nur nach gesonderter Freigabe):** Vorbereitungszeit je Maske, Texturgröße, ein kurzer Lauf zu GPU-Zeit und
  Grafikregionen (`vmmap`) mit/ohne Abfluss, beides mit den vorhandenen Messwerkzeugen.
- **Abnahmekriterien:** Bewegung zur Öffnung in jedem Testfall erkennbar und formtreu; kein Fluss außerhalb der Fläche;
  keine sichtbaren Wiederholungs- oder Knickartefakte in Standardfällen; Vorbereitung ≤ ca. 300 ms bei 1024²; keine
  zusätzliche Region oder Begründung.
- **Danach (G3, nur nach Freigabe):** Stufe 1 produktiv (Format, Slot, Editor, Tests, Doku DE/EN), Stufe 2 nur bei bestandenem
  Prototyp.

## 15. Empfehlung

Umsetzen als **B+ in zwei Stufen**, beginnend mit einem G2-Prototyp. Stufe 1 (Loch und Senke) ist ein kleines, risikoarmes
Gestaltungsmittel ohne Laufzeitkosten und bereits für „Abfluss hinter einem Gitterrost“ wertvoll. Stufe 2 (Bewegung) ist
gestalterisch der eigentliche Gewinn, kostet aber Animation und Shaderkomplexität und sollte erst nach G2 entschieden werden.
Wenn G2 zeigt, dass Zeichnung ohne Körpertransport nicht als Fließen gelesen wird, bleibt Stufe 1 als eigenständiges Ergebnis;
das ist ausdrücklich ein sinnvolles Ende.
