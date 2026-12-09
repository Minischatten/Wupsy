#!/usr/bin/env python3
"""Synthetic test wallpaper for drops with a target puddle (order T3).

Generated images only. Standard library only. Run from the repository root:
    python3 scripts/generate-wss-slime-target-fixtures.py

* WSS-Slime-Target-v1: a large irregular puddle that reads as seen in perspective (narrow back,
  wide front), two drain openings and a small island, with waves and splashes. Two sources above
  it, both with the puddle as their target: a direct drop source above the visible image and a
  hanging filament whose anchor is visible at the upper edge of the image. The stored fall
  distance of both ends in the middle of the puddle (as a user would set it without a target).
"""

import importlib.util
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location(
    "drain_fixtures", ROOT / "scripts" / "generate-wss-slime-drain-mask-fixtures.py")
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)

W, H = 1600, 900
HORIZON = 230
# The permanent identity of the puddle, referenced by both sources.
PUDDLE_ID = "7B1E4C52-3F6A-4D0B-9A58-2C1D8E70F4A3"


def ellipse(cx, cy, rx, ry):
    """A signed distance, exact on the axes and close to it elsewhere."""
    return lambda x, y: (math.hypot((x - cx) / rx, (y - cy) / ry) - 1) * min(rx, ry)


def floor(x, y):
    """A tiled floor in perspective: the back is dark and small, the front bright."""
    if y < HORIZON:
        v = 22 + int(y / HORIZON * 14)
        return v, v + 3, v + 8, 255
    t = (y - HORIZON) / (H - HORIZON)
    row = 1 / (1 - 0.82 * t) if t < 1 else 99
    line = abs((row * 6) % 1 - 0.5) > 0.47
    fan = (x - W / 2) / (0.35 + 1.4 * t)
    col = abs((fan / 60) % 1 - 0.5) > 0.485
    v = 38 + int(70 * t)
    if line or col:
        v -= 20
    return v, v + 3, v + 9, 255


def falling(name, mode, center, size, color, interval, variation, seed, region, shows_anchor):
    return {
        "type": "slime",
        "name": name,
        "visible": True,
        "transform": {"center": center, "size": size, "scale": [1, 1], "rotation": 0},
        "slime": {
            "color": color, "opacity": 1, "gloss": 1, "width": 19, "length": 118, "speed": 2,
            "dropSize": 26, "direction": 180, "distance": 700, "cycleOffset": 0,
            "mode": mode, "timing": "fixedInterval", "dropInterval": interval,
            "intervalVariation": variation, "sizeVariation": 0.2, "variationSeed": seed,
            "spawnRegion": "rectangle", "regionWidth": region[0], "regionHeight": region[1],
            "targetPuddle": PUDDLE_ID,
            **({} if shows_anchor else {"showAnchor": False}),
        },
    }


