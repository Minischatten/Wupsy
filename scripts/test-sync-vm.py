#!/usr/bin/env python3
"""Isolated tests of sync-vm.py: python3 scripts/test-sync-vm.py

Everything runs in a temporary directory. A stand-in "ssh" on PATH executes the
remote commands locally with a temporary home directory, so no VM is contacted.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "sync-vm.py")
FAKE_SSH = """#!/bin/sh
while [ "${1#-}" != "$1" ]; do shift 2; done
[ "$1" = wupsy-vm ] || exit 99
shift
echo "$*" >> "$FAKE_VM_HOME/../ssh.log"
cd "$FAKE_VM_HOME" && HOME="$FAKE_VM_HOME" exec /bin/sh -c "$*"
"""


class SyncTests(unittest.TestCase):
    def setUp(self):
        self.base = os.path.realpath(tempfile.mkdtemp(prefix="wupsy-sync-test."))
        self.addCleanup(shutil.rmtree, self.base)
        self.repo = self.at("host")
        self.home = self.at("home")
        self.copy = self.at("home/WupsyVM/Wupsy")
        os.makedirs(self.home)
        self.executable("bin/ssh", FAKE_SSH)
        self.environment = dict(
            os.environ,
            PATH=self.at("bin") + os.pathsep + os.environ["PATH"],
            RSYNC_RSH=self.at("bin/ssh"),
            FAKE_VM_HOME=self.home,
            GIT_CONFIG_GLOBAL=os.devnull,
            GIT_CONFIG_NOSYSTEM="1",
        )
        self.write("host/Package.swift", 'let package = Package(name: "Wupsy")\n')
        self.write("host/.gitignore", "dist/\n.build/\n")
        self.write("host/Sources/Wupsy/App.swift", "app\n")
        self.write("host/Sources/Wupsy/Old/Legacy.swift", "legacy\n")
        self.write("host/Tests/WupsyTests/AppTests.swift", "tests\n")
        self.write("host/docs/Notes with ü.md", "notes\n")
        os.makedirs(self.at("host/scripts"))
        shutil.copy(SCRIPT, self.at("host/scripts/sync-vm.py"))
        self.executable("host/scripts/build.sh", "#!/bin/sh\n")
        self.git("init", "-q")
        self.commit()

    # helpers

    def at(self, path):
        return os.path.join(self.base, path)

    def write(self, path, text):
        os.makedirs(os.path.dirname(self.at(path)), exist_ok=True)
        with open(self.at(path), "w", encoding="utf-8") as handle:
            handle.write(text)

    def read(self, path):
        with open(self.at(path), encoding="utf-8") as handle:
            return handle.read()

    def executable(self, path, text):
        self.write(path, text)
        os.chmod(self.at(path), 0o755)

    def exists(self, path):
        return os.path.lexists(self.at(path))

    def git(self, *arguments):
        subprocess.run(
            ("git", "-C", self.repo, "-c", "user.name=t", "-c", "user.email=t@example.invalid")
            + arguments,
            check=True,
            env=self.environment,
            stdout=subprocess.DEVNULL,
        )

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-qm", "state")

    def sync(self, *arguments, succeeds=True):
        result = subprocess.run(
            [sys.executable, self.at("host/scripts/sync-vm.py")] + list(arguments),
            env=self.environment,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            universal_newlines=True,
        )
        self.assertEqual(result.returncode == 0, succeeds, result.stdout)
        return result.stdout

    def state(self):
        return json.loads(self.read("home/WupsyVM/Wupsy/.wupsy-sync/state.json"))

    def snapshot(self, root):
        found = {}
        for folder, _, files in os.walk(self.at(root)):
            for name in files:
                full = os.path.join(folder, name)
                with open(full, "rb") as handle:
                    found[os.path.relpath(full, self.at(root))] = handle.read()
        return found

    # tests

    def test_first_sync_copies_everything_through_the_remote_path(self):
        output = self.sync()
        self.assertIn("synchronized and verified", output)
        self.assertEqual(self.read("home/WupsyVM/Wupsy/Sources/Wupsy/App.swift"), "app\n")
        self.assertEqual(self.read("home/WupsyVM/Wupsy/docs/Notes with ü.md"), "notes\n")
        self.assertTrue(os.access(self.at("home/WupsyVM/Wupsy/scripts/build.sh"), os.X_OK))
        self.assertEqual(self.state()["status"], "complete")
        self.assertEqual(self.state()["uncommitted"], [])
        self.assertIn("rsync --server", self.read("ssh.log"))
        self.sync("--check")

    def test_new_changed_and_uncommitted_files(self):
        self.sync()
        self.write("host/Sources/Wupsy/App.swift", "changed, not committed\n")
        self.write("host/Sources/Wupsy/New.swift", "new\n")
        self.git("add", "Sources/Wupsy/New.swift")
        output = self.sync()
        self.assertIn("Includes uncommitted changes", output)
        self.assertEqual(
            self.read("home/WupsyVM/Wupsy/Sources/Wupsy/App.swift"), "changed, not committed\n"
        )
        self.assertTrue(self.exists("home/WupsyVM/Wupsy/Sources/Wupsy/New.swift"))
        self.assertEqual(len(self.state()["uncommitted"]), 2)

    def test_deletions_and_renames_are_mirrored(self):
        self.sync()
        self.git("rm", "-q", "Sources/Wupsy/Old/Legacy.swift")  # staged deletion
        os.remove(self.at("host/Tests/WupsyTests/AppTests.swift"))  # unstaged deletion
        self.git("mv", "Sources/Wupsy/App.swift", "Sources/Wupsy/Main.swift")
        self.git("mv", "docs/Notes with ü.md", "docs/Renamed notes.md")
        self.sync()
        copy = "home/WupsyVM/Wupsy/"
        for gone in (
            "Sources/Wupsy/Old",
            "Sources/Wupsy/App.swift",
            "Tests",
            "docs/Notes with ü.md",
        ):
            self.assertFalse(self.exists(copy + gone), gone)
        self.assertEqual(self.read(copy + "Sources/Wupsy/Main.swift"), "app\n")
        self.assertTrue(self.exists(copy + "docs/Renamed notes.md"))

    def test_case_only_rename_and_file_directory_swaps(self):
        self.write("host/Sources/Wupsy/Swap", "a file\n")
        self.commit()
        self.sync()
        self.git("mv", "-f", "Sources/Wupsy/App.swift", "Sources/Wupsy/app.swift")
        self.git("mv", "Sources/Wupsy/Old", "Sources/Wupsy/renaming")
        self.git("mv", "Sources/Wupsy/renaming", "Sources/Wupsy/old")
        self.git("rm", "-q", "Sources/Wupsy/Swap")
        self.write("host/Sources/Wupsy/Swap/Inner.swift", "now a folder\n")
        self.commit()
        self.sync()
        folder = self.at("home/WupsyVM/Wupsy/Sources/Wupsy")
        self.assertEqual(sorted(os.listdir(folder)), ["Swap", "app.swift", "old"])
        shutil.rmtree(self.at("host/Sources/Wupsy/Swap"))
        self.write("host/Sources/Wupsy/Swap", "a file again\n")
        self.commit()
        self.sync()
        self.assertEqual(self.read("home/WupsyVM/Wupsy/Sources/Wupsy/Swap"), "a file again\n")

    def test_private_files_and_other_folders_stay(self):
        self.sync()
        kept = (
            "home/WupsyVM/Wupsy/.build/cache",
            "home/WupsyVM/Wupsy/dist/Wupsy.app/binary",
            "home/WupsyVM/Wupsy/private-notes.txt",
            "home/WupsyVM/Wupsy/docs/own-log.txt",
            "home/WupsyVM/Wupsy/Sources/.DS_Store",
            "home/WupsyVM/Wupsy/scripts/__pycache__/x.pyc",
            "home/WupsyVM/logs/run.log",
            "home/Documents/private.txt",
        )
        for path in kept:
            self.write(path, "keep\n")
        self.git("rm", "-q", "docs/Notes with ü.md")
        self.sync()
        for path in kept:
            self.assertEqual(self.read(path), "keep\n", path)

    def test_unknown_source_files_fail_and_are_only_moved_on_request(self):
        # An existing copy from the earlier procedure: no record, one stale file.
        self.write("home/WupsyVM/Wupsy/Package.swift", 'let package = Package(name: "Wupsy")\n')
        self.write("home/WupsyVM/Wupsy/Sources/Wupsy/Stale.swift", "stale\n")
        output = self.sync(succeeds=False)
        self.assertIn("Sources/Wupsy/Stale.swift", output)
        self.assertTrue(self.exists("home/WupsyVM/Wupsy/Sources/Wupsy/Stale.swift"))
        self.assertFalse(self.exists("home/WupsyVM/Wupsy/Sources/Wupsy/App.swift"))
        self.assertEqual(self.state()["status"], "incomplete")
        self.sync("--check", succeeds=False)
        self.sync("--quarantine-extras")
        self.assertFalse(self.exists("home/WupsyVM/Wupsy/Sources/Wupsy/Stale.swift"))
        moved = self.snapshot("home/WupsyVM/quarantine")
        self.assertEqual(list(moved.values()), [b"stale\n"])

    def test_untracked_source_files_stop_before_the_copy_is_touched(self):
        self.sync()
        before = self.snapshot("home")
        os.rename(
            self.at("host/Sources/Wupsy/App.swift"), self.at("host/Sources/Wupsy/Moved.swift")
        )
        output = self.sync(succeeds=False)
        self.assertIn("Sources/Wupsy/Moved.swift", output)
        self.assertEqual(self.snapshot("home"), before)

    def test_check_detects_differences_without_changing_anything(self):
        self.sync()
        self.write("home/WupsyVM/Wupsy/Sources/Wupsy/App.swift", "edited in the VM\n")
        os.remove(self.at("home/WupsyVM/Wupsy/Package.swift"))
        os.makedirs(self.at("home/WupsyVM/Wupsy/Tests/Extra"))
        self.write("home/WupsyVM/Wupsy/Tests/Extra/E.swift", "extra\n")
        self.write("home/WupsyVM/Wupsy/Package.swift", 'let package = Package(name: "Wupsy") //\n')
        before = self.snapshot("home")
        output = self.sync("--check", succeeds=False)
        for expected in ("App.swift (different)", "Package.swift (different)", "E.swift (unknown)"):
            self.assertIn(expected, output)
        self.assertEqual(self.snapshot("home"), before)

    def test_check_detects_a_source_changed_after_the_sync(self):
        self.sync()
        self.write("host/Sources/Wupsy/App.swift", "newer\n")
        self.assertIn("another source state", self.sync("--check", succeeds=False))

    def test_interrupted_copy_is_recognizable_and_recoverable(self):
        self.sync()
        self.git("mv", "Sources/Wupsy/App.swift", "Sources/Wupsy/Main.swift")
        self.executable("bin/rsync", "#!/bin/sh\nexit 23\n")
        self.assertIn("rsync failed", self.sync(succeeds=False))
        self.assertEqual(self.state()["status"], "incomplete")
        self.assertIn("no completed synchronization", self.sync("--check", succeeds=False))
        os.remove(self.at("bin/rsync"))
        self.sync()
        self.assertEqual(self.state()["status"], "complete")

    def test_an_incomplete_transfer_fails_verification(self):
        self.executable("bin/rsync", "#!/bin/sh\ncat > /dev/null\n")
        self.assertIn("(missing)", self.sync(succeeds=False))
        self.assertEqual(self.state()["status"], "incomplete")

    def test_foreign_destinations_are_refused(self):
        self.write("home/WupsyVM/Wupsy/private.txt", "mine\n")
        self.assertIn("not a Wupsy source copy", self.sync(succeeds=False))
        self.write("home/WupsyVM/Wupsy/.git/HEAD", "ref\n")
        self.assertIn("Git checkout", self.sync("--quarantine-extras", succeeds=False))
        self.assertEqual(
            sorted(self.snapshot("home")), ["WupsyVM/Wupsy/.git/HEAD", "WupsyVM/Wupsy/private.txt"]
        )

    def test_symbolic_links_never_lead_outside_the_copy(self):
        self.sync()
        self.write("outside/Legacy.swift", "private\n")
        shutil.rmtree(self.at("home/WupsyVM/Wupsy/Sources/Wupsy/Old"))
        os.symlink(self.at("outside"), self.at("home/WupsyVM/Wupsy/Sources/Wupsy/Old"))
        self.git("rm", "-q", "Sources/Wupsy/Old/Legacy.swift")
        self.assertIn("symbolic link", self.sync("--quarantine-extras", succeeds=False))
        self.assertEqual(self.read("outside/Legacy.swift"), "private\n")
        shutil.rmtree(self.at("home/WupsyVM/Wupsy"))
        os.symlink(self.at("outside"), self.at("home/WupsyVM/Wupsy"))
        self.assertIn("symbolic link", self.sync(succeeds=False))
        self.assertEqual(os.listdir(self.at("outside")), ["Legacy.swift"])

    def test_a_manipulated_record_cannot_delete_outside_the_copy(self):
        self.sync()
        self.write("home/WupsyVM/victim.txt", "keep\n")
        for entry in ("../victim.txt", self.at("home/WupsyVM/victim.txt"), ".git/config"):
            self.write("home/WupsyVM/Wupsy/.wupsy-sync/manifest.json", json.dumps([entry]))
            self.assertIn("unsafe path", self.sync(succeeds=False))
            self.assertEqual(self.read("home/WupsyVM/victim.txt"), "keep\n")

    def test_a_tracked_relative_link_is_recreated_and_verified(self):
        self.write("host/docs/guides/One.md", "one\n")
        os.symlink("../../docs/guides", self.at("host/Sources/Wupsy/Manual"))
        self.commit()
        self.sync()
        link = self.at("home/WupsyVM/Wupsy/Sources/Wupsy/Manual")
        self.assertTrue(os.path.islink(link))
        self.assertEqual(os.readlink(link), "../../docs/guides")
        self.assertEqual(self.read("home/WupsyVM/Wupsy/Sources/Wupsy/Manual/One.md"), "one\n")
        self.sync("--check")
        # A different target, or a real folder in place of the link, is a difference.
        os.unlink(link)
        os.symlink("../../docs", link)
        self.assertIn("Manual (different)", self.sync("--check", succeeds=False))
        os.unlink(link)
        shutil.copytree(self.at("host/docs/guides"), link)
        self.assertIn("Manual", self.sync("--check", succeeds=False))

    def test_unsafe_tracked_links_are_refused(self):
        for target in ("/etc", "../../../outside", "../../..", "a\\b"):
            link = self.at("host/Sources/Wupsy/Manual")
            if os.path.lexists(link):
                os.unlink(link)
            os.symlink(target, link)
            self.commit()
            self.assertIn("symbolic link", self.sync(succeeds=False))
            self.assertFalse(self.exists("home/WupsyVM/Wupsy/Sources/Wupsy/Manual"))

    def link_in_host(self, target="../../docs/guides"):
        self.write("host/docs/guides/One.md", "one\n")
        os.symlink(target, self.at("host/Sources/Wupsy/Manual"))
        self.commit()

    def test_links_through_links_cycles_and_dangling_targets_are_refused(self):
        self.write("host/docs/guides/One.md", "one\n")
        os.symlink("guides", self.at("host/docs/alias"))
        cases = {
            "../../docs/alias": "through another link",
            "../Wupsy": "itself or its own folder",
            "Manual": "itself or its own folder",
            "../../docs/missing": "not tracked content",
        }
        for target, reason in cases.items():
            link = self.at("host/Sources/Wupsy/Manual")
            if os.path.lexists(link):
                os.unlink(link)
            os.symlink(target, link)
            self.commit()
            self.assertIn(reason, self.sync(succeeds=False), target)
            self.assertFalse(self.exists("home/WupsyVM/Wupsy/Sources/Wupsy/Manual"))

    def test_untracked_files_in_a_link_target_stop_the_run(self):
        self.link_in_host()
        self.write("host/docs/guides/Draft.md", "draft\n")
        self.assertIn("docs/guides/Draft.md", self.sync(succeeds=False))
        self.assertFalse(self.exists("home/WupsyVM/Wupsy"))

    def test_unknown_files_in_a_link_target_of_the_copy_are_protected(self):
        self.link_in_host()
        self.sync()
        self.write("home/WupsyVM/Wupsy/docs/guides/Extra.md", "vm only\n")
        self.assertIn("docs/guides/Extra.md", self.sync("--check", succeeds=False))
        self.assertIn("docs/guides/Extra.md", self.sync(succeeds=False))
        self.assertEqual(self.read("home/WupsyVM/Wupsy/docs/guides/Extra.md"), "vm only\n")
        self.sync("--quarantine-extras")
        self.assertFalse(self.exists("home/WupsyVM/Wupsy/docs/guides/Extra.md"))
        self.assertEqual(len(os.listdir(self.at("home/WupsyVM/quarantine"))), 1)

    def test_what_stands_at_the_place_of_a_link_is_handled_safely(self):
        self.link_in_host()
        self.sync()
        link = self.at("home/WupsyVM/Wupsy/Sources/Wupsy/Manual")
        # A real folder with an unknown file is not overwritten without the flag.
        os.unlink(link)
        self.write("home/WupsyVM/Wupsy/Sources/Wupsy/Manual/Mine.md", "mine\n")
        self.assertIn("Manual/Mine.md", self.sync(succeeds=False))
        self.assertEqual(self.read("home/WupsyVM/Wupsy/Sources/Wupsy/Manual/Mine.md"), "mine\n")
        self.sync("--quarantine-extras")
        self.assertTrue(os.path.islink(link))
        self.assertEqual(self.read("home/WupsyVM/Wupsy/Sources/Wupsy/Manual/One.md"), "one\n")
        # A wrong link and a regular file in its place are replaced.
        os.unlink(link)
        os.symlink("../../docs", link)
        self.sync()
        self.assertEqual(os.readlink(link), "../../docs/guides")
        os.unlink(link)
        self.write("home/WupsyVM/Wupsy/Sources/Wupsy/Manual", "file\n")
        self.sync("--quarantine-extras")
        self.assertEqual(os.readlink(link), "../../docs/guides")

    def test_a_changed_link_target_in_the_source_is_transferred(self):
        self.link_in_host()
        self.write("host/docs/other/Two.md", "two\n")
        self.commit()
        self.sync()
        digest = self.state()["digest"]
        link = self.at("host/Sources/Wupsy/Manual")
        os.unlink(link)
        os.symlink("../../docs/other", link)
        self.commit()
        self.assertIn("Manual (different)", self.sync("--check", succeeds=False))
        self.sync()
        self.assertNotEqual(self.state()["digest"], digest)
        target = self.at("home/WupsyVM/Wupsy/Sources/Wupsy/Manual")
        self.assertEqual(os.readlink(target), "../../docs/other")
        self.assertEqual(self.read("home/WupsyVM/Wupsy/Sources/Wupsy/Manual/Two.md"), "two\n")


if __name__ == "__main__":
    unittest.main(verbosity=2)
