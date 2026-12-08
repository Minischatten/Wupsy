# Schleimabfluss (Gully) – Machbarkeits- und Wiederverwendungsanalyse (0.10.0, Auftrag S1)

Stand: 2026-12-08, Ausgangscommit `9edabb9`. Reiner Analysebericht: keine Produktänderung, keine Tests, keine
Messungen, nichts committet. Alle Aussagen zum Code stammen aus dem Quelltext dieses Stands.

Kennzeichnung der Aussagen: **[N]** nachgewiesen am Code oder in der Dokumentation, **[S]** technische
Schlussfolgerung, **[A]** unbestätigte Annahme (wäre im Prototyp zu prüfen).

## 1. Zusammenfassung

1. **Die Annahme des Projektverantwortlichen trifft zu, und zwar stärker als erwartet.** Der Oberflächenfluss des Schleims
   (`mode: "surfaceFlow"`) ist bereits ein Schleimkörper, der entlang eines offenen Bézier-Pfades auf ein definiertes
   Ende zuläuft, dort endet (`flowEnd`: `shrink` oder `drip`) und dabei Perspektive, Tiefensteuerung, Verschmelzung
   mehrerer Segmente, Lichtbrechung, Emissionsintervall und Budgets mitbringt. Ein Abfluss ist damit im Kern **ein
   weiteres Pfadende-Verhalten** dieses Modus, kein neuer Effekt. [N]/[S]
2. **Empfehlung: Variante A + C.** `flowEnd` erhält einen dritten Wert (Arbeitsname `drain`), der die Körperbreite
   zum Pfadende hin auf null verjüngt, ohne Sammelwulst und ohne Zusammenziehen. Es entsteht kein neuer Layertyp,
   keine neue Pipeline, keine Textur, kein Shader-Eingriff. Die Geometrie wird auf der CPU in
   `WSSSlimeFlow.frame(at:)` erzeugt, wie bisher. [S]
3. **Neu zu entwickeln** ist im Kern nur das Verjüngungsprofil am Pfadende, die angepasste Lebensdauer, ein Eintrag im
   bestehenden Auswahlfeld „Verhalten am Ende“, Texte DE/EN, Tests, Prüf-Wallpaper und Dokumentation. Optional
   (Entscheidung offen): ein Parameter für die Länge der Verjüngung und eine Markierung des Einzugsbereichs im Editor.
4. **Unregelmäßig geformte Abflüsse** (Maske) sind mit der vorhandenen Maskenarchitektur technisch möglich, aber
   **nicht klein**: Der Oberflächenfluss hat heute keine eigene Maskentextur (nur die Szenen- und Kopietexturen der Lichtbrechung). Das ist bewusst als „später möglich“
   zurückgestellt. Für die häufigen Fälle gibt es bereits eine **ohne Codeänderung nutzbare Lösung**: den
   Tiefenwechsel hinter eine Bildebene (Abschnitt 7.4).
5. **Die vorhandenen Flussrichtungen, Flussbereiche und Richtungsfelder gehören zum Bildeffekt „Flow“ und haben keine
   Verbindung zum Schleim** [N]. Sie sind für den Schleimabfluss nicht wiederverwendbar und nicht nötig.
6. **Speicher und Leistung (Schätzung):** Der empfohlene Weg fügt keine GPU-Ressource hinzu. Erwartet wird keine
   Änderung der Grafikregionen, des Footprints und der GPU-Zeit; die CPU-Kodierung bleibt im Rahmen des vorhandenen
   Oberflächenflusses. Ein Nachweis wäre im Abschnitt „Abschlussprüfung“ des Plans mit einer kurzen, einzeln
   freigegebenen Messung zu führen. [S]/[A]
7. **WSS:** Format Version 1 bleibt. Neu wäre nur der Wert `"drain"` des bereits vorhandenen optionalen Schlüssels
   `flowEnd`. Ältere Versionen lehnen eine solche Datei ab (wie bei den Schlüsseln der Lichtbrechung); bestehende
   Projekte bleiben unverändert. [N]/[S]
8. **Reihenfolge gegenüber Luft-/Seifenblasen:** Der Abfluss ist klein, klar abgegrenzt und risikoarm; die
   Blasen sind ein neuer Effekt mit neuem Layertyp. Empfehlung: **Abfluss zuerst**, Blasen danach mit eigener
   Konzeptanalyse (Abschnitt 14).
9. **Plan:** drei abnehmbare Abschnitte (Prototyp, Integration, Abschlussprüfung mit Dokumentation), optional ein
   vierter für einen Maskenabfluss. Abschnitt 15.

## 2. Vorhandene Anforderungen und Entscheidungen

Nachgewiesen vorhanden [N]:

- `PROJECT.md`, Tabelle „Version 0.10.0“, Zeile „Next“: Reihenfolge danach „Luft- und Seifenblasen, Schleimabfluss
  (Gully), parametrischer Spiralgenerator für räumliche Bézier-Pfade“. Die Reihenfolge von Abfluss und Blasen ist offen,
  der Projektverantwortliche entscheidet. Mehr ist zum Abfluss **nicht** festgelegt.
- `docs/FUTURE-IDEAS.md`, „Easier Bézier path editing“: parametrische Pfadgeneratoren (offene Spirale um einen Arm),
  gemeinsam für Schleim und Music Notes. Kein Konzept für Abfluss oder Blasen.
- `docs/effects/SLIME.md`, „Plan and status“: „scalar masks for surface flow“ ist als optionale spätere Erweiterung
  zurückgestellt; geschlossene Pfade sind bewusst zurückgestellt; die geplante Slime-Entwicklung gilt als vorläufig
  abgeschlossen. Ein „Boden- oder Auffangmaske“-Gedanke (Tropfen neben einer Pfütze werden aufgenommen) ist als nicht
  verbindlich, weder analysiert noch umgesetzt vermerkt.
- Verbindliche frühere Entscheidungen, die den Abfluss berühren: Perspektive Ansatz C und Tiefensteuerung Variante B
  (Phase 4); Pfützen sind ein eigener maskenbasierter Layertyp (Phase 5); Lichtbrechung über Szenentextur + Kopie je
  Ebene mit Framebuffer-Fetch und als Renderpass-Kopie statt Blit (Phase 6, 1.4); Oberflächenfluss ohne Körperliste (1.5b);
  alle Frames folgen allein aus der Szenenzeit; keine allgemeine Flüssigkeitssimulation; Speicherergebnisse dürfen
  nicht zurückfallen.

