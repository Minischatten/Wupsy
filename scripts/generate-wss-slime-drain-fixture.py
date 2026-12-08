#!/usr/bin/env python3
"""Synthetic acceptance wallpaper for the Slime drain end behavior (order S3).

WSS-Slime-Drain-v1: nine surface flows that end in a generated gully on a generated
floor. No private or external graphics. Standard library only. Run from the
repository root:
    python3 scripts/generate-wss-slime-drain-fixture.py
"""

import json
import shutil
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FOLDER = ROOT / "Test-Wallpaper" / "WSS-Slime-Drain-v1"
W, H = 1280, 720
CELL_W, CELL_H = 426, 240
DEPTH_ID = "6F0E2C21-8F4B-4C1A-9E6D-0A1B2C3D4E5F"


def png(width, height, pixel):
    """An RGBA PNG from a function (x, y) -> (r, g, b, a)."""
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for x in range(width):
            rows += bytes(pixel(x, y))

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(bytes(rows), 9))
        + chunk(b"IEND", b"")
    )


# One cell per flow: (title, path in cell pixels from the top left, gully center,
# gully half size, options)
GULLY = (350, 185)
HALF = (55, 32)
SMALL = (24, 14)
CELLS = [
    ("1 Standard, 2 Schleimbreiten / Default, 2 widths", [(30, 40), GULLY], HALF, {}),
    ("2 Sechs Schleimbreiten / Six widths", [(30, 40), GULLY], HALF, {"drainIntake": 6}),
    (
        "3 Gekrümmt, 2 Schleimbreiten / Curved, 2 widths",
        [(20, 200), (130, 50), (250, 150), GULLY],
        HALF,
        {},
    ),
    (
        "4 Gekrümmt, 6 Schleimbreiten / Curved, 6 widths",
        [(20, 200), (130, 50), (250, 150), GULLY],
        HALF,
        {"drainIntake": 6},
    ),
    (
        "5 Perspektive 170 → 30 / Perspective",
        [(20, 220), (160, 150), (270, 80), (370, 45)],
        SMALL,
        {"perspective": (170, 30), "width": 34},
    ),
    (
        "6 Mehrere Segmente / Several segments",
        [(20, 30), (200, 40), (300, 120), GULLY],
        HALF,
        {"interval": 1.3, "length": 300, "speed": 130},
    ),
    (
        "7 Lichtbrechung / Refraction",
        [(20, 200), (130, 50), (250, 150), GULLY],
        HALF,
        {"refraction": True, "opacity": 0.55, "stripes": True},
    ),
    (
        "8 Hinter der Bildebene / Behind an image",
        [(30, 40), GULLY],
        HALF,
        {"depth": True},
    ),
    (
        "9 Rückwärts, breit / Reversed, wide",
        [GULLY, (200, 120), (400, 30)],
        HALF,
        {"reverse": True, "width": 64},
    ),
]


