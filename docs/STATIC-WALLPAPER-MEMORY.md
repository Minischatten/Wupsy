# Speicherverbrauch statischer Wallpaper (0.9.1)

Messungen vom 2026-12-03 und 2026-12-04 auf einem M4 Max (36 GiB, macOS 27.2.1, eine Anzeige mit
3840 × 2160), ARM64-Release, synthetische Testbilder, isolierte Test-App mit
eigener Datenablage. Alle Werte sind MiB Physical Footprint aus `vmmap`, soweit
nichts anderes steht. Läufe streuen beim Footprint um etwa 5 MiB. Die Zahlen
verschiedener Beobachtungen werden nicht addiert.

Stand: Die Änderungen unten sind am 2026-12-04 umgesetzt und nach manueller
Prüfung der Release-App abgenommen. Ein dabei gefundener Fehler, der schon in
0.9.0 besteht (Profilwechsel während der Pause), wurde danach mit den nahtlosen
Einstellungswechseln behoben
([Abnahmeprotokolle](history/0.9.1-ACCEPTANCE.md)).

## Entscheidung

Umgesetzt werden der eine Zeichenweg beim Fortsetzen (B) und eigene Seiten für
Konvertierungs- und Auslesepuffer (G+). G+ gilt für alle Bildgrößen. Der
Mehrverbrauch bei ausschließlich 2560 × 1440 großen Quellen in Balanced wird
bewusst in Kauf genommen, weil die übrigen untersuchten Fälle deutlich gewinnen.
Eine auflösungsabhängige Sonderbehandlung wird bewusst nicht eingeführt
([Begründung](#größenabhängige-verwendung)).

| Fall (Balanced, falls nicht anders genannt) | Wirkung von B und G+ gegenüber `b2fba02` |
|---|---|
| erstmaliges Laden, RGBA 2560 × 1440 | 14 weniger |
| erstmaliges Laden, RGBA 3840 × 2160 | 31 weniger |
| zehn Wechsel zwischen 3840 × 2160 großen Quellen | während der Wiedergabe 60 weniger, gestoppt 74, Spitze 46 |
| gemischte Bildgrößen, Balanced | während der Wechsel 28 bis 108 weniger, gestoppt 89 bis 117, Spitze 50 bis 61 |
| gemischte Bildgrößen, Original | während der Wechsel 49 bis 122 weniger, gestoppt 90, Spitze 84 |
| **zehn Wechsel nur zwischen 2560 × 1440 großen Quellen** | erste Szene 14 weniger, **nach den Wechseln 35 mehr, gestoppt 21 mehr, Spitze 30 bis 41 mehr** |

- Der Wert nach Wechseln bildet ein Plateau; ein fortlaufendes Wachstum wurde bis
  zehn Wechsel nicht beobachtet.
- Die Ursache des Mehrverbrauchs im Speicherallokator ist **nicht abschließend
  nachgewiesen** ([Ursachenmessung](#ursachenmessung)).
- Die Grenzen der Messungen: ein Rechner, eine macOS-Version, eine Anzeige,
  synthetische Testbilder, höchstens zehn Wechsel, gemischte Folgen mit
  Einzelläufen, Eco beim Wechseln nicht gemessen, Verhalten unter Speicherdruck
  nicht geprüft.

## Ausgangsbefunde (Analyse und Messung auf `b2fba02`)

- Der Zuwachs einer statischen Szene nach Pause und Fortsetzen stammt aus zwei
  zusätzlichen Drawables: Beim Fortsetzen wurde über `needsDisplay` und über
  `view.draw()` doppelt gezeichnet. Das Wachstum entsteht beim ersten
  Fortsetzen; Stoppen gibt den Speicher frei.
- Beim Laden eines Bildes mit Alphakanal bleibt der freigegebene
  Konvertierungspuffer als `Malloc Large (empty)` im Footprint.
- Nach Wallpaperwechseln bleiben zusätzliche Drawables, das Übergangsbild und
  weitere große Heap-Blöcke zurück; deren Herkunft ist nur teilweise geklärt.
- Die Mediathek-Vorschau einer verwalteten Szene hält bis zum Stoppen eine zweite
  Textur, ohne Zuwachs je Zyklus. Seit Phase 1.7b wird sie beim Schließen des
  Hauptfensters freigegeben ([Vorschaurenderer](LIBRARY-PREVIEW-MEMORY.md)).
- Bestätigte Präsentationen sind bei Einzelbildern unzuverlässig. Ein
  GPU-Abschluss ist kein Nachweis der Darstellung.

## Änderungen

**Ein Zeichenweg beim Fortsetzen.** Eine statische Desktop-Szene ruft beim
Fortsetzen nur noch `view.draw()` auf. Zeichnet das nichts (Fenster nicht
sichtbar, kein Drawable), bleibt die Anforderung über `needsDisplay` bei AppKit.
Wiederherstellungsframes, Pause, Stoppen und animierte Szenen sind unverändert.

**Konvertierungspuffer in eigenen Seiten.** Der Puffer der Pixelkonvertierung
kommt aus einer eigenen anonymen Speicherabbildung und wird beim Freigeben an das
System zurückgegeben. Konvertierung, Texturformat und Mipmaps sind unverändert.
Der Weg für deckende Bilder (`MTKTextureLoader`) und für rohe RGBA-Daten ist
nicht betroffen.

**Auslesepuffer der Standbilder in eigenen Seiten.** Übergangsbild und
Mediathek-Vorschaubild (`WSSLibraryThumbnail.renderFrame`) lesen die gerenderte
Textur in dieselbe Art Abbildung. Core Graphics übernimmt die Seiten ohne Kopie;
sie bleiben abgebildet, solange das Bild oder eine Ansicht darauf lebt, und
werden danach freigegeben. Bricht das Rendern davor ab, wird nichts abgebildet.
Bildformat und Farbraum sind unverändert. Die Kopie, die QuartzCore beim Anzeigen
selbst anlegt, bleibt unberührt. Der Allokator wird nicht verändert.

## Prüfung

- `WSSStaticResumeTests`: ein Frame je Fortsetzen, sofortiges erneutes Pausieren,
  verborgenes Fenster, Wiederherstellung, neue Größe, Stoppen, Freigabe der
  Konvertierungsseiten. Gegen den alten Stand schlagen die Frame-Prüfungen fehl.
- `WSSStillPictureMemoryTests`: keine Kopie bei der Übergabe an Core Graphics,
  Seiten leben mit dem Bild und mit einem anzeigenden Fenster und werden danach
  freigegeben; behaltene und sehr kleine Vorschaubilder bleiben richtig. Zwei der
  drei Tests schlagen gegen den alten Stand fehl.
- 531 Tests der betroffenen Bereiche ohne Fehler (4 übersprungen), dazu 44 mit
  erzwungener Darstellung.
- Bildgleichheit gegen `b2fba02`, Texturen: 200 Fälle (RGBA, deckend mit
  Alphakanal, RGB, Graustufen, Graustufen mit Alpha, Display P3, JPEG, rohe
  RGBA-Daten, zehn Größen, mit und ohne Mipmaps) mit identischen SHA-256 aller
  Mipmap-Stufen und 852 identische gerenderte Bilder aus diesen Fällen und den
  Test-Wallpapern. `WSS-Desktop-Pause-v1` braucht dafür einen Player und fehlt in
  diesen 852 Bildern.
- Bildgleichheit gegen `b2fba02`, Standbilder: 1107 Bilder aus 123 Quellen (80
  synthetische PNG- und JPEG-Fälle, ein rohes RGBA-Bild, 42 Test-Wallpaper, davon
  39 animiert), je fünf Übergangsbildgrößen von 1 × 1 bis 3840 × 2160 und vier
  Vorschaugrößen von 1 bis 1280. Größe, Pixelformat, Zeilenlänge, Farbraum,
  Rohdaten und neu gezeichnete Pixel sind identisch. 16-Bit-Quellen werden von
  beiden Ständen abgelehnt.

## Fortsetzen: Messwerte

Szene mit einem Bild von 2560 × 1440 Pixeln. A = erste Darstellung, B = nach drei
Pause-Fortsetzen-Zyklen. „Nur Zeichenweg“ und „nur Puffer“ sind getrennte Builds.

| Profil | Stand | A | B | IOSurface bei B | Renderaufträge je Fortsetzen | Drawables |
|---|---|---|---|---|---|---|
| Eco | `b2fba02` | 94 | 105 | 10,7 | 2 | 3 |
| Eco | nur Zeichenweg | 98 | 102 | 7,2 | 1 | 2 |
| Eco | nur Puffer | 84 | 92 | 10,7 | 2 | 3 |
| Eco | beide | 83 | 88 | 7,2 | 1 | 2 |
| Balanced | `b2fba02` | 105–110 | 135–141 | 42,9 | 2 | 3 |
| Balanced | nur Zeichenweg | 106–110 | 121–125 | 28,6 | 1 | 2 |
| Balanced | nur Puffer | 91 | 126 | 42,9 | 2 | 3 |
| Balanced | beide | 92–96 | 106–111 | 28,6 | 1 | 2 |
| Original | `b2fba02` | 133 | 207 | 96,4 | 2 | 3 |
| Original | nur Zeichenweg | 133 | 165 | 64,3 | 1 | 2 |
| Original | nur Puffer | 118 | 193 | 96,4 | 2 | 3 |
| Original | beide | 118 | 151 | 64,3 | 1 | 2 |

Balanced mit zwei bis drei Läufen, Eco und Original mit je einem Lauf. Nach
Stoppen und erneutem Anwenden verhalten sich die Stände gleich wie beim ersten
Mal. Der zweite Drawable beim ersten Fortsetzen bleibt. In diesen Läufen wurden
nur 2 von 128 Frames als präsentiert bestätigt; alle GPU-Aufträge endeten
erfolgreich. Der sichtbare Bildinhalt wurde nicht maschinell geprüft.

## Laden: Messwerte

Balanced, 10 s nach dem Anwenden, je drei Läufe (deckendes Bild: ein Lauf).

| Szene | Stand | Footprint | Spitze | `Malloc Large (empty)` | Texturbereich |
|---|---|---|---|---|---|
| RGBA 2560 × 1440 | `b2fba02` | 105 | 447 | 14,1 | 21,1 |
| RGBA 2560 × 1440 | Puffer | 91 | 434 | 0 | 21,1 |
| RGBA 3840 × 2160 | `b2fba02` | 147 | 489 | 31,6 | 44,6 |
| RGBA 3840 × 2160 | Puffer | 115 | 456 | 0 | 44,6 |
| deckendes PNG 3840 × 2160 | `b2fba02` | 116 | 351 | 0 | 44,8 |
| deckendes PNG 3840 × 2160 | Puffer | 116 | 322 | 0 | 44,8 |

Der Texturbereich ist `IOAccelerator (graphics)`, beim deckenden Bild
`owned unmapped (graphics)`. Eco (139 → 105) und Original (165 → 134) zeigen für
RGBA 3840 × 2160 denselben Unterschied. Die Zeit vom Anwenden bis zum fertigen
ersten Bild lag in allen Ständen zwischen etwa 99 und 127 ms ohne erkennbaren
Unterschied.

Kontrolle mit einer animierten Regenszene (Bild 3840 × 2160, zwei Läufe, ohne
Übergangspuffer):
laufend 361 → 330, pausiert 167 → 136, gestoppt 88 → 56, unverändert 30 fps vor
und nach der Pause.

## Wiederholte Wallpaperwechsel

Abwechselnd zwei Szenen mit je 2560 × 1440 Pixeln, Balanced. **Hier schadet der
neue Konvertierungspuffer.** „Beide Änderungen“ meint in diesem Abschnitt den
Zeichenweg und den Konvertierungspuffer, noch ohne den Auslesepuffer:

| Zeitpunkt | `b2fba02` | beide Änderungen |
|---|---|---|
| nach dem 1. Wechsel (2 Läufe) | 171 | 168 |
| nach dem 3. Wechsel, 13 s später (2 Läufe) | 185 | 199 |
| gestoppt danach (2 Läufe) | 106 | 120 |
| nach dem 5. und 7. Wechsel (1 Lauf) | 176 | 225 |
| gestoppt danach (1 Lauf) | 93 | 142 |

Der Build nur mit neuem Puffer zeigte nach drei Wechseln dieselben Werte (199 und
120).

### Ursachenmessung

Zehn Wechsel je Lauf, Balanced. „Mit Übergangspuffer (G+)“ legt zusätzlich den
Auslesepuffer des Übergangsbildes in eigene Seiten; diese Zeilen stammen von der
instrumentierten Messvariante vor der Umsetzung.

| Quellen | Stand | erste Szene | nach 10 Wechseln | gestoppt, 24 s später | Spitze |
|---|---|---|---|---|---|
| 2560 × 1440 | `b2fba02` | 105 | 171 | 87 | 568 |
| 2560 × 1440 | nur Zeichenweg | 106 | 171 | 88 | 569 |
| 2560 × 1440 | nur Puffer | 91 | 220 | 137 | 618 |
| 2560 × 1440 | beide | 91 | 220 | 136 | 623 |
| 2560 × 1440 | mit Übergangspuffer, G+ (2 Läufe) | 91–92 | 206–207 | 108–109 | 599–604 |
| 3840 × 2160 | `b2fba02` | 146 | 248 | 141 | 655 |
| 3840 × 2160 | nur Puffer | 115 | 209 | 102 | 611 |
| 3840 × 2160 | beide | 116 | 209 | 102 | 616 |
| 3840 × 2160 | mit Übergangspuffer, G+ (2 Läufe) | 115–116 | 187–188 | 66–67 | 608–609 |

- Der Wert bildet spätestens ab dem fünften Wechsel ein Plateau (3840 × 2160 mit
  beiden Änderungen schwankte einmal um 5). Weiteres Wachstum zeigte sich nicht.
- Zuordnung mit Allokationsaufzeichnung (2560 × 1440, fünf Wechsel, `b2fba02`,
  nur Puffer, mit Übergangspuffer): Die Liste der lebenden Allokationen
  (`malloc_history`) enthält 24 s nach dem Stoppen in keinem dieser Stände einen
  Block in Bild- oder Übergangsbildgröße. Mit
  Übergangspuffer ist die Summe praktisch gleich wie in `b2fba02`, nur mit neuem
  Puffer 1,7 MB höher; `leaks` meldet keine Lecks, zählt in diesem Stand aber
  10,7 MB mehr Heap-Knoten, was ungeklärt ist.
- Die zusätzlichen Blöcke liegen in Segmenten, die beim neuen Puffer zuerst für
  den Auslesepuffer des Übergangsbildes angelegt wurden, mit Übergangspuffer für
  die Bildkopie, die QuartzCore beim Anzeigen des Übergangsbildes erzeugt. Das
  spricht für bereits freigegebenen, vom Allokator zurückgehaltenen Speicher: Der
  wegfallende Heap-Konvertierungspuffer ändert, welche freien Blöcke
  wiederverwendet oder als löschbar markiert werden. Das Innenleben des
  Allokators ist damit nicht bewiesen; die Aufzeichnung nennt nur den ersten
  Anleger eines Segments.
- Der zurückgehaltene Speicher zählt im Footprint. Ob das System ihn unter
  Speicherdruck zurücknimmt, wurde nicht geprüft.
- Eco, mehr als zehn Wechsel, andere Anzeigen und macOS-Versionen sind nicht
  gemessen.

### Gemischte Bildgrößen

Folge aus Quellen mit 1920 × 1080, 2560 × 1440, 3840 × 2160 (RGBA und deckend)
und 5120 × 2880 Pixeln, zehn Wechsel, je ein Lauf. „G+“ ist die instrumentierte
Messvariante mit beiden Änderungen und Übergangspuffer. Reihenfolge 1 endet auf
2560 × 1440, Reihenfolge 2 beginnt und endet auf 3840 × 2160.

| Folge, Profil | Stand | erste Szene | nach 2 | nach 4 | nach 6 | nach 8 | nach 10 | gestoppt | Spitze |
|---|---|---|---|---|---|---|---|---|---|
| 1, Balanced | `b2fba02` | 106 | 204 | 331 | 265 | 259 | 268 | 184 | 733 |
| 1, Balanced | beide | 91 | 172 | 260 | 185 | 180 | 185 | 102 | 662 |
| 1, Balanced | G+ | 92 | 169 | 255 | 179 | 184 | 193 | 95 | 672 |
| 1, Original | `b2fba02` | 129 | 324 | 455 | 397 | 389 | 366 | 206 | 879 |
| 1, Original | beide | 114 | 308 | 381 | 324 | 325 | 341 | 172 | 805 |
| 1, Original | G+ | 114 | 266 | 333 | 276 | 298 | 317 | 116 | 795 |
| 2, Balanced | `b2fba02` | 147 | 217 | 217 | 325 | 292 | 297 | 184 | 704 |
| 2, Balanced | G+ | 116 | 178 | 189 | 255 | 202 | 188 | 67 | 653 |

In diesen Folgen lagen beide Änderungen und G+ an jedem gemessenen Punkt unter
dem alten Stand (G+: während der Wechsel 28 bis 122, gestoppt 89 bis 117, Spitze
50 bis 84 weniger). Gegenüber „beide“ war G+ in Balanced während der Wiedergabe
zuletzt 8 und in der Spitze 10 höher, gestoppt 6 niedriger; in Original war G+
durchgehend niedriger. Das hebt den Nachteil bei ausschließlich 2560 × 1440
großen Quellen nicht auf.

### Kontrolle der Umsetzung

Instrumentierter Build mit dem umgesetzten Code, Balanced, zehn Wechsel, je ein
Lauf am 2026-12-04:

| Folge | Stand | erste Szene | nach 10 Wechseln | gestoppt | Spitze |
|---|---|---|---|---|---|
| nur 2560 × 1440 | umgesetzt | 92 | 207 | 109 | 610 |
| nur 3840 × 2160 | umgesetzt | 115 | 188 | 66 | 609 |
| gemischt, Reihenfolge 1 | umgesetzt | 92 | 198 | 96 | 666 |
| gemischt, Reihenfolge 1 | `b2fba02` | 106 | 268 | 185 | 733 |

Die Werte entsprechen der Messvariante G+. Die höchste Spitze bei 2560 × 1440
liegt um 6 über den beiden früheren Läufen. In der gemischten Folge lag der
umgesetzte Stand an jedem gemessenen Punkt unter `b2fba02` (während der Wechsel
36 bis 81 weniger).

### Größenabhängige Verwendung

Eine Auflösungsgrenze für den eigenen Puffer ist technisch möglich, aber nicht
begründet. Beobachtet wurde der Nachteil, wenn nur Quellen in der Größe der
Darstellungsfläche (Balanced, 2560 × 1440) wechseln. Auslesepuffer und Bildkopie
des Übergangsbildes richten sich nach der Darstellungsfläche, also nach Profil und
Anzeige, der Konvertierungspuffer nach der Quelle. Vermutlich kommt es auf das
Zusammentreffen dieser Blockgrößen an; das ist nicht bewiesen, und ob derselbe
Effekt etwa bei ausschließlich 3840 × 2160 großen Quellen in Original auftritt,
wurde nicht gemessen. Eine feste Grenze träfe deshalb bei anderen Profilen oder
Anzeigen den falschen Fall und gäbe den Ladegewinn dort auf, wo sie greift.
Deshalb gibt es keine Sonderbehandlung.

## Verworfene und zurückgestellte Varianten

- **Fortsetzen ohne Neuzeichnen** (Variante A): nicht umgesetzt. Die manuelle
  Prüfung der isolierten Test-App ist nur vorläufig bestanden: keine sichtbaren
  Fehler beim Pausieren, Fortsetzen, Ruhezustand, Aufwecken und Sperren.
  Einschränkungen: Das Protokoll zeigt acht Fortsetzungen aus der Pause, davon
  nur drei ohne neues Zeichnen. Nach Ruhezustand und Sperre war das gespeicherte
  Bild verworfen, es wurde der alte Weg benutzt; die Variante war bei der
  geprüften Wiederherstellung also nicht aktiv. Profilwechsel wurden nicht
  geprüft, ein veraltetes Bild wäre bei den statischen Testbildern nicht
  erkennbar gewesen.
- Die Test-App hatte erhebliche Bedienungsprobleme (versetzte oder kaum
  reagierende Mausklicks). Ihr Programm war anders als Release-Builds ohne die
  aktuelle SDK-Kennung gelinkt. Das ist eine mögliche, nicht nachgewiesene
  Ursache; über die reguläre App sagt die Beobachtung nichts aus. Auch die
  Messungen der Ausgangsbefunde liefen mit diesem Programm. Die Messungen auf
  dieser Seite verwenden korrekt gelinkte Builds.
- **Übergangsbild früher freigeben** (Variante E): in der untersuchten Form nicht
  weiterverfolgt, weil die Rückfallfunktion erhalten bleiben soll.

## Offene Punkte

- **Bekannter Beobachtungspunkt (WQHD):** Mehrverbrauch nach Wechseln, wenn nur
  2560 × 1440 große Quellen in Balanced wechseln. Eine weitere Untersuchung ist in
  dieser Phase nicht vorgesehen.
- Verbleibende Drawables und Übergangsbild nach Wechseln, zweite Textur der
  Mediathek-Vorschau bei offenem Hauptfenster.
- Warum Einzelbilder selten als präsentiert bestätigt werden.
- JPEG-Bildressourcen in WSS-Szenen (ab 0.10.0, J3): eigener Dekodierpfad,
  Messwerte in [WSS-JPEG-RESOURCES](WSS-JPEG-RESOURCES.md).
