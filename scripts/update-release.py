"""Checked, locally signed update release: from the CI image to the published files.

    update-release.py prepare <folder> --tag v<version> --dmg <file> --sha256-datei <file>
        --provenance <file> --abnahme <file> --previous-dmg <file>
        --notes-de <file> --notes-en <file>
    update-release.py sign <folder>                 signs with the key in the login keychain
    update-release.py verify <folder>               full check of the signed files
    update-release.py compare <folder> <downloads>  files downloaded from the draft release
    update-release.py published <folder>            files and tag as publicly served

Run it from a clean checkout of the release commit, with a Python that has the packages
of requirements-dmg.txt. <folder> gets upload/ (exactly the files of the release) and
nachweise/ (evidence, never uploaded). Nothing here publishes anything.
Any deviation ends with exit status 1; 0 means that every check passed; 2 is a wrong call.
See DISTRIBUTION.md, "Signed updates".
"""
import argparse
import base64
import hashlib
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import xml.etree.ElementTree as ElementTree
from contextlib import contextmanager
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path
from xml.sax.saxutils import escape, quoteattr

SCRIPTS = Path(__file__).resolve().parent
ROOT = SCRIPTS.parent
BUNDLE_ID = 'com.wirdschonsoftware.wupsy'
MINIMUM_SYSTEM = '14.0'
FEED = 'appcast.xml'
# Tool of the official Sparkle 2.11.1 package (checksum in Package.swift).
SIGN_UPDATE_SHA256 = '43c249771bafc3aa581228abae00731a012d324691b8292860896635050be76b'
SPARKLE_VERSION = '2.11.1'
SPARKLE_XML = 'http://www.andymatuschak.org/xml-namespaces/sparkle'
WUPSY_XML = 'https://github.com/Minischatten/Wupsy/update-feed'
CONTENTS = {'Info.plist', 'MacOS', 'Resources', 'Frameworks', '_CodeSignature'}
FORBIDDEN_NAMES = ('.key', '.pem', '.p12', '.crt', '.cer', '.log', '.xctest', '.dsym', '.kdbx', '.swift')
FORBIDDEN_CONTENT = (b'localhost', b'127.0.0.1', b'UPDATE_TEST_', b'PRIVATE KEY-----')
SIGNATURE_BLOCK = re.compile(rb'<!-- sparkle-signatures:\nedSignature: ([A-Za-z0-9+/]{86}==)\nlength: ([0-9]+)\n-->\n\Z')


class Rejected(Exception):
    """A deviation. The release must not go on."""


def need(condition, message):
    if not condition:
        raise Rejected(message)


def module(name):
    spec = spec_from_file_location(name.replace('-', '_'), SCRIPTS / f'{name}.py')
    result = module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


def run(*command, message=None, **options):
    result = subprocess.run([str(c) for c in command], capture_output=True, text=True, **options)
    if result.returncode:
        detail = (result.stderr.strip() or result.stdout.strip())[-600:]
        raise Rejected(f'{message or command[0]}: {detail}')
    return result.stdout


def sha256(path):
    digest = hashlib.sha256()
    with open(path, 'rb') as source:
        while block := source.read(1 << 20):
            digest.update(block)
    return digest.hexdigest()


def number(version):
    need(isinstance(version, str) and re.fullmatch(r'(0|[1-9][0-9]*)(\.(0|[1-9][0-9]*)){2}', version),
         f'Ungültige Versionsnummer: {version!r}')
    return tuple(map(int, version.split('.')))


def build_number(build):
    need(isinstance(build, str) and re.fullmatch(r'[1-9][0-9]*', build), f'Ungültige Buildnummer: {build!r}')
    return int(build)


# --- Expected values: only from the checkout of the release commit

