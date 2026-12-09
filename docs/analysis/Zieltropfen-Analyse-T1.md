# Zielgebundene Schleimtropfen – Machbarkeitsanalyse (0.10.0, Auftrag T1)

Ausgangscommit: `96f47e2`. Reine Machbarkeitsanalyse: Quellcode und Fachdokumente gelesen, nichts gebaut,
nichts gemessen, nichts visuell geprüft, kein Code, Szenenformat oder Dokument außer diesem verändert.
Alle Aussagen sind gekennzeichnet:

- **[Beleg]**: im Quellcode oder in der Fachdokumentation gelesen (Datei genannt).
- **[Annahme]**: begründete Vermutung, nicht geprüft.
- **[Vorschlag]**: neue Erweiterung, existiert nicht.

## 1. Zusammenfassung

1. **Die einfache Bedienung ist realisierbar.** Pfützenform, Position, Drehung und Abflussöffnungen liegen
   bereits als vorbereitetes Abstandsfeld vor, und die Trefferberechnung ist schon analytisch, zustandslos und
   pro Tropfen. Eine Verknüpfung „Quelle → Pfütze“ ersetzt im Kern nur die Wahl des Einsinkpunkts und die
   Fallstrecke.
2. **Die Ursache der heutigen Konzentration ist belegt:** Der Einsinkpunkt liegt immer in der Mitte (±15 %)
   der *ersten* Materialstrecke entlang der Fallinie, begrenzt durch die eine feste Fallstrecke der Quelle.
   Die Tiefe des Auftreffens ist damit eine Funktion der Geometrie, nicht des Zufalls (Abschnitt 4).
3. **Vorzeitiges „Aufnehmen“ am hinteren Rand** entsteht nicht durch eine Maskenkante, sondern durch diese
   Tiefenwahl und die Fallstrecken-Begrenzung. Die Übergabe an die Pfütze ab der ersten Berührung ist davon
   getrennt und bleibt unverändert nutzbar.
4. **Empfehlung:** zustandslose, geometrische Zielwahl (Ansatz **V2**, „Zielpunkt zuerst“), zuerst als
   Prototyp in zwei Stufen: Stufe 1 Tiefenwahl entlang der eigenen Fallinie (Ansatz V1), Stufe 2 seitliche
   Verteilung über die Pfützenfläche. Keine Simulation, keine neuen Renderpässe, keine neuen GPU-Ressourcen.
5. **Wesentlich einfacher als zunächst angenommen** ist Stufe 1: Sie betrifft im Kern nur `hit()` und die
   Kandidatenliste (Abschnitt 8, V1). Aufwendiger ist nur die seitliche Verteilung (V2), weil die Quelle
   ihre Starts selbst zeichnet (Abschnitt 8).
6. Zusätzliche Ressourcen: keine Texturen, keine Renderpässe, keine neuen Puffer in der GPU; auf der CPU
   eine Tabelle von wenigen hundert Bytes je Quelle-Pfütze-Paar, einmal je Szenenvorbereitung.
7. Szenenformat: zwei optionale Schlüssel (Zielverweis an der Quelle, stabile Kennung an der Pfütze), WSS
   bleibt Version 1, nach dem Vorbild von `depthID`. Wallpaper ohne Verweis bleiben unverändert (Abschnitt 10).

## 2. Anforderung und Abgrenzung

Eine Tropfenquelle (rechteckige Startregion außerhalb des Bildes, die eine unsichtbare Decke darstellt)
soll mit einer Schleimpfütze verknüpft werden können. Wupsy soll die Tropfen natürlich über die tatsächlich
vorhandene Pfützenfläche verteilen, hinten wie vorne, ohne Zielmaske, Pfade oder manuelle Auftreffpunkte.
Ohne Verknüpfung bleibt alles wie bisher. Die Analyse betrachtet die zwei fallenden Modi (Direkter Tropfen,
Hängender Faden). Der Oberflächenfluss mit Tropfenende wird in Abschnitt 6 eingeordnet.

## 3. Bestandsaufnahme

