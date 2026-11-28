#!/usr/bin/env python3
"""Short, resumable desktop benchmarks of the native Slime effect.

Runs the Release app's existing `--benchmark` mode once per scene and run, using
the synthetic scenes of generate-wss-slime-performance-fixtures.py. Every report
is stored as soon as it is complete, so an interrupted series continues with
`--resume`. Standard library only. Usage and limits: docs/BENCHMARKS.md.
"""

import argparse
import datetime
import hashlib
import importlib.util
import json
import os
import platform
import signal
import statistics
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GENERATOR = ROOT / "scripts" / "generate-wss-slime-performance-fixtures.py"
DEFAULT_APP = ROOT / "dist" / "benchmark" / "Wupsy.app"
DEFAULT_RESULTS = ROOT / "dist" / "benchmarks" / "slime"
REFERENCE = "A0b-offscreen-source"
STATIC = "A0-background"
OVERHEAD = 13  # seconds per run besides sampling: start, warm-up, pause check, exit
LIMIT = 30 * 60  # longest series without --allow-long

PROFILES = {
    "quick": {"runs": 1, "seconds": 10, "scenes": [
        STATIC, REFERENCE, "A1-point-direct", "A2-point-hanging", "E1-complex",
        "F4-16hanging-large"]},
    "compare": {"runs": 3, "seconds": 10, "scenes": [
        STATIC, REFERENCE, "A1-point-direct", "A2-point-hanging", "B2-fixed",
        "B5-fixed-both50", "C2-direct-large", "E1-complex", "F2-8direct-8each",
        "F3-16hanging-64falls", "F4-16hanging-large"]},
    "full": {"runs": 2, "seconds": 18, "scenes": None},  # every scene
}
METRICS = [  # key in the app report, column title, digits, scale
    ("scenePresentedFPS", "Presented/s", 2, 1),
    ("cpuPercentOfOneCore", "CPU % of a core", 2, 1),
    ("sceneCPUEncodingAverageMilliseconds", "CPU encode ms", 3, 1),
    ("sceneGPUAverageMilliseconds", "GPU ms", 3, 1),
    ("meanFootprintMiB", "Footprint MiB", 1, 1),
    ("sceneMetalAllocatedBytes", "Metal MiB", 1, 1 / 1048576),
]


def fail(message):
    print("error: " + message, file=sys.stderr)
    sys.exit(2)


def output(command):
    try:
        return subprocess.run(command, capture_output=True, text=True, cwd=ROOT).stdout.strip()
    except OSError:
        return ""


def scene_names():
    spec = importlib.util.spec_from_file_location("slime_scenes", GENERATOR)
    module = importlib.util.module_from_spec(spec)
    sys.dont_write_bytecode = True
    spec.loader.exec_module(module)
    return sorted(module.scenes())


def digest(paths):
    value = hashlib.sha256()
    for path in paths:
        value.update(path.read_bytes())
    return value.hexdigest()


def scene_digest(folder, names):
    return digest(folder / name / part for name in names
                  for part in ("scene.wss.json", "assets/background.png"))


def environment(app):
    binary = app / "Contents" / "MacOS" / "Wupsy"
    if not binary.is_file():
        fail(f"no app at {app}. Build it first:\n"
             "  DIST_DIR=$PWD/dist/benchmark bash scripts/build-app.sh")
    return {
        "app": str(app),
        "app_sha256": digest([binary]),
        "macos": platform.mac_ver()[0],
        "chip": output(["sysctl", "-n", "machdep.cpu.brand_string"]),
    }


def estimate(manifest, remaining):
    return remaining * (manifest["seconds"] + OVERHEAD)


def minutes(seconds):
    return f"{seconds / 60:.1f} min"


def jobs(manifest):
    for run in range(1, manifest["runs"] + 1):
        names = manifest["scenes"]
        for name in names if run % 2 else list(reversed(names)):
            yield name, run


def load_report(path):
    try:
        return json.loads(path.read_text())
    except (OSError, ValueError):
        return None


def problem(report, name, seconds):
    """Why a report cannot be used, or None."""
    if report is None:
        return "no readable report"
    if "error" in report:
        return str(report["error"])
    if report.get("sampleSeconds", 0) < seconds - 0.5 or "cpuPercentOfOneCore" not in report:
        return "incomplete sample"
    if name != STATIC:
        if not report.get("uninterruptedPlayback"):
            return "playback was interrupted"
        if not report.get("sceneConfirmedPresentations"):
            return "no confirmed presentation (display asleep or desktop not visible?)"
    return None


