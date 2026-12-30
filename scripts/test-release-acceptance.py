#!/usr/bin/env python3
"""Regression tests for scripts/release-acceptance.py and its use in verify-release-vm.sh.

Synthetic data only: no DMG, no mount, no build, no release evidence is read or written.
Run: python3 scripts/test-release-acceptance.py
"""
import copy
import json
import subprocess
import sys
import tempfile
import unittest
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent
TOOL = SCRIPTS / 'release-acceptance.py'
SHELL = SCRIPTS / 'verify-release-vm.sh'
spec = spec_from_file_location('release_acceptance', TOOL)
ra = module_from_spec(spec)
spec.loader.exec_module(ra)

COMMIT = 'a' * 40
VERSION, BUILD, SHA = '1.2.3', '9', 'b' * 64
CAND = (COMMIT, VERSION, BUILD, SHA)


def passed_file():
    data = ra.make_template(*CAND)
    for area in data['areas']:
        area['result'] = 'passed'
    data['result'] = 'passed'
    data['confirmedBy'] = 'Tester'
    data['confirmedOn'] = '2026-12-16'
    return data


def run_tool(*args):
    return subprocess.run([sys.executable, str(TOOL), *map(str, args)], capture_output=True, text=True)


class Evaluate(unittest.TestCase):
    def status(self, data, cand=CAND):
        return ra.evaluate(copy.deepcopy(data), *cand)

    def test_complete_acceptance_is_accepted(self):
        self.assertEqual(self.status(passed_file()), ('accepted', []))

    def test_template_is_only_pending(self):
        data = ra.make_template(*CAND)
        self.assertEqual(data['result'], 'pending')
        self.assertIsNone(data['confirmedBy'])
        self.assertIsNone(data['confirmedOn'])
        self.assertEqual({a['result'] for a in data['areas']}, {'pending'})
        self.assertEqual([a['id'] for a in data['areas']], [i for i, _ in ra.CORE_AREAS])
        self.assertEqual(self.status(data)[0], 'pending')

    def test_pending_area_blocks_passed_overall(self):
        data = passed_file()
        data['areas'][1]['result'] = 'pending'
        self.assertEqual(self.status(data)[0], 'invalid')

    def test_failed_area_contradicts_passed_overall(self):
        data = passed_file()
        data['areas'][0]['result'] = 'failed'
        self.assertEqual(self.status(data)[0], 'invalid')

    def test_failed_overall_needs_failed_area_and_is_not_accepted(self):
        data = passed_file()
        data['result'] = 'failed'
        self.assertEqual(self.status(data)[0], 'invalid')
        data['areas'][2]['result'] = 'failed'
        self.assertEqual(self.status(data)[0], 'failed')

    def test_pending_overall_with_all_passed_is_not_accepted(self):
        data = passed_file()
        data['result'], data['confirmedBy'], data['confirmedOn'] = 'pending', None, None
        self.assertEqual(self.status(data)[0], 'pending')

    def test_pending_overall_with_person_is_inconsistent(self):
        data = ra.make_template(*CAND)
        data['confirmedBy'] = 'Tester'
        self.assertEqual(self.status(data)[0], 'invalid')

    def test_passed_without_person_or_date(self):
        for key in ('confirmedBy', 'confirmedOn'):
            data = passed_file()
            data[key] = None
            self.assertEqual(self.status(data)[0], 'invalid', key)

    def test_bad_date(self):
        data = passed_file()
        data['confirmedOn'] = '16.12.2026'
        self.assertEqual(self.status(data)[0], 'invalid')
        data['confirmedOn'] = '2026-02-30'
        self.assertEqual(self.status(data)[0], 'invalid')

    def test_not_applicable_needs_reason(self):
        data = passed_file()
        data['areas'][3]['result'] = 'not-applicable'
        self.assertEqual(self.status(data)[0], 'invalid')
        data['areas'][3]['reason'] = '   '
        self.assertEqual(self.status(data)[0], 'invalid')
        data['areas'][3]['reason'] = 'Kein Update-Pfad in diesem Release'
        self.assertEqual(self.status(data)[0], 'accepted')

    def test_all_not_applicable_is_not_accepted(self):
        data = passed_file()
        for area in data['areas']:
            area['result'], area['reason'] = 'not-applicable', 'x'
        self.assertEqual(self.status(data)[0], 'invalid')

    def test_missing_core_area(self):
        data = passed_file()
        del data['areas'][0]
        self.assertEqual(self.status(data)[0], 'invalid')

    def test_extra_area_is_allowed_and_required(self):
        data = passed_file()
        data['areas'].append({'id': 'widgets', 'title': 'Widgets', 'result': 'pending', 'reason': None})
        self.assertEqual(self.status(data)[0], 'invalid')
        data['areas'][-1]['result'] = 'passed'
        self.assertEqual(self.status(data)[0], 'accepted')

    def test_duplicate_area_and_unknown_fields(self):
        data = passed_file()
        data['areas'].append(dict(data['areas'][0]))
        self.assertEqual(self.status(data)[0], 'invalid')
        data = passed_file()
        data['extra'] = 1
        self.assertEqual(self.status(data)[0], 'invalid')
        data = passed_file()
        data['areas'][0]['bogus'] = 1
        self.assertEqual(self.status(data)[0], 'invalid')

    def test_wrong_format_and_structure(self):
        data = passed_file()
        data['format'] = 'other'
        self.assertEqual(self.status(data)[0], 'invalid')
        self.assertEqual(ra.evaluate([], *CAND)[0], 'invalid')
        data = passed_file()
        data['areas'] = 'x'
        self.assertEqual(self.status(data)[0], 'invalid')
        data = passed_file()
        data['areas'][0]['result'] = 'ok'
        self.assertEqual(self.status(data)[0], 'invalid')

    def test_each_candidate_field_mismatch_rejected(self):
        data = passed_file()
        others = [('c' * 40, VERSION, BUILD, SHA), (COMMIT, '1.2.4', BUILD, SHA),
                  (COMMIT, VERSION, '10', SHA), (COMMIT, VERSION, BUILD, 'd' * 64)]
        for cand in others:
            status, problems = self.status(data, cand)
            self.assertEqual(status, 'invalid', cand)
            self.assertEqual(len(problems), 1, cand)

    def test_build_as_number_is_invalid(self):
        data = passed_file()
        data['candidate']['build'] = 9
        self.assertEqual(self.status(data)[0], 'invalid')

    def test_reuse_for_another_candidate_fails(self):
        data = passed_file()
        self.assertEqual(self.status(data)[0], 'accepted')
        self.assertEqual(self.status(data, (COMMIT, '1.3.0', '10', 'e' * 64))[0], 'invalid')


