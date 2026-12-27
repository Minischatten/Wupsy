#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/config.sh"
cd "$ROOT"
# --development: WupsyDev.app with its own identifier, library and settings, without login item
# and updates. An argument on purpose: no variable can turn a release build into this.
VARIANT=()
if [ $# -eq 1 ] && [ "$1" = "--development" ]; then
    VARIANT=(--development)
    APP_PATH="$DIST_DIR/WupsyDev.app"
elif [ $# -ne 0 ]; then
    echo "Usage: $0 [--development]" >&2
    exit 2
fi
if [ -n "${SIGNING_IDENTITY:-}" ]; then
    # Its nested code would have to be signed again in the documented order first.
    echo "Developer ID signing does not support the embedded Sparkle.framework yet. Unset SIGNING_IDENTITY." >&2
    exit 1
fi
if ! SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)" || [ ! -d "$SDK_PATH" ]; then
    echo "Cannot resolve the selected macOS SDK path. Check xcode-select." >&2
    exit 1
fi
if ! SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)" || [[ ! "$SDK_VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
    echo "Cannot resolve the selected macOS SDK version. Check xcode-select." >&2
    exit 1
fi
# Swift's -sdk alone can leave Clang's link step using the deployment target
# as its SDK marker. Supply both versions at link time, never patch the binary.
BUILD_ARGS=(--build-system swiftbuild -c release --arch arm64 --sdk "$SDK_PATH"
    -Xlinker -platform_version -Xlinker macos
    -Xlinker "$MACOS_DEPLOYMENT_TARGET" -Xlinker "$SDK_VERSION"
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks
    "${SWIFTPM_PUBLIC[@]}")
swift build "${BUILD_ARGS[@]}" --jobs "${BUILD_JOBS:-2}"
BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"
# Assemble in a new directory so stale resources cannot enter the signed bundle.
APP_WORK="$(mktemp -d "$DIST_DIR/.wupsy-app.XXXXXX")"
trap 'rm -rf "$APP_WORK"' EXIT
BUNDLE_PATH="$APP_WORK/Wupsy.app"
mkdir -p "$BUNDLE_PATH/Contents/MacOS" "$BUNDLE_PATH/Contents/Resources" "$BUNDLE_PATH/Contents/Frameworks"
cp "$BIN_DIR/Wupsy" "$BUNDLE_PATH/Contents/MacOS/Wupsy"
# The official framework with its links and signatures. verify-app.py compares every
# file with the pinned release; nothing in it is signed again or removed.
# SwiftPM names the artifact folder after the checkout folder.
SPARKLE="$(find "$ROOT/.build/artifacts" -mindepth 2 -maxdepth 2 -path '*/Sparkle' -not -path '*/extract/*' | head -n 1)"
if [ -z "$SPARKLE" ]; then
    echo "SwiftPM did not provide the Sparkle package in .build/artifacts." >&2
    exit 1
fi
ditto "$SPARKLE/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" \
    "$BUNDLE_PATH/Contents/Frameworks/Sparkle.framework"
# SwiftPM compiles the string catalog; copy its actual resource bundle rather
# than catalog sources or an assumed cache path. Removed import templates are
# excluded even when an incremental SwiftPM cache still contains them.
RESOURCE_BUNDLE="$BIN_DIR/Wupsy_Wupsy.bundle"
if [ ! -d "$RESOURCE_BUNDLE" ]; then
    echo "Missing SwiftPM resource bundle: $RESOURCE_BUNDLE" >&2
    exit 1
fi
rsync -a --exclude=.DS_Store --exclude=NativeProjects "$RESOURCE_BUNDLE" "$BUNDLE_PATH/Contents/Resources/"
# Validate the actual bundled executable before signing or replacing the old app.
BINARY="$BUNDLE_PATH/Contents/MacOS/Wupsy"
if [ "$(xcrun lipo -archs "$BINARY")" != "arm64" ]; then
    echo "Expected an arm64 executable: $BINARY" >&2
    exit 1
fi
BUILD_INFO="$(xcrun vtool -show-build "$BINARY")"
if ! awk -v minimum="$MACOS_DEPLOYMENT_TARGET" -v sdk="$SDK_VERSION" '
    function version(v, parts) {
        split(v, parts, ".")
        return sprintf("%d.%d.%d", parts[1], parts[2], parts[3])
    }
    $1 == "cmd" && $2 == "LC_BUILD_VERSION" { commands++ }
    $1 == "platform" && $2 == "MACOS" { platforms++ }
    $1 == "minos" && version($2) == version(minimum) { minimums++ }
    $1 == "sdk" && version($2) == version(sdk) { sdks++ }
    END { exit !(commands == 1 && platforms == 1 && minimums == 1 && sdks == 1) }
' <<< "$BUILD_INFO"; then
    echo "Unexpected Mach-O build version; expected macOS minimum $MACOS_DEPLOYMENT_TARGET / SDK $SDK_VERSION:" >&2
    echo "$BUILD_INFO" >&2
    exit 1
fi
ICON_WORK="$APP_WORK"
swift scripts/make-icon.swift "$ICON_WORK/Wupsy.iconset"
iconutil -c icns "$ICON_WORK/Wupsy.iconset" -o "$BUNDLE_PATH/Contents/Resources/Wupsy.icns"
python3 - "$SPARKLE/LICENSE" THIRD-PARTY-NOTICES.md <<'PY'
import sys
def text(path):
    with open(path, encoding='utf-8') as source:
        return '\n'.join(line.rstrip() for line in source).strip()
if text(sys.argv[1]) not in text(sys.argv[2]):
    sys.exit('THIRD-PARTY-NOTICES.md does not contain the complete license text of the Sparkle package.')
PY
cp LICENSE THIRD-PARTY-NOTICES.md BRANDING.md BRANDING.en.md "$BUNDLE_PATH/Contents/Resources/"
mkdir -p "$BUNDLE_PATH/Contents/Resources/Brand"
cp Brand/LICENSE "$BUNDLE_PATH/Contents/Resources/Brand/LICENSE"
cp Brand/WSS_Logo.png "$BUNDLE_PATH/Contents/Resources/"
cp Brand/Wupsy-MenuBar-Icon-v1.png "$BUNDLE_PATH/Contents/Resources/"
"$ROOT/scripts/app-info-plist.sh" "$BUNDLE_PATH/Contents/Info.plist" ${VARIANT[@]+"${VARIANT[@]}"}
python3 scripts/verify-app.py "$BUNDLE_PATH" "$VERSION" "$BUILD_NUMBER" --require-manual --allow-update-test ${VARIANT[@]+"${VARIANT[@]}"}
# Argument-domain language overrides are process-local; no user preferences or
# application data are written. The verifier exits before normal startup.
"$BINARY" --verify-localization en -AppleLanguages '(en)'
"$BINARY" --verify-localization de -AppleLanguages '(de)'
# System languages that Wupsy does not support resolve to English.
"$BINARY" --verify-localization en -AppleLanguages '(fr-FR, ja-JP)'
# Only the app itself, last. The framework keeps its own ad-hoc signatures.
codesign --force --sign - "$BUNDLE_PATH"
codesign --verify --deep --strict "$BUNDLE_PATH"
if [ -e "$APP_PATH" ] || [ -L "$APP_PATH" ]; then rm -rf "$APP_PATH"; fi
mv "$BUNDLE_PATH" "$APP_PATH"
echo "Built $APP_PATH (version $VERSION, build $BUILD_NUMBER, source $(git rev-parse --short HEAD))"
