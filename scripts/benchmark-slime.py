#!/usr/bin/env python3
"""Short, resumable desktop benchmarks of the native Slime effect.

Runs the Release app's existing `--benchmark` mode once per scene and run, using
the synthetic scenes of generate-wss-slime-performance-fixtures.py. Blocks the
app mode cannot cover (derived load, mask preparation, editor preview surface,
pause and stability) run from slime-benchmark-harness.swift, built in a copy of
the sources. Every result is stored as soon as it is complete, so an interrupted
series continues with `--resume`. Standard library only. Usage and limits:
docs/BENCHMARKS.md.
"""

import argparse
import datetime
import hashlib
import importlib.util
import json
import os
import platform
import shutil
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
HARNESS = ROOT / "scripts" / "slime-benchmark-harness.swift"
HARNESS_FOLDER = ROOT / "dist" / "benchmarks" / "slime-harness"  # shared source copy and build
COMBINED = "G-E-combined"
REFERENCE = "A0b-offscreen-source"
STATIC = "A0-background"
OVERHEAD = 13  # seconds per run besides sampling: start, warm-up, pause check, exit
LIMIT = 30 * 60  # longest series without --allow-long

PROFILES = {
    "quick": {"runs": 1, "seconds": 10, "blocks": ["analysis"], "scenes": [
        REFERENCE, "A2-point-hanging", "E1-complex", "G-C4-drops-reactions", COMBINED,
        "G-F-high-load"]},
    "compare": {"runs": 3, "seconds": 10, "blocks": ["analysis"], "scenes": [
        REFERENCE, "A2-point-hanging", "E1-complex", "G-B0-flow", "G-B1-flow-perspective",
        "G-C2-puddles-painted", "G-C4-drops-reactions", "G-C5-drops-splashes",
        "G-D1-one-drip-source", "G-D4-four-drip-sources", COMBINED, "G-F-high-load"]},
    "full": {"runs": 2, "seconds": 20, "blocks": ["analysis", "editor", "stability", "prep"],
             "scenes": [
        STATIC, REFERENCE, "A2-point-hanging", "E1-complex",
        "G-B0-flow", "G-B1-flow-perspective", "G-B2-flow-merging", "G-B3-flow-depth",
        "G-C1-puddles-generated", "G-C2-puddles-painted", "G-C3-drops-no-reactions",
        "G-C4-drops-reactions", "G-C5-drops-splashes", "G-D1-one-drip-source",
        "G-D4-four-drip-sources", COMBINED, "G-F-high-load"]},
}
# Harness blocks: test, expected seconds, whether a visible unlocked screen is needed,
# and the scenes it uses (None: every scene of the series).
BLOCKS = {
    "analysis": {"test": "testAnalysis", "estimate": 30, "display": False, "scenes": None},
    "prep": {"test": "testPreparation", "estimate": 30, "display": False, "scenes": []},
    "editor": {"test": "testEditorPreview", "estimate": 60, "display": True,
               "scenes": [COMBINED]},
    "stability": {"test": "testStability", "estimate": 280, "display": True,
                  "scenes": [COMBINED]},
}
STABILITY_MINUTES = 3  # continuous playing before the three pause cycles
METRICS = [  # key in the app report, column title, digits, scale
    ("scenePresentedFPS", "Presented/s", 2, 1),
    ("sceneMeasuredFPS", "GPU completions/s", 2, 1),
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
    return sorted(module.all_scenes())


def digest(paths):
    value = hashlib.sha256()
    for path in paths:
        value.update(path.read_bytes())
    return value.hexdigest()


def scene_digest(folder, names):
    return digest(path for name in names for path in sorted((folder / name).rglob("*"))
                  if path.is_file())


def used_scenes(manifest):
    extra = [name for block in manifest.get("blocks", [])
             for name in BLOCKS[block]["scenes"] or [] if name not in manifest["scenes"]]
    return manifest["scenes"] + sorted(set(extra))


def harness_sources():
    return [ROOT / "Package.swift"] + sorted(
        path for path in (ROOT / "Sources").rglob("*") if path.is_file()
        and path.name != ".DS_Store")


def harness_digest():
    return digest(harness_sources() + [HARNESS])


def displays():
    lines = output(["system_profiler", "SPDisplaysDataType"]).splitlines()
    keys = ("Resolution:", "UI Looks like:", "Refresh Rate:")
    return [line.strip() for line in lines if line.strip().startswith(keys)]


def build_harness():
    """Builds the harness in a copy of the sources; the working tree stays unchanged."""
    source = HARNESS_FOLDER / "src"
    shutil.rmtree(source, ignore_errors=True)
    for path in harness_sources():
        target = source / path.relative_to(ROOT)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, target)  # keeps times, so the build stays incremental
    tests = source / "Tests" / "WupsyTests"
    tests.mkdir(parents=True)
    shutil.copy2(HARNESS, tests / "SlimeBenchmarkHarness.swift")
    print("Building the measurement harness (not part of the time estimate) ...", flush=True)
    began = time.monotonic()
    with open(HARNESS_FOLDER / "build.log", "w") as log:
        code = subprocess.run(harness_command("build", "--build-tests", "--jobs", "4"),
                              stdin=subprocess.DEVNULL, stdout=log,
                              stderr=subprocess.STDOUT).returncode
    if code:
        fail(f"the harness did not build; see {HARNESS_FOLDER / 'build.log'}")
    return time.monotonic() - began