class Files(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_template_command_writes_pending_and_never_overwrites(self):
        path = self.dir / 'abnahme.json'
        result = run_tool('template', path, *CAND)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(path.read_text())['result'], 'pending')
        path.write_text('mine')
        result = run_tool('template', path, *CAND)
        self.assertEqual(result.returncode, 1)
        self.assertEqual(path.read_text(), 'mine')

    def test_template_command_rejects_bad_candidate(self):
        path = self.dir / 'abnahme.json'
        self.assertEqual(run_tool('template', path, 'short', VERSION, BUILD, SHA).returncode, 1)
        self.assertFalse(path.exists())

    def test_check_exit_codes_and_summaries(self):
        path = self.dir / 'a.json'
        cases = []
        path.write_text(json.dumps(passed_file()))
        cases.append((0, 'bestätigt'))
        self.assertEqual(run_tool('check', path, *CAND).returncode, 0)
        self.assertIn('bestätigt', run_tool('check', path, *CAND).stdout)
        pending = ra.make_template(*CAND)
        path.write_text(json.dumps(pending))
        result = run_tool('check', path, *CAND)
        self.assertEqual(result.returncode, 1)
        self.assertIn('AUSSTEHEND', result.stdout)
        failed = passed_file()
        failed['result'], failed['areas'][0]['result'] = 'failed', 'failed'
        path.write_text(json.dumps(failed))
        result = run_tool('check', path, *CAND)
        self.assertEqual(result.returncode, 1)
        self.assertIn('FEHLGESCHLAGEN', result.stdout)
        path.write_text('{ not json')
        result = run_tool('check', path, *CAND)
        self.assertEqual(result.returncode, 1)
        self.assertIn('UNGÜLTIG', result.stdout)
        path.write_bytes(b'\xff\xfe\x00')
        self.assertEqual(run_tool('check', path, *CAND).returncode, 1)
        self.assertEqual(run_tool('check', self.dir / 'missing.json', *CAND).returncode, 1)

    def test_duplicate_json_keys_invalid(self):
        path = self.dir / 'a.json'
        text = json.dumps(passed_file()).replace('"result": "passed", "confirmedBy"',
                                                 '"result": "passed", "result": "passed", "confirmedBy"', 1)
        path.write_text(text)
        self.assertEqual(run_tool('check', path, *CAND).returncode, 1)

    def test_check_with_bad_call_parameters(self):
        path = self.dir / 'a.json'
        path.write_text(json.dumps(passed_file()))
        self.assertEqual(run_tool('check', path, 'x', VERSION, BUILD, SHA).returncode, 2)
        self.assertEqual(run_tool('check', path).returncode, 2)
        self.assertEqual(run_tool().returncode, 2)
        self.assertEqual(run_tool('bogus').returncode, 2)

    def test_check_has_no_side_effects(self):
        path = self.dir / 'a.json'
        path.write_text(json.dumps(passed_file()))
        before = path.read_bytes()
        run_tool('check', path, *CAND)
        self.assertEqual(path.read_bytes(), before)
        self.assertEqual(sorted(p.name for p in self.dir.iterdir()), ['a.json'])


