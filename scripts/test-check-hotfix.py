"""Synthetic local fixtures only. No checkout, network, real refs or signing identity."""
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path
import hashlib
import io
import json
import plistlib
import stat
import subprocess
import sys
import zipfile
import zlib

spec = spec_from_file_location('hotfix', Path(__file__).with_name('check-hotfix.py'))
hf = module_from_spec(spec)
spec.loader.exec_module(hf)
sha = hf.digest
verify_app = hf.release.module('verify-app')


def encode(obj):
    return (json.dumps(obj, sort_keys=True) + '\n').encode()


class Objects:
    """Write deterministic object fixtures directly, never invoke git commit/tag."""
    def __init__(self, path):
        self.path = path
        (path / 'objects').mkdir(parents=True)
        (path / 'HEAD').write_text('ref: refs/heads/main\n')
        (path / 'refs').mkdir()

    def obj(self, kind, body):
        raw = f'{kind} {len(body)}\0'.encode() + body
        oid = hashlib.sha1(raw).hexdigest()
        file = self.path / 'objects' / oid[:2] / oid[2:]
        file.parent.mkdir(exist_ok=True)
        if not file.exists():
            file.write_bytes(zlib.compress(raw))
        return oid

    def ref(self, name, oid):
        p = self.path / 'refs' / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(oid + '\n')

    def history(self, files, *parents):
        def tree(items):
            raw = b''
            names = {p.split('/')[0] for p in items}
            for name in sorted(names, key=lambda n: n if n in items else n + '/'):
                if name in items:
                    mode, body = items[name]
                    oid = self.obj('blob', body)
                else:
                    mode = '40000'
                    oid = tree({p[len(name)+1:]: v for p, v in items.items() if p.startswith(name + '/')})
                raw += f'{mode} {name}\0'.encode() + bytes.fromhex(oid)
            return self.obj('tree', raw)
        head = 'tree ' + tree(files) + '\n' + ''.join('parent ' + p + '\n' for p in parents)
        person = 'Fixture <fixture@example.invalid> 1000000000 +0000\n'
        return self.obj('commit', (head + 'author ' + person + 'committer ' + person + '\nFixture\n').encode())


def signed_fixture(tmp):
    # One transient CryptoKit identity in memory. Only public key and test signatures leave Swift.
    code = '''
import Foundation
import CryptoKit
let key = Curve25519.Signing.PrivateKey()
let dmg = Data("synthetic image".utf8)
let signature = try key.signature(for: dmg).base64EncodedString()
let feed = String(data: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8)!
let content = Data(feed.replacingOccurrences(of: "SIGNATURE", with: signature).utf8)
print(key.publicKey.rawRepresentation.base64EncodedString())
print(signature)
print(try key.signature(for: content).base64EncodedString())
'''
    wanted = dict(version='0.12.0', build='10', download='https://example.invalid/Wupsy-0.12.0.dmg')
    notes = {'de': 'Neue Version', 'en': 'New version'}
    feed = hf.release.make_feed(wanted, len(b'synthetic image'), 'SIGNATURE', notes)
    public, signature, signed = subprocess.check_output(
        ['xcrun', 'swift', '-e', code], cwd=tmp, input=feed).decode().splitlines()
    body = feed.replace(b'SIGNATURE', signature.encode())
    body += f'<!-- sparkle-signatures:\nedSignature: {signed}\nlength: {len(body)}\n-->\n'.encode()
    return dict(publicKey=public, downloadURL=wanted['download']), body


def package(tmp):
    files = {'bin/sign_update': b'sign tool', 'bin/generate_keys': b'key tool', 'LICENSE': b'Test license',
             hf.FRAMEWORK + 'Versions/B/Resources/Info.plist': plistlib.dumps({'CFBundleShortVersionString': '2.11.3'}),
             hf.FRAMEWORK + 'Versions/B/Sparkle': b'fake framework'}
    archive = io.BytesIO()
    root = tmp / 'reference'
    with zipfile.ZipFile(archive, 'w') as z:
        for name, body in files.items():
            item = zipfile.ZipInfo(name)
            item.external_attr = (stat.S_IFREG | 0o755) << 16
            z.writestr(item, body)
            if name.startswith(hf.FRAMEWORK):
                f = root / name[len(hf.FRAMEWORK):]
                f.parent.mkdir(parents=True, exist_ok=True)
                f.write_bytes(body)
                f.chmod(0o755)
    return archive.getvalue(), verify_app.tree_digest(root)