def harness_command(action, *extra):
    return ["swift", action, "-c", "release", "-Xswiftc", "-enable-testing",
            "--package-path", str(HARNESS_FOLDER / "src"),
            "--scratch-path", str(HARNESS_FOLDER / "build"), *extra]


def block_done(folder, block):
    return load_report(folder / "results" / f"block-{block}.json") is not None


def pending_blocks(folder, manifest):
    return [b for b in manifest.get("blocks", []) if not block_done(folder, b)]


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
        "macos_build": output(["sw_vers", "-buildVersion"]),
        "memory_gib": round(int(output(["sysctl", "-n", "hw.memsize"]) or 0) / 2**30),
        "displays": displays(),
    }


def estimate(manifest, remaining, blocks):
    return (remaining * (manifest["seconds"] + OVERHEAD)
            + sum(BLOCKS[block]["estimate"] for block in blocks))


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
            return missing_presentation(report)
    return None


def missing_presentation(report):
    """The counts of a report without confirmed presentation. They name no cause:
    the app's report records neither the window state nor presentation callbacks."""
    def count(key):
        value = report.get(key)
        return "unknown" if value is None else value

    work = ("no GPU work completed" if report.get("sceneFrames") == 0
            else "GPU completions " + str(count("sceneFrames")))
    return (f"no confirmed presentation ({work}, encoded frames "
            f"{count('sceneCPUEncodingValidSamples')}, confirmed presentations "
            f"{count('sceneConfirmedPresentations')}; window state: unknown, not recorded)")


def block_sections(block, report, manifest):
    """(label, row or None, paused) of every section a display block has to hold."""
    if block == "editor":
        for name in BLOCKS[block]["scenes"]:
            value = report.get(name)
            value = value if isinstance(value, dict) else {}
            yield f"{name} playing", value or None, False
            yield f"{name} paused", value.get("paused"), True
            yield f"{name} resumed", value.get("resumed"), False
    elif block == "stability":
        rows = {}
        for row in report:
            rows.setdefault(row.get("phase"), []).append(row)
        playing = rows.get("playing", [])
        for index in range(int(manifest["stability_minutes"] * 6)):
            yield f"playing {index + 1}", playing[index] if index < len(playing) else None, False
        for cycle in range(1, 4):
            for phase in ("paused", "resumed"):
                name = f"{phase}-{cycle}"
                yield name, rows.get(name, [None])[0], phase == "paused"