**Neue Vorschläge dieses Berichts** (noch nicht entschieden): alles ab Abschnitt 5, insbesondere der Name `drain`,
das Verjüngungsprofil und der Plan.

**Offene Gestaltungsfragen, aus der Vorgabe abgeleitet:** ob ein sichtbarer Gullydeckel zum Produkt gehört (nach der
Vorgabe: nein, der Abfluss ist Teil des Hintergrundbildes), ob ein Wirbel/Soganimation gewünscht ist (nach der Vorgabe:
nicht automatisch), welches visuelle Verhalten genau gewünscht ist. Siehe Abschnitt 16.

## 3. Relevante Quelldateien

Alle unter `Sources/Wupsy/`. Shader liegen als Metal-Quelltext in Swift-Strings, nicht als `.metal`-Dateien.

| Bereich | Datei und Typ | Rolle |
|---|---|---|
| Schleimkörper (Oberflächenfluss) | `WSSSlimeFlow.swift`: `WSSSlimeFlow`, `Parameters`, `Course`, `frame(at:)`, `dripFrame`, `Tiles`, `TestPath` | Geometrie eines Segments aus Zeit und Pfad, als Kette bis zu 128 verjüngter Kapseln (+ Start-/Endkugel) |
| Lebenszyklus | gleiche Datei: `emergence` 0,8 s, `shrinking` 1,2 s, `pause` 0,5 s, `forming`, `residue`, `lifetime`, `cycle`, `budgetWindow` | Lebensdauer eines Segments |
| Ebene und Konfiguration | `WSSSlimeLayer.swift`: `WSSSlimeLayer`, `flowFrames(at:canvasHeight:takes:)`, `flowCapacity`, `flowEvent`, `WSSSlimeConfiguration` mit `FlowEnd { shrink, drip }`, Kodierung und `validate()` | Schlüssel, Standardwerte, Validierung, Budgets, Ereignisplan |
| Zeitplan | `WSSSlimeSchedule.swift`, `WSSSlimeSplash.swift` | deterministische Startzeiten, Variationen, Seed |
| Pfad | `WSSMusicNotesPath.swift` (`prepare(in:)`, `Table`), `WSSPathLayer.swift`, `WSSMusicNotesPathEditing.swift`, `WSSMusicNotesPathOverlay.swift`, `WSSPathControls.swift` | gemeinsame Bézier-Pfade und Pfadbearbeitung mit Music Notes |
| Perspektive | `WSSPathPerspective.swift`, `WSSSlimeFlowWarp.swift` (`Warp`) | Größenverlauf entlang des Pfades, Materialkoordinate u |
| Tiefe | `WSSMusicNotesDepth.swift`, `WSSSlimeDepth.swift`, `WSSStaticResources.encodeSlimeDepth` | Teile vor/hinter einer Bildebene |
| Rendern | `WSSSlimeFlowRenderer.swift` (Einzel- und Mehrsegment-Fragment, Kacheln 32 px, Tiefenvariante, `SLIME_REFRACT`), `WSSSlimePrototype.swift` (`shadeMaterial`, `materialSource`) | ein instanzierter Zeichenaufruf je Ebene, keine eigenen Texturen |
| Lichtbrechung | `WSSSlimeRefraction.swift` (`WSSSlimeRefractionKit`), `WSSStormLightingRenderContext.swift`, `WSSSessionResourcePool.swift` | Szenentextur und Kopie je Ebene, geleast |
| Pfützen | `WSSSlimePuddleLayer.swift`, `WSSSlimePuddleField.swift` (Maske→Abstandsfeld, `maximumSide` 1024), `WSSSlimePuddleRenderer.swift`, `WSSSlimePuddleInteraction.swift`, `WSSSlimeDropEvents.swift` | maskenbasierte Fläche, Treffer, Aufnahme fallender Tropfen |
| Masken | `WSSMaskModel.swift` (`WSSMaskSlot`: ripple, clouds, rain, fog, puddle), `WSSScalarMaskTarget.swift`, `WSSMaskCanvasSession.swift`, `WSSMaskManagement.swift`, `WSSSlimePuddleShapeEditing.swift` | gemeinsame Maskenwerkzeuge je Ziel-Slot |
| Ebene im Szenenformat | `WSSSceneDocument.swift` (`Layer.init(from:)` mit `decoder.fields([...])`), `WSSSceneEncoding.swift`, `WSSScene.swift` (Budgetprüfung) | strikter Reader, Szenengrenzen |
| Szenen-Wiedergabe | `WSSStaticResources.swift`, `WSSStaticComposition.swift`, `WSSStaticPlayer.swift`, `WSSLibraryLivePreview.swift`, `WSSPreviewView.swift` | gemeinsamer Weg für Editor-Vorschau, Desktop und Vorschaubilder |
| Editor | `WSSSlimeParameterControls.swift` (`flowEndControls`), `EditorText.swift`/`Localizable.xcstrings` (`editor.slime.flowEnd`, `shrink`, `drip`), `WSSEditorEffectEditing.swift` (`changeSlime`) | Inspektor, Undo/Redo, Texte |
| Flow-Bildeffekt (nicht Schleim) | `WSSFlowEffect.swift`, `WSSVectorField*.swift`, `WSSFlowRegion*.swift`, `WSSDirection*.swift` | Richtungsfelder, Flussbereiche, Richtungswerkzeuge für Bilder |

Gegenprobe zur letzten Zeile: In den Dateien `WSSFlow*`, `WSSVectorField*` und `WSSDirection*` kommt „Slime“ nicht vor [N].
Die Begriffe „Flussrichtung“, „Flussbereich“ und „Richtungsfeld“ der Vorgabe bezeichnen im Code ausschließlich den
Bildeffekt Flow.

## 4. Bestandsaufnahme

### 4.1 Schleimkörper und Lebenszyklus [N]

Ein Segment ist rein eine Funktion `frame(at:)` der Zeit und des Pfades; es gibt keinen gespeicherten Zustand
zwischen Bildern. Ablauf (ohne Perspektive): Wulst am Pfadanfang schwillt 0,8 s an, der Kopf läuft mit konstanter
Geschwindigkeit entlang der Bogenlänge, die Spitze wird verjüngt (`tailTaper`), Unregelmäßigkeiten wandern mit dem
Material. Am Pfadende sammelt sich das Material (`gathered`) und zieht sich bei `shrink` in 1,2 s zusammen und blendet
aus (`visibility`); bei `drip` formt sich in 0,9 s ein fallender Tropfen (`dripFrame`). Die Lebensdauer (`lifetime`)
bestimmt Zyklus, Mindestintervall und Budget. Segmente sind ereignisbasiert (`flowEvent`, Seed, Breitenvariation).