class Verdict(unittest.TestCase):
    def verdict(self, failed, unverified, mode):
        return run_tool('verdict', '--failed', failed, '--unverified', unverified, '--mode', mode)

    def test_table(self):
        table = [
            ('0', '0', 'abnahme', 0, 'VOLLSTÄNDIGE RELEASE-PRÜFUNG BESTANDEN'),
            ('0', '0', 'technisch', 4, 'KEINE RELEASE-FREIGABE'),
            ('1', '0', 'abnahme', 1, 'FEHLGESCHLAGEN'),
            ('1', '0', 'technisch', 1, 'FEHLGESCHLAGEN'),
            ('1', '1', 'technisch', 1, 'FEHLGESCHLAGEN'),
            ('0', '1', 'abnahme', 3, 'KEINE RELEASE-FREIGABE'),
            ('0', '1', 'technisch', 3, 'KEINE RELEASE-FREIGABE'),
        ]
        for failed, unverified, mode, code, text in table:
            result = self.verdict(failed, unverified, mode)
            self.assertEqual(result.returncode, code, (failed, unverified, mode))
            self.assertIn(text, result.stdout)

    def test_technical_failure_is_never_exit_4(self):
        self.assertNotEqual(self.verdict('1', '0', 'technisch').returncode, 4)
        self.assertNotIn('Exit-Code 4', self.verdict('1', '0', 'technisch').stdout)

    def test_bad_arguments(self):
        self.assertEqual(self.verdict('2', '0', 'abnahme').returncode, 2)
        self.assertEqual(self.verdict('0', '0', 'x').returncode, 2)
        self.assertEqual(run_tool('verdict').returncode, 2)


