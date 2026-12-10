#!/usr/bin/env python3
"""Productive performance check of the bubble layer. Synthetic scenes only.

    python3 scripts/benchmark-bubbles.py scenes      write the test scenes
    python3 scripts/benchmark-bubbles.py build       build the measurement harness (Release)
    python3 scripts/benchmark-bubbles.py offscreen   each scene in its own process, no window
    python3 scripts/benchmark-bubbles.py lifecycle   switches, B3 probe replay, painted mask, empty start
    python3 scripts/benchmark-bubbles.py app         the Release app's --benchmark mode (screen)
    python3 scripts/benchmark-bubbles.py editor      editor window with canvas and preview (screen)
    python3 scripts/benchmark-bubbles.py desktop     desktop renderer, switches, long run (screen)

Results go to dist/B5a/results (not versioned). `app`, `editor` and `desktop` need an
unlocked screen and no other running Wupsy; they keep the display awake while they run.
"""
import json
import math
import os
import shutil
import struct
import subprocess
import sys
import time
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BASE = ROOT / "dist" / "B5a"
SCENES = BASE / "scenes"
RESULTS = BASE / "results"
HARNESS = ROOT / "scripts" / "bubble-benchmark-harness.swift"
HARNESS_FOLDER = BASE / "harness"
APP = BASE / "Wupsy.app"

OFFSCREEN = [
    "ref", "decorative-40", "air-40", "soap-40", "soap-120", "soap-512", "small-512",
    "large-5", "dense-512",
    "refraction-none", "refraction-image", "refraction-scene", "refraction-scene-hidden",
    "split-none-two", "refraction-scene-two", "refraction-scene-four", "refraction-scene-eight",
    "slime", "slime-bubbles-none", "slime-bubbles-scene",
    "burst-fade", "burst-tear", "burst-droplets", "burst-droplets-hidden",
    "mask-region", "mask-one", "mask-three-same", "mask-three-different",
]
ORIGINAL = ["ref", "soap-40", "soap-120", "dense-512", "refraction-image", "refraction-scene",
            "refraction-scene-eight", "slime-bubbles-scene", "burst-droplets"]
ECO = ["ref", "soap-120", "refraction-scene", "refraction-scene-eight"]
REPEAT = ["ref", "soap-120", "refraction-scene", "burst-droplets", "burst-fade", "mask-one",
          "mask-region"]
APP_BALANCED = ["ref", "decorative-40", "air-40", "soap-40", "soap-120", "soap-512", "large-5",
                "dense-512", "refraction-image", "refraction-scene", "refraction-scene-eight",
                "slime-bubbles-scene", "burst-droplets", "mask-one"]
APP_ORIGINAL = ["ref", "soap-120", "refraction-scene", "dense-512"]


def png(path, width, height, pixel, gray=False):
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for x in range(width):
            rows += bytes(pixel(x, y))

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    header = struct.pack(">IIBBBBB", width, height, 8, 0 if gray else 2, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
                     + chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b""))


def backdrop(x, y):
    ring = 0.5 + 0.5 * math.sin(math.hypot(x - 960, y - 540) / 26)
    stripe = 0.5 + 0.5 * math.sin((x + y) / 21)
    sky = y / 1080
    return (int(40 + 150 * ring * (1 - sky)), int(60 + 120 * stripe), int(110 + 110 * sky))


def presets():
    """The three materials as the app stores them, from the tracked B3 wallpaper."""
    scene = json.loads((ROOT / "Test-Wallpaper/WSS-Bubbles-Materials-v1/scene.wss.json").read_text())
    found = {}
    for key, layer in zip(("decorative", "airBubble", "soap"), scene["layers"][1:]):
        found[key] = dict(layer["bubbles"], slots=40, source="scene", seed=1, direction=0,
                          buoyancy=0, sizeMin=14, sizeMax=70, life=14, lifeSpread=0.3,
                          end="fade", emptyStart=False, refraction="none")
    return found


