#!/usr/bin/env python3
"""Remove what a check run left behind, and nothing else (rules: CONTRIBUTING.md, "Data of a check run").

    python3 scripts/check_data.py run --identifier <id> [--identifier <id>] -- <command> [arguments]
    python3 scripts/check_data.py finish <record.json>
    python3 scripts/check_data.py watch <folder> <device> <inode>

run     starts a check app and removes the settings and caches macOS stored under its identifiers.
        Nothing starts if one of them exists already. A record with all targets is written first.
finish  completes the cleanup of exactly one interrupted run, from its record. Never automatic.
watch   used by the tests: waits for the end of the test process, then removes its folder.

Also a module: `with CheckRun([identifier]) as run: run.call(command)`.
"""
import argparse
import fcntl
import json
import os
from pathlib import Path
import pwd
import re
import shutil
import signal
import stat
import subprocess
import sys
import time
import uuid

UUID_PATTERN = r'[0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12}'
FIXED = ('com.wirdschonsoftware.wupsy.listtest',)
BENCHMARK = re.compile(rf'com\.wirdschonsoftware\.wupsy\.benchmark\.{UUID_PATTERN}(?:\.host)?')
PROTECTED = ('wupsy', 'wupsydev', 'com.wirdschonsoftware.wupsy', 'com.wirdschonsoftware.wupsydev')
WEBKIT = ('WebContent', 'Networking', 'GPU')
TEST_FOLDER = re.compile(rf'wupsy-tests-{UUID_PATTERN}')
RUN_FOLDER = re.compile(rf'wupsy-check-{UUID_PATTERN}')


class Refused(Exception):
    """A target or a start that is not allowed. Nothing was deleted."""


class Places:
    """Where macOS stores data of an app. Only the counter-checks use other folders than these."""

    def __init__(self, home=None, caches=None, temporary=None):
        # Not HOME and TMPDIR: checks redirect them, the system does not follow.
        self.home = os.path.realpath(home or pwd.getpwuid(os.getuid()).pw_dir)
        self.caches = os.path.realpath(caches or os.confstr(65538))  # _CS_DARWIN_USER_CACHE_DIR
        self.temporary = os.path.realpath(temporary or os.confstr(65537))  # _CS_DARWIN_USER_TEMP_DIR

    def targets(self, identifier):
        check_identifier(identifier)
        library = self.home + '/Library'
        return [f'{library}/Preferences/{identifier}.plist',
                f'{library}/Caches/{identifier}',
                f'{library}/HTTPStorages/{identifier}',
                f'{library}/HTTPStorages/{identifier}.binarycookies',
                f'{library}/WebKit/{identifier}',
                f'{library}/Saved Application State/{identifier}.savedState',
                f'{self.caches}/{identifier}',
                *(f'{self.caches}/com.apple.WebKit.{name}+{identifier}' for name in WEBKIT)]


def check_identifier(identifier):
    if (not isinstance(identifier, str) or identifier.lower() in PROTECTED
            or not (identifier in FIXED or BENCHMARK.fullmatch(identifier))):
        raise Refused(f'Not an identifier of a check: {identifier!r}')


def check_path(path):
    """Refuses instead of guessing. The path itself need not exist."""
    if (not isinstance(path, str) or not path.startswith('/') or path.endswith('/') or '//' in path
            or '\0' in path or any(part in ('.', '..') for part in path.split('/'))):
        raise Refused(f'Ambiguous path: {path!r}')
    if os.path.realpath(os.path.dirname(path)) != os.path.dirname(path) or os.path.islink(path):
        raise Refused(f'Redirected by a link: {path}')


def own_folder(path, pattern, parents):
    """The information of a folder that a run created for itself, or None if it is gone."""
    check_path(path)
    if not pattern.fullmatch(os.path.basename(path)) or os.path.dirname(path) not in parents:
        raise Refused(f'Not a folder of a check run: {path}')
    try:
        info = os.lstat(path)
    except FileNotFoundError:
        return None
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.geteuid():
        raise Refused(f'Not a folder of a check run: {path}')
    return info


def delete(targets, allowed):
    """The only place that deletes. Checks all targets first; one forbidden target stops everything."""
    for path in targets:
        if path not in allowed:
            raise Refused(f'Not in the list of this run: {path!r}')
        check_path(path)
    for path in targets:
        if not os.path.lexists(path):
            continue
        if not os.path.isdir(path):
            os.unlink(path)
            continue
        # An interrupted test can leave folders without write permission.
        for folder, _, _ in os.walk(path):
            os.chmod(folder, 0o700)
        shutil.rmtree(path)


