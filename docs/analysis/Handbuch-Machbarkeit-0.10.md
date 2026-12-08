# Integriertes Handbuch – Konzept und Machbarkeit (0.10.0, Auftrag 1)

Stand: 2026-12-07. Reiner Analysebericht, nichts committet, keine Produktänderung. Der Wegwerf-Prototyp und die
Messdaten liegen nicht im Repository.

## 1. Kurzfassung

- **Empfehlung: Ansatz A, native SwiftUI-Darstellung**, gespeist vom in Foundation eingebauten Markdown-Parser
  (`AttributedString(markdown:)`, Syntax „full“, ab macOS 12). Keine neue Abhängigkeit, keine Hilfsprozesse,
  kein HTML, keine manuell gepflegten Kopien.
- Die tatsächlich verwendete Markdown-Menge ist klein und von Foundation vollständig abgedeckt (Abschnitt 2).
- Build-Integration: Symlink `Sources/Wupsy/Manual → docs/anleitungen` plus `.copy("Manual")` in `Package.swift`.
  Im Prototyp mit dem Build-System `swiftbuild` bestätigt: geänderte und neue Dateien sind nach dem nächsten
  regulären Build im Bundle.
- Ressourcen (Release-Build, macOS 27.2.1, Apple Silicon, Footprint-Messung): leeres SwiftUI-Fenster 26 MB,
  nativ 42 MB (+16 MB), WKWebView 47 MB im Prozess **plus rund 43 MB in drei WebKit-Hilfsprozessen**.
  Geschlossen bleibt das Handbuch bei A kostenlos (nichts geladen), bei B nur mit eigenem AppKit-Fenster.
- Beide Ansätze sind machbar. B liefert bessere Typografie, Textauswahl und Seitensuche, kostet aber Prozesse,
  Speicher und eine zusätzliche Angriffsfläche; A passt besser zum Wupsy-Design und zur Ressourcenpolitik.
- Zu treffende Entscheidungen: Abschnitt 9.

## 2. Bestandsaufnahme der Anleitungen

24 Dateien in `docs/anleitungen/`, zusammen 289 KB (je 12 Paare Deutsch/Englisch): allgemeine Anleitung,
Editor, elf Effekte (Flow/Strömung, Ripple/Wellen, Clouds/Wolken, Fog/Nebel, Rain/Regen, Storm/Gewitter,
Starfield/Sternenfeld, Music Notes/Musiknoten, Cursor Trail/Maustrail, Slime/Schleim). Größte Dateien:
SLIME/SCHLEIM 35–39 KB, ANLEITUNG/GUIDE 25–30 KB, EDITOR 23–28 KB. Die Überblickstabelle
„Guides for every topic“ / „Anleitungen zu jedem Thema“ in GUIDE/ANLEITUNG enthält bereits Reihenfolge,
Gruppen und Paarung. `docs/EDITOR*.md` sind reine Weiterleitungen und gehören nicht ins Handbuch.

Verwendete Markdown-Elemente (per Foundation-Parser über alle 24 Dateien ausgewertet):

| Element | Menge | Bemerkung |
| --- | --- | --- |
| Überschriften H1–H4 | 24 / 206 / 86 / 2 | Paare haben je Datei exakt gleich viele H2 und H3 |
| Absätze | 5.823 | |
| Aufzählungen, nummerierte Listen | ca. 1.650 / 2.000 Einträge | keine Verschachtelung gefunden |
| Tabellen | 140 | bis 12 Zeilen, 3–4 Spalten, Links in Zellen |
| Zitatblock | 4 (1 Stelle) | Kompatibilitätshinweis in SLIME/SCHLEIM |
| Inline: fett / Code / weicher Zeilenumbruch | 2.054 / 594 / 186 | kursiv kommt nicht vor |
| Links | 242 | 0 extern, 210 intern, 32 zu technischen Dokumenten |
| Bilder, Codeblöcke, rohes HTML, Fußnoten, Aufgabenlisten, Durchstreichen | 0 | |

