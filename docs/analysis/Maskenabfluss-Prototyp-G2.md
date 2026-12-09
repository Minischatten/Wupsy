# Maskenbasierter Schleimabfluss – isolierter Prototyp (0.10.0, Auftrag G2)

Stand: 2026-12-08 (G2) und 2026-12-09 (Abschnitt 10, G2a), Ausgangscommit `9c2c510`. Grundlage ist die [Machbarkeitsanalyse G1](Maskenabfluss-Analyse-G1.md)
(Ansatz B+). Der Prototyp ist ein eigenständiges Vorschauprogramm außerhalb des Produktpfads; er ändert weder den
Renderer noch das Maskenmodell, das WSS-Format oder den Editor und enthält nur synthetische Daten. Nichts ist
committet. Die [Prüfanleitung](Maskenabfluss-Pruefanleitung-G2.md) beschreibt Start und Bedienung.

Kennzeichnung wie in G1: **[N]** nachgewiesen (Code, Prüfung oder Messung dieses Auftrags), **[S]** Schlussfolgerung,
**[A]** offene Annahme. Die **visuelle Bewertung steht aus**: Sie braucht bewegte Bilder und gehört dem
Projektverantwortlichen. Aussagen zum Aussehen unten sind Beobachtungen an Standbildern und keine Abnahme.

## 1. Ergebnis in Kürze

1. **Stufe 1 (Loch, Senke, kein Randwulst) ist am Prototyp bestätigt.** Die gebackenen Normalen sind mit und ohne Abfluss
   bitgleich (per Konstruktion; die Feldprüfung sichert das gegen Rückfälle) und die Öffnung entfernt nur Material. Die Vorbereitung kostet mit dem geodätischen Feld
   +30 bis +35 ms bei 800 × 500 und +98 ms bei der größten Textur (1024 × 1024). [N]
2. **Das geodätische Abstandsfeld ist für die Form der Wege tragfähig.** Abstände stimmen mit der Analytik auf 0,5 px,
   Richtungen auf 1,5°, Engstellen werden umlaufen, getrennte Flächen bleiben ruhig, Öffnungen ohne Kontakt haben keine
   Wirkung, Ergebnisse sind reproduzierbar (48 von 48 Prüfungen). Preis: Knicke an den Mittelachsen zwischen Öffnungen. [N]
3. **Das Poisson-Potenzial ist die glattere, aber unpraktischere Wahl.** Keine Knicke, die Strömung folgt dem Zufluss.
   Dafür verlangt es eine eigens gebaute Phase (der naheliegende Quotient `u / |∇u|` sättigt hinter Engstellen und
   zeigte dort keine Wellen) und kostet bis zu +659 ms bei 1024 × 1024. Das Abnahmekriterium von etwa 300 ms Gesamtzeit
   verfehlt es deutlich. [N]
4. **Die Zusatztextur öffnet eine zusätzliche Grafikregion** (28 auf 29, Prototyp, 3,5 bis 4,9 MiB). Das widerlegt die
   Hoffnung aus G1, sie könne in einer bestehenden 8-MiB-Region Platz finden. [N]
5. **Die Laufzeitkosten der Bewegung sind klein, die Variante D ist teuer.** B +0,04 bis +0,09 ms GPU je Frame, C etwa
   +0,1 ms, D etwa +0,4 ms gegenüber der animierten Referenz ohne Abfluss; CPU unverändert. Größere Posten
   (Lichtbrechungskopie, Szenenanimation) sind im Prototyp nicht abgebildet, siehe Abschnitt 7. [N]
6. **Offen und nicht von mir zu entscheiden:** ob die Bewegung als „fließender Schleim“ gelesen wird (G1-Frage 1) und
   welche Variante dafür taugt. Vorläufige Empfehlung in Abschnitt 9.

## 2. Aufbau

Quellen: `scripts/drain-preview/` (Swift und Metal, ARM64), Bau mit `bash scripts/build-drain-preview.sh` nach
`dist/G2/DrainPreview.app` (Ad-hoc-Signatur, kein DMG). Der Bau berührt weder `Package.swift` noch das Produktziel, so
wie `scripts/build-manual-preview.sh` für die Handbuchvorschau.

| Datei | Inhalt |
|---|---|
| `Geometry.swift` | Formsprache (Vorzeichenabstände), Rasterung zu 8-Bit-Masken wie im Produkt, 14 Testszenen (12 nach G1, Bodenszene als Nr. 13, rechteckige Öffnung als Nr. 14) |
| `Field.swift` | Vorbereitung auf der CPU: Kopie der Pfützenfläche aus `WSSSlimePuddleField` (9c2c510), neu: Öffnung, geodätisches Feld, Poisson-Potenzial, gebackene Texturen |
| `Shader.swift` | ein Fragmentshader für Hintergrund, Pfütze und obere Gitterebene; Materialfunktion als Kopie aus `WSSSlimePrototypeRenderer` |
| `Renderer.swift`, `App.swift` | Metal-Zustand, Texturen, Oberfläche (SwiftUI), Zeit- und Standbildausgabe |
| `Checks.swift`, `Tools.swift`, `measure.sh` | Feldprüfungen, Messbetriebsarten, GPU-Kurzläufe |

Kopien statt Verweise, damit der Produktcode unberührt bleibt: ändert sich `WSSSlimePuddleField`, weicht die Kopie ab. [N]

**Texturen (Prototyp).** Haupttextur `rgba16Snorm` wie im Produkt (Normale x, y, Abstand/64, Dicke; 8 Byte/Texel).
Flusstextur `rgba16Float` (Phase, Geschwindigkeit x und y, Vorzeichenabstand zur Öffnung; 8 Byte/Texel). Die Flusstextur
fehlt bei Pfützen ohne Abfluss (ein Texel als Platzhalter). Für ein Produkt würden zwei bis vier Byte/Texel genügen
(zum Beispiel nur die Phase, die Richtung aus ihrem Gradienten, die Öffnung als Loch im Hauptabstand); das ist nicht
erprobt. [S]

## 3. Varianten

Alle teilen die Senke zur Öffnung; sie wird zur Laufzeit aus der Phase zugerechnet, damit der Regler wirkt
(Fußnote der Prüfanleitung). Im Produkt wäre Stufe 1 fest gebacken. [S]

| Variante | Inhalt |
|---|---|
| **A** statische Absenkung | Loch (Material ∧ ¬Öffnung), Normale zur Öffnung geneigt, Dicke nimmt zur Öffnung ab; kein Randwulst, keine Zeit |
| **B** konvergierende Wellen | A plus Höhenwelle `sin(2π (D + s) / 44 px)` entlang der Phase `D`, Wanderstrecke `s`; Amplitude klingt zur Kontur und zur Öffnung aus |
| **C** Wellen + Oberflächenstruktur | B plus zwei überblendete Phasen eines Rauschbumps, in Fließrichtung verschoben (Zyklus 90 px) |
| **D** Flow-Map | nur bewegte Struktur wie C, aber in Fließrichtung gestreckt (fünf Abtastungen), Verschiebung folgt der Geschwindigkeit des Feldes |

