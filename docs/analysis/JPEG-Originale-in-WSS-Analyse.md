# Analyse J1: Native JPEG-Unterstützung in WSS-Projekten

Stand: 2026-12-08, Basis `f52f99b`. Reiner Analyseauftrag: kein Produktcode, keine
Tests, keine Dokumentation außer diesem Bericht geändert, nichts committet. Die
Mediathek und private Wallpaper wurden nicht berührt, alle Messbilder sind
synthetisch. Die VM war nicht beteiligt; notwendige VM-Prüfungen stehen in
Abschnitt 9.

Der Bericht trennt **Befunde** (aus dem Code gelesen, nicht ausgeführt),
**Messungen** (selbst gemessen), **Schlussfolgerungen** und **offene Fragen**.

## 1. Antworten auf die zehn Fragen des Auftrags

1. **Warum wird bisher nach PNG konvertiert?** Weil der Editor alle vier
   Importformate (PNG, JPEG, HEIC, TIFF) auf eine einzige, normierte Form bringt:
   8 Bit, sRGB, Alpha, Ausrichtung eingebacken, ohne Metadaten. Technisch
   erforderlich ist das nur für HEIC/TIFF und für JPEGs mit Ausrichtung ≠ 1,
   Nicht-sRGB-Profil, Graustufen oder CMYK. Für aufrecht gespeicherte
   sRGB-JPEGs ist es eine Implementierungsentscheidung (Abschnitt 2).
2. **Wo wird PNG vorausgesetzt?** Nur im Editor-Ressourcenträger und seinen
   Prüfungen, nicht im Leser (Abschnitt 2.4).
3. **Bytegenau erhalten?** Ja, technisch möglich: Der Import liest die Bytes ohnehin
   vollständig, der Ressourcenträger schreibt beliebige Bytes unverändert. Für
   einen Teil der JPEGs ist das aber ohne weitere Maßnahmen darstellungsgleich,
   für andere nicht (Abschnitt 3.3).
4. **Orientierung und Farbprofile?** Die PNG-Konvertierung backt beides dauerhaft
   ein. Der Laufzeitpfad für JPEG tut das nicht (Abschnitt 3.3). Das ist der
   zentrale Befund.
5. **Formatänderung nötig?** Nach Code-Lage nein: Die Beschreibung
   `encoding: "image"` akzeptiert JPEG seit 0.5.0 (Abschnitt 4).
6. **Rendereränderung nötig?** Keine neue Pipeline; für Farbverwaltung und
   Graustufen wäre eine kleine Änderung im Upload-Zweig nötig (Abschnitt 6).
7. **Bestehende Projekte, ältere Versionen?** Bestehende PNG-Projekte bleiben
   unverändert. Ältere Versionen lesen nach Code-Lage JPEG-Beschreibungen,
   praktisch ungeprüft (Abschnitt 8).
8. **Backup und Restore?** Dateiendungs- und formatunabhängig über Pfade und
   SHA-256; kein Anpassungsbedarf nach Code-Lage (Abschnitt 8.2).
9. **Gemessene Ersparnis?** Je nach Inhalt 66 % bis 83 % kleinere Dateien; bei
   Bildern mit großen gleichfarbigen Flächen ist das PNG teils **kleiner** als das
   JPEG (Abschnitt 7).
10. **Reihenfolge?** Abschnitt 10.

## 2. Lebenszyklus eines importierten JPEG (Befunde)

