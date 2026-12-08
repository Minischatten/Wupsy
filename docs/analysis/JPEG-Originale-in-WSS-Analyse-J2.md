# Analyse J2: Vertiefende Machbarkeitsprüfung der JPEG-Unterstützung

Stand: 2026-12-08, Basis `f52f99b`. Ergänzung zu
[J1](JPEG-Originale-in-WSS-Analyse.md). Reine Analyse: kein Produktcode, keine
Änderung bestehender Projekte, kein Commit. Die Messungen laufen mit **echtem
Wupsy-Code** über temporäre Testdateien (`WSSImageImporter`,
`WSSNativeImageDefinition.load`, `WSSStaticResources`, `WSSLibraryThumbnail`,
`ManagedWallpaperStore`, `Library.saveWSSManifest`, `MediaFileIntegrity`). Die
Testdateien lagen nur kurz im Arbeitsbaum und sind wieder gelöscht; der
Arbeitsbaum ist bis auf diesen Bericht unverändert. Alle Bilder sind
synthetisch, es wurde keine Mediathek und kein privates Wallpaper berührt, keine
VM benutzt.

Der Bericht trennt **Nachgewiesen** (gemessen oder im Test gezeigt),
**Schlussfolgerung** und **Offen**.

## 1. Zusammenfassung: die elf Fragen

1. **Sind normale JPEGs mit dem PNG-Import darstellungsgleich?** Nein, nicht
   bitgleich. Direkt in eine Szene gelegt weichen sie bei größeren Bildern ab
   (Foto 1920×1080: max 5 von 255, Mittel 0,4, 33 % der Kanalwerte betroffen;
   stark chromatisches Motiv: max 183, Mittel 19,9). Die Ursache ist gefunden:
   `MTKTextureLoader` dekodiert ein frisches JPEG-`CGImage` selbst und anders als
   ImageIO. Mit einer vorgeschalteten ImageIO-Normalisierung (Variante P2) ist das
   Ergebnis in **allen** untersuchten Fällen bitgleich zum heutigen PNG-Import.
2. **EXIF-Ausrichtung beim Laden, ohne die Datei zu ändern?** Technisch ja und
   exakt (alle 8 Werte). Aber das Format verlangt Roh-Maße in der Beschreibung,
   und Wupsy 0.9.1 zeigt solche Dateien ohne Fehler falsch an. Für Version 1 und
   Kompatibilität bleibt der PNG-Rückfall die risikoärmere Wahl.
3. **Farbnormalisierung?** Nur eine: ImageIO-Zeichnen in einen sRGB-Kontext. Sie
   deckt P3, Adobe RGB, Rec. 2020, lineares RGB, Graustufen und CMYK ab und
   ist bitgleich zum heutigen Import.
4. **Metadaten ohne Neukomprimierung entfernbar?** Ja, mit der Systemfunktion
   `CGImageDestinationCopyImageSource`: komprimierte Daten und Pixel bleiben
   identisch, Farbprofil und (über `tiff:Orientation`) Ausrichtung bleiben
   erhalten. Anhänge hinter dem End-Marker bleiben dabei bestehen.
5. **Vorteile in der tatsächlichen App?** Gemessen mit der installierten
   0.9.1-App im `--benchmark`-Modus (4K-Foto, statische Szene, Balanced, 3 Läufe
   je Fall): Prozess-Footprint 117,0 MiB (JPEG direkt) gegen 125,1 MiB (PNG),
   also etwa 8 MiB oder 6,5 % weniger; Vorbereitung 0,26 s gegen 0,31 s;
   Metal-Speicher praktisch gleich (61,3 gegen 61,6 MB). Der große Unterschied aus
   dem Testprozess (+48 gegen +193 MiB) tritt in der App **nicht** auf. FPS und
   CPU sind bei einer statischen Szene nicht aussagekräftig (0 Bilder, CPU 0,07 %).
6. **Wupsy 0.9.1 mit JPEG-Projekten?** Mit dem unveränderten 0.9.1-Quellstand
   praktisch geprüft: laden, Vorschau, Parameter bearbeiten, speichern, Speichern
   unter, erneut öffnen, Import, Ersetzen, Rückgängig: alles fehlerfrei, die
   JPEG-Datei bleibt byte-gleich. Einschränkung bei Ausrichtung ≠ 1.
7. **Version 1 beibehalten?** Ja, empfohlen.
8. **Integritätsprüfung?** `MediaResourceCheck.inspectImport` mit
   `MediaFileIntegrity.isTruncated` wiederverwenden; sie erkennt abgeschnittene
   Dateien zuverlässig, aber keine Beschädigung innerhalb der Bilddaten.
