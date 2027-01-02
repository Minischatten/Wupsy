"""Offline checks for the hotfix workflow. No GitHub calls, product build or app execution."""
import io
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from importlib.util import module_from_spec, spec_from_file_location
from unittest.mock import patch, Mock
import zipfile


def module(path):
    spec = spec_from_file_location(path.stem, path)
    result = module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


ci = module(Path(__file__).with_name('ci-hotfix.py'))
hf = ci.hf
fixtures = hf.local('test-check-hotfix')
sha = hf.digest
env = dict(GITHUB_REPOSITORY=hf.REPO, GITHUB_REF=ci.REF, GITHUB_EVENT_NAME='workflow_dispatch',
           GITHUB_WORKFLOW_REF=f'{hf.REPO}/{ci.WORKFLOW}@{ci.REF}', GITHUB_RUN_ID='42',
           GITHUB_RUN_ATTEMPT='2', GITHUB_ACTOR='fixture', GITHUB_TRIGGERING_ACTOR='fixture', GITHUB_SHA='c'*40, GITHUB_WORKFLOW_SHA='c'*40,
           ORDER_SHA256='f'*64, TEST_OPTIONS=ci.OPTIONS, TEST_PART_1=ci.PATTERN)
suite = sorted(ci.inventory.lines(ci.inventory.DESKTOP) + [ci.inventory.PRESS,
               'WupsyTests.Alpha/testOne', 'WupsyTests.Zeta/testTwo'])
all_bytes = ''.join(x + '\n' for x in suite).encode()
cases = []


def expect(label, code, call):
    try:
        call()
        actual, message = 'OK', 'bestanden'
    except hf.Rejected as error:
        actual, message = error.code, str(error)
    except ValueError as error:
        actual, message = str(error).split(':')[0], str(error)
    print(f'CASE\t{label}\t{code}\t{actual}\t{message}', flush=True)
    if actual != code:
        raise AssertionError(f'{label}: {actual} instead of {code}')
    cases.append(label)


def require(ok):
    if not ok:
        raise AssertionError('Unerwartetes Ergebnis')


def packed(files):
    stream = io.BytesIO()
    with zipfile.ZipFile(stream, 'w') as archive:
        for name, body in files.items():
            archive.writestr(name, body)
    return stream.getvalue()


def workflow():
    def load(path):
        source = "require 'yaml'; require 'json'; puts JSON.generate(YAML.load_file(ARGV[0]))"
        return json.loads(subprocess.check_output(['ruby', '-e', source, path]))
    w = load(ci.ROOT / ci.WORKFLOW)
    regular = load(ci.ROOT / '.github/workflows/ci.yml')
    require(list(w.get('on', w.get('true'))) == ['workflow_dispatch'])
    require(w['permissions'] == {'contents': 'read'})
    for key in ('TEST_PART_1', 'TEST_OPTIONS'):
        require(w['env'][key] == regular['env'][key] == env[key])
    jobs = w['jobs']
    require(set(jobs) == {'preflight', 'gate', *ci.ROLES})
    require(jobs['preflight']['environment'] == 'security-hotfix')
    require(jobs['preflight']['runs-on'] == 'macos-26')
    require(jobs['compat']['runs-on'] == 'macos-15')
    require(jobs['compat']['needs'] == ['preflight', 'package'])
    require(jobs['gate']['if'] == 'always()' and set(jobs['gate']['needs']) == set(jobs) - {'gate'})
    for role, job in jobs.items():
        steps = job['steps']
        require(steps[0]['with']['ref'] == '${{ github.sha }}')
        require(not job.get('continue-on-error'))
        require('GITHUB_SHA' not in str(job))
        if role in ('preflight', 'gate'):
            require(steps[0]['with']['fetch-depth'] == 0)
        require(('secrets.' in str(job)) == (role == 'preflight'))
        require(all(v == 'read' for v in job.get('permissions', {}).values()))
        if role in ('package', *ci.PARTS):
            require(job['needs'] == 'preflight' and job['runs-on'] == 'macos-26')
            require(steps[1]['with']['ref'] == '${{ needs.preflight.outputs.candidate }}')
            require(job['timeout-minutes'] == (90 if role == 'package' else 120))
        for step in steps:
            if 'run' in step:
                subprocess.run(['bash', '-n', '-c', step['run']], check=True)
            if 'uses' in step:
                require(re.fullmatch(r'actions/(checkout|upload-artifact)@[a-f0-9]{40}', step['uses']))
                if 'checkout' in step['uses']:
                    require(step['with']['persist-credentials'] is False)
            require(not step.get('continue-on-error'))


