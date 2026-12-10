#!/bin/bash
# Builds the isolated B2 bubble prototype app (ARM64). Not part of the product build.
# Usage: bash scripts/build-bubble-preview.sh        result: dist/B2/BubblePreview.app
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${DIST_DIR:-$ROOT/dist/B2}"
mkdir -p "$DIST_DIR"
cd "$ROOT"
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
APP="$DIST_DIR/BubblePreview.app"
WORK="$(mktemp -d "$DIST_DIR/.bubble-preview.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/BubblePreview.app/Contents/MacOS"
swiftc -O -swift-version 5 -parse-as-library -module-name BubblePreview \
    -target arm64-apple-macos14.0 -sdk "$SDK_PATH" scripts/bubble-preview/*.swift \
    -o "$WORK/BubblePreview.app/Contents/MacOS/BubblePreview"
cat > "$WORK/BubblePreview.app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>BubblePreview</string>
<key>CFBundleIdentifier</key><string>com.wirdschonsoftware.wupsy.bubblepreview.b2</string>
<key>CFBundleName</key><string>Wupsy Bubble Preview (B2)</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0</string>
<key>CFBundleVersion</key><string>0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$WORK/BubblePreview.app"
rm -rf "$APP"
mv "$WORK/BubblePreview.app" "$APP"
echo "Built $APP"