### 4.2 Wie der Schleim heute zu einem Ziel kommt [N]

Der Schleim wird nicht „zu“ einem Ziel geführt, sondern **läuft den vom Autor gezeichneten Pfad ab**. Das Ziel ist
das letzte Anker des Pfades (bzw. das erste bei `direction: reverse`). Es gibt kein Feld, keine Kraft und keine
Kollision. Das ist für einen Abfluss ausreichend: Der Autor legt den Pfad so, dass er am Abfluss endet.

### 4.3 Pfade und Bézier-Bearbeitung [N]

Gemeinsam mit Music Notes (`WSSMusicNotesPathEditing`, Overlay mit Richtungspfeil am Pfadende). Offene Pfade,
Vorlagen „Gerade Linie“ und „Offener Bogen“, Verschieben, Hinzufügen, Löschen von Ankern. Geschlossene Pfade sind nicht
unterstützt. Alle Ebenen teilen die Anker- und Tiefenwechsel-Grenzen.

### 4.4 Perspektive, Tiefe, Verschmelzung, Lichtbrechung [N]

- **Perspektive:** linearer Größenverlauf 10–200 % entlang des Pfades, Breite, Länge und Geschwindigkeit skalieren
  gemeinsam (Materialkoordinate u). Ein Verlauf 100 % → 30 % lässt den Schleim zum Pfadende hin kleiner werden und
  wirkt bereits wie „in die Ferne fließen“.
- **Tiefensteuerung:** bis zu 8 Wechsel, Teile des Flusses laufen hinter oder vor einer ausgewählten sichtbaren
  Bildebene (`depthID`), im selben Renderpass. Tropfen behalten die Seite des Austrittsankers.
- **Verschmelzung:** mehrere Segmente einer Ebene bilden eine organisch zusammengerundete Fläche ohne Zusatz-Deckkraft.
  Segmente verschiedener Ebenen verschmelzen **nicht**; sie liegen übereinander.
- **Lichtbrechung:** nutzt Neigung und Abdeckung des Materials (`shadeMaterial`), keine eigene Geometrie. Je
  brechender Ebene eine Kopie (Renderpass-Kopie, Framebuffer-Fetch), geleast aus dem Kontext der Sturmbeleuchtung.
  Ohne brechende Ebene: kein Zusatzaufwand.
- **Dicke:** `thickness = smoothstep(0, 9, nominal / total)` in `slimeFlowFragment` und `slimeFlowSeveralFragment`;
  `shadeMaterial` reduziert Deckkraft und Glanz bei geringer Dicke. Dünner werdendes Material wird also von selbst
  durchscheinender. [N] für die Formel; die sichtbare Wirkung beim Verjüngen ist **[A]**.

### 4.5 Pfützen [N]

Eigener Layertyp `slimePuddle` (`WSSSlimePuddleLayer`): ein Rechteck mit erzeugter oder gemalter Kontur. Gemalt ist ein
8-Bit-Maskenbild bis 2048 px je Seite, daraus wird ein Abstands-/Höhenfeld bis 1024 px abgeleitet
(`WSSSlimePuddleField`). Pfützen nehmen **fallende Tropfen** auf (`WSSSlimePuddleInteraction`, `WSSSlimeDropSources`),
reagieren mit Delle/Welle/Spritzern; höchstens 8 je Szene. Eine Pfütze kennt **keinen** Pfad und keinen
Oberflächenfluss: Aufgenommen werden nur Tropfen (Hängefaden, Direkttropfen, `drip`-Enden des Oberflächenflusses);
`takes` betrifft ausschließlich `freeDrop` eines Flussereignisses (`WSSSlimeLayer.flowFrames`).

### 4.6 Masken [N]

Eine gemeinsame Maskenarchitektur mit „Slots“ (`WSSMaskSlot`): Ripple, Clouds, Rain, Fog, Puddle; je Slot ein
`WSSScalarMaskContext` in `WSSScalarMaskTarget.swift`, gemeinsame Mal-/Import-/Lösch-Werkzeuge
(`WSSMaskCanvasSession`, `WSSMaskManagement`). Der Oberflächenfluss hat **keinen** Maskenslot und das Rendering
des Flusses bindet keine Maskentextur.

### 4.7 Richtungsfelder und Flussbereiche (Flow-Bildeffekt) [N]

`WSSFlowEffect`: Bildverschiebung entlang eines Vektorfeldes (`.wssvf`), optional begrenzt durch einen binären Bereich
(`.wssregion`). Das ist Bildtransport mit drei überlappenden Alterfenstern, ausdrücklich „not unlimited advection …
or fluid simulation“. Es transportiert **Bildpixel**, nicht Schleimkörper.

### 4.8 Zeit, Renderer, Editor-Vorschau, Desktop [N]

Alle Schleim-Ebenen werden aus der Szenenzeit berechnet (`flowFrames(at:)`), der Weg ist für Editor-Vorschau,
Bibliotheksvorschau und Desktop derselbe (`WSSStaticResources`, `WSSStaticPlayer`). Pause friert die Szenenzeit ein,
ein zustandsloser Frame bleibt damit korrekt. Statische Ansichten (Canvas, Vorschaubild) zeigen für Oberflächenfluss ein
ruhendes Segment (Geschwindigkeit 0 oder `showsExamplePoses`).

## 5. Beantwortung der Fragen zu Schleimbewegung und Abflussverhalten

