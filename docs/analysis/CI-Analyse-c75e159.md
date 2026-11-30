# CI-Fehler c75e159: Typprüfung unter Swift 6.3.3

Stand: 30. November 2026. Korrektur umgesetzt und abgenommen.

## Befund

Der manuell gestartete CI-Lauf (macOS 26.7.2, Xcode 26.6, Swift 6.3.3, SDK 26.5)
brach beim Release-Build in `scripts/build-dmg.sh` ab. Die macOS-26-VM (macOS
26.6.2, gleiche Xcode-, Swift- und SDK-Version) zeigte mit denselben
Buildoptionen dieselben vier Fehler und dieselbe Warnung.

Nach der Korrektur des Produktcodes schlug in der VM auch der Bau der Testziele
an einer fünften Stelle fehl, die CI noch nicht erreicht hatte.

## Ursache

Swift 6.3.3 überschreitet bei diesen Ausdrücken sein Zeitlimit für die
Typprüfung: verkettete generische Sequenzen mit untypisierten Closures
(`sequence`, `lazy`, `prefix`, `map`, `AnySequence`), eine verschachtelte
Rechnung in einer Closure und eine Rechnung nur aus Literalen. Swift 6.4.2 auf
dem Mac Studio übersetzt sie. Es ist kein Fehler im Laufzeitverhalten.

## Korrektur

Nur Typangaben und typisierte Zwischenergebnisse:

| Datei | Stelle | Änderung |
|---|---|---|
| `WSSSlimeDropEvents.swift` | `flowEvents` | Sequenz in drei typisierte Schritte geteilt |
| `WSSSlimePrototype.swift` | `intervalEvents` | ebenso, Zähler ist `Int` |
| `WSSSlimePrototype.swift` | `cycles` | ebenso, Zähler ist `Double` |
| `WSSSlimeLayer.swift` | `examplePoses` | Kandidaten, Rechnung und Ergebnis typisiert |
| `WSSSlimePrototype.swift` | `fixedFrames` | `var events` zu `let events` (Compilerwarnung) |
| `WSSSlimeFlowDripTests.swift` | `testDropFallsFromEitherPathEndInTheChosenDirection` | Literalrechnung geteilt |

Die Typangaben `LazyPrefixWhileSequence` erzwingen die verzögerte Variante von
`prefix(while:)`; es entsteht kein Array.

`events` ist ein `AnyIterator` mit Referenzsemantik, `let` ändert nichts am
Ablauf.

## Nachweise

- Vorher/Nachher-Vergleich auf dem Mac Studio (Swift 6.4.2, Debug) in einer
  getrennten Kopie mit temporärem Test: Intervallereignisse, Zyklen, fallende
  Tropfen von Oberflächenfluss, Bilder mit festem Intervall und Beispielposen
  (alle Anzahlen 1, 2, 3). Beide Ausgaben (1 638 711 Zeilen) sind bytegleich,
  Gleitkommawerte der Ereignisse als Bitmuster.
- Der Vergleich lief nicht unter Swift 6.3.3, weil der alte Stand dort nicht
  übersetzbar ist.
- Ergebnisse von Release-Build und Tests siehe unten.

## Für künftige Änderungen

Ein erfolgreicher Build mit einer neueren Swift-Version belegt die
Übersetzbarkeit unter 6.3.3 nicht. Bei Sequenzketten und Literalrechnungen Typen
angeben. Die verbindliche Prüfregel vor einem vollständigen CI-Lauf steht in
[CONTRIBUTING.md](../../CONTRIBUTING.md#compiler-compatibility-check).

Mit `-warn-long-expression-type-checking=500` meldete der Testbau in der VM
weitere langsame, aber noch erfolgreiche Ausdrücke (unter anderem
`LibraryView.swift:91` mit rund 2 s, `WSSSlimePuddleField.swift:214` mit rund
1 s). Sie sind unverändert. Der Lauf brach ab, die Liste ist nicht vollständig.

## Ergebnisse

- VM, sauberer `scripts/build-app.sh` (ARM64, Release, Swift 6.3.3): erfolgreich,
  ohne Compilerfehler und ohne Compilerwarnungen in Quelldateien.
- VM, `swift build --build-tests`: erfolgreich.
- Slime- und Slime-Importtests: Mac Studio 282 bestanden; VM 282 ausgeführt,
  276 bestanden, 6 übersprungen, keine Fehler.
- Keine vollständige Testsuite, keine Leistungsmessung, kein CI-Lauf. Der
  DMG-Schritt und die übrigen Tests sind unter Swift 6.3.3 nicht ausgeführt.