Link-Analyse (Prototyp-Modus `check`): Alle 210 internen Links (Datei, `Datei#anker`, `#anker`) lösen auf,
wenn man die GitHub-Anker-Regel nachbildet (klein, Satzzeichen weg, Leerzeichen → `-`, Umlaute bleiben).
Die 32 Links auf `../effects/*`, `../ARCHITECTURE.md`, `../../WSS-*.md`, `../../BACKUP-FORMAT.md`,
`../../RESTORE-TRANSACTION.md`, `../../WIDGETS.md` zeigen auf technische Dokumente außerhalb des Handbuchs. Sie
stehen als Fußzeile („Technische Dokumentation zu …“) oder in Einzelsätzen.

Unsauberkeiten, die die Umsetzung kennen muss:
- EDITOR.md/EDITOR.de.md beginnen mit einer Sprachzeile, der H1 steht erst in Zeile 5; bei den übrigen Dateien
  steht der H1 in Zeile 1 und die Sprachlink-Zeile in Zeile 3. Titel und Sprache sollten daher nicht aus der
  Dateistruktur geraten werden (siehe Manifest, Abschnitt 6).
- Die Sprachzeile `[Deutsch](X.md)` bleibt sinnvoll: im Handbuch wird sie zum Sprachwechsel auf das Gegenstück.
- Anker sind sprachabhängig („refraction“ / „lichtbrechung“). Für spätere Kontextverweise brauchen wir
  sprachneutrale Schlüssel (Abschnitt 7).

## 3. Vergleich der Ansätze

| Kriterium | A: nativ (Foundation-Parser + SwiftUI) | B: HTML + WKWebView | C: TextKit (NSTextView) |
| --- | --- | --- | --- |
| macOS 14 | API ab 12/13 (Parser, `Grid`, `NavigationSplitView`); gebaut mit Ziel 14, auf 14 nicht ausgeführt | ebenfalls | ebenfalls (nicht gebaut) |
| Elemente der Anleitungen | alle abgedeckt, im Prototyp gerendert | alle abgedeckt, im Prototyp gerendert | `NSTextList`/`NSTextTable` vorhanden, nicht erprobt |
| Typografie, Tabellen | gut; Tabellenspalten gleich breit (nachbesserbar) | sehr gut, Spaltenbreiten automatisch | mittel, Tabellen sind Legacy-Technik |
| Textauswahl/Kopieren | je Textblock; blockübergreifend nicht geprüft | durchgehend | durchgehend |
| Suche im Dokument (Treffer markieren) | selbst zu bauen | `WKWebView.find` ab macOS 11 verfügbar | `NSTextView`-Suchleiste eingebaut |
| Barrierefreiheit | `Text`, Überschriften-Traits, Tabellen als Grid; VoiceOver-Prüfung offen | HTML-Semantik (h1–h3, table, a) von VoiceOver gut gelesen; `lang` je Dokument setzbar | gut |
| Abhängigkeiten | keine | keine (WebKit ist System) | keine |
| Hilfsprozesse | keine | WebContent, GPU, Networking | keine |
| Netzwerkzugriff | keiner möglich | nur durch CSP/Konfiguration unterbunden (Prototyp: CSP `default-src 'none'`, JS aus, nicht persistenter Speicher) | keiner |
| Schnittstelle zu Interface-Größe 100/125/150 % | SwiftUI-Skalierung wie übrige App | CSS/`pageZoom` zusätzlich anbinden | eigene Schriftgrößen |
| Erweiterbarkeit (Bilder, Code) | je Element ein View | Standard-HTML | je Element Attribut |

Weitere Varianten, bewertet aber nicht umgesetzt:
- **swift-markdown / swift-cmark** (Swift-Package, volle CommonMark-/GFM-Abdeckung): wäre eine neue externe
  Abhängigkeit und benötigt Freigabe. Bringt für die tatsächlich genutzten Elemente keinen Vorteil.
- **System-`libcmark-gfm`**: liegt als `/usr/lib/libcmark-gfm.dylib` im System, im SDK gibt es aber nur die
  `.tbd`, keine Header. Das wäre nicht unterstützte, private Schnittstelle; nicht empfohlen. Foundation nutzt
  diese Bibliothek intern und stellt sie über `AttributedString` öffentlich bereit.
- **Python-Konverter beim Build**: das Modul `markdown` ist nicht installiert (Python 3.9 des Systems); ein
  eigener Konverter wäre eine zusätzliche Schreibaufgabe. Nicht empfohlen.
