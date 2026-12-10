# Luft- und Seifenblasen – Machbarkeits- und Architekturanalyse (0.10.0, Auftrag B1)

Stand: 2026-12-09, Ausgangscommit `1e133f2` (zielgebundene Schleimtropfen T1 bis T4 abgeschlossen). Reiner Analysebericht:
keine Produktänderung, kein Prototyp, kein Shader, keine Änderung am Szenenformat, am Renderer, am Editor oder an anderen
Effekten, keine Builds, keine Tests, keine Messungen, kein Commit. Alle Aussagen zum Code stammen aus dem Quelltext und der
Dokumentation dieses Stands. Dieses Dokument ist eine historische Analyse, keine technische Regel.

Kennzeichnung der Aussagen:

- **[N]** nachgewiesen am bestehenden Code oder in der bestehenden Dokumentation (Fundstelle genannt).
- **[S]** technische Schlussfolgerung aus [N], nicht am Code geprüft.
- **[A]** unbestätigte Annahme oder Schätzung. Jede [A] ist im Prototyp B2 zu prüfen.
- **[R]** Rechnung aus genannten Annahmen. Keine Messung.

Messwerte stammen ausschließlich aus bestehenden Berichten und sind als solche markiert. In diesem Auftrag wurde nichts
gemessen. Wo von Kosten die Rede ist, sind es Größenordnungen aus Rechnung oder Annahme.

## 1. Zusammenfassung

1. **Machbar, mit überschaubarem technischem Risiko, wenn der Effekt zustandslos und ohne Rechen-Durchgang gebaut wird.**
   Alle drei Erscheinungsformen (dekorative Blasen, Unterwasser-Luftblasen, Seifenblasen) lassen sich mit einem gemeinsamen,
   prozeduralen Material ohne externe Texturen darstellen. [S]
2. **Empfohlene Architektur: ein neuer eigener Ebenentyp (`bubbles`), nicht eine Erweiterung von Slime.** Der Zustand jeder
   Blase wird auf der CPU als reine Funktion von Seed, Slot und Szenenzeit berechnet (Muster Slime-Zeitplan und Splashes), die
   GPU schattiert nur: **ein instanzierter Zeichenaufruf je sichtbarer Ebene** im bestehenden Render-Durchgang, bei Bedarf ein
   zweiter für Zerplatz-Tröpfchen. Kein Compute-Durchgang, kein Blit, keine persistente GPU-Zustandstextur. [S]
3. **Szenenstart ohne Warten ist ohne Mehraufwand lösbar:** Jeder Slot hat ein festes Zeitgitter mit Phasenversatz und
   Ereignissen auch vor Zeit 0. Zu Zeit 0 liegt dann bereits der Gleichgewichtszustand vor, in dieser Frage anders als
   beim Slime-Zeitplan, der erst bei 0 beginnt. Pause, Fortsetzen, Editor-Einzelbildschritt und Bibliotheksminiatur
   (Zeit 0) folgen daraus ohne eigene Logik. [S]
4. **Der teuerste Teil ist nicht das Blasenmaterial, sondern die echte Hintergrundbrechung.** Die Brechung über die
   bestehende Schleim-Lichtbrechung (Szenentextur plus Kopie je Ebene) ist [N] funktional wiederverwendbar, kostet aber zwei
   Texturen in Ausgabegröße (gemessen 7,6 / 29,3 / 64,8 MiB bei Eco / Balanced / Original, Bestandsbericht) und für eine über
   die ganze Szene verteilte Blasenebene eine Bereichskopie der gesamten Ausgabefläche. [N]/[S]
5. **Drei Brechungsstufen innerhalb desselben Effekts sind sinnvoll** (Abschnitt 5.4): **R0** ohne Hintergrundbrechung
   (Standard, keine Zusatzressource), **R1** Brechung des gewählten Hintergrundbildes durch direktes Abtasten seiner Textur
   (keine Szenentextur, keine Kopie, kein Zusatzdurchgang; Einschränkung: sieht nur dieses Bild), **R2** vollständige
   Szenenbrechung (Stufe des Bestands, teuer). Eine weitere Spielart **R2′** (Szenentextur nur lesen, kein Kopie-Pool) spart
   eine Textur, ist aber eine unerprobte Idee. [S]/[A]
6. **Die Speichererfahrung von 0.9.1 gibt klare Konstruktionsregeln vor:** keine Blit- oder Compute-Arbeit neben dem Rendern
   (je +17 belegte 8-MiB-Regionen, gemessen), keine großen thread-lokalen Arrays im Fragment-Shader (+7 Regionen bei
   640 Byte je Thread, gemessen), Kopien als Renderdurchgang. Diese Regeln sind mit dem empfohlenen Entwurf erfüllbar. [N]/[S]
7. **Zerplatzen** ist rein zeitanalytisch machbar (Haut zieht sich zusammen oder reißt auf, wenige Tröpfchen), ohne Verlauf
   und ohne neue Ressourcen. Für 24, 30 und 60 FPS gilt eine Entwurfsregel: Dauer mindestens etwa 0,25 s, die stärkste
   Änderung im ersten Drittel. Bei 24 FPS sind das dann etwa 6 Bilder. [R]/[S]
8. **Nicht weiterverfolgen:** GPU-Simulation mit Zustandspuffer oder Compute, Hintergrundunschärfe über Mip-Pyramide oder Blit,
   spektrale Dünnschichtintegration mit vielen Wellenlängen, Blasentexturen, Kollisionen (laut Auftrag ausgeschlossen).
9. **Integrationsaufwand ist hoch, aber vorhersehbar:** ein neuer Ebenentyp berührt Szenenmodell, Dokument/Codec, Validierung,
   Renderer, Editor (Hinzufügen, Inspektor, Canvas-Region, Live-Vorschau), Lokalisierung, Anleitungen in zwei Sprachen und
   Tests. Der Slime-Abfluss S1 hat das bereits als „neuer Layertyp, großer Aufwand“ eingeordnet (Abschnitt 14 dort). Zeitangaben
   werden nicht gemacht.
10. **Vorschlag B2:** ein isolierter visueller Prototyp (eigenes Vorschauprogramm wie bei G2, ausschließlich synthetische
    Hintergründe) in zwei Stufen: erst die Bildfragen (Material, Bewegung, Schillern, Zerplatzen, Brechungsstufen), dann die
    Ressourcenmessung mit produktgleicher Durchgangsstruktur (Abschnitt 12).

## 2. Anforderung und Abgrenzung

Neuer nativer Effekt für animierte Luft- und Seifenblasen, gedacht auch als Ersatz für statisch eingezeichnete, transparente
Blasen in Wallpapern. Ein gemeinsamer Effekt mit verschiedenen Gestaltungsmöglichkeiten, nicht mehrere unabhängige Effekte.
Die konkrete Ausgestaltung ist nicht beschlossen; die Eigenschaften des Auftrags sind Untersuchungsgegenstand.

Nicht Teil dieses Auftrags: Implementierung, Prototyp, Formatänderung, Umbau bestehender Effekte, Kollisionen, Verschmelzen
und gegenseitige Beeinflussung von Blasen, vollständige Physiksimulation. Die endgültige Auswahl von Materialien,
Bewegungsmodellen, Parametern und Funktionen erfolgt erst nach visueller Prüfung durch den Projektverantwortlichen.

## 3. Bestandsaufnahme der Architektur

### 3.1 Szenenmodell und Zeichenreihenfolge

- Ebenen sind ein geschlossenes Enum `WSSSceneLayer` (Bild, Rain, Trail, Storm, Starfield, Slime, Slime-Pfütze, Fog, Music
  Notes), 1…128 Ebenen je Szene, gezeichnet von der ersten zur letzten (`WSSScene.swift`, Format-Dokument). [N]
- Die Zusammensetzung (`WSSStaticResources.encodeComposition`) läuft in **einem** Render-Encoder über alle Ebenen mit einer
  `if case`-Kette je Ebenentyp. Der Encoder wird nur dort beendet und wieder aufgenommen, wo Lichtbrechung oder
  Zwischenstufen von Bildeffekten es verlangen. [N]
- Das Ziel ist `bgra8Unorm`, SDR, `framebufferOnly = true` (`WSSStaticPlayer.configureMetalView`); die Drawable-Textur kann
  daher nicht gelesen werden. Das ist der Grund für die Szenentextur bei Lichtbrechung und Sturm-Beleuchtung. [N]
- Ein neuer Ebenentyp bedeutet deshalb zwingend Änderungen an dieser Kette, am Enum, an `requiresAnimation`,
  `performanceContentCounts` (`SceneContentCounts.swift`), an den privaten Teil-Initialisierern von `WSSStaticResources`
  (Teilen von Renderern bei Transform- und Vorschau-Änderungen) und am Dokument-/Codec-Pfad. Das Muster ist an Starfield
  (Typ, Renderer, Editor, Format) und Music Notes ablesbar. [N]

### 3.2 Vorhandene Partikel- und Animationseffekte