## 4. Felder

**Geodätisch.** Fast Sweeping der Eikonalgleichung innerhalb des Materials, Keime aus dem exakten Abstand der Öffnung,
leichte Glättung nur innerhalb der erreichbaren Fläche (normierte Faltung, Regler 0 bis 12 Texel, Standard 2),
Richtung `−∇D`. Flächen ohne erreichbare Öffnung bekommen keine Strömung. [N]

**Poisson.** `−∇²u = 1` auf dem Material, `u = 0` in der Öffnung, Neumann an der Kontur, Rot-Schwarz-Relaxation von grob
nach fein. Gelöst wird auf höchstens etwa 256 Zellen je Seite (bei 1024 Texeln 4 Texel je Zelle) und auf das volle Gitter
interpoliert; engere Hälse als etwa vier Texel werden dabei auf Zellbreite geweitet. Phase: Bogenlänge entlang der
Stromlinien (Besuch von niedrigem zu hohem Potenzial, gewichteter Mittelwert der Nachbarn mit niedrigerem Potenzial),
Geschwindigkeit aus dem Gradienten relativ zum 95-%-Wert. [N]

**Öffnung.** Maskenabtastung ohne Verlust (Maximum über den Fußabdruck eines Texels, nie schwächer als bilinear),
zusammenhängende Öffnungen einzeln bewertet, wirksam nur bei Kontakt zum Schleim (bis 2 Texel Abstand), Öffnungen unter
1,5 px Radius auf den Mindestradius angehoben (mindestens 0,75 Texel). [N]

## 5. Feldprüfungen

`DrainPreview --check`, synthetische Masken, 48 von 48 bestanden (geodätisch und Poisson, je nach Prüfung):

| Prüfung | Ergebnis |
|---|---|
| Runde Öffnung: Phase gegen `\|p−c\|−r` | geodätisch max. 0,48 px (Mittel 0,21), Poisson max. 1,84 px (Mittel 0,99) |
| Richtungen zur Öffnung | schlechtester Kosinus 0,9997 (1,5°) geodätisch, 0,9952 (5,6°) Poisson |
| Schlitz: parallele Bänder, Abstand zur Kante | Kosinus 1,0000, Fehler 0,00 px (geodätisch); Poisson 0,9977 |
| Zwei getrennte Flächen | Fläche ohne Öffnung: 0 von 58 900 Texeln mit Strömung |
| Öffnung ohne Kontakt | wirkungslos, Texturen bitgleich zu „ohne Abfluss“; gemischt: 1 wirksam, 1 ignoriert |
| U-Form (Wand zwischen den Armen) | geodätischer Abstand 791 px gegen 300 px Luftlinie; Strömung läuft nach unten, nicht durch die Wand |
| Zwei nahe Öffnungen | Abstand = Minimum der Einzelabstände, Abweichung max. 1,54 px |
| Endliche Werte, keine Nebenminima | Szenen 3, 8, 10, 11: keine nichtendlichen Werte, keine lokalen Minima |
| Abstieg von 480 Stichproben je Feld | alle erreichen die Öffnung (Poisson: 1 streifte die Wand eines engen Halses) |
| Reproduzierbarkeit | zwei Läufe bitgleich |
| Referenz ohne Abfluss | Texturen bitgleich zu einer Pfütze ohne Abflussmaske |
| Kein Randwulst, nur Materialentzug | Normalen mit und ohne Abfluss bitgleich; Abstand nie kleiner |
| Öffnung am Rand | Kerbe, Rest fließt, kein Material in der Öffnung |
| Sehr kleine Öffnungen (Radius 4, 2, 1 px) | alle drei wirksam, die kleinste angehoben |
| Keine Strömungsdaten außerhalb des Materialbandes | 0 Texel mehr als 8 Texel außerhalb |
| Poisson konvergiert | Residuum 0,0088 bis 0,0098 in den Szenen 1, 3, 11, 13 und 0,078 in Szene 8 (enger Hals), bei Rechter Seite 1 |

Die Prüfungen deckten drei Fehler im Prototyp auf, alle behoben: nicht erreichbare Flächen bekamen zunächst die
Obergrenze als Phase; die Poisson-Phase `u / |∇u|` sättigte hinter Engstellen (ersetzt durch die Bogenlänge); der
Poisson-Löser war bei vollem Gitter nicht konvergiert (ersetzt durch die gröbere Lösung mit Interpolation). Die
Poisson-Bogenlänge hatte zuerst einen systematischen Überschuss (24 px Mittel an der runden Öffnung), korrigiert durch
den Schritt entlang der Stromlinie. [N]

**Nicht geprüft:** Aussehen bewegter Bilder, Verhalten im Editor, Zusammenspiel mit Tropfen auf der Öffnung (G1-Frage 6),
Importverhalten (G1-Frage 7).

## 6. Messungen

Gerät: Apple-Silicon-Mac mit macOS 27, Prototyp mit `-O` gebaut, Messregeln aus PROJECT.md (kurze Läufe, insgesamt unter
15 Minuten, `caffeinate` zeitbegrenzt). Vorbereitungszeiten sind Mediane aus vier Läufen nach einem Vorlauf.

### Vorbereitungszeit

„Ohne“ ist die reine Pfütze (wie das Produkt, im Prototyp gerechnet), „mit“ die Pfütze mit Abfluss. Klammer: Zusatz.

| Szene | Gitter | ohne ms | geodätisch ms | Poisson ms |
|---|---|---:|---:|---:|
| 1 Rund | 820 × 520 | 51 | 81 (+31) | 117 (+67) |
| 2 Schlitz | 820 × 520 | 50 | 80 (+30) | 106 (+56) |
| 3 Gitter, fünf Schlitze | 820 × 520 | 51 | 82 (+31) | 110 (+58) |
| 4 Zwei nahe | 820 × 520 | 53 | 83 (+30) | 108 (+56) |
| 5 Am Rand | 820 × 520 | 50 | 81 (+31) | 249 (+199) |
| 6 Ohne Kontakt (und eine mit) | 820 × 520 | 47 | 78 (+31) | 121 (+74) |
| 7 Zwei Flächen | 820 × 520 | 52 | 83 (+31) | 99 (+47) |
| 8 Engstelle | 820 × 520 | 45 | 76 (+30) | 258 (+212) |
| 9 Sehr kleine | 820 × 520 | 50 | 83 (+33) | 126 (+75) |
| 10 Sehr große | 820 × 520 | 57 | 91 (+35) | 112 (+55) |
| 11 Unregelmäßig | 820 × 520 | 51 | 83 (+32) | 116 (+66) |
| 12 Große Pfütze (3000 px) | 1024 × 618 | 107 | 173 (+66) | 485 (+378) |
| 13 Boden, zwei Gitter | 1024 × 592 | 79 | 140 (+61) | 175 (+96) |
| Größte Textur (1004 px) | 1024 × 1024 | 196 | 294 (+98) | 856 (+659) |

