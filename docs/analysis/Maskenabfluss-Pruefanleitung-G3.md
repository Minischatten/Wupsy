# Maskenabfluss G3 – Prüfanleitung für die Produktintegration

Stand: 2026-12-09. Zum Auftrag „G3“. Geprüft wird der maskenbasierte Schleimabfluss im Wupsy-Editor selbst, nicht
mehr im Prototyp. Die Einordnung steht im [G2-Dokument](Maskenabfluss-Prototyp-G2.md); die Beschreibung des Verhaltens
im [Schleim-Vertrag](../effects/SLIME.md#puddle-drain) und in der [Schleim-Anleitung](../anleitungen/SCHLEIM.md).
Die Werte des Prototyps sind keine Produktwerte; Messungen zu Geschwindigkeit und Speicher folgen später.

## Starten

Die App liegt als ARM64-Entwicklungsbuild unter `dist/G3/Wupsy.app` (Ad-hoc-Signatur, ohne DMG). Im Projektordner:

```bash
open dist/G3/Wupsy.app
```

Die Test-Wallpaper öffnen:

```bash
open Test-Wallpaper
```

Diese Anleitung öffnen:

```bash
open docs/analysis/Maskenabfluss-Pruefanleitung-G3.md
```

Bei der ersten Ausführung fragt macOS wegen der Ad-hoc-Signatur eventuell nach; dann im Finder mit Rechtsklick auf
**Öffnen** bestätigen. Die Wallpaper sind Ordner mit `scene.wss.json`: in Wupsy über **Hinzufügen** importieren und
mit **Bearbeiten** im Editor öffnen. Neu erzeugen (nur falls nötig):

```bash
python3 scripts/generate-wss-slime-drain-mask-fixtures.py
```

## Die drei Wallpaper

| Ordner | Zeigt |
|---|---|
| `WSS-Slime-Drain-Mask-Floor-v1` | **Bodenszene** wie im G2-Vergleich: zwei Roste (Schlitze senkrecht und waagerecht), eine Schleimfläche darüber, die Roststäbe als durchsichtige Bildebene **über** dem Schleim. Bevorzugte Kombination (Wellen mit Oberflächenstruktur, Weiche Strömung, Vorgaben). |
| `WSS-Slime-Drain-Mask-Variants-v1` | Dieselbe Pfütze sechsmal mit runder und länglicher Öffnung. Obere Reihe **Direkte Strömung**, untere **Weiche Strömung**; Spalten von links **Keine**, **Wellen**, **Wellen mit Oberflächenstruktur**. |
| `WSS-Slime-Drain-Mask-Special-v1` | 1 mehrere Öffnungen · 2 Lichtbrechung auf gestreiftem Boden, Deckkraft 55 % · 3 Deckkraft 50 % unter einer Glasebene · 4 links Öffnung ohne Kontakt (ruht), rechts Pfütze ohne Abfluss · 5 Absenkung 0,4 (links) und 1,5 (rechts), Bewegung Keine · 6 erzeugte Form (Abfluss wirkt nicht). |

## Was zu prüfen ist

1. **Statische Absenkung:** In *Variants*, linke Spalte (Keine): Der Schleim senkt sich zur Öffnung, nichts bewegt sich,
   auch nicht in der Live-Vorschau. In *Special* Zelle 5 wirkt Absenkung `150 %` deutlich tiefer als `40 %`.
2. **Wellen und Wellen mit Struktur:** Mittlere und rechte Spalte laufen zur Öffnung. Rechts ist zusätzlich eine
   laufende Oberflächenstruktur sichtbar. Pause hält alles an; die Vorschau zeigt im Stillstand denselben Zustand.
3. **Beide Strömungen:** Obere gegen untere Reihe: Direkt nimmt den kürzesten Weg, Weich fließt gleichmäßiger
   (G2-Bild zur Bodenszene: *Floor* mit Weicher Strömung soll dem G2-Vergleich entsprechen).
4. **Runde und längliche Öffnungen, mehrere Öffnungen:** *Variants* (rund und länglich in einer Pfütze), *Special* 1
   (drei runde Öffnungen unterschiedlicher Größe).
5. **Lichtbrechung, Deckkraft, Ebenenreihenfolge:** *Special* 2 und 3. Die Glasebene liegt über der Pfütze und
   verdeckt sie durchscheinend; die Bewegung bleibt darunter sichtbar. In *Floor* mit der Ebene „Gitterstäbe“
   ein- und ausschalten: der Schleim läuft unter den Stäben in die Schlitze.
6. **Wirkungslose Öffnung:** *Special* 4 links bleibt völlig ruhig (kein Trichter, keine Bewegung).
   *Special* 6 (erzeugte Form) zeigt keinen Abfluss, speichert aber die Masken.
7. **Maske später bearbeiten:** Im Editor eine Pfütze wählen (Individuelle Form), **Zeichnen: Abfluss** wählen und
   mit **Pinsel** und **Radierer** eine Öffnung ergänzen oder wegnehmen. Die Öffnung erscheint orange gestreift.
   **Schleimfläche** wählen und dort malen: beide Masken haben eigene Schritte zum Zurücknehmen
   (⌘Z nach jedem Strich). **Abfluss entfernen** löscht Öffnung und Einstellungen. **Malfläche erweitern** erweitert
   beide Masken in einem Schritt.
8. **Einstellungen:** Unter **Abfluss** im Inspektor Bewegung, Strömung, Absenkung, Fließgeschwindigkeit und Stärke
   der Oberflächenstruktur ändern. Bei „Keine“ fehlen Geschwindigkeit und Struktur, bei „Wellen“ die Struktur;
   beim Zurückschalten sind die Werte erhalten. Bedienung mit der Tastatur (Tab, Pfeile) und mit VoiceOver prüfen.
9. **Speichern, Schließen, Wiedereröffnen, Duplizieren:** Der Abfluss bleibt erhalten; eine Kopie teilt die Maske,
   bis eine von beiden geändert wird.
10. **Englische Oberfläche:** Alle neuen Texte erscheinen auch auf Englisch (Systemsprache umstellen oder die App mit
    `-AppleLanguages "(en)"` starten).

Dieser Bericht erklärt nichts für bestanden; die manuelle Abnahme steht aus. Die kompakten Formate (2 Byte je Texel
bei Direkter, 4 Byte bei Weicher Strömung) sind in G3 nicht von Hand geprüft.