| Effekt | Mechanismus | Zeit | Budget | Eignung als Vorlage |
|---|---|---|---|---|
| Starfield | unveränderlicher, geseedeter Instanzpuffer, ein instanzierter Aufruf, Animation analytisch (Driftphase, Funkelphasen CPU-reduziert in `Double`) | Szenenzeit | 8 Ebenen, 65 536 Sterne je Szene | **Vorlage für Puffer, Instanzierung, Phasenreduktion** |
| Rain | geseedete Population mit Tiefengruppen, Region mit Maske, Instanzzahl vorab begrenzt | Szenenzeit | 8192 Instanzen je Szene | Vorlage für Region, Dichte, Tiefengruppen |
| Music Notes | Atlas-Sprites, Instanzpuffer je Seed (2 KiB), Region mit Wrap und Rand-Ausblendung, optional Bézier-Pfad mit Tiefenwechsel gegenüber einem Bild | Szenenzeit, eine normierte Phase je Ebene | 8 Ebenen, 512 Noten | **Vorlage für Region, Pfad-Editor (`WSSPathLayer`), Hover/Schaukeln, Tiefe vor/hinter einem Bild** |
| Slime | CPU-Zustand aus Szenenzeit (`WSSSlimeSchedule`, SplitMix64-Ströme), kein Verlauf, Material `shadeMaterial`, optionale Lichtbrechung, Spritzer nur aus Zeit und Wellen berechnet | Szenenzeit | 16 Ebenen, Fallbudgets | **Vorlage für zustandslose Ereignisse, Material und Brechung** |
| Fog | Shader-Ebene mit optionaler Maske | Szenenzeit | – | Vorlage für Ebenenmaske |
| Storm | geseedeter Blitz, optionale globale Beleuchtung über Szenentextur | Szenenzeit | 8 Ebenen | Quelle des Leasing-Musters |
| CursorTrail | Zustand im Player, vom Zeiger abhängig | Spielzeit | 4096 Partikel gesamt | **keine** Vorlage (zustandsbehaftet) |

Gemeinsamer Nenner [N]: alle Effekte außer dem Cursor-Trail sind **Funktionen von Seed und Szenenzeit**, ohne GPU-Zustand und
ohne Verlauf. Das ist laut Architekturdokument eine Grundregel („per-event attributes are deterministic functions of
persisted seeds“, `PROJECT.md`). Blasen sollen dieser Regel folgen.

Der Zufallsgenerator ist SplitMix64 mit je Eigenschaft eigenem Strom (`WSSSlimeSchedule.Stream`, `WSSRainRandom`); die
Ströme sind festgeschriebene Verträge, Goldwerte stehen in Tests. Neue Blasenströme brauchen eigene Kennungen. [N]

### 3.3 Zeit, Pause, Spielerwechsel

- Pause friert das zuletzt gesendete Bild samt Szenenzeit ein und stellt beides gemeinsam wieder her; ein pausierter Player
  hält keine laufende Zeichenschleife und keinen Screenshot (`ARCHITECTURE.md#native-desktop-pause`). Das Fortsetzen
  zeichnet das erste neue Bild zur eingefrorenen Zeit. [N]
- Ein verdeckter Desktop pausiert nicht; Szenenuhr und Rendern laufen weiter, auch ohne Präsentationsbestätigung
  (`METAL-PRESENTATION.md`). [N]
- Der Editor kann Einzelbilder zu einer Zeit rendern (`stepEditorFrame(to:)`); der Player gibt Ressourcen beim Stoppen frei,
  unveränderliche vorbereitete Ressourcen dürfen innerhalb ihrer Lebensdauer geteilt werden. [N]
- Bibliotheksminiaturen werden bei Zeit 0 gerendert, die Bibliotheksdetailvorschau läuft live. [N]
- Schlussfolgerung [S]: Ein Effekt, der seinen Zustand allein aus Seed und Zeit ableitet, braucht für Pause, Fortsetzen,
  Einzelbild, Miniatur und Spielerwechsel **keinen eigenen Code**. Ein Effekt mit fortgeschriebenem GPU-Zustand bräuchte
  dagegen Rücksetzen, Einfrieren und Wiederaufnahme.
- Die Bildraten der Profile sind 24 (Eco), 30 (Balanced) und 60 (Original) FPS, die maximale Renderbreite 1280, 2560 und 8192
  px (`Performance.swift`). [N]
- **Gleitkommagenauigkeit.** Die Szenenzeit läuft als `Double` über Tage. In `Float` beträgt die Auflösung bei 1·10⁵ s etwa
  8 ms, bei 3·10⁵ s etwa 31 ms (Rechnung aus 24 Bit Mantissenbreite). Starfield und Music Notes reduzieren deshalb Phasen auf der
  CPU in `Double`. Blasen mit eigenen Periodenlängen müssen das ebenfalls tun. [R]/[S]

### 3.4 Lichtbrechung, Szenentextur und Leases (Slime, 6.3 und 0.9.1)

[N] aus `SLIME.md#light-refraction`, `WSSSlimeRefraction.swift`, `WSSStormLightingRenderContext.swift`,
`WSSStaticResources.encode`:

- Nur mit sichtbarer brechender Ebene (`WSSScene.hasSlimeRefraction`) wird die Szene in eine geleaste Szenentextur gezeichnet
  und am Ende in die Ausgabe kopiert. Ohne sie gilt der direkte Durchgang: keine Textur, keine Kopie, kein zusätzlicher
  Durchgang, keine kompilierte Pipeline.
- Vor jeder brechenden Ebene endet der Encoder, nur die Fläche der Ebene plus größtem Versatz wird als **kleiner
  Renderdurchgang** in eine zweite geleaste Textur kopiert (`encodeCopy`, Scissor, kein Blit), die Ebene wird darüber neu
  gezeichnet. Die brechenden Pipelines lesen Kopie und Ziel (Framebuffer-Fetch `[[color(0)]]`); Ergebnis
  `shaded + (target + shifted − straight) × (1 − alpha)`.
- Szene und Kopie leben je in einem eigenen Pool mit zwei In-Flight-Slots (`inFlight = 2`), Grenze 256 MiB, Texturen
  `bgra8Unorm`, privat, in Ausgabegröße. Misslingt ein Lease, wird ohne Brechung gezeichnet.
- Die Brechungsvarianten der Slime-Renderer werden beim ersten Gebrauch kompiliert (`WSSSlimeRefractionKit.lazy`).
- Die Verallgemeinerung auf andere Ebenentypen ist **nicht** vorhanden: `hasSlimeRefraction`, `startRefraction` und die
  Flächenberechnungen kennen nur Slime-Ebenen. Eine Blasenbrechung über diesen Weg braucht einen kleinen, klar umrissenen
  Eingriff in die Zusammensetzung (Abschnitt 5.4). [N]

Gemessene Werte des Bestands (nicht aus diesem Auftrag; Mac Studio M4 Max, `SLIME-PERFORMANCE.md`):

| Zustand | Wert |
|---|---|
| Zwischentexturen Szene + Kopie | 7,6 / 29,3 / 64,8 MiB (Eco / Balanced / Original) |
| Lichtbrechung, GPU je Frame (Balanced, 6.3) | 0,27 ms (eine Fläche), 0,40 ms (vier Flächen) |
| Lichtbrechung, Prozess-CPU Kodierung (0.9.1, nach Umstellung) | etwa 0,27 bis 0,34 ms |
| theoretischer Speicherverkehr je Encoder-Wechsel | bei 2560 × 1440 etwa 2 × 14,1 MiB, bei 30 FPS rund 0,85 GiB/s je brechender Ebene (Rechnung im Bestandsbericht) |

### 3.5 Speichererfahrung 0.9.1

[N] aus `SLIME-PERFORMANCE.md#grafikregionen-im-laufenden-rendern-091` (M0 bis M9):

- Jede laufende Szene belegt 24 Regionen „owned unmapped (graphics)“, auch in einer minimalen Metal-Anwendung ohne Wupsy-Code.
  Das ist kein Wupsy-Spezifikum.
- **Jede Blit- oder Compute-Arbeit neben dem Rendern löst 17 weitere Regionen aus** (rund 136 MiB). Dieselbe Kopie als
  Renderdurchgang bleibt bei 24.
- **Ein thread-lokales Array im Fragment-Shader** (`Body bodies[16]`, 640 Byte je Thread) löste 7 Regionen aus; der Zusammenhang
  war linear (rund 96 MiB je KiB pro Thread).
- Eine pausierte Szene belegt 0 Regionen; Pause gibt den Footprint praktisch frei.
- Ungeklärt bleibt die interne Metal-Struktur, die Übertragbarkeit auf andere Chips und macOS-Versionen.

Konsequenzen für Blasen [S]:

1. Kein Compute-Durchgang und kein Blit für Simulation, Sortierung, Partikelverwaltung oder Mip-Erzeugung.
2. Kein Fragment-Shader mit Arrays (Listen von Nachbarblasen, Paletten als Array, Rauschtabellen). Konstante Tabellen als
   `constant`-Adressraum sind zu unterscheiden von thread-lokalem Speicher, aber die Probe ist ohnehin im Prototyp
   vorgesehen (Abschnitt 12, Schritt B2c/B2e).