| Frage | Antwort |
|---|---|
| Bestehende Bewegung unverändert nutzbar? | Ja. Die Bewegung entlang des Pfades ist unverändert; nur das Ende braucht ein neues Verhalten. [S] |
| Können Flussrichtungen den Schleim führen? | Nein, siehe 4.7. Die Führung erfolgt durch den Pfad. [N] |
| Flussbereiche verwendbar? | Nicht sinnvoll: sie sind Bildeffekt-Gates, nicht Schleimkörper-Ziele. [S] |
| Körper gezielt an einem Ort beenden? | Ja: Pfadende. `shrink` und `drip` beenden ihn dort. [N] |
| Verkleinern/Ausblenden/Entfernen vorhanden? | Ja für das Ende als Ganzes: `shrink` (Sammelwulst, 1,2 s Zusammenziehen, Ausblenden), Perspektive (kontinuierlich kleiner), Tiefenwechsel (hinter Bildebene). **Fehlt:** ein Verjüngen des *ankommenden Körpers* ohne Sammelwulst. [N] |
| Übergang in den Abfluss ohne Sprünge? | Mit `shrink` entsteht am Ende ein Wulst und danach ein Zusammenziehen; das liest sich als Ansammlung, nicht als Abfließen. Ein Radius, der stetig gegen null läuft, vermeidet Sprünge, weil keine Kapsel plötzlich verschwindet. [S] |
| Kontinuierlicher Fluss über längere Zeit? | Ja: Emissionsintervall mit bis zu 8 Segmenten je Ebene, 32 je Szene. Segmente überlappen und verschmelzen, sobald die Segmentlänge etwa ein Achtel der Pfadlänge übersteigt (Mindestintervall = Lebensdauer / 8). Am sichtbaren Pfadanfang schwillt jedes Segment 0,8 s an; wirklich lückenlos wirkt der Strom, wenn der Anfang verdeckt oder außerhalb liegt. [S] |
| Mehrere Körper, ein Abfluss? | Ja: mehrere Segmente einer Ebene (verschmolzen) oder mehrere Ebenen mit Pfaden zum selben Endpunkt (übereinanderliegend, nicht verschmolzen, bis 16 Ebenen). Verzweigte/zusammenlaufende Pfade innerhalb einer Ebene gibt es nicht. [N]/[S] |
| Wirkung auf die Lebensdauersteuerung? | Mit `drain` entfällt die Phase `shrinking` (1,2 s); `lifetime`, `cycle`, `budgetWindow`, Mindestintervall und Budgets sind bereits Funktionen von `lifetime` und passen sich an (`flowCapacity`, `minimumFlowInterval`). Kürzere Lebensdauer senkt das Mindestintervall. [S] |

**Ergebnis:** Keine Simulation nötig. Das gewünschte Ergebnis folgt aus einer stetigen Verjüngung am Pfadende.

## 6. Definition des Abflussbereichs

| Variante | Visuell | Editor | Wiederverwendung | Aufwand | Ressourcen | Bestandsprojekte | Erweiterbarkeit |
|---|---|---|---|---|---|---|---|
| **(1) Pfadende als Zielpunkt** (Empfehlung) | Schleim verjüngt sich in einen Punkt; passt zu Gully, Siphon, Ausguss | keine neue Bedienung: Pfad wird dort enden lassen | gesamter Oberflächenfluss | klein | keine | unberührt | Tiefe/Perspektive/Masken später kombinierbar |
| (2) Kreis-/Ellipsenbereich | Aufnahmefläche mit Radius | neues Canvas-Objekt, Griffe, Hit-Tests | teils (Transform-Griffe der Pfützen) | mittel | keine | unberührt | gut |
| (3) Freie Abflussmaske | beliebige Öffnung, Okklusion | Maskenwerkzeuge vorhanden, neuer Slot | Masken- und Overlay-Code, Puddle als Vorbild | groß | Textur je Ebene, Bindung in 4 Shader-Varianten (+Tiefe, +Brechung), Ressourcen-/Backup-Pfade | unberührt, neues optionales Objekt | sehr gut |
| (4) Endbereich des Pfades (letzter Abschnitt) | wie (1) mit einstellbarer Länge | ein Zahlenfeld, optional Markierung | gesamter Oberflächenfluss | klein | keine | unberührt | gut |
| (5) Vorhandene Flussbereiche (Flow-Effekt) | nicht verfügbar für Schleim | – | keine (siehe 4.7) | – | – | – | – |
| (6) Tiefenwechsel hinter Bildebene | Schleim verschwindet hinter einer Gitter-/Lochebene | vorhanden | vollständig, **ohne Codeänderung** | null | keine | unberührt | begrenzt auf Bildebenen mit Transparenz |

Einschätzung [S]: (1) mit der Option (4) deckt die allermeisten Wallpapers ab. (6) deckt bereits heute Gitter und
Öffnungen ab, die als eigene Bildebene vorliegen. (3) ist nur nötig, wenn die Öffnung unregelmäßig ist **und** nicht
als eigene Bildebene vorliegt; das ist ein eigener, deutlich größerer Abschnitt und sollte nur auf ausdrücklichen
Bedarf folgen (Abschnitt 8.6).

**Eignung der vorhandenen Maskenarchitektur:** Ja, für unregelmäßige Öffnungen grundsätzlich geeignet (Slot-Konzept,
Malwerkzeuge, 8-Bit-Maske ≤ 2048 px, abgeleitetes Abstandsfeld wie bei Pfützen). Keine neue Maskenarchitektur nötig,
nur ein neuer Slot (`.drain`) samt Kontext in `WSSScalarMaskTarget`, Asset-Auflistung (`maskDefinitions`),
Strukturschlüssel, Overlay und Shader-Bindung. Der Aufwand liegt in den Shadern und in Ressourcenverträgen, nicht in
den Werkzeugen. [S]

## 7. Visuelle Darstellung

### 7.1 Was vorhandene Mittel abdecken

| Übergang | Abdeckung |
|---|---|
| Schleim erreicht den Abfluss | vorhanden (Pfadende) |
| verschwindet schrittweise im Abfluss | **neu:** Verjüngung des Radius gegen Pfadende (CPU, Kapselkette) |
| Körper verkleinern sich | Perspektive vorhanden; zusätzlich Verjüngung neu |
| verschwindet hinter Masken-/Ebenengrenze | Tiefenwechsel vorhanden (Bildebene); Maske später |
| Lichtbrechung bleibt bis zum Abfließen | Brechung folgt Neigung/Abdeckung des Materials und läuft automatisch mit; sie wird mit sinkendem Radius schwächer (`min(30, 1.5 r)`). [N] Formel; Wirkung **[A]** |
| nachfolgender Schleim ohne Unterbrechung | Emissionsintervall und Verschmelzung vorhanden |

### 7.2 Nur über die bestehende Darstellung?

Ja [S]: Ein Radius gegen null am Pfadende ist ein reiner Geometrie-Unterschied. Die Fragment-Shader
(`slimeFlowFragment`, `slimeFlowSeveralFragment`, Tiefen- und Brechungsvarianten) werden nicht verändert. Es entstehen
keine zusätzlichen Renderdurchläufe.

### 7.3 Vorgeschlagenes Verhalten `drain` (Entwurf, nicht entschieden)