- Wenn doch HTML: Es entsteht zur Laufzeit im Speicher aus demselben `AttributedString` (Prototyp, 100 Zeilen,
  46 KB für SLIME). Es gibt weder HTML-Dateien im Repository noch im Bundle.

## 4. Messungen (kurz, isoliert)

Bedingungen: Prototyp als Release-Build mit `swiftbuild`, Apple Silicon, macOS 27.2.1, ca. 7 Sekunden nach dem
Start gemessen mit `footprint`; angezeigt wird SLIME (EN, größtes Dokument); die laufende Wupsy-Produktivinstanz
und deren Mediathek wurden nicht berührt. Einzelmessungen, keine Langzeitmessung, keine Streuungsangabe.

| Variante | Prozess | Hilfsprozesse | Summe |
| --- | --- | --- | --- |
| Leeres SwiftUI-Fenster (Basis) | 26 MB | – | 26 MB |
| A nativ, alle 24 Dokumente geladen und geparst | 42 MB | – | **42 MB** |
| B WKWebView (SwiftUI-Fenster) | 47 MB | GPU 18, WebContent 20–21, Networking 4 | **ca. 90 MB** |

Weitere Werte:
- Parsen aller 24 Dateien (Kaltstart): 78–106 ms; Volltextindex (261.524 Zeichen, diakritik- und
  groß-/kleinschreibungsunabhängig): 4 ms; eine Suchanfrage über alles: ca. 4 ms. Suche ist also in beiden
  Ansätzen kein Ressourcenthema und braucht keinen Index auf Platte.
- Der native Anteil von 16 MB entsteht überwiegend durch das Laden aller Dokumente und SwiftUI-Ansichten; nur
  das aktuelle Dokument zu parsen würde ihn senken (nicht gemessen).
- **Freigabe beim Schließen:** Ein SwiftUI-`Window` hält seinen Inhalt nach dem Schließen weiter (Footprint
  unverändert, WebKit-Prozesse blieben; ein „Inhalt wegwerfen beim Schließen“ über `onReceive` griff nicht,
  weil die geschlossene Ansicht nicht mehr aktualisiert wird). Mit einem **eigenen AppKit-`NSWindow`** mit
  `NSHostingView`, dessen `contentView` beim Schließen auf `nil` gesetzt wird, endeten WebContent- und
  Networking-Prozess nach dem Schließen; der GPU-Prozess lief noch mindestens 6 Sekunden (15 MB), das System
  beendet ihn danach in der Regel selbst (nicht abgewartet). Der Hauptprozess gab nur ca. 1 MB zurück, der Heap
  bleibt bei beiden Ansätzen als Reserve des Allokators stehen. Wupsy hat für das Über-Fenster bereits ein
  AppKit-Fenster (`AboutPresentation`), das Muster ist also vorhanden.
- Nicht gemessen: Scroll-Flüssigkeit, VoiceOver, Auswirkung auf laufende Desktop-Wiedergabe (der Prototyp lief
  neben der unberührten Produktivinstanz, ohne Beobachtung oder Messung der Wiedergabe). Bei A läuft nichts außerhalb der
  Hauptschleife; bei B teilt sich der GPU-Prozess die GPU mit Metal-Wiedergabe.

## 5. Build-Integration

Vorgehen:
1. `Sources/Wupsy/Manual` als **relativer Symlink** auf `../../docs/anleitungen` im Repository.
2. `Package.swift`: `resources: [.process("Resources"), .copy("Manual")]`.
3. Zur Laufzeit liegt alles unter `Bundle.module/Manual/…` (`Wupsy_Wupsy.bundle`). `build-app.sh` kopiert das
   Bundle bereits per `rsync -a` ins App-Bundle, ohne Skriptänderung.
4. Laufzeit lädt nur, was im Manifest steht (Abschnitt 6), nie „alle Dateien im Ordner“.
5. `scripts/verify-app.py` prüft zusätzlich, dass jede Manifestdatei im Bundle liegt.

Im Prototyp belegt (`swiftbuild`, `--arch arm64`, Release): Der Symlink wird beim Kopieren aufgelöst, alle
24 Dateien landen echt im Bundle. Danach wurde eine Datei geändert und eine neue angelegt: der nächste normale
Build hat beides übernommen. Mit dem veralteten Build-System `native` liegt das Bundle an anderer Stelle
(Warnung des SwiftPM zur Abkündigung); das Projekt nutzt nur `swiftbuild`. `swift test` und CI verwenden den
gleichen Ressourcenmechanismus, also keine Sonderbehandlung. App-Größe: +289 KB, im DMG komprimiert deutlich
weniger.

