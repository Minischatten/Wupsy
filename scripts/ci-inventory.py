"""One inventory contract for SwiftPM selection, XCTest output and the release gate."""
import os
import re
import sys
from collections import Counter
from pathlib import Path

SLIDERS = "WupsyTests.WSSInspectorNoticeSliderTests/"
PRESS = SLIDERS + "testAPressWithoutChangeKeepsTheNotice"
DESKTOP = Path(__file__).with_name("ci-desktop-tests.txt")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def lines(path):
    return path.read_text(encoding="utf-8").splitlines()


def compare(actual, expected, label):
    got, want = Counter(actual), Counter(expected)
    if got != want:
        raise ValueError(f"{label}: missing {dict(want - got)}, extra {dict(got - want)}")


def partition(folder, pattern):
    suite = lines(folder / "all.txt")
    desktop = lines(DESKTOP)
    require(len(desktop) == 3 and desktop == sorted(set(desktop))
            and all(re.fullmatch(re.escape(SLIDERS) + r"test\w+", x) for x in desktop)
            and PRESS not in desktop, "Invalid physical desktop list")
    require(suite == sorted(set(suite)) and all(
        re.fullmatch(r"WupsyTests\.\w+/\w+", x) for x in suite),
        "Malformed, unsorted or duplicate test identities")
    for identity in desktop + [PRESS]:
        require(identity in suite, f"Missing required test {identity}")
    first = re.compile(pattern).search
    require(not any(map(first, desktop)), "Part 1 would run a desktop test")
    regular = [x for x in suite if x not in desktop]
    parts = {1: [x for x in regular if first(x)], 2: [x for x in regular if not first(x)]}
    require(all(parts.values()), "Empty CI part")
    return suite, desktop, parts


def describe(suite, desktop, parts):
    return (f"Inventory {len(suite)}, CI parts {len(parts[1])} + {len(parts[2])}. "
            "Separate physical Mac pass required for each of these tests:\n"
            + "\n".join(f"- `{x}`" for x in desktop))


def verify_run(folder, expected):
    starts, ends = [], []
    skipped = 0
    case = re.compile(r"Test Case '-\[(\w+\.\w+) (\w+)\]' (started|passed|skipped|failed)\b")
    log = (folder / "output.log").read_text(encoding="utf-8")
    for line in log.splitlines():
        if "Test Case '" not in line:
            continue
        match = case.match(line) if line.count("Test Case '") == 1 else None
        require(match, f"Unreadable XCTest record: {line}")
        name, method, status = match.groups()
        identity = name + "/" + method
        if status == "started":
            starts.append(identity)
        else:
            require(status != "failed", f"Failed test {identity}")
            require(identity != PRESS or status == "passed", f"Mandatory test skipped: {PRESS}")
            skipped += status == "skipped"
            ends.append(identity)
    compare(starts, expected, "XCTest starts")
    compare(ends, expected, "XCTest completions")
    summaries = re.findall(
        r"^Test Suite 'Selected tests' (\w+) at .*\n\s*Executed (\d+) tests?, "
        r"with (?:(\d+) tests? skipped and )?(\d+) failures? \(", log, re.M)
    require(len(summaries) == 1, f"Missing or duplicate XCTest summary: {summaries}")
    result, total, skips, failures = summaries[0]
    require(result == "passed" and int(total) == len(expected) and int(skips or 0) == skipped
            and failures == "0", f"Invalid XCTest summary {summaries}")
    print(f"Verified {len(expected)} starts and completions, including multiplicities.")


def main(mode, directory, part=None):
    folder = Path(directory)
    pattern, options = os.environ["TEST_PART_1"], os.environ["TEST_OPTIONS"]
    require(pattern and options, "Missing CI pattern or compiler options")
    if mode == "gate":
        dirs = {i: folder / f"test-selection-part-{i}" for i in (1, 2)}
        suite, desktop, parts = partition(dirs[1], pattern)
        combined = desktop.copy()
        for i, path in dirs.items():
            require((path / "all.txt").read_bytes() == (dirs[1] / "all.txt").read_bytes(),
                    "Different suite inventories")
            actual = lines(path / "part.txt")
            compare(actual, parts[i], f"Part {i}")
            combined.extend(actual)
            compare(lines(path / "source.txt"), [
                "commit=" + os.environ["GITHUB_SHA"], f"part={i}", f"pattern={pattern}",
                f"options={options}", f"total={len(suite)}", f"selected={len(actual)}",
            ], f"Part {i} metadata")
        compare(combined, suite, "Combined CI and desktop inventory")
        print(describe(suite, desktop, parts))
        return

    suite, desktop, parts = partition(folder, pattern)
    expected = parts[int(part)]
    if mode == "select":
        (folder / "part.txt").write_text("".join(x + "\n" for x in expected), encoding="utf-8")
        print(describe(suite, desktop, parts))
    elif mode == "filter":
        compare(lines(folder / "part.txt"), expected, "Selected tests")
        # A single SwiftPM regex. Anchor every literal desktop identity at both ends.
        print(pattern if part == "1" else "|".join([pattern] + ["^" + re.escape(x) + "$" for x in desktop]))
    elif mode == "verify":
        verify_run(folder, expected)
    else:
        raise ValueError("Unknown inventory operation")


if __name__ == "__main__":
    try:
        main(*sys.argv[1:])
    except (OSError, ValueError, KeyError, re.error) as error:
        sys.exit(f"::error::{error}")