| Schritt | Ort | PNG nötig? |
| --- | --- | --- |
| Dateiauswahl | `WSSEditorCoordinator.swift` (Panel mit `.png .jpeg .heic .tiff`) | nein |
| Lesen mit Größenlimit 128 MiB, reguläre Datei, kein Symlink, Stabilitätsprüfung | `WSSAssetIO.read` in `WSSImageImport.swift` | nein |
| Format- und Endungsprüfung (Typ per ImageIO gegen Endung, `jpg`/`jpeg` Groß-/Kleinschreibung über `lowercased()`) | `WSSImageImporter.normalize` | nein |
| Ein Bild, Maße, Limits (1…8192, 32 Mi Pixel, 128 MiB dekodiert) | `validateDimensions` | nein |
| Dekodieren mit eingebackener Ausrichtung (`…WithTransform`) | `normalize` | Normalisierung, nicht Format |
| Zeichnen in 8-Bit-sRGB-RGBA-Kontext | `normalize` | Normalisierung, nicht Format |
| PNG kodieren, Metadaten verwerfen | `normalize` | **nein**, nur Wahl |
| Temporärer Ressourcenträger, privates Verzeichnis, Dateideskriptor nur bei Zugriff, Fingerabdruck | `WSSEditorAssetGeneration` | nein, Endung aus `kind` (`png`) |
| Pfad `assets/editor-<UUID>.png`, Beschreibung `encoding: "image"`, uvScale 1, linear, clamp, mipmapped | `generation.definition`, `installImage` | Endung nur durch `kind` |
| Veröffentlichen beim Speichern | `WSSAssetPublication.install` | prüft Endung gegen `kind` |
| Wieder öffnen, Editor-Vorschau, Desktop, Mediathekvorschau | `WSSNativeImageDefinition.load` → `WSSStaticResources.upload` (auch `WSSLibraryThumbnail`) | nein, siehe 2.3 |
| Backup / Restore | `LibraryBackup.swift` (Pfade, SHA-256), `ManagedWallpaperStore` | nein |

**2.1 Das Anlegen eines Wallpapers aus einem Bild** (`WSSDraftProject.create`)
nutzt denselben Importer und denselben Ressourcenträger.

**2.2 Leser.** `WSSNativeImageDefinition.load` prüft bei `encoding: "image"`
Signatur PNG **oder** `FF D8 FF`, genau ein Bild und dass Roh-Breite/-Höhe der
Deklaration entsprechen. Das gilt unverändert in allen Tags v0.5.0 bis v0.9.1.
Die Dateiendung wird für Beschreibungen nicht geprüft; nur die alte String-Form
(`"image": "pfad.png"`) verlangt `.png`.

**2.3 Laufzeit-Upload** (`WSSStaticResources.upload`, `.encoded`-Zweig):
Dekodieren mit `CGImageSourceCreateImageAtIndex` (**ohne** EXIF-Transformation),
8 Bit je Komponente verlangt. Bilder ohne Alpha (JPEG immer) gehen direkt an
`MTKTextureLoader` (`SRGB: false`, Storage `private`, keine Farbumrechnung).
Bilder mit Alpha (heutige PNGs) werden in einen `DeviceRGB`-Kontext gezeichnet und
in eine geteilte `rgba8Unorm`-Textur kopiert. Der Pfad existiert also schon und
wird heute nur von handgebauten Szenen oder Fremdszenen mit JPEG benutzt.

**2.4 Stellen, die PNG annehmen** (nur Editor-Ressourcenträger):
`WSSEditorAssetKind` (`png`, `vectorField`, `flowRegion`; Endung am Kind),
`WSSAssetPublication.install` (Endung = Kind), `WSSEditorImageEditing.installImage`
(`kind == .png`), `WSSEditorDocumentState` und `WSSDirectionUndoHistory`
(Eigentumsfilter `kind == .png`), `WSSEditorAssetGeneration.definition`
(`precondition(kind == .png)`), Inspektorzeile „PNG · standard native sampling“
(`WSSEditorDocument.swift`, Zeile 1065). Dokumentation: `WSS-SCENE-FORMAT.md`
(Zeilen 130, 200, 222).

**2.5 Nicht destruktive Bearbeitung.** Editoroperationen auf Bildebenen ändern
Transform, Deckkraft, Effekte, Ebenenreihenfolge, Sichtbarkeit. Bildpixel werden
im Editor nie verändert; sie werden nur importiert oder ersetzt (neue Generation,
alte bleibt für Undo). Masken (`WSSMaskModel`, `WSSMaskManagement`) sind eigene,
generierte Skalar-PNGs mit eigener Beschreibung und bleiben unberührt. Sie sind
von Bildressourcen getrennt; die einzige Überschneidung ist, dass die
Beschreibung einer Maske dasselbe Schema wie ein Bild nutzt (offene Frage 3).

## 3. Messungen und Vergleich

Methode: eigenständige Swift-Skripte im Scratchpad (nicht im Repo), die
`normalize` und den Upload-Zweig aus 2.3 **nachbauen** und auf der GPU des
Entwicklungsrechners laufen lassen. Die App selbst wurde nicht gemessen.
Bilder: synthetisch, JPEG-Qualität 0,85, sRGB.

**3.1 Dateigröße, Import- und Uploadzeit.**

