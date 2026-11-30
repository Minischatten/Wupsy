#!/usr/bin/env python3
"""Synthetic Slime scenes for performance measurements.

Writes one WSS v1 project per scenario (2560 x 1440 canvas, identical synthetic
background) into the output directory. The scenes without a "G-" prefix are the
unchanged ones of Phase 3.4; the "G-" scenes cover Slime as of phase 5.5 for
the final measurement 4.6. Deterministic; standard library only.
"""

import json
import math
import struct
import sys
import zlib
from pathlib import Path

W, H = 2560, 1440
COLOR = {"red": 0.16, "green": 0.52, "blue": 0.31}


def background_png():
    """Dark and light panels with a soft vertical gradient."""
    rows = bytearray()
    panels = [(22, 28, 38), (38, 46, 60), (176, 182, 190), (64, 72, 88)]
    for y in range(H):
        shade = 1.0 - 0.25 * y / H
        row = bytearray()
        for panel in range(16):
            r, g, b = panels[panel % 4]
            row += bytes((int(r * shade), int(g * shade), int(b * shade), 255)) * (W // 16)
        rows += b"\x00" + row

    def chunk(kind, data):
        return (struct.pack(">I", len(data)) + kind + data
                + struct.pack(">I", zlib.crc32(kind + data)))

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(rows), 9)) + chunk(b"IEND", b""))


def slime(x, y, pad=(40, 32), **values):
    config = {"color": COLOR, "opacity": 1, "gloss": 1, "width": 22, "length": 200,
              "speed": 1, "dropSize": 30, "direction": 180, "distance": 900, "cycleOffset": 0}
    config.update(values)
    return {"type": "slime", "transform": {"center": [x, y], "size": list(pad)}, "slime": config}


def direct(x, y, pad=(40, 32), **values):
    values.setdefault("mode", "directDrop")
    return slime(x, y, pad, **values)


def fixed(interval):
    return {"timing": "fixedInterval", "dropInterval": interval}


def region(width, height, seed):
    return {"spawnRegion": "rectangle", "regionWidth": width, "regionHeight": height,
            "variationSeed": seed}


def eight(make):
    return [make(i, 160 + 320 * i) for i in range(8)]


