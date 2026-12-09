#!/usr/bin/env python3
"""Synthetic acceptance wallpapers for the mask based slime drain (order G3).

Three scenes with generated images only; no private or external graphics. Standard
library only. Run from the repository root:
    python3 scripts/generate-wss-slime-drain-mask-fixtures.py

* WSS-Slime-Drain-Mask-Floor-v1: a floor with two grates, slime areas with a painted drain
  opening in each slot and the grate bars as a transparent image layer above the slime.
* WSS-Slime-Drain-Mask-Variants-v1: the same puddle six times, motion none / waves /
  waves with surface detail, each with the direct and the smooth flow.
* WSS-Slime-Drain-Mask-Special-v1: several openings, refraction, opacity and layer order,
  lowering strength, an opening outside the slime, a generated shape.
"""

import json
import math
import shutil
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Test-Wallpaper"


def chunk(kind, data):
    body = kind + data
    return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))


def png(width, height, rows, color_type, channels):
    raw = bytearray()
    for row in rows:
        raw.append(0)
        raw += row
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(bytes(raw), 9))
        + chunk(b"IEND", b"")
    )


def gray_png(width, height, value):
    """An 8 bit grayscale PNG from value(x, y) in 0...255 (row 0 is the top)."""
    return png(
        width,
        height,
        (bytes(int(value(x, y)) for x in range(width)) for y in range(height)),
        0,
        1,
    )


def rgba_png(width, height, pixel):
    def row(y):
        out = bytearray()
        for x in range(width):
            out += bytes(pixel(x, y))
        return out

    return png(width, height, (row(y) for y in range(height)), 6, 4)


# Signed distances in image pixels (Y down); negative inside.
def circle(cx, cy, r):
    return lambda x, y: math.hypot(x - cx, y - cy) - r


def box(cx, cy, hx, hy, corner=0.0):
    def sdf(x, y):
        qx = abs(x - cx) - hx + corner
        qy = abs(y - cy) - hy + corner
        return math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - corner

    return sdf


def union(*shapes):
    return lambda x, y: min(s(x, y) for s in shapes)


def smooth_union(shapes, k):
    def sdf(x, y):
        d = shapes[0](x, y)
        for s in shapes[1:]:
            e = s(x, y)
            h = max(k - abs(d - e), 0) / k
            d = min(d, e) - h * h * k / 4
        return d

    return sdf


def cover(d):
    """Antialiased coverage 0...255 from a signed distance."""
    return 255 * max(0.0, min(1.0, 0.5 - d))


def bounds(sdf, x0, y0, x1, y1):
    """The pixel box around which sdf < 0, searched on a coarse grid then padded."""
    xs, ys = [], []
    for y in range(y0, y1, 4):
        for x in range(x0, x1, 4):
            if sdf(x, y) < 0:
                xs.append(x)
                ys.append(y)
    return min(xs) - 12, min(ys) - 12, max(xs) + 13, max(ys) + 13


def slots(cx, cy, hx, hy, count, vertical, width):
    """The slot openings of a grate, as in the G2 reference scene."""
    across = hx if vertical else hy
    pitch = 2 * (across - 14) / count
    along = (hy if vertical else hx) - 18
    shapes = []
    for i in range(count):
        offset = (i + 0.5 - count / 2) * pitch
        if vertical:
            shapes.append(box(cx + offset, cy, width / 2, along, width / 2))
        else:
            shapes.append(box(cx, cy + offset, along, width / 2, width / 2))
    return union(*shapes), pitch


DRAIN_DEFAULTS = {"motion": "detail", "field": "smooth", "lowering": 1, "speed": 60, "detail": 1}
CONFIG = {
    "irregularity": 0.2,
    "seed": 3,
    "doming": 0,
    "rimWidth": 18,
    "undulation": 1,
    "color": {"red": 0.16, "green": 0.5, "blue": 0.2},
    "reflectionColor": {"red": 0.8, "green": 1.0, "blue": 0.85},
    "opacity": 1,
    "gloss": 1,
}


def mask_ref(asset, width, height):
    return {
        "asset": asset,
        "encoding": "image",
        "width": width,
        "height": height,
        "uvScale": [1, 1],
        "filter": "linear",
        "edge": "clamp",
        "mipmapped": False,
    }