Geodätisch wächst mit der Texelzahl (rund +0,09 µs je Texel) und bleibt bei 1024 × 1024 bei 294 ms gesamt, knapp
unter dem Abnahmekriterium von etwa 300 ms. Die Pfützenfläche allein braucht im Prototyp 196 ms an dieser Größe; der
Produktwert (rund 152 ms für die größte Maske, aus früheren Messungen) ist damit nicht vergleichbar. Der Zusatz ist die
belastbare Größe. Poisson schwankt stark mit der Form (Engstellen und Randöffnungen brauchen viele Iterationen). [N]

### Temporärer Speicher

Höchstwert des residenten Speichers in einem frischen Prozess, je Fall ein Lauf: größte Textur geodätisch 63,2 MB ohne
und 80,1 MB mit Abfluss (+17 MB), Poisson 64,2 und 87,9 MB (+24 MB); 3000-px-Pfütze geodätisch 47,5 und 54,8 MB (+7 MB),
Poisson 46,5 und 59,7 MB (+13 MB). Alle Felder sind nach der Vorbereitung freigegeben (im Produkt; der Prototyp behält
sie für die Prüfungen). Grobe Obergrenze aller Float-Felder zusammen: 55 MB (geodätisch) und 71 MB (Poisson) bei
1024 × 1024. [N]

### Texturgrößen (Prototyp)

| Szene | Gitter | Haupttextur | Flusstextur |
|---|---|---:|---:|
| 1 (800 × 500) | 820 × 520 | 3,5 MiB | 3,5 MiB |
| 12 (3000 px) | 1024 × 618 | 5,0 MiB | 5,0 MiB |
| 13 (Boden) | 1024 × 592 | 4,8 MiB | 4,8 MiB |
| größte Textur | 1024 × 1024 | 8 MiB | 8 MiB |

### Kleinste darstellbare Öffnung je Pfützengröße

Rundes Loch im Zentrum einer großen runden Pfütze (Pfützenbreite 400, 1000, 4000 px; Maske 1 oder 0,51 Pixel je
Szenenpixel, Texel 1,0 / 1,0 / 3,9 px):

| Pfütze | Loch verschwindet unter | kleinste wirksame Öffnung | Darstellung darunter |
|---|---|---|---|
| 400 px | Radius 0,5 px (Maske trägt es nicht) | Radius 0,75 px, auf 1,6 px angehoben | ab Radius 2 px maßstabsgetreu (Faktor 1,0 bis 1,2) |
| 1000 px | Radius 0,5 px | Radius 0,75 px, auf 1,1 px angehoben | ab Radius 2 px maßstabsgetreu |
| 4000 px | Radius 0,75 px | Radius 1 px, dargestellt als 3,1 px | zwischen 1 und 4 px 1,4- bis 3,1-fach zu groß; ab 8 px Faktor 1,2 |

Die Grenze ist das Texel (bei 4000 px knapp 4 px) und die Maske (bei 4000 px 2 px je Maskenpixel); der Mindestradius
hilft dort nicht. Gitterschlitze unter etwa 8 px Breite verschwimmen in sehr großen Pfützen. [N]

### GPU-Kurzlauf

Je 22 s mit 30 Bildern/s in einem sichtbaren Fenster, Footprint und `vmmap` nach 12 s. Referenz: dieselbe Pfütze mit
gleicher Darstellung und gleicher Bildrate, ohne Abfluss und ohne Flusstextur. Mittel GPU-Zeit je Frame (Referenz →
Variante):

| Szene | Referenz | B | C | D |
|---|---:|---:|---:|---:|
| 1 (800 × 500) | 0,089 ms | 0,130 ms | 0,187 ms | 0,494 ms |
| 12 (3000 px) | 0,114 ms | 0,203 ms | – | 0,520 ms |
| 13 (Boden) | 0,121 ms | – | 0,227 ms (C) | – |

CPU je Lauf 5,6 bis 6,2 % eines Kerns, mit und ohne Abfluss gleich (überwiegend Fensterschleife). Lichtbrechung an oder
aus verändert die GPU-Zeit im Prototyp nicht messbar, das Poisson-Feld ebenfalls nicht (derselbe Shader). Ein erster Durchgang (Referenz damals noch mit voller Flusstextur) und der gezeigte zweite
ergaben für gleiche Fälle Unterschiede bis 0,02 ms (Szene 1, Variante B: 0,110 und 0,130 ms).

Footprint (Gesamtprogramm, einschließlich Fenster und Grafik, rund 265 bis 280 MB Grundlast): Szene 1 267,8 MB ohne und
277,0 MB mit Abfluss (+9 MB), Szene 12 283,4 und 298,4 MB (+15 MB), Szene 13 280,0 und 292,3 MB (+12 MB). Darin stecken die
Flusstextur (3,5 bis 5,0 MiB) und prototypbedingte CPU-Felder; die Differenz ist deshalb eine obere Grenze. Die
Grafikspeicherregion `IOAccelerator (graphics)` wächst von 7 072 KB auf 10,4 MB (Szene 1), von 8 656 KB auf 13,5 MB
(Szene 12) und von 8 400 KB auf 13,0 MB (Szene 13); **die Zahl der Regionen steigt jeweils von 28 auf 29**. [N]

## 7. Aussagegrenzen

- Der Prototyp zeichnet Hintergrund, Pfütze und obere Gitterebene in **einem** Durchgang mit prozeduralem Hintergrund.
  Die Lichtbrechung liest den Hintergrund direkt statt aus einer Szenenkopie; die Kopier- und Fortsetzungsdurchgänge des
  Produkts (gemessen 0,17 → 0,27 ms) fehlen. Die GPU-Zeiten sind daher Zusatzkosten der Abflussrechnung im Pixelshader,
  keine Produktwerte.
- **Szenenanimation, Framebuffer, Präsentation und Footprint des Produkts sind nicht abgebildet.** Der größte Posten aus G1
  (die Szene wird animiert, rund 5 bis 6 % Kern, 210 MiB) bleibt eine Schätzung aus früheren Messungen. [A]
- Die Messfenster zeichnen die ganze Fläche des Fensters; die GPU-Zeiten skalieren mit den Ausgabepixeln, nicht mit der
  Pfützengröße.
- Vorbereitungszeiten stammen vom Entwicklungsrechner und nicht aus der VM; die Vorbereitung der Pfütze selbst ist eine
  Kopie, kein Produktlauf.
- Bewegte Bilder und Lesbarkeit habe ich nicht beurteilt; die Standbilder zeigen Ringe (B), Falten (C) und gestreckte
  Strukturen (D), aber keine Bewegung.
- macOS 14 und 15, die VM und Mehrbildschirmbetrieb sind nicht geprüft.

## 8. Beantwortung der G1-Fragen

1. **Trägt Abstandsphase mit Rauschen „fließenden Schleim“?** Offen, braucht die bewegte Prüfung. Stand: B zeigt klar
   Wellen, C mischt Struktur dazu, D (Flow-Map) wirkt am materialhaftesten im Standbild, ist aber mit etwa 0,4 ms am
   teuersten und zeigt Zyklusrisiko (90-px-Überblendung).