def pending(folder, manifest):
    return [(name, run) for name, run in jobs(manifest)
            if problem(load_report(folder / "results" / f"{name}-r{run}.json"), name,
                       manifest["seconds"])]


def alive(folder):
    try:
        pid = int((folder / "run.pid").read_text())
        os.kill(pid, 0)
        return pid
    except (OSError, ValueError):
        return None


def screen_locked():
    return 'CGSSessionScreenIsLocked"=Yes' in output(["ioreg", "-n", "Root", "-d1"])


def other_wupsy():
    return output(["pgrep", "-f", r"Wupsy\.app/Contents/MacOS/Wupsy"]).split()


def preflight(arguments):
    if screen_locked():
        fail("the screen is locked; unlock it and try again")
    if other_wupsy() and not arguments.ignore_running:
        fail("another Wupsy is running and would distort the values. Quit it, or pass "
             "--ignore-running and treat the results as not comparable.")


def new_series(arguments):
    profile = PROFILES[arguments.profile]
    known = scene_names()
    names = arguments.scenes.split(",") if arguments.scenes else profile["scenes"] or known
    unknown = [name for name in names if name not in known]
    if unknown:
        fail(f"unknown scenes {', '.join(unknown)}. Available: {', '.join(known)}")
    manifest = {
        "profile": arguments.profile,
        "scenes": names,
        "runs": profile["runs"] if arguments.runs is None else arguments.runs,
        "seconds": profile["seconds"] if arguments.seconds is None else arguments.seconds,
        "created": datetime.datetime.now().isoformat(timespec="seconds"),
    }
    if manifest["runs"] < 1 or not 5 <= manifest["seconds"] <= 60:
        fail("--runs needs at least 1, --seconds 5 to 60 (the app clamps other values)")
    total = len(names) * manifest["runs"]
    duration = estimate(manifest, total)
    print(f"Profile {arguments.profile}: {len(names)} scenes x {manifest['runs']} runs x "
          f"{manifest['seconds']} s = {total} measurements, estimated {minutes(duration)} "
          "(without building the app).")
    if duration > LIMIT and not arguments.allow_long:
        fail("more than 30 minutes. Only with the project lead's explicit approval: "
             "--allow-long")
    if arguments.estimate:
        sys.exit(0)
    manifest.update(environment(Path(arguments.app).resolve()))
    preflight(arguments)
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    folder = Path(arguments.out or DEFAULT_RESULTS / f"{stamp}-{arguments.profile}").resolve()
    if (folder / "run.json").exists():
        fail(f"{folder} already holds a series; use --resume {folder}")
    (folder / "results").mkdir(parents=True, exist_ok=True)
    subprocess.run([sys.executable, "-B", str(GENERATOR), str(folder / "scenes")], check=True,
                   stdout=subprocess.DEVNULL)
    manifest["scenes_sha256"] = scene_digest(folder / "scenes", names)
    manifest["repository_at_start"] = output(["git", "describe", "--always", "--dirty"])
    (folder / "run.json").write_text(json.dumps(manifest, indent=2) + "\n")
    return folder, manifest


def resumed_series(arguments):
    folder = Path(arguments.resume).resolve()
    manifest = load_report(folder / "run.json")
    if manifest is None:
        fail(f"no series in {folder}")
    if alive(folder):
        fail(f"this series is already running (process {alive(folder)})")
    current = environment(Path(manifest["app"]))
    for key in ("app_sha256", "macos", "chip"):
        if current[key] != manifest[key]:
            fail(f"{key} differs from the start of this series; start a new one instead")
    if scene_digest(folder / "scenes", manifest["scenes"]) != manifest["scenes_sha256"]:
        fail("the stored scenes changed; start a new series")
    left = len(pending(folder, manifest))
    print(f"Series {folder.name}: {left} measurements left, estimated "
          f"{minutes(estimate(manifest, left))}.")
    if estimate(manifest, left) > LIMIT and not arguments.allow_long:
        fail("more than 30 minutes left; needs --allow-long")
    if arguments.estimate:
        sys.exit(0)
    preflight(arguments)
    return folder, manifest


def detach(folder, arguments):
    command = [sys.executable, "-B", str(Path(__file__).resolve()), "--resume", str(folder)]
    command += ["--allow-long"] if arguments.allow_long else []
    command += ["--ignore-running"] if arguments.ignore_running else []
    with open(folder / "run.log", "a") as log:
        process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=log,
                                   stderr=subprocess.STDOUT, start_new_session=True)
    print(f"Running detached as process {process.pid}.\n"
          f"  log:    {folder / 'run.log'}\n"
          f"  status: python3 scripts/benchmark-slime.py --status {folder}\n"
          f"  stop:   kill {process.pid}")


