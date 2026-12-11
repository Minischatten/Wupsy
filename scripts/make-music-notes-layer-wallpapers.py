#!/usr/bin/env python3
"""Synthetic wallpapers with 1, 8, 9, 10 and 16 Music Notes layers, plus one with 17
that Wupsy has to reject.

    python3 scripts/make-music-notes-layer-wallpapers.py OUT_FOLDER

Writes OUT_FOLDER/scenes/<name>/ (for benchmarks) and an isolated test library under
OUT_FOLDER/Test-Mediathek/Library with the valid wallpapers. Every scene is a prefix of
the same sixteen layers, each with its own path, color, perspective and depth changes.
"""
import json
import math
import shutil
import struct
import sys
import uuid
import zlib
from pathlib import Path

DEPTH_TARGET = "6B340000-0000-4000-8000-000000000001"
SCENES = [
    ("notes-01", 1, "K4 1 – Eine Notenebene"),
    ("notes-08", 8, "K4 2 – Acht Notenebenen"),
    ("notes-09", 9, "K4 3 – Neun Notenebenen"),
    ("notes-10", 10, "K4 4 – Zehn Notenebenen"),
    ("notes-16", 16, "K4 5 – Sechzehn Notenebenen"),
]


def png(path, width, height, pixel):
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for x in range(width):
            rows += bytes(pixel(x, y))

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    header = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
                     + chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b""))


def background(x, y):
    return (14 + y * 22 // 1080, 18 + x * 16 // 1920, 40 + y * 40 // 1080, 255)


def pillars(x, y):
    """Four opaque columns, one through the middle of each grid column."""
    inside = abs((x % 480) - 240) < 34
    return (92, 84, 104, 255) if inside else (0, 0, 0, 0)


def anchor(position, incoming, outgoing):
    return {"position": position, "incoming": incoming, "outgoing": outgoing}


def notes_layer(index):
    column, row = index % 4, index // 4
    closed = index % 4 == 3
    hue = index / 16 * 2 * math.pi
    color = {k: round(0.65 + 0.35 * math.cos(hue + shift), 3)
             for k, shift in (("red", 0), ("green", -2.094), ("blue", 2.094))}
    bend = 0.1 + 0.05 * (index % 7)
    if closed:
        anchors = [anchor([0.95, 0.5], [0.95, bend], [0.95, 1 - bend]),
                   anchor([0.05, 0.5], [0.05, 1 - bend], [0.05, bend])]
    else:
        low, high = 0.15 + bend / 2, 0.85 - bend / 3
        if index % 2:
            low, high = high, low
        anchors = [anchor([0.03, low], [0.03, low], [0.35, high]),
                   anchor([0.97, high], [0.65, low], [0.97, high])]
    layer = {
        "type": "musicNotes",
        "name": f"Noten {index + 1:02d}",
        "region": {"x": column * 480 + 20, "y": row * 270 + 20, "width": 440, "height": 230},
        "musicNotes": {
            "count": 12, "size": 30 + index % 5 * 5, "color": color, "opacity": 1,
            "direction": 90, "speed": 50 + index * 6, "hover": index % 3 == 0,
            "rotation": index % 3 == 1, "seed": index + 1,
            "symbols": ["quarter", "eighth", "double"],
        },
        "path": {"enabled": True, "closed": closed,
                 "direction": "reverse" if index % 5 == 4 else "forward", "anchors": anchors},
        "depth": {
            "enabled": True, "target": DEPTH_TARGET,
            "start": "behind" if index % 2 else "inFront",
            "changes": [
                {"position": 100 * (k + 1) / (index % 3 + 2),
                 "side": ("inFront" if (k + index) % 2 == 0 else "behind")}
                for k in range(index % 3 + 1)
            ],
            "includesStaff": index % 4 == 0,
        },
    }
    if not closed:
        layer["perspective"] = {"enabled": True, "start": 60 + index * 8,
                                "end": 170 - index * 8}
    if index % 2 == 0:
        layer["staff"] = {"enabled": True, "spacing": 10, "width": 1.5,
                          "color": {"red": 0.8, "green": 0.8, "blue": 0.9}, "opacity": 0.5}
    return layer


def scene(title, count):
    full = {"center": [960, 540], "size": [1920, 1080]}
    return {
        "format": "wss-scene", "version": 1, "title": title,
        "canvas": {"width": 1920, "height": 1080}, "background": [0.03, 0.04, 0.06],
        "layers": [{"image": "assets/background.png", "transform": full,
                    "composition": "replace"}]
        + [notes_layer(i) for i in range(count)]
        + [{"image": "assets/pillars.png", "transform": full, "composition": "sourceOver",
            "name": "Säulen (Vordergrund)", "depthID": DEPTH_TARGET}],
    }


def main(out):
    scenes = out / "scenes"
    support = out / "Test-Mediathek" / "Library" / "Application Support" / "Wupsy"
    for folder in (scenes, out / "Test-Mediathek"):
        shutil.rmtree(folder, ignore_errors=True)
    assets = scenes / "assets"
    assets.mkdir(parents=True)
    png(assets / "background.png", 1920, 1080, background)
    png(assets / "pillars.png", 1920, 1080, pillars)
    library = []
    for name, count, title in SCENES + [("notes-17-invalid", 17, "K4 17 Ebenen (ungültig)")]:
        folder = scenes / name
        shutil.copytree(assets, folder / "assets")
        data = scene(title, count)
        # notes_layer only defines sixteen places; the seventeenth repeats the first.
        if count > 16:
            data["layers"][17] = notes_layer(0)
        (folder / "scene.wss.json").write_text(json.dumps(data, indent=1, ensure_ascii=False))
        if count > 16:
            continue
        identifier = str(uuid.uuid5(uuid.NAMESPACE_URL, "wupsy-k4/" + name)).upper()
        shutil.copytree(folder, support / "Wallpapers" / "WSS" / identifier)
        library.append({"title": title, "kind": "scene", "id": identifier,
                        "ownership": "managed",
                        "managed": {"entry": "scene.wss.json",
                                    "directory": "WSS/" + identifier},
                        "sceneSource": "nativeWSS"})
    shutil.rmtree(assets)
    (support / "library.json").write_text(json.dumps(library, indent=1, ensure_ascii=False))
    (support / "playlists.json").write_text('{"version": 1, "definitions": []}')
    print(f"{len(library)} wallpapers in {out}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(Path(sys.argv[1]).resolve())