Alternativen: ein `cp` im Skript `build-app.sh` (wirkt nicht in Debug-Läufen und Tests, daher nein), ein
SwiftPM-Build-Plugin (mehr Mechanik ohne Gewinn), Dateien physisch nach `Sources/` verschieben (bricht die
GitHub-Pfade und die Dokumentationsregel „eine Quelle“, daher nein). Offen für die erste Umsetzung: Prüfen,
dass ein Symlink im Git-Checkout auf dem CI-Runner unverändert funktioniert (Git unterstützt Symlinks; im
Prototyp nur lokal getestet).

## 6. Datenmodell und Manifest (wenig Pflege, neue Anleitungen einfach)

Vorschlag: eine kleine Datei `docs/anleitungen/manual.json` (nicht in GitHub sichtbar relevant, ein Eintrag je
Kapitel):

```json
{ "groups": [
  { "id": "start",   "title": {"de": "Erste Schritte", "en": "Getting started"},
    "chapters": [ { "de": "ANLEITUNG.md", "en": "GUIDE.md" } ] },
  { "id": "editor",  "title": {"de": "Editor", "en": "Editor"},
    "chapters": [ { "de": "EDITOR.de.md", "en": "EDITOR.md" } ] },
  { "id": "effects", "title": {"de": "Effekte", "en": "Effects"},
    "chapters": [ { "de": "STROEMUNG.md", "en": "FLOW.md" }, "…" ] } ] }
```

Titel der Kapitel kommen aus dem H1 der Datei (Ausnahme Editor: erstes H1 im Dokument, nicht Zeile 1),
Abschnitte aus H2/H3. Eine neue Effektanleitung = zwei Markdown-Dateien plus eine Zeile im Manifest (die
Überblickstabellen in GUIDE/ANLEITUNG werden ohnehin gepflegt). Alternativ ohne Manifest nur per Konvention
(Paar über die Sprachzeile, Reihenfolge aus der Überblickstabelle): möglich, aber Tabellenparsing ist
fragil; nicht empfohlen.

Ein **leichter Konsistenztest** (Teil der normalen Unit-Tests, ohne Rendern) fängt Pflegefehler ab:
jede Manifestdatei existiert; jede `*.md` im Ordner ist im Manifest; Paare sind symmetrisch und haben gleich
viele H2/H3 (nötig für den Sprachwechsel auf denselben Abschnitt); alle internen Links samt Ankern lösen auf;
nicht unterstützte Elemente (Bilder, Codeblöcke, rohes HTML, verschachtelte Listen) erzeugen einen Fehler,
solange der Renderer sie nicht kennt – so wächst das Handbuch nie still in unlesbare Darstellung hinein.

