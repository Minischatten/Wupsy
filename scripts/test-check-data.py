#!/usr/bin/env python3
"""Counter-checks of check_data.py with dummies: python3 scripts/test-check-data.py

Everything happens in a temporary folder that stands in for the folders of the user.
"""
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest
import uuid

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_data  # noqa: E402
from check_data import CheckRun, Places, Refused  # noqa: E402

LIST = 'com.wirdschonsoftware.wupsy.listtest'


class CheckData(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix='wupsy-check-data-')
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(os.path.realpath(self.temporary.name))
        for name in ('Preferences', 'Caches', 'HTTPStorages', 'WebKit', 'Saved Application State'):
            (self.root / 'Home/Library' / name).mkdir(parents=True)
        (self.root / 'C').mkdir()
        (self.root / 'T').mkdir()
        self.places = Places(self.root / 'Home', self.root / 'C', self.root / 'T')
        self.id = 'com.wirdschonsoftware.wupsy.benchmark.' + str(uuid.uuid4()).upper()
        # Neighbours that every counter-check has to leave alone.
        self.neighbours = []
        for name in ('com.wirdschonsoftware.wupsy', 'com.wirdschonsoftware.wupsydev', self.id + '2',
                     'com.wirdschonsoftware.wupsy.benchmark.' + str(uuid.uuid4()).upper()):
            for path in (self.root / f'Home/Library/Preferences/{name}.plist',
                         self.root / f'Home/Library/Caches/{name}/file', self.root / f'C/{name}/file'):
                path.parent.mkdir(exist_ok=True)
                path.write_text(name)
                self.neighbours.append(path)

    def tearDown(self):
        for path in self.neighbours:
            self.assertTrue(path.exists(), path)

    def fill(self, identifier):
        for path in self.places.targets(identifier):
            if path.endswith(('.plist', '.binarycookies')):
                Path(path).write_text('x')
            else:
                os.makedirs(path + '/deep')
                Path(path, 'deep/file').write_text('x')
                os.chmod(path + '/deep', 0o500)

    def left(self, *identifiers):
        return [path for name in identifiers for path in self.places.targets(name) if os.path.lexists(path)]

    def test_everything_of_the_run_is_removed_and_nothing_else(self):
        with CheckRun([self.id, self.id + '.host'], self.places) as run:
            self.fill(self.id)
            self.fill(self.id + '.host')
            record = json.loads(Path(run.record).read_text())
            self.assertEqual(record['targets'], run.targets)
            self.assertEqual(len(self.left(self.id, self.id + '.host')), 20)
        self.assertEqual(self.left(self.id, self.id + '.host'), [])
        self.assertEqual(os.listdir(self.root / 'T'), [])

    def test_failure_and_interruption_are_cleaned_up_too(self):
        for error in (RuntimeError, KeyboardInterrupt, SystemExit):
            with self.assertRaises(error), CheckRun([LIST], self.places):
                self.fill(LIST)
                raise error
            self.assertEqual(self.left(LIST), [])

    def test_foreign_identifiers_are_refused(self):
        for name in ('com.wirdschonsoftware.wupsy', 'com.wirdschonsoftware.wupsydev', 'Wupsy', 'WupsyDev', '',
                     'com.wirdschonsoftware.WUPSYDEV', 'com.wirdschonsoftware.wupsy.benchmark',
                     'com.wirdschonsoftware.wupsy.benchmark.*', self.id.lower(), self.id + '/..', self.id + '\n',
                     self.id + '.other', LIST + '2', 'x' + LIST, 'com.apple.finder', '../' + LIST, None):
            with self.assertRaises(Refused, msg=repr(name)):
                CheckRun([name], self.places)
            with self.assertRaises(Refused, msg=repr(name)):
                CheckRun([self.id, name], self.places)
        for names in ([], [LIST, LIST]):
            with self.assertRaises(Refused):
                CheckRun(names, self.places)

    def test_existing_targets_stop_the_start(self):
        for path in self.places.targets(self.id):
            Path(path).write_text('foreign')
            with self.assertRaisesRegex(Refused, 'before the start'), CheckRun([self.id], self.places):
                self.fail('started')
            self.assertEqual(Path(path).read_text(), 'foreign')
            os.unlink(path)
        self.assertEqual(os.listdir(self.root / 'T'), [])

    def test_links_are_refused_and_not_followed(self):
        outside = self.root / 'outside'
        outside.mkdir()
        (outside / 'file').write_text('x')
        target = self.places.targets(self.id)[1]
        # A link that appears during the run: nothing at all is removed, not even the other targets.
        with CheckRun([self.id], self.places) as run:
            settings = Path(self.places.targets(self.id)[0])
            settings.write_text('x')
            os.symlink(outside, target)
        self.assertTrue(settings.exists() and os.path.exists(run.record))
        os.unlink(target)
        self.assertTrue(check_data.finish(run.record, self.places))
        self.assertFalse(settings.exists())
        # Links inside a target are removed as links.
        with CheckRun([self.id], self.places):
            os.mkdir(target)
            os.symlink(outside, target + '/link')
        self.assertFalse(os.path.lexists(target))
        # A redirected parent folder.
        caches = self.root / 'Home/Library/Caches'
        caches.rename(self.root / 'moved')
        caches.symlink_to(self.root / 'moved')
        with self.assertRaisesRegex(Refused, 'link'), CheckRun([self.id], self.places):
            self.fail('started')
        caches.unlink()
        (self.root / 'moved').rename(caches)
        self.assertTrue((outside / 'file').exists())

    def test_one_forbidden_target_stops_all(self):
        allowed = self.places.targets(self.id)
        self.fill(self.id)
        library = str(self.root / 'Home/Library')
        for path in ('', 'relative', '/', library + '/Caches', library + '/Caches/', library + '/Caches/../WebKit',
                     library + '//Caches', allowed[0] + '/', str(self.neighbours[0])):
            with self.assertRaises(Refused, msg=path):
                check_data.delete([*allowed, path], allowed)
        for path in ('', 'relative', '/a/../b', '/a//b', '/a/', '/a/./b', None):
            with self.assertRaises(Refused, msg=repr(path)):
                check_data.check_path(path)
        self.assertEqual(len(self.left(self.id)), 10)

    def test_changed_or_foreign_records_are_refused(self):
        with CheckRun([self.id], self.places) as run:
            text = Path(run.record).read_text()
            for old, new in ((self.id + '.plist', 'com.wirdschonsoftware.wupsy.plist'),
                             (self.id, 'com.wirdschonsoftware.wupsy'), (run.folder, str(self.root))):
                Path(run.record).write_text(text.replace(old, new))
                with self.assertRaises(Refused):
                    check_data.finish(run.record, self.places)
            Path(run.record).write_text(text)
            for path in (str(self.root / 'record.json'), run.folder, 'record.json'):
                with self.assertRaises(Refused):
                    check_data.finish(path, self.places)

    def test_active_run_blocks_a_second_one_and_its_completion(self):
        with CheckRun([LIST], self.places) as run:
            self.fill(LIST)
            with self.assertRaisesRegex(Refused, 'still active'), CheckRun([LIST], self.places):
                self.fail('started')
            with self.assertRaisesRegex(Refused, 'still active'):
                check_data.finish(run.record, self.places)
            self.assertEqual(len(self.left(LIST)), 10)
            # Runs with an identifier of their own do not disturb each other.
            with CheckRun([self.id], self.places):
                self.fill(self.id)
            self.assertEqual(self.left(self.id), [])
            self.assertEqual(len(self.left(LIST)), 10)

    def test_killed_script_is_completed_from_its_record(self):
        code = ('import sys, os; sys.dont_write_bytecode = True; sys.path.insert(0, sys.argv[1]); import check_data as c\n'
                'p = c.Places(*sys.argv[2:5])\n'
                'with c.CheckRun([sys.argv[5]], p) as r:\n'
                '    open(r.targets[0], "w").close(); print(r.record, flush=True)\n'
                '    r.call(["/bin/sleep", "60"])\n')
        arguments = [sys.executable, '-c', code, str(Path(check_data.__file__).parent), self.places.home,
                     self.places.caches, self.places.temporary, LIST]
        process = subprocess.Popen(arguments, stdout=subprocess.PIPE, text=True)
        record = process.stdout.readline().strip()
        time.sleep(0.3)
        app = int(subprocess.check_output(['pgrep', '-P', str(process.pid)]))
        process.kill()
        process.wait()
        process.stdout.close()
        # The app still runs and holds the lock.
        with self.assertRaisesRegex(Refused, 'still active'):
            check_data.finish(record, self.places)
        os.kill(app, signal.SIGKILL)
        time.sleep(0.3)
        with self.assertRaisesRegex(Refused, 'finish ' + record), CheckRun([LIST], self.places):
            self.fail('started')
        self.assertTrue(check_data.finish(record, self.places))
        self.assertEqual(self.left(LIST), [])
        self.assertFalse(os.path.exists(record))
        # Interrupted by a signal the script can handle.
        for number in (signal.SIGINT, signal.SIGTERM):
            process = subprocess.Popen(arguments, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
            record = process.stdout.readline().strip()
            process.send_signal(number)
            process.wait(20)
            process.stdout.close()
            self.assertEqual((self.left(LIST), os.path.exists(record)), ([], False))

    def watcher(self, folder, inode=None):
        info = os.stat(folder)
        return subprocess.Popen([sys.executable, check_data.__file__, 'watch', str(folder), str(info.st_dev),
                                 str(inode or info.st_ino)], stdin=subprocess.PIPE, stderr=subprocess.PIPE,
                                env={**os.environ, 'TMPDIR': str(self.root / 'T')})

    def test_watcher_removes_only_its_folder_after_the_end(self):
        folder, other = (self.root / f'T/wupsy-tests-{str(uuid.uuid4()).upper()}' for _ in range(2))
        for path in (folder, other):
            (path / 'locked').mkdir(parents=True)
            (path / 'locked/file').write_text('x')
            (path / 'locked').chmod(0o500)
        process = self.watcher(folder)
        self.assertEqual(process.wait(10), 0)  # detached
        time.sleep(0.5)
        self.assertTrue(folder.exists())
        process.stdin.close()
        self.assertEqual(process.stderr.read(), b'')  # ends with the detached process
        process.stderr.close()
        self.assertFalse(folder.exists())
        self.assertTrue(other.exists())
        (other / 'locked').chmod(0o700)

    def test_watcher_refuses_other_folders(self):
        good = self.root / f'T/wupsy-tests-{str(uuid.uuid4()).upper()}'
        good.mkdir()
        link = self.root / f'T/wupsy-tests-{str(uuid.uuid4()).upper()}'
        link.symlink_to(good)
        elsewhere = self.root / f'C/wupsy-tests-{str(uuid.uuid4()).upper()}'
        elsewhere.mkdir()
        named = self.root / 'T/wupsy-tests-other'
        named.mkdir()
        for folder, inode in ((self.root / 'T', None), (link, None), (elsewhere, None), (named, None), (good, 1)):
            process = self.watcher(folder, inode)
            process.communicate(timeout=10)
            self.assertEqual(process.returncode, 2, folder)
            self.assertTrue(folder.exists())


if __name__ == '__main__':
    unittest.main()