def scenes():
    s = {}
    # A: reference. A0b keeps the 30 fps loop running with a source outside the canvas.
    s["A0-background"] = []
    s["A0b-offscreen-source"] = [direct(-3000, 1300, distance=900)]
    s["A1-point-direct"] = [direct(1280, 1300, distance=1100)]
    s["A2-point-hanging"] = [slime(1280, 1300, distance=1100)]

    # B: eight identical direct sources; the same seeds in every varied case.
    def b(**extra):
        return eight(lambda i, x: direct(x, 1340, speed=2, cycleOffset=i / 8,
                                         variationSeed=i + 1, **extra))

    s["B1-auto"] = b()
    s["B2-fixed"] = b(**fixed(0.9))
    s["B3-fixed-time50"] = b(intervalVariation=0.5, **fixed(0.9))
    s["B3c-fixed-time-calc"] = b(intervalVariation=0.000002, **fixed(0.9))
    s["B4-fixed-size50"] = b(sizeVariation=0.5, **fixed(0.9))
    s["B4c-fixed-size-calc"] = b(sizeVariation=0.000002, **fixed(0.9))
    s["B5-fixed-both50"] = b(intervalVariation=0.5, sizeVariation=0.5, **fixed(0.9))

    # C: only the region size differs between the small and large case.
    def c(mode, interval, width, height):
        make = direct if mode == "direct" else slime
        return eight(lambda i, x: make(x, 1230, speed=2, cycleOffset=i / 8,
                                       **fixed(interval), **region(width, height, i + 1)))

    s["C1-direct-small"] = c("direct", 0.9, 40, 12)
    s["C2-direct-large"] = c("direct", 0.9, 300, 300)
    s["C3-hanging-small"] = c("hanging", 2.4, 40, 12)
    s["C4-hanging-large"] = c("hanging", 2.4, 300, 300)

    # D: equal event rates from point sources and from few region sources.
    s["D1-8points-direct"] = eight(lambda i, x: direct(
        x, 1340, speed=2, cycleOffset=i / 8, **fixed(4)))
    s["D2-1region-direct"] = [direct(1280, 1340, speed=2, **fixed(0.5), **region(2240, 4, 1))]
    s["D3-2regions-direct"] = [direct(
        640 + 1280 * i, 1340, speed=2, cycleOffset=i / 2, **fixed(1), **region(960, 4, i + 1))
        for i in range(2)]
    s["D4-4points-hanging"] = [slime(
        320 + 640 * i, 1340, speed=3, cycleOffset=i / 4, **fixed(6.4)) for i in range(4)]
    s["D5-1region-hanging"] = [slime(1280, 1340, speed=3, **fixed(1.6), **region(1920, 4, 1))]

    # E: a plausible complex scene.
    s["E1-complex"] = [
        slime(200, 1360, width=26, length=240, distance=1100),
        slime(620, 1370, extraWait=4, sizeVariation=0.3, cycleOffset=0.35,
              distance=1000, **region(260, 40, 2)),
        slime(1500, 1350, speed=1.3, cycleOffset=0.7, sizeVariation=0.2, distance=1200,
              **region(420, 30, 3)),
        direct(1050, 1380, speed=1.5, intervalVariation=0.4, sizeVariation=0.3, distance=1250,
               **fixed(1.2), **region(300, 20, 4)),
        direct(1950, 1370, speed=1.5, intervalVariation=0.3, sizeVariation=0.4, cycleOffset=0.5,
               dropSize=24, distance=1000, **fixed(0.9), **region(500, 24, 5)),
        direct(2300, 1340, cycleOffset=0.2, distance=800),
        direct(850, 1390, cycleOffset=0.6, extraWait=3, variationSeed=6, dropSize=20,
               distance=700),
        slime(2440, 1380, cycleOffset=0.55, width=16, length=140, dropSize=22, distance=600),
    ]

    # F: close to the limits of 16 layers, 8 falls per source and 64 per scene.
    s["F1-16direct-64falls"] = [direct(
        80 + 160 * i, 1400, speed=2, cycleOffset=i / 16, distance=1300, **fixed(0.93),
        **region(140, 20, i + 1)) for i in range(16)]
    s["F2-8direct-8each"] = eight(lambda i, x: direct(
        x, 1400, speed=2, cycleOffset=i / 8, distance=1300, **fixed(0.461),
        **region(280, 20, i + 1)))
    # Aligned offsets so that all filaments and both pads of every source coincide.
    s["F3-16hanging-64falls"] = [slime(
        80 + 160 * i, 1400, pad=(40, 16), speed=3, distance=1300, **fixed(1.575),
        **region(140, 20, i + 1)) for i in range(16)]
    s["F4-16hanging-large"] = [slime(
        80 + 160 * i, 1400, pad=(128, 16), speed=3, distance=1300, width=36, length=300,
        dropSize=38, sizeVariation=0.5, **fixed(1.575), **region(140, 20, i + 1))
        for i in range(16)]
    return s


# Phase 4.6. Scene coordinates have Y up, images and mask rows run from the top.

def png(width, height, kind, rows):
    def chunk(name, data):
        return (struct.pack(">I", len(data)) + name + data
                + struct.pack(">I", zlib.crc32(name + data)))

    raw = b"".join(b"\x00" + bytes(row) for row in rows)
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, kind, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def painted_mask(width=560, height=200):
    """An organic area with a hole and a separate part, as painting makes it."""
    def ellipse(x, y, cx, cy, rx, ry):
        return (math.hypot((x - cx) / rx, (y - cy) / ry) - 1) * min(rx, ry)

    sx, sy = width / 560, height / 200
    rows = []
    for j in range(height):
        row = bytearray(width)
        for i in range(width):
            x, y = (i + 0.5) / sx, (j + 0.5) / sy
            d = min(ellipse(x, y, 230, 100, 215, 80), ellipse(x, y, 330, 120, 120, 62))
            d = max(d, -ellipse(x, y, 150, 92, 48, 30))
            d = min(d, ellipse(x, y, 505, 108, 48, 40))
            row[i] = int(round(255 * max(0.0, min(1.0, 0.5 - d * min(sx, sy)))))
        rows.append(row)
    return png(width, height, 0, rows)