3. Kopien wie beim Bestand als Renderdurchgang.
4. Jede neue Variante wird mit der bestehenden `vmmap`-Methode auf die Zahl der belegten Regionen geprüft (Soll: 24 ohne
   Brechung).

### 3.6 Szenenformat und Limits

- WSS v1 bleibt beim Hinzufügen neuer Ebenentypen; ältere strikte Leser lehnen neue Typen und Felder als Ganzes ab. Das ist
  die gelebte Praxis (Rain, Storm, Starfield, Fog, Music Notes, Slime, `drain`, Lichtbrechung). Ein Ebenentyp `bubbles`
  wäre eine rein **additive** Änderung ohne Migration. [N]/[S]
- Szenenbudgets sind explizit und werden bei Validierung und im Editor erklärt (`WSSEditorLimit`): Beispiele Music Notes
  8 Ebenen/512 Noten, Starfield 8/65 536, Slime 16. Das Muster für ein Blasenbudget besteht. [N]
- Texturen und Assets: 8192 je Achse, 32 Mi Pixel, 128 MiB Bild-Budget. Eine prozedurale Blase braucht **keinen** Asset-Eintrag.
  Nur optionale Bezüge (Hintergrundbild für R1 über eine Ebenenkennung, Emissionsmaske) würden Abhängigkeiten schaffen. [N]/[S]
- Die Zeichenreihenfolge ist Painter-Order; Music Notes und Slime-Oberflächenfluss können zusätzlich über `depthID` hinter und
  vor einem Bild gezeichnet werden (`WSSMusicNotesDepth.plan`). [N]

### 3.7 Editor und Inspektor

Die Integrationsfläche eines Ebenentyps ist an Starfield und Music Notes messbar [N] (Zählung der Fundstellen im Quelltext,
Stand `1e133f2`): Dateien, die das jeweilige Stichwort enthalten: Starfield 23, Music Notes 41, Slime 55 (grobe Zählung, keine Aufwandsmessung). Dazu gehören: Hinzufügen-Menü
(`WSSEditorView`), Dokumentoperationen (`WSSEditorDocument`, `…LayerEditing`, `…TransformEditing`), Parameter-Steuerelemente
mit Fein-Slidern und numerischer Eingabe (`…ParameterControls`), Canvas-Rechteck mit Griffen (`WSSStormCanvas`,
`WSSCanvasView`), Live-Vorschau (`WSSPreviewView`), Szenenzähler, Limit-Meldungen, Lokalisierung (Deutsch und Englisch
verbindlich, `PROJECT.md`), Anleitungen je Effekt in beiden Sprachen, Handbuchkapitel, README und Website-Aussagen zur
Effektzahl.

Wiederverwendbar im Editor [N]:

- Region (achsenparalleles Rechteck, Ecken- und Mittelgriffe) wie bei Music Notes und Starfield.
- Gemeinsame Bézier-Pfad-Bearbeitung über das Protokoll `WSSPathLayer` (Zeichenfläche, Gesten, Undo, Inspektor).
- Tiefenwechsel-Steuerung (`WSSMusicNotesDepthControls`), nur sinnvoll für Pfadmodus mit einem Bild.
- Farbwahl, Farbzwischenablage, Fein-Slider, Einheitenregeln (`INSPECTOR-UNITS.md`): Rate in Partikeln je Sekunde,
  Strecken und Größen in Szenenbildpunkten, Zeit in Sekunden, Winkel in Grad.

Die statische Editorfläche zeigt Effekte nicht; Music Notes zeigen dort Ruhezustand, die Live-Vorschau die Bewegung. Für Blasen
wäre die Darstellung bei Zeit 0 ohne Mehraufwand möglich (Abschnitt 6.7). [N]/[S]

## 4. Wiederverwendbare Komponenten

| Komponente | Wiederverwendung | Anmerkung |
|---|---|---|
| Szenenuhr, Pause, Editor-Einzelbild | ohne Änderung | zustandsloser Effekt braucht nichts |
| SplitMix64 und Stromverträge | Generator ja, neue Ströme | `WSSSlimeSchedule.events` selbst **nicht**: es kennt keine Ereignisse vor Zeit 0 und hat Slime-Ströme |
| Instanzierter Aufruf, Puffer, Quad-Vertex | Muster Starfield/Music Notes | kein Code-Teilen nötig |
| Per-Frame-Daten | Muster Slime-Fluss, Pfützen, Spritzer (`setVertexBytes`, kleiner Puffer je Frame) | Inline-Konstanten bis 4 KiB |
| `shadeMaterial` (Slime) | **Ansatz** (zwei Reflexionsrichtungen, Rand, Tönung), nicht der Code | Slime-Material ist ein dicker Körper; Blasen sind dünne Schalen |
| Lichtbrechung | Verfahren und Lease-Pool ja, Aufrufstellen müssen verallgemeinert werden | Abschnitt 5.4 |
| Region und Canvas-Griffe | ja | wie Music Notes/Starfield |
| `WSSPathLayer` und Pfad-Editor | optional für Bahnen | Pfadbahn ist **nicht** erste Wahl (Abschnitt 6.2) |
| `depthID` hinter/vor Bild | nicht für die erste Stufe | Ebenenreihenfolge reicht (Abschnitt 6.4) |
| Maskenpipeline (Fog, Slime) | optional für Emissionsmaske | später, nicht in B2 |
| Slime-Zielbindung, Abfluss, Pfützen | nein | keine fachliche Verbindung |
| CursorTrail | nein | zustandsbehaftet |

Bestehende Effekte müssen **nicht** umgebaut werden. Die einzige Berührung bestehender Dateien in der Zusammensetzung ist
die Verallgemeinerung der Lichtbrechungsprüfung (`hasSlimeRefraction`) und der Fläche der Kopie, und nur wenn Stufe R2
gewählt wird. R0 und R1 brauchen sie nicht. [S]

## 5. Materialdarstellung

### 5.1 Gemeinsame Geometrie

Eine Blase ist ein Quad (Instanz), dessen Fragment-Shader aus den lokalen Koordinaten `p` im Einheitskreis ableitet [S]:

- Abstand `r = |p|`, Kugelnormale `n = (p.x, p.y, √(1 − r²))`. Die Räumlichkeit entsteht allein aus `n`.
- **Leichte dynamische Verformung** ohne Geometrieänderung: eine analytische, zeitabhängige affine Verzerrung von `p` vor
  der Normalenberechnung, `p′ = R(φ)·diag(1+ε, 1−ε)·R(−φ)·p` mit `ε = ε₀·sin(ωt+ψ)`, optional eine zweite Mode
  `r(θ) = R(1 + ε₂·cos(2(θ−φ)))` für „zitternde“ Seifenblasen und Abflachung mit der Steiggeschwindigkeit für Luftblasen.
  Kosten: wenige ALU-Operationen je Fragment. [A]
- **Weiche Kontur und Glühen**: Außenbereich des Quads (Rand des Einheitskreises bis etwa 1,2 R) für einen weichen Hof; das
  Quad wird entsprechend größer gezeichnet.
- **Tiefenwirkung** durch Größe, Geschwindigkeit, Deckkraft und Randschärfe (Abschnitt 6.4). Unschärfe der Blase selbst ist
  eine breitere analytische Kontur, kein Bildfilter.

Alle drei Formen sind SDR und nutzen den bestehenden vormultiplizierten Alpha-Mischmodus (`one`, `oneMinusSourceAlpha`) wie
Music Notes. Reiner Zusatzglanz (Highlights, Glühen) lässt sich im vormultiplizierten Ausgang mit kleinem Alpha als additiver
Anteil schreiben. [N] (Mischmodus der Music-Notes-Pipeline)/[S]

### 5.2 Die drei Erscheinungsformen

**A – Dekorative Blasen.** Transparente Mitte, weiche Reflexionen, leuchtende Kontur.

- Rand: `rim = pow(1 − n.z, k)` bestimmt Deckkraft und Randhelligkeit; Mitte nahezu transparent.
- Reflexionen: zwei breite Glanzlichter mit unterschiedlicher Ausrichtung nach dem Muster des Slime-Materials (Schlüssel- und
  Füllicht, `smoothstep` auf `dot(n, L)`, siehe `shadeMaterial` in `WSSSlimePrototype.swift`). Optional ein kleines
  Gegenlicht an der gegenüberliegenden Innenseite (häufiges Zeichenmotiv).
- Glühen: weicher Außenhof, optional farbig. Mit „Kontur leuchtet“ als Parameter.
- Reicht in aller Regel ohne Hintergrundbrechung. Kosten: gering. [S]

**B – Unterwasser-Luftblasen.** Räumlich wirkende, charakteristisch gerandete Blasen mit leichter Verformung, optional mit
echter Brechung.

- Optik einer Luftblase in Wasser: dunkler bis kontrastreicher Randring (Totalreflexion, Lichtbrechung), kräftiges kleines
  Glanzlicht, innen fast klar, das Hintergrundbild erscheint verkleinert und seitenverkehrt/kopfstehend. [A: Aussehen aus
  allgemeinem optischem Wissen, im Prototyp visuell zu bestätigen]