def expectation():
    """Version, build, commit and update settings of the clean checkout."""
    git = ['git', '-C', ROOT]
    need(not run(*git, 'status', '--porcelain'), 'Der Checkout enthält Änderungen.')
    commit = run(*git, 'rev-parse', 'HEAD').strip()
    environment = {k: v for k, v in os.environ.items()
                   if k not in ('BUILD_NUMBER', 'SIGNING_IDENTITY', 'UPDATE_TEST_PUBLIC_KEY', 'UPDATE_TEST_FEED_URL')}
    with tempfile.TemporaryDirectory() as work:
        environment['DIST_DIR'] = work
        plist = Path(work) / 'Info.plist'
        run(SCRIPTS / 'app-info-plist.sh', plist, env=environment, message='Info.plist')
        info = plistlib.loads(plist.read_bytes())
    settings = json.loads((SCRIPTS / 'update-settings.json').read_text(encoding='utf-8'))
    need(settings['publicKey'], 'In update-settings.json fehlt der öffentliche Schlüssel.')
    need(len(base64.b64decode(settings['publicKey'], validate=True)) == 32, 'Der öffentliche Schlüssel ist ungültig.')
    version = info['CFBundleShortVersionString']
    number(version)
    build_number(info['CFBundleVersion'])
    return {'commit': commit, 'version': version, 'build': info['CFBundleVersion'], 'info': info,
            'key': settings['publicKey'], 'account': settings['keychainAccount'],
            'feed': settings['feedURL'], 'repository': settings['repository'],
            'download': settings['downloadURL'].format(version=version), 'dmg': f'Wupsy-{version}.dmg'}


# --- The disk image

@contextmanager
def mounted(image):
    with tempfile.TemporaryDirectory(prefix='wupsy-update-') as work:
        mount = Path(work) / 'image'
        try:
            run('hdiutil', 'attach', '-readonly', '-nobrowse', '-noautoopen', '-mountpoint', mount, image,
                message='Das DMG lässt sich nicht öffnen', stdin=subprocess.DEVNULL)
        except Rejected:
            # Under heavy load macOS can report an error for an image that it did attach.
            subprocess.run(['hdiutil', 'detach', '-quiet', str(mount)], capture_output=True)
            raise
        try:
            yield mount
        finally:
            run('hdiutil', 'detach', mount, '-quiet', message='Das DMG lässt sich nicht auswerfen')


def read_info(app):
    return plistlib.loads((app / 'Contents/Info.plist').read_bytes())


def check_app(app, wanted):
    """Everything beyond verify-app.py that a signed update needs."""
    info = read_info(app)
    different = sorted(k for k in info.keys() | wanted['info'].keys() if info.get(k) != wanted['info'].get(k))
    need(not different, f'Info.plist weicht von den Release-Quellen ab: {", ".join(different)}')
    need(info.get('SUPublicEDKey') == wanted['key'], 'Falscher öffentlicher Schlüssel in der App.')
    need(info.get('SUFeedURL') == wanted['feed'], 'Falsche Feedadresse in der App.')
    contents = app / 'Contents'
    need({p.name for p in contents.iterdir()} == CONTENTS, 'Unerwartete Dateien in Contents.')
    need([p.name for p in (contents / 'MacOS').iterdir()] == ['Wupsy'], 'Unerwartete Programme in der App.')
    framework = contents / 'Frameworks/Sparkle.framework/Versions/B'
    version = plistlib.loads((framework / 'Resources/Info.plist').read_bytes())['CFBundleShortVersionString']
    need(version == SPARKLE_VERSION, f'Unerwartete Sparkle-Version {version}.')
    # S9d and C2 (U2b.1, U2b.1a): Sparkle itself does not notice either of them.
    for part in [framework / 'Autoupdate', framework / 'Updater.app', *sorted((framework / 'XPCServices').iterdir()),
                 contents / 'Frameworks/Sparkle.framework', app]:
        run('codesign', '--verify', '--deep', '--strict', '--all-architectures', part,
            message=f'Ungültige Codesignatur: {part.name}')
    details = subprocess.run(['codesign', '-dvv', str(app)], capture_output=True, text=True).stderr
    need(f'Identifier={BUNDLE_ID}\n' in details, 'Die Codesignatur nennt eine andere App.')
    load = run('xcrun', 'vtool', '-show-build', contents / 'MacOS/Wupsy')
    need(re.findall(r'minos (\S+)', load) == [MINIMUM_SYSTEM], 'Unerwartete Mindestversion im Programm.')
    for name, source in {'LICENSE': 'LICENSE', 'THIRD-PARTY-NOTICES.md': 'THIRD-PARTY-NOTICES.md',
                         'BRANDING.md': 'BRANDING.md', 'BRANDING.en.md': 'BRANDING.en.md',
                         'Brand/LICENSE': 'Brand/LICENSE'}.items():
        need((contents / 'Resources' / name).read_bytes() == (ROOT / source).read_bytes(),
             f'Lizenzdatei weicht ab: {name}')
    for path in app.rglob('*'):
        if contents / 'Frameworks' in path.parents or path.is_symlink() or not path.is_file():
            continue
        need(path.suffix.lower() not in FORBIDDEN_NAMES, f'Unzulässige Datei in der App: {path.name}')
        data = path.read_bytes()
        for text in FORBIDDEN_CONTENT:
            need(text not in data, f'Testkonfiguration oder Schlüsseldatei in der App: {path.name} ({text.decode()})')