- Kein Sammelwulst (`gathered`), kein Zusammenziehen (`shrink`), kein Ausblenden des ganzen Segments.
- In `body(_ s:)` wird der Radius auf der letzten Strecke vor dem Pfadende mit einem stetigen Faktor
  `1 − ramp((s − (L − intake)) / intake)` multipliziert (Bezeichnung ungefähr); `intake` ist die „Einzugslänge“, im
  Material-Koordinatensystem (also mit Perspektive konsistent). Am Pfadende ist der Radius null. Optional eine leichte
  Verengung (`ease`), damit die Kante nicht abrupt wirkt.
- Lebensdauer: bis der Schwanz das Ende erreicht (`collected`), ohne `shrinking`.
- Perspektive, Breitenvariation, Tiefenwechsel, Verschmelzung, Lichtbrechung greifen unverändert, weil sie auf den
  Kapseln arbeiten.

Unbestätigte Punkte **[A]**, die ein Prototyp klären müsste: (a) wirkt das Verjüngen zusammen mit der Dicken-
abhängigen Transparenz überzeugend, (b) Knicke an der Verschmelzungsfläche mehrerer Segmente in der Verjüngung, (c) ob
die letzte Kapsel (Radius 0) eine sichtbare Spitze am Pfadende hinterlässt, (d) Verhalten bei sehr kurzen Pfaden und
bei starker Perspektive.

### 7.4 Abfluss als Teil des Hintergrundbildes

Ohne Gullydeckel-Grafik: Der Pfad endet im Abfluss des Hintergrundbildes; die Verjüngung lässt den Schleim im Punkt
verschwinden. Liegt ein Gitter oder eine Öffnung als eigene Bildebene mit Transparenz über dem Schleim, kann die
vorhandene Tiefensteuerung den Pfadabschnitt dahinter führen (Wechsel „hinter“ bei 90–100 % des Pfades). Das ist
**heute schon möglich** und braucht nur Dokumentation und ein Prüf-Wallpaper. [N]

### 7.5 Optionale spätere Gestaltung (nicht Bestandteil)

Wirbel/Soganimation, Mitdrehen der Textur, Schaum am Rand. Hinweis: Eine Spirale wird erreichbar, sobald der in
`PROJECT.md` und `FUTURE-IDEAS.md` vorgesehene parametrische Spiralgenerator existiert: ein Spiralpfad, der im Abfluss
endet, ergibt mit `drain` eine Wirbelwirkung ohne neue Rendertechnik. [S] Keine Voraussetzung.

## 8. Eigenständiger Effekt oder Erweiterung

### 8.1 Varianten

- **A – Erweiterung des Schleimeffekts:** `flowEnd` bekommt den Wert `drain`; Ebenen ohne diesen Wert verhalten sich
  unverändert.
- **B – Eigenständiger Schleimabflusseffekt:** neuer Layertyp (wie `slimePuddle`) oder neuer Modus.
- **C – Gemeinsame interne Komponenten:** das Verjüngungsprofil und die Lebensdauerlogik als kleine, getrennte
  Funktionen in `WSSSlimeFlow`, die `frame(at:)` aufruft; der Abfluss teilt Pfad, Zeitplan, Renderer, Material,
  Tiefe, Perspektive, Brechung, Budgets.

### 8.2 Bewertung

| Kriterium | A (+C) | B |
|---|---|---|
| Aufwand Renderer | sehr gering (nur CPU-Geometrie) | hoch, wenn eigener Pfad/Layer; gering nur, wenn Renderer geteilt wird |
| Aufwand Editor | gering: ein Eintrag im Auswahlfeld, optional ein Feld | hoch: neue Ebenenart, Hinzufügen, Inspektor, Pfadbearbeitung, Duplizieren, Ebenenliste |
| Effektliste | unverändert | ein weiterer Eintrag |
| Bestehende WSS-Projekte | unberührt | unberührt |
| Ressourcenverträge | keine neuen | neue Layer-Budgets, Strukturen, ggf. Backup-Pfade |
| Kompatibilität | wie bisherige optionale Schlüssel/Enum-Werte | neuer Layertyp, ältere Leser lehnen ab |
| Testaufwand | gering bis mittel (gezielte Tests am Ende des Pfades, Regression durch Bildvergleich) | mittel bis hoch |
| Wartbarkeit | eine Implementierung des Flusses | zwei Wege oder Kopie |
| Regressionsrisiko | gering, wenn `frame(at:)` für `shrink`/`drip` bitgleich bleibt | geringer für den Bestand, aber hohes Dopplungsrisiko |
| Erweiterung | gut (Maske, Parameter, Spirale) | gut, aber doppelte Pflege |

**Empfehlung: A + C.** Begründung: Der Abfluss unterscheidet sich vom bestehenden Fluss nur im Verhalten am Ende;
alles andere (Pfad, Zeit, Material, Tiefe, Brechung, Verschmelzung, Budgets, Speicher) ist schon entwickelt, getestet
und optimiert. Ein eigener Effekt würde entweder Code kopieren (ausdrücklich nicht gewollt) oder eine künstliche
Hülle um denselben Renderer legen. Die Benennung in der Oberfläche kann trotzdem „Abfluss“ lauten (Auswahlfeld
„Verhalten am Ende“: Zusammenziehen, Tropfen, Abfließen). [S]

### 8.3 Größe der Änderung (nachgewiesene Berührungspunkte)

- `WSSSlimeConfiguration.FlowEnd` (Enum, Dekodierung, Kodierung `flowEnd != .shrink`): Fallzusatz. Im ganzen Quelltext
  wird `FlowEnd` nur über `== .drip` ausgewertet und im Auswahlfeld per `allCases` aufgezählt; **es gibt keinen
  `switch` über den Enum** [N], ein neuer Fall bricht also keinen bestehenden Code.
- `WSSSlimeFlow.Parameters.init(_:)`, `frame(at:)` (Verzweigung für `drain`), `lifetime`/`active`/`budgetWindow`.
- `WSSSlimeFlowPreview.swift` und die statischen Ansichten: ruhendes Segment bleibt unverändert (Geschwindigkeit 0).
- Auswahlfeld in `WSSSlimeParameterControls.flowEndControls` und Texte `editor.slime.drain` (DE/EN) samt
  Hilfetext.
- Dokumentation: `docs/effects/SLIME.md`, Anleitungen `SCHLEIM.md`/`SLIME.md` (fließen in das integrierte Handbuch).

### 8.4 Nicht berührte Stellen [N]

Shader, Pipelines, Texturen, Kacheln, Tiefensplit (`WSSSlimeDepth` arbeitet auf Kapseln und Fortschritt), Zeitplan,
Pfützen, Tropfenereignisse (`exitDrip` nur für `drip`), Szenenbudget (`slimeFlowCapacity` greift über
`flowCapacity`).