def window_text(row):
    state = row.get("windowStateWithoutPresentation")
    if not isinstance(state, dict):
        return "unknown"
    return "read after the interval: " + ", ".join(
        f"{key}={state.get(key)}" for key in
        ("isVisible", "isMiniaturized", "occlusionStateVisible", "level"))


def section_problem(label, row, paused):
    """A running section needs confirmed presentations; GPU completions are no
    substitute. A paused one needs none but must not submit."""
    if not isinstance(row, dict):
        return f"{label}: section missing"
    submissions = row.get("submissions")
    if not isinstance(submissions, int):
        return f"{label}: no frame window recorded"
    if paused:
        return f"{label}: {submissions} submissions while paused" if submissions else None
    confirmed = row.get("confirmedPresentations")
    if isinstance(confirmed, int) and confirmed > 0:
        return None
    return (f"{label}: no confirmed presentation (submissions {submissions}, GPU completions "
            f"{row.get('sceneFrames', 'unknown')}, confirmed presentations "
            f"{'unknown' if confirmed is None else confirmed}; window state: {window_text(row)})")


def block_problems(block, report, manifest):
    """Why a block's report cannot be used, one entry per section. The derived load
    and the mask preparation draw nothing on screen and need no presentation. The
    target frame rate is judged separately."""
    if report is None:
        return ["no readable report"]
    if block not in ("editor", "stability"):
        return []
    if not isinstance(report, dict if block == "editor" else list):
        return ["unexpected report format"]
    return [text for section in block_sections(block, report, manifest)
            if (text := section_problem(*section))]


