# JPEG-Bildressourcen in WSS-Projekten (0.10.0, Auftrag J3)

Stand: J3 (Dekodierung und Renderer-Kompatibilität). Der Editor-Import erzeugt weiterhin
nur PNG-Ressourcen; dieser Auftrag betrifft das **Lesen und Darstellen** von JPEG-Ressourcen,
die bereits in einem Projekt liegen. Grundlagen: [J1](analysis/JPEG-Originale-in-WSS-Analyse.md),
[J2](analysis/JPEG-Originale-in-WSS-Analyse-J2.md).

## Verhalten

- Format: WSS-Version 1 unverändert, keine neuen Manifestfelder. Der Bilddeskriptor
  (`encoding: "image"`) nimmt wie bisher PNG oder JPEG an; Breite und Höhe müssen den rohen
  Pixelmaßen entsprechen.
- Eine JPEG-Datei (Dateikopf `FF D8 FF`) wird in `WSSStaticResources.uploadJPEG` **einmal beim
  Aufbau der Ressource** über ImageIO in einen 8-Bit-sRGB-Bitmap-Kontext gezeichnet
  (`noneSkipLast`, dasselbe Verfahren wie die PNG-Normalisierung des Editors). Danach erzeugt
  der bestehende `MTKTextureLoader`-Pfad die private, gemipmappte Textur. Das dekodierte Bild
  wird vor dem Loader freigegeben. Pro Bild wird nichts erneut dekodiert oder umgerechnet.
- PNG-Pfade (mit und ohne Alphakanal), Effektmasken und alle anderen Renderpfade bleiben
  unverändert. Keine eigene JPEG-Renderpipeline.
- Vorher lud der Loader JPEG direkt mit eigenem Decoder; das wich bei Kanten und Farbprofilen
  vom Editor-Import ab (J2). Jetzt ist das Ergebnis **bitgleich** zu `WSSImageImporter.normalize`
  mit anschließendem PNG-Laden.
- Orientierung unverändert: EXIF-Drehung und -Spiegelung werden beim Laden weiterhin **nicht**
  angewendet (rohe Maße, unrotierte Pixel). Das ist das Verhalten von 0.9.1 und
  wird durch einen Test festgehalten. Der spätere Editor-Import soll solche Dateien weiter über die PNG-
  Normalisierung leiten (die wendet die Drehung an).
- Integrität unverändert: Das Lesen akzeptiert dieselben Dateien wie zuvor. Nicht dekodierbare
  Dateien und abweichende Deklarationen (Breite, Höhe) werden abgelehnt. Abgeschnittene
  JPEG-Dateien (auch ohne Endmarker) werden wie im Ausgangsstand angenommen und von ImageIO
  teilweise dekodiert; das gilt gleichermaßen für den Editor-Import (J2, Abschnitt Integrität).
  Ressourcenlimits (Dateigröße, 8192 Pixel je Seite, 32 Mi Pixel, 128 MiB dekodiert) gelten
  unverändert, bezogen auf die Pixelmaße, nicht auf die Dateigröße.
- Graustufen-JPEG und CMYK-JPEG liefern jetzt RGBA-Texturen (vorher R8-Textur beziehungsweise
  Ladefehler des Loaders).

## Tests

`WSSJPEGUploadTests` (13 mit `WSSImportMetadataTests`): Pixelvergleich JPEG gegen Editor-PNG-
Import für acht Profile (sRGB, ohne Profil, Display P3, Adobe RGB, Rec. 2020, Linear sRGB,
Graustufen, CMYK) mal sechs Inhalte (Foto, feine Streifen, harte Kanten und Ecken,
stark gesättigt, Verlauf, Fläche mit Detail), progressiv und ungerade Größen (bitgleich), Alpha
und Deckkraft, gemischte PNG/JPEG-Szenen, mehrere JPEG-Ebenen, Effektkette und Slime-Lichtbrechung
gegenüber PNG, unveränderte PNG-Pfade (Speichermodus, Pixelwerte), Orientierung, Fehlerfälle,
Pixelbudget, wiederholtes Laden und Freigeben. Ohne die Änderung schlagen 30 der 48
Matrixfälle, der gemischte Test und der Graustufen-/CMYK-Test fehl (geprüft); Deckkraft, Effekt und
Lichtbrechung stimmten schon vorher überein, sind aber als Regressionsschutz abgesichert.