### 8.5 Verhältnis zu Speicher/Verträgen

Siehe Abschnitt 12 und 11.

### 8.6 Maskenabfluss als spätere Erweiterung (nicht Teil der Empfehlung)

Würde eine Abflussmaske je Ebene einführen (Okklusion/Abschwächung der Abdeckung innerhalb der Maske). Aufwand und Risiko
liegen im Shader (vier Varianten × Tiefe × Brechung, Texturbindung ohne Mehrverbrauch von Regionen), in den
Ressourcenverträgen und in Backup/Restore. Nur auf ausdrückliche Entscheidung, nach dem Prototyp von `drain`.

## 9. Verhältnis zum Pfützeneffekt

**Technische Wiederverwendung** möglich, aber für den Kernabfluss **nicht nötig**: Maske und Maskenwerkzeuge, das
Abstandsfeld (`WSSSlimePuddleField`) und das Slot-Muster wären Bausteine eines Maskenabflusses (8.6).

**Funktionale Kopplung** zwischen Fluss und Pfütze gibt es heute **nicht**, außer dass `drip`-Tropfen von Pfützen
aufgenommen werden. Ein Fluss, der in eine Pfütze mündet, verschmilzt nicht mit ihr (andere Ebene, andere Renderer,
Deckkraft addiert sich beim Überlappen). Eine echte Kopplung (Ansammlung, Pfütze „läuft ab“, Pegel) würde Zustand
benötigen, den die zustandslose Architektur bewusst nicht hat; sie wäre eine allgemeine Flüssigkeitssimulation und ist
**nicht vorzusehen**. Ohne Codeänderung möglich: ein `drip`-Ende, das in eine Pfütze am Rand des Abflusses fällt
(Aufnahme, Wellen); die Pfütze bleibt dann sichtbar und „fließt nicht ab“. Ebenenreihenfolge und Brechung wie
bisher.

Empfehlung: **keine Kopplung** im ersten Schritt; `drain` ist für sich vollständig. [S]

## 10. Editor und Bedienung

Vorhandene Bedienkonzepte (nachgewiesen):

- Pfad: Pfadbearbeitung, Vorlagen, Richtungspfeil am Pfadende; Pfeil zeigt bereits die Zielrichtung und liegt
  im Overlay (`WSSMusicNotesPathOverlay`).
- Inspektor: Auswahlfeld „Verhalten am Ende“ (`flowEndControls`) mit `Picker`; Undo/Redo über `changeSlime`; Eingabe-
  prüfung über `finishEditing()`.
- Texte in `Localizable.xcstrings` mit DE/EN; `LocalizationAudit.swift` prüft Vollständigkeit.
- Accessibility: Auswahlfeld und Zahlfelder sind Standard-Controls bzw. vorhandene Feldkomponenten
  (`field(...)`); ein neuer Eintrag im Auswahlfeld erzeugt keine neue Bedienart. Neue Overlay-Elemente würden eigene
  Accessibility-Prüfung brauchen (nur bei Option Markierung).

**Neu tatsächlich nötig:** ein Eintrag „Abfließen“ / „Drain“ im Auswahlfeld, ein Hilfetext (`caption`). Nichts weiter.

**Notwendiger Parametersatz:** keiner zusätzlich. **Denkbare Komfortfunktionen** (jeweils Entscheidung offen): ein
Zahlenfeld „Einzugslänge“ (Standard etwa 3 Breiten), eine Markierung des Einzugsbereichs am Pfadende im Canvas, ein
Vorlagenpfad „zum Abfluss“.

## 11. WSS-Format und Kompatibilität

Nachgewiesen [N]:

- WSS bleibt `wss-scene` Version 1. Der Reader ist strikt: unbekannte Felder und Versionen werden abgelehnt
  (`decoder.fields(...)`), ohne Migration. Neue optionale Schlüssel wurden bisher immer so eingeführt; ältere
  Leser lehnen solche Dateien ab. Dieser Mechanismus ist dokumentiert (`WSS-SCENE-FORMAT.md`, `docs/effects/SLIME.md`:
  „Older strict readers reject files with it“).
- `flowEnd` ist bereits ein optionaler Schlüssel der Slime-Konfiguration, geschrieben nur bei Abweichung von `shrink`.
  Der Wert `"drain"` wäre für ältere Wupsy-Versionen ein unbekannter Enum-Wert beim Dekodieren (`decode(FlowEnd.self)`)
  und damit eine ungültige Datei. **Unbestätigt [A]:** das tatsächliche Verhalten der veröffentlichten Version 0.9.1
  (Fehlermeldung, kein Absturz) wäre im Integrationsabschnitt mit einem 0.9.1-Leser zu prüfen (wie bei JPEG J5).
- Bestehende Projekte: ohne `drain` bitgleich gespeichert und gerendert (Ziel der Regressionsprüfung).
- Keine neuen Ressourcen, keine neuen Dateien, keine Änderung von Limits (16 Schleimebenen, 8/32 Segmente, 64 Tropfen).
  Backup/Restore: nicht berührt, da das Manifest nur einen Wert mehr enthält.
- Validierung: `drain` ist nur im Modus `surfaceFlow` wirksam und wird sonst – wie `drip` – gespeichert, aber ignoriert
  und in den fallenden Modi nicht angezeigt. Einzugslänge (falls aufgenommen): Bereich und Standard analog zu
  `FlowValue` (optionaler Schlüssel, nur bei Abweichung geschrieben).

**Keine Abwärtskompatibilität wird versprochen.** Zusätzlich der übliche Hinweis in README/Release-Notes
(„Dateien mit dieser Funktion brauchen eine Wupsy-Version, die sie kennt“).

## 12. Speicher und Rendererleistung (Schätzungen)

Grundlage: `docs/SLIME-PERFORMANCE.md` (Abschlussmessung 4.6, Grafikregionen 0.9.1, Lichtbrechung 1.4, Körperliste 1.5b).

- **Metal-Ressourcen:** Der Oberflächenfluss nutzt je Ebene einen kleinen geteilten Puffer pro Frame und einen
  instanzierten Zeichenaufruf, ohne Offscreen-Texturen oder Zusatzdurchgänge [N]. `drain` fügt nichts hinzu. Die
  Grundlast von 24 Regionen je laufender Bildschleife, die 17 Regionen der Brechung (nach 1.4 ohne Blit) und die 7
  Regionen des Flusskörpers (nach 1.5b) bleiben unberührt. **[S]** erwartete Änderung: 0 Regionen, 0 MiB.