README = """# Slime drops with a target puddle (T3)

Original synthetic Wupsy fixture under the repository LICENSE. All images are generated.
Manual test and basis of the automated tests for drops that fall into a chosen puddle.

Eine große, perspektivisch wirkende Pfütze mit schmalem hinterem (oben) und breitem vorderem
(unten) Bereich, zwei Abflussöffnungen und einer kleinen Insel; Wellen und Spritzer sind an. Zwei
Quellen haben die Pfütze als Zielpfütze: eine Tropfenquelle vollständig oberhalb des Bildes (grün)
und ein hängender Faden mit sichtbarem Ansatz am oberen Bildrand (gelbgrün). Die gespeicherte
Fallstrecke beider Quellen endet mitten in der Pfütze; mit Zielpfütze reichen die Tropfen über die
ganze Fläche. Im Inspektor der Quellen lässt sich unter „Zielpfütze“ die Verknüpfung entfernen oder
die Perspektive ausschalten.

A large puddle that reads as seen in perspective has a narrow back (top), a wide front (bottom), two
drain openings and a small island; waves and splashes are on. Two sources have the puddle as their
target puddle: a drop source completely above the image (green) and a hanging filament with its
anchor visible at the upper edge of the image (yellow-green). The stored fall distance of both ends
in the middle of the puddle; with the target puddle the drops reach the whole area. In the inspector
of the sources, "Target Puddle" removes the link or switches the perspective off.

## Manuelle Prüfung / Manual check

1. Öffnen und in der Vorschau ansehen: Beide Quellen laden die Tropfen über die ganze Pfütze (hinten
   kleiner, vorn größer), keiner in den beiden Abflussöffnungen. / Open it and watch the preview: both
   sources spread their drops over the whole puddle (smaller at the back, larger at the front), none in
   the two drain openings.
2. Quelle wählen: **Zielpfütze** zeigt die Pfütze, **Fallstrecke** ist „automatisch“. Perspektive aus:
   alle Tropfen gleich groß. / Select a source: **Target Puddle** shows the puddle, the fall distance is
   "automatic". Perspective off: all drops the same size.
3. **Keine** wählen: Die Tropfen fallen wie zuvor, die gespeicherte Fallstrecke gilt wieder. / Choose
   **None**: the drops fall as before and the stored fall distance applies again.
4. Pfütze umbenennen, verschieben, drehen, skalieren, Maske oder Abfluss bearbeiten: Die Tropfen folgen.
   Pfütze duplizieren: Die Kopie ist eine neue Pfütze, die Quellen bleiben bei der Original-Pfütze. /
   Rename, move, rotate, scale the puddle, edit its mask or drain: the drops follow. Duplicate the
   puddle: the copy is a new puddle, the sources stay with the original.
5. Quelle unter die Pfütze ziehen: Hinweis im Inspektor, die Tropfen fallen ins Leere; zurückziehen:
   alles wie zuvor. Pfütze ausblenden oder löschen: Hinweis, kein Treffer; rückgängig: alles wie zuvor. /
   Drag a source below the puddle: a hint in the inspector and the drops fall without a hit; drag it
   back: as before. Hide or delete the puddle: a hint and no hit; undo: as before.
6. Speichern, schließen, neu öffnen, exportieren und importieren: Verknüpfung und Perspektive bleiben. /
   Save, close, reopen, export and import: link and perspective stay.
"""


def build(folder, title, readme):
    s = base.Scene(folder, title, W, H, readme)
    s.image("Boden in Perspektive / Floor in perspective",
            s.asset("floor.png", base.rgba_png(W, H, floor)), "replace")
    body = base.smooth_union([
        ellipse(800, 400, 330, 70),     # narrow back lobe
        ellipse(800, 560, 560, 170),    # main body
        ellipse(620, 720, 380, 80),     # wide front lobe on the left
        ellipse(1200, 650, 190, 90),    # bay on the right
    ], 70)
    island = ellipse(1420, 470, 60, 30)
    slime = base.union(body, island)
    openings = base.union(ellipse(760, 610, 70, 24), ellipse(1130, 470, 22, 22))
    box_ = base.bounds(slime, 0, 0, W, H)
    layer = s.puddle("Pfütze in Perspektive / Puddle in perspective", slime, openings, box_, "puddle",
                     color={"red": 0.2, "green": 0.58, "blue": 0.26},
                     drain={"motion": "none", "field": "smooth", "lowering": 1, "speed": 60,
                            "detail": 1})
    layer["puddle"]["wavePerspective"] = 0.3
    layer["puddle"]["splashes"] = True
    layer["puddleID"] = PUDDLE_ID
    s.layers.append(falling(
        "Tropfenquelle über dem Bild / Drop source above the image", "directDrop",
        [W / 2, H + 130], [32, 32], {"red": 0.16, "green": 0.52, "blue": 0.31}, 0.6, 0.2, 5,
        (1000, 60), True))
    s.layers.append(falling(
        "Faden mit sichtbarem Ansatz / Filament with a visible anchor", "hangingThread",
        [W / 2 + 120, H - 60], [32, 24], {"red": 0.52, "green": 0.55, "blue": 0.16}, 3.2, 0.2, 11,
        (600, 30), True))
    s.save()


if __name__ == "__main__":
    build("WSS-Slime-Target-v1", "Slime Target Puddle", README)
