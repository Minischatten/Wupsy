"""Control-side adapter for security-hotfix.yml. No publishing or production signing."""
import io
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import stat
import subprocess
import sys
import urllib.parse
import urllib.request
import zipfile
from importlib.util import module_from_spec, spec_from_file_location

ROOT = Path(__file__).resolve().parents[1]
spec = spec_from_file_location('hotfix', ROOT / 'scripts/check-hotfix.py')
hf = module_from_spec(spec)
spec.loader.exec_module(hf)
inventory = hf.local('ci-inventory')
need = hf.need
WORKFLOW = '.github/workflows/security-hotfix.yml'
REF = 'refs/heads/main'
PATTERN = r'^WupsyTests\.([A-V]|WSS[A-E])'
OPTIONS = '--build-system swiftbuild --jobs 2 -Xswiftc -O -Xswiftc -assert-config -Xswiftc Debug'
PARTS = ('part1', 'part2')
ROLES = ('package', *PARTS, 'compat')
SELECTION = {'all.txt', 'part.txt', 'source.txt', 'output.log', 'binding.json'}
LIMIT = 384 << 20


def encode(value):
    return json.dumps(value, sort_keys=True, separators=(',', ':'))


def decode(value):
    return hf.parse((value + '\n').encode())


def output(key, value):
    need('\n' not in value and '\r' not in value, 'OUTPUT', 'Mehrzeilige Ausgabe')
    with open(os.environ['GITHUB_OUTPUT'], 'a', encoding='utf-8') as stream:
        print(key + '=' + value, file=stream)


def identity(env):
    need(env['GITHUB_REPOSITORY'] == hf.REPO and env['GITHUB_REF'] == REF
         and env['GITHUB_EVENT_NAME'] == 'workflow_dispatch'
         and env['GITHUB_WORKFLOW_REF'] == f'{hf.REPO}/{WORKFLOW}@{REF}',
         'WORKFLOW', 'Falsches Repository, Ereignis oder Workflow-Ref')
    c = env['GITHUB_SHA']
    hf.hexid(c)
    need(env['GITHUB_WORKFLOW_SHA'] == c, 'WORKFLOW_SHA', 'Workflow stammt nicht von C')
    run, attempt = env['GITHUB_RUN_ID'], env['GITHUB_RUN_ATTEMPT']
    need(all(re.fullmatch('[1-9][0-9]*', n) for n in (run, attempt)), 'RUN', 'Ungültiger Lauf')
    hf.hexid(env['ORDER_SHA256'], 64)
    return dict(control=c, workflow=env['GITHUB_WORKFLOW_REF'], run=run, attempt=attempt,
                order=env['ORDER_SHA256'])


def checkout(path, commit, tree=None):
    def git(*args):
        return subprocess.check_output(['git', '--no-replace-objects', *args], cwd=path).decode().strip()
    need(git('rev-parse', 'HEAD') == commit, 'CHECKOUT', 'Falscher Checkout')
    if tree:
        need(git('rev-parse', 'HEAD^{tree}') == tree, 'TREE', 'Git-Baum weicht von H ab')
    need(not git('status', '--porcelain', '--untracked-files=all', '--ignored'),
         'DIRTY', 'Checkout enthält fremde oder geänderte Dateien')


def binding(value, expected):
    hf.fields(value, 'control workflow run attempt order base candidate tree framework inventory skips approval previous rules', 'Laufbeleg')
    for key, wanted in expected.items():
        need(value[key] == wanted, 'BINDING', f'Laufbeleg weicht ab: {key}')
    previous = value['previous']
    hf.fields(previous, 'version build dmgSha256 tagObject commit', 'Ausgangsstand')
    hf.hexid(previous['tagObject'])
    hf.hexid(previous['dmgSha256'], 64)
    hf.numbers(previous['version'], previous['build'])
    need(previous['commit'] == value['base'] and set(hf.RULES) <= set(value['rules']),
         'BASE_RULES', 'Ausgangsstand oder Regelumfang widersprüchlich')
    h = value['candidate']
    hf.fields(h, 'commit version build', 'Kandidat')
    hf.numbers(h['version'], h['build'])
    for oid in (value['base'], h['commit'], value['tree']):
        hf.hexid(oid)
    need(h['commit'] not in (value['base'], value['control']), 'ROLES', 'Ungültiges H')
    for key in ('inventory', 'skips', 'framework', 'approval'):
        hf.hexid(value[key], 64)
    return value


