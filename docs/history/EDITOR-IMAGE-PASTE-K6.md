# Abschlussbericht K6 · Bilder aus der Zwischenablage

**Stand 11. Dezember 2026.** Implementiert und auf Apple Silicon unter macOS 27.2.1 (26B131, Swift 6.4.2) geprüft. Der Projektmaintainer hat K6 manuell geprüft und vollständig freigegeben. Bei der Fertigstellung eines komplexen Wallpapers wurden mehrere freigestellte Bildobjekte aus PhotoCraft direkt und erfolgreich eingesetzt.

## Funktion und Architektur

- **⌘V** erreicht den nativen Einfügebefehl des Editorfensters. Der sichtbare Menüeintrag **Einsetzen** beziehungsweise **Paste** befindet sich im **+**-Menü über der Ebenenliste, da Wupsy als Accessory-App keine sichtbare systemweite Bearbeiten-Leiste hat. Beide Wege verwenden denselben Editorbefehl. Text- und Zahlenfelder behalten die native Texteingabe. **Pfad einfügen** liest wie bisher JSON als Text.
- Wupsy liest die Zwischenablage bei Ausführung des Befehls. Es nimmt die erste Zwischenablageposition mit einer unterstützten Bildrepräsentation und bevorzugt darin PNG, TIFF, JPEG und HEIC in dieser Reihenfolge. Akzeptiert werden einzelne Bilder als Standardtypen der macOS-Zwischenablage. Leerer Inhalt, anstelle von Bilddaten kopierte Dateiverweise, andere Formate und beschädigte Repräsentationen führen zu einer Meldung.
- Die Daten gehen direkt in denselben ImageIO-Import wie Dateien. Dieser validiert Typ, Pixelmaße und Ressourcenbudgets. Die neue Vordergrundebene wird mittig platziert, bei Bedarf proportional auf die Leinwand eingepasst und ausgewählt. Eine bereits ausgewählte Bildebene bleibt erhalten.
- Der Editor erzeugt eine eigene unveränderliche Arbeitsressource. Undo und Redo stellen Struktur und Auswahl gemeinsam wieder her. Beim Sichern übernimmt das Wallpaper die Bilddatei als reguläres WSS-Asset. Das Bild lässt sich danach bei leerer oder geänderter Zwischenablage öffnen, sichern und wiederherstellen. Modell, WSS-Schema und Backup-Format benötigen keine Erweiterung.

## Bildqualität und Grenzen

- PNG und TIFF bleiben bei der Ablage voll aufgelöst. Die Größenanpassung im Editor betrifft nur den Transform der Bildebene. ImageIO rechnet bei Bedarf die Quellausrichtung ein, sodass sich bei einer Vierteldrehung Breite und Höhe tauschen können. Transparente und halbtransparente Bereiche bleiben sichtbar.
- Der bestehende Import schreibt PNG, TIFF, HEIC und für native Speicherung ungeeignete JPEGs als verlustfrei komprimiertes 8-Bit-sRGB-PNG. Das Quellfarbprofil wird zur Farbkonvertierung benutzt. Andere ICC-Profile, HDR, höhere Bittiefe und ein über sRGB hinausgehender Farbumfang werden bei dieser Normalisierung nicht als solche gespeichert. Geeignete JPEG-Daten bleiben nach der vorhandenen Metadatenbereinigung ohne erneute JPEG-Komprimierung gespeichert.
- Pro Bild gelten 8192 Pixel pro Achse, 32 MiPixel und 128 MiB Eingangsdaten. Pro Wallpaper gelten 128 Ebenen und das gemeinsame 128-MiB-Budget für dekodierte Bildressourcen. Der Editor begrenzt das Sitzungs-Staging auf 512 MiB. Ein Import kann während der Verarbeitung komprimierte Eingabedaten, dekodierte Pixel, die normalisierte Ressource und Vorschau-Texturen zugleich benötigen. Mehrseitige TIFFs und andere Mehrbilddaten werden abgewiesen. Eine beschädigte bevorzugte Repräsentation wird gemeldet. Wupsy versucht in diesem Fall keine weitere Repräsentation desselben Elements.

## Prüfergebnisse

