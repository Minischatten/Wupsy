#!/bin/bash
# Writes the app's Info.plist to the given path. The release build (build-app.sh)
# and the Launch Services registration of the CI test jobs (register-test-app.sh)
# share it, so the tests see exactly the declarations of the packaged app.
set -euo pipefail
source "$(dirname "$0")/config.sh"
if [ $# -lt 1 ] || [ $# -gt 2 ] || [ -z "$1" ] || { [ $# -eq 2 ] && [ "$2" != "--development" ]; }; then
    echo "Usage: $0 <path of Info.plist> [--development]" >&2
    exit 2
fi
IDENTIFIER="com.wirdschonsoftware.wupsy"
APP_NAME="Wupsy"
if [ "${2:-}" = "--development" ]; then
    if [ -n "${UPDATE_TEST_PUBLIC_KEY:-}${UPDATE_TEST_FEED_URL:-}" ]; then
        echo "--development builds have no updates and take no update test configuration." >&2
        exit 1
    fi
    IDENTIFIER="com.wirdschonsoftware.wupsydev"
    APP_NAME="Wupsy Dev"
fi
# Sparkle's strict settings are always present. Without a key it refuses to start, so
# a missing production configuration can never lead to unverified updates. The production
# key and feed come from update-settings.json as soon as it holds a public key.
SETTINGS="$ROOT/scripts/update-settings.json"
UPDATE_KEY="$(/usr/bin/plutil -extract publicKey raw -o - "$SETTINGS")"
UPDATE_FEED="$(/usr/bin/plutil -extract feedURL raw -o - "$SETTINGS")"
UPDATE_SOURCE=""
# A development build gets neither key nor feed.
if [ -n "$UPDATE_KEY" ] && [ "${2:-}" != "--development" ]; then
    if [[ ! "$UPDATE_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]] || [[ ! "$UPDATE_FEED" =~ ^https://[A-Za-z0-9.:/_-]+$ ]]; then
        echo "Invalid update-settings.json." >&2
        exit 1
    fi
    UPDATE_SOURCE="<key>SUPublicEDKey</key><string>$UPDATE_KEY</string>
<key>SUFeedURL</key><string>$UPDATE_FEED</string>"
fi
# These values are only for isolated tests on this Mac; verify-dmg.py rejects such an app.
if [ -n "${UPDATE_TEST_PUBLIC_KEY:-}${UPDATE_TEST_FEED_URL:-}" ]; then
    if [[ ! "${UPDATE_TEST_PUBLIC_KEY:-}" =~ ^[A-Za-z0-9+/]{43}=$ ]] \
        || [[ ! "${UPDATE_TEST_FEED_URL:-}" =~ ^https://localhost:[0-9]+/[A-Za-z0-9._/-]+$ ]]; then
        echo "UPDATE_TEST_PUBLIC_KEY (Ed25519, Base64) and UPDATE_TEST_FEED_URL (https://localhost:<port>/<file>) are only valid together." >&2
        exit 1
    fi
    UPDATE_SOURCE="<key>SUPublicEDKey</key><string>$UPDATE_TEST_PUBLIC_KEY</string>
<key>SUFeedURL</key><string>$UPDATE_TEST_FEED_URL</string>"
fi
cat > "$1" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Wupsy</string>
<key>CFBundleIdentifier</key><string>$IDENTIFIER</string>
<key>CFBundleName</key><string>$APP_NAME</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>de</string></array>
<key>CFBundleDisplayName</key><string>$APP_NAME</string>
<key>CFBundleIconFile</key><string>Wupsy.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
<key>LSMinimumSystemVersion</key><string>$MACOS_DEPLOYMENT_TARGET</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>SUVerifyUpdateBeforeExtraction</key><true/>
<key>SURequireSignedFeed</key><true/>
<key>SURequireFeedBundleIdentifier</key><true/>
<key>SUSignedFeedFailureExpirationInterval</key><integer>0</integer>
<key>SUAllowsKeyRotationBeforeExtraction</key><false/>
<key>SUEnableAutomaticChecks</key><false/>
<key>SUAutomaticallyUpdate</key><false/>
<key>SUAllowsAutomaticUpdates</key><false/>
<key>SUAllowsPackageUpdates</key><false/>
$UPDATE_SOURCE
<key>UTExportedTypeDeclarations</key><array><dict>
<key>UTTypeIdentifier</key><string>com.wirdschonsoftware.wupsy.playlist-entry</string>
<key>UTTypeDescription</key><string>Wupsy playlist entry</string>
<key>UTTypeConformsTo</key><array><string>public.data</string></array>
</dict><dict>
<key>UTTypeIdentifier</key><string>com.wirdschonsoftware.wupsy.library-entry</string>
<key>UTTypeDescription</key><string>Wupsy library entry</string>
<key>UTTypeConformsTo</key><array><string>public.data</string></array>
</dict><dict>
<key>UTTypeIdentifier</key><string>com.wirdschonsoftware.wupsy.library-backup</string>
<key>UTTypeDescription</key><string>Wupsy Wallpaper Library Backup</string>
<key>UTTypeConformsTo</key><array><string>public.zip-archive</string></array>
<key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>wssbackup</string></array></dict>
</dict></array>
</dict></plist>
PLIST