- **Ohne echte Brechung** (günstige Annäherung): dunkler Randring als Verlauf der Deckkraft, Glanzlichter, leichte Tönung
  der Mitte mit der Hintergrundfarbe des Szenenhintergrunds oder einer Parameterfarbe. Wirkt auf strukturierten Bildern
  flach, aber glaubwürdig auf ruhigen Verläufen. [S]
- **Mit Brechung:** Abtastung des Hintergrundes bei `uv − k · n.xy · f(r)` mit negativem Versatz (Verkleinerung) im Inneren
  und verstärktem Versatz zum Rand. Das ist dieselbe Rechnung wie der Slime-Versatz (`slope × reach`), nur mit anderem
  Vorzeichen und Profil. [N] (Slime-Formel `refractedMaterial`)/[S]
- Verformung: flachere, schwingende Form beim Aufsteigen, analytisch (5.1).

**C – Seifenblasen.** Farbig schillernde, dünnhäutige Blasen mit zeitlich veränderlichen Farbverläufen.

- Dünnschichtinterferenz: Reflexionsfarbe folgt aus Schichtdicke `d` und Betrachtungswinkel (Abschnitt 5.3).
- Schichtdicke `d(x, y, t)`: Verlauf von dünn oben nach dick unten (Drainage, „schwarzer Film“ oben nur bei sehr dünner Haut),
  überlagert von langsam wandernden Wirbeln (zeitabhängiges Rauschen niedriger Frequenz in Blasenkoordinaten), plus
  Zeitversatz je Blase. Alle Anteile analytisch.
- Hohe Transparenz, schwache Grundreflexion (Fresnel-Reflexion einer Schale liegt bei senkrechtem Einfall bei wenigen
  Prozent und steigt zum Rand), Fenster-Reflexe als zwei bis drei weiche Lichtflächen. [A: Zahlenbereiche aus
  allgemeinem optischem Wissen, nicht aus dem Repository]
- Brechung ist bei einer Seifenblase optisch nahezu vernachlässigbar (dünne Haut). R0 ist daher für C die richtige
  Voreinstellung; „optionale Brechung“ wirkt nur als leichter Linseneffekt. [S]

### 5.3 Dünnschichtinterferenz: drei Genauigkeitsstufen

| Stufe | Verfahren | Ressourcen | Geschätzte Fragmentkosten [A] | Bewertung |
|---|---|---|---|---|
| **F1** | Kosinus-Palette `c = a + b·cos(2π(c₀·x + d₀))` mit `x` aus Dicke und Winkel | keine Textur | etwa 10 bis 20 ALU | günstig, farbtreu nur grob |
| **F2** | Zwei-Strahl-Interferenz für drei Wellenlängen (R etwa 620, G etwa 550, B etwa 450 nm): `R(λ) = 4r·sin²(δ/2) / ((1−r)² + 4r·sin²(δ/2))`, `δ = 4π·n·d·cosθ/λ`, `r` aus Fresnel (Schlick) | keine Textur | etwa 40 bis 70 ALU | **empfohlen**: physikalisch orientiert, Farbfolge der Bänder stimmt qualitativ |
| **F3** | spektrale Integration mit 8 bis 16 Wellenlängen und Farbanpassungsfunktionen | optional Tabelle | 200 bis 400 ALU | nicht empfohlen, kaum sichtbarer Gewinn gegenüber F2 |

Die Fragmentkosten sind **Schätzungen der Operationszahl, keine Messungen** [A]. Der Schillereffekt ist per Pixel gering gegen
Texturzugriffe der Brechung. F2 braucht drei `cos`-Auswertungen und wenige Multiplikationen. Entscheidend für die
Wirkung ist die Dickenfunktion, nicht die Spektralgenauigkeit [S].

**Rauschen** für die Dicke: wertebasiertes oder Gradientenrauschen mit zwei Oktaven in Blasenkoordinaten, ganzzahliger Hash,
ohne Textur und ohne Array. Eine Rauschtextur wäre wie bei Clouds möglich (`WSSCloudsResources.noise`), brächte aber eine
Ressource und ist für kleine Flächen nicht nötig. [N] (Clouds nutzt Rauschtexturen)/[S]

### 5.4 Hintergrundbrechung: Stufen R0, R1, R2, R2′

Alle vier sind **Betriebsarten desselben Effekts**; der Shader trennt sie über Funktionskonstanten (Abschnitt 5.5).

| Stufe | Inhalt | Zusatzressourcen | Sieht | Hauptrisiko |
|---|---|---|---|---|
| **R0** | keine Hintergrundbrechung, nur Material | keine | – | Wirkung auf strukturierten Bildern flacher |
| **R1** | Textur eines gewählten Bildlayers direkt abtasten (UV aus der inversen Bildtransformation) | keine Textur, keine Kopie, kein Zusatzdurchgang, eine Texturbindung; Bezug über Ebenenkennung | nur dieses Bild, ohne Bildeffekte und ohne andere Ebenen dazwischen | Einschränkung der Darstellung; Bildtransformation, Crop und Alpha müssen im Shader nachgebildet werden |
| **R2** | Szenentextur plus Kopie je Ebene (Slime-Verfahren) | 2 Texturen in Ausgabegröße, 1 Kopie-Durchgang je Ebene plus Schlusskopie | die gesamte Szene darunter | Speicher, Bandbreite, Verallgemeinerung der Zusammensetzung; bei weit verteilten Blasen Kopie der ganzen Fläche |
| **R2′** | nur Szenentextur, kein Kopiepool: Szene darunter in `T`, danach ein Durchgang auf die Ausgabe, der `T` ganzflächig kopiert, Blasen aus `T` abtastet und alle weiteren Ebenen darüber zeichnet | 1 Textur in Ausgabegröße, 2 Encoder | Szene bis zur ersten brechenden Ebene | **unerprobt**; unverträglich mit der Sturm-Beleuchtung im selben Bild (diese wandelt `T` selbst in die Ausgabe); mehrere brechende Ebenen sehen einander nicht |

**R1 im Detail** [S]:

- Die Bildtexturen liegen als `images: [WSSAssetID: Image]` mit Textur, Sampler und `uvScale` vor, die Transformation
  (`center`, `axisX`, `axisY`) steht in `WSSImageLayer` [N]. Der Shader bildet die kanonische Abbildung der Bildebene
  (Uniform wie `encodeImageStage`) invers nach. Für Unterwasserszenen mit einem Hintergrundbild ist das das exakte Ergebnis,
  weil dort außer dem Bild nichts liegt.
- Ebenen zwischen Bild und Blasenebene (Rain, Fog, weitere Bilder) werden nicht mitgebrochen. Das ist dokumentierbar („bricht
  das gewählte Bild“) und für die meisten Wallpaper ausreichend.
- Bildeffekte (Flow, Ripple, Clouds) und `replace`-Komposition werden nicht abgebildet. R1 gilt nur für Bilder ohne Effektkette
  oder nimmt die Einschränkung in Kauf. [A: Abbildung von Alpha und Deckkraft ist im Prototyp zu klären]
- Nutzen: **keine** der in Abschnitt 3.5 gemessenen Speicherauslöser, keine neue Textur. Der Versatz liest die vorhandene,
  ohnehin residente Bildtextur. [S]

**R2 im Detail:** Der Bestand lässt sich auf Blasen übertragen, wenn die Prüfung `hasSlimeRefraction` und der Aufruf von
`startRefraction` auf einen allgemeinen „Ebene bricht“-Begriff erweitert werden. Die Kopie muss bei einer über die Szene
verteilten Blasenebene die gesamte Fläche abdecken (die Fläche ist die Hülle aller Blasen, `WSSSlimeRefractionKit.area`);
einzelne Blasenkacheln als viele kleine Kopien wären viele Encoder-Wechsel und werden nicht empfohlen. Bei lokalen Quellen
bleibt die Hülle klein. Kosten und Verhalten sind die des Bestands: Texturen 7,6 / 29,3 / 64,8 MiB, kein zusätzlicher
Regionenzuwachs bei Kopie als Renderdurchgang (gemessen für Slime). [N]/[S]

**Ob eine günstige Darstellung ohne Brechung und eine erweiterte mit Brechung innerhalb desselben Effekts angeboten werden
können:** Ja, [S]. Die Brechungsstufe ist ein Parameter der Ebene (Aus/Bild/Szene), ein neues Szenenformat-Feld, additiv. Ohne
sichtbare Brechung entsteht keine Szenentextur und keine Kopie (Bestand: „Inactive path“, `hasSlimeRefraction`). Das
Prinzip „kostet nichts, solange es nicht benutzt wird“ lässt sich so beibehalten. [N]

### 5.5 Ein Material oder getrennte Varianten

Empfehlung: **ein parametrisiertes Material** mit drei Voreinstellungen (A, B, C), umgesetzt als **eine Shader-Quelle** mit
Funktionskonstanten für die tatsächlich wechselnden Zweige (Dünnschicht an/aus, Brechungsstufe R0/R1/R2), und gleichen
Parametergruppen für alle: Kontur/Rand, Reflexionen, Glühen, Tönung, Dünnschichtanteil und -skala, Brechungsstärke,
Verformung. [S]