def occluder():
    """Four opaque posts and a translucent pane in front of the flow paths."""
    clear = bytes(4)
    rows = []
    for y in range(H):
        row = bytearray(clear * W)
        for post in (420, 1060, 1700, 2340):
            if 80 <= y < 760:
                row[post * 4:(post + 90) * 4] = bytes((104, 76, 54, 255)) * 90
        if 300 <= y < 560:
            row[700 * 4:980 * 4] = bytes((190, 205, 220, 96)) * 280
        rows.append(row)
    return png(W, H, 6, rows)


DEPTH_ID = "6F0E2C46-8F4B-4C1A-9E6D-0A1B2C3D4E5F"
MASK = {"asset": "assets/shape.png", "encoding": "image", "width": 560, "height": 200,
        "uvScale": [1, 1], "filter": "linear", "edge": "clamp", "mipmapped": False}


def object_layer():
    return {"type": "image", "name": "Synthetic object", "image": "assets/object.png",
            "transform": {"center": [W / 2, H / 2], "size": [W, H]},
            "composition": "sourceOver", "depthID": DEPTH_ID}


def flow(x, y, width=1100, height=260, interval=4.0, perspective=False, depth=False,
         seed=1, **values):
    config = {"mode": "surfaceFlow", "flowSpeed": 100, "segmentLength": 220,
              "flowWidth": 30, "timing": "fixedInterval", "dropInterval": interval,
              "variationSeed": seed}
    config.update(values)
    layer = slime(x + 40, y + height, **config)
    layer["region"] = {"x": x, "y": y, "width": width, "height": height}
    layer["path"] = {"enabled": True, "closed": False, "direction": "forward", "anchors": [
        {"position": [0, 0.75], "incoming": [0, 0.75], "outgoing": [0.3, 1.0]},
        {"position": [0.5, 0.4], "incoming": [0.34, 0.35], "outgoing": [0.66, 0.45]},
        {"position": [1, 0.15], "incoming": [0.72, 0.0], "outgoing": [1, 0.15]}]}
    if perspective:
        layer["perspective"] = {"enabled": True, "start": 100, "end": 40}
    if depth:
        layer["depth"] = {"enabled": True, "target": DEPTH_ID, "start": "inFront",
                          "changes": [{"position": 30, "side": "behind"},
                                      {"position": 65, "side": "inFront"}]}
    return layer