def write_scenes():
    shutil.rmtree(SCENES, ignore_errors=True)
    scratch = SCENES / "assets"
    scratch.mkdir(parents=True)
    png(scratch / "background.png", 1920, 1080, backdrop)
    # Three painted masks of the size the editor creates: soft discs at different places.
    for index, (cx, cy) in enumerate(((130, 90), (260, 160), (390, 210))):
        png(scratch / f"mask{index}.png", 512, 288,
            lambda x, y: (max(0, min(255, int(255 * (1.4 - math.hypot(x - cx, y - cy) / 70)))),),
            gray=True)
    p = presets()

    def bubbles(preset="soap", mask=None, visible=True, **over):
        layer = {"type": "bubbles", "visible": visible, "bubbles": dict(p[preset], **over)}
        if mask is not None:
            layer["mask"] = {"asset": f"assets/mask{mask}.png", "encoding": "image", "width": 512,
                             "height": 288, "uvScale": [1, 1], "filter": "linear",
                             "edge": "clamp", "mipmapped": False}
        return layer

    image = {"image": "assets/background.png",
             "transform": {"center": [960, 540], "size": [1920, 1080]}, "composition": "replace"}
    refract = dict(refraction="scene", refractionStrength=0.3)
    through = dict(refraction="image", refractionImage="assets/background.png",
                   refractionStrength=0.3)
    burst = dict(slots=120, life=4, popDuration=0.45, popShare=1, dropletCount=8)

    def split(count, slots, **over):
        return [bubbles(slots=slots, seed=5 + i, **over) for i in range(count)]

    region = dict(source="region", regionX=240, regionY=180, regionWidth=960, regionHeight=540)
    scenes = {
        "ref": [],
        "decorative-40": [bubbles("decorative")],
        "air-40": [bubbles("airBubble")],
        "soap-40": [bubbles()],
        "soap-120": [bubbles(slots=120)],
        "soap-512": [bubbles(slots=512)],
        "small-512": [bubbles(slots=512, sizeMin=5, sizeMax=16)],
        "large-5": [bubbles(slots=5, sizeMin=300, sizeMax=400)],
        "dense-512": [bubbles(slots=512, sizeMin=30, sizeMax=120)],
        "refraction-none": [bubbles(slots=120)],
        "refraction-image": [bubbles(slots=120, **through)],
        "refraction-scene": [bubbles(slots=120, **refract)],
        "refraction-scene-hidden": [bubbles(slots=120, visible=False, **refract),
                                    bubbles(slots=120)],
        "split-none-two": split(2, 60),
        "refraction-scene-two": split(2, 60, **refract),
        "refraction-scene-four": split(4, 30, **refract),
        "refraction-scene-eight": split(8, 64, **refract),
        "burst-fade": [bubbles(end="fade", **burst)],
        "burst-tear": [bubbles(end="tear", **burst)],
        "burst-droplets": [bubbles(end="tearDroplets", **burst)],
        "burst-droplets-hidden": [bubbles(end="tearDroplets", visible=False, **burst),
                                  bubbles(slots=120)],
        "mask-region": [bubbles(slots=120, **region)],
        "mask-one": [bubbles(slots=120, mask=0, source="mask")],
        "mask-three-same": [bubbles(slots=40, mask=0, source="mask", seed=5 + i) for i in range(3)],
        "mask-three-different": [bubbles(slots=40, mask=i, source="mask", seed=5 + i)
                                 for i in range(3)],
        "start-distributed": [bubbles(slots=120, emptyStart=False)],
        "start-empty": [bubbles(slots=120, emptyStart=True)],
        "long-run": [bubbles(slots=80, end="tearDroplets", life=8, **refract),
                     bubbles("airBubble", slots=60, mask=0, source="mask", seed=9)],
        "editor-reference": [],
        "editor-plain": [bubbles(slots=120)],
        "editor-bubbles": [bubbles(slots=80, **refract),
                           bubbles("airBubble", slots=60, mask=0, source="mask", seed=9),
                           bubbles("decorative", slots=60, source="line", sourceX=960,
                                   sourceY=100, lineLength=1200, seed=11)],
    }
    for name, layers in scenes.items():
        folder = SCENES / "Wallpapers" / "WSS" / name
        shutil.copytree(scratch, folder / "assets")
        scene = {"format": "wss-scene", "version": 1, "title": name,
                 "canvas": {"width": 1920, "height": 1080}, "background": [0.03, 0.04, 0.06],
                 "layers": [image] + layers}
        (folder / "scene.wss.json").write_text(json.dumps(scene, indent=1))
    # Refracting Slime, without and with bubbles, from the tracked combination wallpaper.
    source = ROOT / "Test-Wallpaper/WSS-Bubbles-Slime-v1"
    for name, refraction in (("slime", None), ("slime-bubbles-none", "none"),
                             ("slime-bubbles-scene", "scene")):
        folder = SCENES / "Wallpapers" / "WSS" / name
        shutil.copytree(source, folder)
        scene = json.loads((folder / "scene.wss.json").read_text())
        others = [l for l in scene["layers"] if l.get("type") != "bubbles"]
        own = [l for l in scene["layers"] if l.get("type") == "bubbles"]
        if refraction:
            own[0]["bubbles"].update(slots=120, refraction=refraction)
            others += own
        scene["layers"] = others
        scene["title"] = name
        (folder / "scene.wss.json").write_text(json.dumps(scene, indent=1))
    shutil.rmtree(scratch)
    print(f"{len(scenes) + 3} scenes in {SCENES}")


def build():
    source = HARNESS_FOLDER / "src"
    shutil.rmtree(source, ignore_errors=True)
    files = [ROOT / "Package.swift"] + sorted(
        f for f in (ROOT / "Sources").rglob("*") if f.is_file() and f.name != ".DS_Store")
    for path in files:
        target = source / path.relative_to(ROOT)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, target)
    tests = source / "Tests" / "WupsyTests"
    tests.mkdir(parents=True)
    shutil.copy2(HARNESS, tests / HARNESS.name)
    run = subprocess.run(swift("build", "--build-tests", "--jobs", "6"),
                         stdout=(HARNESS_FOLDER / "build.log").open("w"),
                         stderr=subprocess.STDOUT)
    sys.exit(run.returncode)