| Prüfung | Beobachtung |
| --- | --- |
| ⌘V in der laufenden signierten Release-App | Das synthetische PNG mit 96 × 64 Pixeln wurde als mittige Vordergrundebene eingefügt und ausgewählt. |
| Sichtbares Menü **+ → Einsetzen** in der Release-App | TIFF mit 2560 × 1440 eingefügt. Originalpixelmaße in der Ressourcendefinition und Format PNG bestätigt. Auf der 960 × 540 großen Leinwand war der Ebenentransform 960 × 540. |
| Transparenz, Wiederholung, ausgewählte Bildebene | Raster im transparenten und halbtransparenten Bereich in Arbeitsfläche und Live-Vorschau sichtbar. Wiederholtes Einsetzen erzeugte eine zusätzliche ausgewählte Ebene. Vorhandene Bildressourcen und Ebenen blieben erhalten. |
| Undo / Redo und Wiederöffnung | In der Release-App verschwand die zuletzt eingefügte Ebene per Undo und wurde per Redo wiederhergestellt. Nach dem Sichern, Schließen und Wiederöffnen waren die beiden gesicherten Bildebenen vorhanden. |
| Backup und Wiederherstellung | Der Integrationstest schrieb ein echtes ZIP64-Backup, bereitete die Wiederherstellung vor, veröffentlichte sie in einem isolierten Stammverzeichnis und öffnete das Wallpaper erneut. Beide Bilddateien waren bytegleich. Der automatisierte Nachweis umfasst die vorbereitete und veröffentlichte Wiederherstellung. Für die Dialoge und den automatischen Neustart gibt es in diesem Bericht kein separates Prüfergebnis. |
| Text, Zahlen und Pfad-JSON | In der Release-App ersetzte Texteinsatz den Ebenennamen im Eingabefeld und setzte `37` ins Feld „Mittelpunkt X“. Der separate Pfad-Befehl übernahm synthetisches JSON in eine Musiknotenebene. |
| Ungeeignete Daten und Modellgrenzen | Leere Zwischenablage, Text, defektes PNG und 8193 Pixel Breite im Integrationstest abgewiesen. In der Release-App und im Test löste eine Szene mit 128 Ebenen die lokalisierte Ebenengrenzenmeldung aus. |
| Weitere Formate und Importvalidierung | JPEG und HEIC über private macOS-Pasteboards getestet. Bestehende Importtests decken unter anderem Alphawerte, sRGB, Orientierung, Mehrseiten-TIFF, Abmessungs- und Staging-Grenzen ab. |
| Lokale Verifikation | 31 gezielte Tests, 0 Fehler, 0 übersprungen. Vier davon sind neue K6-Tests. Der erste Lauf fand einen unvollständig aufgebauten Textfeld-Test; der korrigierte Test verwendet den vom Feld aktivierten AppKit-Feldeditor. Swift-Formatprüfung der geänderten Swift-Dateien, `git diff --check`, Bundle-Prüfung, ARM64-Prüfung, Ad-hoc-Signatur und Bundle-Lokalisierungsprüfung für Deutsch und Englisch erfolgreich. |

## Ressourcen und Artefakte

- Das große TIFF belegt rund 14,1 MiB im Testordner. Vier Byte pro Pixel entsprechen für dieses Bild 14,06 MiB pro RGBA-Puffer. Die gespeicherten synthetischen PNG-Ressourcen hatten 470 Byte und 68 598 Byte. Das vollständig signierte App-Bundle belegt rund 25,5 MiB. Frische Testmediathek rund 68 KiB, Testbilder rund 14,1 MiB.
- Zwei RSS-Stichproben des sichtbaren Release-Prozesses ergaben rund 184 MiB vor dem ersten Einsetzen und rund 292 MiB nach Einsetzen, Vorschau, Undo/Redo, Speichern und Wiederöffnen. Die Werte enthalten Renderer, Bibliothek und AppKit. Import-Spitze und K6-spezifischer Mehrverbrauch wurden nicht isoliert gemessen.
- Die Prüf-App war ein nativer ARM64-Release-Build mit Ad-hoc-Signatur, 0.9.1 (Build 6) und Deployment Target macOS 14. Deutsch und Englisch waren im Paket enthalten. Die technische Prüfserie verwendete ausschließlich synthetische Bilder.

## Erneute Funktionsprüfung

Eine isolierte Mediathek mit synthetischem Raster als Hintergrund verwenden. Ein kleines PNG mit transparenten und halbtransparenten Bereichen über **⌘V** einsetzen, danach ein größeres TIFF über **+ → Einsetzen**. Ebenenauswahl, Platzierung, Auflösung und Transparenz prüfen. Beide Bilder sichern, nach dem Leeren der Zwischenablage erneut öffnen und ein Backup in eine isolierte Mediathek zurückspielen. Text- und Zahlenfelder sowie den separaten Befehl für Pfad-JSON prüfen. Für die Fehlerfälle leere Zwischenablage, Text, defekte Bilddaten, ein Bild mit 8193 Pixeln Breite und eine Szene mit 128 Ebenen verwenden. Die synthetische technische Regression ist in [WSSEditorImagePasteTests](../../Tests/WupsyTests/WSSEditorImagePasteTests.swift) enthalten.

## Dokumentation und Git

- Deutsche und englische Editor-Anleitung sowie eingebaute Handbuchkapitel aktualisiert. Die dauerhafte Bedienungsdokumentation steht in den Editor-Anleitungen ([Deutsch](../anleitungen/EDITOR.de.md#bilder-hinzufügen-und-ersetzen), [English](../anleitungen/EDITOR.md#adding-and-replacing-images)). Der technische Vertrag steht in der [Architektur](../ARCHITECTURE.md#editor-image-clipboard).
- PROJECT.md umfasste vor K6 **440 Zeilen, 26 092 Byte** und beim ersten Prüfstand **286 Zeilen, 18 689 Byte**. Die Schlussprüfung verglich diesen Stand mit `a8ab34f`, stellte offene Prüfpunkte wieder her und sicherte Abnahmeinformationen in den zuständigen Dokumenten.
- Version 0.9.1 (Build 6). Keine VM, kein CI-Lauf, keine DMG. Die Prüf-App, lokale Protokolle und private Wallpaper gehören nicht zum Commit.
