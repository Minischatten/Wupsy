#!/bin/bash
# Checks of the built app and isolated start in the macOS 15 artifact check
# (.github/workflows/macos15-compat.yml). Never part of the release gate.
#
#   ci-compat-app.sh check <Wupsy.app>            independent checks of the built bundle; expected
#                                                 version and build come from EXPECT_VERSION and
#                                                 EXPECT_BUILD (the artifact's provenance), the
#                                                 deployment target from scripts/config.sh
#   ci-compat-app.sh smoke <Wupsy.app> <workdir>  isolated benchmark-mode start
#
# The start is the isolated benchmark launch of CONTRIBUTING.md with an empty synthetic
# library (`--benchmark --isolated-benchmark <UUID>`). It proves that the program loads
# under this macOS (no missing library or symbol), reaches the isolated initialization
# (the "Benchmark:" line of IsolatedBenchmark.prepare) and keeps running. It is NOT an
# interactive start of the app: no menu bar check, no wallpaper, no window, no rendering.
# Results go to $COMPAT_DIR/smoke-result.txt; a controlled quit through an Apple event
# is reported separately from the fallback to SIGTERM, and the fallback is not a pass.
set -uo pipefail
cd "$(dirname "$0")/.."
source scripts/config.sh
DIR="${COMPAT_DIR:-${RUNNER_TEMP:-/tmp}/compat}"
mkdir -p "$DIR"

check() {
    local app="$1" bin="$1/Contents/MacOS/Wupsy" plist="$1/Contents/Info.plist" failed=0
    [ -x "$bin" ] && [ -f "$plist" ] || { echo "::error::$app is not an app bundle with Contents/MacOS/Wupsy and Info.plist."; return 1; }
    echo "archs: $(xcrun lipo -archs "$bin")"
    xcrun vtool -show-build "$bin"
    [ "$(xcrun lipo -archs "$bin")" = "arm64" ] || { echo "::error::Not an arm64-only executable."; failed=1; }
    # The SDK is the one the app was built with, not the one of this runner.
    local app_sdk
    app_sdk=$(xcrun vtool -show-build "$bin" | awk '$1 == "sdk" { print $2; exit }')
    echo "app_sdk=$app_sdk" > "$DIR/app-info.txt"
    if ! xcrun vtool -show-build "$bin" | awk -v min="$MACOS_DEPLOYMENT_TARGET" '
        $1 == "platform" && $2 == "MACOS" { p++ }
        $1 == "minos" && ($2 == min || $2 == min ".0") { m++ }
        $1 == "sdk" && $2 ~ /^[0-9]+(\.[0-9]+)*$/ { s++ }
        END { exit !(p == 1 && m == 1 && s == 1) }'; then
        echo "::error::Mach-O build version is not exactly one macOS platform with minos $MACOS_DEPLOYMENT_TARGET and an SDK."
        failed=1
    fi
    local minimum version build
    minimum=$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$plist")
    version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")
    build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")
    echo "Info.plist: LSMinimumSystemVersion=$minimum version=$version build=$build"
    [ "$minimum" = "$MACOS_DEPLOYMENT_TARGET" ] || { echo "::error::LSMinimumSystemVersion differs from $MACOS_DEPLOYMENT_TARGET."; failed=1; }
    [ "$version" = "${EXPECT_VERSION:-$VERSION}" ] || { echo "::error::Version differs from the expected ${EXPECT_VERSION:-$VERSION}."; failed=1; }
    [ "$build" = "${EXPECT_BUILD:-$BUILD_NUMBER}" ] || { echo "::error::Build number differs from the expected ${EXPECT_BUILD:-$BUILD_NUMBER}."; failed=1; }
    echo "app_version=$version" >> "$DIR/app-info.txt"
    echo "app_build=$build" >> "$DIR/app-info.txt"
    echo "app_minos=$MACOS_DEPLOYMENT_TARGET" >> "$DIR/app-info.txt"
    local signature
    signature=$(codesign -dv --verbose=2 "$app" 2>&1)
    echo "$signature" | grep -E "^(Identifier|Signature|CodeDirectory|Format)" || true
    echo "$signature" | grep -q "^Signature=adhoc" || { echo "::error::The signature is not ad hoc."; failed=1; }
    codesign --verify --deep --strict "$app" || { echo "::error::codesign verification failed."; failed=1; }
    # Embedded framework, update settings, linked libraries and search paths.
    python3 scripts/verify-app.py "$app" "$version" "$build" || { echo "::error::Unexpected bundle content."; failed=1; }
    echo "linked libraries:"
    xcrun otool -L "$bin" | sed 1d | sed 's/ (compat.*//'
    xcrun nm -m "$bin" 2>/dev/null | grep "weak external" | sed 's/^ *//' | cut -c1-160 || true
    return "$failed"
}

wait_for() {
    # $1 seconds, rest: command that succeeds when the wait is over.
    local seconds="$1" i=0
    shift
    while [ "$i" -lt "$((seconds * 2))" ]; do
        "$@" && return 0
        sleep 0.5
        i=$((i + 1))
    done
    return 1
}