9. **Masken und Ressourcenverwaltung?** Masken sind eigene PNG-Generationen und
   bleiben unberührt, wenn ein neuer Ressourcentyp `jpeg` ergänzt wird. Zwei
   Eigentumsfilter müssen ihn mit aufnehmen.
10. **Empfehlung:** Abschnitt 12.
11. **Offen:** Abschnitt 13.

## 2. Messaufbau und Grenzen

- Testprozess `swift test` im Debug-Build (CI-Optimierung nicht verwendet).
  Speicherzahlen sind Prozess-Footprint (`PerformanceMemory.processFootprintBytes`)
  und `MTLDevice.currentAllocatedSize`, je Fall ein frischer Prozess, Warm-up mit
  einem 1×1-Bild, danach 3 Zyklen Laden und Freigeben.
- **Nachbauten:** Nur die Prototypen P2 (sRGB-Normalisierung vor dem Loader) und die
  Orientierung beim Laden sind im Test geschrieben, nicht im Produkt. Alle
  Vergleichswerte (A, B) laufen über den echten Code.
- Fall **A** = heutiger Editor-Import (echter Importer, PNG), danach echter Leser und
  Upload. Fall **B** = dieselbe JPEG-Datei direkt als Bildressource einer echten
  Szene. **P2** = Prototyp.
- Pixelvergleich: Textur Ebene 0 sowie ein 1:1 gerendertes Bild über
  `WSSLibraryThumbnail.renderFrame`; beide lieferten dieselben Abweichungen.
- Nicht gemessen: animierte Szenen (FPS), macOS 26, echte Fotos. Statische App-Messung siehe 7.1.

## 3. Pixelvergleich A gegen B (echter Code)

| Datei (alle sRGB, Qualität 0,85–0,92) | Abweichung B gegen A |
| --- | --- |
| Markerbild 640×400, ohne Profil und mit sRGB | identisch (0) |
| **progressives** JPEG 1920×1080 | identisch (0) |
| Foto 1920×1080 | max 5, Mittel 0,395, 33,3 % der Werte |
| Foto 3840×2160 | max 4, Mittel 0,308, 27,5 % |
| Verlauf 1920×1080 | max 5, Mittel 0,534, 43,9 % |
| große Flächen 1920×1080 | max 157, Mittel 0,731, 24,0 % (an harten Kanten) |
| stark chromatisch/strukturiert 1920×1080 | max 183, Mittel 19,887, 76,5 % |

**Ursache (nachgewiesen durch Zerlegung):**
- Der echte Importer (A) stimmt mit der ImageIO-Dekodierung bitgleich überein
  (Thumbnail-Dekodierung, Voll-Dekodierung, PNG-Rundlauf: alle 0).
- `MTKTextureLoader.newTexture(cgImage:)` mit einem **frischen** `CGImage` liefert
  dieselben Abweichungen wie der echte Upload (Differenz zum echten Upload 0),
  unabhängig von Speichermodus, Mipmaps und Nutzungsflags (jeweils getestet).
- Dasselbe `CGImage` **nach einmaligem Zeichnen** in einen Kontext liefert im
  Loader bitgleiche Werte zur ImageIO-Dekodierung.
- Schluss: Der Loader dekodiert die komprimierten Daten selbst, wenn das Bild
  noch nicht dekodiert ist. Dieser Weg weicht von ImageIO ab. Warum
  (vermutlich anderer Decoder, zum Beispiel mit anderer Chroma-Hochskalierung),
  ist **nicht belegt**; er verhält sich bei progressiven Dateien und kleinen
  Bildern anders. Die Abweichung kann vom Gerät, der macOS-Version und der
  Bildgröße abhängen. **Ein Test auf macOS 26 (VM) ist vorgemerkt.**

Folgerung: Die J1-Aussage „darstellungsgleich bei sRGB“ ist **widerlegt** für
den direkten Loader-Pfad. Der Widerspruch in J1 stammte nicht aus dem Messaufbau,
sondern aus der Reihenfolge: Mein erster Referenzlauf hatte das `CGImage` vor
dem Loader gezeichnet.

## 4. Orientierung ohne Änderung der JPEG-Datei

Testbild 640×400 mit asymmetrischen Markierungen, gleiche Pixeldaten, nur das
EXIF-Tag 1…8 unterscheidet sich.