2. **Geodätisch oder Poisson?** Geodätisch für die Form, Poisson für die Glätte: Poisson hat keine Knicke und folgt dem
   Zufluss, verlangt aber eine selbst gebaute Phase, ist 2 bis 7 mal teurer und ändert Engstellen durch das Grobgitter.
   Für ein Produkt spricht alles für geodätisch, sofern die Knicke akzeptiert werden (Regler Glättung; bei Szene 4 zu
   beurteilen).
3. **Vorbereitungszeit bei 1024²:** geodätisch +98 ms, gesamt 294 ms (im Prototyp). Poisson 856 ms, zu lang.
4. **Kleinster sichtbarer Abfluss:** Abschnitt 6; im Wesentlichen ein Texel, bei 4000 px Pfützenbreite etwa 6 px Durchmesser.
   Der Mindestradius von 1,5 px ist wirksam bis 1000 px, darüber begrenzt das Texel.
5. **Zusatzregion:** ja, eine zusätzliche Region je Pfütze mit Abfluss; die Pfützenzahl (höchstens 8) und die
   Texturgröße würden das skalieren, nicht erprobt.
9. **Schalter „Bewegung“, Pause, Standbild:** Der Prototyp zeichnet nur bei Bewegung dauernd; Variante A und Pause
   zeichnen nur bei Änderungen. Das Verhalten in Vorschaubildern (eingefrorene Phase oder Zeit 0) ist nicht entschieden.

Die Fragen 6, 7, 8 und 10 betreffen das Produkt und bleiben offen.

## 9. Vorläufige Empfehlung

- **Stufe 1 (Loch und Senke) mit dem geodätischen Feld** als Grundlage eines späteren Produktschritts: belegt, günstig,
  ohne Szenenanimation. Sie ist auch als einziges Ergebnis sinnvoll.
- **Stufe 2 nur nach der bewegten Prüfung.** Spricht die Prüfung für eine Variante, sind B und C die kostengünstigen
  Kandidaten, D braucht zuerst eine Entlastung (weniger Abtastungen oder Textur statt Rauschen).
- ~~Poisson nicht weiterverfolgen.~~ **Überholt durch die Bewertung und G2a (Abschnitt 10):** Beide Felder gehen weiter.
- Vor einem Produktschritt zu klären: Zusatzregion und Texturformat (zwei bis vier Byte/Texel), Mindestgröße der Öffnung
  bei sehr großen Pfützen, Tropfen auf der Öffnung, Verhalten beim Maskenimport.

Entscheidung und Freigabe für G3 liegen beim Projektverantwortlichen; nichts davon ist begonnen. Der Stand nach der Bewertung
steht in Abschnitt 10.

## 10. G2a: Strömungsfeldvergleich und technische Vertiefung (2026-12-09)

Weiterhin ein isolierter Prototyp (`dist/G2a/`, [Prüfanleitung](Maskenabfluss-Pruefanleitung-G2a.md)), unverändert synthetische
Daten, nichts im Produkt, nichts committet. `dist/G2/` ist unverändert. Messwerte vom Entwicklungsrechner (Apple M4 Max), kurze
Läufe von etwa zehn Sekunden; Abweichungen der GPU-Zeiten von ±0,02 ms liegen im Rauschen. Kennzeichnung wie oben.

### 10.1 Bewertung von G2 und Entscheidung

Die manuelle Bewertung durch den Projektverantwortlichen: **A** bleibt als eigenständige Gestaltungsoption, **B** ist
brauchbar und als Alternative gewünscht, **C** wird bevorzugt, **D** ist zurückgestellt und nur dokumentiert (keine
Weiterentwicklung). **C mit Poisson wirkt deutlich besser als C mit dem geodätischen Feld.** Daraus folgt: Die Empfehlung aus
Abschnitt 9, Poisson fallen zu lassen, gilt nicht mehr. **Beide Felder gehen weiter**, sofern G2a keine ernsten technischen
Hindernisse findet. Eine längere einmalige Vorbereitung ist akzeptiert; 300 ms sind für Poisson kein Kriterium.
**Ergebnis: Es gibt keine ernsten technischen Hindernisse für beide Felder** (Abschnitte 10.3 bis 10.8).

### 10.2 Ergebnis in Kürze

1. **Poisson wurde deutlich schneller, ohne Genauigkeit zu opfern:** Gesamte Vorbereitung bei 1024 × 1024 von 856 auf 361 ms
   (Engstelle 800 × 500: 258 → 138 ms; große Pfütze 485 → 211 ms). Das Potenzial wird jetzt im Doppelformat, mit parallelen
   Rot-Schwarz-Durchläufen und einem Relaxationsfaktor von 1,98 gelöst; die Restfehlerschwelle bleibt, und sie wird jetzt auch
   erreicht (vorher stoppte der Löser an der Obergrenze von 6000 Durchläufen mit Restfehler bis 0,078). [N]
2. **Mit Zwischenspeicher kostet fast jede Änderung nur das Backen (3 bis 14 ms).** Glättung ändern: Poisson 26 ms statt 111 ms
   (Szene 8); Feld hin und zurück: Backen allein. Reine Animations- und Materialparameter lösen nichts aus. [N]
3. **Das Textur-Layout lässt sich halbieren bis vierteln:** Geodätisch genügt **2 Byte/Texel** (nur Phase; Richtung im Shader
   aus dem Phasengradienten, Tempo fest 1; Bildabweichung zum G2-Original ≤ 0,01 % der Pixel über 8 Stufen). Poisson braucht
   **4 Byte/Texel** (Phase und Potenzial; Richtung und Tempo aus dem Potenzialgradienten; Abweichung ≤ 0,002 %). Poisson mit nur
   2 Byte ist sichtbar anders (Abschnitt 10.6). Gemeinsames Format für beide: 4 Byte. [N]
4. **Variante A braucht keine Strömungstextur**, wenn die Absenkung in die Haupttextur gebacken wird (Abweichung zum Shader-Weg
   ≤ 0,004 %). Auf der Bodenszene entsteht dann keine zusätzliche Grafikregion und kein zusätzlicher Speicher. [N]
5. **Die zusätzliche Grafikregion bleibt für B und C** (eine je Textur, auch bei 1,3 bis 2,5 MB), bei beiden Feldern gleich.
   Der Grafikspeicher über der Referenz sinkt von +4,8 MB (G2) auf +1,3 MB (geodätisch, 2 B) und +2,5 MB (Poisson, 4 B) bei
   1024 × 592. Nach 100 Wechselrunden bleiben keine Reste. [N]
6. **Die Laufzeit unterscheidet die Felder nicht.** Die Zusatzkosten liegen bei beiden Feldern in derselben Größenordnung
   (A −0,01 bis +0,03 ms, B +0,01 bis +0,08, C +0,06 bis +0,10 ms GPU je Frame); die abgeleitete Richtung kostet etwa +0,01 ms
   bei C. Die Vorbereitung, nicht die Laufzeit, trennt die Felder. [N]