| Komponente | Datei | Befund [Beleg] | Wiederverwendung |
|---|---|---|---|
| Ereignisquelle | `WSSSlimeDropEvents.swift` | `WSSSlimeDropSources`: eine analytische Quelle aller drei Modi; Tropfen `(Quelle, Ereignis)` mit `start`, `release`, `end`, `origin`, `direction`, `diameter`, Fallgesetz `min(distance, a·t²)`. Kein Verlauf, kein Cache; `drops(from:to:)` arbeitet nur im Fenster. | unverändert |
| Zeitplan und Seeds | `WSSSlimeSchedule.swift` | Persistierte SplitMix64-Ströme je Eigenschaft (Zeit, Größe, Position X/Y, Formation). | unverändert, neuer Strom möglich |
| Startposition | `WSSSlimeLayer.swift` | `spawnOffset(event:axisX:axisY:)`: gleichverteilt im Rechteck, aus den Strömen X/Y; Punktquelle ohne Versatz. | erweiterbar (3 Aufrufstellen) |
| Tropfengröße je Ereignis | `WSSSlimeLayer.swift` | `sized(event:)` setzt `dropSize` je Ereignis; Größenvariation gilt in beiden fallenden Modi (5 Aufrufstellen). | derselbe Kanal für Perspektive |
| Fallstrecke | `WSSSlimeLayer.swift` | `distance`, 24…9158 px, eine Zahl je Quelle; geht in Fallgesetz, Ausblendlänge und die Kapazitätsprüfung ein. | ersetzbar durch abgeleiteten Wert |
| Treffer | `WSSSlimePuddleInteraction.swift` | `hit(_:)`: Marsch entlang der Fallinie im vorbereiteten Abstandsfeld, Kandidatenpfützen je Quelle (Vorfilter durch Begrenzungsboxen und Zeichenreihenfolge). | Kern der Erweiterung |
| Materialstrecke | `WSSSlimePuddleField.swift` | `WSSSlimePuddleStretch.first`: erste Strecke ≥ ¼ Tropfendurchmesser (mind. 2 px), die innerhalb der Fallstrecke beginnt; Konturen per Bisektion. | erweitern (alle Strecken) |
| Pfützengeometrie | `WSSSlimePuddleField.swift`, `WSSSlimePuddleRenderer.swift` | `WSSSlimePuddlePrepared`: Abstandsfeld (≤ 1024 px je Seite) in lokalen Szenenpixeln, unveränderlich, gemeinsam genutzt, unabhängig von Position und Drehung; Gebiets-Etiketten (`areas`). | unverändert |
| Abflussöffnung | `WSSSlimePuddleField.swift` | Das Abstandsfeld einer Pfütze mit Abfluss ist das *abgeflossene* (`init(_:drained:distance:)`): die Öffnung ist aus der Kontur geschnitten, dort ist der Abstand positiv. | wirkt von selbst |
| Wellen, Spritzer | `WSSSlimePuddleInteraction.frame`, `WSSSlimeSplash.swift` | Eine Welle je 0,1 s-Raster an `hit.point` (lokal), Stärke aus Durchmesser und Aufprallgeschwindigkeit, Spritzer aus den Wellen. | unverändert |
| Übernahme | `WSSSlimePuddleInteraction.frame` | `takes` je Quelle/Ereignis (`approaching`/`taken`) steuert, wer den Tropfen zeichnet; Übergabe ab der ersten Berührung der Materialkontur. | unverändert |
| Perspektive | `WSSSlimeFlowWarp.swift`, SLIME.md „Perspective“ | Größenverlauf entlang eines *Pfades* nur im Oberflächenfluss; fallende Modi haben keinen. Pfützen kennen nur `wavePerspective` (0,25…1, Standard 1) als Abflachung von Welle, Delle und Spritzern. | Vorbild, nicht direkt nutzbar |
| Ebenenverweise | `WSSMusicNotesDepth.swift`, `WSSScene.swift`, `WSSEditorLayerEditing.swift`, `WSSEditorLayerOrder.swift` | Bild-Ebene mit optionaler szenenweit eindeutiger `depthID` (UUID); Quellen verweisen darauf; fehlendes Ziel fällt auf die normale Reihenfolge zurück, Einstellungen bleiben; Kopie einer Zielebene bekommt eine neue UUID; Auswahlliste im Inspektor. | Vorbild für Ziel-Pfütze |
| Szenenformat | `WSSSceneDocument.swift`, WSS-SCENE-FORMAT.md | Strikte Felder: unbekannte Schlüssel werden abgelehnt; additive Schlüssel in v1 mit Hinweis „ältere Leser lehnen ab“ (Präzedenzfälle: `drain`, `drainMask`, `perspective`). | gleiches Verfahren |

Zeichenreihenfolge [Beleg]: Eine Pfütze nimmt nur Tropfen von Quellen, die *über* ihr gezeichnet werden
(`meets`, kleinerer Ebenenindex liegt darunter); nur der Oberflächenfluss mit Tiefensteuerung hat eigene
Seitenregeln.

## 4. Warum die Tropfen heute nicht verteilt landen

[Beleg] `WSSSlimePuddleInteraction.hit` und `WSSSlimePuddleStretch.first`:

1. Die Fallinie ist eine Gerade ab `origin` in `direction`. Es zählt nur die **erste** zusammenhängende
   Materialstrecke, die innerhalb der Fallstrecke *beginnt*.
2. Der Einsinkpunkt ist `entry + length · (0,5 + 0,3 · (Zufall − 0,5))`, also 35…65 % dieser Strecke, danach
   auf `distance` begrenzt (`min(entry + depth, drop.distance)`; bei Kürzung genügt „Material genug“).