| Prüfung | Ergebnis (alle 8 Werte) |
| --- | --- |
| echter Importer gegen die EXIF-Definition (analytisch aus den Rohpixeln) | exakt (max 0), auch die gespiegelten Werte 2, 4, 5, 7 |
| Maße des Importers | bei 5–8 400×640 (Maße getauscht), bei 1–4 640×400 |
| Laden aus der unveränderten JPEG-Datei mit `CGImageSourceCreateThumbnailAtIndex` und `kCGImageSourceCreateThumbnailWithTransform` | exakt gleich dem Importer (max 0) in allen 8 Fällen |
| bestehender Leser, Beschreibung mit **Rohmaßen** (640×400) | lädt, Textur 640×400, **Ausrichtung wird nicht angewendet** |
| bestehender Leser, Beschreibung mit **orientierten Maßen** (400×640, Tags 5–8) | **abgelehnt** (`native encoded image contract`) |

Folgerungen:
- Das Anwenden beim Laden ist mit ImageIO und überschaubaren Änderungen möglich.
  Die Beschreibung müsste Roh-Maße tragen (sonst lehnt auch der aktuelle Leser
  ab), die Textur hätte aber andere Maße als die Beschreibung. Das berührt Prüfungen
  an mehreren Stellen (`WSSNativeImageDefinition.load`, `upload`, Budget, Editor-Größe
  neuer Ebenen, Inspektor). Ich habe dies **nicht** im Produktcode ausprobiert.
- **Kompatibilität:** Wupsy 0.9.1 und alle früheren Versionen würden solche
  Dateien ohne Fehler und **falsch** darstellen (Tags 2–4 ungedreht oder
  gespiegelt, Tags 5–8 verzerrt im Quad). Eine kontrollierte Ablehnung gibt es nicht.
- Empfehlung: Rückfall auf PNG bei Ausrichtung ≠ 1 behalten (Variante C aus dem
  Auftrag). Ein späterer Ausbau (Ausrichtung beim Laden) wäre eine eigene Phase mit
  der Entscheidung, ob ältere Versionen solche Szenen falsch zeigen dürfen
  oder ob Formatversion 2 nötig wird.
- Ebenenpositionierung und Effektmasken: Transform und Masken-`uvScale` sind
  unabhängig von der Texturgröße; bei Ausrichtung 1 ändert sich nichts. Für
  Ausrichtung ≠ 1 per Rückfall ändert sich gegenüber heute ebenfalls nichts.

## 5. Farbprofile und Sonderformate

Markerbild 640×400, Vergleich mit dem echten PNG-Import (A):

| Quelle | B (JPEG direkt) | P2 (sRGB-Zeichnen, dann Loader) |
| --- | --- | --- |
| sRGB / ohne Profil | identisch | identisch |
| Display P3 | max 54, Mittel 15,3 | **identisch** |
| Adobe RGB (1998) | max 83, Mittel 12,5 | **identisch** |
| Rec. ITU-R BT.2020 | max 84, Mittel 20,5 | **identisch** |
| lineares RGB | max 77, Mittel 49,8 | **identisch** |
| Graustufen (Gamma 2.2) | Textur `r8Unorm`, nicht vergleichbar (nur Rotkanal) | **identisch** |
| CMYK | `MTKTextureLoader`: „Image decoding failed“ | **identisch** |
| Foto 1920×1080, Strukturbild | siehe Abschnitt 3 | **identisch** |

Der „JPEG ohne eingebettetes Profil“ ist hier dasselbe Ergebnis wie sRGB
(ImageIO schreibt ohne ICC-Segment ein implizites sRGB; ein ICC-Segment wurde
gezielt entfernt, Ergebnis identisch).

**Schlussfolgerung:** Eine einzige Normalisierung (ImageIO zeichnet in einen
8-Bit-sRGB-Kontext, dann Upload) macht alle Fälle bitgleich zum PNG-Import und
löst auch das Loader-Problem aus Abschnitt 3. Das ist **keine** zweite Pipeline,
sondern der vorhandene Zweig für Bilder mit Alpha, nur mit sRGB- statt
`DeviceRGB`-Kontext (für sRGB-Bilder gleiches Ergebnis). Der Loader mit
privatem Speicher (Prototyp P2) bleibt dabei erhalten; ein JPEG-spezifischer
`MTKTextureLoader`-Zweig ohne Normalisierung (Variante B) ist nur für
sRGB-Bilder ohne Anspruch auf Bitgleichheit vertretbar.

## 6. Metadaten und Datenschutz

