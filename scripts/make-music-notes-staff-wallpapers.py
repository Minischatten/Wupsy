#!/usr/bin/env python3
"""Synthetic wallpapers for staff lines that continue to the image edge.

    python3 scripts/make-music-notes-staff-wallpapers.py OUT_FOLDER

Writes an isolated test library with six wallpapers under
OUT_FOLDER/Test-Mediathek/Library.
"""
import json
import shutil
import struct
import sys
import uuid
import zlib
from pathlib import Path

DEPTH_TARGET = "6B350000-0000-4000-8000-000000000001"
FULL = {"x": 0, "y": 0, "width": 1920, "height": 1080}
GOLD = {"red": 0.9, "green": 0.75, "blue": 0.4}
BLUE = {"red": 0.55, "green": 0.8, "blue": 1}
ROSE = {"red": 1, "green": 0.6, "blue": 0.7}
GREEN = {"red": 0.6, "green": 0.95, "blue": 0.65}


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
    """Two opaque columns near the left and the right image edge."""
    inside = 120 <= x < 210 or 1710 <= x < 1800
    return (92, 84, 104, 255) if inside else (0, 0, 0, 0)


def path(start, first, second, end, direction="forward"):
    """One cubic segment, given in fractions of the movement frame."""
    return {"enabled": True, "closed": False, "direction": direction, "anchors": [
        {"position": start, "incoming": start, "outgoing": first},
        {"position": end, "incoming": second, "outgoing": end},
    ]}


def notes(name, curve, color, extend=(False, False), region=FULL, lines=True, seed=1,
          **more):
    staff = {"enabled": lines, "spacing": 22, "width": 3, "color": color, "opacity": 0.75}
    if extend[0]:
        staff["extendStart"] = True
    if extend[1]:
        staff["extendEnd"] = True
    return {
        "type": "musicNotes", "name": name, "region": region,
        "musicNotes": {"count": 8, "size": 52, "color": color, "opacity": 1,
                       "direction": 90, "speed": 70, "hover": False, "rotation": False,
                       "seed": seed, "symbols": ["quarter", "eighth", "double"]},
        "path": curve, "staff": staff, **more,
    }


def line(start, end, **options):
    third = [start[i] + (end[i] - start[i]) / 3 for i in range(2)]
    twothirds = [start[i] + (end[i] - start[i]) * 2 / 3 for i in range(2)]
    return path(start, third, twothirds, end, **options)