3. Die seitliche Lage kommt allein aus `spawnOffset` (Gleichverteilung im Rechteck bzw. fester Punkt).
4. Die Fallstrecke ist **eine Zahl je Quelle**. Endet sie in der Pfütze, ist der Einsinkpunkt bei *allen*
   Tropfen derselben Quelle derselbe Abstand vom Start.

Folgerungen:

- Tiefe des Aufpralls ist praktisch durch Geometrie und Fallstrecke festgelegt. Eine Verteilung von hinten
  bis vorne entsteht nur zufällig über die Form des Pfützenumrisses, nie bewusst.
- Reicht die Fallstrecke nicht bis zur Pfütze, fallen die Tropfen als Fehlschlag ohne Treffer und blenden aus
  (SLIME.md: „Misses fall and fade exactly as before; no fall is extended“). Eine Startregion nach unten zu
  vergrößern ist daher der einzige heutige Ausweg, mit dem von Marcus beschriebenen Nachteil sichtbarer
  Startpunkte im Bild.
- [Beleg] Die Übergabe an die Pfütze beginnt ab der ersten Berührung („first moment anything of the drop could
  touch material“). Von da an zeichnet die Pfütze den fallenden Tropfen mit `replaceBelow` über ihrer
  Oberfläche, ohne Verschmelzen (`sinking = 0`); erst ab Kontakt sinkt und verschmilzt er. Die Übergabe selbst
  nimmt also nichts auf. **[Annahme]** Der Eindruck „im hinteren Bereich aufgenommen“ entsteht aus Punkt 2 und 4;
  ob der Tropfen zwischen hinterem Rand und Einsinkpunkt als „in der Luft“ lesbar ist, ist die erste
  Prototypfrage (Abschnitt 11).

## 5. Machbarkeit der Anforderungen

### 5.1 Auftreffpunkte

Ziel: natürliche Verteilung über die tatsächliche Fläche, auch bei gemalten und unregelmäßigen Formen, mit
Position, Größe und Drehung, ohne Konzentration am Hinterrand oder an Kanten.

- [Beleg] Das Abstandsfeld enthält alles dafür Nötige: Innen/Außen, Abstand zur Kontur, abgeflossene
  Öffnungen, Gebiets-Etiketten für getrennte Inseln. Es wird einmal je Form vorbereitet und bei Verschieben
  und Drehen wiederverwendet.
- [Vorschlag] Auswahl in zwei Schritten, beide aus Seeds des Ereignisses, ohne Zustand:
  1. **Seitliche Lage** aus der Verteilung der Materiallänge über die Querachse zur Fallrichtung (Tabelle, 64…128
     Klassen), sodass Dichte je *Fläche* gleichmäßig ist und schmale Fortsätze nicht bevorzugt werden.
  2. **Tiefe** gleichverteilt über die *gesamte* Materiallänge der Linie (alle Strecken, nicht nur die erste;
     Öffnungen und Inseln-Lücken sind von selbst ausgeschlossen).
- [Vorschlag] Randabstand: ein Kandidat gilt nur, wenn `−signedDistance ≥ 0,6 · Tropfenradius` (Kontur und
  Öffnungsrand ausgenommen); nach wenigen weiteren seedbasierten Versuchen Rückfall auf die Strecken-Mitte.
  Das vermeidet Konzentration an Kanten und halbe Tropfen am Rand ohne Schleife über das Feld.
- [Vorschlag] Gleichmäßigkeit über die Zeit: Der Zufall je Ereignis kommt aus einer Folge mit niedriger
  Diskrepanz (z. B. gemischte R2-Folge mit seedbasiertem Versatz) statt aus unabhängigen Würfen. Aufeinander
  folgende Ereignisse landen dann nicht nebeneinander, Cluster innerhalb von 0,3 s (Einsinkzeit) werden selten.
  Das bleibt eine reine Funktion des Ereignisindex.
- Berücksichtigung von Position, Größe, Drehung: Das Feld liegt im lokalen Rechteck der Pfütze; Abbildung in
  Szenenkoordinaten wie bei `local(_:)`. Neue Maske, Größe oder Profil → neue Vorbereitung (wie bisher).
  Verschieben/Drehen: nur die quellenbezogene Tabelle (Abschnitt 7) wird neu gebildet.

### 5.2 Fallbewegung

- Tropfen entstehen weiter in der Startregion und fallen entlang der unveränderten Fallrichtung der Quelle.
  [Vorschlag] Keine schrägen Bahnen: Eine Ausrichtung auf den Zielpunkt über einen Winkel würde je Ereignis eine
  eigene Zeichenrichtung verlangen (`Placement` gilt je Ebene) und sichtbar seitliche Bewegung erzeugen. Der
  Zielpunkt liegt stattdessen immer *auf der Fallinie* des Tropfens.