Testdatei (synthetisch): Display P3, Ausrichtung 6, GPS-Koordinaten, Aufnahmezeit,
Geräteseriennummer, Hersteller, Modell, Künstler, IPTC, XMP, eingebettetes
Vorschaubild.

| Inhalt | Variante A (Bytes unverändert) | Variante B (`CopyImageSource`, leere Metadaten) |
| --- | --- | --- |
| EXIF (GPS, Zeit, Gerät, Seriennummer, Hersteller, Modell) | bleibt | entfernt |
| eingebettetes Vorschaubild (liegt im EXIF-Segment) | bleibt | entfernt |
| XMP, IPTC (APP13) | bleiben | entfernt |
| ICC-Profil | bleibt | bleibt (Display P3 erhalten) |
| Ausrichtung | bleibt (Tag 6) | entfernt; mit `tiff:Orientation` in den Metadaten erhalten bleibend (getestet, Tag 6) |
| komprimierte Bilddaten, Pixel | unverändert | **identisch** (Bytes ab SOS und Pixel-Hash gleich) |
| Daten hinter dem End-Marker | bleiben | **bleiben** (Testanhang war noch vorhanden) |

Zusätzlich gezeigt: Ein von Hand geschriebenes Entfernen der Segmente APP1/APP13/COM
(mit minimalem EXIF für die Ausrichtung) liefert dasselbe Ergebnis; Wupsy hat
schon einen Segmentleser in `MediaFileIntegrity`, aber kein Schreibwerkzeug. Die
Systemfunktion ist die bessere Wahl (keine eigene JPEG-Bibliothek, keine
Abhängigkeit).

**Folgerungen:**
- Variante B ist ohne Neukomprimierung machbar. Sie ist nicht mehr „bytegenau“
  gegenüber der Quelle, aber bildgleich.
- Daten hinter dem End-Marker (zum Beispiel Mehrbild-Anhänge von Smartphones,
  Gain-Maps) bleiben auch in B bestehen und können Metadaten oder
  Speicherplatz enthalten. Das Abschneiden hinter dem End-Marker wäre ein
  zusätzlicher Schritt; sein Verhalten bei echten Smartphone-Dateien ist **nicht
  geprüft** (keine echten Dateien).
- Variante A ist die einzige bytegenaue Übernahme, nimmt aber alle persönlichen
  Daten mit in jede weitergegebene Szene und in jedes Backup.
- Variante C (PNG, heutiger Zustand) enthält keine Metadaten, ist aber 3,5- bis
  5-mal größer (Abschnitt 3 der J1-Messreihe).
- Keine Produktentscheidung getroffen.

## 7. Speicher und Ladezeit mit dem echten Szenenlader

Je Fall frischer Prozess, 3 Zyklen (Laden, 1 s warten, Freigabe, 1 s warten).
Werte als Spanne der Zyklen; Footprint als Differenz zum Stand vor dem Laden,
Spitze mit 0,3-ms-Abtastung. Debug-Build, Foto-Motiv.

| Größe | Fall | Ladezeit | Spitze | stabil (1 s danach) | nach Freigabe | Metal |
| --- | --- | --- | --- | --- | --- | --- |
| 2560×1440 | A (PNG) | 57–69 ms | +177…187 MiB | +163…173 MiB | +7…8 MiB | +20 MiB |
| | B (JPEG direkt) | 25–34 ms | +179…187 | +23 | +3 | +20 |
| | P2 | 34–48 ms | +206…214 | +35…36 | +15…16 | +20 |
| 3840×2160 | A | 103–108 ms | +225…236 | +193…204 | +13…16 | +44 |
| | B | 28–50 ms | +228…237 | +48…49 | +4…5 | +44 |
| | P2 | 56–57 ms | +288…297 | +77 | +33…34 | +44 |
| 7680×4320 | A | 287–294 ms | +483…502 | +356…376 | +46…58 | +173 |
| | B | 108–112 ms | +493…504 | +184…187 | +10…13 | +173 |
| | P2 | 143–146 ms | +737…746 | +301…302 | +128…129 | +173 |

**Nachgewiesen:**
- Die Metal-Texturgröße ist in allen Fällen gleich; sie hängt nur von Breite,
  Höhe und Mipmaps ab, nicht von Dateiformat oder Dateigröße.
- Der Unterschied im Prozess-Footprint kommt nicht aus dem Texturspeicher,
  sondern aus dem Prozessheap: Der PNG-Pfad (Alpha-Zweig) hält nach dem Upload
  rund 150 MiB (4K) mehr, B nur wenig mehr als die Textur.