def unpack(data, folder, allowed=None):
    # Flat, fresh directory. Never use extractall or interpret archived permissions.
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        items = archive.infolist()
        names = {i.filename for i in items}
        need(0 < len(items) == len(names) <= 64 and sum(i.file_size for i in items) <= LIMIT,
             'ZIP', 'Leeres, doppeltes oder zu großes Archiv')
        need(allowed is None or names == allowed, 'FILES', 'Unerwartete Archivdateien')
        for item in items:
            need(re.fullmatch('[A-Za-z0-9][A-Za-z0-9._-]{0,180}', item.filename)
                 and item.orig_filename == item.filename
                 and stat.S_IFMT(item.external_attr >> 16) in (0, stat.S_IFREG),
                 'ZIP_PATH', 'Ungültiger Dateiname oder Dateityp')
        folder.mkdir(mode=0o700)
        for item in items:
            with (folder / item.filename).open('xb') as f:
                f.write(archive.read(item))


class Direct(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        raise hf.Rejected('TRANSFER', 'Keine Weiterleitung des geschützten Abrufs')


def protected_packet():
    url = os.environ.pop('PACKET_URL')
    approved = os.environ.pop('PACKET_SHA256')
    hf.hexid(approved, 64)
    try:
        parts = urllib.parse.urlsplit(url)
        need(parts.scheme == 'https' and parts.hostname and not parts.username and not parts.fragment,
             'TRANSFER', 'Direkte HTTPS-Adresse fehlt')
        with urllib.request.build_opener(Direct()).open(url, timeout=90) as response:
            data = response.read(LIMIT + 1)
    except Exception:
        raise hf.Rejected('TRANSFER', 'Geschützter Abruf fehlgeschlagen') from None
    packet_check(data, approved)
    return data


def packet_check(data, approved):
    need(len(data) <= LIMIT and hf.digest(data) == approved, 'PACKET', 'Prüfpaket weicht von Freigabe ab')


class RemoteRefs(hf.Git):
    def ref(self, name, code):
        # checkout with fetch-depth 0 records the observed branch tips under origin.
        return super().ref(name.replace('refs/heads/', 'refs/remotes/origin/'), code)


def approve(folder, current, actor):
    approval = hf.parse(hf.read(folder / 'approval.json'))
    hf.fields(approval, 'control actor order inventory skips highestVersion highestBuild latest', 'Freigabe')
    for key in ('control', 'order'):
        need(approval[key] == current[key], 'APPROVAL', f'Freigabe widerspricht {key}')
    need(approval['actor'] == actor and actor, 'ACTOR', 'Startperson nicht bestätigt')
    order = hf.order_data(hf.read(folder / 'order.json'), current['order'])
    need(order['control'] == current['control'], 'CONTROL', 'Auftrag gilt für anderen Steuercommit')
    hf.history(order, (approval['highestVersion'], approval['highestBuild']), approval['latest'])
    stem = 'Wupsy-' + order['base']['version'] + '.dmg'
    names = {'approval.json', 'order.json', 'review.json', 'approved.patch', stem, stem + '.sha256',
             'herkunft.provenance', 'abnahme.json', 'appcast.xml', 'hinweise-de.txt', 'hinweise-en.txt'}
    if order['scope']['kind'] == 'sparkle':
        names.update({'supplier.txt', hf.ARCHIVE})
    need({p.name for p in folder.iterdir()} == names, 'PACKET_FILES', 'Unvollständiges oder fremdes Prüfpaket')
    return approval, order


def preflight(current):
    with hf.scratch() as tmp:
        folder = tmp / 'evidence'
        unpack(protected_packet(), folder)
        a, o = approve(folder, current, os.environ['GITHUB_ACTOR'])
        need(os.environ['GITHUB_TRIGGERING_ACTOR'] == a['actor'], 'ACTOR', 'Unbestätigter Wiederholungsstart')
        git = RemoteRefs(ROOT / '.git', tmp)
        result = hf.verify(git, folder, a['order'], (a['highestVersion'], a['highestBuild']), a['latest'])
        base = o['base']
        hf.release.check_previous_is_latest(dict(version=base['version'], sha256=base['dmgSha256']), hf.REPO)
        # S3 has already checked this precise H tree against B and the supplier.
        verifier = git.blob(git.tree(result['candidate']['commit'])[2][hf.VERIFY]).decode()
        framework = hf.one(verifier, "^SPARKLE_DIGEST = '([a-f0-9]{64})'$")
        proof = binding(dict(current, approval=hf.release.sha256(folder / 'approval.json'),
                             previous=base, rules=sorted(o['rules']),
                             framework=framework, base=result['base'], candidate=result['candidate'], tree=result['tree'],
                             inventory=a['inventory'], skips=a['skips']), current)
    output('proof', encode(proof))
    output('candidate', proof['candidate']['commit'])
    print(encode(proof))


def artifact_name(role, proof):
    return f"hotfix-{proof['run']}-{proof['attempt']}-{role}"


def package_files(proof):
    stem = 'Wupsy-' + proof['candidate']['version']
    return stem + '.dmg', stem + '.dmg.sha256', stem + '.provenance'


def verify_package(path, proof, record=False):
    h = proof['candidate']
    dmg, checksum, provenance = package_files(proof)
    image = path / dmg
    need(image.is_file() and not image.is_symlink() and image.stat().st_size > 0, 'DMG', 'DMG fehlt')
    sha = hf.release.sha256(image)
    need(hf.read(path / checksum) == f'{sha}  {dmg}\n'.encode(), 'SUM', 'DMG-Prüfsumme falsch')
    fields = dict(commit=h['commit'], ref=REF, repository=hf.REPO, run_id=proof['run'],
                  run_attempt=proof['attempt'], version=h['version'], build=h['build'], dmg=dmg, sha256=sha)
    if record:
        with (path / provenance).open('x') as out:
            for k, v in fields.items():
                print(f'{k}={v}', file=out)
    need(hf.release.fields(path / provenance) == fields, 'ORIGIN', 'DMG-Herkunft weicht von H oder Lauf ab')
    return sha


def run_tests(product, folder, proof, part, env):
    options = OPTIONS.split()
    run = lambda cmd, **kw: subprocess.run(cmd, check=True, cwd=product, env=env, **kw)
    resource = str(ROOT / 'scripts/ci-resource-log.sh')
    run(['scripts/register-test-app.sh'])
    run([resource, 'run', 'test-build', '--', 'swift', 'build', '--build-tests', *options])
    listed = run(['swift', 'test', 'list', '--skip-build', *options], stdout=subprocess.PIPE)
    names = sorted(x for x in listed.stdout.splitlines() if x.startswith(b'WupsyTests.'))
    (folder / 'all.txt').write_bytes(b''.join(n + b'\n' for n in names))
    need(hf.release.sha256(folder / 'all.txt') == proof['inventory'], 'INVENTORY', 'Inventar vor Testlauf verändert')
    inventory.main('select', folder, str(part))
    (folder / 'source.txt').write_text(source(proof, part, len(names), len(inventory.lines(folder / 'part.txt'))))
    pattern = subprocess.check_output([sys.executable, '-I', '-B', ROOT / 'scripts/ci-inventory.py',
                                       'filter', folder, str(part)], env=env).decode().strip()
    cmd = [resource, 'run', f'tests-part-{part}', '--', 'swift', 'test', '--skip-build', *options,
           '--filter' if part == 1 else '--skip', pattern]
    with (folder / 'output.log').open('xb') as log:
        with subprocess.Popen(cmd, cwd=product, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as proc:
            for line in proc.stdout:
                log.write(line)
                sys.stdout.buffer.write(line)
            need(proc.wait() == 0, 'TEST_EXIT', f'Testteil {part} fehlgeschlagen')
    inventory.main('verify', folder, str(part))
    (folder / 'binding.json').write_text(encode(proof) + '\n')


def source(proof, part, total, selected):
    return (f"commit={proof['candidate']['commit']}\npart={part}\npattern={PATTERN}\n"
            f"options={OPTIONS}\ntotal={total}\nselected={selected}\n")


def build(role, proof, tmp):
    product = ROOT.parent / 'product'
    h = proof['candidate']
    checkout(product, h['commit'], proof['tree'])
    need((product / 'VERSION').read_bytes() == (h['version'] + '\n').encode(), 'VERSION', 'Version abweichend')
    print(f"Workflow C={proof['control']} product H={h['commit']} tree={proof['tree']}", flush=True)
    env = {k: v for k, v in os.environ.items() if not k.startswith(('ACTIONS_', 'INPUT_'))
           and k not in ('GH_TOKEN', 'GITHUB_TOKEN', 'GITHUB_ENV', 'GITHUB_PATH', 'GITHUB_OUTPUT',
                         'GITHUB_STEP_SUMMARY', 'GITHUB_STATE', 'GITHUB_EVENT_PATH')}
    need(not any(k in env for k in ('BUILD_NUMBER', 'DIST_DIR', 'SIGNING_IDENTITY',
                                    'UPDATE_TEST_PUBLIC_KEY', 'UPDATE_TEST_FEED_URL')),
         'ENV', 'Unzulässige Bauumgebung')
    folder = tmp / role
    folder.mkdir()
    stop = secrets.token_hex(24)
    print(f'::stop-commands::{stop}', flush=True)
    try:
        def run(*cmd):
            subprocess.run(cmd, check=True, cwd=product, env=env)
        run('swift', '--version')
        if role == 'package':
            run('xcrun', 'swift-format', '--version')
            run('scripts/format.sh', '--check')
            run('python3', '-m', 'venv', '.venv')
            env['LAYOUT_PYTHON'] = str(product / '.venv/bin/python')
            run(env['LAYOUT_PYTHON'], '-m', 'pip', 'install', '-r', 'scripts/requirements-dmg.txt')
            run(ROOT / 'scripts/ci-resource-log.sh', 'run', 'package', '--', 'bash', 'scripts/build-dmg.sh')
            for name in package_files(proof)[:2]:
                path = product / 'dist' / name
                need(path.is_file() and not path.is_symlink(), 'DMG', 'Paketdatei fehlt')
                shutil.copyfile(path, folder / name)
            sha = verify_package(folder, proof, record=True)
            output('dmg', sha)
        else:
            run_tests(product, folder, proof, int(role[-1]), env)
        need(subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=product, env=env).decode().strip() == h['commit'],
             'HEAD', 'Produktcommit wurde verändert')
        subprocess.run(['git', 'diff', '--exit-code', '--no-ext-diff', 'HEAD', '--'], cwd=product, check=True, env=env)
    finally:
        print(f'::{stop}::', flush=True)


def dependencies(jobs, roles):
    need(set(jobs) == {'preflight', *roles}, 'JOBS', 'Pflichtjobs fehlen oder sind unbekannt')
    for role, job in jobs.items():
        need(job.get('result') == 'success', 'RESULT', f'Pflichtjob {role} nicht erfolgreich')
    receipt = jobs['preflight']['outputs']
    proof = decode(receipt['proof'])
    need(receipt['candidate'] == proof['candidate']['commit'], 'HEAD', 'H weicht von Vorprüfung ab')
    return proof


def api(path):
    return subprocess.check_output(['gh', 'api', f'repos/{hf.REPO}/actions/{path}'])


def check_run(run, proof):
    need(str(run['id']) == proof['run'] and str(run['run_attempt']) == proof['attempt']
         and run['head_sha'] == proof['control'] and run['head_branch'] == 'main'
         and run['path'] == WORKFLOW and run['event'] == 'workflow_dispatch'
         and run['repository']['full_name'] == run['head_repository']['full_name'] == hf.REPO,
         'API_RUN', 'Workflow, Herkunft, Versuch oder Steuercommit im Lauf falsch')


def job_records(response, proof):
    rows = response['jobs']
    need(len(rows) == response['total_count'] and len({row['id'] for row in rows}) == len(rows),
         'JOB_IDS', 'Unvollständige oder doppelte Job-IDs')
    expected = {'preflight', *ROLES}
    results = {}
    for row in rows:
        role = row['name']
        if role == 'gate':
            continue  # This job is not yet complete.
        need(role in expected and role not in results and str(row['run_id']) == proof['run']
             and row['head_sha'] == proof['control'] and str(row['run_attempt']) == proof['attempt']
             and row['status'] == 'completed' and row['conclusion'] == 'success',
             'JOB_RECORD', 'Unerwarteter Job oder abweichender Versuch: ' + role)
        results[role] = {key: row[key] for key in ('id', 'conclusion', 'started_at', 'completed_at', 'labels')}
    need(set(results) == expected, 'JOB_SET', 'Pflichtjobs fehlen in diesem Versuch')
    return results


def artifact_info(meta, role, outputs, proof):
    run = meta['workflow_run']
    need(str(meta['id']) == outputs['id'] and meta['name'] == artifact_name(role, proof)
         and str(run['id']) == proof['run'] and run['head_sha'] == proof['control']
         and meta['expired'] is False and 0 < meta['size_in_bytes'] <= LIMIT,
         'ARTIFACT', f'Falsche Artefaktzuordnung für {role}')
    sha = outputs['digest'].removeprefix('sha256:')
    hf.hexid(sha, 64)
    need(meta['digest'] == 'sha256:' + sha, 'DIGEST', f'Archivdigest für {role} weicht ab')
    return dict(id=outputs['id'], name=meta['name'], sha256=sha, size=meta['size_in_bytes'])


def download(role, outputs, proof, folder):
    ident = outputs['id']
    need(re.fullmatch('[1-9][0-9]*', ident), 'ARTIFACT_ID', f'Fehlende Artefakt-ID für {role}')
    endpoint = 'artifacts/' + ident
    info = artifact_info(json.loads(api(endpoint)), role, outputs, proof)
    data = api(endpoint + '/zip')
    need(len(data) == info['size'] and hf.digest(data) == info['sha256'],
         'DOWNLOAD', f'Archivgröße oder Bytes für {role} weichen ab')
    files = set(package_files(proof)) if role == 'package' else SELECTION if role in PARTS else None
    unpack(data, folder, files)
    return info


def verify_tests(root, proof):
    skipped = []
    combined = []
    for part in (1, 2):
        folder = root / f'part{part}'
        need(hf.parse(hf.read(folder / 'binding.json')) == proof, 'TEST_BINDING', 'Fremder Testbeleg')
        need(hf.release.sha256(folder / 'all.txt') == proof['inventory'], 'INVENTORY', 'Gesamtinventar weicht ab')
        suite, desktop, parts = inventory.partition(folder, PATTERN)
        selected = inventory.lines(folder / 'part.txt')
        need(selected == parts[part], 'PARTITION', f'Testteil {part} stimmt nicht')
        need(hf.read(folder / 'source.txt') == source(proof, part, len(suite), len(selected)).encode(),
             'TEST_SOURCE', f'Metadaten von Testteil {part} stimmen nicht')
        inventory.verify_run(folder, selected)
        combined.extend(selected)
        log = (folder / 'output.log').read_text(encoding='utf-8')
        skipped.extend(n + '/' + m for n, m in re.findall(
            r"^Test Case '-\[(\w+\.\w+) (\w+)\]' skipped\b", log, re.M))
    inventory.compare(combined + desktop, suite, 'Vollständige Testauswahl')
    skip_bytes = ''.join(x + '\n' for x in sorted(skipped)).encode()
    need(hf.digest(skip_bytes) == proof['skips'], 'SKIPS', 'Auslassungen nicht vorab bestätigt')
    return dict(total=len(suite), selected=len(combined), desktop=desktop, skipped=sorted(skipped),
                hashes={role: {name: hf.release.sha256(root / role / name) for name in sorted(SELECTION)}
                        for role in PARTS})


def compat_tools(tmp, proof):
    # The current control checkout may pin a different Sparkle version.
    # Run C's unchanged compatibility logic with only the S3-validated pin substituted.
    path = tmp / 'compat-control'
    scripts = path / 'scripts'
    scripts.mkdir(parents=True)
    (path / 'VERSION').write_text(proof['candidate']['version'] + '\n')
    for name in ('ci-compat-app.sh', 'config.sh', 'update-settings.json'):
        shutil.copy(ROOT / 'scripts' / name, scripts / name)
    code = (ROOT / hf.VERIFY).read_text()
    old = hf.one(code, "^SPARKLE_DIGEST = '([a-f0-9]{64})'$")
    hf.hexid(proof['framework'], 64)
    (path / hf.VERIFY).write_text(hf.replace(code, old, proof['framework']))


def compat_receipt(proof, info, sha):
    return dict(binding=proof, package=info, dmg=sha)


def check_compat(folder, expected):
    need(hf.parse(hf.read(folder / 'binding.json')) == expected, 'COMPAT', 'macOS 15 prüfte ein anderes Paket')
    stages = [line.split('\t') for line in inventory.lines(folder / 'stages.txt')]
    need([row[0] for row in stages] == ['provenance', 'artifact-mount', 'app-check', 'smoke-start']
         and all(len(row) == 4 and row[1:3] == ['ok', '0'] for row in stages),
         'STAGES', 'macOS-15-Prüfstufen unvollständig')
    runner = hf.release.fields(folder / 'provenance.txt')
    proof = expected['binding']
    need(runner['run_id'] == runner['artifact_run_id'] == proof['run']
         and runner['run_attempt'] == proof['attempt'] and runner['github_sha'] == runner['commit'] == proof['control']
         and runner['machine'] == 'arm64' and runner['macos'].startswith('15.'),
         'RUNNER_15', 'Abweichender macOS-15-Runner oder Lauf')
    app = hf.release.fields(folder / 'app-info.txt')
    h = expected['binding']['candidate']
    need(app['app_version'] == h['version'] and app['app_build'] == h['build'],
         'APP', 'App-Version oder Build unter macOS 15 abweichend')
    smoke = hf.release.fields(folder / 'smoke-result.txt')
    need(smoke['initialization_reached'].startswith('yes') and smoke['alive_after_15s'] == 'yes'
         and smoke['quit'].startswith('controlled ') and smoke['new_crash_reports'] == '0',
         'SMOKE', 'Start, kontrolliertes Beenden oder Absturzfreiheit unter macOS 15 nicht bestätigt')


def control_delta(paths, rules):
    for path in paths:
        need(path.startswith(('Sources/', 'Tests/')) and path not in rules and not path.endswith('.md'),
             'CONTROL_DRIFT', 'Regeln, Steuerung oder sonstige gemeinsame Dateien seit C verändert')


def final_refs(proof):
    # The gate fetches current remote-tracking refs and tags in a new full checkout.
    def git(*args):
        return subprocess.check_output(['git', '--no-replace-objects', *args], cwd=ROOT).decode()
    def ref(name):
        return git('show-ref', '--verify', '--hash', name).strip()
    previous = proof['previous']
    h = proof['candidate']
    need(ref('refs/remotes/origin/hotfix/' + h['version']) == h['commit'],
         'HEAD', 'Hotfix-Zweig seit Vorprüfung verschoben')
    need(ref('refs/tags/v' + previous['version']) == previous['tagObject'],
         'TAG', 'Veröffentlichter Tag seit Vorprüfung verschoben')
    need(not git('for-each-ref', '--format=%(refname)', 'refs/tags/v' + h['version']),
         'TARGET_TAG', 'Zieltag zwischenzeitlich belegt')
    main = ref('refs/remotes/origin/main')
    hf.hexid(main)
    if main != proof['control']:
        delta = git('diff', '--no-ext-diff', '--no-renames', '--name-only', '-z', proof['control'], main, '--')
        control_delta(delta.split('\0')[:-1], proof['rules'])
    hf.release.check_previous_is_latest(dict(version=previous['version'], sha256=previous['dmgSha256']), hf.REPO)
    return main


def collect(jobs, proof, tmp, gate):
    run = json.loads(api('runs/' + proof['run']))
    check_run(run, proof)
    package = jobs['package']['outputs']
    info = download('package', package, proof, tmp / 'artifact')
    sha = verify_package(tmp / 'artifact', proof)
    need(package['dmg'] == sha, 'DMG_BINDING', 'DMG weicht vom Paketjob ab')
    receipt = compat_receipt(proof, info, sha)
    if not gate:
        compat_tools(tmp, proof)
        path = tmp / 'compat'
        path.mkdir()
        (path / 'binding.json').write_text(encode(receipt) + '\n')
        (path / 'origin.txt').write_text(encode(receipt) + '\n')
        with open(os.environ['GITHUB_ENV'], 'a') as f:
            print('EXPECT_VERSION=' + proof['candidate']['version'], file=f)
            print('EXPECT_BUILD=' + proof['candidate']['build'], file=f)
        return
    endpoint = f"runs/{proof['run']}/attempts/{proof['attempt']}/jobs?per_page=100"
    records = job_records(json.loads(api(endpoint)), proof)
    artifacts = {'package': info}
    for role in (*PARTS, 'compat'):
        artifacts[role] = download(role, jobs[role]['outputs'], proof, tmp / role)
    need(len({a['id'] for a in artifacts.values()}) == 4, 'IDS', 'Doppelte Artefakt-ID')
    tests = verify_tests(tmp, proof)
    check_compat(tmp / 'compat', receipt)
    report = dict(result='CI-only', finalMain=final_refs(proof), proof=proof, artifacts=artifacts, dmg=sha, tests=tests,
                  workflowId=run['workflow_id'], jobs=records)
    (tmp / 'hotfix-evidence.json').write_text(encode(report) + '\n')
    print(encode(report))


def main():
    role = os.environ['GITHUB_JOB']
    current = identity(os.environ)
    checkout(ROOT, current['control'])
    print('Runner', role, os.environ.get('ImageOS'), os.environ.get('ImageVersion'), flush=True)
    need(os.environ['TEST_PART_1'] == PATTERN and os.environ['TEST_OPTIONS'] == OPTIONS,
         'OPTIONS', 'Testoptionen weichen vom regulären Vertrag ab')
    if role == 'preflight':
        preflight(current)
        return
    tmp = Path(os.environ['RUNNER_TEMP'])
    jobs = decode(os.environ['DEPENDENCIES'])
    roles = ROLES if role == 'gate' else ('package',) if role == 'compat' else ()
    proof = binding(dependencies(jobs, roles), current)
    if role in ('package', *PARTS):
        build(role, proof, tmp)
    else:
        need(role in ('compat', 'gate'), 'JOB', 'Unbekannter Job')
        collect(jobs, proof, tmp, role == 'gate')


if __name__ == '__main__':
    try:
        main()
    except Exception as error:
        # Never put untrusted diagnostic lines or protected download URLs into workflow commands.
        print('ABBRUCH', repr(str(error))[:600] if isinstance(error, (hf.Rejected, ValueError))
              else type(error).__name__, file=sys.stderr)
        sys.exit(1)
