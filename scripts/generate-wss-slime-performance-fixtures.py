#!/usr/bin/env python3
"""Synthetic Slime scenes for the Phase 3.4 performance measurement.

Writes one WSS v1 project per scenario (2560 x 1440 canvas, identical synthetic
background) into the output directory. Deterministic; standard library only.
"""

import json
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


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "dist/slime-phase-3.4/scenes")
    png = background_png()
    for name, layers in scenes().items():
        folder = out / name
        (folder / "assets").mkdir(parents=True, exist_ok=True)
        (folder / "assets" / "background.png").write_bytes(png)
        scene = {"format": "wss-scene", "version": 1, "title": "Slime Performance " + name,
                 "canvas": {"width": W, "height": H},
                 "layers": [{"type": "image", "name": "Synthetic background",
                             "image": "assets/background.png",
                             "transform": {"center": [W / 2, H / 2], "size": [W, H]},
                             "composition": "replace"}] + layers}
        (folder / "scene.wss.json").write_text(json.dumps(scene, indent=1) + "\n")
    print(f"{len(scenes())} scenes written to {out}")


if __name__ == "__main__":
    main()