- Kein Wachstum über die drei Zyklen (Plateau, in A von Zyklus 1 auf 2 etwa
  +11 MiB, danach konstant). Nach der Freigabe bleibt in P2 am meisten
  zurück (33 MiB bei 4K, 128 MiB bei 8K).
- Ladezeit B etwa 2- bis 4-mal, P2 etwa 1,8- bis 2-mal kürzer als A.

**Schlussfolgerungen:**
- Ein dauerhafter Vorteil innerhalb des Testprozesses besteht für B und P2
  gegenüber A, solange die Szene geladen ist.
- Die Beobachtung passt zur früheren Feststellung in
  [STATIC-WALLPAPER-MEMORY](../STATIC-WALLPAPER-MEMORY.md), dass beim Laden eines
  Bildes mit Alphakanal der freigegebene Konvertierungspuffer als Allocator-Seiten im
  Footprint bleibt. Ich habe das hier **nicht** per `vmmap` aufgeschlüsselt; es
  ist die wahrscheinlichste, aber nicht bewiesene Erklärung. Der Speichermodus der
  Textur (privat gegen geteilt) ist **nicht** die Ursache (gleiche Metal-Größe).
- P2 hat bei 8K eine hohe Spitze (+745 MiB) und mehr zurückbehaltene Seiten
  als A. Das ist ein eigenes Optimierungspotenzial (zum Beispiel Puffer
  früher freigeben oder in Etappen zeichnen), hier nicht bearbeitet.
- Die dekodierte Budgetgrenze (Breite × Höhe × 4, 128 MiB) wird in keinem Fall
  umgangen; die Spitze liegt aber weit darüber, wie schon heute bei A.

### 7.1 Tatsächliche App (Wupsy 0.9.1, `--benchmark`)

Installierte 0.9.1-App, vorhandener isolierter Benchmark-Modus (eigene Ablage im
temporären Ordner, Mediathek unberührt), Szene mit einer Bildebene 3840×2160,
Balanced, 12 s Messzeit, 3 Läufe je Fall abwechselnd. A = PNG aus dem echten
Importer-Verfahren, B = dasselbe Foto als JPEG (3,28 MB gegen 12,15 MB). Quelle:
temporäre Szenenordner, nicht im Repository.

| Größe | A (PNG) | B (JPEG direkt, 0.9.1) |
| --- | --- | --- |
| mittlerer Footprint | 125,0 / 125,1 / 125,2 MiB | 117,1 / 117,2 / 116,6 MiB |
| Spitze | 126,9–127,2 MiB | 118,3–118,9 MiB |
| Vorbereitung | 0,30–0,33 s | 0,26–0,27 s |
| Metal-Speicher (`sceneMetalAllocatedBytes`) | 61,57 MB | 61,31 MB |
| Textur (`sceneTextureMiB`) | 43,7 MiB | 43,7 MiB |
| Wiedergabefehler | keiner | keiner |
| gerenderte Bilder, FPS | 0 (statische Szene) | 0 |
| CPU | 0,05–0,08 % eines Kerns | 0,07–0,08 % |

**Nachgewiesen:** In der echten App beträgt der Unterschied etwa 8 MiB (6,5 %)
Footprint und 0,05 s Vorbereitung bei 4K; die Läufe streuen weniger als 1 MiB.
Der Vorteil des Testprozesses aus der obigen Tabelle (rund 145 MiB bei 4K)
besteht in der App **nicht**. Vermutung (ungeprüft): Die App hält bereits die
Seiten für Konvertierungs- und Auslesepuffer getrennt (Phase G+ aus
[STATIC-WALLPAPER-MEMORY](../STATIC-WALLPAPER-MEMORY.md)) und der Testprozess
hat im Debug-Build ein anderes Allocator-Verhalten. **Schlussfolgerung:** Ein
Speichervorteil durch JPEG direkt ist in der App klein; der Hauptnutzen liegt im
Speicherplatz der Datei (66–83 %, bei Flächenmotiven keiner). Die
Testprozess-Spitzen und -Plateaus gelten nur als Vergleich der Pfade, nicht als
App-Werte.

## 8. Kompatibilität mit Wupsy 0.9.1

Methode: Der Quellstand `v0.9.1` wurde in einen eigenen Ordner exportiert,
unverändert gebaut und nur um dieselbe Testdatei ergänzt. Das ist der echte
0.9.1-Code, **nicht** die installierte App. Dasselbe Testprogramm lief
zusätzlich auf dem aktuellen Stand (identisches Ergebnis).