Gründe: (1) alle drei Formen teilen Kugelnormale, Rand, Highlights und Verformung; (2) Unterschiede sind Parameterwerte
(Randexponent, Dünnschichtgewicht, Brechungsvorzeichen); (3) der Anwender kann stufenlos zwischen den Voreinstellungen
mischen, was „ein Effekt, mehrere Gestaltungsmöglichkeiten“ entspricht; (4) die Zahl der kompilierten Pipelines bleibt
klein (höchstens 2 × 3 = 6, im Regelfall 1 bis 2, die erst beim ersten Gebrauch gebaut werden wie im Bestand). [S]

Getrennte Shader wären nur nötig, wenn ein Zweig die Registerlast aller anderen hochtreibt. Das ist im Prototyp mit der
Regionenprobe zu prüfen (Abschnitt 3.5, Regel 2). [A]

### 5.6 Günstige Annäherung gegenüber aufwendiger physikalischer Darstellung

| Aspekt | Günstig (empfohlen) | Aufwendig (nicht empfohlen) |
|---|---|---|
| Form | Kugelnormale, analytische Verformung | Netz mit Verformungsphysik |
| Reflexion | 2 bis 3 analytische Glanzlichter | Umgebungskarte, Würfeltextur |
| Dünnschicht | F1/F2 | F3 spektral |
| Dicke | analytische Verläufe + 2 Oktaven Rauschen | simulierte Drainage mit Zustand |
| Brechung | R0/R1, bei Bedarf R2 | Strahlverfolgung durch Schale |
| Hintergrundunschärfe | nur Konturweichheit | Mip-Pyramide oder Gauß-Pyramide des Hintergrundes |

## 6. Entstehung und Bewegung

### 6.1 Zustandsloses Zeitmodell

Jede Blase gehört zu einem **Slot** `i` mit fester Periode `P_i` und Phasenversatz `φ_i`. Ereignis `k` des Slots (`k ∈ ℤ`,
auch negativ) beginnt bei `T_i(k) = (k − φ_i)·P_i + a·(2u(seed, i, k) − 1)` (Muster Slime-Zeitplan, aber mit Ereignissen vor
Zeit 0). Seine Lebensdauer ist höchstens `P_i − 2a`, sodass zu jedem Zeitpunkt **höchstens ein** Ereignis je Slot lebt und
nur drei Indizes geprüft werden müssen (Bestand: „reaching the newest event inspects at most three indices“,
`WSSSlimeSchedule.events`). Alle Eigenschaften des Ereignisses (Startposition, Größe, Geschwindigkeit, Richtung, Tiefe,
Lebensdauer, Ende durch Verlassen/Ausblenden/Zerplatzen, Phasen der Pendelbewegung) sind Funktionen von `(seed, i, k)` mit eigenen
Strömen. [S]

Eigenschaften [S]:

- **Kein Verlauf, kein Zustand:** `f(seed, i, t) → Blase`. Gleiche Szenenzeit, gleiches Bild, in jeder Bildrate.
- **Arbeit unabhängig von der Laufzeit:** O(Slotzahl) je Frame.
- **Seed-Vertrag:** wie beim Bestand müssten Ströme und Goldwerte festgeschrieben werden, weil Änderungen gespeicherte Wallpaper
  verändern.
- **Keine Warteschlange und keine Randeffekte** bei Pause, Szenenwechsel oder Zeitsprung.

Kostenmodell der CPU-Seite [A]: je Blase etwa sechs Hash-Auswertungen und einige `sin/cos`, grob 0,1 bis 0,3 µs; für 512 Blasen
etwa 0,05 bis 0,15 ms je Frame, mit Zwischenspeicher je Ereignis weniger. Zum Vergleich: gemessene CPU-Kodierzeiten der
Slime-Szenen liegen bei 0,27 bis 1,3 ms (Bestandsbericht). Ein Messpunkt für B2.

**GPU-Variante** (Slot-Auswertung im Vertex-Shader aus einer Zeituniform): möglich, aber die Perioden unterscheiden sich je Slot,
und eine einzige `Float`-Zeit verliert über Tage Genauigkeit (3.3). Die CPU-Variante ist robuster, ermöglicht Kulling,
Sortierung und eine einheitliche Funktion für Tests. Empfehlung: **CPU berechnet, GPU schattiert.** [S]

### 6.2 Quellen und Emissionsbereiche

| Quelle | Umsetzung | Vorbild | Stufe |
|---|---|---|---|
| Fläche über die ganze Szene | Region = Szene | Starfield, Rain | B2 |
| Lokale Region | kleine Region | Music Notes, Starfield | B2 |
| Punkt-/Linienquelle (Blasenkette) | Region mit Breite oder Höhe nahe 0, optional regelmäßige Phasen (`φ_i = i/N`) und kleine Streuung | – | B2 |
| Pfadquelle | Startpunkt entlang einer Bézier-Bahn | `WSSPathLayer`, Pfadeditor | später |
| Maskenquelle (gemalte Entstehungsfläche) | CPU-Vorabtabelle aus Maske | Fog/Slime-Masken | später |

Die Wahl „Region + Bewegungsrichtung“ deckt die drei Anwendungsfälle des Auftrags ab. Ein Pfad als **Quelle** ist weniger
wichtig als ein Pfad als **Bahn** der Blase (die Blasen bewegen sich aber eher frei); beides wird nicht für B2 empfohlen
(Abschnitt 10). [S]

### 6.3 Bewegungsmodell

Alle Bewegungen sind geschlossene Funktionen des Alters `a` der Blase; es wird nichts integriert [S]:

```
P(a) = P₀ + v·a·dir(θ) + A₁·sin(ω₁·a + ψ₁)·n(θ) + A₂·sin(ω₂·a + ψ₂)·dir(θ)
```

- `dir(θ)`: frei einstellbare Bewegungsrichtung mit Streuung je Ereignis; Normalenrichtung `n` für die seitliche Pendelbewegung;
  Schwerkraft/Auftrieb als Beschleunigungsterm `½·g·a²`, wenn aufsteigende Blasen mit der Zeit schneller werden sollen.
- **Sanfte Richtungsänderungen** als Summe weniger niederfrequenter Sinusanteile (`A₂` und ein zweiter, langsamer `n`-Anteil).
- **Frei schwebend:** `v` klein, zufällige Richtung je Ereignis, größere `A₁`. **Aufsteigend:** `θ` oben, kleine `A₁`, optional
  Wachstum mit der Höhe `R(a) = R₀·(1 + g_R·a)`.
- Größe und Geschwindigkeit je Ereignis aus Bereichen mit Verteilung (gleichverteilt oder zu klein hin verschoben).
- Lebensende je Ereignis: Austritt aus dem Sichtbereich, sanftes Ausblenden oder Zerplatzen (Abschnitt 7). Für „verlässt den
  sichtbaren Bereich“ liefert der geschlossene Pfad die Austrittszeit näherungsweise; ein kleiner Randrand mit Weichzeichnung (wie
  Music Notes „feather into the rectangle“) verdeckt die Näherung. [N] (Music-Notes-Vertrag)/[S]

Die Bewegungsmodelle sind **orthogonal zu Material und Quelle**: Material (Abschnitt 5) steuert nur Schattierung und Verformung,
Quelle nur Start und Region, Bewegung nur `P(a)`. Eine Blasenebene ist aus drei unabhängigen Parametergruppen zusammengesetzt.
Das schließt Wechselwirkungen aus, die der Auftrag ausdrücklich nicht will (Kollisionen, Verschmelzen). [S]

### 6.4 Tiefenwirkung

- Je Slot eine feste Tiefenklasse `z ∈ [0,1]` (nicht je Ereignis), daraus Größenfaktor, Geschwindigkeitsfaktor (Parallaxe),
  Deckkraft und Randweichheit. Die Slots sind nach `z` vorsortiert (Vorbereitung, nicht je Frame), sodass die Zeichenreihenfolge
  von hinten nach vorn ohne Sortierung je Frame gilt. [S]
- **Unschärfe** nur über Konturweichheit und Deckkraft, kein Bildfilter (Abschnitt 5.6).
- „Hinter oder vor einem Bild“ (z. B. Fisch im Vordergrund): zwei Blasenebenen in der Ebenenreihenfolge. Das reicht für den
  Anwendungsfall und vermeidet die Tiefenführung der Bestandseffekte (`depthID`). Die Variante mit dieser Führung bleibt Option
  für später. [S]

### 6.5 Szenenstart ohne Warten

Durch Ereignisse mit negativem Index ist das Gleichgewicht **zu Zeit 0 bereits da**. Es gilt für Wallpaper, Live-Vorschau,
Bibliotheksminiatur (Zeit 0), Editor-Einzelbild und nach Spielerwechsel. Optional ein Schalter „leer starten“
(Ereignisse nur ab 0) für den Fall, dass jemand ein Einfüllen sehen möchte. Der Slime-Zeitplan erlaubt keine negativen Indizes
(„There are no events with a negative index“, `SLIME.md`); dort ist „leer bei Zeit 0“ dokumentierte Einschränkung. Für Blasen
wäre das Gegenteil das gewünschte Verhalten. [N]/[S]