| Inhalt | Auflösung | JPEG | PNG heute | Ersparnis | Import | Upload JPEG / PNG |
| --- | --- | --- | --- | --- | --- | --- |
| Foto (Rauschen, Verläufe) | 1920×1080 | 842 KB | 3,38 MB | 75 % | 58 ms | 6 / 18 ms |
| | 2560×1440 | 1,47 MB | 5,76 MB | 74 % | 99 ms | 9 / 31 ms |
| | 3840×2160 | 3,28 MB | 12,15 MB | 73 % | 209 ms | 19 / 64 ms |
| weicher Verlauf | 1920×1080 | 148 KB | 878 KB | 83 % | 30 ms | 6 / 16 ms |
| | 2560×1440 | 239 KB | 1,26 MB | 81 % | 46 ms | 9 / 25 ms |
| | 3840×2160 | 434 KB | 1,94 MB | 78 % | 89 ms | 18 / 56 ms |
| stark strukturiert | 1920×1080 | 2,28 MB | 6,67 MB | 66 % | 145 ms | 7 / 32 ms |
| | 2560×1440 | 3,98 MB | 11,74 MB | 66 % | 255 ms | 12 / 59 ms |
| | 3840×2160 | 8,74 MB | 26,05 MB | 66 % | 550 ms | 24 / 124 ms |
| große Flächen | 1920×1080 | 59,6 KB | 43,0 KB | **−39 %** | 20 ms | 9 / 9 ms |
| | 2560×1440 | 62,8 KB | 68,8 KB | 9 % | 29 ms | 12 / 7 ms |
| | 3840×2160 | 156 KB | 154,5 KB | −1 % | 65 ms | 19 / 16 ms |

Größere Bilder aus der ersten Messreihe (Rauschfoto, q 0,80 / 0,95): 7680×4320
(innerhalb der Szenenlimits) 9,8 / 13,1 MB gegen 47,4 / 46,2 MB, also 3,5- bis
4,9-fach.

**Schlussfolgerung:** Nutzen nur bei fotoartigen und weichen Inhalten; bei
Flächenmotiven kann das PNG kleiner sein. Echte Fotos lassen sich nicht mit
privaten Bildern prüfen; die Zahlen sind Größenordnungen.

**3.2 Arbeitsspeicher (Footprint des Messprozesses, inkl. Mipmaps).** 3840×2160:
JPEG-Pfad +48 MB nach Upload (Spitze +236 MB), PNG-Pfad +223 MB (Spitze +223 MB).
7680×4320: +184 MB (Spitze +508 MB) gegen +459 MB (Spitze +459 MB). Bei
JPEG liegt die Textur im privaten Speicher, beim PNG zusätzlich eine geteilte
Kopie. **Ausdrücklich keine Aussage zur Texturgröße aus der Dateigröße:** Die
Textur ist in beiden Fällen Breite × Höhe × 4 Byte plus Mipmaps; der Unterschied
kommt aus dem Speichermodus, nicht aus der Dateigröße. Der Wert nach dem
PNG-Upload kann noch nicht freigegebene Malloc-Seiten enthalten; nicht getrennt
geprüft. Die dekodierte Budgetrechnung (Breite × Höhe × 4 je Bild, 128 MiB) ist
formatunabhängig und bleibt gültig, eine kleine JPEG-Datei umgeht sie nicht.

**3.3 Orientierung, Farbe, Bildtypen (JPEG-Pfad gegen heutigen PNG-Pfad).**

| Fall | Ergebnis |
| --- | --- |
| sRGB 1200×800 | identisch |
| Display P3 | Mittel 9,5, max 77 (von 255), 62 % der Werte um mehr als 2 |
| EXIF 3 (180°) | Bild steht Kopf (Mittel 94) |
| EXIF 6 (90°) | Texturmaße 1200×800 statt 800×1200: gedreht, falsches Seitenverhältnis |
| Graustufen | Textur `r8Unorm`: nur der Rotkanal trägt den Wert |
| CMYK | `MTKTextureLoader` meldet „Image decoding failed“ |
| progressiv | lädt fehlerfrei |
| abgeschnitten (600 KB von 841 KB) | ImageIO liefert ein Teilbild **ohne Fehler**, Status `complete` |
| Spiegelung (EXIF 2/4/5/7) | nicht eigens gemessen; gleiche Ursache wie 3 und 6 |