- **GPU:** gleicher Shader, gleiche Kapselzahl (höchstens 128 + 2 je Segment). Die Verjüngung verringert die
  abgedeckte Fläche leicht. **[S]** erwartete Änderung: nicht messbar bis leicht kleiner.
- **CPU:** je Kapsel eine zusätzliche Rampenberechnung in `body(_)`. Gemessene Grundlage: 1,4–2,2 ms Kodierung für vier
  Flussebenen auf dem Desktop. **[S]** erwartet: im Rauschen (< 0,05 ms).
- **Physical Footprint, temporäre Last, Editor-Vorschau, Desktop:** unverändert **[S]**.
- **Nicht benötigt:** zusätzliche Texturen, Zwischenpuffer, Richtungsfelder, weitere Schleimkörper.
- **Rückfallrisiko früherer Speicherprobleme:** Die zurückgenommenen Probleme (Blit-Kopie, Körperliste im Shader,
  Zusatzdrawables) hängen an Shadern, Kopien und Leases; keiner dieser Pfade wird berührt. Beim Maskenabfluss (8.6)
  bestünde das Risiko neuer Regionen durch Textur-/Kopiepfade und wäre vorab zu messen.

Die Schätzungen werden nicht in S1 gemessen. Messung nur im Abschlussabschnitt, als kurze, einzeln freigegebene
Vergleichsmessung mit Regionenzählung (Muster aus „Grafikregionen im laufenden Rendern“).

## 13. Schutz bestehender Effekte

Gemeinsam genutzte Stellen: `WSSSlimeFlow.frame(at:)`, `Parameters.init`, `lifetime`/`active`/`budgetWindow`,
`WSSSlimeConfiguration` (Dekodierung/Kodierung/Validierung), Auswahlfeld und Texte. Alles andere bleibt unberührt.

**Strategie (vorgeschlagen)** nach dem bewährten Muster der früheren Phasen:

1. **Bitgleichheit:** Referenzbilder und Manifeste aller Slime-Prüf-Wallpapers (`Test-Wallpaper/WSS-Slime-*`,
   insbesondere Surface-Flow, -Multi, -Drip, -Perspective, -Depth, Refraction-Depth/-Puddles) vor und nach der Änderung
   vergleichen: gleiche Zeitpunkte, Vorschaubild, statisches Canvas. Erwartung: 0 abweichende Pixel; kodierte Manifeste
   identisch.
2. **Gezielte Tests:** `drain` am Ende (Radius 0 am Pfadende, stetig, ohne Kapsel-Sprung zwischen Frames), Lebensdauer,
   Mindestintervall/Budget, Perspektive vorwärts/rückwärts, Reverse, Tiefenwechsel nahe dem Ende, mehrere Segmente,
   Breitenvariation, Brechung an/aus, Seed-Determinismus, Speichern/Wiederöffnen, Duplizieren, Undo/Redo des
   Auswahlfeldes, ungültige Werte.
3. **Kombinationen:** Fluss + Pfütze (Ebenenreihenfolge), `drip` unverändert (Pfützenaufnahme), Pause/Fortsetzen/Stopp
   (zustandslos), Editor-Vorschau gegen Desktop (gleicher Weg), Fensterwechsel, Bibliotheksvorschau.
4. **Format:** Lesen/Schreiben von Bestandsdateien unverändert; 0.9.1-Leser lehnt neue Datei verständlich ab;
   Backup/Restore-Rundlauf mit einer Datei, die `drain` nutzt (Muster J5).
5. **Strikter Metal-Lauf** nur gezielt (`WUPSY_REQUIRE_METAL_PRESENTATION=1`), kein Vollsuiteneinsatz ohne Freigabe.

## 14. Vergleich mit dem Luft- und Seifenblaseneffekt

Grundlage: in der Dokumentation existiert **kein** Konzept zu den Blasen (nur die Zeile in `PROJECT.md`). Der Vergleich
beruht daher auf einer groben Einordnung **[A]**, ohne Machbarkeitsanalyse.

| Kriterium | Schleimabfluss | Luft-/Seifenblasen |
|---|---|---|
| Wiederverwendbare Komponenten | sehr viele (gesamter Oberflächenfluss) | wenige: Szenenzeit, Zeitplan/Seed (`WSSSlimeSchedule`), Ebenen-/Editor-Gerüst, evtl. Brechungs-Leases; Darstellung neu |
| Neuentwicklung | klein | groß: neuer Layertyp, Renderer, Parameter, Inspektor, Format |
| Rendereränderungen | keine Shader, nur CPU-Geometrie | neuer Renderer (Dünnschichtfarben/Spiegelung/Brechung) |
| Editoränderungen | ein Auswahlwert (+ optional ein Feld) | neue Ebenenart mit vollem Inspektor |
| Technische Risiken | gering, im Prototyp prüfbar | mittel bis hoch (Optik, Speicher, Brechungs-Kopien, Mengenbudgets) |
| Testaufwand | gering bis mittel | hoch |
| Auswirkung auf Bestehendes | gering, über Bitgleichheit absicherbar | gering für Bestand, wenn eigener Layertyp |

**Empfehlung:** Abfluss zuerst. Er ist klein, validiert die Regressionsstrategie und schafft keine Abhängigkeit für die
Blasen. Die Blasen brauchen vor dem Start eine eigene Konzeptanalyse. Zeitangaben ohne Grundlage werden nicht gemacht.
Eine mögliche Mischung (Abfluss + Spiralgenerator, weil die Spirale den Abfluss zum Wirbel macht) ist eine Option des
Projektverantwortlichen, keine technische Notwendigkeit.

## 15. Empfohlener Entwicklungsplan

Alle Abschnitte einzeln überprüfbar; jeweils mit Freigabe durch den Projektverantwortlichen.

**S2 – Technischer Machbarkeitsnachweis (Debug-Vorschau, nichts im Format)**
- *Ziel:* Beweisen, dass die Verjüngung visuell überzeugt (Abschnitt 7.3, [A]-Punkte a–d).
- *Umfang:* Prototyp `drain` in `WSSSlimeFlow` hinter einem Debug-Schalter; 3–4 Profilvarianten (Länge, Kurve); Prüfpfade
  (`TestPath`) mit Perspektive, Tiefe, mehreren Segmenten, Brechung; Bildvergleichsreihe.
