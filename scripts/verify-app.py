"""Validate the product identity of a built app without launching it.

    verify-app.py <Wupsy.app> <version> <build> [--require-manual] [--allow-update-test] [--development]
    verify-app.py --same <Wupsy.app> <Wupsy.app>      every file, link and mode is equal
    verify-app.py --digest <folder>                   digest for SPARKLE_DIGEST
"""
import base64
import hashlib
import json
import os
import plistlib
import re
import stat
import subprocess
import sys
from pathlib import Path

MANUAL_MANIFEST = 'manual.json'
MANUAL_LANGUAGES = ('de', 'en')
MANUAL_FILE = re.compile(r'^[A-Za-z0-9][A-Za-z0-9._-]*\.md$')
MANUAL_SOURCE = Path(__file__).resolve().parent.parent / 'docs' / 'anleitungen'

UPDATE_SOURCE = Path(__file__).resolve().parent / 'update-settings.json'


SPARKLE = Path('Contents/Frameworks/Sparkle.framework')
SPARKLE_LIBRARY = '@rpath/Sparkle.framework/Versions/B/Sparkle'
# tree_digest of the framework in the official 2.11.2 package (checksum in Package.swift).
SPARKLE_DIGEST = 'a20563b44f79d6488d8a12919ae5a5ff723761f9072a2197b85adbce62cef538'
# The confirmed strict configuration. Any other SU key or value is rejected.
UPDATE_SETTINGS = {
    'SUVerifyUpdateBeforeExtraction': True, 'SURequireSignedFeed': True,
    'SURequireFeedBundleIdentifier': True, 'SUSignedFeedFailureExpirationInterval': 0,
    'SUAllowsKeyRotationBeforeExtraction': False, 'SUEnableAutomaticChecks': False,
    'SUAutomaticallyUpdate': False, 'SUAllowsAutomaticUpdates': False,
    'SUAllowsPackageUpdates': False,
}
RPATHS = re.compile(r'/usr/lib/swift|@loader_path|@executable_path/\.\./Frameworks|'
                    r'/Applications/Xcode[^/]*\.app/Contents/Developer/Toolchains/'
                    r'XcodeDefault\.xctoolchain/usr/lib/swift-[0-9.]+/macosx')
MACH_O = {bytes.fromhex(magic) for magic in
          ('cffaedfe', 'cefaedfe', 'feedfacf', 'feedface', 'cafebabe', 'cafebabf')}


def tree_digest(root):
    """Digest of all names, contents, links and executable bits below a folder."""
    lines = []
    for folder, folders, files in os.walk(root):
        for name in folders + files:
            path = Path(folder) / name
            relative = path.relative_to(root).as_posix()
            mode = path.lstat().st_mode
            if stat.S_ISLNK(mode):
                lines.append(f'link {relative} {os.readlink(path)}')
            elif stat.S_ISDIR(mode):
                lines.append(f'folder {relative}')
            elif stat.S_ISREG(mode):
                content = hashlib.sha256(path.read_bytes()).hexdigest()
                lines.append(f'file {relative} {bool(mode & 0o100)} {content}')
            else:
                raise ValueError(f'Unexpected file type: {path}')
    return hashlib.sha256('\n'.join(sorted(lines)).encode()).hexdigest()