## Speicher (Testprozess, Debug, je 3 Zyklen, Differenz zum Stand vor dem Laden)

| Größe | Fall | Ladezeit | Spitze | stabil | nach Freigabe |
| --- | --- | --- | --- | --- | --- |
| 2560×1440 | PNG | 58–65 ms | +177…187 MiB | +163…173 | +7…8 |
| | JPEG (J3) | 31–41 ms | +207…216 | +23…24 | +3 |
| 3840×2160 | PNG | 99–101 ms | +224…236 | +193…204 | +13…16 |
| | JPEG (J3) | 45–51 ms | +291…300 | +48…49 | +4…5 |
| 7680×4320 | PNG | 281–297 ms | +482…502 | +356…375 | +46…58 |
| | JPEG (J3) | 137–147 ms | +747…758 | +185…187 | +11…14 |

Die **Spitze beim Laden** liegt für JPEG höher als für PNG (bei 8K rund 250 MiB), der dauerhafte
Bedarf und der Rest nach der Freigabe sind niedriger. Der Prototyp P2 aus J2 hielt nach dem Laden
+77 (4K) beziehungsweise +301 MiB (8K) und behielt +33 beziehungsweise +128 MiB nach der
Freigabe; das Produkt gibt das dekodierte Bild vor dem Loader frei und liegt nach dem Laden auf dem Niveau des
direkten Ladens aus 0.9.1. Die verbleibende Spitze entsteht, weil Zeichenpuffer, dekodiertes Bild
und Loader-Kopie kurz zugleich existieren; sie zu senken erfordert einen anderen Ladeweg
(Versuch mit Puffer und Blit: Spitze +447 MiB bei 8K, dafür höherer stabiler Wert, nicht
übernommen, abweichender Textur-Pfad). Entscheidung: nicht übernommen.

### Mehrere große JPEG-Ebenen (J3a)

Szene mit n gleich großen JPEG-Ebenen (eigene Assets), Testprozess Debug, Spitze und danach:

| Ebenen | 2560×1440 Spitze / danach | 3840×2160 Spitze / danach |
| --- | --- | --- |
| 1 | +207 / +23 MiB | +290 / +47 |
| 2 | +236 / +44 | +342 / +91 |
| 3 | +279 / +64 | +386 / +135 |

Die Spitze wächst je zusätzlicher Ebene nur um den bleibenden Bedarf einer Ebene (etwa 44 bis
52 MiB bei 4K), nicht um die volle Ladespitze (etwa 250 MiB). Dekodier- und Konvertierungspuffer
werden also nacheinander freigegeben und überlagern sich nicht; nach der Freigabe der Szene
bleiben +3 MiB. Keine Änderung nötig. Die kurze Ladespitze einer einzelnen großen JPEG-Ressource
(bei 8K rund 250 MiB über PNG) ist akzeptiert; der Puffer-/Blit-Pfad wird nicht übernommen. Alle
Werte dieses Abschnitts stammen aus dem Debug-Testprozess und gelten nicht als Werte der
Release-App (dort wurden nur 4K-Szenen über den Benchmark gemessen, siehe unten).

## Messung mit der App (ARM64 Release, `--benchmark`, Balanced, 12 s, 4K-Foto, 3 Läufe)

Ausgangsstand ist ein Build von `f52f99b`. A = PNG, B = JPEG direkt (Ausgangsstand),
C = JPEG mit P2 (J3).

| Größe | Statisch A (Ausgang) | Statisch B (Ausgang) | Statisch A (J3) | Statisch C (J3) |
| --- | --- | --- | --- | --- |
| mittlerer Footprint, MiB | 125,7–126,1 | 117,4–118,1 | 125,8–127,5 | 118,5–119,1 |
| Spitze, MiB | 127,7–127,9 | 119,4–119,8 | 128,8–129,3 | 120,7–120,9 |
| Vorbereitung, s | 0,21 | 0,10–0,11 | 0,20–0,22 | 0,21 |
| Metal-Speicher, MB | 61,57 | 61,31 | 61,57 | 61,31 |
| Footprint pausiert, MiB | 123,1–123,2 | 114,6–114,9 | 124,2–124,7 | 115,7–116,1 |