def swift(action, *extra):
    return ["swift", action, "-c", "release", "-Xswiftc", "-enable-testing",
            "--package-path", str(HARNESS_FOLDER / "src"),
            "--scratch-path", str(HARNESS_FOLDER / "build"), *extra]


def harness(block, test, out, **env):
    """One harness test in its own process."""
    out.parent.mkdir(parents=True, exist_ok=True)
    values = dict(os.environ, BB_BLOCK=block, BB_SCENES=str(SCENES), BB_OUT=str(out),
                  **{k: str(v) for k, v in env.items()})
    run = subprocess.run(swift("test", "--skip-build", "--filter",
                               f"BubbleBenchmarkHarness/{test}"),
                         env=values, capture_output=True, text=True, timeout=1500)
    ok = run.returncode == 0 and out.exists()
    print(("ok     " if ok else "FAILED ") + out.name, flush=True)
    if not ok:
        out.with_suffix(".log").write_text(run.stdout[-6000:] + run.stderr[-3000:])


def offscreen():
    runs = [(name, 2560, 1440, "") for name in OFFSCREEN]
    runs += [(name, 3840, 2160, "") for name in ORIGINAL]
    runs += [(name, 1280, 720, "") for name in ECO]
    runs += [(name, 2560, 1440, "-repeat") for name in reversed(REPEAT)]
    for name, width, height, suffix in runs:
        harness("scene", "testScene", RESULTS / "offscreen" / f"{name}-{width}{suffix}.json",
                BB_SCENE=name, BB_W=width, BB_H=height, BB_SECONDS=8)


def lifecycle():
    names = ("ref,refraction-none,refraction-image,refraction-scene,refraction-none,"
             "refraction-scene,refraction-scene-hidden,refraction-scene-eight,burst-droplets,"
             "slime-bubbles-scene,mask-three-different,ref")
    harness("lifecycle", "testLifecycle", RESULTS / "lifecycle.json", BB_NAMES=names, BB_CYCLES=10)
    # The same with bubbles never refracting, as the reference for what repeats on its own.
    harness("lifecycle", "testLifecycle", RESULTS / "lifecycle-reference.json",
            BB_NAMES=",".join(["ref", "refraction-none"] * 6), BB_CYCLES=10)
    replay = ("ref,soap-120,refraction-image,refraction-scene,refraction-scene-two,"
              "burst-droplets,soap-120,ref")
    for pool, stills in ((0, 1), (1, 1), (0, 0), (1, 0)):
        harness("replay", "testProbeReplay", RESULTS / f"replay-pool{pool}-stills{stills}.json",
                BB_NAMES=replay, BB_POOL=pool, BB_STILLS=stills)
    harness("mask", "testMask", RESULTS / "mask.json")
    harness("restart", "testRestart", RESULTS / "restart.json")


def screen_ready():
    others = subprocess.run(["pgrep", "-x", "Wupsy"], capture_output=True, text=True).stdout.split()
    if others:
        sys.exit(f"Wupsy is running (pid {', '.join(others)}). Quit it first.")
    locked = subprocess.run(["ioreg", "-n", "Root", "-d1", "-a"], capture_output=True,
                            text=True).stdout
    if "CGSSessionScreenIsLocked" in locked and "<true/>" in locked.split(
            "CGSSessionScreenIsLocked", 1)[1][:40]:
        sys.exit("The screen is locked.")


def awake():
    """Keeps the display awake as long as this script runs."""
    return subprocess.Popen(["caffeinate", "-dis", "-w", str(os.getpid())])


def app():
    screen_ready()
    keep = awake()
    try:
        runs = [(n, "balanced") for n in APP_BALANCED] + [(n, "original") for n in APP_ORIGINAL]
        for name, quality in runs:
            out = RESULTS / "app" / f"{name}-{quality}.json"
            out.parent.mkdir(parents=True, exist_ok=True)
            scene = SCENES / "Wallpapers" / "WSS" / name
            subprocess.run([str(APP / "Contents/MacOS/Wupsy"), "--benchmark", str(scene),
                            "--report", str(out), "--quality", quality, "--seconds", "10"],
                           capture_output=True, timeout=120)
            print(("ok     " if out.exists() else "FAILED ") + out.name, flush=True)
            time.sleep(1)
    finally:
        keep.terminate()


def screen_block(block, test, **env):
    screen_ready()
    keep = awake()
    try:
        harness(block, test, RESULTS / f"{block}.json", **env)
    finally:
        keep.terminate()


actions = {
    "scenes": write_scenes, "build": build, "offscreen": offscreen, "lifecycle": lifecycle,
    "app": app, "editor": lambda: screen_block("editor", "testEditor"),
    "desktop": lambda: screen_block("desktop", "testDesktop", BB_MINUTES=8),
}
if len(sys.argv) != 2 or sys.argv[1] not in actions:
    sys.exit(__doc__)
actions[sys.argv[1]]()