def scenes():
    # The coordinate origin is the lower left image corner.
    yield "slanted", "K5 1 – Schräge Enden (Optionen aus)", [
        notes("Zum unteren Rand", path([0.12, 0.75], [0.3, 0.8], [0.45, 0.3], [0.68, 0.0]),
              GOLD),
        notes("Zum rechten Rand", path([0.45, 0.95], [0.65, 0.95], [0.8, 0.75], [1.0, 0.45]),
              BLUE, seed=2),
    ]
    yield "ends", "K5 2 – Anfang, Ende, beide", [
        notes("Ohne Verlängerung", line([0.3, 0.8], [0.7, 0.9]), GOLD),
        notes("Nur Anfang", line([0.3, 0.57], [0.7, 0.67]), BLUE, (True, False), seed=2),
        notes("Nur Ende", line([0.3, 0.34], [0.7, 0.44]), ROSE, (False, True), seed=3),
        notes("Beide Enden", line([0.3, 0.11], [0.7, 0.21]), GREEN, (True, True), seed=4),
    ]
    yield "perspective", "K5 3 – Perspektive und Richtung", [
        notes("Nach hinten kleiner",
              path([0.2, 0.62], [0.4, 0.95], [0.6, 0.65], [0.8, 0.82]), GOLD, (True, True),
              perspective={"enabled": True, "start": 160, "end": 40}),
        notes("Rückwärts, nach hinten größer",
              path([0.2, 0.18], [0.4, 0.5], [0.6, 0.05], [0.8, 0.35], direction="reverse"),
              BLUE, (True, True), seed=2,
              perspective={"enabled": True, "start": 50, "end": 150}),
    ]
    yield "depth", "K5 4 – Tiefenverdeckung", [
        notes("Links hinten, rechts vorn", line([0.25, 0.65], [0.75, 0.75]), GOLD,
              (True, True), depth={"enabled": True, "target": DEPTH_TARGET, "start": "behind",
                                   "changes": [{"position": 50, "side": "inFront"}],
                                   "includesStaff": True}),
        notes("Nur Noten wechseln", line([0.25, 0.25], [0.75, 0.35]), BLUE, (True, True),
              seed=2, depth={"enabled": True, "target": DEPTH_TARGET, "start": "inFront",
                             "changes": [{"position": 50, "side": "behind"}]}),
    ]
    closed = {"enabled": True, "closed": True, "direction": "forward", "anchors": [
        {"position": [0.38, 0.5], "incoming": [0.38, 0.25], "outgoing": [0.38, 0.75]},
        {"position": [0.14, 0.5], "incoming": [0.14, 0.75], "outgoing": [0.14, 0.25]},
    ]}
    yield "special", "K5 5 – Sonderfälle", [
        notes("Geschlossener Pfad", closed, GOLD, (True, True)),
        notes("Senkrecht", line([0.55, 0.3], [0.55, 0.7]), BLUE, (True, True), seed=2),
        notes("Ende außerhalb des Bildes", line([0.0, 0.5], [0.6, 0.65]), ROSE,
              (True, True), seed=3,
              region={"x": 1500, "y": 0, "width": 900, "height": 1080}),
        notes("Linien ausgeblendet", line([0.65, 0.12], [0.9, 0.2]), GREEN, (True, True),
              lines=False, seed=4),
    ]
    yield "direction", "K5a 6 – Bewegungsrichtung", [
        notes("Vorwärts, nur Anfang", line([0.3, 0.8], [0.7, 0.9]), GOLD, (True, False)),
        notes("Rückwärts, nur Anfang", line([0.3, 0.57], [0.7, 0.67], direction="reverse"),
              BLUE, (True, False), seed=2),
        notes("Vorwärts, nur Ende", line([0.3, 0.34], [0.7, 0.44]), ROSE, (False, True),
              seed=3),
        notes("Rückwärts, nur Ende", line([0.3, 0.11], [0.7, 0.21], direction="reverse"),
              GREEN, (False, True), seed=4),
    ]


def main(out):
    library_root = out / "Test-Mediathek"
    shutil.rmtree(library_root, ignore_errors=True)
    support = library_root / "Library" / "Application Support" / "Wupsy"
    full = {"center": [960, 540], "size": [1920, 1080]}
    library = []
    for name, title, layers in scenes():
        identifier = str(uuid.uuid5(uuid.NAMESPACE_URL, "wupsy-k5/" + name)).upper()
        folder = support / "Wallpapers" / "WSS" / identifier
        (folder / "assets").mkdir(parents=True)
        png(folder / "assets" / "background.png", 1920, 1080, background)
        images = [{"image": "assets/background.png", "transform": full,
                   "composition": "replace"}]
        if name == "depth":
            png(folder / "assets" / "pillars.png", 1920, 1080, pillars)
            layers = layers + [{"image": "assets/pillars.png", "transform": full,
                                "composition": "sourceOver", "name": "Säulen (Vordergrund)",
                                "depthID": DEPTH_TARGET}]
        scene = {"format": "wss-scene", "version": 1, "title": title,
                 "canvas": {"width": 1920, "height": 1080},
                 "background": [0.03, 0.04, 0.06], "layers": images + layers}
        (folder / "scene.wss.json").write_text(json.dumps(scene, indent=1, ensure_ascii=False))
        library.append({"title": title, "kind": "scene", "id": identifier,
                        "ownership": "managed",
                        "managed": {"entry": "scene.wss.json",
                                    "directory": "WSS/" + identifier},
                        "sceneSource": "nativeWSS"})
    (support / "library.json").write_text(json.dumps(library, indent=1, ensure_ascii=False))
    (support / "playlists.json").write_text('{"version": 1, "definitions": []}')
    print(f"{len(library)} wallpapers in {library_root}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(Path(sys.argv[1]).resolve())
