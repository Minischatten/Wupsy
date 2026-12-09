#!/bin/bash
# Builds the isolated G2a mask drain prototype app (ARM64). Not part of the product build.
# Usage: bash scripts/build-drain-preview.sh        result: dist/G2a/DrainPreview.app (dist/G2 is never touched)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${DIST_DIR:-$ROOT/dist/G2a}"
mkdir -p "$DIST_DIR"
cd "$ROOT"
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
APP="$DIST_DIR/DrainPreview.app"
WORK="$(mktemp -d "$DIST_DIR/.drain-preview.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/DrainPreview.app/Contents/MacOS"
swiftc -O -swift-version 5 -parse-as-library -module-name DrainPreview \
    -target arm64-apple-macos14.0 -sdk "$SDK_PATH" scripts/drain-preview/*.swift \
    -o "$WORK/DrainPreview.app/Contents/MacOS/DrainPreview"
cat > "$WORK/DrainPreview.app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>DrainPreview</string>
<key>CFBundleIdentifier</key><string>com.wirdschonsoftware.wupsy.drainpreview.g2a</string>
<key>CFBundleName</key><string>Wupsy Drain Preview (G2a)</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0</string>
<key>CFBundleVersion</key><string>0</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>de</string></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$WORK/DrainPreview.app"
rm -rf "$APP"
mv "$WORK/DrainPreview.app" "$APP"
echo "Built $APP"
