"""Offline pre-build check. Run from a trusted control copy with python3 -I -B.
See docs/releases/HOTFIX-CHECK.md for the independent inputs and trust boundary.
"""
import argparse
from contextlib import contextmanager
import hashlib
from importlib.util import module_from_spec, spec_from_file_location
import io
import json
import os
from pathlib import Path
import plistlib
import posixpath
import re
import stat
import subprocess
import sys
import unicodedata
import uuid
import zipfile


def local(name):
    spec = spec_from_file_location(name, Path(__file__).resolve().with_name(name + '.py'))
    module = module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


release = local('update-release')
acceptance = release.module('release-acceptance')
checks = local('check_data')
REPO = 'Minischatten/Wupsy'
CONTROL_FILES = ('check-hotfix.py', 'check_data.py', 'release-acceptance.py',
                 'update-release.py', 'update-crypto.swift', 'update-settings.json')
RULES = ('PROJECT.md', 'CONTRIBUTING.md', 'docs/DEVELOPMENT-ARTIFACTS.md',
         'docs/releases/DISTRIBUTION.md', 'docs/UPDATE-CHECKLISTE.md', 'SECURITY.md',
         'docs/ARCHITECTURE.md', 'docs/METAL-PRESENTATION.md')
ROOT_URL = 'https://github.com/sparkle-project/Sparkle/releases/'
ARCHIVE = 'Sparkle-for-Swift-Package-Manager.zip'
FRAMEWORK = 'Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/'
CONFIG = 'scripts/config.sh'
VERIFY = 'scripts/verify-app.py'
UPDATE = 'scripts/update-release.py'
NOTICE = 'THIRD-PARTY-NOTICES.md'
TOOLS = 'scripts/update-key.sh'


class Rejected(Exception):
    def __init__(self, code, message):
        self.code = code
        super().__init__(f'{code}: {message}')