def origin(index):
    return (index % 3) * CELL_W, (index // 3) * CELL_H


def gully_centers():
    result = []
    for index, (_, path, half, options) in enumerate(CELLS):
        ox, oy = origin(index)
        center = path[0] if options.get("reverse") else path[-1]
        result.append((ox + center[0], oy + center[1], half, options))
    return result


CENTERS = []


def gray(v):
    v = max(0, min(255, int(v)))
    return v, v, min(255, v + 3)


def floor_pixel(x, y):
    base = 94 - 22 * (y / H) + ((x * 7 + y * 13) % 11) * 0.6
    if x % 142 < 2 or y % 120 < 2:
        base -= 24
    cell = (y // CELL_H) * 3 + min(2, x // CELL_W)
    if CELLS[cell][3].get("stripes") and ((x + y) // 22) % 2 == 0:
        r, g, b = 224, 142, 52
    elif CELLS[cell][3].get("stripes"):
        r, g, b = 46, 86, 178
    else:
        r, g, b = gray(base)
    for gx, gy, (hx, hy), options in CENTERS:
        dx, dy = abs(x - gx), abs(y - gy)
        if dx <= hx and dy <= hy:
            rim = 6
            if dx > hx - rim or dy > hy - rim:
                return 42, 42, 46, 255
            if not options.get("depth") and (x - gx + hx) % 11 < 4:
                return 118, 120, 124, 255
            return 6, 6, 8, 255
    return r, g, b, 255


def grate_pixel(width, height):
    hx, hy = HALF
    cx, cy = width / 2, height / 2

    def pixel(x, y):
        dx, dy = abs(x + 0.5 - cx), abs(y + 0.5 - cy)
        if dx > hx or dy > hy:
            return 0, 0, 0, 0
        if dx > hx - 6 or dy > hy - 6:
            return 42, 42, 46, 255
        if (x + 0.5 - cx + hx) % 11 < 4:
            return 118, 120, 124, 255
        return 0, 0, 0, 0

    return pixel


def anchors(points, reverse):
    """Smooth anchors; path coordinates count from the bottom of the region."""

    def norm(p):
        return [round(p[0] / CELL_W, 5), round(1 - p[1] / CELL_H, 5)]

    result = []
    for i, p in enumerate(points):
        before = points[i - 1] if i > 0 else None
        after = points[i + 1] if i + 1 < len(points) else None
        if before and after:
            t = ((after[0] - before[0]) / 2, (after[1] - before[1]) / 2)
        elif after:
            t = (after[0] - p[0], after[1] - p[1])
        else:
            t = (p[0] - before[0], p[1] - before[1])
        incoming = p if not before else (p[0] - t[0] / 3, p[1] - t[1] / 3)
        outgoing = p if not after else (p[0] + t[0] / 3, p[1] + t[1] / 3)
        result.append(
            {
                "position": norm(p),
                "incoming": [min(1, max(0, v)) for v in norm(incoming)],
                "outgoing": [min(1, max(0, v)) for v in norm(outgoing)],
            }
        )
    return result


def layer(index):
    title, points, _, options = CELLS[index]
    ox, oy = origin(index)
    slime = {
        "mode": "surfaceFlow",
        "color": {"red": 0.2, "green": 0.55, "blue": 0.28},
        "opacity": options.get("opacity", 0.8),
        "gloss": 1,
        "width": 18,
        "length": 97,
        "speed": 1,
        "cycleOffset": 0,
        "dropSize": 26,
        "direction": 180,
        "distance": 110,
        "flowSpeed": options.get("speed", 90),
        "segmentLength": options.get("length", 160),
        "flowWidth": options.get("width", 30),
        "timing": "fixedInterval",
        "dropInterval": options.get("interval", 6),
        "flowEnd": "drain",
    }
    if "drainIntake" in options:
        slime["drainIntake"] = options["drainIntake"]
    if options.get("refraction"):
        slime["refraction"] = True
        slime["refractionStrength"] = 1.0
    node = {
        "type": "slime",
        "name": title,
        "visible": True,
        "transform": {"center": [ox + 30, oy + 30], "size": [32, 32], "scale": [1, 1], "rotation": 0},
        "slime": slime,
        "region": {"x": ox, "y": oy, "width": CELL_W, "height": CELL_H},
        "path": {
            "enabled": True,
            "closed": False,
            "direction": "reverse" if options.get("reverse") else "forward",
            "anchors": anchors(points, options.get("reverse")),
        },
    }
    if "perspective" in options:
        start, end = options["perspective"]
        node["perspective"] = {"enabled": True, "start": start, "end": end}
    if options.get("depth"):
        node["depth"] = {
            "enabled": True,
            "target": DEPTH_ID,
            "start": "inFront",
            "changes": [{"position": 82, "side": "behind"}],
        }
    return node


def main():
    CENTERS.extend(gully_centers())
    if FOLDER.exists():
        shutil.rmtree(FOLDER)
    (FOLDER / "assets").mkdir(parents=True)
    (FOLDER / "assets" / "floor.png").write_bytes(png(W, H, floor_pixel))
    gw, gh = 2 * HALF[0] + 24, 2 * HALF[1] + 24
    (FOLDER / "assets" / "grate.png").write_bytes(png(gw, gh, grate_pixel(gw, gh)))
    depth_cell = next(i for i, c in enumerate(CELLS) if c[3].get("depth"))
    ox, oy = origin(depth_cell)
    layers = [
        {
            "name": "Boden mit Abläufen / Floor with gullies",
            "image": "assets/floor.png",
            "transform": {"center": [W // 2, H // 2], "size": [W, H]},
            "composition": "replace",
        },
        {
            "name": "Gitterrost / Grate",
            "image": "assets/grate.png",
            "transform": {
                "center": [ox + GULLY[0], H - (oy + GULLY[1])],
                "size": [gw, gh],
            },
            "composition": "sourceOver",
            "depthID": DEPTH_ID,
        },
    ] + [layer(i) for i in range(len(CELLS))]
    scene = {
        "format": "wss-scene",
        "version": 1,
        "title": "Slime Drain",
        "canvas": {"width": W, "height": H},
        "background": [0.055, 0.067, 0.081],
        "layers": layers,
    }
    (FOLDER / "scene.wss.json").write_text(json.dumps(scene, indent=2, ensure_ascii=False) + "\n")
    (FOLDER / "README.md").write_text(README)


README = """# Slime drain

Original synthetic Wupsy fixture under the repository LICENSE. The floor and the grate are
generated images; no private or external graphics. Nine surface flows, all with the end
behavior Drain, each ending in a gully drawn into the floor.

1. Default intake length (2 widths), straight path.
2. Intake length 6 widths, straight path.
3. Curved path, 2 widths.
4. Curved path, 6 widths.
5. Perspective 170 % to 30 %, small gully.
6. Several overlapping segments (interval 1.3 s).
7. Light refraction on a striped floor.
8. The grate is an image layer in front of the slime; from 82 % of the path the slime
   runs behind it (depth control).
9. Reversed path direction, width 64.

Judge: the material tapers continuously to a point at the path end, without a bulge, a
contraction or a leftover. The path end is the middle of the gully.
"""

if __name__ == "__main__":
    main()