def measure(folder, manifest, arguments):
    def interrupt(*_):
        raise KeyboardInterrupt

    signal.signal(signal.SIGTERM, interrupt)
    signal.signal(signal.SIGHUP, signal.SIG_IGN)
    resume = f"python3 scripts/benchmark-slime.py --resume {folder}"
    binary = Path(manifest["app"]) / "Contents" / "MacOS" / "Wupsy"
    todo = pending(folder, manifest)
    (folder / "run.pid").write_text(str(os.getpid()))
    # Keeps the display awake only while this process lives.
    subprocess.Popen(["caffeinate", "-d", "-i", "-w", str(os.getpid())],
                     start_new_session=True)
    started = time.monotonic()
    invalid = 0
    child = None
    partial = None
    try:
        for index, (name, run) in enumerate(todo, 1):
            if screen_locked():
                print("Stopped: the screen is locked. Continue with:\n  " + resume)
                return 3
            if (not arguments.allow_long
                    and time.monotonic() - started + manifest["seconds"] + OVERHEAD > LIMIT):
                print("Stopped at the 30 minute limit. Continue with:\n  " + resume)
                return 3
            final = folder / "results" / f"{name}-r{run}.json"
            partial = final.with_suffix(".partial")
            partial.unlink(missing_ok=True)
            print(f"[{index}/{len(todo)}] {name} run {run} ...", flush=True)
            child = subprocess.Popen(
                [str(binary), "--benchmark",
                 str(folder / "scenes" / name / "scene.wss.json"), "--report", str(partial),
                 "--quality", "balanced", "--seconds", str(manifest["seconds"])],
                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                start_new_session=True)
            try:
                child.wait(timeout=manifest["seconds"] + 90)
                reason = problem(load_report(partial), name, manifest["seconds"])
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()
                reason = "timed out"
            child = None
            if reason is None:
                partial.replace(final)
            else:
                invalid += 1
                print(f"    not usable: {reason}")
                if partial.exists():
                    partial.replace(final.with_suffix(".invalid"))
    except KeyboardInterrupt:
        print("\nInterrupted. Finished measurements are kept. Continue with:\n  " + resume)
        return 130
    finally:
        if child is not None:
            child.kill()
            child.wait()
        if partial is not None:
            partial.unlink(missing_ok=True)
        (folder / "run.pid").unlink(missing_ok=True)
        summarize(folder, manifest)
    if invalid:
        print(f"{invalid} measurements were not usable. Repeat them with:\n  {resume}")
        return 1
    print(f"Complete. Summary: {folder / 'summary.md'}")
    return 0


def collect(folder, manifest):
    data = {}
    for name, run in jobs(manifest):
        report = load_report(folder / "results" / f"{name}-r{run}.json")
        if not problem(report, name, manifest["seconds"]):
            data.setdefault(name, []).append(report)
    return data


def values(reports, key, scale):
    return [r[key] * scale for r in reports if isinstance(r.get(key), (int, float))]


def table(head, rows):
    lines = ["| " + " | ".join(head) + " |", "|---" + "|---:" * (len(head) - 1) + "|"]
    return "\n".join(lines + ["| " + " | ".join(row) + " |" for row in rows])


def summarize(folder, manifest, other=None):
    data = collect(folder, manifest)
    total = len(manifest["scenes"]) * manifest["runs"]
    done = sum(len(reports) for reports in data.values())
    text = [f"# Slime benchmark, profile {manifest['profile']}",
            f"{done} of {total} measurements, {manifest['runs']} runs x {manifest['seconds']} s, "
            f"desktop, Balanced. {manifest['chip']}, macOS {manifest['macos']}, started "
            f"{manifest['created']}.",
            f"App SHA-256 {manifest['app_sha256'][:16]}, repository at start "
            f"{manifest.get('repository_at_start') or 'unknown'}.",
            "Values are mean (min–max). Δ compares with " + REFERENCE + " of this series."]
    sizes = {f"{r.get('sceneSubmittedDrawableWidth')} x {r.get('sceneSubmittedDrawableHeight')}"
             f" at {r.get('sceneTargetFPS')} FPS" for rs in data.values() for r in rs}
    if sizes:
        text.append("Render surface: " + ", ".join(sorted(sizes)) + ".")
    head = ["Scene"]
    for _, title, _, _ in METRICS:
        head.append(title)
        if title in ("CPU % of a core", "CPU encode ms", "GPU ms"):
            head.append("Δ")
    head.append("Submissions while paused")
    rows = []
    for name in manifest["scenes"]:
        if name not in data:
            continue
        row = [name]
        for key, title, digits, scale in METRICS:
            own = values(data[name], key, scale)
            row.append(f"{statistics.mean(own):.{digits}f} ({min(own):.{digits}f}–"
                       f"{max(own):.{digits}f})" if own else "–")
            if title in ("CPU % of a core", "CPU encode ms", "GPU ms"):
                base = values(data.get(REFERENCE, []), key, scale)
                row.append(f"{statistics.mean(own) - statistics.mean(base):+.{digits}f}"
                           if own and base else "–")
        paused = [w["submissions"] for r in data[name] for w in r.get("desktopPauseWindows", [])
                  if w.get("phase") == "paused" and isinstance(w.get("submissions"), int)]
        row.append(str(max(paused)) if paused else "–")
        rows.append(row)
    text.append(table(head, rows))
    if other is not None:
        text.append(comparison(folder, data, manifest, other))
    result = "\n\n".join(text) + "\n"
    (folder / "summary.md").write_text(result)
    return result