Testprojekt: gemischt, Ebene 1 PNG, Ebene 2 JPEG (1920×1080, Ausrichtung 1) mit
expliziter Beschreibung `encoding: "image"`.

| Schritt | 0.9.1 | aktueller Stand |
| --- | --- | --- |
| Projekt im Editor öffnen (Laden, Vorschau) | ok, JPEG-Textur vorhanden | ok |
| Mediathekvorschau rendern | ok | ok |
| Ebenenparameter ändern und speichern | ok; JPEG-Datei bleibt, byte-gleich | ok, gleich |
| erneut öffnen | ok, JPEG weiter referenziert | ok |
| Speichern unter | ok; JPEG kopiert, byte-gleich | ok, gleich |
| Kopie wieder öffnen | ok | ok |
| verwalteter Import des Projektordners | ok; JPEG byte-gleich in der Mediathek | ok, gleich |
| JPEG-Ebene durch PNG ersetzen und speichern | ok; Manifest referenziert nur noch das PNG | ok |
| Rückgängig des Ersetzens | ok; Manifest referenziert JPEG wieder | ok |

Die PNG-spezifischen Eigentumsfilter (`kind == .png`) betreffen nur Ressourcen,
die in einer Sitzung neu erzeugt wurden. Eine JPEG-Datei, die schon im
Projekt liegt, ist für sie unsichtbar und bleibt unverändert. Sie wurden
deshalb **nicht** auf die Probe gestellt; das geschieht erst, wenn ein
Editor-Import neue JPEG-Generationen erzeugt (Abschnitt 10).

**Nicht geprüft:** animierte Desktopwiedergabe und Backup/Restore mit der installierten
0.9.1-App; Ausrichtung ≠ 1 im 0.9.1-Editor (nur über den Leser: falsch, ohne
Fehler, Abschnitt 4). Der Leser ist laut `git`-Prüfung seit 0.5.0 gleich. Backup
und Restore sind pfad- und hashbasiert ohne Endungsfilter (Code gelesen,
`LibraryBackup.swift`); ein Backuptest wurde nicht gemacht.

**Empfehlung zur Formatversion:** Version 1 beibehalten. Belegt ist: der
Leser aller untersuchten Versionen akzeptiert JPEG in Beschreibungen, und das
Speichern/Kopieren/Importieren behält die Datei. Einzige Einschränkung: Ausrichtung ≠ 1
nicht als Original ablegen (Abschnitt 4).

## 9. JPEG-Integritätsprüfung

Echte `MediaFileIntegrity.isTruncated` und `MediaResourceCheck.inspectImport` gegen
den heutigen Editor-Import:

| Fall | isTruncated | inspectImport | heutiger Editor-Import |
| --- | --- | --- | --- |
| vollständig (baseline, progressiv, mit Metadaten) | vollständig | angenommen | angenommen |
| End-Marker fehlt (2 Bytes) | abgeschnitten | abgelehnt | **angenommen** |
| 10 Bytes fehlen | abgeschnitten | abgelehnt | **angenommen** |
| bei 70 % abgeschnitten | abgeschnitten | abgelehnt | **angenommen** |
| nur Kopfdaten (1500 Bytes) | abgeschnitten | abgelehnt | **angenommen** |
| nur SOI / SOI + Zufall | vollständig | abgelehnt (nicht dekodierbar) | abgelehnt |
| Längenfeld eines Segments zu groß | vollständig | abgelehnt (nicht dekodierbar) | abgelehnt |
| Daten nach dem End-Marker | vollständig | angenommen | angenommen |
| 64 Zufallsbytes in den Bilddaten, End-Marker intakt | vollständig | **angenommen** | **angenommen** |
| 20 KB Nullen in den Bilddaten, End-Marker intakt | vollständig | **angenommen** | **angenommen** |

**Folgerungen:** Der Editor-Import erkennt heute **keine** abgeschnittene Datei
(ImageIO meldet Status „vollständig“ und liefert ein Teilbild). Die vorhandene
Struktur-Prüfung erkennt alle Abschneidungen zuverlässig und lehnt die
unlesbaren Fälle über die Dekodierbarkeit ab. Ihre Grenze ist: Beschädigung
innerhalb der entropiecodierten Bilddaten bei intaktem Aufbau und End-Marker
wird weder von ihr noch von ImageIO erkannt (das Bild wird dann teilweise falsch
dekodiert). Eine vollständige Dekodierprüfung mit Fehlererkennung gibt es
bei ImageIO nicht; sie wäre nur durch einen eigenen Decoder zu erreichen und wird
nicht empfohlen. Integration: `inspectImport` im Editor-Import vor dem Kopieren
aufrufen (bereits für die Mediathek benutzt), keine zweite Implementierung nötig.