Randfall [S]: Bei einer Region außerhalb des Sichtbereichs oder großer Entfernung zum Rand ist der Gleichgewichtszustand zu Zeit 0
ebenfalls korrekt, da jedes Alter `a ∈ [0, Lebensdauer)` gleich wahrscheinlich ist.

### 6.6 Dynamische Formveränderung

Siehe 5.1: analytische Verformung, keine Zustände. Formschwingung mit eigener Frequenz je Ereignis, Amplitude abhängig von
Größe und Geschwindigkeit (aufsteigende Blasen flachen ab). Kein Einfluss auf die Bewegung (keine Physik). [S]

## 7. Optionales Zerplatzen

### 7.1 Arten des Verschwindens

| Art | Darstellung | Kosten |
|---|---|---|
| **V0** Verlassen des Bereichs | nur Bewegung, Ende am Rand | keine |
| **V1** Sanftes Ausblenden | Deckkraft und Randschärfe gegen 0, ggf. leichtes Schrumpfen | keine |
| **V2** Zerplatzen | Haut reißt auf oder zieht sich zurück, optional Tröpfchen | gering (s. u.) |

Jedes Ereignis entscheidet per Hash über sein Ende (Anteil „Zerplatzen“ als Parameter, 0 % bis 100 %). Das Zerplatzen ist
**optional** und standardmäßig aus oder selten. [S]

### 7.2 Zerplatz-Varianten (für den Prototyp)

| Variante | Beschreibung | Stärken | Schwächen |
|---|---|---|---|
| **P0** | Ausblenden mit kurzem Aufweiten (Blasenhaut wird kurz größer und verschwindet) | billig, robust | wirkt wie ein Verschwinden, nicht wie ein Platzen |
| **P1** | **Hautrückzug:** Lochmaske im Winkel-/Radienraum (Rauschschwelle steigt mit der Zeit), Rest der Haut verdünnt sich und zieht sich zum Rand zusammen; Ring der Kontur wird kurz heller | zeigt „Haut fällt zusammen“ ohne Zusatzgeometrie | braucht gute Lochform (Rauschen, ohne Array) |
| **P2** | P1 + **Tröpfchen** (6 bis 10 Punkte, ballistisch mit Luftwiderstand, Lebensdauer unter 0,35 s) | stärkster Eindruck | eine zweite Instanzierung, Tröpfchenpuffer je Frame |
| **P3** | **Ringwelle:** kurz ein feiner Ring, der sich ausbreitet und ausblendet | bei Seifenblase und Luftblase an der Oberfläche glaubwürdig | zusätzliche Form |

Tröpfchen berechnen sich wie die Slime-Spritzer aus Zeit und Ereignisparametern ohne Verlauf; „At most one instanced draw per
splashing puddle … as inline constants“ ist das Vorbild (`SLIME.md#splashes`). [N]/[S]

### 7.3 Sichtbarkeit bei unterschiedlichen Bildraten

Das Zerplatzen ist eine Funktion der Szenenzeit, kein bildabhängiges Ereignis. Jedes dargestellte Bild zeigt den Zustand seiner
Zeit; die Bildrate bestimmt nur, **wie viele Stützstellen** der Kurve sichtbar werden. [S]

Zahl der Bilder je Zerplatzdauer `D` [R]:

| Dauer `D` | 24 FPS (Eco) | 30 FPS (Balanced) | 60 FPS (Original) |
|---|---:|---:|---:|
| 0,12 s | 2,9 | 3,6 | 7,2 |
| 0,25 s | 6,0 | 7,5 | 15 |
| 0,35 s | 8,4 | 10,5 | 21 |

Entwurfsregeln, im Prototyp zu bestätigen [A]: Dauer des Haut-/Tröpfchenteils mindestens etwa 0,25 s (alle drei Profile zeigen
dann mindestens etwa 6 Bilder); Hüllkurve „vorn belastet“ (der größte Teil der Änderung im ersten Drittel), damit schon das
erste Bild nach dem Beginn erkennbar abweicht; keine Elemente, die kürzer als etwa 3 Bilder bei 24 FPS sichtbar wären.
Bildratenunabhängigkeit der Zerplatzwahl selbst ist durch die Zeitfunktion gegeben.

Pause und Einzelbildschritt: friert mitten im Zerplatzen ein, was korrekt und deterministisch ist. [S]

### 7.4 Ressourcen

- P0, P1, P3: keine zusätzliche Instanzierung. P2: eine Instanzierung, höchstens 12 Tröpfchen je Zerplatzen.
- Gleichzeitige Zerplatzen sind durch die Periodenstruktur begrenzt (Gleichgewicht `N·D/L`): bei `N = 256`, mittlerer Lebensdauer
  `L = 12 s`, `D = 0,35 s` im Mittel etwa 7,5, als harte Obergrenze 32 vorgeschlagen. Dann höchstens 384 Tröpfchen, bei 32 Byte
  etwa 12 KiB je Frame. [R]
- Ohne Zerplatzen: keine Tröpfchenpipeline, kein Puffer.

## 8. Ressourcenverbrauch und technische Risiken

Alle Zahlen dieses Abschnitts sind **Rechnung oder Annahme**, sofern nicht als gemessener Bestandswert gekennzeichnet.

### 8.1 Berechnung der Bewegung: CPU oder GPU

- **CPU** (empfohlen): zustandslose Funktion, `Double`, Zwischenspeicher je Ereignis möglich, Kulling außerhalb des Sichtbereichs,
  Tests mit Goldwerten. Pro Frame ein kleiner Instanzpuffer (`setVertexBytes` bis 4 KiB, darüber ein Puffer je In-Flight-Frame)
  mit etwa 48 bis 64 Byte je Blase: 512 Blasen ≈ 32 KiB. [R]
- **GPU** (nicht empfohlen): Compute-Simulation mit Zustandspuffer löste im Bestand Zusatzregionen aus (+17, gemessen für
  Blit/Compute neben Rendern) und bräuchte Rücksetzen bei Pause/Stop/Zeitsprung.

### 8.2 Gebündelte Darstellung, Kosten nach Größe und Zahl

Ein Zeichenaufruf je Ebene mit Instanzen (Muster Starfield: 65 536 Sterne je Szene als Instanzen sind erlaubt, [N]; Blasen
brauchen nur wenige Hundert).

Die Fragmentlast folgt der **überdeckten Fläche**, nicht der Zahl. Quad-Seite etwa 1,25 × Durchmesser (Hof), Rechnung für
Szenenbreite 2560 (Balanced, 3,69 Mpx) [R]:

| Last | Zahl | Durchmesser | Quadfläche | Anteil der Ausgabefläche |
|---|---:|---:|---:|---:|
| viele kleine | 300 | 24 px | 0,27 Mpx | 7 % |
| mittlere | 100 | 80 px | 1,0 Mpx | 27 % |
| wenige große | 20 | 300 px | 2,8 Mpx | 76 % |

Bei 4K-Ausgabe (Original) wächst die Fläche in Ausgabepixeln mit 2,25 gegenüber Balanced bei gleicher Szene. **Große Blasen sind
der teure Fall**, nicht viele kleine. Ein Begrenzer der Gesamtquadfläche je Ebene (analog zur Instanzgrenze von Rain) ist eine
Option für das Budget. [S]

Overdraw/Transparenz: Blasen überlagern sich in der Regel nur teilweise; vormultiplizierte Mischung ist auf Apple-GPUs
(Tile-Rendering) ohne zusätzlichen Durchgang möglich. [A] Reihenfolge von hinten nach vorn über die vorsortierten Slots. [S]

Fragmentkosten nach Stufe, Schätzung der Operationszahl, **keine Messung** [A]:

| Konfiguration | ALU je Fragment (Größenordnung) | Texturzugriffe |
|---|---|---|
| A ohne Brechung | 60 bis 100 | 0 |
| B mit R0 | 70 bis 110 | 0 |
| C mit F2 und Rauschen | 150 bis 250 | 0 |
| B/C mit R1 | + 20 | 1 bis 2 (lineare Filterung, Bildtextur) |
| B/C mit R2 | + 20 | 2 + Framebuffer-Fetch |

### 8.3 Zusätzliche Ressourcen je Stufe

| Ressource | R0 | R1 | R2 | R2′ |
|---|---|---|---|---|
| Texturen in Ausgabegröße | 0 | 0 | 2 (gemessen 7,6 / 29,3 / 64,8 MiB) | 1 (Rechnung: etwa die Hälfte) |
| zusätzliche Renderdurchgänge je Frame | 0 | 0 | 1 + je Ebene 1 Kopie und 1 Fortsetzung (Bestand: 4 Durchgänge bei einer brechenden Ebene, 10 bei vier) | 2 Encoder |
| Blit/Compute | 0 | 0 | 0 (Kopie als Renderdurchgang) | 0 |
| zusätzliche Pipelines | 1 bis 2 | 1 bis 2 | 1 bis 2 + Kopierpipeline | wie R1 |
| Instanzpuffer je Frame | ≤ 64 KiB | ≤ 64 KiB | ≤ 64 KiB | ≤ 64 KiB |
| Tröpfchenpuffer | optional ≤ 12 KiB | dito | dito | dito |
| erwartete Zusatzregionen (8 MiB) | 0 [A] | 0 [A] | 0 [N] (Bestand, Slime) | 0 [A] |