Der letzte Punkt ist auch für den heutigen Importer relevant: Seine Prüfung
`CGImageSourceGetStatus == .statusComplete` erkennt ein abgeschnittenes JPEG
nicht. Das Bibliotheksimport-Werkzeug `MediaFileIntegrity.isTruncated` (JPEG:
Segmente bis zum End-Marker) existiert, wird vom Editor-Import aber nicht
verwendet.

**3.4 Ungeklärte Abweichung der Pixelwerte (in [J2](JPEG-Originale-in-WSS-Analyse-J2.md) geklärt: Ursache ist der Eigen-Decoder von `MTKTextureLoader`; die Aussage „darstellungsgleich bei sRGB“ gilt für den direkten Loader-Pfad nicht).** Der erste Messaufbau zeigte für
sRGB-JPEGs zwischen JPEG-Pfad und PNG-Pfad kleine Abweichungen (Foto: Mittel
0,3–0,4, max 4–5; extrem chroma-reiches Strukturbild: Mittel 19, max 190). Ein
zweiter, unabhängiger Aufbau fand **keine** Abweichung: Vollständige Dekodierung,
Thumbnail-Dekodierung (mit und ohne Datenquelle), `MTKTextureLoader`-Textur und
PNG-Rundlauf stimmen dort bitgleich überein. Die Ursache der Abweichung im ersten
Aufbau ist nicht geklärt, ein Fehler im Messaufbau ist nicht ausgeschlossen. Die
Aussage „darstellungsgleich bei sRGB“ ist deshalb bis zu einem Test mit dem echten
Code **nicht belegt** (offene Frage 1).

## 4. WSS-Format und Ressourcenreferenzen

- **Formatversion:** `version == 1`, strikt (`WSSSceneDocumentV1.supportedVersion`).
- **Manifeststruktur:** Die explizite Bildbeschreibung (`asset, encoding, width,
  height, uvScale, filter, edge, mipmapped`) trägt kein Format-Feld; `encoding`
  ist `rgba8` oder `image`. Ein JPEG braucht keine neue Struktur.
- **Endungen:** In Beschreibungen nicht geprüft; Editor schreibt `.png` nur weil
  `kind == .png` die Endung vorgibt. Neu würde `.jpg` (oder `.jpeg`) ergänzt.
- **Typerkennung am Inhalt:** Signatur PNG oder `FF D8 FF` plus ImageIO-Maße.
- **Prüfsummen:** `WSSContentFingerprint` und `WSSProjectDiskBasis` sind
  formatneutral.
- **Limits:** 8192 je Seite, 32 Mi Pixel, Lesen 128 MiB, 128 MiB dekodiert,
  Stagingbudget 512 MiB. Keine ist PNG-spezifisch. Die weiteren Limits aus
  Auftrag 17a (150 Mio. Pixel / 32.768) gelten für normale Bibliotheksbilder und
  nicht für Bilder **in** Szenen; ein 8000×6000-JPEG (48 MP) bleibt als
  Szenenbild abgelehnt. Keine Limitänderung vorgeschlagen.
- **Import fremder Szenen:** `ManagedWallpaperStore` kopiert nur referenzierte
  Pfade, ohne Endungsfilter (Code gelesen).

**Schlussfolgerung zur Formatversion:** Keine Strukturänderung erforderlich.
Eine Version 2 wäre nur nötig, wenn ältere Versionen JPEG-Szenen kontrolliert
ablehnen **sollen**; das ist eine Produktentscheidung, keine technische
Notwendigkeit (offene Frage 4).

## 5. Erhalt der Originaldateien

| Aspekt | Befund |
| --- | --- |
| `.jpg` / `.jpeg`, Groß-/Kleinschreibung | Importer normalisiert die Endung; neuer Pfad mit fester Endung `.jpg` unabhängig von der Quelle |
| Typ unabhängig von Endung | Typprüfung per ImageIO gegen Endung besteht bereits, Abweichung → `unsupported` |
| Progressiv | lädt fehlerfrei (3.3) |
| EXIF und GPS | bleiben im Original erhalten; PNG hat heute keine Metadaten. Datenschutzaspekt beim Weitergeben; verlustfreies Entfernen ohne Neukodierung nicht untersucht |
| Eingebettetes ICC-Profil | bleibt erhalten, wird aber vom Laufzeitpfad **nicht** angewendet (3.3) |
| Orientierung ≠ 1 | Konflikt mit Rohmaßprüfung und Darstellung (3.3) |
| Beschädigt / abgeschnitten | Laufzeit akzeptiert Teilbilder; Prüfung muss beim Import erfolgen (`isTruncated` wäre wiederverwendbar) |
| Graustufen, CMYK | fehlerhaft bzw. Ladefehler (3.3) |