## 10. Masken und Ressourcenidentität

- Nachgewiesen im Code: Masken werden aus `WSSMaskModel` über denselben
  Konstruktor `WSSImageGeneration(bytes:width:height:)` erzeugt wie importierte
  Bilder; beide haben heute den Typ `.png`. Ein neuer Typ `jpeg` (Dateiendung
  `jpg`) würde Masken nicht verändern, weil sie weiter über den Bequemlichkeits-
  Initialisierer als PNG entstehen.
- Nachgewiesen im Code: Eigentumsfilter `kind == .png` in
  `WSSEditorDocumentState` und `WSSDirectionUndoHistory`, die Prüfung
  `kind == .png` in `installImage` und `precondition(kind == .png)` in
  `definition` müssen den neuen Typ mit aufnehmen. Ohne das würden JPEG-
  Generationen nicht als Bildressourcen behandelt (nicht im Produkt ausprobiert).
- Nachgewiesen im Code: Dieselbe Datei als Bild und als Maske ist schon heute
  nur mit **identischer** Beschreibung erlaubt; Masken verlangen
  `mipmapped: false`, Bilder normalerweise `true`. Das führt auch ohne JPEG zu
  dem Fehler „conflicting native … contracts“. Das ändert JPEG nicht.
- Eine JPEG-Datei als Maskenbeschreibung wird vom Leser decodiert (Maskenpfad
  liest Rohbytes); das wurde hier **nicht** praktisch getestet. Der
  Maskenimport des Editors akzeptiert JPEG-Quellen schon heute und speichert
  das Ergebnis immer als generiertes PNG.
- Ersetzen PNG durch JPEG und umgekehrt: PNG→JPEG ändert nur Pfad und Beschreibung
  der Ebene; JPEG→PNG ist in 0.9.1 und im aktuellen Stand erfolgreich getestet
  (Abschnitt 8). PNG→JPEG durch neue Editor-Generationen ist noch nicht getestet.
- Dateideskriptor- und Generationsarchitektur: Der Ressourcenträger behandelt Bytes
  opak (Fingerabdruck, Staging mit `O_NOFOLLOW`, Dateideskriptor nur bei
  Zugriff). Nur die Endung hängt am Typ. Keine Änderung an der Struktur nötig.

## 11. Nicht gemessen und vorgemerkt

- Animierte Szenen mit JPEG-Ebene (Effekte): FPS und GPU-Zeit nicht gemessen; der Benchmark lief nur für ein statisches 4K-Bild (Abschnitt 7.1). P2 ist in der App nicht gemessen, weil die 0.9.1-App den direkten Loader benutzt.
- macOS-26-Prüfung (VM): Loader-Abweichung aus Abschnitt 3, Orientierung,
  Farbprofile.
- Optimierter Testbuild für die Speicherwerte (hier: Debug).
- Echte Fotos (Smartphone, Kamera): Mehrbild-Anhänge, Gain-Maps, Wide-Gamut,
  Herstellerprofile.
- Backup und Restore mit gemischten Projekten.

## 12. Aktualisierte Empfehlung

Gegenüber J1 ändert sich Folgendes: Variante B aus J1 ist zu präzisieren, weil
der direkte Loader-Pfad nicht bitgleich ist.

**Empfohlene Umsetzung (klein, ohne Formatänderung):**
1. Editor-Import: JPEG unverändert als neue Generation vom Typ `jpeg`
   (`assets/editor-<UUID>.jpg`) ablegen, wenn **alle** zutreffen: Ausrichtung 1
   oder fehlend, vollständige Datei (`inspectImport`), RGB 8 Bit **oder**
   Graustufen/CMYK/Wide-Gamut (die der Leser normalisiert), innerhalb der
   bestehenden Szenenlimits. Sonst wie heute PNG (Ausrichtung ≠ 1, HEIC, TIFF,
   beschädigt: Fehlermeldung).
2. Leser: JPEG-Zweig von `upload` immer über die sRGB-Normalisierung (P2)
   statt direkt über den Loader. Ergebnis bitgleich zum heutigen Import.
   Prüfen, ob die Spitze bei 8K (Abschnitt 7) mit früherer Freigabe der Puffer
   gesenkt werden muss.