def check_image(image, wanted):
    need(image.is_file() and not image.is_symlink(), f'DMG fehlt: {image.name}')
    need(image.name == wanted['dmg'], f'Unerwarteter Dateiname: {image.name}, erwartet {wanted["dmg"]}')
    run('hdiutil', 'verify', '-quiet', image, message='Das DMG ist beschädigt')
    layout = module('verify-dmg')
    with mounted(image) as root:
        try:
            layout.verify(root, wanted['version'], wanted['build'], image)
        except (ValueError, KeyError, OSError, subprocess.CalledProcessError) as error:
            raise Rejected(f'DMG-Prüfung: {error}')
        check_app(root / 'Wupsy.app', wanted)


def previous_release(image):
    with mounted(image) as root:
        info = read_info(root / 'Wupsy.app')
    need(info['CFBundleIdentifier'] == BUNDLE_ID, 'Das vorherige DMG enthält eine andere App.')
    return {'version': info['CFBundleShortVersionString'], 'build': info['CFBundleVersion'], 'sha256': sha256(image)}


def check_increase(wanted, previous):
    need(number(wanted['version']) > number(previous['version']),
         f'Version {wanted["version"]} ist nicht höher als {previous["version"]}.')
    need(build_number(wanted['build']) > build_number(previous['build']),
         f'Build {wanted["build"]} ist nicht höher als {previous["build"]}.')


# --- Evidence of the release check

def fields(path):
    result = {}
    for line in path.read_text(encoding='utf-8').splitlines():
        name, separator, value = line.partition('=')
        need(separator and name not in result, 'Die Herkunftsdatei ist ungültig.')
        result[name] = value
    return result


def check_evidence(folder, wanted, digest):
    upload, evidence = folder / 'upload', folder / 'nachweise'
    need((upload / f'{wanted["dmg"]}.sha256').read_text(encoding='utf-8') == f'{digest}  {wanted["dmg"]}\n',
         'Das DMG passt nicht zu seiner Prüfsumme.')
    origin = fields(evidence / 'herkunft.provenance')
    for name, value in {'commit': wanted['commit'], 'repository': wanted['repository'], 'version': wanted['version'],
                        'build': wanted['build'], 'dmg': wanted['dmg'], 'sha256': digest}.items():
        need(origin.get(name) == value, f'Herkunft: {name} ist {origin.get(name)!r}, erwartet {value!r}.')
    need(origin.get('run_id', '').isdigit(), 'Herkunft: Das DMG stammt aus keinem CI-Lauf.')
    status, problems = module('release-acceptance').check_file(
        evidence / 'abnahme.json', wanted['commit'], wanted['version'], wanted['build'], digest)
    need(status == 'accepted', f'Die manuelle Abnahme gilt nicht für dieses DMG: {"; ".join(problems) or status}')


# --- GitHub, public and read-only

def fetch(address, limit=1 << 28):
    request = urllib.request.Request(address, headers={'User-Agent': 'release-check', 'Cache-Control': 'no-cache'})
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            need(response.url.startswith('https://'), f'Unsichere Weiterleitung: {address}')
            data = response.read(limit + 1)
    except OSError as error:
        raise Rejected(f'Nicht abrufbar: {address} ({error})')
    need(len(data) <= limit, f'Unerwartet groß: {address}')
    return data


def latest_release(repository):
    return json.loads(fetch(f'https://api.github.com/repos/{repository}/releases/latest'))


