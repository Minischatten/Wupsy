#!/usr/bin/env python3
"""Measurement scenes for drops with a target puddle (order T4), derived from the test wallpaper.

Writes scene folders (scene.wss.json plus the assets of WSS-Slime-Target-v1) into the given
directory. Pairs without and with the link, so that a reference build without the feature can run
the unlinked ones. Standard library only. Usage:
    python3 scripts/generate-wss-slime-target-performance-fixtures.py OUT_DIR

* direct-off, direct-on:  one direct drop source
* hang-off, hang-on:      one hanging filament source
* load-off, load-on:      ten short interval direct drop sources on one puddle (shared budget)
"""

import copy
import json
import shutil
import sys
from pathlib import Path

SOURCE = Path(__file__).resolve().parent.parent / "Test-Wallpaper" / "WSS-Slime-Target-v1"


def scene(sources, linked):
    document = json.loads((SOURCE / "scene.wss.json").read_text())
    layers = document["layers"]
    floor, puddle = layers[0], layers[1]
    if not linked:
        puddle.pop("puddleID", None)
    document["layers"] = [floor, puddle]
    for source in sources:
        if not linked:
            source["slime"].pop("targetPuddle", None)
        document["layers"].append(source)
    return document


def main(out):
    out = Path(out)
    base = json.loads((SOURCE / "scene.wss.json").read_text())["layers"]
    direct, hanging = base[2], base[3]
    crowd = []
    for index in range(10):
        copy_ = copy.deepcopy(direct)
        copy_["name"] = f"Quelle {index}"
        copy_["transform"]["center"][0] = 500 + 50 * index
        copy_["transform"]["size"] = [32, 16]
        copy_["slime"].update({"distance": 560, "dropInterval": 0.7, "intervalVariation": 0,
                               "variationSeed": 20 + index})
        crowd.append(copy_)
    jobs = {
        "direct": [direct], "hang": [hanging], "load": crowd,
    }
    for name, sources in jobs.items():
        for suffix, linked in (("off", False), ("on", True)):
            folder = out / f"{name}-{suffix}"
            if folder.exists():
                shutil.rmtree(folder)
            shutil.copytree(SOURCE / "assets", folder / "assets")
            document = scene(copy.deepcopy(sources), linked)
            (folder / "scene.wss.json").write_text(json.dumps(document, indent=2))


if __name__ == "__main__":
    main(sys.argv[1])