3. Metadaten: Entscheidung des Projektverantwortlichen zwischen A (Bytes
   unverändert) und B (`CopyImageSource`, bildgleich, ohne EXIF/XMP/GPS).
   Empfehlung: B, mit Ausrichtung-1-Beschränkung, ohne eigenen Code.
4. Formatversion 1 beibehalten; Dokumentation anpassen.

Alternative, falls Bitgleichheit nicht verlangt ist: JPEG nur für sRGB-Bilder
direkt über den Loader (B), mit einer sichtbaren Abweichung von höchstens 5/255 bei
Fotos; **nicht empfohlen**, weil das Ergebnis geräteabhängig sein kann und für
chromatisch starke Motive deutlich abweicht.

### Phasen (Anpassung gegenüber J1)

**Phase 1 – Leser (nur Laden).** Ziel: P2 im Leser; Graustufen und CMYK
korrekt; Maße unverändert. Komponenten: `WSSStaticResources.upload`. Risiko:
Spitzenspeicher bei 8K; Änderung betrifft alle JPEG-Szenen (auch fremde).
Tests: Pixelgleichheit gegen den PNG-Import (Matrix aus Abschnitt 5),
Budgetgrenzen, abgeschnittene Datei, Speicher-Zyklen. Manuell: Vergleich Editor,
Desktop, Vorschau. Abhängigkeit: keine. VM: Pixelvergleich auf macOS 26.

**Phase 2 – Editor-Import.** Ziel: Typ `jpeg`, Entscheidungsregel, Metadatenvariante.
Komponenten: `WSSEditorAssetKind`, `WSSImageImporter.normalize`,
`WSSAssetPublication`, `WSSEditorImageEditing`, `WSSEditorDocumentState`,
`WSSDirectionUndoHistory`, Inspektorzeile, `WSSDraftProject`. Risiko:
Eigentumsfilter, Undo, Maskengenerationen unverändert halten. Tests: Dateien
byte- bzw. bildgleich, Rückfall auf PNG, Integrität, Undo/Redo, Ersetzen PNG↔JPEG,
Speichern, Speichern unter, Wiederöffnen, Symlinks, Masken unverändert. Manuell:
Import, Ersetzen, Backup/Restore. Abhängigkeit: Phase 1.

**Phase 3 – Messung und Dokumentation.** Desktop-Benchmark (FPS, CPU), echte
Fotos nach Freigabe, VM, 0.9.1-Installation, Dokumentation
(`WSS-SCENE-FORMAT.md`, Handbuch). Abhängigkeit: Phase 2.

**Optional Phase 4 – Ausrichtung ≠ 1 als Original.** Nur nach Entscheidung zu
älteren Versionen (Abschnitt 4).

## 13. Offene Fragen

1. Soll Variante B (Metadaten verlustfrei entfernt) oder A (Bytes unverändert) gelten?
2. Darf die Ausrichtung ≠ 1 beim Rückfall auf PNG bleiben?
3. Ist der höhere Spitzenspeicher von P2 bei Bildern nahe dem Limit akzeptabel,
   oder soll er in Phase 1 reduziert werden?
4. Ursache der Loader-Abweichung (Decoder, Chroma-Hochskalierung) bleibt
   ungeklärt; sie ist für die Entscheidung nicht nötig, solange P2 benutzt wird.
5. Soll ein Benchmark mit animierter Szene (Effekte auf einer JPEG-Ebene) und mit P2 folgen, sobald P2 implementiert ist?
6. Daten hinter dem End-Marker (Smartphone-Anhänge) abschneiden?

## 14. Nicht getan

Keine Produktänderung, kein Commit, keine VM, keine animierte Szene im Benchmark,
keine optimierte Buildkonfiguration, keine `vmmap`-Aufschlüsselung, keine echten
Fotos, kein Backup-/Restore-Test, kein Test mit der installierten 0.9.1-App.

## 15. Stand nach J3

Die Variante P2 ist im Laufzeitpfad umgesetzt und mit Tests, App-Messung (statisch und
animiert) und einer Prüfung der Import-Metadaten belegt; siehe
[WSS-JPEG-RESOURCES](../WSS-JPEG-RESOURCES.md). Das Produkt hält nach dem Laden weniger Speicher
als der hier gemessene Prototyp; die Ladespitze ist unverändert hoch. Die in Abschnitt 11 noch
offene Messung animierter Szenen ist erfolgt (kein Unterschied bei FPS und CPU).
