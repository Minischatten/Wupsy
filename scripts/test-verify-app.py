"""Counter-checks of verify-app.py: every damaged or relaxed copy must be rejected.

    python3 scripts/test-verify-app.py <Wupsy.app from build-app.sh>

The app itself is never changed; the copies live in a temporary folder.
"""
import json
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path

spec = spec_from_file_location('verify_app', Path(__file__).with_name('verify-app.py'))
verifier = module_from_spec(spec)
spec.loader.exec_module(verifier)
SOURCE = None
KEY = 'A' * 43 + '='
FEED = 'https://localhost:18443/feed.xml'


class VerifyApp(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory(prefix='wupsy-verify-')
        self.app = Path(self.folder.name) / 'Wupsy.app'
        # Clones on APFS, keeps links.
        subprocess.run(['cp', '-Rc', SOURCE, self.app], check=True)
        self.framework = self.app / verifier.SPARKLE
        self.binary = self.app / 'Contents/MacOS/Wupsy'
        with (self.app / 'Contents/Info.plist').open('rb') as source:
            self.info = plistlib.load(source)

    def tearDown(self):
        self.folder.cleanup()

    def verify(self, **options):
        with (self.app / 'Contents/Info.plist').open('wb') as target:
            plistlib.dump(self.info, target)
        verifier.verify(self.app, self.info['CFBundleShortVersionString'],
                        self.info['CFBundleVersion'], **options)

    def rejected(self, message, **options):
        with self.assertRaisesRegex(ValueError, message):
            self.verify(**options)

    def test_unchanged_app_passes(self):
        self.verify()

    def test_missing_or_additional_framework(self):
        shutil.copytree(self.framework, self.framework.with_name('Other.framework'), symlinks=True)
        self.rejected('exactly Sparkle')
        shutil.rmtree(self.framework.with_name('Other.framework'))
        shutil.rmtree(self.framework)
        self.rejected('exactly Sparkle')

    def test_every_kind_of_framework_change(self):
        version = self.framework / 'Versions/B'

        def append():
            with (version / 'Autoupdate').open('ab') as target:
                target.write(b'\0')

        def flatten():
            (self.framework / 'Sparkle').unlink()
            shutil.copy(version / 'Sparkle', self.framework / 'Sparkle')

        changes = {
            'content': append,
            'missing file': lambda: (version / 'Resources/Info.plist').unlink(),
            'additional file': lambda: (version / 'Resources/extra').touch(),
            'link replaced by a copy': flatten,
            'link target': lambda: ((self.framework / 'Updater.app').unlink(),
                                    (self.framework / 'Updater.app').symlink_to('/Applications/Wupsy.app')),
            'executable bit': lambda: os.chmod(version / 'Autoupdate', 0o644),
            'thinned binary': lambda: subprocess.run(
                ['xcrun', 'lipo', version / 'Sparkle', '-thin', 'arm64', '-output', version / 'Sparkle'], check=True),
            'new signature': lambda: subprocess.run(
                ['codesign', '--force', '--sign', '-', version / 'Autoupdate'], check=True, stderr=subprocess.DEVNULL),
        }
        for name, change in changes.items():
            with self.subTest(name):
                shutil.rmtree(self.framework)
                subprocess.run(['cp', '-Rc', Path(SOURCE) / verifier.SPARKLE, self.framework], check=True)
                self.verify()
                change()
                self.rejected('differs from the pinned')

    def test_every_relaxed_or_missing_setting(self):
        for key, value in verifier.UPDATE_SETTINGS.items():
            original = self.info[key]
            for changed in (None, (not value) if isinstance(value, bool) else 60, str(value)):
                with self.subTest(key=key, value=changed):
                    if changed is None:
                        del self.info[key]
                    else:
                        self.info[key] = changed
                    self.rejected('Unexpected update settings')
                    self.info[key] = original
        for key in ('SUEnableDownloaderService', 'SUPublicDSAKeyFile', 'SUEnableJavaScript'):
            with self.subTest(key):
                self.info[key] = True
                self.rejected('Unexpected update settings')
                del self.info[key]
        self.info['NSAppTransportSecurity'] = {'NSAllowsArbitraryLoads': True}
        self.rejected('App Transport Security')

    def test_test_configuration_is_never_distributable(self):
        for values in ({'SUPublicEDKey': KEY}, {'SUFeedURL': FEED}, {'SUPublicEDKey': KEY, 'SUFeedURL': FEED}):
            with self.subTest(values):
                self.info.update(values)
                self.rejected('Unexpected update key or feed')
                for key in values:
                    del self.info[key]
        self.info.update({'SUPublicEDKey': KEY, 'SUFeedURL': FEED})
        self.verify(allow_test=True)
        for key, value in (('SUFeedURL', 'https://example.org/feed.xml'), ('SUPublicEDKey', 'AAAA')):
            with self.subTest(key):
                original, self.info[key] = self.info[key], value
                self.rejected('Invalid update test', allow_test=True)
                self.info[key] = original

    def test_development_variant_only_with_its_option(self):
        self.rejected('Unexpected CFBundleIdentifier', development=True)
        key, feed = self.info.pop('SUPublicEDKey', None), self.info.pop('SUFeedURL', None)
        self.info['CFBundleIdentifier'] = 'com.wirdschonsoftware.wupsydev'
        self.info['CFBundleName'] = self.info['CFBundleDisplayName'] = 'Wupsy Dev'
        self.verify(development=True)
        for options in ({}, {'allow_test': True}):
            with self.subTest(options):
                self.rejected('Unexpected CFBundleIdentifier', **options)
        for changed in ({'SUPublicEDKey': key or KEY, 'SUFeedURL': feed or FEED},
                        {'SUPublicEDKey': KEY, 'SUFeedURL': FEED}):
            with self.subTest(changed):
                self.info.update(changed)
                self.rejected('must not contain an update key', development=True, allow_test=True)
        for name in changed:
            del self.info[name]
        self.info['CFBundleIdentifier'] = 'com.wirdschonsoftware.wupsydev2'
        self.rejected('Unexpected CFBundleIdentifier', development=True)

    def test_only_the_production_key_and_feed(self):
        feed = 'https://github.com/Minischatten/Wupsy/releases/latest/download/appcast.xml'
        source = Path(self.folder.name) / 'settings.json'
        original, verifier.UPDATE_SOURCE = verifier.UPDATE_SOURCE, source
        self.addCleanup(setattr, verifier, 'UPDATE_SOURCE', original)
        source.write_text(json.dumps({'publicKey': KEY, 'feedURL': feed}))
        self.info.pop('SUPublicEDKey', None)
        self.info.pop('SUFeedURL', None)
        self.rejected('Unexpected update key or feed')
        self.info.update({'SUPublicEDKey': KEY, 'SUFeedURL': feed})
        self.verify()
        for key, value in (('SUPublicEDKey', 'B' * 42 + 'A='), ('SUFeedURL', FEED), ('SUFeedURL', feed + 'x')):
            with self.subTest(key, value=value):
                self.info[key] = value
                self.rejected('Unexpected update key or feed')
                self.info.update({'SUPublicEDKey': KEY, 'SUFeedURL': feed})

    def test_native_code_and_nested_apps_elsewhere(self):
        for place in ('Contents/MacOS/helper', 'Contents/Resources/helper'):
            with self.subTest(place):
                shutil.copy('/usr/bin/true', self.app / place)
                self.rejected('Unexpected native code')
                (self.app / place).unlink()
        (self.app / 'Contents/Resources/Updater.app').mkdir()
        self.rejected('Unexpected product resource')

    def test_wupsy_architecture_libraries_and_search_paths(self):
        def tool(*arguments):
            subprocess.run(['xcrun', 'install_name_tool', *arguments, self.binary],
                           check=True, stderr=subprocess.DEVNULL)

        original = self.binary.read_bytes()
        changes = {
            'arm64 only': lambda: shutil.copy('/usr/bin/true', self.binary),
            'search paths: .*private': lambda: tool('-add_rpath', '/private/tmp'),
            'search paths': lambda: tool('-delete_rpath', '@executable_path/../Frameworks'),
            'linked libraries': lambda: tool('-change', verifier.SPARKLE_LIBRARY, '/tmp/Sparkle'),
        }
        for message, change in changes.items():
            with self.subTest(message):
                self.binary.write_bytes(original)
                change()
                self.rejected(message)


if __name__ == '__main__':
    if len(sys.argv) < 2 or not Path(sys.argv[1]).is_dir():
        sys.exit(__doc__)
    SOURCE = str(Path(sys.argv.pop(1)).resolve())
    unittest.main()