7. **68 von 68 Prüfungen bestanden** (48 aus G2, 20 neue für Rechnung, Formate und Zwischenspeicher). [N]

### 10.3 Stufen und Abhängigkeiten

| Stufe | Inhalt | Hängt ab von | Wiederverwendbar bei |
|---|---|---|---|
| 1 Basis (`SlimeBase`) | Abdeckung, Abstand zur Kontur, Höhe | Schleimmaske, Größe, Oberflächenparameter | Feld, Abfluss, Glättung, Bewegung, Material |
| 2a Lösung (`FlowPrelude`) | Öffnungen, Erreichbarkeit, geodätischer Abstand oder Poisson-Potenzial | Basis, Abflussmaske, Feldart, Abfluss ein/aus | Glättung, Absenkung, Variante, Format, Material |
| 2b Ableitung (`FlowData`) | Glättung, Richtung, Phase (Bogenlänge), Tempo | Lösung, Glättung | Absenkung, Variante, Format, Material |
| 3 Backen (`Bake`) | Absenkung in die Haupttextur, Strömungstextur im gewählten Format | Ableitung, Absenkungsstärke, Format | Variante A/B/C (nur ob eine Strömungstextur nötig ist) |
| Shader | Wellen, Struktur, Material, Farbe, Deckkraft, Lichtbrechung, Geschwindigkeit | nur Uniformwerte | – |

Daraus: **Geschwindigkeit, Struktur, Material, Farbe, Deckkraft, Lichtbrechung und die Variante A/B/C lösen keine Rechnung
aus** (die Variante ändert nur, ob eine Strömungstextur gebraucht wird). **Die Absenkung backt neu** (3 bis 14 ms, kein Poisson;
das Strömungsfeld bleibt erhalten). **Die Glättung** wiederholt nur die Ableitung (Lösung bleibt). **Feld- und Maskenwechsel**
wiederholen die Lösung; Rückwechsel kommt aus dem Speicher. [N]

**Einordnung in den Produktspeicher.** Das Produkt hält vorbereitete Oberflächen in einer Tabelle mit schwachen Verweisen
(Schlüssel: Gerät, Oberflächenschlüssel, Digest der Maske); es bleibt am Leben, was eine vorbereitete Szene noch hält.
Prüfung, Editor-Leinwand und Live-Vorschau gehen durch denselben Weg, teilen eine Vorbereitung also nur bei gleichem
Schlüssel; unterschiedliche Größen sind unterschiedliche Schlüssel. [N, Quelltext] Für Poisson folgt daraus: [S]

- **Die Lösung (2a) gehört in einen eigenen Schlüssel** (Basis, Abflussmaske-Digest, Feldart) und nicht in den
  Oberflächenschlüssel, damit Glättung, Absenkung und Format sie nicht auslösen.
- **Das Poisson-Potenzial wird auf höchstens 256 Zellen je Seite gelöst** und ist damit weitgehend von der Texturgröße
  unabhängig; Editor-Leinwand und Live-Vorschau könnten sie teilen, wenn das Grobgitter an das Rechteck der Pfütze statt an die
  Textur gebunden wird (im Prototyp nicht umgesetzt). [A]
- **Gleichzeitige gleiche Anfragen** (Prüfung, Leinwand und Vorschau bereiten dieselbe Pfütze vor) bündelt der heutige Weg
  nicht, er sieht nur fertige Einträge. Der Prototyp zeigt den Ersatz: eine Anfrage wartet, ältere werden verworfen, eine laufende
  wird nur abgebrochen, wenn die neueste andere Strömungsdaten braucht (Prüfung: Burst von 10 Absenkungsänderungen → 1 Lauf,
  9 verworfen; laufende Poisson-Lösung wird bei einer Anfrage mit anderem Feld abgebrochen).
- **Beim Ziehen der Maske im Editor** nicht jede Zwischenform lösen: nur die billige Stufe (Loch ohne Strömung, wie heute die
  leere Oberfläche beim Ziehen) und die volle Vorbereitung nach der Ziehpause, mit Abbruch durch die nächste Änderung.
- **Zwischenergebnisse freigeben:** Im Prototyp höchstens 1 Basis, 2 Lösungen und 2 Ableitungen im Speicher, die älteren werden
  nachweislich freigegeben (Prüfung mit schwachen Verweisen). Im Produkt müsste die Ableitung nur Phase (und Tempo oder
  Potenzial) behalten, nicht alle Arrays.

### 10.4 Aufschlüsselung der Vorbereitung und Optimierungen

Stufenzeiten in ms (Median von 4 Läufen, 800 × 500 und 2048 × 1229 sowie 1004 × 1004 Maske; „Basis“ ist die Pfützenoberfläche
selbst und im Produkt ohnehin vorhanden, nicht Abflusskosten):

| Szene | Feld | Basis (Abstand + Höhe) | Öffnung | Lösung | Glättung | Gradient + Bogenlänge + Tempo | Backen (8 B) | Summe |
|---|---|---|---:|---:|---:|---:|---:|---:|
| 1 rund | geodätisch | 11 + 33 | 13 | 6 | 10 (mit Richtung) | – | 3 | 76 |
| 1 rund | Poisson | 11 + 32 | 13 | 2 + 23 | 9 | 0 + 8 + 2 | 3 | 104 |
| 8 Engstelle | Poisson | 12 + 28 | 14 | 2 + 66 | 8 | 0 + 5 + 2 | 3 | 140 |
| 12 groß (3000 px) | Poisson | 19 + 78 | 25 | 4 + 37 | 20 | 2 + 17 + 4 | 5 | 210 |
| 0 größte Textur | geodätisch | 31 + 147 | 38 | 18 | 37 (mit Richtung) | – | 8 | 279 |
| 0 größte Textur | Poisson | 32 + 147 | 38 | 7 + 52 | 34 | 1 + 34 + 6 | 8 | 360 |

Vorher war bei Poisson das Potenzial der große Posten (Engstelle 202 ms, größte Textur 335 ms); jetzt sind es 66 und 52 ms, und
der Rest verteilt sich auf Öffnung, Glättung und Bogenlänge. Umgesetzt wurden nur Änderungen, die dieselbe Lösung liefern oder
sie genauer treffen:

- **Erreichbarkeit per Flächenzusammenhang** statt per Sweeping (dieselbe Menge, nur ohne Abstände); Wachstumsfüllung statt
  Zeigerlisten bei der Beschriftung zusammenhängender Flächen; **Auswahl des 95-%-Perzentils per Quickselect** statt Sortieren;
  Bogenlänge mit **ganzzahligem Sortierschlüssel**.
- **Parallele Rot-Schwarz-Durchläufe** (eine Farbe liest nur die andere, die Reihenfolge ist egal: Ergebnisse bitgleich, im
  Test geprüft) und **Doppelformat** im Löser. Das Float-Format stagnierte bei großen Gebieten über der Restfehlerschwelle
  (Rundungsgrenze), der Löser lief dann bis zur Obergrenze von 6000 Durchläufen.
