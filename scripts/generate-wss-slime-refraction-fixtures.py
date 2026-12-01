#!/usr/bin/env python3
"""Synthetic acceptance wallpapers for the optional Slime light refraction (phase 6.3).

Derives two scenes from existing original fixtures under the repository LICENSE:

* WSS-Slime-Refraction-Depth-v1: the depth fixture over a generated high contrast
  background; every flow refracts, so that depth changes on both sides of a target
  image can be judged.
* WSS-Slime-Refraction-Puddles-v1: the puddle reaction fixture with refracting
  puddles, overlapping drops from one source and a Storm layer with illumination.

Standard library only. Run from the repository root:
    python3 scripts/generate-wss-slime-refraction-fixtures.py
"""

import copy
import json
import shutil
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = ROOT / "Test-Wallpaper"


def png(width, height, pixel):
    """An RGBA PNG from a function (x, y) -> (r, g, b)."""
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for x in range(width):
            r, g, b = pixel(x, y)
            rows += bytes((r, g, b, 255))

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(bytes(rows), 9))
        + chunk(b"IEND", b"")
    )


def background(x, y):
    """Coloured bands, a fine grid, thick verticals and rings: every shift shows."""
    band = y // 60
    base = (
        int(150 + 90 * ((band * 37) % 5) / 4),
        int(150 + 90 * ((band * 53) % 7) / 6),
        int(150 + 90 * ((band * 29) % 3) / 2),
    )
    r, g, b = base
    if x % 32 < 2 or y % 32 < 2:
        r, g, b = 30, 30, 40
    if x % 128 < 8:
        r, g, b = (200, 30, 30) if (x // 128) % 2 == 0 else (30, 60, 210)
    d = ((x - 640) ** 2 + (y - 360) ** 2) ** 0.5
    if d % 70 < 3:
        r, g, b = 10, 10, 20
    return r, g, b


def write(name, scene, readme, assets=None):
    folder = FIXTURES / name
    if folder.exists():
        shutil.rmtree(folder)
    (folder / "assets").mkdir(parents=True)
    for target, source in (assets or {}).items():
        if isinstance(source, bytes):
            (folder / "assets" / target).write_bytes(source)
        else:
            shutil.copyfile(source, folder / "assets" / target)
    (folder / "scene.wss.json").write_text(json.dumps(scene, indent=2, ensure_ascii=False) + "\n")
    (folder / "README.md").write_text(readme)


def refract(layer, strength, opacity=None):
    key = "slime" if layer["type"] == "slime" else "puddle"
    layer[key]["refraction"] = True
    if strength != 0.5:
        layer[key]["refractionStrength"] = strength
    if opacity is not None:
        layer[key]["opacity"] = opacity
    return layer


def depth_scene():
    source = FIXTURES / "WSS-Slime-Surface-Flow-Depth-v1"
    scene = json.loads((source / "scene.wss.json").read_text())
    scene["title"] = "Slime Refraction Depth"
    scene["layers"].insert(
        0,
        {
            "name": "Hintergrund / Background",
            "image": "assets/background.png",
            "transform": {"center": [640, 360], "size": [1280, 720]},
            "composition": "replace",
        },
    )
    count = 0
    for layer in scene["layers"]:
        if layer.get("type") == "slime":
            refract(layer, 1.0 if count % 2 == 0 else 0.5, opacity=0.6)
            count += 1
    assets = {"background.png": png(1280, 720, background)}
    for image in (source / "assets").glob("*.png"):
        assets[image.name] = image
    readme = """# Slime refraction, depth changes

Synthetic acceptance wallpaper for phase 6.3 (light refraction). The images are
generated; no private or external graphics. The scene derives from
WSS-Slime-Surface-Flow-Depth-v1 over a generated high contrast background.

All six surface flows refract (odd layers 100 %, even layers 50 %) with an
opacity of 60 %. Judge: the background bends inside every body and not outside;
where a flow passes behind a pipe, pillar, plate, leaf or pane the body bends only
what lies behind that image, and where it passes in front it also bends the image
(the plates and the pane are translucent). Switch Refraction off in the inspector
of a layer to compare.
"""
    write("WSS-Slime-Refraction-Depth-v1", scene, readme, assets)


def puddle_scene():
    source = FIXTURES / "WSS-Slime-Puddle-Reactions-v1"
    scene = json.loads((source / "scene.wss.json").read_text())
    scene["title"] = "Slime Refraction Puddles"
    count = 0
    for layer in scene["layers"]:
        if layer.get("type") == "slimePuddle":
            refract(layer, 0.5 if count < 4 else 1.0, opacity=0.6)
            count += 1
    overlapping = {
        "type": "slime",
        "name": "9 Mehrere Tropfen, einer Ebene / Overlapping drops",
        "visible": True,
        "transform": {"center": [640, 700], "size": [32, 32], "scale": [1, 1], "rotation": 0},
        "slime": {
            "color": {"red": 0.16, "green": 0.52, "blue": 0.31},
            "opacity": 0.6, "gloss": 1, "width": 16, "length": 80, "speed": 1.4,
            "dropSize": 30, "direction": 180, "distance": 300, "mode": "directDrop",
            "spawnRegion": "rectangle", "regionWidth": 90, "regionHeight": 12, "formations": 4,
            "refraction": True,
        },
    }
    storm = {
        "type": "storm",
        "name": "Gewitter mit Beleuchtung / Storm with illumination",
        "storm": {
            "x": 900, "y": 700, "direction": 0, "length": 500, "spread": 60, "width": 3,
            "glow": 12, "brightness": 1, "red": 0.55, "green": 0.7, "blue": 1,
            "branchDepth": 2, "interval": 3, "duration": 0.16, "flashes": 2,
            "flashGap": 0.12, "seed": 1,
            "illumination": {
                "enabled": True, "intensity": 1.5, "red": 0.8, "green": 0.9, "blue": 1,
                "shadowLift": 0.025,
            },
        },
    }
    scene["layers"].insert(1, storm)
    scene["layers"].append(overlapping)
    readme = """# Slime refraction, puddles

Synthetic acceptance wallpaper for phase 6.3 (light refraction). The background
is generated; no private or external graphics. The scene derives from
WSS-Slime-Puddle-Reactions-v1.

All eight puddles refract at an opacity of 60 % (layers 1 to 4 with a strength of
50 %, layers 5 to 8 with 100 %). Drops fall into them, so waves and dents bend the background. Layer 9 is one
source with four overlapping drops that refracts too. A Storm layer with
illumination runs in the same scene, to see both together. Switch Refraction off
in a layer to compare.
"""
    write("WSS-Slime-Refraction-Puddles-v1", scene, readme, {"fields.png": source / "assets" / "fields.png"})


if __name__ == "__main__":
    depth_scene()
    puddle_scene()
    print("written to", FIXTURES)