Die Spalte „erwartete Zusatzregionen“ für R0, R1 und R2′ ist eine **Erwartung aus den Konstruktionsregeln** (kein Blit, kein
Compute, keine thread-lokalen Arrays), nicht gemessen. Sie ist das wichtigste Messziel von B2 (Abschnitt 12).

### 8.4 Mehrere Blasenebenen

- Jede sichtbare Ebene ein Zeichenaufruf (+ optional Tröpfchen). R0/R1: linear skalierend, keine neuen Texturen.
- R2: jede brechende Ebene eigene Kopie und Encoder-Wechsel; Kosten wachsen mit Zahl und Fläche der brechenden Ebenen. Wie im
  Bestand (Slime 16 Ebenen) sollte die Brechung der Blasen eine kleine Ebenenzahl haben. Vorschlag für die Budgets: 8 Ebenen,
  512 Blasen je Szene (Vorbild Music Notes), brechende Ebenen R2 höchstens 4; Werte im Prototyp zu bestätigen. [A]

### 8.5 Pause, Stopp, Szenenwechsel

- Zustandsloser Effekt: Pause friert ein, Fortsetzen ohne Sonderfall, Zustand liegt in nichts außer der Szenenzeit. [S]
- Instanzpuffer und Pipelines gehören zu den unveränderlichen vorbereiteten Ressourcen (`WSSStaticResources`) und werden mit ihnen
  freigegeben; GPU-Aufrufe halten sie bis zur Fertigstellung wie bisher. [N]/[S]
- Szenentextur und Kopie (nur R2): wie im Bestand beim Stopp durch `discardResources` frei; Textur-Leases folgen der
  GPU-Fertigstellung. [N]
- Szenen ohne Blasenebene: **keine** Pipeline, kein Puffer, keine Textur, keine Animation (`requiresAnimation` liefert für
  Blasen nur bei sichtbarer Ebene mit Anzahl > 0 und Deckkraft > 0 wahr). Bestandsregel „Inactive path“. [N]/[S]
- Pipeline-Kompilierung beim ersten Gebrauch (wie `WSSSlimeRefractionKit.lazy`), nicht beim Laden der Szene. [N]

### 8.6 Kompatibilität

- macOS-Mindestversion 14, ARM64 [N]. Genutzte Metal-Funktionen: instanzierte Dreiecksstreifen, vormultiplizierte Mischung,
  Funktionskonstanten, Framebuffer-Fetch (R2), Texturabtastung. Alles ist im Bestand bereits in Gebrauch, mit Ausnahme der
  Funktionskonstanten; der Bestand nutzt statt dessen Präprozessor-Makros (`MTLCompileOptions.preprocessorMacros`). Beides ist
  ab macOS 14 verfügbar. [N]/[S]
- macOS 14 und 15 sind nicht praktisch geprüft, die VM unter macOS 26 hat keine zuverlässige Präsentation
  (`PROJECT.md`). Die Bildwirkung kann dort nicht abgenommen werden. [N]

### 8.7 Weitere Risiken

| Risiko | Einordnung |
|---|---|
| Registerdruck des Shaders führt zu Zusatzregionen (Array-Erfahrung) | mittel, im Prototyp durch `vmmap`-Zählung zu prüfen |
| Große Blasen mit F2, Rauschen und Brechung kosten viel Füllrate | mittel, Gegenmittel: Flächenbudget, Qualitätsstufe |
| `Float`-Zeit-Verlust nach Tagen | hoch, wenn nicht CPU-reduziert, Gegenmittel: CPU-Berechnung in `Double` (3.3) |
| Seed-Vertrag: spätere Änderung verändert gespeicherte Wallpaper | bekannt, Goldwerte-Tests |
| R1 stellt Bildalpha/-deckkraft ungenau nach | gering bis mittel, im Prototyp prüfen |
| R2′-Unverträglichkeit mit Sturm-Beleuchtung | nur falls R2′ weiterverfolgt wird |
| Anzahl der Pipeline-Kombinationen | gering bei Funktionskonstanten |
| Aufwand von Editor, Anleitungen, Lokalisierung | hoch, aber vorhersehbar (3.7) |
| Energie auf Akku | nicht messbar im Rahmen von B1, im Prototyp nicht vorgesehen; im Bestand ebenfalls nicht gemessen |

## 9. Empfehlung für die Architektur

1. **Eigener Ebenentyp `bubbles`.** Gründe: eigene Parameter, eigener Editor, kein fachlicher Bezug zu Slime (kein Körpermaterial,
   keine Pfützen, keine Zielbindung), Bestandsschutz bei R0 ohne jede Änderung an anderen Effekten. Die Slime-Lichtbrechung
   bleibt, wo sie ist. [S]
2. **Zustandslose CPU-Funktion** `f(seed, slot, scene time)`; GPU nur Schattierung; ein instanzierter Zeichenaufruf je Ebene im
   bestehenden Encoder, Mischung vormultipliziert, Reihenfolge nach Painter-Order der Ebene, innerhalb der Ebene von hinten nach
   vorn. Kein Compute, kein Blit. [S]
3. **Ein parametrisiertes Material** (Voreinstellungen A, B, C), prozedural, ohne Texturen; Dünnschicht F2; Verformung analytisch. [S]
4. **Brechungsstufen R0 (Standard), R1, R2** in demselben Effekt, als Ebenenparameter. R2′ nur als Prototyp-Idee. [S]
5. **Zerplatzen** zeitanalytisch (P1 als Kern, P2 Tröpfchen als optionale Ergänzung, P3 für Oberfläche), standardmäßig aus. [S]
6. **Szenenstart** über Ereignisse mit negativem Index (Gleichgewicht zu Zeit 0). [S]
7. **WSS v1** bleibt, additive Ebene; ältere Leser lehnen die Datei ab. [S]
8. Budgetvorschlag 8 Ebenen / 512 Blasen je Szene, R2-Ebenen begrenzt. [A]

## 10. Nicht weiterzuverfolgende Varianten

| Variante | Grund |
|---|---|
| Fortgeschriebener Partikelzustand auf der GPU (Compute) | belegt zusätzliche Regionen (gemessen +17), braucht Rücksetzen bei Pause/Stopp/Zeitsprung, verletzt die Grundregel „Funktion von Seed und Zeit“ |
| CPU-Simulation mit Verlauf | Zustand, Pause/Zeitsprung/Miniatur/Einzelbild müssten gesondert behandelt werden, ohne Gewinn |
| Hintergrundunschärfe durch Mip-Pyramide oder Blit | Blit löst Regionen aus, Pyramide Texturen und Durchgänge; Randweichheit genügt |
| Spektrale Dünnschicht (F3) | Kosten ohne belastbaren Bildgewinn gegenüber F2 |
| Externe Blasentexturen/Atlas als Pflicht | gegen die Vorgabe, nicht nötig; ein optionaler Atlas wäre nur für Sonderformen denkbar |
| Thread-lokale Arrays im Fragment-Shader (Nachbarlisten, Paletten-Arrays) | gemessene Regionenzunahme (Bestandsfunde M9) |
| Bereichskopie je einzelner Blase | viele kleine Encoder-Wechsel; eine Hüllkopie je Ebene ist günstiger |
| Pfadquelle und Maskenquelle als erste Stufe | zusätzliche Editor-Flächen, kein Bildgewinn für die Materialfragen; später, nach Abnahme |
| Tiefenführung `depthID` in der ersten Stufe | zwei Ebenen reichen; spätere Option |
| Kollisionen, Verschmelzen, Wechselwirkung | laut Auftrag nicht vorgesehen |
| Übernahme in `WSSSlimeLayer` | falsche Kopplung, Slime hat Körperlogik und Zielbindung |

## 11. Integrationsliste für spätere Phasen (nicht Teil von B2)

Nach Abnahme des Prototyps nötig, geordnet: [S]

1. Szenenmodell: Layer-Typ, Konfiguration, Validierung, Budgets, `requiresAnimation`, Inhaltszähler.
2. Dokument/Codec: DTO, Encoder, striktes Dekodieren, Fehlermeldungen, Limit-Erklärung (`WSSEditorLimit`).
3. Renderer: Ebene in `encodeComposition`, vorbereitete Ressourcen und Teil-Initialisierer, Brechungsverallgemeinerung (R2).
4. Editor: Hinzufügen, Inspektor (Voreinstellungen A/B/C, Material, Quelle, Bewegung, Zerplatzen, Brechung), Canvas-Rechteck,
   Live-Vorschau, Duplizieren, Zurücksetzen.
5. Lokalisierung Deutsch und Englisch, Einheiten nach `INSPECTOR-UNITS.md`.
6. Dokumente: Effektvertrag in `docs/effects/`, Anleitungen in beiden Sprachen (der Bestand führt je einen Leitfaden je Effekt),
   Handbuchkapitel, Szenenformat, README und Website-Aussage zur Effektzahl (Releasetatbestand).
