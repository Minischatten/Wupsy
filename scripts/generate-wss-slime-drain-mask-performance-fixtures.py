#!/usr/bin/env python3
"""Synthetic scenes for the performance comparison of the mask based slime drain (order G4).

Writes WSS v1 projects (2560 x 1440 canvas, the synthetic background of the other Slime
performance scenes) into the output directory. Scene names: P = puddle without a drain,
D = with a drain mask; motion L (none: static lowering), WD / WS (waves, direct / smooth
flow), CD / CS (waves with surface detail); suffix A = a source outside the canvas keeps the
scene animated anyway, S = the drain is the only animated content; r = refraction.
Deterministic; standard library only. Usage:
    python3 scripts/generate-wss-slime-drain-mask-performance-fixtures.py OUTPUT_DIR
"""

import importlib.util
import json
import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location(
    "slimeperf", HERE / "generate-wss-slime-performance-fixtures.py")
perf = importlib.util.module_from_spec(spec)
spec.loader.exec_module(perf)

W, H = perf.W, perf.H
AW, AH = 800, 400  # painted area in canvas pixels


def box(cx, cy, hx, hy, corner):
    def sdf(x, y):
        qx, qy = abs(x - cx) - hx + corner, abs(y - cy) - hy + corner
        return math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - corner
    return sdf


def circle(cx, cy, r):
    return lambda x, y: math.hypot(x - cx, y - cy) - r


def slime_sdf(x, y):
    shapes = [circle(230, 200, 170), circle(520, 190, 150), circle(640, 240, 110)]
    d = shapes[0](x, y)
    for s in shapes[1:]:
        e = s(x, y)
        h = max(60 - abs(d - e), 0) / 60
        d = min(d, e) - h * h * 60 / 4
    return d


def opening_sdf(x, y):
    slots = [box(120 + 26 * i, 200, 6, 70, 6)(x, y) for i in range(5)]
    return min(slots + [circle(560, 170, 22)(x, y)])


def mask(sdf):
    rows = []
    for j in range(AH):
        row = bytearray(AW)
        for i in range(AW):
            row[i] = int(round(255 * max(0.0, min(1.0, 0.5 - sdf(i + 0.5, j + 0.5)))))
        rows.append(row)
    return perf.png(AW, AH, 0, rows)


def puddle(drain, refraction):
    layer = perf.puddle(1280, 720, width=AW, height=AH, painted=False, seed=3)
    layer["shape"] = "custom"
    layer["mask"] = definition("slime.png")
    if refraction:
        layer["puddle"]["refraction"] = True
        layer["puddle"]["opacity"] = 0.6
    if drain is not None:
        layer["drainMask"] = definition("drain.png")
        if drain:
            layer["drain"] = drain
    return layer


def definition(name):
    return {"asset": "assets/" + name, "encoding": "image", "width": AW, "height": AH,
            "uvScale": [1, 1], "filter": "linear", "edge": "clamp", "mipmapped": False}


MOTIONS = {
    "L": {"motion": "none"},
    "WD": {"motion": "waves", "field": "direct"},
    "WS": {"motion": "waves"},
    "CD": {"field": "direct"},
    "CS": {},
}


def scenes():
    result = {}
    for refraction in (False, True):
        suffix = "r" if refraction else ""
        result["P0" + suffix] = [puddle(None, refraction)]
        result["PA" + suffix] = [puddle(None, refraction), perf.keep_running()]
        for name, drain in MOTIONS.items():
            result[f"D{name}S{suffix}"] = [puddle(drain, refraction)]
            result[f"D{name}A{suffix}"] = [puddle(drain, refraction), perf.keep_running()]
    # A drain mask without effect: apart from the slime.
    return result


def main():
    out = Path(sys.argv[1])
    background = perf.background_png()
    slime, opening = mask(slime_sdf), mask(opening_sdf)
    for name, layers in scenes().items():
        folder = out / name
        (folder / "assets").mkdir(parents=True, exist_ok=True)
        (folder / "assets" / "background.png").write_bytes(background)
        (folder / "assets" / "slime.png").write_bytes(slime)
        if any("drainMask" in layer for layer in layers):
            (folder / "assets" / "drain.png").write_bytes(opening)
        scene = {"format": "wss-scene", "version": 1, "title": "Drain Mask Performance " + name,
                 "canvas": {"width": W, "height": H},
                 "layers": [{"type": "image", "name": "Synthetic background",
                             "image": "assets/background.png",
                             "transform": {"center": [W / 2, H / 2], "size": [W, H]},
                             "composition": "replace"}] + layers}
        (folder / "scene.wss.json").write_text(json.dumps(scene, indent=1) + "\n")
    print(f"{len(scenes())} scenes written to {out}")


if __name__ == "__main__":
    main()