def need(condition, code, message):
    if not condition:
        raise Rejected(code, message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def read(path, limit=8 << 20):
    need(path.is_file() and not path.is_symlink() and path.stat().st_size <= limit,
         'FILE', f'Fehlende, verlinkte oder zu große Datei {path.name!r}')
    return path.read_bytes()


def parse(data):
    def unique(pairs):
        result = dict(pairs)
        need(len(result) == len(pairs), 'DUPLICATE', 'Doppelter JSON-Schlüssel')
        return result

    try:
        need(data.endswith(b'\n') and b'\r' not in data, 'JSON', 'LF als Zeilenende erforderlich')
        return json.loads(data.decode('utf-8'), object_pairs_hook=unique)
    except (ValueError, RecursionError) as error:
        raise Rejected('JSON', 'Ungültiges UTF-8-JSON') from error


def fields(obj, names, context):
    need(isinstance(obj, dict) and set(obj) == set(names.split()), 'FIELDS',
         f'{context} erwartet genau {names}')


def string(value):
    return (isinstance(value, str) and value.strip() and
            all(c.isprintable() for c in value))


def hexid(value, size=40):
    need(isinstance(value, str) and re.fullmatch('[a-f0-9]{%d}' % size, value),
         'ID', f'Erwartet {size} kleine Hexzeichen')


def numbers(version, build):
    try:
        parts, n = release.number(version), release.build_number(build)
    except (release.Rejected, ValueError) as error:
        raise Rejected('NUMBER', 'Ungültige Version oder Buildnummer') from error
    need(max(*parts, n) < 2**64, 'NUMBER', 'Zahl außerhalb von UInt64')
    return parts, n


def order_data(raw, approved):
    hexid(approved, 64)
    need(digest(raw) == approved, 'APPROVAL', 'Auftrag weicht von unabhängiger Bestätigung ab')
    o = parse(raw)
    fields(o, 'format repository base control candidate rules scope', 'Auftrag')
    need(o['format'] == 'wupsy-hotfix-1' and o['repository'] == REPO,
         'PROJECT', 'Unzulässiges Format oder Repository')
    b, h, scope = o['base'], o['candidate'], o['scope']
    fields(b, 'version build commit tagObject dmgSha256', 'Basis')
    fields(h, 'version build commit', 'Kandidat')
    fields(scope, 'kind risk patchSha256 reviewSha256', 'Umfang')
    for key in (o['control'], b['commit'], b['tagObject'], h['commit']):
        hexid(key)
    for key in (b['dmgSha256'], scope['patchSha256'], scope['reviewSha256']):
        hexid(key, 64)
    need(h['commit'] not in (b['commit'], o['control']), 'ROLES', 'H muss von B und C abweichen')
    v, _ = numbers(b['version'], b['build'])
    w, _ = numbers(h['version'], h['build'])
    need(w[:2] == v[:2], 'LINE', 'Andere Versionslinie als die Basis')
    rules = o['rules']
    need(isinstance(rules, dict) and set(RULES) <= rules.keys(), 'RULE_SET', 'Pflichtregeln fehlen')
    for path, oid in rules.items():
        need(re.fullmatch(r'[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)*', path)
             and not {'.', '..'} & set(path.split('/')), 'RULE_PATH', 'Ungültiger Regelpfad')
        hexid(oid)
    risks = {'sparkle': ('A', 'B'), 'product': ('local',), 'dependency': ('pure', 'integration')}
    need(string(scope['kind']) and scope['risk'] in risks.get(scope['kind'], ()),
         'RISK', 'Unzulässige Kombination aus Art und Risiko')
    need(scope['kind'] != 'dependency', 'DEPENDENCY', 'Für weitere Anbieter fehlt eine geprüfte Herkunftsregel')
    return o


@contextmanager
def scratch():
    # One recorded UUID directory only. Never remove a caller-provided path.
    parent = os.path.realpath(os.confstr(65537))  # Darwin user temporary directory
    path = Path(parent) / ('wupsy-check-' + str(uuid.uuid4()).upper())
    allowed = [str(path)]
    checks.check_path(str(path))
    print('Prüfordner', path, file=sys.stderr, flush=True)
    path.mkdir(mode=0o700)
    original = path.stat()
    cache = 'CLANG_MODULE_CACHE_PATH'
    previous = os.environ.get(cache)
    os.environ[cache] = str(path / 'modules')
    try:
        yield path
    finally:
        if previous is None:
            os.environ.pop(cache)
        else:
            os.environ[cache] = previous
        current = checks.own_folder(str(path), checks.RUN_FOLDER, [parent])
        need(current and os.path.samestat(original, current), 'CLEANUP', 'Prüfordner wurde ersetzt')
        checks.delete(allowed, allowed)
        need(not os.path.lexists(path), 'CLEANUP', 'Prüfordner blieb zurück')


class Git:
    """Only trusted local refs are read from the supplied Git directory.
    No worktree, inherited config, filters, hooks, replacements or network.
    """
    def __init__(self, source, tmp):
        self.source = source.resolve(strict=True)
        self.tmp = tmp
        self.db = tmp / 'isolated.git'
        self.env = dict(PATH='/usr/bin:/bin', HOME=str(tmp), TMPDIR=str(tmp), LC_ALL='C',
                        GIT_CONFIG_NOSYSTEM='1', GIT_CONFIG_GLOBAL='/dev/null',
                        GIT_NO_REPLACE_OBJECTS='1', GIT_NO_LAZY_FETCH='1', GIT_ALLOW_PROTOCOL='')
        need((self.source / 'objects').is_dir() and ':' not in str(self.source)
             and not (self.source / 'shallow').exists(), 'REPO', 'Vollständiges lokales Git-Verzeichnis erforderlich')
        self.run('init', '--quiet', '--bare', '--template=', str(self.db), init=True)
        self.env['GIT_ALTERNATE_OBJECT_DIRECTORIES'] = str(self.source / 'objects')

    def run(self, *args, data=None, refs=False, init=False, code='GIT'):
        cmd = ['git', '-c', 'core.hooksPath=/dev/null', '-c', 'core.fsmonitor=false']
        if not init:
            cmd += ['--git-dir=' + str(self.source if refs else self.db)]
        result = subprocess.run(cmd + list(args), cwd=self.tmp, env=self.env, input=data,
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
        need(result.returncode == 0, code, f'Git {args[0]} fehlgeschlagen: {result.stderr[:240]!r}')
        return result.stdout

    def ref(self, name, code):
        return self.run('show-ref', '--verify', '--hash', name, refs=True, code=code).decode().strip()

    def refs(self, o):
        b, h = o['base'], o['candidate']
        need(self.ref('refs/heads/main', 'CONTROL') == o['control'], 'CONTROL', 'C ist nicht der main-Kopf')
        need(self.ref('refs/heads/hotfix/' + h['version'], 'HEAD') == h['commit'],
             'HEAD', 'Hotfix-Kopf stimmt nicht mit H überein')
        tag = self.ref('refs/tags/v' + b['version'], 'TAG')
        need(tag == b['tagObject'], 'TAG', 'Direktes Tagziel verändert')
        peeled = self.run('rev-parse', '--verify', tag + '^{commit}', code='BASE').decode().strip()
        need(peeled == b['commit'], 'BASE', 'Tag löst nicht zu B auf')
        target = 'refs/tags/v' + h['version']
        need(not self.run('for-each-ref', '--format=%(refname)', target, refs=True),
             'TARGET_TAG', 'Zieltag bereits vorhanden')

    def tree(self, commit):
        need(self.run('cat-file', '-t', commit, code='COMMIT') == b'commit\n', 'COMMIT', 'Kein Commitobjekt')
        raw = self.run('cat-file', 'commit', commit, code='COMMIT')
        headers = raw.split(b'\n\n', 1)[0].split(b'\n')
        need(re.fullmatch(rb'tree [0-9a-f]{40}', headers[0]), 'COMMIT', 'Ungültiger Commitkopf')
        tree = headers[0].removeprefix(b'tree ').decode()
        hexid(tree)
        parents = [line[7:].decode() for line in headers if line.startswith(b'parent ')]
        entries = {}
        for record in self.run('ls-tree', '-rtz', tree).split(b'\0')[:-1]:
            info, path = record.split(b'\t', 1)
            mode, kind, oid = info.decode().split()
            name = path.decode()
            if kind == 'tree':
                need(oid != '4b825dc642cb6eb9a060e54bf8d69288fbee4904', 'PATH', 'Leeres Unterverzeichnis')
                continue
            need(name not in entries, 'PATH', 'Doppelter Baumeintrag')
            entries[name] = (mode, kind, oid)
        return tree, parents, entries

    def blob(self, entry):
        return self.run('cat-file', 'blob', entry[2])

    def reconstruct(self, base, patch, tree):
        self.run('read-tree', base)
        self.run('apply', '--cached', '--whitespace=nowarn', '-', data=patch, code='PATCH_APPLY')
        actual = self.run('write-tree').decode().strip()
        need(actual == tree, 'TREE', 'Aus B und bestätigtem Patch rekonstruierter Baum weicht von H ab')


def history(o, highest, latest):
    b, h = o['base'], o['candidate']
    old = numbers(b['version'], b['build'])
    high = numbers(*highest)
    target = numbers(h['version'], h['build'])
    need(target[0] > high[0], 'VERSION', 'Version nicht über dem veröffentlichten Höchstwert')
    need(target[1] > high[1], 'BUILD', 'Build nicht über dem veröffentlichten Höchstwert')
    need(old == high and latest == 'v' + b['version'], 'HISTORY', 'Basis, Latest und Höchstwerte widersprechen sich')


def published(folder, b):
    origin = folder / 'herkunft.provenance'
    need(origin.is_file() and not origin.is_symlink(), 'ORIGIN', 'Herkunft fehlt')
    try:
        values = release.fields(origin)
    except release.Rejected as error:
        raise Rejected('ORIGIN', str(error)) from error
    expected = dict(commit=b['commit'], repository=REPO, version=b['version'], build=b['build'],
                    dmg='Wupsy-' + b['version'] + '.dmg', sha256=b['dmgSha256'])
    need(set(values) == set(expected) | {'ref', 'run_id', 'run_attempt'}
         and all(values[k] == v for k, v in expected.items()) and values['ref'].startswith('refs/')
         and all(re.fullmatch('[1-9][0-9]*', values[k]) for k in ('run_id', 'run_attempt')),
         'ORIGIN', 'Archivierte Herkunft passt nicht zur Basis')
    image = folder / expected['dmg']
    need(image.is_file() and not image.is_symlink() and release.sha256(image) == b['dmgSha256'],
         'DMG', 'Ausgangs-DMG fehlt oder Prüfsumme falsch')
    need(read(folder / (image.name + '.sha256')) == (values['sha256'] + '  ' + image.name + '\n').encode(),
         'SUM', 'Prüfsummendatei der Basis weicht ab')
    read(folder / 'abnahme.json')
    status, problems = acceptance.check_file(folder / 'abnahme.json', b['commit'], b['version'],
                                             b['build'], b['dmgSha256'])
    need(status == 'accepted', 'ACCEPTANCE', f'Abnahme der Basis fehlt oder ist ungültig: {problems!r}')


def feed_settings():
    return json.loads(read(Path(__file__).resolve().with_name('update-settings.json')))


def verify_feed(folder, b):
    settings = feed_settings()
    wanted = dict(b, key=settings['publicKey'], download=settings['downloadURL'].format(version=b['version']))
    feed = folder / 'appcast.xml'
    read(feed)
    try:
        notes = {lang: release.read_notes(folder / f'hinweise-{lang}.txt') for lang in ('de', 'en')}
        release.check_feed(feed, wanted, folder / f'Wupsy-{b["version"]}.dmg', notes)
    except release.Rejected as error:
        raise Rejected('FEED', str(error)) from error


def review_data(raw, o, folder):
    scope = o['scope']
    need(digest(raw) == scope['reviewSha256'], 'REVIEW_HASH', 'Prüfbericht verändert')
    r = parse(raw)
    prose = 'reason change effect countercheck callers risks boundaries tests'
    fields(r, prose + ' commits sources supplier originSha256', 'Prüfbericht')
    need(all(string(r[k]) for k in prose.split()), 'REVIEW', 'Unvollständige fachliche Prüfung')
    need(digest(read(folder / 'herkunft.provenance')) == r['originSha256'],
         'ORIGIN_HASH', 'Laufherkunft wurde nach der Prüfung geändert')
    need(isinstance(r['commits'], list) and r['commits'], 'CHAIN', 'Commitliste fehlt')
    for item in r['commits']:
        fields(item, 'commit purpose', 'Commit')
        hexid(item['commit'])
        need(string(item['purpose']), 'REVIEW', 'Zweck des Commits fehlt')
    need(isinstance(r['sources'], dict), 'SOURCES', 'Ungültige Quellfreigabe')
    for path, sha in r['sources'].items():
        need(re.fullmatch(r'Sources/Wupsy/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+\.swift', path),
             'SOURCES', f'Kein zulässiger Swift-Pfad {path!r}')
        need(not Path(path).stem.startswith(('Sparkle', 'Update', 'LibraryRestore', 'LibraryBackup')),
             'CRITICAL', f'Kritischer Bereich erfordert vollständiges Verfahren: {path}')
        hexid(sha, 64)
    if scope['kind'] == 'product':
        need(r['sources'] and r['supplier'] == {}, 'SOURCES', 'Lokale Korrektur ohne eindeutige Quellfreigabe')
    else:
        need(not r['sources'] or scope['risk'] == 'B', 'SOURCES', 'Integration ist kein reiner Sparkle-Patch')
    return r


def one(text, pattern):
    hits = re.findall(pattern, text, re.M)
    need(len(hits) == 1, 'PIN', f'Erwartet genau eine Bindung für {pattern!r}')
    return hits[0]


def replace(text, old, new):
    need(text.count(old) == 1, 'PIN', f'Nicht eindeutiger Ausgangswert {old!r}')
    return text.replace(old, new)


def archive_content(data, supplier, files):
    # Reproduce verify-app.py's tree_digest input directly from ZIP entries.
    # No extraction, symlink traversal, mounting or execution.
    pinned = {}
    for tool in ('sign_update', 'generate_keys'):
        key = tool.upper() + '_SHA256'
        pinned['bin/' + tool] = one(files[TOOLS], '^' + key + '=([a-f0-9]{64})$')
    need(pinned['bin/sign_update'] == one(files[UPDATE], "^SIGN_UPDATE_SHA256 = '([a-f0-9]{64})'$"),
         'TOOLS', 'Widersprüchliche Werkzeugbindung')
    lines, dirs, names, seen = [], set(), set(), set()
    licence = None
    version = None
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        need(sum(i.file_size for i in archive.infolist()) <= 256 << 20, 'ZIP', 'Archiv zu groß')
        for info in archive.infolist():
            name = info.filename.removesuffix('/')
            folded = unicodedata.normalize('NFC', name).casefold()
            need(string(name) and '\\' not in name and not {'', '.', '..'} & set(name.split('/'))
                 and folded not in names and '\x00' not in info.orig_filename, 'ZIP', 'Mehrdeutiger Archivpfad')
            names.add(folded)
            mode = info.external_attr >> 16
            if info.is_dir():
                need(not stat.S_ISLNK(mode), 'ZIP', 'Verlinktes Archivverzeichnis')
                if name.startswith(FRAMEWORK):
                    dirs.add(name[len(FRAMEWORK):])
                continue
            body = archive.read(info)
            if name in pinned:
                need(stat.S_ISREG(mode) and mode & 0o100 and digest(body) == pinned[name],
                     'TOOLS', f'Geändertes Signierwerkzeug {name}')
                seen.add(name)
            if name == 'LICENSE':
                licence = body.decode()
            if not name.startswith(FRAMEWORK):
                continue
            path = name[len(FRAMEWORK):]
            dirs.update(p.as_posix() for p in Path(path).parents if p.as_posix() != '.')
            if stat.S_ISLNK(mode):
                target = body.decode()
                resolved = posixpath.normpath(posixpath.join(posixpath.dirname(path), target))
                need(string(target) and not resolved.startswith(('/', '../')) and resolved != '..',
                     'ZIP', 'Link verlässt das Framework')
                lines.append(f'link {path} {target}')
            else:
                need(stat.S_ISREG(mode), 'ZIP', 'Unbekannter Framework-Dateityp')
                lines.append(f'file {path} {bool(mode & 0o100)} {digest(body)}')
                if path == 'Versions/B/Resources/Info.plist':
                    version = plistlib.loads(body).get('CFBundleShortVersionString')
    need(seen == set(pinned), 'TOOLS', 'Signierwerkzeuge fehlen')
    need(version == supplier['version'], 'FRAMEWORK_VERSION', 'Sparkle-Version im Paket weicht ab')
    lines.extend('folder ' + name for name in dirs)
    tree = digest('\n'.join(sorted(lines)).encode())
    need(tree == supplier['frameworkSha256'], 'FRAMEWORK', 'Framework-Baumdigest weicht ab')
    normalize = lambda s: '\n'.join(line.rstrip() for line in s.splitlines()).strip()
    need(licence and normalize(licence) and normalize(licence) in normalize(files[NOTICE]),
         'LICENSE', 'Sparkle-Lizenz fehlt oder wurde geändert')


def sparkle(folder, supplier, files):
    fields(supplier, 'version url sha256 frameworkSha256 tagCommit evidenceSha256', 'Sparkle-Herkunft')
    for key in ('sha256', 'frameworkSha256', 'evidenceSha256'):
        hexid(supplier[key], 64)
    hexid(supplier['tagCommit'])
    old = one(files[UPDATE], "^SPARKLE_VERSION = '([0-9.]+)'$")
    new = supplier['version']
    need(numbers(new, '1')[0] > numbers(old, '1')[0], 'SPARKLE_VERSION', 'Kein neueres Sparkle')
    url = ROOT_URL + 'download/' + new + '/' + ARCHIVE
    need(supplier['url'] == url, 'SUPPLIER', 'Keine offizielle Sparkle-Paketadresse')
    evidence = read(folder / 'supplier.txt')
    need(evidence.strip() and digest(evidence) == supplier['evidenceSha256'],
         'SUPPLIER', 'Unabhängiger Herstellerbeleg fehlt oder ist verändert')
    try:
        supplier_origin = release.fields(folder / 'supplier.txt')
    except release.Rejected as error:
        raise Rejected('SUPPLIER', str(error)) from error
    need(supplier_origin == dict(repository='sparkle-project/Sparkle', tag=new,
                                  commit=supplier['tagCommit'], url=url, sha256=supplier['sha256']),
         'SUPPLIER_BINDING', 'Herstellerbeleg widerspricht Tag, Quellcommit, URL oder ZIP-Prüfsumme')
    data = read(folder / ARCHIVE, 128 << 20)
    need(digest(data) == supplier['sha256'], 'ARCHIVE', 'Sparkle-ZIP stimmt nicht mit Freigabe überein')
    try:
        archive_content(data, supplier, files)
    except (zipfile.BadZipFile, plistlib.InvalidFileException, UnicodeError) as error:
        raise Rejected('ZIP', 'Ungültiges Sparkle-Archiv oder ungültige Paketmetadaten') from error
    manifest = replace(files['Package.swift'], ROOT_URL + 'download/' + old + '/' + ARCHIVE, url)
    checksum = one(manifest, r'checksum: "([a-f0-9]{64})"')
    files['Package.swift'] = replace(manifest, checksum, supplier['sha256'])
    pin = one(files[VERIFY], "^SPARKLE_DIGEST = '([a-f0-9]{64})'$")
    files[VERIFY] = replace(files[VERIFY], pin, supplier['frameworkSha256'])
    files[UPDATE] = replace(files[UPDATE], "SPARKLE_VERSION = '" + old + "'", "SPARKLE_VERSION = '" + new + "'")
    notice = replace(files[NOTICE], '](' + ROOT_URL + 'tag/' + old + ')', '](' + ROOT_URL + 'tag/' + new + ')')
    link = '](https://github.com/sparkle-project/Sparkle) '
    files[NOTICE] = replace(notice, link + old + ' framework', link + new + ' framework')


def expected_files(git, base, o, review, folder):
    b, h = o['base'], o['candidate']
    paths = ['VERSION', CONFIG]
    if o['scope']['kind'] == 'sparkle':
        paths += ['Package.swift', VERIFY, UPDATE, NOTICE, TOOLS]
    files = {}
    for path in paths:
        need(path in base and base[path][0] in ('100644', '100755'), 'BASE_FILE', f'Basisdatei fehlt: {path}')
        files[path] = git.blob(base[path]).decode()
    need(files['VERSION'] == b['version'] + '\n', 'BASE_VERSION', 'VERSION in B weicht ab')
    files['VERSION'] = h['version'] + '\n'
    line = 'BUILD_NUMBER="${BUILD_NUMBER:-%s}"'
    files[CONFIG] = replace(files[CONFIG], line % b['build'], line % h['build'])
    if o['scope']['kind'] == 'sparkle':
        sparkle(folder, review['supplier'], files)
    expected = {p: digest(data.encode()) for p, data in files.items() if p != TOOLS}
    expected.update(review['sources'])
    return expected


def chain(git, o, review, folder, patch):
    b, h = o['base']['commit'], o['candidate']['commit']
    _, _, base = git.tree(b)
    expected = expected_files(git, base, o, review, folder)
    final, _, candidate = git.tree(h)
    parent = b
    touched = set()
    for item in review['commits']:
        commit = item['commit']
        _, parents, entries = git.tree(commit)
        need(parents == [parent], 'CHAIN', f'Falscher Vorgänger oder Merge bei {commit}')
        changed = {p for p in base.keys() | entries.keys() if base.get(p) != entries.get(p)}
        need(changed > touched, 'INTERMEDIATE', f'Leerer oder rückgängig machender Zwischenstand {commit}')
        for path in sorted(changed - touched):
            need(path in expected and path in base and path in entries,
                 'PATH', f'Nicht genehmigte Datei, Löschung oder Neuanlage {path!r}')
            mode, kind, _ = entries[path]
            need(mode in ('100644', '100755') and kind == 'blob' and mode == base[path][0],
                 'MODE', f'Dateityp oder Modus geändert: {path!r}')
            blob = git.blob(entries[path])
            need(digest(blob) == expected[path], 'CONTENT', f'Inhalt nicht freigegeben: {path!r}')
            if path in review['sources']:
                need(b'\0' not in blob and blob.decode().strip(), 'CONTENT', 'Ungültiger Swift-Text')
        need(all(entries[p] == candidate.get(p) for p in changed),
             'INTERMEDIATE', f'Zwischenstand weicht vom bestätigten Endinhalt ab: {commit}')
        touched = changed
        parent = commit
    need(parent == h, 'CHAIN', 'Commitliste endet nicht bei H')
    need(touched == expected.keys(), 'MISSING', 'Genehmigte Änderungen fehlen im Endstand')
    git.reconstruct(b, patch, final)
    return final


def verify(git, folder, approved, highest, latest):
    o = order_data(read(folder / 'order.json'), approved)
    history(o, highest, latest)
    git.refs(o)
    _, _, control = git.tree(o['control'])
    for path, oid in o['rules'].items():
        need(control.get(path) == ('100644', 'blob', oid), 'RULE', f'Regel fehlt oder weicht ab: {path}')
        need(git.blob(control[path]).strip(), 'RULE', f'Leere Regel: {path}')
    for name in CONTROL_FILES:
        entry = control.get('scripts/' + name)
        trusted = read(Path(__file__).resolve().with_name(name))
        need(entry and entry[:2] == ('100644', 'blob') and git.blob(entry) == trusted,
             'CONTROL_TOOL', f'Lokales Prüfwerkzeug stimmt nicht mit C überein: {name}')
    published(folder, o['base'])
    review = review_data(read(folder / 'review.json'), o, folder)
    patch = read(folder / 'approved.patch')
    need(digest(patch) == o['scope']['patchSha256'], 'PATCH_HASH', 'Bestätigter Patch verändert')
    tree = chain(git, o, review, folder, patch)
    verify_feed(folder, o['base'])
    git.refs(o)
    return dict(orderSha256=approved, control=o['control'], base=o['base']['commit'],
                highestVersion=highest[0], highestBuild=highest[1], latest=latest,
                candidate=o['candidate'], tree=tree, result='local-scope-only')


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument('--git-dir', type=Path, required=True)
    parser.add_argument('--evidence', type=Path, required=True)
    parser.add_argument('--approved', required=True)
    parser.add_argument('--highest', nargs=2, metavar=('VERSION', 'BUILD'), required=True)
    parser.add_argument('--latest', required=True)
    args = parser.parse_args()
    try:
        with scratch() as tmp:
            result = verify(Git(args.git_dir, tmp), args.evidence, args.approved, args.highest, args.latest)
        print(json.dumps(result, sort_keys=True))
        return 0
    except Exception as error:
        print(f'ABBRUCH: {error}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