def check_previous_is_latest(previous, repository):
    """The image for the comparison really is the currently published release."""
    latest = latest_release(repository)
    need(latest['tag_name'] == f'v{previous["version"]}',
         f'Aktuell veröffentlicht ist {latest["tag_name"]}, verglichen wurde mit v{previous["version"]}.')
    digests = {a['name']: a.get('digest') for a in latest['assets']}
    need(digests.get(f'Wupsy-{previous["version"]}.dmg') == f'sha256:{previous["sha256"]}',
         'Das vorherige DMG ist nicht das veröffentlichte.')


def tag_commit(tag, repository):
    lines = run('git', 'ls-remote', '--tags', f'https://github.com/{repository}.git', f'refs/tags/{tag}*',
                env={**os.environ, 'GIT_TERMINAL_PROMPT': '0'}).split('\n')
    found = dict(reversed(line.split('\t')) for line in lines if line)
    return found.get(f'refs/tags/{tag}^{{}}') or found.get(f'refs/tags/{tag}')


# --- Release notes

def read_notes(path):
    try:
        text = path.read_bytes().decode('utf-8')
    except (OSError, UnicodeDecodeError) as error:
        raise Rejected(f'Versionshinweise nicht lesbar: {path.name} ({error})')
    text = text.removeprefix('\ufeff').replace('\r\n', '\n').strip()
    need(text, f'Versionshinweise fehlen: {path.name}')
    need(len(text) <= 10000, f'Versionshinweise zu lang: {path.name}')
    for character in text:
        code = ord(character)
        # Control characters are invalid in XML; direction overrides could disguise text.
        need((code >= 32 or character == '\n') and not 0x7F <= code <= 0x9F and code & 0xFFFE != 0xFFFE
             and not 0x202A <= code <= 0x202E and not 0x2066 <= code <= 0x2069,
             f'Unzulässiges Zeichen U+{code:04X} in {path.name}')
    need(not re.search(r'\b(TODO|FIXME|XXX)\b', text), f'Platzhalter in {path.name}')
    return text


def check_notes(evidence):
    texts = {}
    for language in ('de', 'en'):
        path = evidence / f'hinweise-{language}.txt'
        texts[language] = read_notes(path)
        found = run('xcrun', 'swift', SCRIPTS / 'update-crypto.swift', 'language', path).strip()
        need(found == language, f'{path.name} ist nicht in der erwarteten Sprache ({found}).')
    need(texts['de'] != texts['en'], 'Beide Sprachfassungen sind gleich.')
    return texts


# --- The feed

def make_feed(wanted, size, signature, notes):
    """The same input always gives the same bytes; therefore there is no date."""
    return f'''<?xml version="1.0" encoding="utf-8"?>
<!-- Signed. Any change makes this file invalid. Created by scripts/update-release.py -->
<rss version="2.0" xmlns:sparkle={quoteattr(SPARKLE_XML)} xmlns:wupsy={quoteattr(WUPSY_XML)}>
<channel>
<title>Wupsy</title>
<sparkle:bundleIdentifier>{BUNDLE_ID}</sparkle:bundleIdentifier>
<item>
<title>Wupsy {wanted['version']}</title>
<sparkle:version>{wanted['build']}</sparkle:version>
<sparkle:shortVersionString>{wanted['version']}</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>{MINIMUM_SYSTEM}</sparkle:minimumSystemVersion>
<wupsy:releaseNotesGerman>{escape(notes['de'])}</wupsy:releaseNotesGerman>
<wupsy:releaseNotesEnglish>{escape(notes['en'])}</wupsy:releaseNotesEnglish>
<enclosure url={quoteattr(wanted['download'])} length="{size}" type="application/octet-stream" sparkle:edSignature="{signature}"/>
</item>
</channel>
</rss>
'''.encode('utf-8')


def valid_signature(key, signature, path):
    run('xcrun', 'swift', SCRIPTS / 'update-crypto.swift', 'verify', key, signature, path,
        message=f'Ungültige Signatur für {path.name}')