def synthetic_preflight(tmp):
    # Reuse S3's real Git object writer and its ephemeral, signed synthetic feed.
    settings, feed = fixtures.signed_fixture(tmp)
    tools = tmp / 'trusted'
    tools.mkdir()
    for name in hf.CONTROL_FILES:
        (tools / name).write_bytes(fixtures.encode(settings) if name == 'update-settings.json'
                                   else Path(__file__).with_name(name).read_bytes())
    isolated = module(tools / 'check-hotfix.py')
    with patch.object(fixtures, 'hf', isolated):
        f = fixtures.Fixture(tmp, feed, *fixtures.package(tmp))
        f.case('S3 fixture', 'OK')
    f.db.ref('remotes/origin/main', f.c)
    f.db.ref('remotes/origin/hotfix/0.12.1', f.previous_candidate)
    shutil.copytree(f.db.path, tools / '.git')
    evidence = tmp / '1'
    order = sha((evidence / 'order.json').read_bytes())
    env.update(GITHUB_SHA=f.c, GITHUB_WORKFLOW_SHA=f.c, ORDER_SHA256=order)
    current = ci.identity(env)
    approval = dict(actor='fixture', order=order, control=f.c, highestVersion='0.12.0',
                    highestBuild='10', latest='v0.12.0', inventory=sha(all_bytes), skips=sha(b''))
    (evidence / 'approval.json').write_bytes(fixtures.encode(approval))
    names = ('approval.json', 'order.json', 'review.json', 'approved.patch', f.img,
             f.img + '.sha256', 'herkunft.provenance', 'abnahme.json', 'appcast.xml',
             'hinweise-de.txt', 'hinweise-en.txt', 'supplier.txt', hf.ARCHIVE)
    bundle = packed({p: (evidence / p).read_bytes() for p in names})
    expect('Fremde Paketdateien', 'PACKET_FILES', lambda: ci.approve(evidence, current, 'fixture'))
    expect('Paket ausgetauscht', 'PACKET', lambda: ci.packet_check(bundle + b'x', sha(bundle)))
    expect('Archivpfad', 'ZIP_PATH', lambda: ci.unpack(packed({'../outside': b''}), tmp / 'invalid'))
    expect('Falscher Auftrag', 'APPROVAL', lambda: ci.approve(evidence, dict(current, order='0'*64), 'fixture'))
    expect('Falsches C', 'APPROVAL', lambda: ci.approve(evidence, dict(current, control='0'*40), 'fixture'))
    expect('Falscher Auslöser', 'ACTOR', lambda: ci.approve(evidence, current, 'other'))
    out = tmp / 'outputs'
    # No transport calls. The S3 verification and remote-tracking ref adapter are real.
    with patch.object(ci, 'ROOT', tools), patch.object(ci, 'hf', isolated), \
         patch.object(ci, 'protected_packet', return_value=bundle), \
         patch.object(isolated.release, 'check_previous_is_latest') as latest, \
         patch.dict(os.environ, GITHUB_OUTPUT=str(out)):
        ci.preflight(current)
        latest.assert_called_once()
    values = hf.release.fields(out)
    proof = ci.binding(ci.decode(values['proof']), current)
    require(f.previous_candidate == values['candidate'] == proof['candidate']['commit'])
    require(proof['framework'] == f.framework)
    with patch.object(ci, 'ROOT', tools), patch.object(hf.release, 'check_previous_is_latest'):
        expect('Git-Abgleich nach den Jobs', 'OK', lambda: require(ci.final_refs(proof) == f.c))
    return proof