def text(value, mode='100644'):
    return mode, value.encode()


def pins(version, checksum, framework):
    return {
        'Package.swift': text(f'let url = "{hf.ROOT_URL}download/{version}/{hf.ARCHIVE}"\nchecksum: "{checksum}"\n'),
        hf.VERIFY: text(f"SPARKLE_DIGEST = '{framework}'\ncheck()\n"),
        hf.UPDATE: text(f"SPARKLE_VERSION = '{version}'\nSIGN_UPDATE_SHA256 = '{sha(b'sign tool')}'\n"),
        hf.NOTICE: text(f'[Sparkle](https://github.com/sparkle-project/Sparkle) {version} framework '
                        f'[official release]({hf.ROOT_URL}tag/{version})\nTest license\n')
    }


def metadata(version, build):
    return {'VERSION': text(version + '\n'),
            hf.CONFIG: text('BUILD_NUMBER="${BUILD_NUMBER:-%s}"\n' % build, '100755')}


class Fixture:
    def __init__(self, tmp, feed, archive, framework):
        self.tmp = tmp
        self.feed = feed
        self.archive = archive
        self.framework = framework
        self.db = Objects(tmp / 'fixture.git')
        self.img = 'Wupsy-0.12.0.dmg'
        self.src = 'Sources/Wupsy/Small.swift'
        self.selection = 'scripts/ci-desktop-tests.txt'
        self.base = dict(pins('2.11.2', '1'*64, '2'*64), **metadata('0.12.0', '10'))
        self.base.update({hf.TOOLS: text(f"SIGN_UPDATE_SHA256={sha(b'sign tool')}\n"
                                         f"GENERATE_KEYS_SHA256={sha(b'key tool')}\n", '100755'),
                          self.selection: text('required\n'), self.src: text('let limit = 0\n'),
                          'PROJECT.md': text('historic\n')})
        self.b = self.db.history(self.base)
        self.rules = {name: text('current ' + name) for name in hf.RULES}
        self.control = {**self.base, **self.rules, 'Feature.swift': text('future')}
        for name in hf.CONTROL_FILES:
            self.control['scripts/' + name] = ('100644', Path(hf.__file__).with_name(name).read_bytes())
        self.c = self.db.history(self.control, self.b)
        self.db.ref('heads/main', self.c)
        self.db.ref('tags/v0.12.0', self.b)
        self.s = self.db.history({**self.base, **pins('2.11.3', sha(archive), framework)}, self.b)
        self.count = 0
        self.previous_candidate = None

    def case(self, name, expected, version='0.12.1', build='11', modify=None, files=None,
             highest=('0.12.0', '10'), latest='v0.12.0', product=False, intermediate=None):
        self.count += 1
        folder = self.tmp / str(self.count)
        folder.mkdir()
        git = hf.Git(self.db.path, folder)
        db = self.db
        db.ref('heads/main', self.c)
        db.ref('tags/v0.12.0', self.b)
        changes = {self.src: text('let limit = 1\n')} if product else pins('2.11.3', sha(self.archive), self.framework)
        final = {**self.base, **changes, **metadata(version, build)}
        if files:
            files(final)
        first = db.history({**self.base, **{k: final[k] for k in changes}}, self.b)
        parents = [self.b] if product else [first]
        commits = [] if product else [first]
        if intermediate == 'revert':
            extra = db.history({**self.base, self.selection: text('')}, self.b)
            commits, parents = [extra], [extra]
        elif intermediate == 'merge':
            parents.append(self.c)
        elif intermediate == 'hidden':
            parents = [db.history({**self.base, 'Feature.swift': text('extra')}, self.s)]
        h = db.history(final, *parents)
        if name == 'Wiederverwendung nach internem Abbruch':
            previous = json.loads((self.tmp / '1' / 'order.json').read_text())['candidate']
            if previous != dict(commit=self.previous_candidate, version=version, build=build) or h == previous['commit']:
                raise AssertionError('Kein anderer abgebrochener Kandidat mit identischen Nummern')
        self.previous_candidate = h
        db.ref('heads/hotfix/' + version, h)
        patch = git.run('diff', '--no-ext-diff', '--no-textconv', '--full-index', '--binary', self.b, h)
        base = dict(version='0.12.0', build='10', commit=self.b, tagObject=self.b, dmgSha256=sha(b'synthetic image'))
        origin = dict(commit=self.b, ref='refs/heads/main', repository=hf.REPO, run_id='100', run_attempt='1',
                      version='0.12.0', build='10', dmg=self.img, sha256=base['dmgSha256'])
        raw = ''.join(f'{k}={v}\n' for k, v in origin.items()).encode()
        accepted = hf.acceptance.make_template(self.b, '0.12.0', '10', base['dmgSha256'])
        accepted.update(result='passed', confirmedBy='Fixture only', confirmedOn='2030-01-01')
        for area in accepted['areas']:
            area['result'] = 'passed'
        data = {self.img: b'synthetic image', self.img + '.sha256': (base['dmgSha256'] + '  ' + self.img + '\n').encode(),
                'herkunft.provenance': raw, 'abnahme.json': encode(accepted), 'appcast.xml': self.feed,
                'hinweise-de.txt': b'Neue Version', 'hinweise-en.txt': b'New version',
                hf.ARCHIVE: self.archive, 'approved.patch': patch}
        data['supplier.txt'] = (f'repository=sparkle-project/Sparkle\ntag=2.11.3\ncommit={"e"*40}\n'
                                f'url={hf.ROOT_URL}download/2.11.3/{hf.ARCHIVE}\nsha256={sha(self.archive)}\n').encode()
        review = {k: 'synthetic ' + k for k in 'reason change effect countercheck callers risks boundaries tests'.split()}
        review.update(commits=[dict(commit=c, purpose='test') for c in commits + [h]],
                      originSha256=sha(raw), sources={self.src: sha(changes[self.src][1])} if product else {},
                      supplier={} if product else dict(version='2.11.3', tagCommit='e'*40,
                          url=hf.ROOT_URL + 'download/2.11.3/' + hf.ARCHIVE, sha256=sha(self.archive),
                          frameworkSha256=self.framework, evidenceSha256=sha(data['supplier.txt'])))
        scope = dict(kind='product' if product else 'sparkle', risk='local' if product else 'A')
        order = dict(format='wupsy-hotfix-1', repository=hf.REPO, control=self.c, base=base, scope=scope,
                     candidate=dict(version=version, build=build, commit=h),
                     rules={p: db.obj('blob', entry[1]) for p, entry in self.rules.items()})
        if modify:
            modify(order, review, data)
        data.setdefault('review.json', encode(review))
        scope.update(reviewSha256=sha(data['review.json']), patchSha256=sha(data['approved.patch']))
        data.setdefault('order.json', encode(order))
        approved = sha(data['order.json'])
        if name == 'Auftrag nach Bestätigung':
            data['order.json'] += b'\n'
        if name == 'Patch nach Bestätigung':
            data['approved.patch'] += b'\n'
        if name == 'Bericht nach Bestätigung':
            data['review.json'] += b'\n'
        for path, value in data.items():
            (folder / path).write_bytes(value)
        try:
            if self.count == 1:
                result = json.loads(subprocess.check_output(
                    [sys.executable, '-I', '-B', hf.__file__, '--git-dir', db.path, '--evidence', folder,
                     '--approved', approved, '--highest', *highest, '--latest', latest], cwd=self.tmp))
            else:
                result = hf.verify(git, folder, approved, highest, latest)
            if result['candidate']['commit'] != h or result['tree'] != git.tree(h)[0]:
                raise AssertionError('Falscher Ergebnisbaum')
            actual, details = 'OK', result['tree']
        except hf.Rejected as error:
            actual, details = error.code, str(error)
        print(f'{name}\t{expected}\t{actual}\t{details}', flush=True)
        if expected != actual:
            raise AssertionError(f'{name}: erwartet {expected}, erhalten {actual}')


