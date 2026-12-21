#!/bin/bash
# Release gate of the macOS workflow. A release needs a run whose three jobs
# (package, test part 1, test part 2) all succeeded for the same commit; this
# script decides that from inside the run.
#   ci-release-gate.sh record
#       package job: checks the DMG checksum and writes the provenance file
#       dist/Wupsy-<version>.provenance next to the DMG
#   ci-release-gate.sh check <artifact dir> <selection dir>
#       gate job: PACKAGE_RESULT and TESTS_RESULT are the job results; the
#       directories hold the downloaded Wupsy-development artifact and the
#       test-selection-part-1/-2 artifacts
# Exit status 0 only if everything holds; 1 otherwise; 2 on a wrong call.
set -uo pipefail
cd "$(dirname "$0")/.."
VERSION="$(cat VERSION)"
DMG="Wupsy-$VERSION.dmg"
PROVENANCE="Wupsy-$VERSION.provenance"
usage() {
    echo "Usage: $0 record | check <artifact dir> <selection dir>" >&2
    exit 2
}
failures=0
fail() {
    echo "::error::$*"
    failures=$((failures + 1))
}
field() { sed -n "s/^$1=//p" "$2" 2>/dev/null | head -n 1; }

case "${1:-}" in
record)
    [ $# -eq 1 ] || usage
    set -e
    source scripts/config.sh
    : "${GITHUB_SHA:?GITHUB_SHA is not set}"
    COMMIT="$(git rev-parse HEAD)"
    if [ "$COMMIT" != "$GITHUB_SHA" ]; then
        echo "::error::Built $COMMIT, but the run is for $GITHUB_SHA."
        exit 1
    fi
    cd "$DIST_DIR"
    shasum -a 256 -c "$DMG.sha256" || { echo "::error::The DMG does not match its checksum."; exit 1; }
    SUM="$(cut -d ' ' -f 1 "$DMG.sha256")"
    printf '%s\n' "commit=$COMMIT" "ref=${GITHUB_REF:-}" "repository=${GITHUB_REPOSITORY:-}" \
        "run_id=${GITHUB_RUN_ID:-}" "run_attempt=${GITHUB_RUN_ATTEMPT:-}" \
        "version=$VERSION" "build=$BUILD_NUMBER" "dmg=$DMG" "sha256=$SUM" > "$PROVENANCE"
    cat "$PROVENANCE"
    ;;
check)
    [ $# -eq 3 ] || usage
    ARTIFACT="$2" SELECTION="$3"
    EXPECTED="${GITHUB_SHA:?GITHUB_SHA is not set}"
    echo "Commit $EXPECTED, run ${GITHUB_RUN_ID:-?} attempt ${GITHUB_RUN_ATTEMPT:-?}"
    # 1. Every job of this run succeeded.
    [ "${PACKAGE_RESULT:-}" = success ] || fail "Package job: ${PACKAGE_RESULT:-unknown}"
    [ "${TESTS_RESULT:-}" = success ] || fail "Test jobs: ${TESTS_RESULT:-unknown}"
    # 2. The artifact holds exactly the checked DMG, its checksum and provenance,
    #    built from this commit in this run.
    if [ ! -d "$ARTIFACT" ]; then
        fail "The Wupsy-development artifact is missing."
    else
        FOUND="$(cd "$ARTIFACT" && find . -mindepth 1 | sed 's|^\./||' | LC_ALL=C sort | tr '\n' ' ')"
        WANTED="$(printf '%s\n' "$DMG" "$DMG.sha256" "$PROVENANCE" | LC_ALL=C sort | tr '\n' ' ')"
        [ "$FOUND" = "$WANTED" ] || fail "Artifact content is '$FOUND', expected '$WANTED'."
        if [ -f "$ARTIFACT/$DMG" ] && [ -f "$ARTIFACT/$DMG.sha256" ]; then
            (cd "$ARTIFACT" && shasum -a 256 -c "$DMG.sha256") || fail "The DMG does not match its checksum."
        fi
        P="$ARTIFACT/$PROVENANCE"
        if [ -f "$P" ]; then
            [ "$(field commit "$P")" = "$EXPECTED" ] || fail "The DMG was built from $(field commit "$P"), not $EXPECTED."
            [ "$(field run_id "$P")" = "${GITHUB_RUN_ID:-}" ] || fail "The DMG comes from run $(field run_id "$P"), not this run."
            [ "$(field version "$P")" = "$VERSION" ] || fail "Provenance version $(field version "$P") differs from $VERSION."
            [ "$(field dmg "$P")" = "$DMG" ] || fail "Provenance names $(field dmg "$P"), not $DMG."
            if [ -f "$ARTIFACT/$DMG.sha256" ]; then
                [ "$(field sha256 "$P")" = "$(cut -d ' ' -f 1 "$ARTIFACT/$DMG.sha256")" ] ||
                    fail "Provenance checksum differs from the checksum file."
            fi
            echo "Artifact: $DMG, build $(field build "$P"), run attempt $(field run_attempt "$P")"
        fi
    fi
    # 3. Keep reporting missing files even if one of the downloads failed.
    for part in 1 2; do
        D="$SELECTION/test-selection-part-$part"
        for f in all.txt part.txt source.txt; do
            [ -f "$D/$f" ] || fail "Selection of part $part lacks $f."
        done
    done
    [ "${PART1_DOWNLOAD:-}" = success ] || fail "Selection download 1 failed."
    [ "${PART2_DOWNLOAD:-}" = success ] || fail "Selection download 2 failed."
    if inventory=$(python3 scripts/ci-inventory.py gate "$SELECTION" 2>&1); then
        echo "$inventory"
        if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
            printf '%s\n\n' "$inventory" >> "$GITHUB_STEP_SUMMARY"
        fi
    else
        fail "Inventory check failed: $inventory"
    fi
    if [ "$failures" -eq 0 ]; then
        echo "Release gate passed: package and both test parts succeeded for $EXPECTED in this run."
    else
        echo "Release gate failed ($failures findings). This run does not qualify for a release."
    fi
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
        if [ "$failures" -eq 0 ]; then
            echo "Release gate passed for \`$EXPECTED\` (package: success, tests: success)." >> "$GITHUB_STEP_SUMMARY"
        else
            echo "Release gate failed for \`$EXPECTED\` (package: ${PACKAGE_RESULT:-?}, tests: ${TESTS_RESULT:-?}, $failures findings)." >> "$GITHUB_STEP_SUMMARY"
        fi
    fi
    [ "$failures" -eq 0 ]
    exit $?
    ;;
*) usage ;;
esac