def delete_settled(targets, allowed, attempts=5, pause=0.5):
    """cfprefsd may still write shortly after the end of a process. Returns what remains."""
    problem = None
    for _ in range(attempts):
        try:
            delete(targets, allowed)
        except OSError as error:
            problem = error
        time.sleep(pause)
        if not any(os.path.lexists(path) for path in targets):
            return []
    return [f'{path} ({problem})' if problem else path for path in targets if os.path.lexists(path)]


class CheckRun:
    """One run: lock, record and work folder, cleaned up at the end of the `with` block."""

    def __init__(self, identifiers, places=None):
        self.places = places or Places()
        self.identifiers = list(identifiers)
        if not self.identifiers or len(set(self.identifiers)) != len(self.identifiers):
            raise Refused('Every run needs its identifiers, each one once.')
        self.targets = [path for name in self.identifiers for path in self.places.targets(name)]
        self.folder = f'{self.places.temporary}/wupsy-check-{str(uuid.uuid4()).upper()}'
        self.record = self.folder + '/record.json'
        self.locks = []

    @classmethod
    def recorded(cls, record, places=None):
        """The run of a record. Its list has to be the one this script would write."""
        places = places or Places()
        folder = os.path.dirname(record)
        if os.path.basename(record) != 'record.json' or own_folder(
                folder, RUN_FOLDER, [places.temporary]) is None:
            raise Refused(f'Not a record of a check run: {record}')
        check_path(record)
        content = json.loads(Path(record).read_text())
        run = cls(content['identifiers'], places)
        if content['targets'] != run.targets or content['folder'] != folder:
            raise Refused('The record differs from the targets of its identifiers.')
        run.folder, run.record = folder, record
        return run

    def lock(self, path):
        """Handed on to the check app: the lock outlives a killed script as long as the app runs."""
        handle = os.open(path, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
        self.locks.append(handle)
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Refused('Another run of this check is still active. Start again when it has ended.')
        return handle

    def lock_all(self):
        """Returns the record of the previous run with the same fixed identifier."""
        previous = ''
        for name in self.identifiers:
            if name in FIXED:
                handle = self.lock(f'{self.places.temporary}/{name}.lock')
                previous = os.pread(handle, 4096, 0).decode(errors='replace').strip()
        return previous

    def release(self):
        while self.locks:
            os.close(self.locks.pop())

    def __enter__(self):
        try:
            previous = self.lock_all()
            for path in self.targets:
                check_path(path)
            existing = [path for path in self.targets if os.path.lexists(path)]
            if existing:
                raise Refused('Exists before the start, so it does not belong to this run:\n  '
                              + '\n  '.join(existing)
                              + (f'\nPossibly from an interrupted run: check_data.py finish {previous}'
                                 if previous and os.path.exists(previous) else ''))
            os.mkdir(self.folder, 0o700)
            Path(self.record).write_text(json.dumps(
                {'identifiers': self.identifiers, 'folder': self.folder, 'targets': self.targets},
                indent=2) + '\n')
            for handle in self.locks:
                os.ftruncate(handle, 0)
                os.pwrite(handle, self.record.encode(), 0)
            self.lock(self.record)
        except BaseException:
            self.release()
            raise
        self.handlers = {number: signal.signal(number, self.interrupted)
                         for number in (signal.SIGTERM, signal.SIGHUP)}
        return self

    @staticmethod
    def interrupted(number, _):
        raise SystemExit(128 + number)

    def __exit__(self, *_):
        # A second interruption must not stop the cleanup.
        previous = {number: signal.signal(number, signal.SIG_IGN)
                    for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)}
        try:
            self.clean()
        finally:
            for number, handler in {**previous, **self.handlers}.items():
                signal.signal(number, handler)
            self.release()

    def call(self, command, **options):
        """Runs the check app in a process group of its own and ends the whole group."""
        timeout = options.pop('timeout', None)
        process = subprocess.Popen(command, start_new_session=True, pass_fds=tuple(self.locks), **options)
        try:
            output, _ = process.communicate(timeout=timeout)
            return subprocess.CompletedProcess(command, process.returncode, output)
        finally:
            end_group(process)

    def running(self):
        if self.places.home != Places().home:
            return []
        return [name for name in self.identifiers if subprocess.run(
            ['/usr/bin/lsappinfo', 'find', f'bundleID={name}'], capture_output=True, text=True).stdout.strip()]

    def clean(self):
        """True if nothing remains. Never changes the result of the check."""
        for _ in range(20):
            running = self.running()
            if not running:
                break
            time.sleep(0.5)
        if running:
            return self.report([f'still running: {name}' for name in running])
        own = [*self.targets, self.folder]
        try:
            for path in own:
                check_path(path)
            own_folder(self.folder, RUN_FOLDER, [self.places.temporary])
            for name in self.identifiers:
                # Otherwise cfprefsd may write what it still holds after the file is gone.
                if os.path.exists(self.places.targets(name)[0]):
                    self.clear_settings(name)
            remaining = delete_settled(self.targets, own)
            # The record goes last, so that an interrupted cleanup can be completed.
            remaining = remaining or delete_settled([self.folder], own, pause=0)
        except Refused as error:
            remaining = [str(error)]
        return self.report(remaining)

    def clear_settings(self, name):
        check_identifier(name)
        if self.places.home == Places().home:
            subprocess.run(['/usr/bin/defaults', 'delete', name], capture_output=True)
            time.sleep(1)

    def report(self, remaining):
        if remaining:
            print('Data of this check remains:\n  ' + '\n  '.join(remaining)
                  + f'\nComplete the cleanup with: python3 scripts/check_data.py finish {self.record}',
                  file=sys.stderr, flush=True)
        return not remaining


