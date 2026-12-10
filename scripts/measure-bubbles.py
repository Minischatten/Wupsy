#!/usr/bin/env python3
"""B2e: runs the scenarios of the bubble prototype, one process each, and collects the RESULT lines.

Usage: caffeinate -dis python3 scripts/measure-bubbles.py [APP_BINARY] [OUT_FILE]
Each scenario: 3 s warm-up, one vmmap snapshot, 12 s sample, offscreen 2560 x 1440 at 30 FPS.
"""
import subprocess
import sys
import time
from pathlib import Path

binary = sys.argv[1] if len(sys.argv) > 1 else "dist/B2e/BubblePreview.app/Contents/MacOS/BubblePreview"
out = Path(sys.argv[2] if len(sys.argv) > 2 else "dist/B2e/results/matrix.txt")
out.parent.mkdir(parents=True, exist_ok=True)

STD = ["--slots", "40"]
S = lambda *a: list(a)
scenarios = [
    # Reference without bubbles
    ("ref slots0 R0", S("--slots", "0")),
    ("ref slots0 R1", S("--slots", "0", "--refract", "1")),
    ("ref slots0 R2", S("--slots", "0", "--refract", "2")),
    # Materials, same count and sizes, R0
    ("mat A", S("--material", "A", *STD)),
    ("mat B", S("--material", "B", *STD)),
    ("mat C film0", S("--material", "C", "--film", "0", *STD)),
    ("mat C F1", S("--material", "C", "--film", "1", *STD)),
    ("mat C F2", S("--material", "C", "--film", "2", *STD)),
    # Refraction, standard load
    ("refr B R0", S("--material", "B", *STD)),
    ("refr B R1", S("--material", "B", "--refract", "1", *STD)),
    ("refr B R2", S("--material", "B", "--refract", "2", *STD)),
    ("refr C-F2 R0", S("--material", "C", *STD)),
    ("refr C-F2 R1", S("--material", "C", "--refract", "1", *STD)),
    ("refr C-F2 R2", S("--material", "C", "--refract", "2", *STD)),
    # Refraction, small bubbles spread widely against few very large ones
    ("small60 B R0", S("--material", "B", "--slots", "60", "--size", "10,30")),
    ("small60 B R2", S("--material", "B", "--slots", "60", "--size", "10,30", "--refract", "2")),
    ("huge5 B R0", S("--material", "B", "--slots", "5", "--size", "300,420")),
    ("huge5 B R1", S("--material", "B", "--slots", "5", "--size", "300,420", "--refract", "1")),
    ("huge5 B R2", S("--material", "B", "--slots", "5", "--size", "300,420", "--refract", "2")),
    # Count and covered area (material B, R0, then R2 for the heavy ones)
    ("few small 10", S("--material", "B", "--slots", "10", "--size", "10,30")),
    ("many small 512", S("--material", "B", "--slots", "512", "--size", "8,24")),
    ("medium 60x30-90", S("--material", "B", "--slots", "60", "--size", "30,90")),
    ("medium200 30-90", S("--material", "B", "--slots", "200", "--size", "30,90")),
    ("high 512x30-120 R0", S("--material", "B", "--slots", "512", "--size", "30,120")),
    ("high 512x30-120 R2", S("--material", "B", "--slots", "512", "--size", "30,120", "--refract", "2")),
    ("high C-F2 512x30-120 R0", S("--material", "C", "--slots", "512", "--size", "30,120")),
    ("high C-F2 512x30-120 R2", S("--material", "C", "--slots", "512", "--size", "30,120", "--refract", "2")),
    ("huge40 R0", S("--material", "C", "--slots", "40", "--size", "250,400")),
    # Bursting (material C)
    ("pop none (fade)", S("--material", "C", "--end", "1", *STD)),
    ("pop P0", S("--material", "C", "--end", "2", "--popd", "0.25", *STD)),
    ("pop P1", S("--material", "C", "--end", "3", "--popd", "0.25", *STD)),
    ("pop P2 8 droplets", S("--material", "C", "--end", "4", "--popd", "0.25", "--droplets", "8", *STD)),
    ("pop P2 12 droplets", S("--material", "C", "--end", "4", "--popd", "0.25", "--droplets", "12", *STD)),
    ("pop P3", S("--material", "C", "--end", "5", "--popd", "0.25", *STD)),
    ("pop none dense life2", S("--material", "C", "--end", "1", "--slots", "200", "--life", "2")),
    ("pop P2 dense life2 popd1", S("--material", "C", "--end", "4", "--slots", "200", "--life", "2", "--popd", "1.0", "--droplets", "12")),
    ("pop P2 dense life2 popd1 R2", S("--material", "C", "--end", "4", "--slots", "200", "--life", "2", "--popd", "1.0", "--droplets", "12", "--refract", "2")),
]
repeat = {"ref slots0 R0", "mat A", "mat B", "mat C F1", "mat C F2", "refr B R0", "refr B R1", "refr B R2",
          "refr C-F2 R2", "high 512x30-120 R0", "high 512x30-120 R2"}
runs = scenarios + [s for s in reversed(scenarios) if s[0] in repeat]
started = time.time()
with out.open("a") as f:
    f.write(f"# started {time.ctime()} binary {binary}\n")
    for i, (name, args) in enumerate(runs):
        label = f"{i:02d} {name}" + (" (repeat)" if i >= len(scenarios) else "")
        r = subprocess.run([binary, "--measure", label, "--seconds", "12", "--warm", "3", *args],
                           capture_output=True, text=True, timeout=180)
        lines = [l for l in r.stdout.splitlines() if l.startswith("RESULT")]
        f.write((lines[-1] if lines else f"FAILED {label}: {r.stderr[-200:]}") + "\n")
        f.flush()
    f.write(f"# finished after {time.time() - started:.0f} s\n")