- *Abhängigkeiten:* keine.
- *Abnahme:* Bitgleichheit von `shrink`/`drip` gegenüber dem Ausgangsstand; Sichtprüfung durch den Projektverantwortlichen; Entscheidung über
  Profil, Einzugslänge fest oder einstellbar, Markierung ja/nein.

**S3 – Integration (Abflusslogik, Editor, Format, Texte)**
- *Ziel:* `flowEnd: drain` als Produktfunktion.
- *Umfang:* Enum-Wert, Kodierung/Dekodierung/Validierung, Lebensdauer und Budgets, Auswahlfeld und Hilfetext DE/EN,
  ggf. ein Zahlenfeld, statische Ansichten und Vorschaubild, Undo/Redo, Tests, Prüf-Wallpaper `WSS-Slime-Surface-Flow-Drain-v1`,
  0.9.1-Leserprüfung.
- *Abhängigkeiten:* S2 akzeptiert.
- *Abnahme:* gezielte Tests, Bitgleichheit der Bestandsfixtures, manuelle Abnahme von Editor und Desktop, Speichern/Wiederöffnen,
  Backup/Restore-Rundlauf.

**S4 – Abschlussprüfung und Dokumentation**
- *Ziel:* Belegen, dass nichts Bestehendes regrediert und Ressourcen unverändert sind; Dokumentation.
- *Umfang:* kurze Vergleichsmessung (Regionen, Footprint, CPU/GPU) auf Release-App, einzeln freigegeben; strikter Metal-
  Lauf der Slime-Gruppen; `docs/effects/SLIME.md`, Anleitungen `SCHLEIM.md`/`SLIME.md`, README/Release-Notes-Entwurf,
  `docs/WSS-SCENE-FORMAT.md`, `PROJECT.md`.
- *Abnahme:* Messbericht, Dokumentationsprüfung, keine neue Regression.

**S5 – optional, nur auf Entscheidung: Maskenabfluss** (8.6) mit eigener Analyse vor dem Start.

Keine weitere Aufteilung: Die Änderung ist zu klein dafür.

## 16. Offene Entscheidungen des Projektverantwortlichen

| # | Entscheidung | Empfehlung |
|---|---|---|
| 1 | Eigenständiger Effekt oder Erweiterung des Schleimeffekts | Erweiterung (A+C): `flowEnd` bekommt „Abfließen“. |
| 2 | Art des Abflussbereichs | Pfadende als Zielpunkt; Maske nur bei ausdrücklichem Bedarf (S5). |
| 3 | Gewünschtes visuelles Verhalten | Verjüngung gegen null ohne Sammelwulst, ohne Wirbel; Wirbel später über Spiralpfad möglich. |
| 4 | Einzugslänge: fest oder einstellbar | Erst im Prototyp (S2) entscheiden; Standardempfehlung: ein Zahlenfeld nur, wenn ein fester Wert nicht reicht. |
| 5 | Markierung des Einzugsbereichs im Canvas | Nicht im ersten Schritt. |
| 6 | Bezeichnung in der Oberfläche | „Abfließen“ / „Drain“ im Feld „Verhalten am Ende“. |
| 7 | Verbindung mit dem Pfützeneffekt | Keine funktionale Kopplung. |
| 8 | Reihenfolge gegenüber Luft-/Seifenblasen | Abfluss zuerst. |
| 9 | Spiralgenerator zusammen mit dem Abfluss | Getrennt entscheiden; kein technischer Zwang. |
| 10 | Abfluss auch für Hängefaden/Direkttropfen? | Nein: sie fallen frei und haben kein Pfadende. |

Bereits verbindlich entschiedene Punkte (Format Version 1, keine Simulation, Ressourcenlimits, Handbuch, JPEG) werden
nicht erneut zur Diskussion gestellt.

## 17. Grenzen dieser Analyse

- Nichts wurde gebaut, ausgeführt oder gemessen; Aussagen zur visuellen Wirkung und zu Leistung sind **[A]/[S]**.
- Das Verhalten der veröffentlichten Version 0.9.1 mit einer Datei, die `flowEnd: "drain"` enthält, wurde nicht
  ausprobiert; Folgerung aus dem Reader-Code.
- Zu den Blasen liegt kein Konzept vor; Abschnitt 14 ist eine Einordnung, keine Analyse.

## 18. Akzeptierte Architekturentscheidungen (nach Abnahme von S1, 2026-12-08)

Der Projektverantwortliche hat den Bericht angenommen. Verbindlich für S2 bis S4:

| # | Entscheidung |
|---|---|
| 1 | **Architektur A + C:** Erweiterung des vorhandenen Oberflächenflusses (`WSSSlimeFlow`) um ein Pfadende-Verhalten `drain`, mit gemeinsamen kleinen Funktionen. Kein eigener Effekt, kein neuer Layertyp. |
| 2 | **Abflussbereich:** das Pfadende als Zielpunkt. Kein Kreis-/Ellipsenbereich, keine Maske im ersten Schritt. |
| 3 | **Visuelles Verhalten:** stetige Verjüngung des Radius gegen null; kein Sammelwulst, kein Zusammenziehen, kein Ausblenden des ganzen Segments, kein Wirbel. |
| 4 | **Einzugslänge:** offen. Im Prototyp (S2) wird mit festen, benannten Varianten verglichen; ob fest oder einstellbar, wird nach der Sichtprüfung entschieden. |
| 5 | **Markierung des Einzugsbereichs im Canvas:** nicht im ersten Schritt. |
| 6 | **Bezeichnung:** „Abfließen“ / „Drain“ im Feld „Verhalten am Ende“ (erst in S3). |
| 7 | **Pfütze:** keine funktionale Kopplung. |
| 8 | **Reihenfolge:** Abfluss vor den Luft- und Seifenblasen. |
| 9 | **Spiralgenerator:** getrennt zu entscheiden. |
| 10 | **Hängefaden und Direkttropfen:** kein Abfluss. |
| 11 | **Maskenabfluss:** nur optional und später (S5), mit eigener Analyse. |
| 12 | **Plan:** S2 Prototyp (nur Debug-Pfad), S3 Produktintegration, S4 Abschlussprüfung und Dokumentation. S3 beginnt erst nach manueller Abnahme von S2. |

Die offenen Annahmen **[A]** aus Abschnitt 7.3 (a–d) und die offenen Fragen (letzte Kapsel, dickenabhängige Transparenz,
Verschmelzung mehrerer Segmente) werden in S2 untersucht; die Ergebnisse stehen im S2-Bericht, nicht in diesem Dokument.