- Vorzeitige Aufnahme am Hinterrand: entfällt, weil der Einsinkpunkt nicht mehr „Mitte der ersten Strecke“,
  sondern beliebig tief auf der Linie liegt. Die Fallstrecke wird je Quelle automatisch so gewählt, dass auch
  der entfernteste Zielpunkt erreicht wird (Abschnitt 7).
- Startregion schmaler oder versetzt: Mit Stufe 2 (V2) werden Ziele nur im Streifen gewählt, den die Startregion
  entlang der Fallrichtung überstreicht; Pfützenteile außerhalb des Streifens bekommen keine Tropfen (ehrlich,
  nicht kaschiert). Mit Stufe 1 (V1) gilt dasselbe, aber Tropfen mit Startposition neben der Pfütze fallen als
  Fehlschlag durch (Abschnitt 8).
- Keine Tropfen „mitten im Bild“: Der Start bleibt dort, wo die Startregion liegt; die Verknüpfung verschiebt
  nichts dorthin. Liegt die Region im Bild, sieht man sie dort wie bisher.
- [Beleg] Fallzeit wächst mit der Wurzel der Strecke (`a = 96 · Skalierung`): 1000 px ≈ 3,2 s. Das ist
  Prototypfrage (Abschnitt 11), weil damit mehr Tropfen gleichzeitig fliegen (Budget 8 je Quelle).

### 5.3 Perspektive

- [Beleg] Fallende Modi haben keine Perspektive; die Größe je Ereignis ist aber bereits ein erster Kanal
  (`sized(event:)`, in beiden Modi). Pfützenreaktionen (Delle, Welle, Spritzer) skalieren aus
  `diameter`/`radius` des Tropfens (`strength(diameter:speed:)` ∝ Durchmesser^1,5 · √Geschwindigkeit;
  Spritzerradius aus `wave.radius`).
- [Vorschlag] Automatik: Tiefe `t` aus der Szenenhöhe des Zielpunkts relativ zur senkrechten Ausdehnung des
  Materials (0 = hinten/oben, 1 = vorne/unten; unabhängig von der Drehung der Pfütze, weil Perspektive im
  Bildraum liegt). Größenfaktor linear zwischen `hinten` und `vorne`. Stärke aus `wavePerspective`: 100 % =
  Draufsicht = kein Gefälle; kleiner = flacher Blickwinkel = stärkeres Gefälle.
  **[Annahme]** Ein Verhältnis hinten:vorne von etwa 0,55 + 0,45 · `wavePerspective` wirkt plausibel; die
  Zahlen sind ungeprüft und gehören in die Kalibrierung des Prototyps.
- Wirkung ohne weiteren Aufwand: größere Tropfen vorne → stärkere, größere Delle/Welle/Spritzer (über
  `diameter`). Das ist der gewünschte Effekt ohne eigene Einstellung.
- Fallgeschwindigkeit: **nicht** in der ersten Stufe. Eine skalierte Beschleunigung verschiebt Kontaktzeiten
  und müsste in Quelle, Treffer und Übernahme übereinstimmen (Pop-Gefahr bei der Übergabe). Physikalisch
  fällt ein Tropfen aus fester Deckenhöhe unabhängig von der Bildtiefe gleich schnell; zu prüfen ist, ob ein
  *weiter* (vorne landender, längerer) Fall durch die höhere Aufprallgeschwindigkeit sichtbar stärkere Wellen
  erzeugt (Abschnitt 11).
- Regler: Ein einzelner optionaler Regler („Tiefenwirkung“, 0…200 %, Standard 100 %) genügt, falls die Automatik
  nicht trägt. Empfehlung: im Prototyp *ohne* neuen Regler starten, damit die Bedienung nicht wächst; ein
  Regler wird erst auf Grundlage des Bildeindrucks entschieden.
- Hängender Faden: Wie bei Größenvariation bestimmt `sized(event:)` die Tropfengröße; ob Faden und
  Verankerung proportional mitskalieren, ist offen (liegt bei Startregion außerhalb des Bildes nicht im
  Bild). Erste Stufe: nur die Tropfengröße je Ereignis.

### 5.4 Abflussöffnungen

- [Beleg] Das Abstandsfeld ist das abgeflossene Feld; Öffnungen sind dort „außen“. Die Auswahl gültiger Punkte
  (`signedDistance < 0`) schließt Öffnungen daher *automatisch* aus; Wellen und Spritzer entstehen nur an
  gültigen Punkten, die Abflussfunktionen bleiben unberührt.
- [Vorschlag] Offene Bereiche bei der Zielwahl **grundsätzlich ausschließen**. Natürliches Hindurchfallen
  (Tropfen fällt in die Öffnung und verschwindet) wäre ein neues Verhalten mit eigenem Ende (Kanal, Ausblendung,
  Bedeutung des „Abflusses“ als Boden) und brächte Komplexität ohne Anforderungsbezug; es bleibt eine spätere
  Idee. Heute fällt ein Tropfen über einer Öffnung nur durch, wenn dahinter wieder Material liegt (nächste
  *erste* Strecke); mit der Zielwahl über alle Strecken bleibt das unproblematisch, weil das Ziel immer Material ist.