Linkbehandlung: interne Links (Datei, Datei#Anker, #Anker) navigieren im Handbuch; Link auf eine Datei der
anderen Sprache schaltet die Handbuchsprache um; Links auf technische Dokumente außerhalb des Manifests werden
als normaler Text ohne Link dargestellt (die Fußzeile „Technische Dokumentation …“ ließe sich dabei
komplett ausblenden); externe `http(s)`-Links gibt es derzeit keine, künftige würden im Standardbrowser
geöffnet (nie im Handbuchfenster).

## 7. Gestaltung und Bedienung

**Fenster.** Ein einziges eigenes `NSWindow` (AppKit-Besitz wie das Über-Fenster, `isReleasedWhenClosed = false`,
Inhalt wird beim Schließen freigegeben), Titel „Wupsy-Handbuch“ / „Wupsy Manual“ passend zur
Handbuchsprache, Mindestgröße ca. 760×520, Standard 1000×700, gespeicherte Fensterposition. Dunkles
Erscheinungsbild und Akzentfarbe aus `WupsyTheme`, Interface-Größe aus `WupsyAppearanceScope`. Unabhängig von
Mediathek und Editor, nicht modal. Weil Wupsy ein Menüleisten-Agent ist (`LSUIElement`), aktiviert der
Einstieg die App wie die vorhandenen Fenster.

**Seitenleiste** (`NavigationSplitView`, native `List`): Gruppen „Erste Schritte“, „Editor“, „Effekte“; jedes
Kapitel ist aufklappbar und zeigt seine H2-Abschnitte; das aktuelle Kapitel ist offen. Darüber oder darunter
kein zusätzliches Chrom. Reihenfolge aus dem Manifest.

**Lesebereich:** zentrierte Spalte, maximale Zeilenbreite ca. 760 pt, Überschriftenhierarchie, Tabellen mit
dünnen Linien und fetter Kopfzeile, Zitatblock mit Akzentbalken, Links in Akzentfarbe, Inline-Code
monospaced. Am Ende jedes Kapitels „Zurück/Weiter“ zum Nachbarkapitel (optional).

**Suche.** Position: Suchfeld in der Fenster-Toolbar (`.searchable`, ⌘F aktiv). Ergebnisse ersetzen die
Seitenleiste durch eine Trefferliste, gruppiert nach Kapitel, je Treffer Abschnittsüberschrift und Textauszug
mit hervorgehobenem Begriff; Auswahl springt zum Abschnitt. Gesucht wird in der gewählten Handbuchsprache,
diakritik- und groß-/kleinschreibungsunabhängig (Messwert: ca. 4 ms über alle Texte). Optional später:
Umschalter „Beide Sprachen“.

**Sprachumschaltung.** Segmentierte Auswahl „DE | EN“ in der Toolbar. Startwert: Sprache der App
(`Localization`); danach unabhängig und nur für diese Sitzung oder im Standardwert „Handbuchsprache“
gemerkt. Beim Wechsel bleibt die Position erhalten (gleiches Kapitel über das Manifestpaar, gleicher Abschnitt
über die Überschriften-Nummer, deshalb der Paartest). Die Oberflächentexte des Handbuchfensters (Suche, Tooltips,
Titel) folgen der Handbuchsprache; sie kommen wie alle Texte in den String-Katalog (DE+EN).

**Navigation und Verlauf.** Zurück/Vorwärts in der Toolbar und mit ⌘[ / ⌘]; Verlauf speichert Kapitel,
Abschnitt und Scrollposition. Klick in der Seitenleiste und Klick auf interne Links erzeugen Verlaufseinträge,
Sprachwechsel nicht.

**Einstieg.** (1) Eintrag „Handbuch …“ im Menüleistenmenü; (2) Hilfe-Menüeintrag mit ⌘? in den App-Befehlen
(`CommandGroup(replacing: .help)`), der heute fehlt; (3) bestehender Eintrag „Format guide“ in der
Mediathek-Seitenleiste bleibt, später ggf. mit Verweis ins Handbuch. Alle drei rufen dieselbe Funktion
`ManualWindow.show(chapter:anchor:)` auf.

**Kontextbezogene Verweise (nur konzeptionell).** `show(chapter:anchor:)` ist bereits der Einstiegspunkt. Weil
Anker sprachabhängig sind, braucht jeder spätere Verweis aus dem Editor einen sprachneutralen Schlüssel, z. B.
`editor.masks`, den das Manifest je Sprache auf Datei + Überschrift abbildet; der Konsistenztest prüft die
Auflösung. Damit können Inspector-Hilfeknöpfe später direkt ins Kapitel springen, ohne Dokumente zu ändern.

## 8. Einschränkungen und Risiken

- Textauswahl: native `Text`-Blöcke sind einzeln auswählbar, eine blockübergreifende Auswahl wurde nicht
  geprüft und ist die größte Komfortlücke gegenüber B. Seitensuche mit Treffermarkierung im Text muss bei A
  selbst gebaut werden (Trefferliste ist einfach, Markieren im Fließtext aufwendiger).
- Tabellen: `Grid` verteilt Spalten gleichmäßig; für lange Zellen (z. B. Limits-Tabellen) braucht es eine
  Breitenregel oder Mindestbreiten. Der Prototyp zeigt leichte Unregelmäßigkeit der Zeilenlinien.
- Layout-Aufwand: ca. 150 Zeilen Prototypcode decken die Elemente ab, die Feinabstimmung (Abstände, Listen mit
  mehreren Absätzen pro Eintrag, Zitatblock mit Mehrfachabsatz) ist Teil der Umsetzung.
- Foundation-Parser: bei fehlerhaftem Markdown liefert er Teilergebnisse (`returnPartiallyParsedIfPossible`);
  der Konsistenztest soll Parsefehler im Build sichtbar machen. Verhalten ist an die Systemversion gekoppelt;
  macOS 14 und 15 wurden nicht geprüft (nur Kompilierbarkeit mit Ziel 14).
- Anker-Algorithmus: nachgebildete GitHub-Regel; ändert GitHub die Regel oder wird eine Überschrift doppelt
  vergeben (GitHub hängt `-1` an), gäbe es Abweichungen. Heute alle 210 Anker eindeutig aufgelöst; der Test
  meldet doppelte Überschriften pro Datei.
- VoiceOver wurde nicht geprüft; Überschriften-Traits sind im Prototyp gesetzt, Tabellen/Links nicht beurteilt.
- Wiedergabe: Prototyp lief ohne Wupsy-Wiedergabe isoliert; Einfluss auf Desktop-Wiedergabe nicht gemessen.
  Bei A wird nur Hauptthread-Arbeit beim Öffnen/Parsen verursacht (ca. 0,1 s); Parsing sollte aus dem
  Hauptthread erfolgen.
- Symlink im Repository: Windows-Checkouts sind für Wupsy nicht relevant; CI-Verhalten ist noch nicht gezeigt.
- Wenn künftig Bilder in Anleitungen kommen, müssen Renderer und Bundle (relative Pfade, Bildbeschriftung
  DE/EN) erweitert werden; der Konsistenztest zwingt dazu.

## 9. Empfehlung und Entscheidungen

**Empfehlung A.** Gründe: keine Prozesse und kein Netzwerkpfad, Speicherbedarf rund 40 MB statt rund 90 MB,
Darstellung im Stil der übrigen Wupsy-Fenster, keine neue Abhängigkeit, die Menge der Elemente ist klein und
stabil und wird per Test festgehalten. B bleibt der Rückfall, falls die blockübergreifende Textauswahl
oder die Seitensuche mit Markierung für den Projektverantwortlichen Pflicht sind; die Datenschicht (Manifest, Parser,
Links, Suche, Fenster) ist für beide gleich, nur der Renderer unterscheidet sich.

Zu entscheiden:
1. Ansatz A (empfohlen) oder B.
2. Manifest `manual.json` (empfohlen) oder reine Konvention.
3. Links auf technische Dokumente: als Text ohne Link darstellen (empfohlen) oder Fußzeile ausblenden.
4. Muss Text blockübergreifend auswählbar/kopierbar sein? (Entscheidet A gegen B.)
5. Einstiege wie in Abschnitt 7 (Menüleistenmenü, Hilfe-Menü, ⌘?).

## 10. Vorschlag für die Aufteilung der Umsetzung

1. **Datenschicht und Build:** Symlink, `Package.swift`, Manifest, Loader, Parser nach Blöcken, Anker, Linkauflösung,
   `verify-app.py`-Prüfung, Konsistenztest (nur leichte Tests, keine vollständige Suite).
2. **Renderer:** native Ansichten für alle Elemente, Interface-Größe, Barrierefreiheit-Basis, Tabellenbreiten.
3. **Fenster und Navigation:** AppKit-Fenster mit Freigabe beim Schließen, Seitenleiste, Verlauf, Sprachwechsel,
   Einstiege, DE+EN-Strings (Lokalisierungsprüfung).
4. **Suche:** Index, Trefferliste, Sprung zum Abschnitt, Hervorhebung.
5. **Abnahme und Politur:** VoiceOver, macOS-14/15-Hinweise, Speicher bei offenem/geschlossenem Fenster messen,
   Dokumentation (PROJECT.md kompakt, FUTURE-IDEAS-Eintrag auflösen, Anleitungen und README), kein neuer Release
   ohne Auftrag.
6. **Später (eigener Auftrag):** Kontextverweise aus Editor/Inspector, ggf. Suche in beiden Sprachen.

Jeder Auftrag ist ohne Änderung an Effekten, Renderern oder Wiedergabe umsetzbar; Auftrag 1 und 3 bilden das
Gerüst, 2 und 4 können danach unabhängig folgen.