| Größe | Animiert A (Ausgang) | Animiert B (Ausgang) | Animiert A (J3) | Animiert C (J3) |
| --- | --- | --- | --- | --- |
| mittlerer Footprint, MiB | 381,3–382,0 | 373,4–374,8 | 382,8–385,2 | 374,0–377,4 |
| präsentierte FPS (Ziel 30) | 29,95–30,06 | 29,95–30,01 | 29,95–30,04 | 29,96–30,06 |
| CPU, % eines Kerns | 4,9–6,0 | 4,6–5,7 | 4,9–6,0 | 4,7–5,9 |
| GPU je Bild, ms | 0,40–0,49 | 0,33–0,38 | 0,38–0,49 | 0,34–0,39 |
| Metal-Speicher, MB | 111,3 | 111,3 | 111,3 | 111,3 |

Animierte Szene: Bild mit Wellen-Effekt und Slime-Pfütze mit Lichtbrechung. Alle Läufe ohne
Wiedergabefehler, Ressourcen nach dem Stoppen freigegeben (`stoppedResourcesReleased`).

Bewertung: JPEG (C) spart gegenüber PNG etwa 8 MiB (rund 6,5 %) im statischen und etwa
8 bis 10 MiB im animierten 4K-Fall. Gegenüber dem Ausgangsstand B kostet P2 etwa 1 MiB
mehr und die Vorbereitung dauert bei 4K etwa 0,1 s länger (gleich lang wie bei PNG). FPS und CPU
unterscheiden sich nicht. Die Unterschiede der PNG-Läufe zwischen Ausgangsstand und J3 (bis etwa
1,5 MiB) liegen im Streubereich: Ein baugleiches App-Bundle ergab in getrennten Läufen 125,8 bis
127,5 MiB; der PNG-Pfad ist unverändert. Eine zunächst eingesetzte Typabfrage
(`CGImageSourceGetType`) auf dem PNG-Pfad wurde durch die Dateikopfprüfung ersetzt.

## Metadaten des Editor-Imports (Vorbereitung der Bereinigung)

`WSSImportMetadataTests`: synthetische PNG-, JPEG-, TIFF- und HEIC-Quellen mit EXIF (Aufnahmezeit,
Benutzerkommentar, Objektiv), GPS, TIFF (Hersteller, Modell, Künstler, Software, Beschreibung),
IPTC, PNG-Textfeldern, XMP, eingebetteter Vorschau und Orientierung 6 durchlaufen den
bestehenden Import. Ergebnis: In der gespeicherten PNG-Datei sind keine dieser Daten mehr
enthalten (weder in den Eigenschaften noch als Zeichenfolge in der Datei); es bleiben nur
technische Angaben (Farbraum, Pixelmaße, eine kleine technische Exif-Angabe von ImageIO). Die Orientierung
ist in die Pixel eingerechnet. Der bisherige Import entfernt personenbezogene Metadaten also
bereits zuverlässig; nichts davon ist für den nächsten Abschnitt zu ändern, nur abzusichern
(erledigt). Offen für den Editor-Import bleiben: JPEG-Weitergabe ohne erneute Kompression
(Metadaten verlustfrei entfernen, `tiff:Orientation` behandeln) und Daten hinter dem
JPEG-Endmarker (J2).

## VM (macOS 26.6.2, Swift 6.3.3)

Testbuild einschließlich Testtargets, 185 gezielte Tests ohne Fehler (3 vorhandene Tests
übersprungen, weil sie Umgebungsvariablen verlangen): `WSSJPEGUploadTests` mit der vollständigen
Pixelmatrix (bitgleich, auch auf der virtuellen GPU), `WSSImportMetadataTests`, `WSSStaticTests`,
`WSSImageImportTests`, Masken, Effektplan, Slime-Lichtbrechung, Bildersetzen, Mediathekvorschau.
Formatcheck mit der VM-Toolchain sauber; ARM64-App gebaut und mit `verify-app.py` verifiziert.
Metal-Präsentation und Wiedergabe-FPS sind in der VM nicht nachweisbar und nicht Teil der Prüfung.

## Manuelle Sichtprüfung

Die Geschäftsleitung hat die Testprojekte am 2026-12-08 auf dem Mac geprüft: keine
auffälligen Farbabweichungen.

## Offen

- Echte Fotos, optimierter Testbuild und Backup/Restore mit JPEG-Ressourcen nicht geprüft.
- Editor-Import nativer JPEG-Generationen, Metadatenentfernung ohne Neukodierung: nächster
  Abschnitt.