def verify_sparkle(app, info, allow_test, development=False):
    """Only the unchanged official framework, only strict settings, no other native code."""
    frameworks = app / 'Contents/Frameworks'
    if not frameworks.is_dir() or [p.name for p in frameworks.iterdir()] != [SPARKLE.name]:
        raise ValueError('Contents/Frameworks must hold exactly Sparkle.framework')
    if (app / SPARKLE).is_symlink() or tree_digest(app / SPARKLE) != SPARKLE_DIGEST:
        raise ValueError('Sparkle.framework differs from the pinned official release')
    settings = {key: value for key, value in info.items() if key.startswith('SU')}
    key, feed = settings.pop('SUPublicEDKey', None), settings.pop('SUFeedURL', None)
    if {k: (type(v), v) for k, v in settings.items()} != \
            {k: (type(v), v) for k, v in UPDATE_SETTINGS.items()}:
        raise ValueError(f'Unexpected update settings: {settings}')
    if 'NSAppTransportSecurity' in info:
        raise ValueError('App Transport Security must not be relaxed')
    production = json.loads(UPDATE_SOURCE.read_text(encoding='utf-8'))
    # Before the first production key, apps carry neither key nor feed.
    expected = (production['publicKey'], production['feedURL']) if production['publicKey'] else (None, None)
    if development:
        # No updates at all, not even from a test feed.
        if (key, feed) != (None, None):
            raise ValueError('A development build must not contain an update key or feed')
    elif (key, feed) != expected:
        if not allow_test:
            raise ValueError(f'Unexpected update key or feed: {key!r}, {feed!r}')
        if not isinstance(key, str) or len(base64.b64decode(key, validate=True)) != 32 \
                or not isinstance(feed, str) or not feed.startswith('https://localhost:'):
            raise ValueError('Invalid update test configuration')
        print('Update TEST configuration: not for distribution')
    executable = app / 'Contents/MacOS/Wupsy'
    for path in app.rglob('*'):
        if app / SPARKLE in path.parents or path == executable or path.is_symlink() or not path.is_file():
            continue
        with path.open('rb') as source:
            if source.read(4) in MACH_O:
                raise ValueError(f'Unexpected native code: {path}')
    if subprocess.check_output(['xcrun', 'lipo', '-archs', executable], text=True).split() != ['arm64']:
        raise ValueError('Wupsy must be arm64 only')
    commands = subprocess.check_output(['xcrun', 'otool', '-l', executable], text=True)
    libraries = re.findall(r'cmd LC_(?:LOAD|LOAD_WEAK|REEXPORT|LAZY_LOAD|LOAD_UPWARD)_DYLIB\n.*\n\s+name (.+) \(offset', commands)
    if not libraries or [n for n in libraries if not n.startswith(('/usr/lib/', '/System/Library/'))] != [SPARKLE_LIBRARY]:
        raise ValueError(f'Unexpected linked libraries: {libraries}')
    paths = re.findall(r'cmd LC_RPATH\n.*\n\s+path (.+) \(offset', commands)
    if '@executable_path/../Frameworks' not in paths or not all(RPATHS.fullmatch(p) for p in paths):
        raise ValueError(f'Unexpected runtime search paths: {paths}')


def manual_files(manifest):
    """Validate manual.json and return the guide file names it lists."""
    if not isinstance(manifest, dict) or manifest.get('format') != 1:
        raise ValueError('manual.json: unsupported format')
    names = []
    groups = manifest.get('groups')
    if not isinstance(groups, list) or not groups:
        raise ValueError('manual.json: no groups')
    seen = set()
    for group in groups:
        chapters = group.get('chapters') if isinstance(group, dict) else None
        if not isinstance(chapters, list) or not chapters:
            raise ValueError('manual.json: group without chapters')
        for chapter in chapters:
            identifier = chapter.get('id') if isinstance(chapter, dict) else None
            files = chapter.get('files') if isinstance(chapter, dict) else None
            if not isinstance(identifier, str) or identifier in seen:
                raise ValueError(f'manual.json: missing or duplicate chapter id {identifier!r}')
            seen.add(identifier)
            if not isinstance(files, dict) or set(files) != set(MANUAL_LANGUAGES):
                raise ValueError(f'manual.json: chapter {identifier} needs de and en files')
            for name in files.values():
                if not isinstance(name, str) or not MANUAL_FILE.match(name) or '..' in name:
                    raise ValueError(f'manual.json: invalid file name {name!r}')
                names.append(name)
    if len(set(names)) != len(names):
        raise ValueError('manual.json: a file is listed twice')
    return names


def verify_manual(resource_bundle, require, source):
    """Check the guides inside the bundle: real, complete, valid, and current."""
    folders = [p for p in resource_bundle.rglob('Manual') if p.is_dir()]
    if not folders:
        if require:
            raise ValueError('Missing manual resources (Manual folder)')
        return
    if len(folders) != 1:
        raise ValueError('More than one Manual folder in the resource bundle')
    folder = folders[0]
    for path in folder.rglob('*'):
        if path.is_symlink():
            raise ValueError(f'Manual resource is a link, not a real file: {path.name}')
        if path.is_dir():
            raise ValueError(f'Unexpected folder in manual resources: {path.name}')
    manifest_path = folder / MANUAL_MANIFEST
    if not manifest_path.is_file():
        raise ValueError('Missing manual.json in manual resources')
    try:
        listed = manual_files(json.loads(manifest_path.read_text(encoding='utf-8')))
    except json.JSONDecodeError as error:
        raise ValueError(f'manual.json is not valid JSON: {error}')
    present = sorted(p.name for p in folder.iterdir())
    expected = sorted(listed + [MANUAL_MANIFEST])
    if present != expected:
        missing = sorted(set(expected) - set(present))
        unlisted = sorted(set(present) - set(expected))
        raise ValueError(f'Manual resources differ from manual.json: missing {missing}, unlisted {unlisted}')
    for name in listed:
        data = (folder / name).read_bytes()
        if not data.strip():
            raise ValueError(f'Empty manual guide: {name}')
        data.decode('utf-8')
    if require and source is not None:
        if not source.is_dir():
            raise ValueError('Guide source folder not found for comparison')
        source_names = sorted(p.name for p in source.iterdir() if p.is_file() and p.name != '.DS_Store')
        if source_names != present:
            raise ValueError(f'Manual resources are not the guide sources: {source_names} against {present}')
        for name in present:
            if (folder / name).read_bytes() != (source / name).read_bytes():
                raise ValueError(f'Stale manual resource, differs from docs/anleitungen: {name}')


