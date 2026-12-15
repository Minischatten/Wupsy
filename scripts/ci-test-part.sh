#!/bin/bash
# One of the two disjoint test parts of the macOS workflow, after the test build.
#   ci-test-part.sh select <1|2> <dir>  lists the suite, writes the selection
#   ci-test-part.sh run <1|2> <dir>     runs exactly that part
# Part 1 is every test whose identity (Module.Class/method) matches TEST_PART_1,
# part 2 every other test; together they cover the suite once. The release gate
# compares the selections of both jobs. TEST_OPTIONS holds the compiler options
# of the test build. See CONTRIBUTING.md.
set -euo pipefail
usage() {
    echo "Usage: $0 select|run 1|2 <dir>" >&2
    exit 2
}
[ $# -eq 3 ] || usage
MODE="$1" PART="$2" DIR="$3"
case "$PART" in 1 | 2) ;; *) usage ;; esac
: "${TEST_PART_1:?TEST_PART_1 is not set}"
: "${TEST_OPTIONS:?TEST_OPTIONS is not set}"
cd "$(dirname "$0")/.."
read -r -a OPTIONS <<< "$TEST_OPTIONS"
case "$MODE" in
select)
    COMMIT="$(git rev-parse HEAD)"
    if [ -n "${GITHUB_SHA:-}" ] && [ "$GITHUB_SHA" != "$COMMIT" ]; then
        echo "::error::Checked out $COMMIT, but the run is for $GITHUB_SHA."
        exit 1
    fi
    mkdir -p "$DIR"
    rm -f "$DIR/all.txt" "$DIR/part.txt" "$DIR/source.txt"
    swift test list --skip-build "${OPTIONS[@]}" | grep '^WupsyTests\.' | LC_ALL=C sort > "$DIR/all.txt"
    if [ "$PART" = 1 ]; then
        { grep -E "$TEST_PART_1" "$DIR/all.txt" || true; } > "$DIR/part.txt"
    else
        { grep -vE "$TEST_PART_1" "$DIR/all.txt" || true; } > "$DIR/part.txt"
    fi
    TOTAL=$(wc -l < "$DIR/all.txt" | tr -d ' ')
    SELECTED=$(wc -l < "$DIR/part.txt" | tr -d ' ')
    printf 'commit=%s\npart=%s\npattern=%s\noptions=%s\ntotal=%s\nselected=%s\n' \
        "$COMMIT" "$PART" "$TEST_PART_1" "$TEST_OPTIONS" "$TOTAL" "$SELECTED" > "$DIR/source.txt"
    echo "Commit $COMMIT. Tests: $TOTAL, part $PART: $SELECTED"
    # Neither part may be empty, or a wrong pattern would pass silently.
    if [ "$SELECTED" -eq 0 ] || [ "$SELECTED" -eq "$TOTAL" ]; then
        echo "::error::The pattern for part 1 selects no or all tests."
        exit 1
    fi
    if [ -n "$(uniq -d "$DIR/all.txt")" ]; then
        echo "::error::The test list names a test twice."
        exit 1
    fi
    ;;
run)
    EXPECTED=$(wc -l < "$DIR/part.txt" | tr -d ' ')
    if [ "$PART" = 1 ]; then SELECT=(--filter "$TEST_PART_1"); else SELECT=(--skip "$TEST_PART_1"); fi
    set +e
    "$(dirname "$0")/ci-resource-log.sh" run "tests-part-$PART" -- \
        swift test --skip-build "${OPTIONS[@]}" "${SELECT[@]}" 2>&1 | tee "$DIR/output.log"
    STATUS=${PIPESTATUS[0]}
    set -e
    # XCTest reports the number of tests that ran, skipped ones included.
    RAN=$(awk '/^Test Suite .Selected tests. (passed|failed) at/ { getline; if (match($0, /Executed [0-9]+ test/)) { split(substr($0, RSTART, RLENGTH), w, " "); n = w[2] } } END { print n }' "$DIR/output.log")
    echo "Part $PART: exit status $STATUS, ${RAN:-no} of $EXPECTED selected tests reported as run"
    if [ "$STATUS" -ne 0 ]; then exit "$STATUS"; fi
    if [ "$RAN" != "$EXPECTED" ]; then
        echo "::error::Part $PART ran ${RAN:-no} tests, but selects $EXPECTED."
        exit 1
    fi
    ;;
*) usage ;;
esac