- Randabstand schützt auch die Abflusssenke (dünnes, abgesenktes Material am Öffnungsrand), in der ein Tropfen
  sonst „im Loch“ wirken würde.

## 6. Verknüpfung und Bedienbarkeit

[Vorschlag] Auswahlfeld „Zielpfütze“ im Inspektor der Quelle (Standard „Keine“, Liste der Pfützen-Ebenen;
Muster: Zielwahl der Tiefensteuerung). Weitere Einstellungen sind:

- Sinnvoll weiter: Tropfengröße und Variation, Geschwindigkeit/Intervall, Farbe, Richtung, Startregion
  (Größe/Lage), Formationen, Lichtbrechung.
- Automatisch bzw. entfallen bei aktiver Verknüpfung: **Fallstrecke** (abgeleitet), und bei Hängendem Faden die
  Länge nur soweit sie die Fallstrecke betrifft (offen, Prototyp). Die Eingabe wird nicht gelöscht, sondern
  nur ausgeblendet bzw. als „automatisch“ angezeigt, damit „Keine“ zurück zum alten Verhalten führt.
- Wie es zusammenpasst:

| Fall | Verhalten |
|---|---|
| Keine Verknüpfung | bisheriges Verhalten, unverändert (eigener Zweig, Byte-Vergleich im Test) |
| Mehrere Quellen → eine Pfütze | jede Quelle hat ihren eigenen Ereignisstrom und Ziele; Überlappungen sind selten, nicht ausgeschlossen |
| Mehrere Pfützen in der Szene | eine Quelle hat genau ein Ziel; andere Pfützen nehmen ihre Tropfen dann nicht (ausdrücklich gewählt) |
| Pfütze verschoben/skaliert/gedreht | Tabelle der Quelle-Pfütze-Paare wird bei der nächsten Szenenvorbereitung neu gebildet |
| Maske/Abflussmaske bearbeitet | Pfützenvorbereitung läuft wie heute; Ziele folgen dem neuen Feld |
| Ziel gelöscht | Verweis hängt, Quelle verhält sich wie ohne Ziel, Einstellungen bleiben (wie bei `depthID`) |
| Ziel dupliziert | Kopie bekommt neue Kennung; Quellen bleiben beim Original (wie bei `depthID`) |
| Quelle dupliziert | Kopie behält das Ziel (zwei Quellen, gleiches Ziel); gleiche Seeds sind eine bestehende Eigenschaft, Zielwahl mischt die Ebene ein |
| Undo/Redo | Modelländerung am Ebenenwert, wie jede andere; wiederhergestellte Ebene bringt Kennung und Verweis mit |
| Speichern/Laden/Export/Import | zwei optionale Schlüssel (Abschnitt 10) |
| Backup/Wiederherstellung | Verweise sind Manifestdaten; keine neuen Dateien oder Assets (Backup-Hashes unverändert in der Art) |
| Zeichenreihenfolge | die Quelle muss *über* der Pfütze liegen (bestehende Regel); sonst wirkt die Verknüpfung nicht, der Inspektor sollte das erklären (UI-Frage für T3) |

Oberflächenfluss mit Tropfenende [Beleg]: Hat nur einen Austrittspunkt am Pfadende, Tiefensteuerung läuft über
Ziel-Bildebene und Seiten. Eine Zielpfütze würde dort nur die Tiefe des Einsinkpunkts liefern; seitliche
Verteilung gibt es nicht (ein Austritt). Empfehlung: erst nach den fallenden Modi, nur bei Bedarf.

## 7. Architektur und Ressourcen

[Vorschlag] **Zustandslos und deterministisch bleibt möglich.** Alle Eingaben der Zielwahl sind Funktionen von
Ereignisindex, Seeds (Pfützenseed, Quelle, Formation), Szenengeometrie und dem vorbereiteten Feld:

- Pause, Fortsetzen, Vorschauwechsel: wie heute, weil alles aus der Szenenzeit folgt; nichts muss gerettet werden.
- Reproduzierbarkeit: derselbe Seed und dieselbe Geometrie liefern dieselben Ziele (nach Kopieren und
  Wiederöffnen). Geometrieänderung ändert die Ziele erwartungsgemäß.

**Einmalig vorbereiten, nicht je Frame:**

- Geometrie-only und transformationsunabhängig, im vorbereiteten Feld ablegbar (wie `areas`): Materialumriss,
  Gebietsdaten. Bereits vorhanden.