Die PNG-Konvertierung leistet neben der Formatumwandlung also vier
Normalisierungen: Ausrichtung, Farbraum sRGB, 8-Bit-RGBA-Layout, Entfernen von
Metadaten. Verlustfreie Lösungen für alle bis auf Ausrichtung gibt es im
Laufzeitpfad (Farbumrechnung, Graustufen zu RGBA). Für Ausrichtung ≠ 1 gibt es
ohne verlustfreie JPEG-Transformation keine Lösung, die das Original
bytegleich lässt; hier bleibt der Rückfall auf PNG. Keine erneute
JPEG-Komprimierung ist vorgesehen.

## 6. Renderer

Kein eigener Renderpfad nötig; `WSSStaticResources.upload` ist der gemeinsame
Pfad für Editor, Desktop und Mediathekvorschau (`WSSLibraryThumbnail`). Erforderlich wären:
(a) Farbumrechnung nach sRGB für JPEGs mit Nicht-sRGB-Profil, (b) RGBA statt
`r8Unorm` für Graustufen, (c) optional: Ausrichtung gar nicht erst zulassen
(Rückfall). Der direkte `MTKTextureLoader`-Zweig lädt bisher ohne Umrechnung; für
(a) und (b) müsste dieser Zweig bei JPEG durch den vorhandenen Zeichenzweig
ersetzt werden, womit der Speichervorteil aus 3.2 für diese Bilder entfällt.
Effektmasken und Brechung: Masken haben eigene Beschreibungen mit eigenem
`uvScale`; das Seitenverhältnis des Bildes ändert sich bei Ausrichtung 1
nicht. Ob die Lichtbrechung von der Bildherkunft abhängt, wurde nicht
eigens geprüft, nach Code-Lage verarbeitet sie die komponierte Szene.

## 7. Backup, Wiederherstellung, Kompatibilität (Code gelesen, nicht getestet)

**7.1 Neue Version öffnet bisherige Projekte:** Bestehende PNG-Pfade bleiben
unverändert; es gibt keine automatische Konvertierung.
**7.2 Backup und Restore:** `LibraryBackup.swift` sammelt Szenendateien über
`basis.assets` und prüft Größe und SHA-256 je Pfad ohne Endungsfilter;
Wiederherstellung validiert über denselben Szenenleser. Keine Änderung am
Backupformat oder an der Restore-Transaktion nötig; kleinere Projekte bedeuten
kleinere Backups.
**7.3 Ältere Versionen:** Der Leser von v0.5.0 bis v0.9.1 akzeptiert JPEG in
Beschreibungen (Code, Abschnitt 2.2) und rendert über denselben Pfad, also mit
denselben Einschränkungen aus 3.3. Praktisch nicht getestet, insbesondere nicht,
ob ihr Editor ein `.jpg`-Asset beim Speichern behält. Eine Rückwärtskompatibilität
wird deshalb **nicht** behauptet.
**7.4 Gemischte Projekte:** Pro Ebene eigene Beschreibung; nach Code-Lage kein
Konflikt. Einzige Einschränkung: gleicher Asset-Pfad mit widersprüchlichen
Beschreibungen ist schon heute verboten.

## 8. Varianten

- **A. Original nur bei „sicheren“ JPEGs** (RGB 8 Bit, sRGB oder ohne Profil,
  Ausrichtung 1, vollständig, im Limit), sonst PNG. Kleinster Eingriff, kein
  Renderänderung. Nachteil: Wide-Gamut-Fotos (häufig) bekommen keinen Gewinn.
- **B. Wie A, plus Farbumrechnung beim Laden** (Abschnitt 6). Wide-Gamut-JPEGs
  bleiben Originale; Anzeige wie heute. Berührt den Laufzeitpfad für alle
  JPEG-Beschreibungen. **Empfohlen.**
- **C. Größenregel zusätzlich:** Original nur ablegen, wenn es kleiner als das
  erzeugte PNG wäre (Flächenmotive, 3.1). Entscheidung: bytegleiches Original
  immer oder kleinste Datei?
