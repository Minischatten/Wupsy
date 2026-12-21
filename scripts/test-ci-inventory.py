#!/usr/bin/env python3
"""Offline regression checks for the two CI selections and the release gate."""
import hashlib
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

SCRIPTS = Path(__file__).resolve().parent
INVENTORY = runpy.run_path(str(SCRIPTS / "ci-inventory.py"))
SLIDER = "WupsyTests.WSSInspectorNoticeSliderTests/"
DESKTOP = [SLIDER + method for method in (
    "testCancelledInteractionsReleaseTheNotice",
    "testDraggingASliderKeepsTheNoticeUntilRelease",
    "testOtherSlidersBehaveAlike",
)]
PRESS = SLIDER + "testAPressWithoutChangeKeepsTheNotice"
ONE = ["WupsyTests.Alpha/testA", "WupsyTests.WSSB/testB"]
TWO = [PRESS, SLIDER + "testNew", DESKTOP[2] + "Suffix", "WupsyTests.Z/testOtherSlidersBehaveAlike"]
ALL = sorted(ONE + TWO + DESKTOP)
PATTERN = r"^WupsyTests\.([A-V]|WSS[A-E])"
OPTIONS = "--build-system swiftbuild --jobs 2"
SHA = "a" * 40


def write(path, items):
    path.write_text("".join(item + "\n" for item in items))


def record(identity, status):
    suffix = "." if status == "started" else " (0.001 seconds)."
    return f"Test Case '-[{identity.replace('/', ' ')}]' {status}{suffix}"


class InventoryTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.env = dict(PATH=os.environ["PATH"], GITHUB_SHA=SHA, GITHUB_RUN_ID="42",
                        TEST_PART_1=PATTERN, TEST_OPTIONS=OPTIONS, PACKAGE_RESULT="success",
                        TESTS_RESULT="success", PART1_DOWNLOAD="success", PART2_DOWNLOAD="success",
                        GITHUB_STEP_SUMMARY=str(self.root / "summary"))
        self.selection = self.root / "selection"
        self.parts = [self.selection / f"test-selection-part-{i}" for i in (1, 2)]
        for i, (path, names) in enumerate(zip(self.parts, (ONE, TWO)), 1):
            path.mkdir(parents=True)
            write(path / "all.txt", ALL)
            write(path / "part.txt", names)
            write(path / "source.txt", [f"commit={SHA}", f"part={i}", f"pattern={PATTERN}",
                                        f"options={OPTIONS}", f"total={len(ALL)}", f"selected={len(names)}"])
        # Text stand-in for the gate's file checks. No packaging or mounting.
        self.artifact = self.root / "artifact"
        self.artifact.mkdir()
        version = (SCRIPTS.parent / "VERSION").read_text().strip()
        stem = "Wupsy-" + version
        self.payload = self.artifact / (stem + ".dmg")
        self.payload.write_bytes(b"fixture")
        digest = hashlib.sha256(b"fixture").hexdigest()
        write(self.artifact / (stem + ".dmg.sha256"), [digest + "  " + self.payload.name])
        self.provenance = self.artifact / (stem + ".provenance")
        write(self.provenance, [f"commit={SHA}", "run_id=42", "run_attempt=1", "build=8",
                                f"version={version}", f"dmg={self.payload.name}", f"sha256={digest}"])

    def gate(self, ok=False, **env):
        result = subprocess.run(["bash", SCRIPTS / "ci-release-gate.sh", "check",
                                 self.artifact, self.selection], env={**self.env, **env},
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        self.assertEqual(result.returncode, 0 if ok else 1, result.stdout)
        self.assertIn("Release gate passed" if ok else "Release gate failed", result.stdout)
        return result.stdout

    def test_exact_contract_and_both_archives(self):
        self.assertEqual(INVENTORY["lines"](INVENTORY["DESKTOP"]), DESKTOP)
        self.gate(ok=True)
        for name in DESKTOP:
            self.assertIn(name, (self.root / "summary").read_text())

    def test_wrong_inventory_or_pattern(self):
        inventory = self.parts[0] / "all.txt"
        for names in [ALL + [PRESS], [], [x for x in ALL if x not in ONE],
                      [x for x in ALL if x not in TWO], ALL + ["invalid"]]:
            with self.subTest(names=names), self.assertRaises(ValueError):
                write(inventory, sorted(names))
                INVENTORY["partition"](self.parts[0], PATTERN)
        for name in DESKTOP + [PRESS]:
            with self.subTest(renamed=name), self.assertRaises(ValueError):
                write(inventory, sorted(x if x != name else x + "New" for x in ALL))
                INVENTORY["partition"](self.parts[0], PATTERN)
        write(inventory, ALL)
        for pattern in [".*", "[", "^never"]:
            with self.subTest(pattern=pattern), self.assertRaises((ValueError, re.error)):
                INVENTORY["partition"](self.parts[0], pattern)

    def test_no_automatic_desktop_extension(self):
        fixture = self.root / "desktop"
        with patch.dict(INVENTORY["partition"].__globals__, DESKTOP=fixture):
            for names in [DESKTOP + [TWO[1]], DESKTOP[:2], DESKTOP[:2] + DESKTOP[:1],
                          DESKTOP[:2] + [PRESS], DESKTOP[:2] + [SLIDER + "test.*"]]:
                with self.subTest(names=names), self.assertRaises(ValueError):
                    write(fixture, sorted(names))
                    INVENTORY["partition"](self.parts[0], PATTERN)

    def test_missing_and_flat_downloads(self):
        for i, path in enumerate(self.parts, 1):
            path.rename(self.root / "missing")
            output = self.gate()
            self.assertIn(f"part {i} lacks", output)
            self.assertNotIn(f"part {3-i} lacks", output)
            (self.root / "missing").rename(path)
        shutil.rmtree(self.parts[0])
        shutil.copytree(self.parts[1], self.selection, dirs_exist_ok=True)
        shutil.rmtree(self.parts[1])
        self.gate()
        shutil.rmtree(self.selection)
        self.gate()

    def test_swapped_archives(self):
        self.parts[0].rename(self.root / "tmp")
        self.parts[1].rename(self.parts[0])
        (self.root / "tmp").rename(self.parts[1])
        self.gate()

    def test_membership_and_multiplicity(self):
        part = self.parts[1] / "part.txt"
        for names in [TWO[:-1], TWO + [TWO[0]], TWO[1:] + [TWO[1]], TWO + [ONE[0]],
                      TWO + [DESKTOP[0]], TWO[:-1] + ["WupsyTests.Z/testUnknown"]]:
            with self.subTest(names=names):
                write(part, names)
                self.gate()
        write(part, TWO[1:] + ONE[:1])
        write(self.parts[0] / "part.txt", ONE[1:] + TWO[:1])
        self.gate()  # Union and counts still correct, assignment wrong.

    def test_suite_and_metadata(self):
        path = self.parts[1]
        write(path / "all.txt", ALL[:-1])
        self.gate()
        write(path / "all.txt", ALL)
        source = path / "source.txt"
        original = source.read_text()
        for value in [SHA, PATTERN, OPTIONS, "part=2", "total=", "selected="]:
            with self.subTest(value=value):
                source.write_text(original.replace(value, "bad"))
                self.gate()
        source.unlink()
        self.gate()

    def test_job_status_downloads_and_commit(self):
        for key in ["PACKAGE_RESULT", "TESTS_RESULT", "PART1_DOWNLOAD", "PART2_DOWNLOAD"]:
            with self.subTest(key=key):
                self.gate(**{key: "failure"})
        self.gate(TESTS_RESULT="abandoned")
        self.gate(GITHUB_SHA="b" * 40)
        self.gate(TEST_OPTIONS="-O")
        self.gate(TEST_PART_1="^WupsyTests")

    def test_artifact_checks(self):
        original = self.provenance.read_text()
        for field in ["commit", "version", "dmg", "run_id", "sha256"]:
            with self.subTest(field=field):
                self.provenance.write_text(original.replace(field + "=", field + "=bad"))
                self.gate()
        self.provenance.write_text(original)
        self.payload.write_text("changed")
        self.gate()
        self.payload.write_bytes(b"fixture")
        (self.artifact / "unexpected").touch()
        self.gate()
        shutil.rmtree(self.artifact)
        self.gate()

    def test_actual_execution(self):
        start = [record(name, "started") for name in TWO]
        end = [record(name, "passed") for name in TWO]
        summary = ["Test Suite 'Selected tests' passed at time.",
                   f" Executed {len(TWO)} tests, with 0 failures (0 unexpected) in 1.0 seconds"]
        def verify(rows):
            write(self.root / "output.log", rows)
            INVENTORY["verify_run"](self.root, TWO)
        verify(start + end + summary)
        verify(start + end[:-1] + [record(TWO[-1], "skipped"), summary[0],
                                   summary[1].replace("with ", "with 1 test skipped and ")])
        for rows in [[], start + end, start + end + summary * 2,
                     start + end + [summary[0], summary[1].replace("4 tests", "3 tests")],
                     start + end + [summary[0], summary[1].replace("0 failures", "1 failure")],
                     start + end + [summary[0].replace("passed", "failed"), summary[1]],
                     start[1:] + end + summary, start + end[:-1] + summary,
                     start + end[:-1] + [record(TWO[-1], "skipped")] + summary,
                     start + end + ["prefix " + start[0]] + summary,
                     start + end + ["Test Case 'corrupt'"] + summary,
                     start[1:] + start[1:2] + end + summary, start + end[1:] + end[1:2] + summary,
                     start + end + [record(PRESS, "started")] + summary,
                     start + end + [record(PRESS, "passed")] + summary,
                     start + end[1:] + [record(PRESS, "skipped")] + summary,
                     start + end[1:] + [record(PRESS, "failed")] + summary,
                     start + end[1:] + [record(DESKTOP[0], "passed")] + summary]:
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                verify(rows)

    def test_shell_preserves_failure(self):
        # Exercise the pipeline without a compiler, sampler or repository.
        scripts = self.root / "scripts"
        scripts.mkdir()
        for name in ["ci-test-part.sh", "ci-inventory.py", "ci-desktop-tests.txt"]:
            shutil.copy(SCRIPTS / name, scripts)
        logger = scripts / "ci-resource-log.sh"
        logger.write_text("#!/bin/bash\nexit 37\n")
        logger.chmod(0o755)
        result = subprocess.run(["bash", scripts / "ci-test-part.sh", "run", "2", self.parts[1]],
                                env=self.env, capture_output=True)
        self.assertEqual(result.returncode, 37, result.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
