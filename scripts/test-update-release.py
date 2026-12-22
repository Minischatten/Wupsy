"""Counter-checks of update-release.py: every deviation must stop before anything is signed.

    <layout python> scripts/test-update-release.py <Wupsy-<version>.dmg from build-dmg.sh>

Works on a temporary clone with a throwaway key and on copies of the image. It never uses
the keychain or the network. Uncommitted changes of the checkout are part of the clone. Takes about ten minutes; with
-k <test name> parts can run at the same time.
"""
import base64
import contextlib
import io
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import types
import unittest
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = None
VERSION, BUILD = '99.1.0', '9901'
GERMAN = '• Neue Wallpaper: Überraschung für größere Bildschirme\n• <b>kein HTML</b> & "Zeichen" ]]> 🎵 日本語'
ENGLISH = '• New wallpapers: a surprise for larger displays\n• <b>no HTML</b> & "characters" ]]> 🎵 日本語'


def run(*command, **options):
    return subprocess.run([str(c) for c in command], check=True, capture_output=True, text=True, **options).stdout


class UpdateRelease(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = Path(tempfile.mkdtemp(prefix='wupsy-release-test-'))
        cls.addClassCleanup(shutil.rmtree, cls.work, True)
        cls.clone = cls.work / 'clone'
        run('git', 'clone', '-q', ROOT, cls.clone)
        changed = run('git', '-C', ROOT, 'ls-files', '-m', '-o', '--exclude-standard').splitlines()
        for name in changed:
            (cls.clone / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(ROOT / name, cls.clone / name)
        cls.seed = base64.b64encode(os.urandom(32)).decode()
        cls.other_seed = base64.b64encode(os.urandom(32)).decode()
        cls.key = cls.public(cls.seed)
        settings = json.loads((ROOT / 'scripts/update-settings.json').read_text())
        settings['publicKey'] = cls.key
        (cls.clone / 'scripts/update-settings.json').write_text(json.dumps(settings))
        (cls.clone / 'VERSION').write_text(VERSION + '\n')
        config = cls.clone / 'scripts/config.sh'
        config.write_text(re.sub(r'BUILD_NUMBER:-\d+', f'BUILD_NUMBER:-{BUILD}', config.read_text()))
        cls.commit()
        spec = spec_from_file_location('update_release', cls.clone / 'scripts/update-release.py')
        cls.tool = module_from_spec(spec)
        spec.loader.exec_module(cls.tool)
        cls.wanted = cls.tool.expectation()
        tools = list((ROOT / '.build/artifacts').glob('*/Sparkle/bin/sign_update'))
        cls.sign_update = tools[0]
        # Content of the image with exactly the expected identity.
        cls.master = cls.work / 'master'
        # An own copy: macOS does not open the same image twice at the same time.
        run('cp', '-c', SOURCE, cls.work / 'source.dmg')
        with cls.tool.mounted(cls.work / 'source.dmg') as root:
            cls.master.mkdir()
            for name in ('Wupsy.app', 'Applications', '.background', '.DS_Store', '.VolumeIcon.icns'):
                run('cp', '-R', root / name, cls.master / name)

        def identity(app):
            (app / 'Contents/Info.plist').write_bytes(plistlib.dumps(cls.wanted['info']))
            for name in ('LICENSE', 'THIRD-PARTY-NOTICES.md', 'BRANDING.md', 'BRANDING.en.md', 'Brand/LICENSE'):
                shutil.copy(cls.clone / name, app / 'Contents/Resources' / name)
        identity(cls.master / 'Wupsy.app')
        cls.good = cls.image('good', lambda app: None)
        cls.previous = cls.make_previous('99.0.9', '9900')

    @classmethod
    def commit(cls):
        run('git', '-C', cls.clone, 'add', '-A')
        run('git', '-C', cls.clone, '-c', 'user.name=Test', '-c', 'user.email=test@localhost',
            '-c', 'commit.gpgsign=false', 'commit', '-qm', 'Test')

    @classmethod
    def public(cls, seed):
        return run('xcrun', 'swift', ROOT / 'scripts/update-crypto.swift', 'public', input=seed).strip()

    @classmethod
    def image(cls, name, action, sign=True):
        """A new image of the master. Without `sign` the change comes after the signature."""
        folder = cls.work / name
        folder.mkdir()
        # Clones on APFS, keeps links.
        run('cp', '-Rc', cls.master, folder / 'content')
        app = folder / 'content/Wupsy.app'
        if not sign:
            run('codesign', '--force', '--sign', '-', app)
        action(app)
        if sign:
            run('codesign', '--force', '--sign', '-', app)
        result = folder / f'Wupsy-{VERSION}.dmg'
        run('hdiutil', 'create', '-quiet', '-fs', 'HFS+', '-srcfolder', folder / 'content', '-format', 'UDZO',
            '-imagekey', 'zlib-level=1', result)
        shutil.rmtree(folder / 'content')
        return result

    @classmethod
    def make_previous(cls, version, build):
        folder = cls.work / f'previous-{version}-{build}'
        (folder / 'c/Wupsy.app/Contents').mkdir(parents=True)
        (folder / 'c/Wupsy.app/Contents/Info.plist').write_bytes(plistlib.dumps({
            'CFBundleIdentifier': 'com.wirdschonsoftware.wupsy', 'CFBundleShortVersionString': version,
            'CFBundleVersion': build}))
        run('hdiutil', 'create', '-quiet', '-srcfolder', folder / 'c', '-format', 'UDZO', folder / 'p.dmg')
        return folder / 'p.dmg'

    def setUp(self):
        self.folder = Path(tempfile.mkdtemp(dir=self.work))
        self.release = self.folder / 'release'
        self.signed = []
        self.latest = None
        self.tag = None
        self.tool.latest_release = lambda repository: self.latest
        self.tool.tag_commit = lambda tag, repository: self.tag

    def signer(self, seed=None):
        def sign(path, *options):
            self.signed.append(path.name)
            return run(self.sign_update, '--ed-key-file', '-', '-p', *options, path,
                       input=(seed or self.seed) + '\n').strip()
        return sign

    def options(self, image=None, previous=None, origin=(), acceptance=(), tag=f'v{VERSION}', german=GERMAN,
                english=ENGLISH, checksum=None):
        """The inputs of prepare; everything fits together unless a test changes it."""
        image, previous = image or self.good, previous or self.previous
        digest = self.tool.sha256(image)
        old = self.tool.previous_release(previous)
        self.latest = {'tag_name': f'v{old["version"]}', 'draft': False, 'prerelease': False,
                       'assets': [{'name': f'Wupsy-{old["version"]}.dmg', 'digest': f'sha256:{old["sha256"]}'}]}
        files = {name: self.folder / name for name in ('summe', 'herkunft', 'abnahme', 'de.txt', 'en.txt')}
        files['summe'].write_text(checksum or f'{digest}  Wupsy-{VERSION}.dmg\n')
        fields = {'commit': self.wanted['commit'], 'repository': 'Minischatten/Wupsy', 'run_id': '1', 'version': VERSION,
                  'build': BUILD, 'dmg': f'Wupsy-{VERSION}.dmg', 'sha256': digest, **dict(origin)}
        files['herkunft'].write_text(''.join(f'{k}={v}\n' for k, v in fields.items()))
        accepted = self.tool.module('release-acceptance').make_template(self.wanted['commit'], VERSION, BUILD, digest)
        accepted.update(result='passed', confirmedBy='Test', confirmedOn='2026-01-01')
        for area in accepted['areas']:
            area['result'] = 'passed'
        accepted.update(dict(acceptance))
        files['abnahme'].write_text(json.dumps(accepted))
        for name, text in (('de.txt', german), ('en.txt', english)):
            files[name].write_bytes(text if isinstance(text, bytes) else text.encode())
        return types.SimpleNamespace(
            folder=self.release, tag=tag, dmg=image, sha256_datei=files['summe'], provenance=files['herkunft'],
            abnahme=files['abnahme'], previous_dmg=previous, notes_de=files['de.txt'], notes_en=files['en.txt'])

    def quiet(self, action, *arguments):
        with contextlib.redirect_stdout(io.StringIO()):
            return action(*arguments)

    def prepare(self, **changes):
        self.quiet(self.tool.prepare, self.options(**changes), self.wanted)

    def rejected(self, message, action, *arguments, **options):
        with self.assertRaisesRegex(self.tool.Rejected, message):
            with contextlib.redirect_stdout(io.StringIO()):
                action(*arguments, **options)

    def rejected_image(self, message, name, action, sign=True):
        image = self.image(name, action, sign)
        self.rejected(message, self.prepare, image=image)
        self.assertFalse(self.release.exists(), 'a rejected image must not leave a release folder')

    def sign(self, seed=None):
        self.quiet(self.tool.sign, types.SimpleNamespace(folder=self.release), self.wanted, self.signer(seed))

    def verify(self):
        self.quiet(self.tool.verify, types.SimpleNamespace(folder=self.release), self.wanted)

    @staticmethod
    def plist(**changes):
        def action(app):
            path = app / 'Contents/Info.plist'
            info = plistlib.loads(path.read_bytes())
            for key, value in changes.items():
                info.pop(key, None)
                if value is not None:
                    info[key] = value
            path.write_bytes(plistlib.dumps(info))
        return action

    # The complete way

    def test_complete_release(self):
        self.prepare()
        self.sign()
        self.assertEqual(self.signed, [f'Wupsy-{VERSION}.dmg', 'appcast.xml'])
        self.verify()
        feed = self.release / 'upload/appcast.xml'
        first = feed.read_bytes()
        self.rejected('schon signiert', self.sign)
        # Reproducible, byte for byte.
        feed.unlink()
        self.sign()
        self.assertEqual(feed.read_bytes(), first)
        self.assertEqual((self.release / f'upload/Wupsy-{VERSION}.dmg').read_bytes(), self.good.read_bytes())
        # Sparkle's own tool agrees; it derives the public key from the private one.
        run(self.sign_update, '--verify', '--ed-key-file', '-', feed, input=self.seed + '\n')

        downloads = self.folder / 'downloads'
        shutil.copytree(self.release / 'upload', downloads)
        options = types.SimpleNamespace(folder=self.release, downloads=downloads)
        self.quiet(self.tool.compare, options, self.wanted)
        (downloads / 'extra.txt').touch()
        self.rejected('Im Download liegen', self.tool.compare, options, self.wanted)
        (downloads / 'extra.txt').unlink()
        with (downloads / 'appcast.xml').open('ab') as target:
            target.write(b'\n')
        self.rejected('Download weicht ab: appcast', self.tool.compare, options, self.wanted)

        # The published state.
        upload = self.release / 'upload'
        served = {self.wanted['feed']: first}
        for path in upload.iterdir():
            served[f'https://github.com/Minischatten/Wupsy/releases/download/v{VERSION}/{path.name}'] = path.read_bytes()
        self.addCleanup(setattr, self.tool, 'fetch', self.tool.fetch)
        self.tool.fetch = lambda address: served[address]
        release = {'tag_name': f'v{VERSION}', 'draft': False, 'prerelease': False,
                   'assets': [{'name': p.name} for p in upload.iterdir()]}
        self.latest, self.tag = release, self.wanted['commit']
        self.quiet(self.tool.published, options, self.wanted)
        for message, change in {'nicht v': {'prerelease': True}, 'nicht genau die drei': {'assets': release['assets'][1:]}}.items():
            self.latest = {**release, **change}
            self.rejected(message, self.tool.published, options, self.wanted)
        self.latest, self.tag = release, '0' * 40
        self.rejected('zeigt auf', self.tool.published, options, self.wanted)
        self.tag = self.wanted['commit']
        served[self.wanted['feed']] = first.replace(b'99.1.0', b'99.1.1')
        self.rejected('liefert wird etwas anderes', self.tool.published, options, self.wanted)

    # Image and app

    def test_identity_and_settings_of_the_app(self):
        info = self.wanted['info']
        cases = {
            'Version': ('CFBundleShortVersionString', self.plist(CFBundleShortVersionString='99.0.9')),
            'Build (S9d)': ('CFBundleVersion', self.plist(CFBundleVersion='9900')),
            'Kennung': ('CFBundleIdentifier', self.plist(CFBundleIdentifier='org.example.wupsy')),
            'Mindestversion': ('LSMinimumSystemVersion', self.plist(LSMinimumSystemVersion='13.0')),
            'fremder Schlüssel': ('update key or feed', self.plist(SUPublicEDKey=self.public(self.other_seed))),
            'fehlender Schlüssel': ('update key or feed', self.plist(SUPublicEDKey=None, SUFeedURL=None)),
            'Feedadresse': ('update key or feed', self.plist(SUFeedURL='https://github.com/Other/Wupsy/appcast.xml')),
            'Testfeed': ('update key or feed', self.plist(SUFeedURL='https://localhost:18443/feed.xml')),
            'ATS': ('App Transport', self.plist(NSAppTransportSecurity={'NSAllowsLocalNetworking': True})),
            'zusätzlicher Wert': ('weicht von den Release-Quellen ab: Zusatz', self.plist(Zusatz=True)),
            **{f'{key} {kind}': ('Unexpected update settings', self.plist(**{key: value}))
               for key in info if key.startswith('SU') and key not in ('SUPublicEDKey', 'SUFeedURL')
               for kind, value in (('fehlt', None), ('geändert', 60 if info[key] == 0 and info[key] is not False
                                                     else not info[key]))},
        }
        for index, (name, (message, action)) in enumerate(cases.items()):
            with self.subTest(name):
                self.rejected_image(message, f'identity-{index}', action)

    def test_damaged_or_foreign_components(self):
        sparkle = 'Contents/Frameworks/Sparkle.framework/Versions/B'

        def damage(path):
            def action(app):
                with (app / path).open('r+b') as target:
                    target.seek((app / path).stat().st_size // 2)
                    byte = target.read(1)
                    target.seek(-1, os.SEEK_CUR)
                    target.write(bytes([byte[0] ^ 1]))
            return action

        def add(path, content=b'x'):
            return lambda app: (app / path).write_bytes(content)
        cases = {
            'Autoupdate (C2)': ('differs from the pinned', damage(f'{sparkle}/Autoupdate'), True),
            'Updater': ('differs from the pinned', damage(f'{sparkle}/Updater.app/Contents/MacOS/Updater'), True),
            'Installer-Dienst': ('differs from the pinned',
                                 damage(f'{sparkle}/XPCServices/Installer.xpc/Contents/MacOS/Installer'), True),
            'Framework': ('differs from the pinned', damage(f'{sparkle}/Sparkle'), True),
            'Wupsy selbst': ('Ungültige Codesignatur: Wupsy.app', damage('Contents/MacOS/Wupsy'), False),
            'nicht versiegelte Datei': ('Ungültige Codesignatur: Wupsy.app', add('Contents/Resources/neu.txt'), False),
            'Lizenz fehlt': ('Missing resource', lambda app: (app / 'Contents/Resources/THIRD-PARTY-NOTICES.md').unlink(), True),
            'Lizenz geändert': ('Lizenzdatei weicht ab', add('Contents/Resources/THIRD-PARTY-NOTICES.md'), True),
            'Schlüsseldatei': ('Unzulässige Datei', add('Contents/Resources/test.key'), True),
            'Testprotokoll': ('Unzulässige Datei', add('Contents/Resources/lauf.log'), True),
            'Testadresse': ('Testkonfiguration', add('Contents/Resources/x.txt', b'https://localhost:18443/'), True),
            'fremder Ordner': ('Unerwartete Dateien in Contents', lambda app: (app / 'Contents/Pruefung').mkdir(), False),
        }
        for index, (name, (message, action, sign)) in enumerate(cases.items()):
            with self.subTest(name):
                self.rejected_image(message, f'component-{index}', action, sign)

    def test_signatures_are_checked_even_without_the_pinned_digest(self):
        # C2 must also be found by the signature check alone. Only the digest covers the
        # unused bytes inside the signature area of a program.
        def damage(app):
            path = app / 'Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate'
            data = bytearray(path.read_bytes())
            data[len(data) * 2 // 3] ^= 1
            path.write_bytes(data)
        image = self.image('c2-signature', damage)
        with self.tool.mounted(image) as root:
            self.rejected('Ungültige Codesignatur: Autoupdate', self.tool.check_app, root / 'Wupsy.app', self.wanted)

    def test_version_and_build_must_rise(self):
        for version, build, message in ((VERSION, '9900', 'Version .* nicht höher'), ('99.2.0', '9900', 'Version .* nicht höher'),
                                        ('99.0.9', BUILD, 'Build .* nicht höher'), ('99.0.10', '9902', 'Build .* nicht höher')):
            with self.subTest(version=version, build=build):
                self.rejected(message, self.prepare, previous=self.make_previous(version, build))
        options = self.options()
        self.latest['tag_name'] = 'v99.0.10'
        self.rejected('Aktuell veröffentlicht', self.tool.prepare, options, self.wanted)
        options = self.options()
        self.latest['assets'][0]['digest'] = 'sha256:' + '0' * 64
        self.rejected('nicht das veröffentlichte', self.tool.prepare, options, self.wanted)

    def test_origin_checksum_acceptance_and_tag(self):
        cases = {
            'Tag': ('passt nicht zu Version', {'tag': 'v99.1.1'}),
            'Prüfsumme': ('nicht zu seiner Prüfsumme', {'checksum': '0' * 64 + f'  Wupsy-{VERSION}.dmg\n'}),
            'Commit': ('Herkunft: commit', {'origin': {'commit': '0' * 40}}),
            'Build der Herkunft': ('Herkunft: build', {'origin': {'build': '1'}}),
            'Herkunft eines anderen DMG': ('Herkunft: sha256', {'origin': {'sha256': '0' * 64}}),
            'lokaler Build': ('aus keinem CI-Lauf', {'origin': {'run_id': ''}}),
            'Abnahme offen': ('Abnahme gilt nicht', {'acceptance': {'result': 'pending'}}),
            'Abnahme eines anderen DMG': ('Abnahme gilt nicht', {'acceptance': {'candidate': {
                'commit': self.wanted['commit'], 'version': VERSION, 'build': BUILD, 'dmgSha256': '0' * 64}}}),
        }
        for name, (message, changes) in cases.items():
            with self.subTest(name):
                self.rejected(message, self.prepare, **changes)
                self.assertFalse(self.release.exists())
        self.tag = '0' * 40
        self.rejected('zeigt schon auf', self.prepare)

    def test_release_notes(self):
        cases = {
            'fehlt': ('fehlen', {'german': ' \n'}), 'englisch fehlt': ('fehlen', {'english': ''}),
            'vertauscht': ('erwarteten Sprache', {'german': ENGLISH, 'english': GERMAN}),
            'zweimal deutsch': ('erwarteten Sprache', {'english': GERMAN}),
            'kein UTF-8': ('nicht lesbar', {'german': 'Größe'.encode('latin-1')}),
            'Steuerzeichen': ('Unzulässiges Zeichen', {'german': GERMAN + '\x07'}),
            'Schreibrichtung': ('Unzulässiges Zeichen', {'english': ENGLISH + '\u202e'}),
            'Platzhalter': ('Platzhalter', {'english': ENGLISH + ' TODO'}),
        }
        for name, (message, changes) in cases.items():
            with self.subTest(name):
                self.rejected(message, self.prepare, **changes)

    # Between check, signing and publication

    def test_changes_after_the_check(self):
        self.prepare()
        image = self.release / f'upload/Wupsy-{VERSION}.dmg'
        original = image.read_bytes()
        image.chmod(0o644)
        for name, data in (('ein Byte', original[:-1] + bytes([original[-1] ^ 1])), ('angehängt', original + b'\0')):
            with self.subTest(name):
                image.write_bytes(data)
                self.rejected('nach der Vorbereitung verändert', self.sign)
        # Another valid image, even with an adjusted record.
        other = self.image('other', lambda app: (app / 'Contents/Resources/x.txt').write_text('x'))
        shutil.copyfile(other, image)
        record = self.release / 'nachweise/release.json'
        saved = record.read_text()
        record.write_text(json.dumps({**json.loads(saved), 'sha256': self.tool.sha256(other), 'size': other.stat().st_size}))
        self.rejected('Prüfsumme', self.sign)
        self.assertEqual(self.signed, [], 'nothing may be signed')
        image.write_bytes(original)
        record.write_text(saved)

        def replacing(path, *options):
            result = self.signer()(path, *options)
            if path == image:
                image.write_bytes(original + b'\0')
            return result
        self.rejected('während der Signierung', self.tool.sign, types.SimpleNamespace(folder=self.release),
                      self.wanted, replacing)
        self.assertFalse((self.release / 'upload/appcast.xml').exists())
        image.write_bytes(original)
        self.rejected('Ungültige Signatur', self.sign, self.other_seed)
        self.assertFalse((self.release / 'upload/appcast.xml').exists())
        for answer in ('', 'ERROR! Signing key not found'):
            self.rejected('keine Signatur', self.tool.sign, types.SimpleNamespace(folder=self.release),
                          self.wanted, lambda *_: answer)

    def test_feed(self):
        self.prepare()
        self.sign()
        feed, image = self.release / 'upload/appcast.xml', self.release / f'upload/Wupsy-{VERSION}.dmg'
        good, tool = feed.read_bytes(), self.tool
        content = good[:tool.SIGNATURE_BLOCK.search(good).start()]
        block = good[len(content):]

        def signed(data, seed=None):
            path = self.folder / 'x.xml'
            path.write_bytes(data)
            self.signer(seed)(path, '--disable-signing-warning')
            return path.read_bytes()

        def swap(old, new, count=1):
            self.assertEqual(content.count(old), count, old)
            return content.replace(old, new)
        self.assertEqual(signed(content), good)
        german = re.search(rb'<wupsy:releaseNotesGerman>.*?</wupsy:releaseNotesGerman>\n', content, re.S)[0]
        size = str(image.stat().st_size).encode()
        archive = re.search(rb'sparkle:edSignature="([^"]+)"', content)[1]
        foreign = self.signer(self.other_seed)(image).encode()
        unsigned = {
            'unsigniert': ('nicht oder nicht eindeutig', content),
            'nachträglich geändert': ('Ungültige Signatur für appcast', good.replace(b'Wupsy 99.1.0', b'Wupsy 99.1.1')),
            'Text hinter der Signatur': ('nicht oder nicht eindeutig', good + b'<!-- x -->'),
            'zwei Signaturen': ('nicht oder nicht eindeutig', good + block),
            'falscher Umfang': ('Umfang', re.sub(rb'length: \d+\n-->', b'length: 1\n-->', good)),
            'fremde Feedsignatur': ('Ungültige Signatur für appcast', signed(content, self.other_seed)),
        }
        # Validly signed, but wrong.
        wrong = {
            'Version': ('Version stimmt', swap(b'String>99.1.0<', b'String>99.1.1<')),
            'Build': ('Buildnummer', swap(b'>9901<', b'>9902<')),
            'Kennung': ('App-Kennung', swap(b'com.wirdschonsoftware.wupsy<', b'org.example.wupsy<')),
            'Mindestversion': ('Mindestversion', swap(b'>14.0<', b'>13.0<')),
            'Größe': ('Archivgröße', swap(b'length="' + size, b'length="' + size + b'0')),
            'Adresse': ('Downloadadresse', swap(b'/download/v99.1.0/', b'/download/v99.0.9/')),
            'Adresse ohne TLS': ('Downloadadresse', swap(b'url="https:', b'url="http:')),
            'fremde Archivsignatur': (f'Ungültige Signatur für {image.name}', swap(archive, foreign)),
            'fehlende Archivsignatur': ('Archivangaben', swap(b' sparkle:edSignature="' + archive + b'"', b'')),
            'deutsche Hinweise fehlen': ('Unerwartete Elemente', swap(german, b'')),
            'deutsche Hinweise geändert': ('Deutsche Versionshinweise', swap('größere'.encode(), 'kleinere'.encode())),
            'anderes Präfix': ('Präfix', content.replace(b'wupsy:release', b'w:release').replace(b'xmlns:wupsy', b'xmlns:w')),
            'Delta': ('Unerwartete Elemente', swap(b'</item>', b'<sparkle:deltas/></item>')),
            'zweites Angebot': ('Unerwartete Elemente', swap(b'</channel>', b'<item/></channel>')),
            'verlinkte Hinweise': ('Unerwartete Elemente', swap(
                b'</item>', b'<sparkle:releaseNotesLink>https://example.org</sparkle:releaseNotesLink></item>')),
            'DOCTYPE': ('XML-Bestandteile', swap(b'<rss ', b'<!DOCTYPE rss><rss ')),
            'kein XML': ('kein gültiges XML', swap(b'</rss>', b'')),
        }
        cases = {**unsigned, **{name: (message, signed(data)) for name, (message, data) in wrong.items()}}
        notes = tool.check_notes(self.release / 'nachweise')
        for name, (message, data) in cases.items():
            with self.subTest(name):
                feed.write_bytes(data)
                self.rejected(message, tool.check_feed, feed, self.wanted, image, notes)
        self.rejected('.', self.verify)
        feed.write_bytes(good)
        self.verify()
        (self.release / 'upload/notizen.txt').touch()
        self.rejected('nicht genau die drei', self.verify)
        (self.release / 'upload/notizen.txt').unlink()
        image.chmod(0o644)
        with image.open('ab') as target:
            target.write(b'\0')
        self.rejected('nach der Vorbereitung verändert', self.verify)

    def test_checkout(self):
        (self.clone / 'neu.txt').touch()
        self.addCleanup((self.clone / 'neu.txt').unlink, True)
        self.rejected('enthält Änderungen', self.tool.expectation)

    def test_repository_settings(self):
        settings = json.loads((ROOT / 'scripts/update-settings.json').read_text())
        base = 'https://github.com/Minischatten/Wupsy/releases'
        self.assertEqual(settings['repository'], 'Minischatten/Wupsy')
        self.assertEqual(settings['feedURL'], f'{base}/latest/download/appcast.xml')
        self.assertEqual(settings['downloadURL'], base + '/download/v{version}/Wupsy-{version}.dmg')
        self.assertEqual(settings['keychainAccount'], 'wupsy')


if __name__ == '__main__':
    if len(sys.argv) < 2 or not Path(sys.argv[1]).is_file():
        sys.exit(__doc__)
    SOURCE = str(Path(sys.argv.pop(1)).resolve())
    unittest.main()
