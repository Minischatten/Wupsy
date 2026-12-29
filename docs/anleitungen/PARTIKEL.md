# Partikel in Wupsy

[English](PARTICLES.md)

Wähle neben **Ebenen / Effekte** das **+** und dann **Partikel**. Für einen Sternenhimmel genügen einzelne Lichtpunkte. Für eine leuchtende Spur kannst du darunter ein durchgehendes Lichtband zeichnen oder das Band allein verwenden. Die Arbeitsfläche zeigt den Zeitpunkt null. In der **Live-Vorschau** siehst du die Bewegung und das Funkeln.

## Quelle

Wähle die **Quellenart** und ziehe die Griffe auf der Arbeitsfläche. Positionen zählen in Szenenpixeln von links unten.

| Quelle | Platzierung | Bewegung zusätzlich zu **Statisch** |
| --- | --- | --- |
| Gesamte Szene | Über das ganze Bild | Gerichtet, Sanfte Drift |
| Rechteckiger Bereich | Rahmen verschieben oder an den Rändern aufziehen | Gerichtet, Sanfte Drift |
| Punktquelle | Mitte und Quellradius (0–200 px), bei null starten alle am selben Ort | Gerichtet, Sanfte Drift |
| Gerade Linie | Anfang und Ende ziehen | Entlang des Pfades, Gerichtet |
| Offener Bézierpfad | Kurve mit zwei Enden | Entlang des Pfades |
| Geschlossener Bézierpfad | Geschlossene Schleife | Entlang des Pfades |