- Je Quelle-Pfütze-Paar in `WSSSlimePuddleInteraction.init` (läuft bei jeder Ressourcenvorbereitung):
  Querprofil der Materiallänge (64…128 Klassen) entlang der Fallrichtung, Streifen der Startregion, Tiefenbereich
  (`t` hinten/vorne), abgeleitete Fallstrecke. **[Annahme]** Aufwand rund 10⁴ Abstandsabfragen je Paar, ein
  Bruchteil einer Millisekunde; nicht gemessen.
- Je Frame/Tropfen: eine Tabellenabfrage (Binärsuche) und ein Marsch über die Linie im Feld, wie heute der Marsch
  in `hit()` (die Erweiterung liefert *alle* Strecken statt der ersten, damit höchstens ein bis zwei Märsche
  mehr). Keine vollständige Maskenanalyse je Frame oder Tropfen.

**Ressourcen:**

- CPU: Kandidatenliste je Quelle schrumpft von „alle Pfützen im Kasten“ auf eine; der Marsch bleibt je Tropfen
  und Frame (≤ ~19 Tropfen je Quelle im 2,5-s-Fenster, [Beleg] SLIME.md). Mehraufwand überschaubar, nicht gemessen.
- GPU: unverändert. Welle, Spritzer, Übernahme und Pfützenschattierung bleiben dieselben Puffer; Tropfengröße
  ändert nur Radien (`State.radii`, `Taken.radii`).
- Speicher: wenige hundert Byte je Paar.
- Bestehende Szenen ohne Zielverknüpfung: nicht betroffen (eigener Zweig).

**Fallstrecke und Budget** [Beleg → Annahme]: `distance` geht in `fallDuration` und damit in die
Kapazitätsprüfung (`fallingCapacity`, höchstens 8 fliegende Tropfen je Quelle, 64 je Szene) und in die
Mindestintervall-Berechnung ein; `WSSSlimePrototype` kappt bei 8 gleichzeitig fliegenden Tropfen (Zeile
`drops.count == maxFallingPerSource`). Eine abgeleitete Strecke *größer* als die gespeicherte kann diese
Grenze im Betrieb verletzen, ohne dass die Szene beim Speichern abgelehnt wird. [Vorschlag] Die wirksame
Strecke wird so gewählt, dass die Kapazität mit dem *gespeicherten* Intervall eingehalten bleibt
(`min(benötigt, budgetgrenze)`); reicht das Intervall nicht bis zum entferntesten Ziel, werden dessen Tropfen
nicht angesteuert und der Inspektor warnt. Alternativen für T3: wirksame Strecke bei der Verknüpfung in den
gespeicherten Wert schreiben (sichtbar, aber nach Verschieben der Pfütze veraltet) oder die Szenenvalidierung
um die Pfützenlage erweitern (Ablehnen beim Verschieben, unerwünscht).

## 8. Lösungsvarianten

**V0 – Nur bestehende Mittel.** Startregion nach unten verlängern und Fallstrecke erhöhen. Löst die gewünschte
Tiefenverteilung nicht (Einsinkpunkt bleibt Streckenmitte), erzeugt sichtbare Startpunkte im Bild. Verworfen.

**V1 – Zielwahl entlang der eigenen Fallinie.** Quelle und Startposition bleiben unverändert. `hit()` bestimmt
den Einsinkpunkt als gleichverteilten Wert über die *gesamte* Materiallänge der eigenen Linie (statt Streckenmitte
± 15 %), Kandidat nur die Zielpfütze, Fallstrecke abgeleitet, Größe aus der Tiefe. Änderungen konzentriert auf
`hit()`, `WSSSlimePuddleStretch` (alle Strecken) und die wirksame Fallstrecke. Die Zeichenpfade der Quellen
brauchen nur den abgeleiteten Fallweg und die Größe je Ereignis.
Schwächen: (a) seitlich gilt die Gleichverteilung der Startregion, nicht der Pfützenfläche; schmale Fortsätze
erhalten pro Fläche mehr Tropfen; (b) Startposition außerhalb der Pfütze → Tropfen fällt als Fehlschlag durch und
blendet aus; Nutzer muss die Region zur Pfütze passend wählen; (c) Punktquelle: nur Tiefenverteilung.