def four_flows(**values):
    return [flow(80 + 1280 * (i % 2), 860 - 520 * (i // 2), seed=i + 1,
                 cycleOffset=i / 4, **values) for i in range(4)]


def puddle(x, y, width=560, height=200, painted=True, seed=3, **material):
    values = {"irregularity": 0.18, "seed": seed, "doming": 0, "rimWidth": 20,
              "undulation": 1, "color": COLOR,
              "reflectionColor": {"red": 0.8, "green": 1.0, "blue": 0.85},
              "opacity": 1, "gloss": 1}
    values.update(material)
    layer = {"type": "slimePuddle", "transform": {"center": [x, y], "size": [width, height],
                                                  "scale": [1, 1], "rotation": 0},
             "puddle": values}
    if painted:
        layer["shape"] = "custom"
        layer["mask"] = MASK
    return layer


def keep_running():
    """A source outside the canvas: resting content is drawn at 30 frames."""
    return direct(-3000, 1300, distance=900)


def four_puddles(**values):
    return [puddle(320 + 640 * i, 190, seed=i + 1, **values) for i in range(4)]


def four_drops():
    return [direct(320 + 640 * i, 1330, distance=1100, cycleOffset=i / 4, dropSize=34,
                   **fixed(1.0)) for i in range(4)]


def formation_sources(count):
    extra = {} if count == 1 else {"formations": count}
    return [puddle(1280, 190, width=2400, height=240, painted=False)] + [
        direct(320 + 640 * i, 1330, distance=1100, cycleOffset=i / 4, dropSize=30,
               **fixed(1.8), **region(400, 20, i + 1), **extra) for i in range(4)]


def combined():
    puddles = [puddle(420, 170, seed=1, splashes=True),
               puddle(1280, 160, seed=2, reaction="ringing", splashes=True,
                      splashStyle="elongated", wavePerspective=0.5),
               puddle(2130, 170, painted=False, seed=3, reaction="heavy")]
    return puddles + [
        flow(60, 760, width=1150, height=300, interval=3.0, perspective=True, depth=True,
             seed=4),
        flow(1340, 760, width=1150, height=300, interval=3.0, perspective=True, depth=True,
             seed=5, flowEnd="drip", distance=500, dropSize=28),
        slime(230, 1370, width=24, length=220, distance=1150),
        slime(520, 1370, distance=1130, extraWait=3, sizeVariation=0.3, cycleOffset=0.35,
              showAnchor=False, **region(240, 30, 2)),
        slime(1180, 1380, distance=1180, speed=1.4, sizeVariation=0.2, formations=3,
              **region(460, 30, 3)),
        direct(900, 1360, speed=1.5, distance=1140, intervalVariation=0.3,
               sizeVariation=0.3, formations=4, **fixed(2.6), **region(300, 20, 4)),
        direct(2060, 1350, distance=1150, cycleOffset=0.5, dropSize=26, **fixed(1.1)),
        direct(2330, 1370, distance=1170, extraWait=2, variationSeed=6, dropSize=22),
        object_layer(),
    ]


def high_load():
    puddles = [puddle(320 + 640 * (i % 4), 620 if i < 4 else 150, width=560, height=180,
                      painted=i % 2 == 0, seed=i + 1, reaction="ringing", splashes=True,
                      splashStyle="strong", splashStrength=1.5) for i in range(8)]
    # Four formations at the shortest interval reserve the full eight drops each.
    drops = [direct(320 + 640 * (i % 4), 880 if i < 4 else 410, distance=260, dropSize=34,
                    cycleOffset=i / 8, formations=4, **fixed(0.85),
                    **region(420, 16, i + 1)) for i in range(8)]
    flows = [flow(40 + 630 * (i % 4), 1180 if i < 4 else 960, width=600, height=180,
                  interval=2.6, flowSpeed=120, segmentLength=200, seed=i + 1,
                  cycleOffset=i / 8) for i in range(8)]
    return puddles + drops + flows


def phase46_scenes():
    s = {}
    s["G-B0-flow"] = four_flows()
    s["G-B1-flow-perspective"] = four_flows(perspective=True)
    s["G-B2-flow-merging"] = four_flows(interval=2.0)
    s["G-B3-flow-depth"] = four_flows(depth=True) + [object_layer()]
    s["G-C1-puddles-generated"] = four_puddles(painted=False) + [keep_running()]
    s["G-C2-puddles-painted"] = four_puddles() + [keep_running()]
    s["G-C3-drops-no-reactions"] = four_puddles(impactReactions=False) + four_drops()
    s["G-C4-drops-reactions"] = four_puddles() + four_drops()
    s["G-C5-drops-splashes"] = four_puddles(splashes=True, splashStyle="strong") + four_drops()
    s["G-D1-one-drip-source"] = formation_sources(1)
    s["G-D4-four-drip-sources"] = formation_sources(4)
    s["G-E-combined"] = combined()
    s["G-F-high-load"] = high_load()
    return s


def all_scenes():
    return {**scenes(), **phase46_scenes()}


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "dist/slime-phase-3.4/scenes")
    background = background_png()
    cache = {}
    for name, layers in all_scenes().items():
        folder = out / name
        (folder / "assets").mkdir(parents=True, exist_ok=True)
        (folder / "assets" / "background.png").write_bytes(background)
        text = json.dumps(layers)
        for file, make in (("shape.png", painted_mask), ("object.png", occluder)):
            if "assets/" + file in text:
                cache.setdefault(file, make())
                (folder / "assets" / file).write_bytes(cache[file])
        scene = {"format": "wss-scene", "version": 1, "title": "Slime Performance " + name,
                 "canvas": {"width": W, "height": H},
                 "layers": [{"type": "image", "name": "Synthetic background",
                             "image": "assets/background.png",
                             "transform": {"center": [W / 2, H / 2], "size": [W, H]},
                             "composition": "replace"}] + layers}
        (folder / "scene.wss.json").write_text(json.dumps(scene, indent=1) + "\n")
    print(f"{len(all_scenes())} scenes written to {out}")


if __name__ == "__main__":
    main()