def end_group(process, patience=10):
    """Ends what is left of the group of a check app. Only processes this script started."""
    for number in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(process.pid, number)
        except (ProcessLookupError, PermissionError):
            break
        limit = time.monotonic() + patience
        while time.monotonic() < limit:
            process.poll()
            try:
                os.killpg(process.pid, 0)
            except (ProcessLookupError, PermissionError):
                break
            time.sleep(0.1)
    process.wait()


def finish(record, places=None):
    run = CheckRun.recorded(record, places)
    try:
        run.lock_all()
        run.lock(run.record)
        return run.clean()
    finally:
        run.release()


def watch(folder, device, inode, places=None):
    """Detached, because benchmark-slime.py ends all descendants of a test run. Standard input
    ends when the test process has ended, however that happened."""
    parents = {(places or Places()).temporary, os.path.realpath(os.environ.get('TMPDIR') or '/nowhere')}
    info = own_folder(folder, TEST_FOLDER, parents)
    if info is None or (info.st_dev, info.st_ino) != (device, inode):
        raise Refused(f'Not the folder of this test run: {folder}')
    if os.fork():
        os._exit(0)
    os.setsid()
    if os.fork():
        os._exit(0)
    while os.read(0, 4096):
        pass
    try:
        info = own_folder(folder, TEST_FOLDER, parents)
        # The test process normally removes its folder itself. A late write can bring it back.
        if info is None:
            time.sleep(1)
            info = own_folder(folder, TEST_FOLDER, parents)
            remaining = delete_settled([folder], [folder]) if info else []
        elif (info.st_dev, info.st_ino) != (device, inode):
            raise Refused(f'Replaced during the test run: {folder}')
        else:
            remaining = delete_settled([folder], [folder])
    except Refused as error:
        remaining = [str(error)]
    if remaining:
        print('Test files remain: ' + ', '.join(remaining), file=sys.stderr, flush=True)
    os._exit(0)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    modes = parser.add_subparsers(dest='mode', required=True)
    mode = modes.add_parser('run')
    mode.add_argument('--identifier', action='append', required=True)
    mode.add_argument('command', nargs='+')
    modes.add_parser('finish').add_argument('record')
    mode = modes.add_parser('watch')
    mode.add_argument('folder')
    mode.add_argument('device', type=int)
    mode.add_argument('inode', type=int)
    arguments = parser.parse_args()
    try:
        if arguments.mode == 'watch':
            watch(arguments.folder, arguments.device, arguments.inode)
        if arguments.mode == 'finish':
            return 0 if finish(arguments.record) else 1
        with CheckRun(arguments.identifier) as run:
            print(f'Record of this run: {run.record}', file=sys.stderr, flush=True)
            result = run.call(arguments.command).returncode
        return 128 - result if result < 0 else result
    except Refused as error:
        print(f'Refused, nothing was deleted. {error}', file=sys.stderr)
        return 2
    except KeyboardInterrupt:
        return 130


if __name__ == '__main__':
    sys.exit(main())