**V2 – Zielpunkt zuerst (Empfehlung).** Wie V1, aber der Zielpunkt wird zuerst aus der Verteilung über die
Pfützenfläche im Streifen der Startregion gewählt (Querprofil + Tiefe), und die seitliche Startposition des
Ereignisses wird daraus *abgeleitet* (so, dass die Fallinie den Zielpunkt trifft). Jeder Tropfen trifft, die
Startregion darf beliebig breit sein.
Aufwand: Die Quelle zeichnet ihre Starts selbst (`spawnOffset`: `WSSSlimeDropEvents` ×2, `WSSSlimePrototype` ×1;
Hängender Faden: Anker ist schon vor der Freigabe sichtbar). Die Ableitung muss an *allen* Stellen gleich sein,
sonst entsteht ein Sprung bei der Übergabe. Gleiches gilt für die Größe je Ereignis (`sized(event:)`, 5 Stellen).
Gut: Die Stellen sind zentral gebündelt; ein einziger „Zielplan“, den Quelle und Treffer gemeinsam befragen,
vermeidet doppelte Berechnung. **[Annahme]** Der Zielplan lässt sich als reiner, nicht gespeicherter Wert in die
wirksame Konfiguration einhängen; Gleichheit und Kodierung der Konfiguration müssen dabei ungestört bleiben.
Fallrichtung ≠ Rechteckachse: allgemeiner Fall rechnerisch lösbar, aber Randfall; typisch fluchten beide.

**V3 – Zielpunkt mit schräger Fallbahn.** Starts bleiben, jeder Tropfen fällt schräg zum Zielpunkt. Je Ereignis
eigene Zeichenrichtung nötig, sichtbar seitliche Bewegung, Konflikt mit Hängendem Faden. Verworfen.

**V4 – Vorberechnete Zielpunktliste.** Je Pfütze 128…256 Zielpunkte einmal ausgewählt (z. B. Poisson-Scheibe im
Feld), Ereignis wählt per Hash. Beste Gleichmäßigkeit, aber Liste pro Quelle-Pfütze, ändert sich ganz bei jeder
Maskenänderung; Nutzen gegenüber niedrig-diskrepanter Folge in V2 gering. Verworfen, als Alternative für die
Gleichmäßigkeitsfrage im Prototyp vermerkt.

**V5 – Simulation (Gitter, Partikel).** Neue Zustände, Reproduzierbarkeit, Pausen- und Vorschauprobleme, GPU.
Verworfen (gegen Auftrag).

| | V0 | V1 | V2 | V3 | V4 | V5 |
|---|---|---|---|---|---|---|
| Glaubwürdigkeit | gering | mittel (Tiefe gut, seitlich Region) | hoch | niedrig | hoch | hoch |
| Bedienung | schlecht | gut, Region muss passen | sehr gut | gut | sehr gut | gut |
| Komplexität | keine | klein | mittel | hoch | mittel | sehr hoch |
| Wiederverwendung | – | hoch | hoch | gering | mittel | gering |
| Ressourcen | – | minimal | minimal | minimal | klein | hoch |
| Kompatibilität | – | additiv | additiv | additiv | additiv | additiv |
| Hauptrisiko | Anforderung verfehlt | Fehlschläge außerhalb | Sprünge an Übergabe | Optik | Pflege | Aufwand |

## 9. Empfehlung für T2

**Prototyp von V2 in zwei Stufen**, beides isoliert und ohne Formatänderung:

- **Stufe 1:** Zielwahl entlang der eigenen Linie (V1): `hit()` mit gleichverteilter Tiefe über die Gesamtlänge
  des Materials, Randabstand, abgeleitete Fallstrecke (mit Budgetgrenze), Größe aus der Tiefe, nur Direkter
  Tropfen. Ziel: Beantwortet früh, ob der Eindruck „von hinten bis vorne“ stimmt und ob die Tropfen in der Luft
  lesbar bleiben.
- **Stufe 2:** seitliche Ableitung (V2) mit gemeinsamem Zielplan; Hängender Faden erst danach.

Prototyp-Form [Vorschlag]: Debug-Vorschau wie bei G2 (nicht im Produktpfad); Testwallpaper aus
`Test-Wallpaper/WSS-Slime-Puddle-Hits-v1`; schaltbar: Streckenmitte (bisher) ↔ Zielverteilung, Perspektive
an/aus, Geschwindigkeit angeglichen an/aus; Histogramm der Auftreffpunkte als Test, nicht nur Bild.
Verbindliche Regel für T2: Der Zweig ohne Ziel bleibt bitgleich zum jetzigen Verhalten.

## 10. Szenenformat und Ebenenverweise

Nur Vorschlag, noch keine Änderung:

- Pfützen-Ebene: optionaler Schlüssel `puddleID` (UUID), szenenweit eindeutig wie `depthID`; wird bei der ersten
  Verknüpfung erzeugt, bei Duplikat neu vergeben.
- Quelle (`slime`-Ebene): optionaler Schlüssel `puddleTarget` (UUID). Hängender Verweis ist erlaubt (Ziel gelöscht),
  Validierung lehnt ihn nicht ab.
- Beides additiv in WSS v1, nur bei gesetzter Verknüpfung geschrieben; bestehende Dateien unverändert. Ältere Leser
  (0.9.1 und früher) lehnen Dateien mit dem Schlüssel wegen strenger Felder ab, wie bei `drain`/`drainMask`.
  Das Kennzeichen „WSS slime v1“ bleibt.