def verify(app, version, build, require_manual=False, manual_source=None, allow_test=False,
           development=False):
    with (app / 'Contents/Info.plist').open('rb') as source:
        info = plistlib.load(source)
    # Only the explicit option accepts the development variant, and then nothing else.
    identifier, app_name = (('com.wirdschonsoftware.wupsydev', 'Wupsy Dev') if development
                            else ('com.wirdschonsoftware.wupsy', 'Wupsy'))
    expected = {
        'CFBundleExecutable': 'Wupsy',
        'CFBundleIdentifier': identifier,
        'CFBundleName': app_name, 'CFBundleDisplayName': app_name,
        'CFBundleDevelopmentRegion': 'en', 'CFBundleLocalizations': ['en', 'de'],
        'CFBundleIconFile': 'Wupsy.icns', 'CFBundlePackageType': 'APPL',
        'CFBundleShortVersionString': version, 'CFBundleVersion': build,
        'LSMinimumSystemVersion': '14.0', 'LSUIElement': True,
        'NSHighResolutionCapable': True,
    }
    for key, value in expected.items():
        if info.get(key) != value:
            raise ValueError(f'Unexpected {key}: {info.get(key)!r}')
    identifiers = {item['UTTypeIdentifier'] for item in info['UTExportedTypeDeclarations']}
    if identifiers != {'com.wirdschonsoftware.wupsy.playlist-entry',
                       'com.wirdschonsoftware.wupsy.library-backup',
                       'com.wirdschonsoftware.wupsy.library-entry'}:
        raise ValueError(f'Unexpected exported types: {identifiers}')
    library_type = next(item for item in info['UTExportedTypeDeclarations']
                        if item['UTTypeIdentifier'] == 'com.wirdschonsoftware.wupsy.library-entry')
    if library_type.get('UTTypeConformsTo') != ['public.data']:
        raise ValueError('Library drag type must conform to public.data')
    executable = app / 'Contents/MacOS/Wupsy'
    if not executable.is_file() or not os.access(executable, os.X_OK):
        raise ValueError('Wupsy executable is missing')
    for name in ['Wupsy.icns', 'WSS_Logo.png', 'LICENSE', 'THIRD-PARTY-NOTICES.md',
                 'BRANDING.md', 'BRANDING.en.md', 'Brand/LICENSE']:
        if not (app / 'Contents/Resources' / name).exists():
            raise ValueError(f'Missing resource: {name}')
    # Bundle.module must resolve inside the distributable app.
    resource_bundle = app / 'Contents/Resources/Wupsy_Wupsy.bundle'
    if not resource_bundle.is_dir():
        raise ValueError('Missing SwiftPM resource bundle')
    for language in ['en', 'de']:
        if not list(resource_bundle.rglob(f'{language}.lproj/Localizable.strings')):
            raise ValueError(f'Missing {language} localization')
    verify_manual(resource_bundle, require_manual, manual_source)
    verify_sparkle(app, info, allow_test, development)
    for path in app.rglob('*'):
        if app / SPARKLE in path.parents:
            continue  # Compared completely above.
        if 'ambient' in path.name.lower() or path.suffix == '.app' or path.name == 'NativeProjects':
            raise ValueError(f'Unexpected product resource: {path}')
        if path.name == '.DS_Store':
            raise ValueError(f'Unexpected Finder metadata: {path}')
    print(f'Verified app: {app_name} {version} ({build})')


if __name__ == '__main__':
    try:
        arguments = [a for a in sys.argv[1:]
                     if a not in ('--require-manual', '--allow-update-test', '--development')]
        required = '--require-manual' in sys.argv
        if arguments[0] == '--digest':
            sys.exit(print(tree_digest(Path(arguments[1]))))
        if arguments[0] == '--same':
            first, second = map(Path, arguments[1:3])
            if tree_digest(first) != tree_digest(second):
                raise ValueError(f'{first} and {second} differ')
            sys.exit(print('Both apps are identical'))
        # --require-manual (used by the build) demands the guides and compares them with docs/anleitungen.
        verify(Path(arguments[0]), arguments[1], arguments[2], required,
               MANUAL_SOURCE if required else None, '--allow-update-test' in sys.argv,
               '--development' in sys.argv)
    except (OSError, ValueError, KeyError, IndexError, subprocess.CalledProcessError) as error:
        sys.exit(f'App verification failed: {error}')