class ShellIntegration(unittest.TestCase):
    """Calls the real script with arguments that fail before any check starts or
    right at the first step. No DMG, mount, build or test run."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.dmg = self.dir / f'Wupsy-{VERSION}.dmg'  # intentionally missing

    def tearDown(self):
        self.tmp.cleanup()

    def shell(self, *args):
        return subprocess.run(['/bin/bash', str(SHELL), *map(str, args)], capture_output=True, text=True,
                              cwd=SCRIPTS.parent, timeout=120)

    def artifact(self, *options, tail=(COMMIT, VERSION, BUILD)):
        return self.shell('--artifact', self.dmg, '--sha256', SHA, *options, *tail)

    def test_usage_errors_exit_2(self):
        abnahme = self.dir / 'abnahme.json'
        abnahme.write_text('{}')
        existing = self.dir / 'vorhanden.json'
        existing.write_text('mine')
        cases = {
            'no mode': (),
            'both modes': ('--abnahme', abnahme, '--nur-technisch'),
            'template with acceptance': ('--abnahme', abnahme, '--abnahme-vorlage', self.dir / 'neu.json'),
            'template over existing file': ('--nur-technisch', '--abnahme-vorlage', existing),
            'template folder missing': ('--nur-technisch', '--abnahme-vorlage', self.dir / 'x' / 'neu.json'),
            'duplicate --abnahme': ('--abnahme', abnahme, '--abnahme', abnahme),
            'duplicate --nur-technisch': ('--nur-technisch', '--nur-technisch'),
            'missing value': ('--abnahme',),
            'unknown option': ('--nur-technisch', '--bogus'),
        }
        for name, options in cases.items():
            result = self.artifact(*options)
            self.assertEqual(result.returncode, 2, f'{name}: {result.stderr}')
        self.assertEqual(existing.read_text(), 'mine')
        self.assertFalse((self.dir / 'neu.json').exists())
        bad_tail = self.artifact('--nur-technisch', tail=(COMMIT, VERSION))
        self.assertEqual(bad_tail.returncode, 2)
        self.assertEqual(self.shell('--artifact', self.dmg, '--nur-technisch', COMMIT, VERSION, BUILD).returncode, 2)

    def test_full_mode_rejects_artifact_options(self):
        self.assertEqual(self.shell('--nur-technisch', COMMIT).returncode, 2)

    def test_technical_failure_is_not_exit_4_and_no_template(self):
        template = self.dir / 'vorlage.json'
        result = self.artifact('--nur-technisch', '--abnahme-vorlage', template)
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn('FEHLGESCHLAGEN', result.stdout)
        self.assertIn('KEINE RELEASE-FREIGABE', result.stdout)
        self.assertNotIn('Exit-Code 4', result.stdout)
        self.assertFalse(template.exists())

    def test_final_check_with_missing_acceptance_fails(self):
        result = self.artifact('--abnahme', self.dir / 'fehlt.json')
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertNotIn('KEINE RELEASE-FREIGABE: Die manuelle', result.stdout)


FAKE_TOOLS = {
    # Stand-ins for macOS tools, only on the PATH of the test process. They report what a
    # healthy release DMG would show. hdiutil/mount keep their state in FAKEENV_STATE.
    'hdiutil': """#!/bin/bash
case "$1" in
  verify) exit 0 ;;
  attach)
    while [ $# -gt 0 ]; do [ "$1" = -mountpoint ] && MP="$2"; shift; done
    R="$MP/Wupsy.app/Contents/Resources"; mkdir -p "$R/Brand" "$MP/Wupsy.app/Contents/MacOS"
    for n in LICENSE THIRD-PARTY-NOTICES.md BRANDING.md BRANDING.en.md Brand/LICENSE; do cp "$FAKEENV_ROOT/$n" "$R/$n"; done
    echo "$MP" > "$FAKEENV_STATE" ;;
  detach) rm -f "$FAKEENV_STATE" ;;