- Kein weiterer persistierter Wert nötig, solange die Perspektive aus `wavePerspective` folgt; ein späterer
  Regler wäre ein weiterer optionaler Schlüssel.
- Zu klären in T3: Quelle in der Auswahlliste erkennt Pfützen über die Kennung (Sitzungs-IDs im Editor sind
  nicht persistent), wie die Zielwahl der Tiefensteuerung.

## 11. Risiken und Fragen für den visuellen Prototyp

Risiken:

- **Pop bei der Übergabe:** Jede Abweichung zwischen Quelle und Treffer (Startposition, Größe, Fallweg) zeigt
  sich als Sprung. Gegenmaßnahme: ein gemeinsamer Zielplan und Tests auf Pixel-/Positionsgleichheit der beiden
  Zeichenwege.
- **Fliegende Tropfen über Budget:** längere Fallstrecken = mehr gleichzeitig fliegende Tropfen; Grenze 8 je
  Quelle (Abschnitt 7).
- **Ebenen zwischen Pfütze und Quelle** verdecken den Tropfen ab der Übergabe (bestehende, akzeptierte Grenze,
  SLIME.md); bei später Übergabe (Ziel weit vorne) kann das auffälliger werden. Zu prüfen.
- **Randfall Fallrichtung ≠ Region** in V2.
- **Maximal 255 Gebiete** und Inseln: Inseln müssen anteilig bedient werden (Länge/Fläche), kleine Inseln
  dürfen nicht leer ausgehen.
- Der Fehlerzustand „Szenenzeit 0 kann bei einer Startregion nichts zeigen“ (Known Limitations) bleibt.

Fragen für T2:

1. Liest sich ein Tropfen, der vor dem Ziel über dem hinteren Pfützenteil schwebt, als „in der Luft“? Genügt
   dann ein dünner Schatten (nicht vorgesehen) oder ist die Größe/der Abstand ausreichend?
2. Wirkt die Verteilung gleichmäßig, ohne Cluster und ohne Randkonzentration (Histogramm + Film)?
3. Passen die abgeleiteten Größenverhältnisse hinten/vorne (0,55 + 0,45 · `wavePerspective`), oder braucht es
   einen Regler?
4. Wirken vorne landende Tropfen wegen der höheren Aufprallgeschwindigkeit zu stark (normieren?) und hinten
   landende zu schwach (Untergrenze 0,35 greift)?
5. Wie viele Tropfen fliegen bei realistischen Intervallen gleichzeitig (Budget)?
6. Reicht V1 als Produkt (Region passend wählen), oder ist die seitliche Ableitung V2 nötig?
7. Verhält sich der Hängende Faden bei Zielplan (Anker vor Freigabe sichtbar) ohne Sprünge?
8. Wirken bewegte Abflüsse (Wellen/Struktur) neben der Auftreffstelle störend?

## 12. Antworten auf die neun Fragen des Auftrags

1. **Realisierbar?** Ja. Die Zielwahl lässt sich aus dem vorhandenen Abstandsfeld ableiten; keine Zusatzmaske,
   keine Pfade, keine manuellen Punkte.
2. **Wiederverwendbar:** Ereignisquelle und Seeds, Abstandsfeld mit Öffnungen und Gebieten, Marsch/Stretch-Logik,
   Wellen, Spritzer, Übernahme, `sized(event:)`, Muster der Ziel-UUID (`depthID`), Inspektor-Auswahlliste.
3. **Vorzeitige Aufnahme vermeiden:** Einsinkpunkt nicht mehr Streckenmitte, sondern gleichverteilt über die
   Gesamtlänge, mit abgeleiteter Fallstrecke. Die Übergabe bleibt.
4. **Natürliche Verteilung:** Zweistufig (Querprofil nach Fläche, dann Tiefe), niedrig-diskrepante Folge,
   Randabstand, Abflussöffnungen ausgeschlossen.
5. **Automatische Perspektive:** Sinnvoll, günstig (Größe je Ereignis, Reaktionen folgen von selbst); Stärke aus
   `wavePerspective` als Annahme, kein Regler in der ersten Stufe, Geschwindigkeit zunächst unverändert.
6. **Zusätzliche Ressourcen:** keine GPU-Ressourcen, kein Renderpass; wenige hundert Byte CPU je Paar, einmal je
   Szenenvorbereitung (nicht gemessen).
7. **Format:** `puddleID` an der Pfütze und `puddleTarget` an der Quelle, additiv in v1, nur bei Verknüpfung.
8. **Empfehlung:** V2 in zwei Stufen (Abschnitt 9).
9. **Prototypfragen:** Abschnitt 11.

Offen bleiben ausdrücklich: Kalibrierung der Perspektive, Budgetgrenze bei langen Fallstrecken, Verhalten der
Übergabe bei später Übernahme, Randfall Fallrichtung ≠ Region, Zeichenreihenfolge-Hinweis im Inspektor.
