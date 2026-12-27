#!/usr/bin/env python3
"""Run the editor list regression in an isolated copy of the Release app."""
import argparse
import copy
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / 'scripts'))
from check_data import CheckRun, Refused  # noqa: E402

# Fixed: settings land in the real preferences folder in spite of the disposable home, and a
# new identifier per run left files there. Never the one of Wupsy or of its development build.
DOMAIN = 'com.wirdschonsoftware.wupsy.listtest'


def fixture(folder, linked):
    scene = json.loads((HERE / 'scene.json').read_text())
    names, templates, paths = (scene.pop(key) for key in ('names', 'templates', 'paths'))
    scene['title'] = 'T10b ' + folder.name
    scene['layers'] = []
    for index, name in enumerate(names):
        kind = name.split()[0]
        template = 'musicNotes' if kind == 'notes' else kind
        layer = copy.deepcopy(templates[template if index < 38 else 'free'])
        layer['name'] = name
        if index < 38:
            layer.get('source', layer)['path'] = paths[0 if linked or index == 0 else 1]
            if linked:
                layer['pathLink'] = '9788C2B5-C0E0-429C-B126-16F69B6574DC'
        scene['layers'].append(layer)
    folder.mkdir()
    (folder / 'scene.wss.json').write_text(json.dumps(scene))


def replace(path, old, new):
    text = path.read_text()
    if text.count(old) != 1:
        raise RuntimeError(f'Unexpected integration point in {path}: {old}')
    path.write_text(text.replace(old, new))


def build(source, work):
    # No test entry point in the shipping app. Only the copy gets the launch hook.
    for name in ('Sources', 'docs/anleitungen'):
        shutil.copytree(source / name, work / name, symlinks=True)
    shutil.copy(source / 'Package.swift', work)
    # Package.swift names the test targets, although nothing of them is built here.
    shutil.copytree(source / 'Tests/WupsyTestStart', work / 'Tests/WupsyTestStart')
    (work / 'Tests/WupsyTests/Fixtures').mkdir(parents=True)
    (work / 'Tests/WupsyTests/Unused.swift').touch()
    target = work / 'Sources/Wupsy'
    replace(target / 'ProductIdentity.swift', '"com.wirdschonsoftware.wupsy"', f'"{DOMAIN}"')
    # Every start begins without settings of an earlier one.
    replace(target / 'WupsyStartup.swift', 'let context = try WupsyLaunchContext.current()',
            f'UserDefaults.standard.removePersistentDomain(forName: "{DOMAIN}")\n'
            '            let context = try WupsyLaunchContext.current()')
    replace(target / 'WupsyAppearance.swift', 'self.defaults = defaults',
            'self.defaults = defaults\n        defaults.set(Int(ProcessInfo.processInfo.environment["LIST_SCALE"]!)!, forKey: Self.key)')
    app = target / 'App.swift'
    replace(app, 'static weak var editorCoordinator:', 'static weak var listLibrary: Library?\n    static weak var editorCoordinator:')
    replace(app, '_library = StateObject', 'WupsyDelegate.listLibrary = library\n        _library = StateObject')
    replace(app, 'Self.updateCoordinator?.start()', 'Task { await EditorListCheck.run() }')
    shutil.copy(HERE / 'EditorListCheck.swift', target)
    sdk = subprocess.check_output(['xcrun', '--sdk', 'macosx', '--show-sdk-path'], text=True).strip()
    version = subprocess.check_output(['xcrun', '--sdk', 'macosx', '--show-sdk-version'], text=True).strip()
    flags = ['swift', 'build', '--build-system', 'swiftbuild', '-c', 'release', '--arch', 'arm64', '--sdk', sdk,
             '--disable-keychain', '--disable-netrc']
    for arg in ('-platform_version', 'macos', '14.0', version, '-rpath', '@executable_path/../Frameworks'):
        flags.extend(['-Xlinker', arg])
    # SwiftPM puts lock files named after the folder into TMPDIR.
    (work / 'tmp').mkdir()
    env = dict(os.environ, TMPDIR=str(work / 'tmp'))
    subprocess.run(flags + ['--jobs', '4'], cwd=work, env=env, check=True)
    binary = Path(subprocess.check_output(flags + ['--show-bin-path'], cwd=work, env=env, text=True).strip())
    bundle = work / 'ListTest.app'
    contents = bundle / 'Contents'
    (contents / 'MacOS').mkdir(parents=True)
    executable = contents / 'MacOS/Wupsy'
    shutil.copy(binary / 'Wupsy', executable)
    shutil.copytree(binary / 'Wupsy_Wupsy.bundle', contents / 'Resources/Wupsy_Wupsy.bundle')
    framework = next((work / '.build/artifacts').glob('*/Sparkle/Sparkle.xcframework/*/Sparkle.framework'))
    shutil.copytree(framework, contents / 'Frameworks/Sparkle.framework', symlinks=True)
    info = contents / 'Info.plist'
    subprocess.run(['bash', ROOT / 'scripts/app-info-plist.sh', info], check=True)
    metadata = plistlib.loads(info.read_bytes())
    metadata['CFBundleIdentifier'] = DOMAIN
    info.write_bytes(plistlib.dumps(metadata))
    subprocess.run(['codesign', '--force', '--sign', '-', bundle], check=True)
    subprocess.run(['xcrun', 'vtool', '-show-build', executable], check=True)
    return executable


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, default=ROOT)
    parser.add_argument('--extended', action='store_true')
    args = parser.parse_args()
    try:
        # The settings are shared by all runs: the lock of the run refuses a second one.
        with CheckRun([DOMAIN]) as run:
            check(args, run)
    except Refused as error:
        raise SystemExit(f'Refused: {error}')


def check(args, run):
    work = Path(run.folder)
    fixture(work / '40-U', False)
    fixture(work / '40-L', True)
    executable = build(args.source, work)
    for language, scale in [('de', 150)] + ([('en', 150), ('de', 125), ('en', 100)] if args.extended else []):
        home = work / f'Home-{language}-{scale}'
        for folder in ('Application Support', 'Caches', 'Preferences'):
            (home / 'Library' / folder).mkdir(parents=True)
        env = dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home),
                   LIST_SCALE=str(scale), LIST_EXTENDED=str(int(args.extended)))
        result = run.call([executable, '-AppleLanguages', f'({language})'], env=env,
                          timeout=100, stdout=subprocess.PIPE, text=True)
        print(result.stdout, end='')
        if result.returncode:
            raise SystemExit(result.returncode)
        verify_output(result.stdout, language, args.extended)


def verify_output(output, language, extended):
    # A resize after launch alone can hide a regression in the initial layout.
    expected = 4 if extended else 2
    frames = re.findall(r'^INITIAL .*?, .*?, ([\d.]+), ([\d.]+)\)', output, re.M)
    cases = [line for line in output.splitlines() if line.startswith('CASE ')]
    if (len(frames) != expected or len(cases) != expected
            or any(abs(float(w) - 1997) > 1 or abs(float(h) - 666) > 1 for w, h in frames)
            or any(f'"{language}"' not in line for line in cases)
            or 'LIST RESULT failures 0' not in output.splitlines()):
        raise RuntimeError('Unexpected initial frame, localization or incomplete run')


if __name__ == '__main__':
    main()