smoke() {
    local source_app="$1" work="$2"
    local id domain app run result="$DIR/smoke-result.txt"
    id=$(uuidgen | tr 'a-f' 'A-F')
    domain="com.wirdschonsoftware.wupsy.benchmark.$id"
    rm -rf "$work"
    mkdir -p "$work"
    app="$work/Wupsy.app"
    run="$work/BenchmarkRuns/$id"
    ditto "$source_app" "$app" || return 1
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $domain.host" "$app/Contents/Info.plist" || return 1
    codesign --force --sign - "$app" || return 1
    mkdir -p "$run/Home/Library/Preferences" "$run/Home/Library/Application Support" "$run/Home/Library/Caches"
    printf '[]' > "$run/Wupsy-benchmark-no-library.json"
    printf '{"version":1,"definitions":[]}' > "$run/Wupsy-benchmark-playlists.json"
    printf '{"manuallyPaused":true}' > "$run/initial.json"
    : > "$result"
    {
        echo "kind=isolated benchmark-mode start with an empty synthetic library (not an interactive app start)"
        echo "run_id=$id"
        echo "kind_not_verified=menu bar, wallpaper rendering, windows, interactive use"
    } >> "$result"

    local before after
    before=$(ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -c '^Wupsy' || true)
    HOME="$run/Home" CFFIXED_USER_HOME="$run/Home" WUPSY_BENCHMARK_DOMAIN="$domain" \
        "$app/Contents/MacOS/Wupsy" --benchmark --isolated-benchmark "$id" \
        > "$DIR/smoke-stdout.log" 2> "$DIR/smoke-stderr.log" &
    local pid=$!
    echo "pid=$pid" >> "$result"

    started() { grep -q '^Benchmark: ' "$DIR/smoke-stderr.log" 2>/dev/null; }
    gone() { ! kill -0 "$pid" 2>/dev/null; }
    # Ends early when the process is gone: a failed load never waits the full time.
    wait_for 90 bash -c "grep -q '^Benchmark: ' '$DIR/smoke-stderr.log' 2>/dev/null || ! kill -0 $pid 2>/dev/null"
    if ! started; then
        echo "initialization_reached=no" >> "$result"
        if gone; then
            wait "$pid" 2>/dev/null
            echo "process=exited early with status $?" >> "$result"
        else
            echo "process=running but silent for 90 s" >> "$result"
            kill -TERM "$pid" 2>/dev/null
            wait_for 10 gone || kill -KILL "$pid" 2>/dev/null
        fi
        echo "---- stderr ----"; cat "$DIR/smoke-stderr.log"
        if grep -qE "Library not loaded|Symbol not found|dyld" "$DIR/smoke-stderr.log"; then
            echo "load_problem=dynamic linker message in stderr (missing library or symbol)" >> "$result"
        fi
        echo "::error::The isolated start did not reach its initialization."
        return 1
    fi
    echo "initialization_reached=yes (Benchmark: line on stderr)" >> "$result"
    # Keep observing: a crash right after initialization must be seen.
    sleep 15
    if gone; then
        wait "$pid" 2>/dev/null
        echo "alive_after_15s=no (exit status $?)" >> "$result"
        echo "---- stderr ----"; cat "$DIR/smoke-stderr.log"
        echo "::error::The program ended within 15 s after its initialization."
        return 1
    fi
    echo "alive_after_15s=yes" >> "$result"
    echo "rss_kib=$(ps -o rss= -p "$pid" | tr -d ' ')" >> "$result"

    local quit=fallback
    # osascript runs in the background: a pending permission prompt must not block the job.
    osascript -e "tell application id \"$domain.host\" to quit" > "$DIR/smoke-quit.log" 2>&1 &
    local quitter=$!
    if wait_for 20 gone; then quit=apple-event; fi
    kill "$quitter" 2>/dev/null
    wait "$quitter" 2>/dev/null
    if [ "$quit" = fallback ]; then
        kill -TERM "$pid" 2>/dev/null
        if ! wait_for 10 gone; then
            kill -KILL "$pid" 2>/dev/null
            echo "quit=not ended: SIGKILL needed" >> "$result"
            echo "::error::The program did not end after quit and SIGTERM."
            return 1
        fi
        echo "quit=SIGTERM fallback (controlled quit NOT verified; see smoke-quit.log)" >> "$result"
        echo "::warning::Controlled quit is not verified: the Apple event did not end the program, SIGTERM did."
    else
        echo "quit=controlled (Apple event quit ended the program)" >> "$result"
    fi
    wait "$pid" 2>/dev/null
    after=$(ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -c '^Wupsy' || true)
    echo "new_crash_reports=$((after - before))" >> "$result"
    [ "$after" -le "$before" ] || { echo "::error::A crash report was written."; return 1; }
    echo "---- stderr ----"; cat "$DIR/smoke-stderr.log"
    echo "---- result ----"; cat "$result"
    return 0
}

case "${1:-}" in
    check) check "${2:?app}" ;;
    smoke) smoke "${2:?app}" "${3:?workdir}" ;;
    *) echo "usage: ci-compat-app.sh check <app> | smoke <app> <workdir>" >&2; exit 2 ;;
esac
