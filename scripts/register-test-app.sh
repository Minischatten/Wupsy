#!/bin/bash
# CI test jobs only. SwiftPM tests run outside an app bundle and find the app's
# document and drag types only through Launch Services. This registers a bundle
# that holds nothing but the Info.plist of the release build (app-info-plist.sh),
# so a test job needs no release build of its own. It is never packaged.
set -euo pipefail
source "$(dirname "$0")/config.sh"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
STAGE="$DIST_DIR/test-registration"
BUNDLE="$STAGE/Wupsy.app"
rm -rf "$STAGE"
mkdir -p "$BUNDLE/Contents"
"$ROOT/scripts/app-info-plist.sh" "$BUNDLE/Contents/Info.plist"
"$LSREGISTER" -f "$BUNDLE"
# Fail here, not in scattered tests, if the declarations are not visible.
swift "$ROOT/scripts/check-app-types.swift" "$BUNDLE/Contents/Info.plist"
echo "Registered the declarations of $BUNDLE (version $VERSION, build $BUILD_NUMBER)"