class Scene:
    def __init__(self, folder, title, width, height, readme):
        self.folder = OUT / folder
        self.title = title
        self.width, self.height = width, height
        self.readme = readme
        self.layers = []
        if self.folder.exists():
            shutil.rmtree(self.folder)
        (self.folder / "assets").mkdir(parents=True)

    def asset(self, name, data):
        (self.folder / "assets" / name).write_bytes(data)
        return "assets/" + name

    def image(self, name, path, composition="sourceOver", opacity=None):
        layer = {
            "name": name,
            "image": path,
            "transform": {
                "center": [self.width / 2, self.height / 2],
                "size": [self.width, self.height],
            },
            "composition": composition,
        }
        self.layers.append(layer)
        return layer

    def puddle(self, name, slime, opening, box_, key, color=None, drain=None, shape="custom",
               refraction=None, opacity=None, reaction=None):
        """A painted puddle; box_ is (x0, y0, x1, y1) in image pixels, Y down."""
        x0, y0, x1, y1 = box_
        w, h = x1 - x0, y1 - y0
        config = dict(CONFIG)
        if color:
            config["color"] = color
        if opacity is not None:
            config["opacity"] = opacity
        if refraction is not None:
            config["refraction"] = True
            config["refractionStrength"] = refraction
        if reaction:
            config["reaction"] = reaction
        layer = {
            "type": "slimePuddle",
            "name": name,
            "visible": True,
            "transform": {
                "center": [(x0 + x1) / 2, self.height - (y0 + y1) / 2],
                "size": [w, h],
                "scale": [1, 1],
                "rotation": 0,
            },
            "puddle": config,
            "shape": shape,
            "mask": mask_ref(
                self.asset(key + "-slime.png", gray_png(w, h, lambda x, y: cover(slime(x + x0, y + y0)))),
                w, h),
        }
        if opening is not None:
            layer["drainMask"] = mask_ref(
                self.asset(key + "-drain.png", gray_png(w, h, lambda x, y: cover(opening(x + x0, y + y0)))),
                w, h)
        changed = {k: v for k, v in (drain or {}).items() if DRAIN_DEFAULTS.get(k) != v}
        if changed:
            layer["drain"] = changed
        self.layers.append(layer)
        return layer

    def save(self):
        scene = {
            "format": "wss-scene",
            "version": 1,
            "title": self.title,
            "canvas": {"width": self.width, "height": self.height},
            "background": [0.055, 0.067, 0.081],
            "layers": self.layers,
        }
        (self.folder / "scene.wss.json").write_text(
            json.dumps(scene, indent=2, ensure_ascii=False) + "\n")
        (self.folder / "README.md").write_text(self.readme)


def floor_color(x, y, h):
    base = 92 - 22 * (y / h) + ((x * 7 + y * 13) % 11) * 0.6
    if x % 142 < 2 or y % 120 < 2:
        base -= 24
    v = max(0, min(255, int(base)))
    return v, v, min(255, v + 3)


# ---------------------------------------------------------------- 1. floor with two grates

FLOOR_README = """# Slime drain, floor with two grates (G3)

Original synthetic Wupsy fixture under the repository LICENSE. All images are generated.
Two grates are drawn into the floor; slime areas with a painted drain opening cover the slots.
The bars of the grates are a transparent image layer above the slime ("Gitterstäbe / Grate
bars"): the slime flows into the slots between the bars. Both areas use the preferred setting
(waves with surface detail, smooth flow) with the default values. Switch the bars layer off
to see the slime without them.

Edit the opening: select a slime layer, open the paint tools and choose Drain next to Draw.
"""


def floor_scene():
    W, H = 1400, 800
    s = Scene("WSS-Slime-Drain-Mask-Floor-v1", "Slime Drain Mask Floor", W, H, FLOOR_README)
    slots_a, pitch_a = slots(430, 430, 170, 100, 9, True, 10)
    slots_b, pitch_b = slots(1010, 330, 120, 130, 7, False, 11)
    frames = [box(430, 430, 170, 100, 6), box(1010, 330, 120, 130, 6)]

    def floor(x, y):
        for sdf, slot in ((frames[0], slots_a), (frames[1], slots_b)):
            if sdf(x, y) < 0:
                if slot(x, y) < 0:
                    return 6, 6, 8, 255
                return 50, 50, 54, 255
        r, g, b = floor_color(x, y, H)
        return r, g, b, 255

    s.image("Boden mit zwei Gitterrosten / Floor with two grates",
            s.asset("floor.png", rgba_png(W, H, floor)), "replace")
    blobs = smooth_union(
        [circle(430, 430, 220), circle(720, 470, 170), circle(1010, 340, 190),
         circle(820, 250, 120)], 90)
    opening = union(slots_a, slots_b)
    box_ = bounds(blobs, 0, 0, W, H)
    s.puddle("Schleim an den Rosten / Slime at the grates", blobs, opening, box_, "slime",
             color={"red": 0.2, "green": 0.58, "blue": 0.26})

    def bars(x, y):
        for sdf, slot in ((frames[0], slots_a), (frames[1], slots_b)):
            if sdf(x, y) < 0 and slot(x, y) >= 0:
                v = 120 + ((x + y) % 7) * 2
                return v, v + 2, v + 6, 255
        return 0, 0, 0, 0

    s.image("Gitterstäbe / Grate bars", s.asset("grate-bars.png", rgba_png(W, H, bars)))
    s.save()