def keep_unusable(final, partial, reason):
    """Keeps what an unusable attempt recorded, under names no later attempt takes.
    Nothing is written to `final`, so a resumed series repeats the measurement."""
    rows = partial.with_name(partial.name + ".rows")  # finished stability sections
    number = 1
    while True:
        name = f"{final.stem}{'' if number == 1 else f'-{number}'}.invalid"
        targets = [final.with_name(name + ending) for ending in ("", "-rows", ".txt")]
        if not any(target.exists() for target in targets):
            break
        number += 1
    if partial.exists():
        partial.replace(targets[0])
    if rows.exists():
        rows.replace(targets[1])
    targets[2].write_text(reason + "\n")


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
    names = arguments.scenes.split(",") if arguments.scenes else profile["scenes"]
    if arguments.blocks is None:
        blocks = [] if arguments.scenes else profile["blocks"]
    else:
        blocks = [] if arguments.blocks == "none" else arguments.blocks.split(",")
    if any(block not in BLOCKS for block in blocks):
        fail("unknown block. Available: " + ", ".join(BLOCKS) + " or none")
    unknown = [name for name in names if name not in known]
    if unknown:
        fail(f"unknown scenes {', '.join(unknown)}. Available: {', '.join(known)}")
    manifest = {
        "profile": arguments.profile,
        "scenes": names,
        "blocks": blocks,
        "runs": profile["runs"] if arguments.runs is None else arguments.runs,
        "seconds": profile["seconds"] if arguments.seconds is None else arguments.seconds,
        "stability_minutes": (STABILITY_MINUTES if arguments.stability_minutes is None
                              else arguments.stability_minutes),
        "created": datetime.datetime.now().isoformat(timespec="seconds"),
    }
    if manifest["runs"] < 1 or not 5 <= manifest["seconds"] <= 60:
        fail("--runs needs at least 1, --seconds 5 to 60 (the app clamps other values)")
    total = len(names) * manifest["runs"]
    duration = estimate(manifest, total, blocks)
    print(f"Profile {arguments.profile}: {len(names)} scenes x {manifest['runs']} runs x "
          f"{manifest['seconds']} s = {total} measurements, blocks: "
          f"{', '.join(blocks) or 'none'}, estimated {minutes(duration)} "
          "(without building the app and the harness).")
    if duration > LIMIT and not arguments.allow_long:
        fail("more than 30 minutes. Only with the project maintainer's explicit approval: "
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
    manifest["scenes_sha256"] = scene_digest(folder / "scenes", used_scenes(manifest))
    manifest["harness_sha256"] = harness_digest() if blocks else None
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
    for key in ("app_sha256", "macos", "chip", "displays"):
        if current[key] != manifest.get(key):
            fail(f"{key} differs from the start of this series; start a new one instead")
    if scene_digest(folder / "scenes", used_scenes(manifest)) != manifest["scenes_sha256"]:
        fail("the stored scenes changed; start a new series")
    left = len(pending(folder, manifest))
    blocks = pending_blocks(folder, manifest)
    if blocks and harness_digest() != manifest["harness_sha256"]:
        fail("the sources or the harness changed since the start; start a new series")
    duration = estimate(manifest, left, blocks)
    print(f"Series {folder.name}: {left} measurements and {len(blocks)} blocks left, "
          f"estimated {minutes(duration)}.")
    if duration > LIMIT and not arguments.allow_long:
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
    blocks = pending_blocks(folder, manifest)
    (folder / "run.pid").write_text(str(os.getpid()))
    # Keeps the display awake only while this process lives.
    subprocess.Popen(["caffeinate", "-d", "-i", "-w", str(os.getpid())],
                     start_new_session=True)
    invalid = 0
    child = None
    partial = None
    final = None
    started = None
    try:
        if blocks and build_harness() > 20:
            print("Settling for 60 s after the build ...", flush=True)
            time.sleep(60)
        started = time.monotonic()
        # The derived load first: it also shows at once whether every scene loads.
        queue = [("block", b) for b in blocks if b == "analysis"]
        queue += [("run", job) for job in todo]
        queue += [("block", b) for b in blocks if b != "analysis"]
        for index, (kind, item) in enumerate(queue, 1):
            display = kind == "run" or BLOCKS[item]["display"]
            if display and screen_locked():
                print("Stopped: the screen is locked. Continue with:\n  " + resume)
                return 3
            expected = (manifest["seconds"] + OVERHEAD if kind == "run"
                        else BLOCKS[item]["estimate"])
            if not arguments.allow_long and time.monotonic() - started + expected > LIMIT:
                print("Stopped at the 30 minute limit. Continue with:\n  " + resume)
                return 3
            if kind == "run":
                name, run = item
                label = f"{name} run {run}"
                final = folder / "results" / f"{name}-r{run}.json"
                command = [str(binary), "--benchmark",
                           str(folder / "scenes" / name / "scene.wss.json"), "--report", None,
                           "--quality", "balanced", "--seconds", str(manifest["seconds"])]
                settings = None
                timeout = manifest["seconds"] + 90
            else:
                label = f"block {item}"
                final = folder / "results" / f"block-{item}.json"
                command = harness_command(
                    "test", "--skip-build", "--filter",
                    "SlimeBenchmarkHarness." + BLOCKS[item]["test"])
                names = BLOCKS[item]["scenes"]
                names = manifest["scenes"] if names is None else names
                settings = dict(os.environ, SLIME_BLOCK=item,
                                SLIME_SCENES=str(folder / "scenes"),
                                SLIME_NAMES=",".join(names) or "none",
                                SLIME_MINUTES=str(manifest["stability_minutes"]))
                timeout = 2 * BLOCKS[item]["estimate"] + 120
            partial = final.with_suffix(".partial")
            if partial.exists() or partial.with_name(partial.name + ".rows").exists():
                keep_unusable(final, partial, "left over by an earlier attempt")
            if kind == "run":
                command[command.index(None)] = str(partial)
            else:
                settings["SLIME_OUT"] = str(partial)
            print(f"[{index}/{len(queue)}] {label} ...", flush=True)
            log = open(folder / f"{final.stem}.log", "w") if kind == "block" else None
            child = subprocess.Popen(
                command, stdin=subprocess.DEVNULL, stdout=log or subprocess.DEVNULL,
                stderr=subprocess.STDOUT, env=settings, start_new_session=True)
            try:
                code = child.wait(timeout=timeout)
                if kind == "run":
                    reason = problem(load_report(partial), name, manifest["seconds"])
                else:
                    problems = block_problems(item, load_report(partial), manifest)
                    if code:
                        problems.insert(0, f"failed; see {folder / (final.stem + '.log')}")
                    reason = "\n    ".join(problems) or None
            except subprocess.TimeoutExpired:
                stop(child)
                reason = "timed out"
            child = None
            if log:
                log.close()
            if reason and screen_locked():
                reason += "; the screen is locked now"
            if reason is None:
                partial.replace(final)
            else:
                invalid += 1
                print(f"    not usable: {reason}")
                keep_unusable(final, partial, reason)
    except KeyboardInterrupt:
        print("\nInterrupted. Finished measurements are kept. Continue with:\n  " + resume)
        return 130
    finally:
        if child is not None:
            stop(child)
        if partial is not None and (
                partial.exists() or partial.with_name(partial.name + ".rows").exists()):
            keep_unusable(final, partial, "interrupted before the measurement was judged")
        (folder / "run.pid").unlink(missing_ok=True)
        if started is not None:
            with open(folder / "durations.txt", "a") as record:
                record.write(f"{datetime.datetime.now().isoformat(timespec='seconds')} "
                             f"{time.monotonic() - started:.0f} s measuring\n")
        summarize(folder, manifest)
    if invalid:
        print(f"{invalid} results were not usable. Repeat them with:\n  {resume}")
        return 1
    print(f"Complete. Summary: {folder / 'summary.md'}")
    return 0


def descendants(pid):
    for child in output(["pgrep", "-P", str(pid)]).split():
        yield from descendants(int(child))
        yield int(child)


def stop(child):
    """Ends the child with everything it started: swift test runs xctest in a
    process group of its own."""
    for pid in [*descendants(child.pid), child.pid]:
        try:
            os.kill(pid, signal.SIGKILL)
        except OSError:
            pass
    child.wait()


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
    text += block_summaries(folder, manifest)
    notes = sorted((folder / "results").glob("*.invalid.txt"))
    if notes:
        entries = []
        for note in notes:
            stem = note.name.split(".invalid")[0]
            name = stem.rsplit("-", 1)[0] if stem.rsplit("-", 1)[-1].isdigit() else stem
            later = "repeated successfully" if (folder / "results" / f"{name}.json").exists() \
                else "still open"
            reason = " ".join(line.strip() for line in note.read_text().splitlines())
            entries.append(f"- `{note.name[:-4]}` ({later}): {reason}")
        text.append("## Unusable attempts (raw data kept, not in the tables)\n\n"
                    + "\n".join(entries))
    if other is not None:
        text.append(comparison(folder, data, manifest, other))
    result = "\n\n".join(text) + "\n"
    (folder / "summary.md").write_text(result)
    return result


def number(value, digits=2):
    return f"{value:.{digits}f}" if isinstance(value, (int, float)) else "–"


def block_summaries(folder, manifest):
    text = []
    results = {b: load_report(folder / "results" / f"block-{b}.json")
               for b in manifest.get("blocks", [])}
    if results.get("analysis"):
        keys = [("filamentDraws", "Filament draws"), ("flowDraws", "Flow draws"),
                ("puddleDraws", "Puddle draws"), ("visibleDrops", "Filament drops"),
                ("flowSegments", "Flow segments"), ("relevantDropEvents", "Drop events (2.5 s)"),
                ("waves", "Waves"), ("sinkingDrops", "Sinking"),
                ("splashDroplets", "Splash droplets")]
        rows = []
        for name, value in sorted(results["analysis"].items()):
            frame = value["perFrame"]
            reserved = value["reserved"]
            rows.append([name] + [f"{number(frame[k]['mean'])} / {number(frame[k]['max'], 0)}"
                                  for k, _ in keys]
                        + [f"{reserved['fallingDrops']} / {reserved['flowSegments']} / "
                           f"{reserved['puddles']}",
                           number(value["puddleInteractionMicrosecondsPerFrame"], 1)])
        text.append("## Derived load per frame (calculated, mean / max over 60 s)\n\n" + table(
            ["Scene"] + [t for _, t in keys]
            + ["Reserved drops / segments / puddles", "Interaction µs"], rows))
    if results.get("prep"):
        keys = [("preparationMilliseconds", "Preparation ms"), ("cacheHitMilliseconds",
                "Reuse ms"), ("pngEncodeMilliseconds", "PNG ms"), ("strokeMilliseconds",
                "Stroke ms"), ("footprintBeforeMiB", "Before MiB"), ("footprintPeakMiB",
                "Peak MiB"), ("footprintKeptMiB", "Kept MiB"), ("preparedTextureMiB",
                "Texture MiB")]
        text.append("## Mask preparation (one time, median of 5)\n\n" + table(
            ["Mask"] + [t for _, t in keys],
            [[name] + [number(value[k]) for k, _ in keys]
             for name, value in results["prep"].items()]))
    keys = [("presentedFPS", "Presented/s"), ("gpuCompletionsPerSecond", "GPU completions/s"),
            ("submissions", "Submissions"), ("cpuPercentOfOneCore", "CPU %"),
            ("cpuEncodeMs", "CPU encode ms"), ("meanFootprintMiB", "Footprint MiB"),
            ("metalMiB", "Metal MiB")]
    head = ["Phase"] + [t for _, t in keys]
    if results.get("editor"):
        rows = []
        for name, value in results["editor"].items():
            for phase, row in (("playing", value), ("paused", value["paused"]),
                               ("resumed", value["resumed"])):
                rows.append([f"{name} {phase}"] + [number(row.get(k)) for k, _ in keys])
        text.append("## Editor preview surface (isolated, not the whole editor)\n\n"
                    + table(head, rows))
    if results.get("stability"):
        text.append("## Stability and pause (desktop renderer in the harness process)\n\n"
                    + table(head + ["Seconds"], [
                        [row["phase"]] + [number(row.get(k)) for k, _ in keys]
                        + [number(row.get("seconds"), 1)] for row in results["stability"]]))
    return text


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
                        help="quick about 3 min, compare about 14 min, full about 25 min")
    parser.add_argument("--app", default=str(DEFAULT_APP), help="Release Wupsy.app to measure")
    parser.add_argument("--out", help="new result folder (default below dist/benchmarks/slime)")
    parser.add_argument("--scenes", help="comma separated scene names instead of the profile's")
    parser.add_argument("--blocks", help="comma separated harness blocks, or none")
    parser.add_argument("--stability-minutes", type=float,
                        help="shorter continuous stretch, for function checks only")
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
            blocks = pending_blocks(folder, manifest)
            pid = alive(folder)
            state = f"running (process {pid})" if pid else "not running"
            done = [b for b in manifest.get("blocks", []) if b not in blocks]
            print(f"{total - left} of {total} measurements finished, blocks finished: "
                  f"{', '.join(done) or 'none'}, open: {', '.join(blocks) or 'none'}; {state}, "
                  f"about {minutes(estimate(manifest, left, blocks))} left.")
        return 0
    if arguments.compare:
        fail("--compare needs --summary")
    if arguments.resume:
        if any(v is not None for v in (arguments.scenes, arguments.runs, arguments.seconds,
                                       arguments.blocks, arguments.stability_minutes, arguments.out)):
            fail("a resumed series keeps its scenes, blocks, runs, seconds and folder")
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
