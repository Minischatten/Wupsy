"""Validate the product identity of a built app without launching it."""
import json
import os
import plistlib
import re
import sys
from pathlib import Path

MANUAL_MANIFEST = 'manual.json'
MANUAL_LANGUAGES = ('de', 'en')
MANUAL_FILE = re.compile(r'^[A-Za-z0-9][A-Za-z0-9._-]*\.md$')
MANUAL_SOURCE = Path(__file__).resolve().parent.parent / 'docs' / 'anleitungen'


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


def verify(app, version, build, require_manual=False, manual_source=None):
    with (app / 'Contents/Info.plist').open('rb') as source:
        info = plistlib.load(source)
    expected = {
        'CFBundleExecutable': 'Wupsy',
        'CFBundleIdentifier': 'com.wirdschonsoftware.wupsy',
        'CFBundleName': 'Wupsy', 'CFBundleDisplayName': 'Wupsy',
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
    for path in app.rglob('*'):
        if 'ambient' in path.name.lower() or path.suffix == '.app' or path.name == 'NativeProjects':
            raise ValueError(f'Unexpected product resource: {path}')
        if path.name == '.DS_Store':
            raise ValueError(f'Unexpected Finder metadata: {path}')
    print(f'Verified app: Wupsy {version} ({build})')


if __name__ == '__main__':
    try:
        arguments = [a for a in sys.argv[1:] if a != '--require-manual']
        required = len(arguments) != len(sys.argv) - 1
        # --require-manual (used by the build) demands the guides and compares them with docs/anleitungen.
        verify(Path(arguments[0]), arguments[1], arguments[2], required,
               MANUAL_SOURCE if required else None)
    except (OSError, ValueError, KeyError, IndexError) as error:
        sys.exit(f'App verification failed: {error}')
