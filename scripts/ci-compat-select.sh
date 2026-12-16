#!/bin/bash
# Test selection of the representative scope of the macOS 15 compatibility
# workflow (never part of the release gate).
#   ci-compat-select.sh select <dir>   lists the suite and writes the selection
#   ci-compat-select.sh run <dir>      runs exactly that selection
# The classes come from scripts/ci-compat-classes.txt. A class without any test, an
# empty selection or a run that reports another number of tests fails the job.
# TEST_OPTIONS holds the compiler options of the test build. See CONTRIBUTING.md.
set -euo pipefail
usage() {
    echo "Usage: $0 select|run <dir>" >&2
    exit 2
}
[ $# -eq 2 ] || usage
MODE="$1" DIR="$2"
: "${TEST_OPTIONS:?TEST_OPTIONS is not set}"
cd "$(dirname "$0")/.."
read -r -a OPTIONS <<< "$TEST_OPTIONS"
CLASSES_FILE="${COMPAT_CLASSES_FILE:-scripts/ci-compat-classes.txt}"
CLASSES=$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$CLASSES_FILE" | grep -v '^$' || true)
[ -n "$CLASSES" ] || { echo "::error::$CLASSES_FILE names no class."; exit 1; }
if [ -n "$(printf '%s\n' "$CLASSES" | sort | uniq -d)" ]; then
    echo "::error::$CLASSES_FILE names a class twice."
    exit 1
fi
FILTER="^WupsyTests\\.($(printf '%s\n' "$CLASSES" | paste -sd'|' -))/"
case "$MODE" in
select)
    mkdir -p "$DIR"
    rm -f "$DIR/all.txt" "$DIR/part.txt" "$DIR/counts.txt" "$DIR/source.txt"
    swift test list --skip-build "${OPTIONS[@]}" | grep '^WupsyTests\.' | LC_ALL=C sort > "$DIR/all.txt"
    TOTAL=$(wc -l < "$DIR/all.txt" | tr -d ' ')
    [ "$TOTAL" -gt 0 ] || { echo "::error::The test list is empty."; exit 1; }
    if [ -n "$(uniq -d "$DIR/all.txt")" ]; then
        echo "::error::The test list names a test twice."
        exit 1
    fi
    { grep -E "$FILTER" "$DIR/all.txt" || true; } > "$DIR/part.txt"
    MISSING=""
    : > "$DIR/counts.txt"
    for class in $CLASSES; do
        count=$(grep -c "^WupsyTests\\.$class/" "$DIR/all.txt" || true)
        printf '%s %s\n' "$class" "$count" >> "$DIR/counts.txt"
        [ "$count" -gt 0 ] || MISSING="$MISSING $class"
    done
    if [ -n "$MISSING" ]; then
        echo "::error::Classes without any test in the list:$MISSING"
        exit 1
    fi
    SELECTED=$(wc -l < "$DIR/part.txt" | tr -d ' ')
    SUM=$(awk '{ n += $2 } END { print n + 0 }' "$DIR/counts.txt")
    # The filter must select exactly the tests of the named classes, nothing else.
    if [ "$SELECTED" -eq 0 ] || [ "$SELECTED" -ne "$SUM" ]; then
        echo "::error::The filter selects $SELECTED tests, the classes hold $SUM."
        exit 1
    fi
    N=$(printf '%s\n' "$CLASSES" | wc -l | tr -d ' ')
    printf 'commit=%s\nfilter=%s\noptions=%s\nclasses=%s\ntotal=%s\nselected=%s\n' \
        "$(git rev-parse HEAD)" "$FILTER" "$TEST_OPTIONS" "$N" "$TOTAL" "$SELECTED" > "$DIR/source.txt"
    echo "Representative scope: $N classes, $SELECTED of $TOTAL tests"
    ;;
run)
    EXPECTED=$(wc -l < "$DIR/part.txt" | tr -d ' ')
    [ "$EXPECTED" -gt 0 ] || { echo "::error::No selection to run."; exit 1; }
    set +e
    "$(dirname "$0")/ci-resource-log.sh" run tests-representative -- \
        swift test --skip-build "${OPTIONS[@]}" --filter "$FILTER" 2>&1 | tee "$DIR/output.log"
    STATUS=${PIPESTATUS[0]}
    set -e
    RAN=$(awk '/^Test Suite .Selected tests. (passed|failed) at/ { getline; if (match($0, /Executed [0-9]+ test/)) { split(substr($0, RSTART, RLENGTH), w, " "); n = w[2] } } END { print n }' "$DIR/output.log")
    SKIPPED=$(grep -cE "^Test Case .* skipped" "$DIR/output.log" || true)
    FAILED=$(grep -cE "^Test Case .* failed" "$DIR/output.log" || true)
    printf 'exit_status=%s\nexpected=%s\nran=%s\nskipped=%s\nfailed=%s\n' \
        "$STATUS" "$EXPECTED" "${RAN:-none}" "$SKIPPED" "$FAILED" > "$DIR/result.txt"
    echo "Representative scope: exit status $STATUS, ${RAN:-no} of $EXPECTED selected tests reported as run, $SKIPPED skipped, $FAILED failed"
    if [ "$STATUS" -ne 0 ]; then exit "$STATUS"; fi
    if [ "$RAN" != "$EXPECTED" ]; then
        echo "::error::The run reported ${RAN:-no} tests, but the selection holds $EXPECTED."
        exit 1
    fi
    ;;
*) usage ;;
esac