Zum Zeichnen, Verlängern und Übertragen einer Kurve dienen die [gemeinsamen Pfadwerkzeuge](MUSIKNOTEN.md#einen-eigenen-bézierpfad-zeichnen). Nur Bézierquellen tauschen Pfade aus. Beim Quellenwechsel wird eine unzulässige Bewegung **Statisch**. Ohne Linie oder Kurve entfallen Lichtband, Perspektive und Tiefenwechsel samt Einstellungen. **⌘Z** stellt sie wieder her.

### Pfad mit anderen Ebenen verknüpfen

Eine Partikelebene mit **Offener Bézierpfad** oder **Geschlossener Bézierpfad** kann ihren Pfad mit Musiknoten, Schrift am Pfad, Schleim oder anderen Partikelebenen teilen. Verknüpfen und Lösen wählst du im Kontextmenü der Ebenenliste. Formänderungen gelten dann für alle Ebenen der Gruppe, Anzahl, Farben, Lichtband, Perspektive und Tiefenwechsel bleiben bei jeder Ebene. Der Wechsel zwischen offenem und geschlossenem Bézierpfad ändert die ganze Gruppe; eine Gruppe mit Schleim bleibt offen. Eine **Quellenart** ohne Pfad fragt zuerst, ob die Verknüpfung gelöst werden soll. Alles Weitere steht unter [Pfade verknüpfen](MUSIKNOTEN.md#pfade-verknüpfen).

## Verteilung

Die **Partikelanzahl** (0–1.024) bestimmt die Dichte. **Gleichmäßig** lässt kleine Abweichungen zu, vermeidet aber größere Lücken. **Zufällig** lässt auch Gruppen entstehen. Bei Quellradius null erscheint die Wahl nur für einen zweifarbigen Verlauf ohne gerichtete Bewegung. Die **Partikelbandbreite** (0–200 px) verteilt die Punkte quer zur Linie oder Kurve. Bei null liegen ihre Mittelpunkte auf dem Pfad.

Mit demselben **Seed** und denselben Einstellungen erhältst du zur gleichen Zeit dasselbe Muster. Der [Würfel](EDITOR.de.md#seed-und-würfel) mischt Partikel und Bandstruktur neu. Ohne sichtbare Partikel erscheint das Feld nur für eine wirksame Bandstruktur.

## Bewegung

- **Statisch** hält die Grundposition. Für ein ruhendes Bild schalte auch **Querbewegung** aus und setze die **Funkelstärke** auf null.
- **Entlang des Pfades** führt die Punkte auf der Strecke entlang. An offenen Enden blenden sie zum Neustart aus und wieder ein. Auf einer Schleife laufen sie durch. Wähle bei einer Geraden **Pfadrichtung umkehren**, bei Bézierpfaden **Vorwärts** oder **Rückwärts**.
- **Gerichtet** lässt Partikel unabhängig voneinander entstehen und verblassen. Sie können die Quelle verlassen. **Richtung** bestimmt den Flugwinkel (0° nach rechts, 90° nach oben), **Winkelstreuung** die Abweichung zu jeder Seite (0–90°).
- Für beide Bewegungen regelt **Geschwindigkeit** (0–300 px/s) das Tempo. **Geschwindigkeitsvariation** (0–75 %) lässt einzelne Partikel unterschiedlich schnell ziehen.
- **Sanfte Drift** lässt Punkte um ihren Platz schweben. **Driftradius** (0–96 px) begrenzt den Weg, **Driftfrequenz** (0–1 Hz) regelt das Tempo und **Driftvariation** lockert den gemeinsamen Rhythmus auf.
- Bei positiver Partikelbandbreite und statischer oder pfadgebundener Bewegung lässt **Querbewegung** die Punkte zusätzlich quer pendeln. Amplitude (0–70 px) und Frequenz (0–1 Hz) bestimmen Ausschlag und Tempo. Ein Hertz entspricht einem Zyklus pro Sekunde.

## Aussehen

Wähle **Weiche Punkte** für diffuse Lichter, **Scharfe Punkte** für klare Konturen oder **Sterne** für Strahlen. Nur bei **Gemischt** bestimmt der **Sternanteil**, wie häufig Sterne zwischen den Punkten erscheinen.

**Partikelgröße** (0,5–32 px) und **Deckkraft** bestimmen die Grundwerte. **Größenvariation** und **Deckkraftvariation** streuen sie pro Partikel um bis zu 90 %. Bei null Deckkraft entfällt die Deckkraftvariation. Im **Blendmodus** **Normal** überdecken die Partikel den Hintergrund entsprechend ihrer Deckkraft. **Additiv** addiert Licht. Überlappungen werden heller und können auf hellem Grund Details verlieren.

## Farbe

Wähle die **Grundfarbe**. **Zweifarbiger Verlauf** ergänzt die **Endfarbe** nach Position. Auf einer Schleife geht die Grundfarbe bis zur Hälfte in die Endfarbe über und dann wieder zurück. Bei einer gerichteten Punktquelle wechselt jedes Teilchen die Farbe mit seinem Alter. **Farbvariation** verändert die Töne einzelner Partikel. Setze sie für einen reinen Verlauf auf null.

## Leuchten und Funkeln

Erhöhe die **Halointensität**, um die **Halogröße** (zusätzlicher Radius bis 48 px) einzustellen. **Funkelstärke** bestimmt die Helligkeitsschwankung. Bei positiver Stärke erscheint **Funkelgeschwindigkeit** (0–4 Hz). Bei null Hz bleibt die Helligkeit zeitlich konstant.

## Lichtband

Schalte auf einer Linie oder Kurve **Lichtband anzeigen** ein oder aus. Das Band liegt hinter den Partikeln, endet offen mit runden Kappen und läuft auf geschlossenen Pfaden durch. **Banddicke** (0,5–32 px), **Bandfarbe** und **Deckkraft** sind unabhängig von den Partikeln. Erhöhe die **Halointensität** und stelle die **Halogröße** bis 32 px ein. Für das Band allein setze die Partikelanzahl auf null.

### Bandstruktur

Wähle **Bandstruktur aktivieren**. Im **Strukturprofil** erzeugt **Feine Körnung** kleine Helligkeitsunterschiede. **Unregelmäßige Aussparungen** lässt mehr Hintergrund durchscheinen. **Strukturgröße** (2–36 px) bestimmt die Größe der Muster. Erhöhe die **Strukturstärke** für deutlichere Lücken oder die **Weichheit der Strukturübergänge** für sanftere Ränder. Bei Stärke null bleibt das Band glatt.

Die Struktur variiert die Deckkraft von Kern und Halo bei gleicher Bandfarbe. Stelle sie zuerst ohne Leuchten ein und erhöhe dann die Halointensität, bis die Lücken noch erkennbar sind. Das Muster bewegt sich nicht.

## Perspektive

Auf einer Linie oder einem offenen Bézierpfad stelle die Größe an Anfang und Ende auf jeweils 10–200 % ein. Dazwischen ändert sie sich gleichmäßig mit der Wegstrecke. Partikel, Querstreuung, Querbewegung, Halos und Lichtband samt Struktur skalieren mit. Die Werte bleiben beim Richtungswechsel am jeweiligen Ende. Beim Schließen ruht die Perspektive bis zum erneuten Öffnen.

## Tiefenwechsel

Aktiviere **Tiefenwechsel**. Wähle für eine Linie oder Kurve eine sichtbare Bildebene im normalen Blendmodus und lege fest, ob die Strecke vor oder hinter ihr beginnt. Füge über das Kontextmenü am Pfad bis zu acht Marken hinzu. Ziehe jede Marke an die Kreuzung mit dem Motiv und bestimme die Seite ab dieser Stelle. Auf einer Schleife gilt am Anfang wieder die Anfangsseite.

Der Mittelpunkt entscheidet für den ganzen Partikel samt Halo. Das Band wechselt genau an der Marke. Durch transparente Bildteile bleibt auch der hintere Abschnitt sichtbar. Fehlt ein geeignetes Ziel, gilt die Ebenenreihenfolge.

## Auf Standardwerte zurücksetzen

**Auf Standardwerte zurücksetzen** am Ende des Inspektors setzt alle Einstellungen der Partikelebene zurück und entfernt Farbverlauf, Lichtband und Perspektive. Die **Quellenart** und der **Seed** bleiben. Rechteck, Linie und Punkt kehren an ihren Anfangsplatz zurück. Eine gezeichnete Kurve bleibt mit Rahmen und Verknüpfung unverändert und läuft wieder vorwärts. Beim Tiefenwechsel bleiben Zielbild und Wechselpunkte. Ein **⌘Z** nimmt es zurück ([Details](EDITOR.de.md#einen-ganzen-effekt-zurücksetzen)).

## Grenzen und praktische Hinweise

Pro Szene sind acht Partikelebenen und 4.096 Partikel möglich, auch ausgeblendete zählen. Wupsy schätzt die Summe der Zeichenflächen aller Partikel großzügig ab. Die Grenze liegt bei 24 Millionen quadratischen Szenenpixeln. Überlappungen zählen mehrfach. Große Sterne, Größenvariation, Halos und vergrößernde Perspektive verbrauchen besonders viel Fläche. Verringere bei einer Ablehnung zuerst Halogröße, Größe oder Anzahl.

An engen Kehren oder zurücklaufenden Abschnitten können Bandteile verschmelzen oder die Struktur kann springen. Runde die Kurve ab oder verringere Banddicke und Halo. Das Band allein bleibt statisch. Ohne andere Animation bleibt die Szene auch dann ruhig, wenn alle sichtbaren Partikel weder wandern noch pendeln oder funkeln. Wupsy 0.9.1 und älter kann Partikelebenen nicht öffnen.

## Vier Beispiele

1. **Sternenhimmel.** Wähle **Gesamte Szene**, **Statisch** und **Gemischt**. Stelle die Funkelstärke auf null und erhöhe sie in der Live-Vorschau für ein leichtes Flimmern.
2. **Goldspur.** Zeichne einen offenen Bézierbogen. Wähle **Entlang des Pfades**, eine schmale Partikelbandbreite, eine goldene Grundfarbe und einen kleinen Halo.
3. **Umlauf.** Lege einen geschlossenen Bézierpfad um ein freigestelltes Motiv. Wähle Pfadbewegung und das Motiv als Tiefenziel. Beginne vorne und setze je eine Marke für den Wechsel nach hinten und zurück.
4. **Durchbrochenes Band.** Aktiviere auf einer Linie das Lichtband, setze die Partikelanzahl auf null und wähle für die Bandstruktur **Unregelmäßige Aussparungen**. Erhöhe die Strukturstärke und glätte die Ränder mit der Weichheit.
