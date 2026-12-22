#!/bin/bash
# Builds the isolated manual renderer preview app (ARM64) from the real renderer sources.
# Usage: bash scripts/build-manual-preview.sh        result: dist/ManualPreview.app
set -euo pipefail
source "$(dirname "$0")/config.sh"
cd "$ROOT"
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
swift build --build-system swiftbuild -c release --arch arm64 --sdk "$SDK_PATH" "${SWIFTPM_PUBLIC[@]}" --jobs "${BUILD_JOBS:-2}"
BIN_DIR="$(swift build --build-system swiftbuild -c release --arch arm64 --sdk "$SDK_PATH" "${SWIFTPM_PUBLIC[@]}" --show-bin-path)"
APP="$DIST_DIR/ManualPreview.app"
WORK="$(mktemp -d "$DIST_DIR/.manual-preview.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/ManualPreview.app/Contents/MacOS" "$WORK/ManualPreview.app/Contents/Resources/ManualFixture"
SOURCES=(Sources/Wupsy/Manual*.swift Sources/Wupsy/WupsyAppearance.swift Sources/Wupsy/Theme.swift
    Sources/Wupsy/Localization.swift Sources/Wupsy/ProductIdentity.swift scripts/manual-preview.swift)
swiftc -O -swift-version 5 -parse-as-library -module-name ManualPreview \
    -target arm64-apple-macos14.0 -sdk "$SDK_PATH" "${SOURCES[@]}" \
    -o "$WORK/ManualPreview.app/Contents/MacOS/ManualPreview"
rsync -a --exclude=.DS_Store "$BIN_DIR/Wupsy_Wupsy.bundle" "$WORK/ManualPreview.app/Contents/Resources/"
cp Tests/WupsyTests/Fixtures/ManualRendering/FIXTURE-*.md "$WORK/ManualPreview.app/Contents/Resources/ManualFixture/"
cat > "$WORK/ManualPreview.app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ManualPreview</string>
<key>CFBundleIdentifier</key><string>com.wirdschonsoftware.wupsy.manualpreview</string>
<key>CFBundleName</key><string>Wupsy Manual Preview</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0</string>
<key>CFBundleVersion</key><string>0</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>de</string></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$WORK/ManualPreview.app"
rm -rf "$APP"
mv "$WORK/ManualPreview.app" "$APP"
echo "Built $APP"
