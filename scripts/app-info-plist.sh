#!/bin/bash
# Writes the app's Info.plist to the given path. The release build (build-app.sh)
# and the Launch Services registration of the CI test jobs (register-test-app.sh)
# share it, so the tests see exactly the declarations of the packaged app.
set -euo pipefail
source "$(dirname "$0")/config.sh"
if [ $# -ne 1 ] || [ -z "$1" ]; then
    echo "Usage: $0 <path of Info.plist>" >&2
    exit 2
fi
cat > "$1" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Wupsy</string>
<key>CFBundleIdentifier</key><string>com.wirdschonsoftware.wupsy</string>
<key>CFBundleName</key><string>Wupsy</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>de</string></array>
<key>CFBundleDisplayName</key><string>Wupsy</string>
<key>CFBundleIconFile</key><string>Wupsy.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
<key>LSMinimumSystemVersion</key><string>$MACOS_DEPLOYMENT_TARGET</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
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