def check_feed(path, wanted, image, notes):
    """Independent of make_feed and of Sparkle's tools: own parser, Apple's CryptoKit."""
    data = path.read_bytes()
    match = SIGNATURE_BLOCK.search(data)
    need(match and data.count(b'sparkle-signatures:') == 1, 'Der Appcast ist nicht oder nicht eindeutig signiert.')
    content = data[:match.start()]
    need(int(match[2]) == len(content), 'Der signierte Umfang des Appcasts stimmt nicht.')
    with tempfile.TemporaryDirectory() as work:
        part = Path(work) / 'appcast-inhalt'
        part.write_bytes(content)
        valid_signature(wanted['key'], match[1].decode(), part)
    need(b'<!DOCTYPE' not in content and b'<!ENTITY' not in content and b'<![CDATA[' not in content
         and content.count(b'<?') == 1, 'Der Appcast enthält unzulässige XML-Bestandteile.')
    try:
        root = ElementTree.fromstring(content)
    except ElementTree.ParseError as error:
        raise Rejected(f'Der Appcast ist kein gültiges XML: {error}')

    def children(element, tags):
        found = [child.tag for child in element]
        need(sorted(found) == sorted(tags), f'Unerwartete Elemente in {element.tag}: {found}')
        for child in element:
            need(child.tag == 'enclosure' or not child.attrib, f'Unerwartete Attribute in {child.tag}')
        return {child.tag: child for child in element}

    sparkle, wupsy = f'{{{SPARKLE_XML}}}', f'{{{WUPSY_XML}}}'
    need(root.tag == 'rss' and root.attrib == {'version': '2.0'}, 'Der Appcast hat ein unerwartetes Format.')
    channel = children(children(root, ['channel'])['channel'], ['title', f'{sparkle}bundleIdentifier', 'item'])
    item = children(channel['item'], ['title', f'{sparkle}version', f'{sparkle}shortVersionString',
                                      f'{sparkle}minimumSystemVersion', f'{wupsy}releaseNotesGerman',
                                      f'{wupsy}releaseNotesEnglish', 'enclosure'])
    for element, value, name in (
            (channel['title'], 'Wupsy', 'Titel'),
            (channel[f'{sparkle}bundleIdentifier'], BUNDLE_ID, 'App-Kennung'),
            (item['title'], f'Wupsy {wanted["version"]}', 'Titel des Updates'),
            (item[f'{sparkle}version'], wanted['build'], 'Buildnummer'),
            (item[f'{sparkle}shortVersionString'], wanted['version'], 'Version'),
            (item[f'{sparkle}minimumSystemVersion'], MINIMUM_SYSTEM, 'Mindestversion von macOS'),
            (item[f'{wupsy}releaseNotesGerman'], notes['de'], 'Deutsche Versionshinweise'),
            (item[f'{wupsy}releaseNotesEnglish'], notes['en'], 'Englische Versionshinweise')):
        need(element.text == value, f'Appcast: {name} stimmt nicht.')
    # Wupsy looks the notes up by their literal names including the prefix.
    for name in (b'<wupsy:releaseNotesGerman>', b'<wupsy:releaseNotesEnglish>'):
        need(content.count(name) == 1, 'Appcast: Die Versionshinweise haben ein anderes Präfix.')
    enclosure = item['enclosure'].attrib
    need(set(enclosure) == {'url', 'length', 'type', f'{sparkle}edSignature'}, 'Appcast: unerwartete Archivangaben.')
    need(enclosure['url'] == wanted['download'], 'Appcast: Die Downloadadresse stimmt nicht.')
    need(enclosure['length'] == str(image.stat().st_size), 'Appcast: Die Archivgröße stimmt nicht.')
    need(enclosure['type'] == 'application/octet-stream', 'Appcast: Der Archivtyp stimmt nicht.')
    valid_signature(wanted['key'], enclosure[f'{sparkle}edSignature'], image)


# --- Signing

def keychain_signer(wanted):
    """Sparkle's tool reads the key from the login keychain; macOS asks the user."""
    tools = [p for p in (ROOT / '.build/artifacts').glob('*/Sparkle/bin/sign_update')]
    need(len(tools) == 1 and sha256(tools[0]) == SIGN_UPDATE_SHA256,
         'sign_update aus dem offiziellen Sparkle-Paket fehlt oder ist verändert.')

    def sign(path, *options):
        return run(tools[0], '--account', wanted['account'], '-p', *options, path,
                   message='Signieren nicht möglich').strip()
    return sign


# --- Commands