- **Relaxationsfaktor 1,98 statt 1,9:** weniger Durchläufe für dieselbe Schwelle.
- **Nicht** geändert: Auflösung des Lösergitters (höchstens 256 Zellen je Seite), Restfehlerschwelle 0,01, Zahl der Ebenen.

Nachvollziehbarkeit gegen eine eng konvergierte Lösung (Relaxation 1,9, Schwelle 0,0005, bis 60 000 Durchläufe; `--compare-solver`):

| Szene | Einstellung | Zeit ms | Restfehler | größte Potenzialabweichung (relativ) | größte Bogenlängenabweichung px |
|---|---|---:|---:|---:|---:|
| 8 Engstelle | G2 (1,9 / 0,01) | 219 | 0,0243 | 0,0011 | 0,34 |
| 8 Engstelle | G2a (1,98 / 0,01) | 103 | 0,0100 | 0,0001 | 0,29 |
| 12 groß | G2 | 130 | 0,0094 | 0,0003 | 0,36 |
| 12 groß | G2a | 124 | 0,0079 | 0,0000 | 0,31 |
| 0 größte Textur | G2 | 230 | 0,0095 | 0,0003 | 0,18 |
| 0 größte Textur | G2a | 182 | 0,0073 | 0,0000 | 0,24 |

Die Bogenlängenabweichung von höchstens 0,34 px entsteht in der Phasenberechnung (Abstufung bei der Sortierung nach Potenzial),
nicht im Löser; die G2-Standbilder mit dem neuen Löser weichen im Mittel um 0,0005 Stufen ab (höchstens 3 Stufen, kein Pixel
über 8). **Weitere mögliche, nicht umgesetzte Optimierungen:** die Öffnungsstufe (13 bis 38 ms, einfädig), die Glättung (8 bis 34 ms),
die Bogenlänge (5 bis 34 ms); sie sind klein gegen die Gesamtzeit, bringen aber bei der größten Textur noch etwa 30 bis 50 ms.

### 10.5 Wiederverwendung (gemessen mit dem Zwischenspeicher)

Kosten einer Änderung in ms (Median von 5 Abläufen; Szene 1 / 8 / 12; „Lösung“ aus dem Speicher, wenn nicht anders vermerkt):

| Änderung | geodätisch | Poisson |
|---|---:|---:|
| erste Vorbereitung (kalt) | 80 / 76 / 168 | 112 / 145 / 222 |
| Absenkung geändert (nur Backen) | 7 / 7 / 9 | 10 / 11 / 14 |
| Variante / Format geändert (nur Backen) | 3 / 3 / 5 | 3 / 3 / 5 |
| Glättung geändert (Ableitung + Backen) | 16 / 17 / 31 | 28 / 26 / 56 |
| anderes Feld (Lösung neu + Backen) | 65 / 106 / 121 | 38 / 38 / 76 |
| Feld zurück (alles im Speicher) | 7 / 7 / 9 | 10 / 11 / 14 |
| Abfluss aus und wieder an | 2 → 7 | 2 → 10 |
| andere Szene | alles neu | alles neu |

Bei „anderes Feld“ steht die Zeit der Zielvariante: für geodätisch die Poisson-Berechnung (65 bis 121), für Poisson die
geodätische (38 bis 76). Die Obergrenzen (1 Basis, 2 Lösungen, 2 Ableitungen) und das Freigeben wurden geprüft.

### 10.6 Texturformate

Haupttextur unverändert (`rgba16Snorm`, 8 B/Texel, enthält jetzt die Absenkung). Strömungstextur (Texel = Gitterpunkt, 1024² maximal):

| Layout | Format | Inhalt | 1024² | Verwendung |
|---|---:|---|---:|---|
| G2 (Original) | `rgba16Float`, 8 B | Phase, Geschwindigkeit x/y, Öffnungsabstand | 8 MiB | Referenz |
| Doppelt | `rg16Unorm`, 4 B | Phase, Potenzial (Poisson) oder Tempo (geodätisch) | 4 MiB | Poisson |
| Einfach | `r16Unorm`, 2 B | nur Phase | 2 MiB | geodätisch |
| keine | – | – | 0 | A mit eingebackener Absenkung |

**Was B und C brauchen:** die Phase (Wellenlage, Funnel, Struktur), die Richtung (Verschiebung der Struktur, Normalenanteil der
Welle) und für die Ausblendung das Tempo (Basin hinter einer Engstelle bleibt ruhig). **Die Richtung ist ableitbar:** aus dem
Gradienten der Phase mit Abtastungen im Abstand von einem Texel (vier zusätzliche Abtastungen im Shader). Beim geodätischen Feld
ist die Phase der Abstand, die Richtung folgt exakt (Tempo ist ohnehin 1). **Beim Poisson-Feld ist die Phase die Bogenlänge**,
deren Gradient nicht die Strömungsrichtung ist (Engstellen: Querkomponenten); darum speichert das 4-Byte-Layout zusätzlich das
Potenzial und leitet Richtung und Tempo aus dessen Gradienten ab, genau wie das 8-Byte-Layout befüllt wurde. Das Tempo kommt aus
dem Gradientenbetrag relativ zum 95-%-Perzentil (ein Referenzwert je Pfütze als Uniform).

**Genauigkeit (CPU-Spiegel des Shaders gegen die 8-Byte-Daten, Szenen 1, 4, 8, 11, 13, 12; `--compact-accuracy`):**

| Layout, Feld | Phasenfehler | Richtung (Winkel) | Tempo |
|---|---|---|---|
| Einfach, geodätisch | ≤ 0,007 px (Bereich der Phase wird je Pfütze gewählt) | Mittel 0,03 bis 0,13° (Szene 13: 0,66° durch einzelne Texel am Schlitzrand), p99 ≤ 0,24° | exakt |
| Doppelt, Poisson | ≤ 0,010 px | Mittel 0,09 bis 0,68°, p99 ≤ 5,8° (Engstellen), einzelne Texel an Sattelpunkten | Fehler p99 ≤ 0,004 |
| Einfach, Poisson | ≤ 0,010 px | Mittel 9 bis 32°, p99 70 bis 82° | Mittel 0,6 (Tempo fehlt) |

**Bildvergleich gegen G2 (`--diff-dirs`; 60 Standbilder je Layout, Szenen 1, 4, 8, 13, 14, Varianten A bis C, Zeit 0 und 11):**
Mit dem neuen Löser weicht das Original im Mittel um 0,0005 Stufen ab (≤ 3). Absenkung eingebacken (8 B) weicht von „Original“
im Mittel um 0,006 Stufen ab (höchstens 0,004 % der Pixel über 8). Doppelt: ≤ 0,009 % (geodätisch) und ≤ 0,002 % (Poisson) der
Pixel über 8 Stufen. Einfach: geodätisch ≤ 0,009 %, **Poisson bis 6,2 % der Pixel über 8 Stufen** (Szene 8, Variante C: das
Becken hinter der Engstelle wird unruhig, weil Tempo und Strömungsrichtung fehlen). Richtungsansicht (`--views direction`): Doppelt
≤ 0,4 % der Pixel über 8 Stufen.