# ---------------------------------------------------------------------- 2. six variants

VARIANTS_README = """# Slime drain, motion and flow variants (G3)

Original synthetic Wupsy fixture under the repository LICENSE. The same painted puddle six
times, each with a round and an elongated opening.

* Top row: Direct Flow. Bottom row: Smooth Flow.
* Columns from the left: Motion None (static lowering only), Waves, Waves with Surface Detail.

Compare the fronts and the speed between the columns and the course of the flow around the
two openings between the rows. Open one puddle in the editor to change the settings.
"""

MOTIONS = ["none", "waves", "detail"]


def variants_scene():
    W, H = 1280, 720
    s = Scene("WSS-Slime-Drain-Mask-Variants-v1", "Slime Drain Mask Variants", W, H,
              VARIANTS_README)
    cw, ch = W // 3, H // 2
    cells = []
    for row in range(2):
        for col in range(3):
            cells.append((col * cw, row * ch, row, col))

    def opening_in(ox, oy):
        return union(box(ox + 300, oy + 100, 52, 9, 9), circle(ox + 110, oy + 150, 20))

    def slime_in(ox, oy):
        return smooth_union(
            [circle(ox + 120, oy + 140, 86), circle(ox + 255, oy + 120, 76),
             circle(ox + 200, oy + 210, 56)], 50)

    def floor(x, y):
        cx, cy = x // cw, y // ch
        ox, oy = min(cx, 2) * cw, min(cy, 1) * ch
        d = opening_in(ox, oy)(x, y)
        if d < 7:
            return (6, 6, 8, 255) if d < 0 else (50, 50, 54, 255)
        r, g, b = floor_color(x, y, H)
        if x % cw < 3 or y % ch < 3:
            r, g, b = 30, 32, 38
        return r, g, b, 255

    s.image("Boden / Floor", s.asset("floor.png", rgba_png(W, H, floor)), "replace")
    names = {"none": "Keine / None", "waves": "Wellen / Waves",
             "detail": "Wellen mit Oberflächenstruktur / Waves with Surface Detail"}
    for ox, oy, row, col in cells:
        field = "direct" if row == 0 else "smooth"
        motion = MOTIONS[col]
        box_ = bounds(slime_in(ox, oy), ox, oy, ox + cw, oy + ch)
        s.puddle(f"{names[motion]}, {'Direkte' if row == 0 else 'Weiche'} Strömung / "
                 f"{'Direct' if row == 0 else 'Smooth'} Flow",
                 slime_in(ox, oy), opening_in(ox, oy), box_, f"cell{row}{col}",
                 drain={"motion": motion, "field": field, "lowering": 1, "speed": 60,
                        "detail": 1})
    s.save()


# ------------------------------------------------------------------------- 3. special cases

SPECIAL_README = """# Slime drain, special cases (G3)

Original synthetic Wupsy fixture under the repository LICENSE. Six cells, left to right and
top to bottom:

1. Three round openings of different sizes in one puddle.
2. Refraction on a striped floor, opacity 55 %.
3. Opacity 50 % under a translucent glass image layer (layer order).
4. Left: a drain mask without contact to the slime; the puddle stays at rest. Right: the same
   puddle without any drain, for comparison.
5. Lowering strength 0.4 (left) and 1.5 (right), motion None: only the static lowering.
6. A generated shape that keeps its masks; the drain is not applied to it.
"""


