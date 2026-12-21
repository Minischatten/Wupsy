#!/bin/bash
# One of the two disjoint test parts of the macOS workflow, after the test build.
#   ci-test-part.sh select <1|2> <dir>  lists the suite, writes the selection
#   ci-test-part.sh run <1|2> <dir>     runs exactly that part
# Part 1 matches TEST_PART_1. Part 2 excludes that pattern and three exact
# desktop identities. Both jobs discover the complete suite. See CONTRIBUTING.md.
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
    python3 scripts/ci-inventory.py select "$DIR" "$PART"
    TOTAL=$(wc -l < "$DIR/all.txt" | tr -d ' ')
    SELECTED=$(wc -l < "$DIR/part.txt" | tr -d ' ')
    printf 'commit=%s\npart=%s\npattern=%s\noptions=%s\ntotal=%s\nselected=%s\n' \
        "$COMMIT" "$PART" "$TEST_PART_1" "$TEST_OPTIONS" "$TOTAL" "$SELECTED" > "$DIR/source.txt"
    echo "Commit $COMMIT. Tests: $TOTAL, part $PART: $SELECTED"
    ;;
run)
    PATTERN=$(python3 scripts/ci-inventory.py filter "$DIR" "$PART")
    if [ "$PART" = 1 ]; then SELECT=(--filter "$PATTERN"); else SELECT=(--skip "$PATTERN"); fi
    set +e
    "$(dirname "$0")/ci-resource-log.sh" run "tests-part-$PART" -- \
        swift test --skip-build "${OPTIONS[@]}" "${SELECT[@]}" 2>&1 | tee "$DIR/output.log"
    STATUS=("${PIPESTATUS[@]}")
    set -e
    echo "Part $PART: exit status ${STATUS[0]}"
    if [ "${STATUS[0]}" -ne 0 ]; then exit "${STATUS[0]}"; fi
    if [ "${STATUS[1]}" -ne 0 ]; then exit "${STATUS[1]}"; fi
    python3 scripts/ci-inventory.py verify "$DIR" "$PART"
    ;;
*) usage ;;
esac