def workers(tmp, proof):
    # Drive the actual dispatchers. Only the trusted SwiftPM filter generator is executed.
    worker = tmp / 'workers'
    product = worker / 'product'
    scripts = worker / 'control/scripts'
    scripts.mkdir(parents=True)
    (product / 'dist').mkdir(parents=True)
    for name in ('ci-inventory.py', 'ci-desktop-tests.txt'):
        shutil.copyfile(ci.ROOT / 'scripts' / name, scripts / name)
    (product / 'VERSION').write_text('0.12.1\n')
    image, sidecar, _ = ci.package_files(proof)
    (product / 'dist' / image).write_bytes(b'original')
    (product / 'dist' / sidecar).write_text(sha(b'original') + '  ' + image + '\n')
    events = []
    options = ci.OPTIONS.split()

    def command(cmd, **kwargs):
        require(kwargs['cwd'] == product and kwargs['check'])
        child = kwargs['env']
        require('GH_TOKEN' not in child and 'GITHUB_OUTPUT' not in child and child['GITHUB_SHA'] == proof['control'])
        events.append(list(map(str, cmd)))
        result = all_bytes if cmd == ['swift', 'test', 'list', '--skip-build', *options] else b''
        return subprocess.CompletedProcess(cmd, 0, stdout=result)

    def capture(cmd, **kwargs):
        if cmd == ['git', 'rev-parse', 'HEAD']:
            return proof['candidate']['commit'].encode()
        require(cmd[3:5] == [scripts / 'ci-inventory.py', 'filter'])
        return subprocess.check_output(cmd, **kwargs)

    class SwiftTests:
        def __init__(self, cmd, **kwargs):
            part = int(cmd[2][-1])
            require(cmd[4:-2] == ['swift', 'test', '--skip-build', *options])
            require(cmd[-2] == ('--filter' if part == 1 else '--skip'))
            selected = [s for s in suite if bool(re.search(cmd[-1], s)) == (part == 1)]
            records = [f"Test Case '-[{name.replace('/', ' ')}]' {status}" for name in selected
                       for status in ('started', 'passed')]
            records.extend(["Test Suite 'Selected tests' passed at time",
                            f' Executed {len(selected)} tests, with 0 failures (0 unexpected)'])
            self.stdout = io.BytesIO(('\n'.join(records) + '\n').encode())

        def __enter__(self):
            return self

        def __exit__(self, *exc):
            self.stdout.close()

        def wait(self):
            return 0

    commands = Mock(run=command, check_output=capture, Popen=SwiftTests)
    with patch.object(ci, 'ROOT', scripts.parent), patch.object(ci, 'subprocess', commands), \
         patch.object(ci, 'checkout') as checkout, patch.dict(os.environ, GITHUB_OUTPUT=str(worker / 'outputs'),
                                                             GH_TOKEN='synthetic'):
        for role in ('package', *ci.PARTS):
            expect('Jobadapter ' + role, 'OK', lambda: ci.build(role, proof, tmp))
            checkout.assert_called_with(product, proof['candidate']['commit'], proof['tree'])
    require(len([cmd for cmd in events if cmd[-1] == 'scripts/build-dmg.sh']) == 1)
    require(len([cmd for cmd in events if cmd[4:] == ['swift', 'build', '--build-tests', *options]]) == 2)


def mutate(path, data, label, code, call):
    old = path.read_bytes()
    path.write_bytes(data)
    try:
        expect(label, code, call)
    finally:
        path.write_bytes(old)