def check_folder(folder, wanted):
    """Everything about the unsigned release. Returns checksum and notes."""
    image = folder / 'upload' / wanted['dmg']
    need(image.is_file(), f'DMG fehlt: {image}')
    digest = sha256(image)
    record = json.loads((folder / 'nachweise/release.json').read_text(encoding='utf-8'))
    need(record.get('sha256') == digest and record.get('size') == image.stat().st_size,
         'Das DMG wurde nach der Vorbereitung verändert.')
    need(record.get('tag') == f'v{wanted["version"]}' and record.get('commit') == wanted['commit'],
         'Der Release-Ordner gehört zu einem anderen Stand.')
    check_increase(wanted, record['previous'])
    check_evidence(folder, wanted, digest)
    notes = check_notes(folder / 'nachweise')
    check_image(image, wanted)
    need(sha256(image) == digest, 'Das DMG wurde während der Prüfung verändert.')
    return digest, notes


def prepare(options, wanted):
    folder = options.folder
    need(options.tag == f'v{wanted["version"]}', f'Der Tag {options.tag} passt nicht zu Version {wanted["version"]}.')
    need(not folder.exists(), f'Der Ordner existiert schon: {folder}')
    need(options.dmg.name == wanted['dmg'], f'Unerwarteter Dateiname: {options.dmg.name}, erwartet {wanted["dmg"]}')
    previous = previous_release(options.previous_dmg)
    check_increase(wanted, previous)
    check_previous_is_latest(previous, wanted['repository'])
    commit = tag_commit(options.tag, wanted['repository'])
    need(commit in (None, wanted['commit']), f'Der Tag {options.tag} zeigt schon auf {commit}.')
    upload, evidence = folder / 'upload', folder / 'nachweise'
    try:
        upload.mkdir(parents=True)
        evidence.mkdir()
        for source, target in ((options.dmg, upload / wanted['dmg']),
                               (options.sha256_datei, upload / f'{wanted["dmg"]}.sha256'),
                               (options.provenance, evidence / 'herkunft.provenance'),
                               (options.abnahme, evidence / 'abnahme.json')):
            shutil.copyfile(source, target)
        for language, source in (('de', options.notes_de), ('en', options.notes_en)):
            (evidence / f'hinweise-{language}.txt').write_text(read_notes(source), encoding='utf-8')
        image = upload / wanted['dmg']
        image.chmod(0o444)
        record = {'tag': options.tag, 'commit': wanted['commit'], 'version': wanted['version'],
                  'build': wanted['build'], 'sha256': sha256(image), 'size': image.stat().st_size,
                  'publicKey': wanted['key'], 'feedURL': wanted['feed'], 'previous': previous}
        (evidence / 'release.json').write_text(json.dumps(record, indent=2) + '\n', encoding='utf-8')
        check_folder(folder, wanted)
    except BaseException:
        # Created by this call; a rejected image must not stay in a folder that looks ready.
        shutil.rmtree(folder, ignore_errors=True)
        raise
    print(f'GEPRÜFT: Wupsy {wanted["version"]} (Build {wanted["build"]}), {record["size"]} Bytes\n'
          f'SHA-256 {record["sha256"]}\nNoch nicht signiert. Nächster Schritt: sign')


def sign(options, wanted, signer=None):
    """Checks everything again, signs exactly this image, then checks the result."""
    folder, upload = options.folder, options.folder / 'upload'
    need(not (upload / FEED).exists(), 'Dieser Release ist schon signiert.')
    digest, notes = check_folder(folder, wanted)
    record = json.loads((folder / 'nachweise/release.json').read_text(encoding='utf-8'))
    check_previous_is_latest(record['previous'], wanted['repository'])
    signer = signer or keychain_signer(wanted)
    image = upload / wanted['dmg']
    print(f'Signiert wird {image.name}, SHA-256 {digest}\n'
          'macOS fragt nach dem Zugriff auf den Schlüssel, einmal für das DMG und einmal für den Appcast.', flush=True)
    signature = signer(image)
    need(re.fullmatch(r'[A-Za-z0-9+/]{86}==', signature), 'Das Werkzeug hat keine Signatur geliefert.')
    need(sha256(image) == digest, 'Das DMG wurde während der Signierung verändert.')
    valid_signature(wanted['key'], signature, image)
    with tempfile.TemporaryDirectory() as work:
        feed = Path(work) / FEED
        feed.write_bytes(make_feed(wanted, image.stat().st_size, signature, notes))
        # Without Sparkle's own comment, which would rewrite the whole file.
        signer(feed, '--disable-signing-warning')
        check_feed(feed, wanted, image, notes)
        shutil.copyfile(feed, upload / FEED)
    verify(options, wanted)


