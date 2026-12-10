#!/usr/bin/env python3
"""Generates the synthetic bubble test wallpapers in Test-Wallpaper/ (original, no third-party data)."""
import json, math, os, shutil, struct, sys, zlib

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Test-Wallpaper")
PRESETS = json.load(open(sys.argv[1]))  # preset configurations dumped from the app model

def png(path, w, h, pixel):
    rows = bytearray()
    for y in range(h):
        rows.append(0)
        for x in range(w):
            rows += bytes(pixel(x, y))
    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d))
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    data += chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b"")
    open(path, "wb").write(data)

def backdrop(x, y):
    # Colored rings, stripes and a horizon: plenty of structure to see refraction.
    r = math.hypot(x - 800, y - 450)
    ring = 0.5 + 0.5 * math.sin(r / 22)
    stripe = 0.5 + 0.5 * math.sin((x + y) / 17)
    sky = y / 900
    return (int(40 + 150 * ring * (1 - sky)), int(60 + 120 * stripe), int(110 + 110 * sky))

def layer_image(asset):
    return {"image": asset, "transform": {"center": [800, 450], "size": [1600, 900]},
            "composition": "replace"}

def bubbles(preset, **over):
    c = dict(PRESETS[preset]); c.update(over)
    return {"type": "bubbles", "visible": True, "bubbles": c}

def write(name, title, layers, readme, assets=("background.png",), extra=None):
    d = os.path.join(ROOT, name)
    os.makedirs(os.path.join(d, "assets"), exist_ok=True)
    for a in assets:
        png(os.path.join(d, "assets", a), 1600, 900, backdrop)
    scene = {"format": "wss-scene", "version": 1, "title": title,
             "canvas": {"width": 1600, "height": 900}, "background": [0.03, 0.04, 0.06],
             "layers": layers}
    json.dump(scene, open(os.path.join(d, "scene.wss.json"), "w"), indent=2)
    open(os.path.join(d, "README.md"), "w").write(readme)

BG = layer_image("assets/background.png")
LEGAL = "Original synthetic Wupsy fixture under the repository LICENSE. All images are generated.\n\n"

write("WSS-Bubbles-Materials-v1", "Bubbles Materials", [
    BG,
    bubbles("decorative", slots=24, source="region", regionX=0, regionY=600, regionWidth=1600, regionHeight=300, seed=11),
    bubbles("airBubble", slots=24, source="region", regionX=0, regionY=300, regionWidth=1600, regionHeight=300, seed=12, direction=0, buoyancy=20),
    bubbles("soap", slots=24, source="region", regionX=0, regionY=0, regionWidth=1600, regionHeight=300, seed=13),
], "# Bubbles: materials (B3)\n\n" + LEGAL +
   "Three bands, one per material: decorative (top), underwater air bubbles (middle), soap bubbles with film F2 (bottom). No refraction.\n\n"
   "Drei Bänder, je ein Material: dekorativ (oben), Luftblasen unter Wasser (Mitte), Seifenblasen mit Film F2 (unten). Keine Brechung.\n")

write("WSS-Bubbles-Refraction-v1", "Bubbles Refraction", [
    BG,
    bubbles("airBubble", slots=14, source="region", regionX=0, regionY=0, regionWidth=800, regionHeight=900, seed=21,
            refraction="image", refractionImage="assets/background.png", refractionStrength=0.35),
    bubbles("soap", slots=14, source="region", regionX=800, regionY=0, regionWidth=800, regionHeight=900, seed=22,
            refraction="scene", refractionStrength=0.35),
], "# Bubbles: refraction (B3)\n\n" + LEGAL +
   "Left: air bubbles refracting the image layer (R1). Right: soap bubbles refracting the whole scene (R2).\n\n"
   "Links: Luftblasen brechen die Bildebene (R1). Rechts: Seifenblasen brechen die ganze Szene (R2).\n")

write("WSS-Bubbles-Burst-v1", "Bubbles Burst", [
    BG,
    bubbles("soap", slots=40, source="line", sourceX=800, sourceY=60, lineLength=1200, lineAngle=0, life=6, lifeSpread=0.5,
            end="tearDroplets", popShare=1, popDuration=0.45, dropletCount=8, seed=31),
], "# Bubbles: bursting with droplets (B3)\n\n" + LEGAL +
   "Soap bubbles rise from a line at the bottom and tear with droplets.\n\n"
   "Seifenblasen steigen von einer Linie am unteren Rand auf und reißen mit Tröpfchen.\n")

write("WSS-Bubbles-Budget-v1", "Bubbles Budget", [
    BG,
    bubbles("decorative", slots=256, seed=41, sizeMin=10, sizeMax=40, life=10),
    bubbles("soap", slots=256, seed=42, sizeMin=10, sizeMax=40, life=10, refraction="scene", refractionStrength=0.3),
], "# Bubbles: scene budget (B3)\n\n" + LEGAL +
   "Two layers with 256 slots each, exactly the scene limit of 512 slots.\n\n"
   "Zwei Ebenen mit je 256 Plätzen, genau die Szenengrenze von 512 Plätzen.\n")

# Combination with refracting Slime: the existing refraction fixture plus a bubble layer.
src = os.path.join(ROOT, "WSS-Slime-Refraction-Depth-v1")
dst = os.path.join(ROOT, "WSS-Bubbles-Slime-v1")
if os.path.isdir(src):
    shutil.rmtree(dst, ignore_errors=True)
    shutil.copytree(src, dst)
    scene = json.load(open(os.path.join(dst, "scene.wss.json")))
    scene["title"] = "Bubbles with refracting Slime"
    scene["layers"].append(bubbles("soap", slots=20, seed=51, refraction="scene", refractionStrength=0.3,
                                   sizeMin=20, sizeMax=60))
    json.dump(scene, open(os.path.join(dst, "scene.wss.json"), "w"), indent=2)
    open(os.path.join(dst, "README.md"), "w").write(
        "# Bubbles with refracting Slime (B3)\n\n" + LEGAL +
        "The refracting Slime fixture with an added soap bubble layer that refracts the whole scene; both share the scene copy.\n\n"
        "Die brechende Slime-Vorlage mit einer zusätzlichen Seifenblasen-Ebene, die die ganze Szene bricht; beide teilen die Szenenkopie.\n")