def special_scene():
    W, H = 1280, 720
    s = Scene("WSS-Slime-Drain-Mask-Special-v1", "Slime Drain Mask Special", W, H,
              SPECIAL_README)
    cw, ch = W // 3, H // 2
    stripe_cell = (1, 0)

    def cell(i):
        return (i % 3) * cw, (i // 3) * ch

    # Openings per cell, image pixels.
    o1x, o1y = cell(0)
    opening1 = union(circle(o1x + 110, o1y + 120, 14), circle(o1x + 230, o1y + 90, 22),
                     circle(o1x + 300, o1y + 190, 9))
    slime1 = smooth_union([circle(o1x + 140, o1y + 130, 100), circle(o1x + 270, o1y + 140, 90)], 50)
    o2x, o2y = cell(1)
    opening2 = box(o2x + 290, o2y + 130, 50, 9, 9)
    slime2 = smooth_union([circle(o2x + 170, o2y + 130, 95), circle(o2x + 290, o2y + 150, 70)], 50)
    o3x, o3y = cell(2)
    opening3 = circle(o3x + 300, o3y + 120, 20)
    slime3 = smooth_union([circle(o3x + 190, o3y + 130, 95), circle(o3x + 290, o3y + 150, 70)], 50)
    o4x, o4y = cell(3)
    opening4 = circle(o4x + 70, o4y + 40, 20)
    slime4a = circle(o4x + 120, o4y + 150, 70)
    slime4b = circle(o4x + 290, o4y + 150, 70)
    o5x, o5y = cell(4)
    opening5a = box(o5x + 55, o5y + 115, 30, 9, 9)
    slime5a = circle(o5x + 110, o5y + 120, 70)
    opening5b = box(o5x + 275, o5y + 115, 30, 9, 9)
    slime5b = circle(o5x + 320, o5y + 120, 70)
    o6x, o6y = cell(5)
    opening6 = circle(o6x + 160, o6y + 120, 20)
    slime6 = circle(o6x + 160, o6y + 120, 90)
    openings = [opening1, opening2, opening3, opening4, opening5a, opening5b, opening6]

    def floor(x, y):
        c = (min(x // cw, 2), min(y // ch, 1))
        r, g, b = floor_color(x, y, H)
        if c == stripe_cell:
            if ((x + y) // 22) % 2 == 0:
                r, g, b = 224, 142, 52
            else:
                r, g, b = 46, 86, 178
        if x % cw < 3 or y % ch < 3:
            r, g, b = 30, 32, 38
        for sdf in openings:
            d = sdf(x, y)
            if d < 6:
                return (6, 6, 8, 255) if d < 0 else (50, 50, 54, 255)
        return r, g, b, 255

    s.image("Boden / Floor", s.asset("floor.png", rgba_png(W, H, floor)), "replace")
    s.puddle("1 Mehrere Öffnungen / Several openings", slime1, opening1,
             bounds(slime1, o1x, o1y, o1x + cw, o1y + ch), "c1")
    s.puddle("2 Lichtbrechung / Refraction", slime2, opening2,
             bounds(slime2, o2x, o2y, o2x + cw, o2y + ch), "c2", refraction=1.0, opacity=0.55,
             color={"red": 0.2, "green": 0.58, "blue": 0.3})
    s.puddle("3 Deckkraft 50 % / Opacity 50 %", slime3, opening3,
             bounds(slime3, o3x, o3y, o3x + cw, o3y + ch), "c3", opacity=0.5,
             color={"red": 0.75, "green": 0.42, "blue": 0.06})

    def glass(x, y):
        cx, cy = x // cw, y // ch
        if cx == 2 and cy == 0 and 20 < x % cw < 270:
            return 90, 150, 220, 70
        return 0, 0, 0, 0

    s.image("Glas über der Pfütze / Glass above the puddle", s.asset("glass.png", rgba_png(W, H, glass)))
    s.puddle("4a Öffnung ohne Kontakt / Opening without contact", slime4a, opening4,
             bounds(union(slime4a, opening4), o4x, o4y, o4x + cw, o4y + ch), "c4a",
             color={"red": 0.06, "green": 0.52, "blue": 0.52})
    s.puddle("4b Ohne Abfluss / Without drain", slime4b, None,
             bounds(slime4b, o4x, o4y, o4x + cw, o4y + ch), "c4b",
             color={"red": 0.06, "green": 0.52, "blue": 0.52})
    s.puddle("5a Absenkung 0,4 / Lowering 0.4", slime5a, opening5a,
             bounds(union(slime5a, opening5a), o5x, o5y, o5x + cw, o5y + ch), "c5a",
             drain={"motion": "none", "field": "smooth", "lowering": 0.4, "speed": 60, "detail": 1})
    s.puddle("5b Absenkung 1,5 / Lowering 1.5", slime5b, opening5b,
             bounds(union(slime5b, opening5b), o5x, o5y, o5x + cw, o5y + ch), "c5b",
             drain={"motion": "none", "field": "smooth", "lowering": 1.5, "speed": 60, "detail": 1})
    s.puddle("6 Erzeugte Form / Generated shape", slime6, opening6,
             bounds(slime6, o6x, o6y, o6x + cw, o6y + ch), "c6", shape="generated",
             color={"red": 0.7, "green": 0.12, "blue": 0.14})
    s.save()


if __name__ == "__main__":
    floor_scene()
    variants_scene()
    special_scene()