def verify(options, wanted):
    upload = options.folder / 'upload'
    names = {wanted['dmg'], f'{wanted["dmg"]}.sha256', FEED}
    need({p.name for p in upload.iterdir()} == names, 'Der Ordner upload enthält nicht genau die drei Dateien des Release.')
    digest, notes = check_folder(options.folder, wanted)
    check_feed(upload / FEED, wanted, upload / wanted['dmg'], notes)
    print(f'BESTANDEN: DMG und Appcast für Wupsy {wanted["version"]} (Build {wanted["build"]}) sind geprüft.')
    for name in sorted(names):
        print(f'  {sha256(upload / name)}  {name}  {(upload / name).stat().st_size} Bytes')


def compare(options, wanted):
    verify(options, wanted)
    upload = options.folder / 'upload'
    names = {p.name for p in upload.iterdir()}
    found = {p.name for p in options.downloads.iterdir() if p.name != '.DS_Store'}
    need(found == names, f'Im Download liegen {sorted(found)}, erwartet {sorted(names)}.')
    for name in sorted(names):
        need((options.downloads / name).read_bytes() == (upload / name).read_bytes(), f'Der Download weicht ab: {name}')
    print('BESTANDEN: Die heruntergeladenen Dateien sind bytegleich.')


def published(options, wanted):
    verify(options, wanted)
    upload, tag = options.folder / 'upload', f'v{wanted["version"]}'
    latest = latest_release(wanted['repository'])
    need(latest['tag_name'] == tag and not latest['draft'] and not latest['prerelease'],
         f'Als neuester Release gilt {latest["tag_name"]}, nicht {tag}.')
    names = {p.name for p in upload.iterdir()}
    need({a['name'] for a in latest['assets']} == names, 'Der Release enthält nicht genau die drei Dateien.')
    commit = tag_commit(tag, wanted['repository'])
    need(commit == wanted['commit'], f'Der Tag {tag} zeigt auf {commit}, erwartet {wanted["commit"]}.')
    base = wanted['download'].rsplit('/', 1)[0]
    for name, address in ((FEED, wanted['feed']), *((n, f'{base}/{n}') for n in sorted(names))):
        need(fetch(address) == (upload / name).read_bytes(), f'Öffentlich ausgeliefert wird etwas anderes: {address}')
    print(f'BESTANDEN: {tag} wird öffentlich genau so ausgeliefert, wie er geprüft und signiert wurde.')


def main(arguments):
    parser = argparse.ArgumentParser(usage=__doc__, add_help=False)
    parser.add_argument('command', choices=['prepare', 'sign', 'verify', 'compare', 'published'])
    parser.add_argument('folder', type=Path)
    parser.add_argument('downloads', type=Path, nargs='?')
    for name in ('dmg', 'sha256-datei', 'provenance', 'abnahme', 'previous-dmg', 'notes-de', 'notes-en'):
        parser.add_argument(f'--{name}', type=Path)
    parser.add_argument('--tag')
    options = parser.parse_args(arguments)
    inputs = [options.dmg, options.sha256_datei, options.provenance, options.abnahme, options.previous_dmg,
              options.notes_de, options.notes_en, options.tag]
    if (options.command == 'prepare') != all(inputs) or (options.command != 'prepare' and any(inputs)) \
            or (options.command == 'compare') != (options.downloads is not None):
        parser.error('Angaben fehlen oder passen nicht zum Befehl.')
    options.folder = options.folder.resolve()
    try:
        globals()[options.command](options, expectation())
    except Rejected as error:
        sys.exit(f'ABBRUCH, nicht veröffentlichen: {error}')
    except (OSError, ValueError, KeyError, TypeError, ModuleNotFoundError, subprocess.SubprocessError) as error:
        sys.exit(f'ABBRUCH, Prüfung nicht möglich: {type(error).__name__}: {error}')


if __name__ == '__main__':
    main(sys.argv[1:])
