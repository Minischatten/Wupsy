#!/usr/bin/env python3
"""Short product measurements of the mask based slime drain (order G4).

Runs the Release app's `--benchmark` mode once per entry of a job list
(`APP_LABEL:APP_PATH:SCENE_NAME`, see generate-wss-slime-drain-mask-performance-fixtures.py)
and takes one `vmmap -summary` snapshot during the sample. The results are written as
JSON next to the snapshot; the table comes from `--table`. The measurement process does not
need an AI conversation: start it detached. Standard library only. Usage:
    python3 scripts/measure-drain-mask.py --scenes SCENE_DIR --out OUT --seconds 12 JOB...
    python3 scripts/measure-drain-mask.py --table OUT
"""

import argparse
import json
import re
import subprocess
import sys
import time
from pathlib import Path


def output(command):
    return subprocess.run(command, capture_output=True, text=True).stdout


def locked():
    return 'CGSSessionScreenIsLocked"=Yes' in output(["ioreg", "-n", "Root", "-d1"])


def graphics(text):
    """Resident size, region count of the graphics (IOAccelerator) rows of vmmap -summary."""
    rows = [line for line in text.splitlines() if line.startswith("IOAccelerator")]
    result = {}
    for line in rows:
        name = "IOAccelerator (graphics)" if "(graphics)" in line else "IOAccelerator"
        columns = line.split()
        if len(columns) >= 3:
            result[name] = {"line": " ".join(columns[-7:])}
    return result


def run(label, app, scene, scenes, out, seconds, index):
    name = f"{index:02d}-{label}-{scene}"
    report = out / (name + ".json")
    log = open(out / (name + ".log"), "w")
    binary = Path(app) / "Contents/MacOS/Wupsy"
    child = subprocess.Popen(
        [str(binary), "--benchmark", str(scenes / scene / "scene.wss.json"), "--report",
         str(report), "--quality", "balanced", "--seconds", str(seconds)],
        stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
    # Preparation and warm-up take about 3 to 4 s; the sample is 12 s long.
    time.sleep(3 + 4 + seconds / 2)
    vmmap = output(["vmmap", "-summary", str(child.pid)])
    (out / (name + ".vmmap")).write_text(vmmap)
    try:
        child.wait(timeout=seconds + 120)
    except subprocess.TimeoutExpired:
        child.kill()
        return name, "timed out"
    return name, None


def table(out):
    rows = []
    for path in sorted(out.glob("*.json")):
        data = json.loads(path.read_text())
        vm = (path.with_suffix(".vmmap")).read_text() if path.with_suffix(".vmmap").exists() else ""
        graphics_line = next((l for l in vm.splitlines() if l.startswith("IOAccelerator (graphics)")), "")
        match = re.findall(r"\S+", graphics_line)
        # Columns: name, virtual, resident, dirty, swapped, volatile, nonvol, empty, region count
        regions = match[-1] if match else "?"
        resident = match[3] if len(match) > 3 else "?"
        rows.append((path.stem, data, regions, resident))
    header = ("run | fps | GPUms | enc ms | CPU % | footprint MiB | Metal MiB | texture MiB | "
              "regions | gfx dirty")
    print(header)
    for stem, d, regions, resident in rows:
        if "error" in d:
            print(stem, "ERROR", d["error"])
            continue
        def f(key, scale=1.0, digits=2):
            value = d.get(key)
            return "-" if value is None else f"{value / scale:.{digits}f}"
        print(" | ".join([
            stem, f("sceneMeasuredFPS"), f("sceneGPUAverageMilliseconds", digits=3),
            f("sceneCPUEncodingAverageMilliseconds", digits=3), f("cpuPercentOfOneCore", digits=1),
            f("meanFootprintMiB", digits=0), f("sceneMetalAllocatedBytes", 1048576, 1),
            f("sceneTextureMiB", digits=1), regions, resident]))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--scenes", type=Path)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--seconds", type=int, default=12)
    parser.add_argument("--table", type=Path)
    parser.add_argument("jobs", nargs="*")
    arguments = parser.parse_args()
    if arguments.table:
        table(arguments.table)
        return 0
    arguments.out.mkdir(parents=True, exist_ok=True)
    started = time.monotonic()
    for index, job in enumerate(arguments.jobs, 1):
        label, app, scene = job.split(":", 2)
        if locked():
            print("Stopped: the screen is locked.")
            return 3
        name, problem = run(label, app, scene, arguments.scenes, arguments.out,
                            arguments.seconds, index)
        print(f"[{index}/{len(arguments.jobs)}] {name} {problem or 'ok'} "
              f"{time.monotonic() - started:.0f} s", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