esac
""",
    'mount': '#!/bin/bash\n[ -s "$FAKEENV_STATE" ] && echo "/dev/diskX on $(cat "$FAKEENV_STATE") (hfs, local, read-only)"\nexit 0\n',
    'plutil': '#!/bin/bash\nexit 0\n',
    'xcrun': '#!/bin/bash\ncase "$1" in lipo) echo arm64 ;; vtool) echo "      minos 14.0" ;; esac\nexit 0\n',
    'codesign': '#!/bin/bash\ncase "$1" in -dv) echo "Signature=adhoc" >&2 ;; esac\nexit 0\n',
}


class ShellSuccessPaths(unittest.TestCase):
    """Runs the real verify-release-vm.sh --artifact in a throw-away git repository with a
    synthetic DMG and fake macOS tools on PATH. No real DMG, no real mount, no product build.
    The script has no bypass option; only the environment is replaced."""

    BUILD_NUMBER = '10'

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        base = Path(self.tmp.name)
        self.repo, self.bin, self.out = base / 'repo', base / 'bin', base / 'out'
        for folder in (self.repo / 'scripts', self.repo / 'Brand', self.bin, self.out):
            folder.mkdir(parents=True)
        for name in ('verify-release-vm.sh', 'release-acceptance.py', 'config.sh'):
            (self.repo / 'scripts' / name).write_bytes((SCRIPTS / name).read_bytes())
        for name in ('verify-app.py', 'verify-dmg.py'):
            (self.repo / 'scripts' / name).write_text('import sys\nsys.exit(0)\n')
        (self.repo / 'VERSION').write_text(VERSION + '\n')
        for name in ('LICENSE', 'THIRD-PARTY-NOTICES.md', 'BRANDING.md', 'BRANDING.en.md', 'Brand/LICENSE'):
            (self.repo / name).write_text('notice ' + name)
        git = ['git', '-C', str(self.repo), '-c', 'user.name=t', '-c', 'user.email=t@example.invalid']
        subprocess.run([*git, 'init', '-q'], check=True)
        subprocess.run([*git, 'add', '-A'], check=True)
        subprocess.run([*git, 'commit', '-q', '-m', 'synthetic'], check=True)
        self.commit = subprocess.run([*git, 'rev-parse', 'HEAD'], capture_output=True, text=True, check=True).stdout.strip()
        for name, body in FAKE_TOOLS.items():
            (self.bin / name).write_text(body)
            (self.bin / name).chmod(0o755)
        self.layout_ok = self.bin / 'layout-ok'
        self.layout_ok.write_text('#!/bin/bash\nexit 0\n')
        self.layout_missing = self.bin / 'layout-missing'  # simulates missing layout packages
        self.layout_missing.write_text('#!/bin/bash\n[ "$1" = -c ] && exit 1\nexit 0\n')
        for tool in (self.layout_ok, self.layout_missing):
            tool.chmod(0o755)
        self.dmg = self.out / f'Wupsy-{VERSION}.dmg'
        self.dmg.write_bytes(b'synthetic dmg')
        import hashlib
        self.sha = hashlib.sha256(self.dmg.read_bytes()).hexdigest()
        self.env = {'PATH': f'{self.bin}:/usr/bin:/bin:/usr/sbin:/sbin', 'HOME': str(base),
                    'TMPDIR': str(base) + '/', 'FAKEENV_ROOT': str(self.repo),
                    'FAKEENV_STATE': str(base / 'mounted')}
        self.snapshot = self.tree()

    def tearDown(self):
        self.tmp.cleanup()

    def tree(self):
        return sorted((str(p.relative_to(self.repo)), p.read_bytes())
                      for p in self.repo.rglob('*') if p.is_file() and '.git' not in p.parts)

    def acceptance(self, **changes):
        data = ra.make_template(self.commit, VERSION, self.BUILD_NUMBER, self.sha)
        for area in data['areas']:
            area['result'] = 'passed'
        data.update(result='passed', confirmedBy='Tester', confirmedOn='2026-12-16')
        data.update(changes)
        path = self.out / 'abnahme.json'
        path.write_text(json.dumps(data))
        return path

    def run_script(self, *options, layout=None):
        result = subprocess.run(
            ['/bin/bash', str(self.repo / 'scripts/verify-release-vm.sh'), '--artifact', str(self.dmg),
             '--sha256', self.sha, '--layout-python', str(layout or self.layout_ok), *map(str, options),
             self.commit, VERSION, self.BUILD_NUMBER],
            capture_output=True, text=True, cwd=self.repo, env=self.env, timeout=120)
        self.assertEqual(self.tree(), self.snapshot, 'checkout changed')
        self.assertFalse((self.out / 'mounted').exists())
        self.assertEqual(self.dmg.read_bytes(), b'synthetic dmg')
        self.assertFalse(Path(self.env['FAKEENV_STATE']).exists(), 'image left mounted')
        self.assertEqual([p for p in Path(self.tmp.name).glob('wupsy-release-vm.*')], [], 'temp folder left')
        return result

    def test_complete_release_check_exit_0(self):
        result = self.run_script('--abnahme', self.acceptance())
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('VOLLSTÄNDIGE RELEASE-PRÜFUNG BESTANDEN (Exit-Code 0)', result.stdout)
        self.assertIn('12-manuelle-abnahme', result.stdout)
        self.assertNotIn('KEINE RELEASE-FREIGABE', result.stdout)

    def test_technical_only_exit_4_and_template(self):
        template = self.out / 'vorlage.json'
        result = self.run_script('--nur-technisch', '--abnahme-vorlage', template)
        self.assertEqual(result.returncode, 4, result.stdout + result.stderr)
        self.assertIn('NUR TECHNISCH GEPRÜFT, KEINE RELEASE-FREIGABE (Exit-Code 4)', result.stdout)
        data = json.loads(template.read_text())
        self.assertEqual(data['result'], 'pending')
        self.assertIsNone(data['confirmedBy'])
        self.assertIsNone(data['confirmedOn'])
        self.assertEqual({a['result'] for a in data['areas']}, {'pending'})
        self.assertEqual(data['candidate'], {'commit': self.commit, 'version': VERSION,
                                             'build': self.BUILD_NUMBER, 'dmgSha256': self.sha})
        # The template alone is never an acceptance, and a second run never overwrites it.
        self.assertEqual(self.run_script('--abnahme', template).returncode, 1)
        before = template.read_bytes()
        again = self.run_script('--nur-technisch', '--abnahme-vorlage', template)
        self.assertEqual(again.returncode, 2)
        self.assertEqual(template.read_bytes(), before)

    def test_technical_only_without_template_exit_4(self):
        result = self.run_script('--nur-technisch')
        self.assertEqual(result.returncode, 4, result.stdout + result.stderr)
        self.assertIn('nicht geprüft', result.stdout)

    def test_pending_failed_invalid_or_foreign_acceptance_is_exit_1(self):
        failed_areas = [{'id': i, 'title': t, 'result': 'failed', 'reason': None} for i, t in ra.CORE_AREAS]
        cases = {
            'pending': ({'result': 'pending', 'confirmedBy': None, 'confirmedOn': None}, 'AUSSTEHEND'),
            'failed': ({'result': 'failed', 'areas': failed_areas}, 'FEHLGESCHLAGEN'),
            'invalid': ({'result': 'maybe'}, 'UNGÜLTIG'),
        }
        for name, (changes, text) in cases.items():
            if name == 'pending':
                changes = dict(changes)
            result = self.run_script('--abnahme', self.acceptance(**changes))
            self.assertEqual(result.returncode, 1, name)
            self.assertIn(text, result.stdout, name)
            self.assertNotIn('Exit-Code 0)', result.stdout, name)
        foreign = self.acceptance(candidate={'commit': 'c' * 40, 'version': VERSION,
                                             'build': self.BUILD_NUMBER, 'dmgSha256': self.sha})
        result = self.run_script('--abnahme', foreign)
        self.assertEqual(result.returncode, 1)
        self.assertIn('passt nicht zum geprüften Kandidaten', result.stdout)

    def test_unverified_layout_is_exit_3_never_a_release_approval(self):
        result = self.run_script('--abnahme', self.acceptance(), layout=self.layout_missing)
        self.assertEqual(result.returncode, 3, result.stdout + result.stderr)
        self.assertIn('UNVOLLSTÄNDIG GEPRÜFT, KEINE RELEASE-FREIGABE (Exit-Code 3)', result.stdout)
        self.assertIn('KEINE VOLLSTÄNDIGE FREIGABE', result.stdout)
        self.assertNotIn('VOLLSTÄNDIGE RELEASE-PRÜFUNG BESTANDEN', result.stdout)
        self.assertIn('nicht verifiziert', result.stdout)

    def test_unverified_layout_does_not_hide_bad_acceptance(self):
        pending = self.acceptance(result='pending', confirmedBy=None, confirmedOn=None)
        result = self.run_script('--abnahme', pending, layout=self.layout_missing)
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn('AUSSTEHEND', result.stdout)
        self.assertIn('FEHLGESCHLAGEN (Exit-Code 1)', result.stdout)

    def test_unverified_layout_writes_no_template_and_gives_no_exit_4(self):
        template = self.out / 'vorlage.json'
        result = self.run_script('--nur-technisch', '--abnahme-vorlage', template, layout=self.layout_missing)
        self.assertEqual(result.returncode, 3, result.stdout + result.stderr)
        self.assertFalse(template.exists())

    def test_technical_failure_with_valid_acceptance_is_exit_1(self):
        (self.bin / 'codesign').write_text('#!/bin/bash\nexit 1\n')
        result = self.run_script('--abnahme', self.acceptance())
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        technical = self.run_script('--nur-technisch', '--abnahme-vorlage', self.out / 'v.json')
        self.assertEqual(technical.returncode, 1)
        self.assertFalse((self.out / 'v.json').exists())


if __name__ == '__main__':
    unittest.main()