**Bandbildung, Flimmern, Artefakte:** Die Phase wird mit höchstens 0,007 px Fehler gespeichert (≈ 1 · 10⁻⁴ einer Wellenlänge von
44 px); die Wellenlage ist deshalb nicht in Stufen sichtbar, und weil die Daten statisch sind, kann die Quantisierung nicht
flimmern (nur `travel` ändert sich). **Gefundener Fehler und Behebung:** In der Richtungsansicht war die Farbe in Bereichen mit
fast senkrechter Richtung (x ≈ ±10⁻⁴) umgeschlagen, weil `atan2` bei schneller Mathematik nahe x = 0 den Quadranten verliert; das
betraf nur die Diagnoseansicht (der Materialpfad nutzt kein `atan2`), und der Farbton wird jetzt ohne `atan2` aus dem
Einheitsvektor gebildet. Sprünge in einzelnen Texeln an Sattelpunkten der Richtung (≤ 180°) gibt es auch im 8-Byte-Layout;
sie betreffen unter 0,4 % der Texel. **Nicht geprüft:** Bewegtbild-Wahrnehmung; die Aussagen stützen sich auf Standbilder,
Zahlen und die Statik der Daten.

**Prototypbedingt:** Für den Hintergrund (schlichtes Gitter) zeichnet der Prototyp die Öffnung aus einer eigenen Textur
(`r16Float`, 2 B/Texel, „Öffnungsabstand“); sie entfällt im Produkt (dort ist die Öffnung der Hintergrund selbst) und in der
Bodenszene. Sie ist in den Messwerten sichtbar (Szene 1: 1,0 MB) und für das Produkt nicht gezählt.

### 10.7 Grafikregionen und Lebensdauer

Beobachtet mit `vmmap -summary`, `IOAccelerator (graphics)`, je Lauf nach 6 s:

| Szene, Konfiguration | Regionen | resident (MiB) | Strömungstextur (MiB) |
|---|---:|---:|---:|
| 13 Referenz ohne Abfluss | 28 | 8,2 | – |
| 13 G2 Original, jede Variante, jedes Feld | 29 | 13,0 | 4,8 |
| 13 kompakt, A (eingebacken) | **28** | 8,2 | – |
| 13 kompakt, B/C geodätisch (2 B) | 29 | 9,5 | 1,3 |
| 13 kompakt, B/C Poisson (4 B) | 29 | 10,7 | 2,5 |
| 1 Referenz | 28 | 6,9 | – |
| 1 G2 Original | 29 | 10,4 | 3,5 |
| 1 kompakt, A (nur Öffnungsabstand des Prototyps, 1,0) | 29 | 7,9 | – |
| 1 kompakt, B/C (2 B / 4 B, plus Öffnungsabstand) | 30 | 8,9 / 9,8 | 1,0 / 1,9 |

- **Die zusätzliche Region erscheint auch bei den kompakten Formaten**, eine je Textur, unabhängig von der Größe (auch bei 1,3 MB).
  Die Hoffnung, kleine Texturen fänden in einer bestehenden Region Platz, bestätigt sich nicht. [N]
- **Nur bei Bewegung** (B, C, Diagnoseansichten); **Variante A mit eingebackener Absenkung braucht keine** (Szene 13: 28 Regionen
  wie die Referenz). [N]
- **Bei beiden Feldern gleich** (je eine Region; der Unterschied ist die Größe 2 B gegen 4 B). [N]
- **Freigabe:** Texturen werden beim Neuaufbau ersetzt; die alten sind nach dem Ersetzen frei. Der Wechseltest (`--churn 100`:
  Szene, Feld, Format, Variante, Maske ein/aus und Absenkung im Wechsel, 600 Neuaufbauten) endet bei **28 Regionen und 4,7 MiB
  resident**, wie eine frisch gestartete Referenz; die Prozessgröße (Footprint) steigt in den ersten Runden auf etwa 375 MB und
  bleibt dort (10 Runden 376 MB, 100 Runden 375 MB; Spitze 415 MB): Allokator-Reserve für die großen Rechenfelder, kein
  Wachstum. Grafikregionen wuchsen nicht. [N]
- **Spitzenbedarf beim Wechsel:** Alte und neue Textur existieren kurz gleichzeitig (Ersetzen nach der Befüllung); das erhöht
  den Spitzenwert um eine Texturgröße, kein neuer Durchgang oder Blit für die Speicheroptimierung.

### 10.8 Laufzeitvergleich der Felder

GPU-Zeit je Frame (ms) bei 30 Bildern/s, Szene 1 (einfach) und 13 (Boden, zwei Roste, mehrere Öffnungen); die Referenz ohne Abfluss
zeichnet ebenfalls dauernd, ihre Zeit ist die **allgemeine Animationskostenbasis**; der Abfluss kostet das, was darüber liegt.
CPU: 4,2 bis 6,2 % (Szene 1) und 9,8 bis 11,6 % (Szene 13) eines Kerns in allen Läufen, von den Feldern unabhängig.

| Szene | Feld | Variante | GPU Original | GPU kompakt | Zusatz Original | Zusatz kompakt |
|---|---|---|---:|---:|---:|---:|
| 1 | – | Referenz ohne Abfluss | 0,070 | 0,070 | – | – |
| 1 | geodätisch | A | 0,076 | 0,059 | +0,006 | −0,011 |
| 1 | geodätisch | B | 0,077 | 0,085 | +0,007 | +0,015 |
| 1 | geodätisch | C | 0,144 | 0,162 | +0,074 | +0,092 |
| 1 | Poisson | A | 0,097 | 0,074 | +0,027 | +0,004 |
| 1 | Poisson | B | 0,097 | 0,081 | +0,027 | +0,011 |
| 1 | Poisson | C | 0,156 | 0,165 | +0,086 | +0,095 |
| 13 | – | Referenz ohne Abfluss | 0,104 | 0,104 | – | – |
| 13 | geodätisch | A | 0,130 | 0,112 | +0,026 | +0,008 |
| 13 | geodätisch | B | 0,183 | 0,122 | +0,079 | +0,018 |
| 13 | geodätisch | C | 0,164 | 0,173 | +0,060 | +0,069 |
| 13 | Poisson | A | 0,136 | 0,117 | +0,032 | +0,013 |
| 13 | Poisson | B | 0,141 | 0,112 | +0,037 | +0,008 |
| 13 | Poisson | C | 0,174 | 0,186 | +0,070 | +0,082 |

