# Synchrone Dateiprüfung beim Anwenden

Untersuchung zu Arbeitsauftrag 29 auf dem Stand `57e3f90` (macOS 27.2.1, M4 Max,
2026-12-06), abgenommen am 2026-12-06 **ohne produktive Änderung**. Messdaten,
Messkopie mit Prototypen und Testprogramme liegen außerhalb des Repositorys und
sind nicht Teil dieser Dokumentation. Kurze Einordnung in
[GIF-Wiedergabe](GIF-PLAYBACK.md#verbleibende-einschränkungen).

## Entscheidung

Die bestehende Implementierung bleibt unverändert (Variante A). Es gibt keinen
Folgeauftrag 29b oder 29c. Gründe: geringe Prüfzeiten bei Standbildern und den
untersuchten kleineren GIFs; spürbare Blockierung vor allem bei sehr großen
GIF-Dateien; die asynchrone Prüfung ist machbar, verkürzt aber die Zeit bis zur
Übernahme kaum; der Grundaufwand für Fenster- und Renderer-Erstellung bleibt;
der Prüfaufwand läge in der zentralen Wiedergabesteuerung; Funktionsstopp. Das ist
keine grundsätzliche Ablehnung einer späteren asynchronen Prüfung.

## Aktuelle Implementierung

`MediaResourceCheck.inspect` liest 24 Byte Dateikopf, nimmt bei GIF und PNG die
Abmessungen direkt aus dem Kopf, öffnet eine `CGImageSource`, prüft den Typ, zählt
bei GIFs die Frames (Grenze 20 000), liest die Eigenschaften von Bild 0 und
vergleicht mit den Ressourcengrenzen. Die Vollständigkeitsprüfung
(`MediaFileIntegrity`) läuft nur beim Import, nicht beim Anwenden.

Auf dem Main Thread läuft die Prüfung an genau einer Stelle: `Library.apply`.
Dort wird sie vor jeder Zustandsänderung ausgeführt, damit eine ungültige Auswahl
weder eine laufende Vorbereitung noch das gezeigte Bild berührt.

| Vorgang | Prüfung auf dem Main Thread |
| --- | --- |
| Manuelles Anwenden (Standbild, GIF) | ja, über `Library.apply` |
| Playlist, automatischer Wechsel und direkte Auswahl | ja, derselbe Aufruf |
| Wiederherstellung beim Start | ja, derselbe Aufruf |
| Qualitätsprofil, Wiederaufnahme, Display-Änderung | nein, kein `apply`; Decoder-Queue bzw. `ImageLoader` |
| Import, Mediathek, Vorschauen | nein, Akteure bzw. Hintergrundaufgaben |

Weitere Schritte (Öffnen der Quelle für die Wiedergabe, Dekodierung, Skalierung,
Farbumwandlung) laufen auf der seriellen Decoder-Queue des Players
(GIF) beziehungsweise im `ImageLoader`-Akteur (Standbild). Zustand, Renderer und
Fenster liegen auf dem Main Thread.

## Mehrfache Prüfung

Ein GIF wird beim Anwenden dreimal vollständig durch ImageIO gelesen: (1) in
`Library.apply` auf dem Main Thread, (2) in `GIFDecoder.read` über `inspect` auf
der Decoder-Queue, unmittelbar vor der Verwendung, (3) ebenda durch eine neu
geöffnete Quelle mit erneuter Zählung. Standbilder werden zweimal geprüft
(`apply` und `ImageLoader`), was unter 1 ms kostet. Die Prüfungen in Decoder und
Loader sind die maßgeblichen: Sie sichern gegen Änderungen der Datei zwischen
Anwenden und Verwendung. Die Prüfung in `apply` ist keine Sicherheitsgrenze,
sondern eine frühe Ablehnung. Die dritte Lesung ist nachweislich redundant.

## Messgrößen und Bedingungen

- **apply-Dauer:** Zeit des synchronen Aufrufs `library.apply` im
  Benchmark-Modus (Messkopie), erster Zugriff im frischen Prozess, Dateisystem-Cache
  warm.
- **Längste Main-Blockierung:** längste zusammenhängende Wachphase des Main
  Run Loops.
- **Eingabeverzögerung:** Messung über stellvertretende Anfragen an die Main
  Queue alle 10 ms, kein echtes Eingabeereignis.
- **Bildlücke:** größter Abstand zwischen an die Szene übergebenen Bildern, nicht
  nachgewiesen sichtbare Bildfolge.
- **Zeit bis Übernahme:** Dauer bis zum Abschluss der Anfrage mit `accepted`
  beim Ersatz eines laufenden Hintergrundbilds.

Nur synthetische Dateien, isolierte Benchmark-Bibliothek, eine Anzeige,
Hintergrundlast durch andere Prozesse (Steam lief mit), Systemcaches nicht
geleert. Kalte Zugriffe nur indikativ beobachtet.

## Messergebnisse

Reproduktion aus Auftrag 22b (GIF „full“, jedes Bild vollständig, 60 Frames,
Profil Ausgewogen; apply-Dauer, davon Prüfung 97 bis 99 %):

| Leinwand | Dateigröße | 22b | jetzt (Median) |
| --- | --- | --- | --- |
| 1920 × 1080 | 35 MiB | 30 ms | 28,6 ms |
| 3840 × 2160 | 156 MiB | 84 ms | 83,0 ms |
| 4096 × 4096 | 314 MiB | 139 ms | 136,7 ms |

**Ursache:** ImageIO liest beim ersten Zugriff auf ein GIF die gesamte
Blockstruktur der Datei, sichtbar bei `CGImageSourceGetCount`. Lässt man die
Zählung weg, fällt dieselbe Zeit beim Lesen der Eigenschaften von Bild 0 an;
eine schlankere Vorprüfung ohne ImageIO ist daher nicht möglich. Alle anderen
Teilschritte zusammen kosten beim Anwenden unter 8 ms.

**Einflussfaktoren:** Die Dauer folgt der Dateigröße und der Blockstruktur,
nicht der Auflösung allein (wiederholt gemessen 0,3 bis 0,8 ms je MiB). GIFs mit
Teilbildern („delta“) bei 3840 × 2160 und 4096 × 4096 (3 und 6 MiB) kosten
1,4 und 2,5 ms. Auch eine hohe Frame-Anzahl wirkt: ein GIF mit 20 000 Frames
(43 MiB) brauchte wiederholt 29 ms, beim Anwenden 55 ms, mehr als die
Dateigröße allein erwarten lässt. Erster Zugriff im Prozess dauert etwa das
1,3- bis 1,6-fache der Wiederholung; nach langer Pause wurden 51, 133 und 287 ms
beobachtet (nur indikativ).

**Standbilder:** 21 Dateien (PNG, JPEG, HEIC, TIFF, 480 × 270 bis 12000 × 8000)
wiederholt 0,07 bis 0,55 ms, beim ersten Zugriff in der App 3 bis 6 ms.

**Praktische Auswirkung beim Anwenden eines GIFs mit 314 MiB:** längste
Main-Blockierung bis 220 ms (ohne laufendes Bild) und 175 ms bei laufender
WSS-Szene; Eingabeverzögerung 173 beziehungsweise 166 ms; größter Abstand
übergebener Szenenbilder 196 ms. Bei 156 MiB 147 und 124 ms, 123 und 108 ms,
140 ms. Ein Ersatz durch Standbilder oder kleine GIFs liegt bei etwa 55 bis 70 ms
längster Blockierung und etwa 85 bis 90 ms Bildlücke; dieser Grundaufwand
(Fenster- und Renderer-Erstellung) ist unabhängig von der Prüfung und nicht
untersucht. Fünf schnell aufeinanderfolgende große GIF-Auswahlen blockierten
zusammen etwa 383 ms. Die 100-ms-Schwelle wurde in diesen Messungen bei erstem
Zugriff ab etwa 190 MiB überschritten, kalt schon früher; die Größenordnung
100 MiB gilt nur für diese synthetischen Dateien und ist keine allgemeine Grenze.

## Isolierte Machbarkeitsnachweise (Messkopie)

- **B, asynchrone Prüfung:** Die Prüfung läuft in einer Hintergrundaufgabe, der
  Rest von `apply` folgt nach Abschluss. Ergebnis bei 314 MiB: apply-Aufruf unter
  0,5 ms, längste Blockierung 175 → 55 ms (laufende Szene), Eingabeverzögerung
  166 → 48 ms, größter Abstand übergebener Bilder 196 → 64 ms, Zeit bis Übernahme
  nahezu unverändert (689 → 681 ms). Ungültige Datei während laufender
  Vorbereitung verdrängte diese nicht und zeigte den bisherigen Fehlerbericht.
  Anfragennummern verwarfen ältere späte Ergebnisse; Stoppen während der Prüfung
  führte zu keiner Übernahme. Speicher: kein Unterschied über der Messstreuung.
- **Geänderte Zeitpunkte:** `accepted` wird um die Prüfdauer später gemeldet; bei
  schnellen Folgen kann eine ältere, langsamere Anfrage direkt `superseded` enden,
  statt kurz `accepted` gewesen zu sein (Endzustand gleich); der Playlist-Befehl
  des manuellen Anwendens würde erst nach der Prüfung gemeldet. Diese
  Abweichungen bleiben in jeder Umsetzung zu beachten.
- **Nicht vollständig geprüft:** Löschen aus der Mediathek, Sicherung und
  Wiederherstellung, Pausen und Display-Verlust während der Prüfung, Anhäufung
  gleichzeitig laufender Prüfungen (der Prototyp startet pro Anfrage eine eigene
  Hintergrundprüfung; die serielle Decoder-Queue je Player begrenzt nur dessen
  eigene Arbeit, nicht alle Prüfungen insgesamt).
- **D, Quelle weiterverwenden:** `inspect` reicht die geprüfte `CGImageSource`
  an `GIFDecoder.read` weiter, die dritte Lesung entfällt. Zeit bis Übernahme bei
  laufender Szene 403 → 356 ms (156 MiB) und 689 → 569 ms (314 MiB), also etwa
  11 bis 17 %. Keine Verbesserung der Main-Blockierung.

## Vertragsbruch beim ersatzlosen Entfernen

Entfernt man die Prüfung in `apply` ohne Ersatz, verdrängt eine ungültige neue
Auswahl eine bereits gestartete gültige Vorbereitung (`superseded`), weil
`apply` vor der Prüfung nichts mehr unterscheidet; das bisherige Bild bleibt, die
gültige Anfrage geht verloren. Bei GIFs erscheint der Fehler zudem als
Meldungstext statt als strukturierter Fehlerbericht. Mit der Prüfung vor allen
Zustandsänderungen (heute und in Variante B) bleibt die gültige Vorbereitung
erhalten.

## Untersuchte Varianten

| Variante | Bewertung |
| --- | --- |
| A, beibehalten | gewählt. Blockierung nur bei sehr großen GIFs; keine Regression |
| B, gezielt asynchron | technisch aussichtsreich, für 0.9.1 nicht freigegeben. Kleinster Umfang einer späteren Umsetzung: nur GIF, Anfragennummer, Beenden offener Prüfungen bei Stoppen, Beenden und Wartung, Fehler unverändert als `MediaResourceError`, serielle Prüfwarteschlange mit Überspringen überholter Anfragen, Regressionstests für Reihenfolge, ungültige Datei während Vorbereitung, Stopp, Beenden, Wartung, Löschen, Playlist, Pausen, Fehlerdarstellung |
| C, gemeinsame Architektur | nicht erforderlich |
| D, Doppellesung vermeiden | mögliche spätere Verbesserung, getrennt von B, ohne Aufnahme in eine bestimmte Version. Sämtliche bestehenden Prüfungen bleiben erforderlich |
| E, Zählung beim Anwenden weglassen | verworfen, spart nichts |
| Nur Kopfprüfung beim Anwenden | verworfen, gleiche Vertragslücke wie ersatzloses Entfernen |
| Ersatzloses Entfernen | ausgeschlossen (Vertragsbruch) |

Ausgeschlossen bleiben außerdem eine dauerhafte Zwischenspeicherung von
Prüfergebnissen und jede Lockerung von Ressourcen- oder Integritätsprüfungen.

## Prüfgrenzen

Nur synthetische Dateien, keine repräsentativen Nutzungsdaten (ob sehr große
GIFs in der Praxis vorkommen, ist nicht belegt); kalte Zugriffe nur indikativ; eine
Anzeige; Hintergrundlast während der Messungen; Grundaufwand für Fenster und
Renderer nicht untersucht; Verträge des Prototyps nicht vollständig geprüft; ältere
macOS-Versionen und GitHub-Toolchain nicht geprüft; keine Testsuite ausgeführt.
Eine erneute Untersuchung ist bei konkreten Nutzerberichten oder bei gezielten
späteren GIF-Optimierungen möglich.