def comparison(folder, data, manifest, other):
    other = Path(other).resolve()
    base = load_report(other / "run.json")
    if base is None:
        fail(f"no series in {other}")
    base_data = collect(other, base)
    differs = [key for key in ("seconds", "runs", "macos", "chip") if base[key] != manifest[key]]
    text = [f"## Difference to {other.name} (this series minus that one)"]
    if differs:
        text.append("Caution, not like for like: " + ", ".join(differs) + " differ.")
    rows = []
    changed = []
    for name in manifest["scenes"]:
        if name not in data or name not in base_data:
            continue
        # A scene only compares with itself if both series measured identical content.
        if scene_digest(folder / "scenes", [name]) != scene_digest(other / "scenes", [name]):
            changed.append(name)
            continue
        row = [name]
        for key, _, digits, scale in METRICS:
            new, old = values(data[name], key, scale), values(base_data[name], key, scale)
            row.append(f"{statistics.mean(new) - statistics.mean(old):+.{digits}f}"
                       if new and old else "–")
        rows.append(row)
    if changed:
        text.append("Left out because the scene content differs: " + ", ".join(changed) + ".")
    text.append(table(["Scene"] + [title for _, title, _, _ in METRICS], rows))
    return "\n\n".join(text)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--profile", choices=PROFILES, default="quick",
                        help="quick about 2 min, compare about 13 min, full about 26 min")
    parser.add_argument("--app", default=str(DEFAULT_APP), help="Release Wupsy.app to measure")
    parser.add_argument("--out", help="new result folder (default below dist/benchmarks/slime)")
    parser.add_argument("--scenes", help="comma separated scene names instead of the profile's")
    parser.add_argument("--runs", type=int)
    parser.add_argument("--seconds", type=int, help="sample time per measurement, 5 to 60")
    parser.add_argument("--estimate", action="store_true", help="only show the duration")
    parser.add_argument("--detach", action="store_true",
                        help="run as an independent background process")
    parser.add_argument("--allow-long", action="store_true",
                        help="more than 30 minutes; only after explicit approval")
    parser.add_argument("--ignore-running", action="store_true")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--resume", metavar="DIR", help="continue an interrupted series")
    action.add_argument("--status", metavar="DIR", help="show progress of a series")
    action.add_argument("--summary", metavar="DIR", help="rewrite and print the summary")
    parser.add_argument("--compare", metavar="DIR", help="with --summary: an earlier series")
    arguments = parser.parse_args()

    if arguments.status or arguments.summary:
        folder = Path(arguments.status or arguments.summary).resolve()
        manifest = load_report(folder / "run.json")
        if manifest is None:
            fail(f"no series in {folder}")
        if arguments.summary:
            print(summarize(folder, manifest, arguments.compare))
        else:
            left = len(pending(folder, manifest))
            total = len(manifest["scenes"]) * manifest["runs"]
            pid = alive(folder)
            state = f"running (process {pid})" if pid else "not running"
            print(f"{total - left} of {total} measurements finished, {state}, "
                  f"about {minutes(estimate(manifest, left))} left.")
        return 0
    if arguments.compare:
        fail("--compare needs --summary")
    if arguments.resume:
        if any(v is not None for v in (arguments.scenes, arguments.runs, arguments.seconds,
                                       arguments.out)):
            fail("a resumed series keeps its scenes, runs, seconds and folder")
        folder, manifest = resumed_series(arguments)
    else:
        folder, manifest = new_series(arguments)
    print(f"Results: {folder}", flush=True)
    if arguments.detach:
        detach(folder, arguments)
        return 0
    return measure(folder, manifest, arguments)


if __name__ == "__main__":
    sys.exit(main())