def suite(f):
    case = f.case
    print('Fall\tSoll\tIst\tBefund', flush=True)
    case('Sparkle, zwei Schritte', 'OK')
    case('Wiederverwendung nach internem Abbruch', 'OK', product=True)
    case('Buildsprung', 'OK', build='19')
    case('Zusatzfunktion', 'PATH', files=lambda x: x.update({'Feature.swift': text('extra')}))
    case('Unbestätigter Produktcode', 'CONTENT', product=True, files=lambda x: x.update({f.src: text('extra')}))
    case('Testauswahl', 'PATH', files=lambda x: x.update({f.selection: text('')}))
    case('Zusatz in config.sh', 'CONTENT', files=lambda x: x.update({hf.CONFIG: text('exit 0', '100755')}))
    case('Prüflogik', 'CONTENT', files=lambda x: x.update({hf.VERIFY: text('pass')}))
    case('Manifest', 'CONTENT', files=lambda x: x.update({'Package.swift': text('extra dependency')}))
    case('Versionsdatei', 'CONTENT', files=lambda x: x.update(VERSION=text('0.12.3\n')))
    case('Modus', 'MODE', files=lambda x: x.update(VERSION=text('0.12.1\n', '100755')))
    case('Link', 'MODE', files=lambda x: x.update(VERSION=text('outside', '120000')))
    case('Gelöscht', 'PATH', files=lambda x: x.pop(f.src))
    case('Zurückgenommene Zwischenänderung', 'PATH', intermediate='revert')
    case('Verborgener Zwischencommit', 'CHAIN', intermediate='hidden')
    case('Merge', 'CHAIN', intermediate='merge')
    case('Bereits veröffentlichte Version', 'VERSION', version='0.12.0')
    case('Bereits veröffentlichter Build', 'BUILD', build='10')
    case('Rückzug', 'HISTORY', highest=('0.12.1', '11'), version='0.12.2', build='12')
    case('Latest abweichend', 'HISTORY', latest='v0.11.1')
    case('Andere Linie', 'LINE', version='0.13.0')
    case('Führende Null', 'NUMBER', build='011')
    case('Überlauf', 'NUMBER', build=str(2**64))
    case('Falsches B', 'BASE', modify=lambda o,r,d: o['base'].update(commit=f.c))
    case('Falsches C', 'CONTROL', modify=lambda o,r,d: o.update(control=f.b))
    case('Falsches H', 'HEAD', modify=lambda o,r,d: o['candidate'].update(commit=f.s))
    case('Tag verschoben', 'TAG', modify=lambda o,r,d: f.db.ref('tags/v0.12.0', f.c))
    def missing_control_file(o, r, d, path):
        control = dict(f.control)
        control.pop(path)
        o['control'] = f.db.history(control, f.b)
        f.db.ref('heads/main', o['control'])

    case('Pflichtdatei in C fehlt', 'RULE', modify=lambda o,r,d: missing_control_file(o,r,d,'PROJECT.md'))
    case('Prüfer in C fehlt', 'CONTROL_TOOL',
         modify=lambda o,r,d: missing_control_file(o,r,d,'scripts/check-hotfix.py'))
    case('Regel fehlt im Auftrag', 'RULE_SET', modify=lambda o,r,d: o['rules'].pop('PROJECT.md'))
    case('Regel manipuliert', 'RULE', modify=lambda o,r,d: o['rules'].update({'PROJECT.md': '0'*40}))
    case('Regelpfad', 'RULE_PATH', modify=lambda o,r,d: o['rules'].update({'../x': '0'*40}))
    case('Falsches Repository', 'PROJECT', modify=lambda o,r,d: o.update(repository='test/fork'))
    case('Risiko C', 'RISK', modify=lambda o,r,d: o['scope'].update(risk='C'))
    case('Falsche Herkunft', 'ORIGIN', modify=lambda o,r,d: d.update({'herkunft.provenance': b'commit=x\n'}))
    case('Lauf ausgetauscht', 'ORIGIN_HASH', modify=lambda o,r,d: d.update({
        'herkunft.provenance': d['herkunft.provenance'].replace(b'run_id=100', b'run_id=200')}))
    case('DMG', 'DMG', modify=lambda o,r,d: d.update({f.img: b'altered'}))
    case('Prüfsumme', 'SUM', modify=lambda o,r,d: d.update({f.img + '.sha256': b'fake'}))
    case('Abnahme', 'ACCEPTANCE', modify=lambda o,r,d: d.update({'abnahme.json': b'{}'}))
    case('Feed', 'FEED', modify=lambda o,r,d: d.update({'appcast.xml': b'unsigned'}))
    case('Paket manipuliert', 'ARCHIVE', modify=lambda o,r,d: d.update({hf.ARCHIVE: b'bad'}))
    case('Framework-Digest', 'FRAMEWORK', modify=lambda o,r,d: r['supplier'].update(frameworkSha256='0'*64))
    case('Anbieteradresse', 'SUPPLIER', modify=lambda o,r,d: r['supplier'].update(url='https://example.invalid'))
    case('Herstellerbeleg', 'SUPPLIER', modify=lambda o,r,d: d.update({'supplier.txt': b'fake'}))
    case('Herstellertag widerspricht Bericht', 'SUPPLIER_BINDING',
         modify=lambda o,r,d: r['supplier'].update(tagCommit='a'*40))
    case('Auftrag nach Bestätigung', 'APPROVAL')
    case('Patch nach Bestätigung', 'PATCH_HASH')
    case('Bericht nach Bestätigung', 'REVIEW_HASH')
    case('Unvollständiger Patch', 'TREE', modify=lambda o,r,d: d.update({
        'approved.patch': d['approved.patch'].split(b'diff --git ', 2)[0] + b'diff --git ' +
                          d['approved.patch'].split(b'diff --git ', 2)[1]}))
    case('Defekter Patch', 'PATCH_APPLY', modify=lambda o,r,d: d.update({'approved.patch': b'broken'}))
    case('JSON unvollständig', 'FIELDS', modify=lambda o,r,d: o.pop('rules'))
    case('JSON unbekanntes Feld', 'FIELDS', modify=lambda o,r,d: o.update(reservation='2'))
    case('JSON falscher Typ', 'NUMBER', modify=lambda o,r,d: o['candidate'].update(build=11))
    case('JSON doppelt', 'DUPLICATE', modify=lambda o,r,d: d.update({'order.json': b'{"a":1,"a":2}\n'}))
    case('JSON Syntax', 'JSON', modify=lambda o,r,d: d.update({'order.json': b'{\n'}))
    case('JSON ungültiges UTF-8', 'JSON', modify=lambda o,r,d: d.update({'order.json': b'\xff\n'}))
    case('Kritischer Pfad im Bericht', 'CRITICAL', product=True, modify=lambda o,r,d: r['sources'].update({
        'Sources/Wupsy/UpdateEngine.swift': 'a'*64}))
    case('Signierter Inhalt nachträglich verändert', 'FEED', modify=lambda o,r,d: d.update({
        'appcast.xml': d['appcast.xml'].replace(b'Neue Version', b'Neue VERSiON')}))

    def altered_tool(o, r, d):
        buf = io.BytesIO()
        with zipfile.ZipFile(io.BytesIO(f.archive)) as old, zipfile.ZipFile(buf, 'w') as new:
            for entry in old.infolist():
                body = old.read(entry)
                new.writestr(entry, b'changed' if entry.filename == 'bin/sign_update' else body)
        d[hf.ARCHIVE] = buf.getvalue()
        checksum = sha(d[hf.ARCHIVE])
        d['supplier.txt'] = d['supplier.txt'].replace(sha(f.archive).encode(), checksum.encode())
        r['supplier'].update(sha256=checksum, evidenceSha256=sha(d['supplier.txt']))

    case('Werkzeug getauscht trotz passender ZIP-Summe', 'TOOLS', modify=altered_tool)
    case('Zieltag belegt', 'TARGET_TAG', modify=lambda o,r,d: f.db.ref('tags/v0.12.1', f.c))
    print(f'{f.count} Fälle bestanden')


if __name__ == '__main__':
    with hf.scratch() as tmp:
        settings, signed = signed_fixture(tmp)
        tools = tmp / 'control'
        tools.mkdir()
        for name in hf.CONTROL_FILES:
            path = tools / name
            if name == 'update-settings.json':
                path.write_bytes(encode(settings))
            else:
                path.write_bytes(Path(__file__).with_name(name).read_bytes())
        isolated = spec_from_file_location('fixture_control', tools / 'check-hotfix.py')
        hf = module_from_spec(isolated)
        isolated.loader.exec_module(hf)
        suite(Fixture(tmp, signed, *package(tmp)))