7. Testwallpaper, Testbestand (Goldwerte der Ströme, Zeitunabhängigkeit, Budgets, Ressourcenlebensdauer, Bildratenprüfung der
   Zerplatzdauer, Abwärtskompatibilität: 0.9.1-Leser lehnt ab), gezielte strikte Metal-Läufe, VM-Kompatibilitätsprüfung.
8. Leistungsmessung nach den Regeln in `PROJECT.md`.

## 12. Vorschlag für den visuellen Prototyp B2

### 12.1 Form

**Isoliertes Vorschauprogramm** außerhalb des Produktpfads (Muster `scripts/drain-preview` aus G2, gebaut mit einem eigenen
Skript nach `dist/B2`, ARM64, ad-hoc signiert, eigene Bundle-Kennung, kein DMG). Gründe: Das Produkt bleibt unverändert, die Szenen-
und Editorstruktur ist nicht nötig, und die Parameter lassen sich in einer Seitenleiste live verändern. Das Programm nutzt
**dieselbe Durchgangsstruktur wie das Produkt** (ein `MTKView` mit `framebufferOnly`, `bgra8Unorm`, dieselbe Anzahl In-Flight-Frames,
Szenentextur und Kopie als Renderdurchgang für R2), damit die Regionenzählung übertragbar ist. [A: Übertragbarkeit auf den
Produktpfad ist selbst ein Prüfpunkt]

Ausschließlich **synthetische Hintergründe** (hell, dunkel, Verlauf, strukturiert/Unterwasser-artig, Schachbrett für die
Brechung) und optional ein vom Projektverantwortlichen zur Laufzeit gewähltes Bild. Keine produktive Mediathek, keine
persönlichen Wallpaper (Regel in `PROJECT.md`).

### 12.2 Inhalt

| Bereich | Inhalt |
|---|---|
| Material | Voreinstellungen A, B, C und alle Reglerwerte live; F1 gegen F2 für C; Brechungsstufen R0, R1, R2 (R2′ nur, wenn der Aufwand klein ist) |
| Hintergründe | hell, dunkel, Verlauf, strukturiert, Schachbrett, optional eigenes Bild |
| Entstehung | Szenenfläche, lokale Region, Linienquelle (Kette); Gleichgewicht zu Zeit 0 gegenüber „leer starten“ |
| Bewegung | frei schwebend, aufsteigend, einstellbare Richtung, Pendelbewegung, Richtungsänderung, Wachstum, Größen- und Geschwindigkeitsstreuung, Tiefenklassen |
| Verformung | Zitterschwingung, Abflachung |
| Zerplatzen | V0, V1, P0, P1, P2, P3 nebeneinander; Dauer und Anteil einstellbar |
| Zeitsteuerung | Pause, Einzelbildschritt, feste Bildrate 24/30/60 FPS simuliert (für die Sichtbarkeit des Zerplatzens), Zeit zurücksetzen |
| Messung | Kennzahlenanzeige für Blasenzahl, Quadfläche, CPU-Kodierzeit, GPU-Zeit je Frame, Regionenzählung über das bestehende `vmmap`-Skript |

### 12.3 Reihenfolge der Untersuchungen

1. **B2a Material** (ohne Brechung): A, B, C, F1/F2, Hintergründe, Randexponenten, Reflexionen. Ergebnis: Entscheidung über
   Voreinstellungen und Dünnschichtstufe.
2. **B2b Entstehung und Bewegung:** Zeitmodell mit negativen Indizes, Gleichgewicht zu Zeit 0, Region/Linienquelle, Bewegungs- und
   Tiefenparameter. Ergebnis: Parametergruppen und Wertebereiche.
3. **B2c Brechung:** R0, R1, R2 (R2′ optional) auf Schachbrett, Verlauf und strukturiertem Hintergrund, mit Regionenzählung und
   Texturspeicher. Ergebnis: welche Stufen im Produkt angeboten werden.
4. **B2d Zerplatzen:** P0 bis P3 bei 24/30/60 FPS; Dauer; Sichtbarkeit. Ergebnis: Variante und Mindestdauer.
5. **B2e Ressourcenmessung** (nach visueller Abnahme von B2a bis B2d): Lastmatrix aus Blasenzahl und Größenklassen, mit und
   ohne R1/R2, mit Zerplatzen, Pause, Fortsetzen, Stopp; belegte Regionen, Footprint, CPU-Kodierzeit, GPU-Zeit, FPS.

Empfehlung: B2 in **zwei Freigabestufen** (B2a bis B2d Bildwirkung, danach B2e Messung), damit die Projektverantwortlichen
zuerst über Gestalt und erst danach über Messaufwand entscheiden können. Dauer einzelner Messläufe unter 30 Minuten (Regel in
`PROJECT.md`), keine Messung ohne vorherige Festlegung der Dauer.

### 12.4 Abnahmekriterien (Vorschlag)

- Visuell: A, B, C jeweils auf allen Hintergründen ohne Auffälligkeit (Ränder, Haloartefakte, Farbbänder), Schillern lebendig
  aber nicht flackernd, Zerplatzen bei 24 FPS erkennbar.
- Technisch: in R0 und R1 **keine** zusätzliche belegte Region gegenüber der Kontrollszene (24); in R2 nicht mehr als der Bestand;
  Pause 0 Regionen; Szene ohne Blasen unverändert (Pipelines, Texturen).
- Beschreibungen der Zahlen und Annahmen mit [A] am Ende des Berichts bestätigt oder widerlegt.

### 12.5 Ausschlüsse von B2

Kein Szenenformat, kein Editor, keine Anleitungen, keine Lokalisierung, keine Änderung an bestehenden Effekten, keine Maske,
kein Pfad, keine `depthID`-Führung, keine CI, kein Commit ohne Freigabe.

## 13. Offene Fragen und notwendige Entscheidungen

| Nr. | Frage | Empfehlung |
|---|---|---|
| 1 | Eigener Ebenentyp `bubbles` statt Erweiterung eines Bestandseffekts? | Ja, eigener Typ (Abschnitt 9) |
| 2 | Brechungsstufen R0/R1/R2 in einem Effekt, Standard R0? | Ja; R1 und R2 erst nach B2c entscheiden |
| 3 | Reicht R1 (nur gewähltes Bild) als Brechung für Unterwasserszenen, oder ist die volle Szenenbrechung R2 gewünscht? | nach B2c, mit Speicherzahlen |
| 4 | Bildrate des Zerplatzens: Mindestdauer 0,25 s akzeptabel? | ja, nach B2d |
| 5 | Primärparameter Anzahl gleichzeitig oder Rate und Lebensdauer (Einheitenregel „Partikel je Sekunde“)? | Rate und Lebensdauer als Primärparameter, Anzahl abgeleitet und begrenzt; Entscheidung bei der Inspektorplanung |
| 6 | Dürfen Blasen vor Zeit 0 „begonnen“ haben, d. h. Gleichgewicht ab 0 (Standard), mit Schalter „leer starten“? | Ja |
| 7 | Soll die erste Produktversion Pfadquelle, Maskenquelle oder `depthID`-Führung enthalten? | Nein, spätere Option |
| 8 | Budgetgrenzen (8 Ebenen/512 Blasen, Flächenbudget)? | Startwerte aus Abschnitt 8.4, nach B2e festlegen |
| 9 | Vorgehen bei einem nach B2c unbefriedigenden R1: R2 verallgemeinern, R2′ prüfen oder ohne Brechung ausliefern? | nach B2c |
| 10 | Soll der Effekt ein eigenes Anleitungs- und Handbuchkapitel bekommen (Anzahl der Effekte steigt: README und Website)? | Ja, wie jeder Effekt; Zählung im Release prüfen |
| 11 | Welche Voreinstellungsnamen und Formulierungen (Deutsch/Englisch)? | bei der Inspektorplanung |
| 12 | Messdauer und Konfiguration für B2e (Anzeigegröße, Profile)? | 3840 × 2160 wie bisher, Eco/Balanced/Original, je Szene kurzer Lauf, Absprache vor Beginn |

## 14. Gefundene Produktfehler

Bei der Codelektüre wurden keine neuen Produktfehler festgestellt. Es wurde nichts ausgeführt und nichts korrigiert.
Bekannte Einschränkungen, die für Blasen relevant sind (nicht neu): Slime hat zu Zeit 0 keine Ereignisse (`SLIME.md`); die Lichtbrechung
ist an Slime gekoppelt (3.4); macOS 14 und 15 sind nicht praktisch geprüft.

## 15. Prüfstand dieses Auftrags

Gelesen wurden `PROJECT.md`, das Format-, Architektur-, Slime-, Music-Notes-, Rain-, Starfield-Dokument, die Performance-Berichte
zu Lichtbrechung und Grafikregionen und der Quelltext von Szenenmodell, Zusammensetzung, Player, Lichtbrechung, Leases, Starfield,
Music Notes, Slime-Zeitplan und -Material, Editor-Integrationspunkten. Es wurden keine Builds, keine Tests, keine Messungen und
keine Prototypen ausgeführt. Geändert wurden nur dieses Dokument und der Status in `PROJECT.md`. Nichts committet, nichts gepusht.
