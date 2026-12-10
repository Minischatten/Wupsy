# Blasen: Editorintegration (B4)

Stand 2026-12-09, nicht committet. Vertrag: [BUBBLES.md](../effects/BUBBLES.md#editor); Anleitungen:
[Blasen](../anleitungen/BLASEN.md), [Bubbles](../anleitungen/BUBBLES.md). Vorgänger: [B3](Blasen-Integration-B3.md).

## Umfang

Hinzufügen über das Menü „+“ (Untermenü mit drei Materialien), Inspektor mit Kopfbereich und
sieben Gruppen, kontextabhängige Felder, Seed-Würfel (`WSSSeedField`), Bildreferenz für die
Hintergrundbild-Brechung, Undo/Redo, Grenzmeldungen, Texte in Deutsch und Englisch, Anleitungen
(`BLASEN.md`, `BUBBLES.md`, im Handbuch). Keine neuen Materialien oder Bewegungen, keine harte
Flächenbegrenzung, keine Änderung der Zufallsverträge.

## Materialvoreinstellungen

Ein Material überschreibt nur die folgenden Parameter; alles andere (Quelle, Bewegung, Lebensdauer,
Zerplatzen, Größe, Anzahl, Deckkraft, Brechungsart und -bild, Seed) bleibt.

| Parameter | Decorative | Air | Soap |
|---|---|---|---|
| `bodyOpacity` | 0.05 | 0.06 | 0.02 |
| `rimStrength` | 0.55 | 0.5 | 0.25 |
| `rimPower` | 2.2 | 3 | 2.5 |
| `glow` | 0.3 | 0.05 | 0.08 |
| `red` | 0.75 | 0.7 | 1 |
| `green` | 0.9 | 0.9 | 1 |
| `blue` | 1 | 1 | 1 |
| `tintAmount` | 0.5 | 0.3 | 0.1 |
| `keyLight` | 0.9 | 1 | 0.7 |
| `fillLight` | 0.45 | 0.3 | 0.7 |
| `counterLight` | 0.3 | 0.5 | 0.3 |
| `darkRing` | 0 | 0.25 | 0 |
| `darkRingWidth` | 0.14 | 0.14 | 0.14 |
| `wobble` | 0.04 | 0.06 | 0.05 |
| `flatten` | 0 | 0.1 | 0 |
| `wobbleFrequency` | 0.9 | 1.4 | 0.8 |
| `film` | off | off | interference |
| `filmGain` | 1.4 | 1.4 | 1.4 |
| `filmThickness` | 1 | 1 | 1 |
| `filmSpeed` | 1 | 1 | 1 |
| `filmGradient` | 0.5 | 0.5 | 0.5 |
| `refractionStrength` | 0.6 | 0.6 | 0.15 |
| `lens` | shrinking | shrinking | shrinking |
| `spatial`, `highlightSize` | 1 | 1 | 1 |

Gegenüber dem Prototyp ist nur der dunkle Rand der Luftblasen dezenter (0,25 statt 0,55); er bleibt
frei einstellbar. Neue Ebenen starten mit: 40 Plätze, Quelle ganze Szene, Richtung oben, 60 px/s,
Lebensdauer 14 s, Ende Ausblenden, Seed 1.

## Inspektor

Kopf: Material, Deckkraft, Anzahl, Seed mit Würfel, „Ohne Blasen beginnen“. Gruppen (zugeklappt):
Entstehung und Quelle, Bewegung, Größe/Tiefe/Verformung, Aussehen und Material, Schillern,
Lichtbrechung, Lebensdauer und Zerplatzen. Beschriftung über dem Steuerelement (keine
Inline-Beschriftung, daher kein Springen). Zahlenfelder mit Regler (außer Koordinaten); ein Reglerzug
ist ein Undo-Schritt. Die Hinweise zum Ressourcenbedarf (Szenenbrechung) und zur fehlenden Bildebene
stehen als Text in der Gruppe, nicht als Dialog.

## Bildreferenzen

Siehe BUBBLES.md. Löschen der letzten Ebene mit dem Bild stellt die Brechung in demselben Schritt
auf „Aus“, Rückgängig stellt beides wieder her; Ersetzen des Bildes zieht die Referenz nach.

## Prüfung

`WSSBubblesEditorTests` (8): alle Presets erzeugen, speichern, erneut kodieren; Preset ändert keine
unabhängigen Parameter; Seed-Eingabe und Würfeln mit Undo/Redo; Reglerzug als ein Undo-Schritt;
ausgeblendete Werte bleiben; Bildreferenz bei Löschen, Undo und gemeinsamem Bild; Szenenbudgets
(8 Ebenen, 512 Plätze) und Duplizieren; Sichtbarkeit und Texte. Angepasst wurden die
Handbuchzähler und der Grenztest, die Grenzprüfung aller Hinzufügen-Arten enthält nun Blasen.
Nicht geprüft: die Oberfläche von Hand bedient (nur die App startet mit der Testmediathek ohne
Absturz; der Inspektor wurde als Bild gerendert und angesehen).

## Bekannte Einschränkungen

- Kein Ziehen von Quelle oder Bereich auf der Arbeitsfläche; Koordinaten werden getippt.
- `sizeMin` über `sizeMax` wird mit einer allgemeinen Fehlermeldung abgelehnt.
- Werte ohne Einheit sind Faktoren; Einheiten stehen im Namen (px, s, Hz, °).

## Offene Ressourcenbefunde aus B3 (für die produktive Leistungsprüfung)

Footprint-Anstieg von 231 auf 384 MiB im B3-Testprozess; verbleibende Grafikregionen nach R2;
zusätzliche Regionen bei mehreren brechenden Ebenen; Abgrenzung der Tröpfchen-Ressourcen von
zuvor angelegten R2-Ressourcen; bestätigte Präsentationen gegenüber GPU-Abschlüssen; Dauerverhalten;
Originalauflösung und Flächenbudget. B4 hat sie nicht untersucht und keinen neuen Ressourcenfehler
gefunden.
