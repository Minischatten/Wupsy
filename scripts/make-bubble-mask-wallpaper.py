#!/usr/bin/env python3
"""Writes the synthetic wallpaper Test-Wallpaper/WSS-Bubbles-Mask-v1 (standard library only).

A dark gradient with a stripe at the bottom, and a bubble layer whose birth places are a
painted mask: a strong round spot on the left, a faint one on the right.
"""
import json
import math
import pathlib
import struct
import zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent / "Test-Wallpaper/WSS-Bubbles-Mask-v1"


def png(path, width, height, color_type, rows):
    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    header = struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0)
    pixels = b"".join(b"\x00" + row for row in rows)
    path.write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(pixels, 9))
        + chunk(b"IEND", b"")
    )


def background(width=960, height=540):
    for y in range(height):
        t = y / (height - 1)
        pixel = bytes((int(12 + 10 * t), int(40 - 18 * t), int(72 - 40 * t)))
        if y > height * 0.9:
            pixel = bytes((70, 52, 34))
        yield pixel * width


def mask(width=512, height=288):
    # (center x, center y from the top, radius, gray value)
    spots = [(128, 220, 52, 255), (384, 220, 52, 64)]
    for y in range(height):
        row = bytearray(width)
        for cx, cy, radius, value in spots:
            for x in range(width):
                distance = math.hypot(x + 0.5 - cx, y + 0.5 - cy)
                if distance < radius:
                    fade = min(1.0, (radius - distance) / (radius * 0.3))
                    row[x] = max(row[x], round(value * fade))
        yield bytes(row)


def main():
    assets = ROOT / "assets"
    assets.mkdir(parents=True, exist_ok=True)
    png(assets / "background.png", 960, 540, 2, background())
    png(assets / "spawn.png", 512, 288, 0, mask())
    source = json.loads(
        (ROOT.parent / "WSS-Bubbles-Materials-v1/scene.wss.json").read_text()
    )
    bubbles = next(l for l in source["layers"] if l.get("type") == "bubbles")["bubbles"]
    bubbles.update(
        source="mask", slots=120, life=8, lifeSpread=0.3, speed=70, direction=0,
        sizeMin=10, sizeMax=34, seed=2026, emptyStart=False, refraction="none", end="fade",
    )
    bubbles.pop("refractionImage", None)
    bubbles["type"] = "soap"
    scene = {
        "format": "wss-scene",
        "version": 1,
        "title": "Blasen aus Maske",
        "canvas": {"width": 1920, "height": 1080},
        "layers": [
            {
                "image": "assets/background.png",
                "transform": {"center": [960, 540], "size": [1920, 1080]},
                "composition": "replace",
            },
            {
                "type": "bubbles",
                "bubbles": bubbles,
                "mask": {
                    "asset": "assets/spawn.png", "encoding": "image", "width": 512,
                    "height": 288, "uvScale": [1, 1], "filter": "linear", "edge": "clamp",
                    "mipmapped": False,
                },
            },
        ],
    }
    (ROOT / "scene.wss.json").write_text(json.dumps(scene, indent=2) + "\n")


if __name__ == "__main__":
    main()