Lesart: **Geodätisch und Poisson laufen gleich teuer** (derselbe Shader, anderes Textur-Layout). Variante C kostet gegenüber B etwa
+0,06 bis +0,08 ms (die zwei überblendeten Strukturabtastungen); der Wechsel auf die abgeleitete Richtung (vier zusätzliche
Abtastungen) kostet bei C etwa +0,01 ms, spart aber bei A die Textur ganz. Ausreißer (Szene 13, geodätisch B Original) sind
Rauschen. Die Footprint-Werte aller Läufe (270 bis 300 MB) schwanken um etwa ±10 MB und sind für die Unterschiede zwischen den
Konfigurationen nicht tragfähig; verlässlich sind die Texturgrößen und die residenten Grafikregionen (10.7). **CPU-Felder** (nur
Prototyp): Die Zwischenspeicher halten für Szene 13 etwa 25 MB (1 Basis, 2 Lösungen, 2 Ableitungen); die Läufe mit und ohne
Zwischenspeicher unterscheiden sich im Footprint nicht erkennbar (299,5 gegen 298,1 MB).

### 10.9 Prüfungen

`DrainPreview --check`: **68 von 68 bestanden.** Die 48 Prüfungen aus G2 liefen nach der Änderung der Feldrechnung unverändert
(Poisson-Konvergenz eingeschlossen). Neu (je Feld, wo sinnvoll): eingebackene Absenkung gleich Laufzeit-Absenkung (größte
Abweichung 2 von 32767), Referenz ohne Abfluss unverändert und ohne Strömungsdaten, Reproduzierbarkeit der Felder mit
parallelem Löser (bitgleich), Dekodierung der kompakten Formate (Phasenfehler < 0,02 px; Winkel und Tempo für die genauen
Layouts, erwarteter Unterschied für Poisson mit 2 Byte), keine Strömung in getrennten Flächen und nicht weiter als 5 Texel
außerhalb des Schleims, Löser gegen die eng konvergierte Lösung, Restfehlerziel auf Engstelle und größter Textur, Wiederverwendung
je Änderungsart, beschränkte Zwischenspeicher, Freigabe verdrängter Zwischenergebnisse, Bündelung eines Bursts, Abbruch einer
laufenden Anfrage. Nicht sinnvoll im Prototyp (nicht geprüft): Maskenimport mit vorhandener Abflussmaske (kein Importpfad),
mehrere gleichzeitige Verbraucher (Prüfung, Leinwand, Vorschau; nur der Dienst ist nachgebildet), Tropfen auf einer Öffnung.
Die automatischen Vergleiche ersetzen die manuelle Prüfung nicht.

### 10.10 Aussagegrenzen

- Wie in Abschnitt 7: Ein-Durchgang-Prototyp mit prozeduralem Hintergrund, keine Lichtbrechungskopie, keine Produkt-Szene.
- Bewegtbild, Lesbarkeit der Formate in Bewegung, die VM, macOS 14 und 15 und Mehrbildschirmbetrieb sind nicht geprüft.
- Die GPU-Matrix wurde vor der letzten Änderung der Diagnoseansicht (Farbton ohne `atan2`) gemessen; sie betrifft den Materialpfad
  nicht. Die Prüfungen und Bildvergleiche liefen danach erneut.
- Die Poisson-Bogenlänge hat eine Abweichung von bis zu 0,34 px, die vom Löser unabhängig ist.
- Die Messungen vom Entwicklungsrechner sind keine Produktwerte; die Produkt-Vorbereitung geschähe zusätzlich zur
  vorhandenen Oberflächenvorbereitung und könnte im Hintergrund laufen.

### 10.11 Vorschlag für G3 (nichts davon ist entschieden)

**Bewegungsarten** (sichtbarer Schalter; Texte deutsch und englisch):

| DE | EN | Technisch |
|---|---|---|
| Keine (statische Absenkung) | None (static lowering) | Variante A |
| Wellen | Waves | Variante B |
| Wellen mit Oberflächenstruktur | Waves with surface structure | Variante C |

**Felder** (Gruppe „Strömung folgt …“ / “Flow follows …”): **Kürzester Weg** / *Shortest path* (geodätisch) und **Zufluss** /
*Inflow* (Poisson). Die mathematischen Namen bleiben in den technischen Unterlagen. Variante D ist **zurückgestellt**: nur
dokumentiert, keine Weiterentwicklung.

- **Voreinstellung:** Bewegungsart „Wellen mit Oberflächenstruktur“ (C ist bevorzugt), Feld „Zufluss“ (sieht deutlich besser aus);
  „Kürzester Weg“ bleibt wählbar, billiger und für sehr große Pfützen die sichere Wahl. **Pflicht** ist nur die Abflussfläche
  selbst; Bewegungsart und Feld haben Voreinstellungen. **Optional (erweitert):** Geschwindigkeit, Absenkungsstärke, Strukturstärke
  (nur bei C), Glättung der Mittellinien (nur beim kürzesten Weg; Poisson hat keine Knicke).
- **Wechsel statisch ↔ bewegt:** Die Absenkung ist immer eingebacken; der Wechsel erzeugt oder verwirft nur die Strömungstextur
  (Backen 3 bis 14 ms, keine Feldberechnung) und damit eine Grafikregion. Der Wechsel ist also schnell und leckfrei.
- **Format:** Kürzester Weg 2 B, Zufluss 4 B (gemeinsames 4-B-Format möglich); Haupttextur unverändert; A ohne Zusatztextur.
- **Vorbereitung:** gestufte Zwischenspeicher mit Obergrenze, Bündelung gleicher Anfragen, Abbruch veralteter, Freigabe der
  Zwischenstufen (10.3); beim Ziehen im Editor nur die billige Stufe. Eine längere einmalige Vorbereitung für Zufluss ist
  akzeptiert; bis sie fertig ist, zeigt die Pfütze den Stand A (Loch und Absenkung ohne Bewegung).
- **Tropfen auf einer Öffnung:** Vorschlag: Ein Tropfen, dessen Auftreffpunkt in einer aktiven Öffnung liegt (Maskenabfrage auf
  der CPU, keine GPU-Kosten), wird nicht zur Pfütze, sondern verschwindet im Abfluss. Offen, im Prototyp nicht erprobt. [A]
- **Maskenimport mit vorhandener Abflussmaske:** Die Abflussmaske ist Teil der Maskenmenge; beim Import wird sie so übernommen,
  die Strömung wird in der Vorbereitung neu berechnet (Schlüssel enthält den Digest beider Masken). Eine Änderung am
  WSS-Format ist nicht Teil dieses Vorschlags und nicht entschieden.
- **Vorschaubilder und Pause:** Vorschaubilder zeigen den eingefrorenen Zustand (Zeit 0 beziehungsweise Variante A); Pause hält nur
  die Zeit an (`travel`), nicht das Feld; die eingebackene Absenkung bleibt, und es wird nur bei Änderungen gezeichnet.
- **Vor einem Produktschritt zu klären:** Bewegtbildprüfung der kompakten Formate, Einbindung in den Produktspeicher (schwache
  Tabelle, laufende Anfragen), gemeinsames Grobgitter für Leinwand und Vorschau, VM, macOS 14 und 15, Mehrbildschirmbetrieb.

Entscheidung und Freigabe für G3 liegen beim Projektverantwortlichen; nichts davon ist begonnen.