- **D. Nichts tun.** Kein Risiko, Szenen bleiben groß.

HEIC und TIFF bleiben PNG: Der Leser kennt nur PNG und JPEG-Signaturen.

## 9. Offene Fragen und vorzumerkende Prüfungen

1. **Pixelgleichheit sRGB:** Abweichung aus 3.4 klären (Test mit echtem Code).
2. **P3-Umrechnung:** Akzeptabel, dass solche Bilder im Speicher wieder eine
   Kopie erzeugen?
3. **Masken:** Verhalten, wenn ein JPEG-Asset zugleich als Maske beschrieben ist,
   nicht geprüft; Ersetzen mit Endungswechsel nicht geprüft.
4. **Metadaten (EXIF/GPS):** Behalten, oder Original verbieten, wenn GPS enthalten?
   Hinweis in der Benutzeroberfläche?
5. **Ältere Versionen:** Kontrolliert ablehnen (Version 2) oder gelesen lassen?
   Praktischer Test mit altem Build nötig.
6. **Echte Fotos:** Größenfaktoren stammen von synthetischen Bildern.
7. **Speicher in der App:** Messung wie in den 0.9.1-Speicheranalysen steht aus.
8. **Vormerken für die VM** (später, VM jetzt nicht verfügbar): Szene mit
   JPEG-Ebene öffnen, Desktop-Wiedergabe, macOS-26-Verhalten von ImageIO und
   `MTKTextureLoader` bei JPEG (Farbe, Ausrichtung), Backup und Restore mit
   gemischtem Projekt.

## 10. Empfohlene Reihenfolge (Phasen)

**Phase 1 – Klärung und Test ohne Produktänderung.** Ziel: Fragen 1, 3, 5 und 7
beantworten. Komponenten: nur Testprogramm. Risiko: gering. Tests: Pixelvergleich
mit dem echten `upload`-Code, alter Build lädt/speichert JPEG-Szene.
Manuell: Sichtprüfung eines JPEG-Szenenprojekts. Abhängigkeiten: keine.

**Phase 2 – Rendererpfad (nur Laden, kein Import).** Ziel: JPEG-Beschreibungen
mit Nicht-sRGB-Profil und Graustufen korrekt darstellen, Ausrichtung ≠ 1 kontrolliert
ablehnen. Komponenten: `WSSStaticResources.upload`,
`WSSNativeImageDefinition.load`. Risiko: Darstellung bestehender Fremdszenen
ändert sich minimal. Tests: Matrix aus 3.3 (sRGB, P3, Gray, CMYK, Orientierung,
progressiv, abgeschnitten), Budgetgrenzen. Manuell: Vergleich Editor, Desktop,
Mediathekvorschau. Abhängigkeit: Phase 1.

**Phase 3 – Editor-Import mit Original.** Ziel: Sichere JPEGs unverändert
übernehmen (Variante B, optional C). Komponenten: `WSSEditorAssetKind`
(`.jpeg`), `WSSImageImporter.normalize`, `WSSAssetPublication`,
`WSSEditorImageEditing`, `WSSEditorDocumentState`, `WSSDirectionUndoHistory`,
Inspektorzeile, `WSSDraftProject`. Risiko: Eigentumsregeln der Ressourcenträger
und die frühere Dateideskriptor-Problematik; Undo, Ersetzen, Speichern unter.
Tests: Bytegleichheit, Endungsfälle, Rückfall auf PNG, Integrität
(abgeschnitten via `isTruncated`), Budget, Undo/Redo, Speichern/Speichern unter,
Wiederöffnen, Symlinks, gemischte Projekte. Manuell: Import, Ersetzen, Backup
und Restore. Abhängigkeit: Phase 2.

**Phase 4 – Dokumentation und Kompatibilitätsentscheidung.** `WSS-SCENE-FORMAT.md`,
Handbuch, `PROJECT.md`; Hinweis zu älteren Versionen und Metadaten. VM-Prüfungen
aus Abschnitt 9. Abhängigkeit: Phase 3.

## 11. Nicht getan

Keine Implementierung, keine Tests im Repo, keine Messung in der laufenden App,
kein Test mit älteren Builds, keine Prüfung von Spiegelungs-EXIF-Werten, kein
Vergleich vollständiger WSS-Projekte, keine Änderung an `PROJECT.md` oder
`docs/FUTURE-IDEAS.md`.