def offline(tmp, proof):
    current = ci.identity(env)
    expect('Parallele Produktentwicklung', 'OK', lambda: ci.control_delta(['Sources/Wupsy/New.swift'], proof['rules']))
    for path in ('PROJECT.md', 'scripts/ci-hotfix.py', ci.WORKFLOW, 'Sources/Rule.md'):
        expect('Steueränderung ' + path, 'CONTROL_DRIFT', lambda: ci.control_delta([path], proof['rules']))
    for key, value, code in [('GITHUB_WORKFLOW_REF', 'other', 'WORKFLOW'),
                             ('GITHUB_REF', 'refs/heads/other', 'WORKFLOW'),
                             ('GITHUB_REPOSITORY', 'fixture/fork', 'WORKFLOW'),
                             ('GITHUB_EVENT_NAME', 'push', 'WORKFLOW'),
                             ('GITHUB_WORKFLOW_SHA', '0'*40, 'WORKFLOW_SHA')]:
        expect(key, code, lambda: ci.identity({**env, key: value}))
    for key, value in [('order', '0'*64), ('control', '0'*40), ('run', '41'), ('attempt', '1')]:
        expect('Bindung ' + key, 'BINDING', lambda: ci.binding({**proof, key: value}, current))
    with patch.object(ci.subprocess, 'check_output', side_effect=[proof['candidate']['commit'].encode(), b'0'*40]):
        expect('Anderer Produktbaum', 'TREE', lambda: ci.checkout(tmp, proof['candidate']['commit'], proof['tree']))
    with patch.object(ci.subprocess, 'check_output', return_value=b'0'*40):
        expect('Anderer Checkout', 'CHECKOUT', lambda: ci.checkout(tmp, current['control']))
    jobs = {'preflight': dict(result='success', outputs=dict(proof=ci.encode(proof),
                                                            candidate=proof['candidate']['commit']))}
    for role in ci.ROLES:
        jobs[role] = dict(result='success', outputs={})
    expect('Falsches H', 'HEAD', lambda: ci.dependencies({**jobs, 'preflight': dict(result='success',
        outputs=dict(jobs['preflight']['outputs'], candidate='0'*40))}, ci.ROLES))
    for role in jobs:
        expect('Fehlend ' + role, 'JOBS', lambda: ci.dependencies(
            {k: v for k, v in jobs.items() if k != role}, ci.ROLES))
        for result in ('cancelled', 'failure', 'skipped'):
            expect(role + ' ' + result, 'RESULT', lambda: ci.dependencies(
                {**jobs, role: dict(result=result)}, ci.ROLES))

    data = tmp / 'data'
    data.mkdir()
    workers(data, proof)
    tests = lambda: ci.verify_tests(data, proof)
    expect('Inventar und XCTest', 'OK', tests)
    first, second = data / 'part1', data / 'part2'
    mutate(first / 'part.txt', b'other\n', 'Auswahl', 'PARTITION', tests)
    mutate(first / 'source.txt', b'wrong\n', 'Testcommit', 'TEST_SOURCE', tests)
    mutate(second / 'binding.json', fixtures.encode(dict(proof, attempt='1')), 'Testversuch', 'TEST_BINDING', tests)
    mutate(first / 'output.log', b'', 'Keine Starts', 'XCTest starts', tests)
    for path in (first, second):
        (path / 'all.txt').write_bytes(all_bytes + b'WupsyTests.Zzzz/testNew\n')
    expect('Beide Inventare identisch manipuliert', 'INVENTORY', tests)
    for path in (first, second):
        (path / 'all.txt').write_bytes(all_bytes)
    log = (second / 'output.log').read_bytes()
    mutate(second / 'output.log', log.replace(b'passed', b'skipped', 1),
           'Pflichtfall übersprungen', 'Mandatory test skipped', tests)
    log = (first / 'output.log').read_bytes()
    mutate(first / 'output.log', log.replace(b'passed', b'skipped', 1).replace(
        b'with 0 failures', b'with 1 test skipped and 0 failures'), 'Fremder Skip', 'SKIPS', tests)

    package = data / 'package'
    image, sidecar, provenance = ci.package_files(proof)
    dmg = sha(b'original')
    check = lambda: ci.verify_package(package, proof)
    mutate(package / image, b'fake', 'Geändertes DMG', 'SUM', check)
    for key, value in [('commit', proof['control']), ('run_attempt', '1'), ('run_id', '43'),
                       ('version', '0.12.8'), ('build', '22'), ('repository', 'fork/repo')]:
        raw = (package / provenance).read_text()
        mutate(package / provenance, re.sub('^'+key+'=.*$', key+'='+value, raw, flags=re.M).encode(),
               'Herkunft ' + key, 'ORIGIN', check)

    run = dict(id=42, run_attempt=2, head_sha=proof['control'], head_branch='main', path=ci.WORKFLOW,
               event='workflow_dispatch', repository=dict(full_name=hf.REPO),
               head_repository=dict(full_name=hf.REPO), workflow_id=88)
    replies = {'runs/42': fixtures.encode(run)}
    records = [dict(name=k, id=i+10, run_id=42, run_attempt=2, head_sha=proof['control'],
                    status='completed', conclusion='success', started_at='start', completed_at='end',
                    labels=['fixture']) for i, k in enumerate(jobs)]
    def job_rows(rows):
        return dict(total_count=len(rows), jobs=rows)
    replies['runs/42/attempts/2/jobs?per_page=100'] = fixtures.encode(job_rows(records))
    expect('API fehlender Pflichtjob', 'JOB_SET', lambda: ci.job_records(job_rows(records[:-1]), proof))
    expect('API doppelte Job-ID', 'JOB_IDS', lambda: ci.job_records(job_rows(records + [records[0]]), proof))
    for k, v in [('run_attempt', 1), ('conclusion', 'skipped'), ('status', 'in_progress')]:
        expect('API Pflichtjob ' + k, 'JOB_RECORD', lambda: ci.job_records(
            job_rows([{**records[0], k: v}, *records[1:]]), proof))

    for key, value in [('run_attempt', 1), ('head_sha', '0'*40), ('path', ci.WORKFLOW+'.other'),
                       ('head_repository', dict(full_name='fork/repo'))]:
        expect('API ' + key, 'API_RUN', lambda: ci.check_run({**run, key: value}, proof))

    def publish_fixture(role, ident):
        raw = packed({p.name: p.read_bytes() for p in (data / role).iterdir()})
        meta = dict(id=ident, name=ci.artifact_name(role, proof), expired=False, size_in_bytes=len(raw),
                    digest='sha256:' + sha(raw), workflow_run=dict(id=42, head_sha=proof['control']))
        replies[f'artifacts/{ident}'] = fixtures.encode(meta)
        replies[f'artifacts/{ident}/zip'] = raw
        outputs = jobs[role]['outputs']
        outputs.update(id=str(ident), digest=sha(raw))
        return ci.artifact_info(meta, role, outputs, proof)

    info = publish_fixture('package', 1)
    jobs['package']['outputs']['dmg'] = dmg
    publish_fixture('part1', 2)
    publish_fixture('part2', 3)
    meta = json.loads(replies['artifacts/1'])
    for k, v, code in [('expired', True, 'ARTIFACT'), ('id', 99, 'ARTIFACT'), ('name', 'hotfix-42-1-package', 'ARTIFACT'),
                        ('digest', 'sha256:'+'1'*64, 'DIGEST'), ('size_in_bytes', 0, 'ARTIFACT'),
                        ('workflow_run', dict(id=40, head_sha=proof['control']), 'ARTIFACT')]:
        expect('Archiv ' + k, code, lambda: ci.artifact_info({**meta, k: v}, 'package', jobs['package']['outputs'], proof))
    with patch.object(ci, 'api', side_effect=replies.__getitem__):
        original = replies['artifacts/1/zip']
        replies['artifacts/1/zip'] = original + b'x'
        expect('Archiv ausgetauscht', 'DOWNLOAD', lambda: ci.download('package', jobs['package']['outputs'],
                                                                      proof, tmp / 'bad'))
        replies['artifacts/1/zip'] = original
        compat_tmp = tmp / 'mac'
        compat_tmp.mkdir()
        with patch.dict(os.environ, GITHUB_ENV=str(tmp / 'app.env')):
            expect('macOS 15 Originalbezug', 'OK', lambda: ci.collect(jobs, proof, compat_tmp, False))
        require((compat_tmp / 'artifact' / image).read_bytes() == b'original')
        verifier = (compat_tmp / 'compat-control' / hf.VERIFY).read_text()
        require(verifier.replace(proof['framework'], hf.local('verify-app').SPARKLE_DIGEST) ==
                (ci.ROOT / hf.VERIFY).read_text())
        compat = data / 'compat'
        shutil.copytree(compat_tmp / 'compat', compat)
        (compat / 'stages.txt').write_text(''.join(f'{stage}\tok\t0\t1\n' for stage in (
            'provenance', 'artifact-mount', 'app-check', 'smoke-start')))
        (compat / 'provenance.txt').write_text(
            f"run_id=42\nartifact_run_id=42\nrun_attempt=2\ngithub_sha={proof['control']}\n"
            f"commit={proof['control']}\nmachine=arm64\nmacos=15.8\n")
        (compat / 'app-info.txt').write_text('app_version=0.12.1\napp_build=11\n')
        (compat / 'smoke-result.txt').write_text('initialization_reached=yes\nalive_after_15s=yes\n'
                                                'quit=controlled (Apple event)\nnew_crash_reports=0\n')
        receipt = ci.compat_receipt(proof, info, dmg)
        check15 = lambda: ci.check_compat(compat, receipt)
        mutate(compat / 'binding.json', fixtures.encode(dict(receipt, dmg='1'*64)), 'Fremdes 15-DMG', 'COMPAT', check15)
        mutate(compat / 'provenance.txt', (compat / 'provenance.txt').read_bytes().replace(
            b'macos=15.', b'macos=26.'), 'Falscher 15-Runner', 'RUNNER_15', check15)
        mutate(compat / 'stages.txt', b'', '15-Stufe fehlt', 'STAGES', check15)
        mutate(compat / 'app-info.txt', b'app_version=0.12.1\napp_build=12\n', '15-Build', 'APP', check15)
        mutate(compat / 'smoke-result.txt', (compat / 'smoke-result.txt').read_bytes().replace(
            b'controlled', b'SIGTERM'), '15-Abbruch', 'SMOKE', check15)
        publish_fixture('compat', 4)
        gate = tmp / 'gate'
        gate.mkdir()
        with patch.dict(os.environ, GITHUB_JOB='gate', RUNNER_TEMP=str(gate), DEPENDENCIES=ci.encode(jobs)), \
             patch.object(ci, 'checkout') as checkout, patch.object(ci, 'final_refs', return_value=proof['control']):
            expect('Gesamtgate', 'OK', ci.main)
            checkout.assert_called_once_with(ci.ROOT, proof['control'])
        report = json.loads((gate / 'hotfix-evidence.json').read_bytes())
        require(report['proof'] == proof and report['artifacts']['package'] == info and report['dmg'] == dmg)


if __name__ == '__main__':
    with hf.scratch() as tmp, patch.dict(os.environ, env):
        expect('YAML, Aktionen, Rechte, Optionen und Shellsyntax', 'OK', workflow)
        proof = synthetic_preflight(tmp)
        os.environ.update(env)
        expect('S3 bis Laufbeleg', 'OK', lambda: require(proof['control'] == env['GITHUB_SHA']))
        offline(tmp, proof)
    print(f'{len(cases)} Fälle bestanden')
