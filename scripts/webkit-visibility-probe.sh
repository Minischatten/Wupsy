#!/bin/bash
# Builds and runs scripts/webkit-visibility-probe.swift for every window variant,
# alternating the variants in each round, and prints a summary per variant.
# Needs only the Swift compiler, no Wupsy build.
#
#   scripts/webkit-visibility-probe.sh [repetitions] [work folder]
#
# Every probe process is ended by its own watchdog after 40 s and, failing that,
# by this script after 50 s. Only processes this script started are signalled.
# Bash 3.2 compatible.
set -u
reps=${1:-4}
work=${2:-$(mktemp -d "${TMPDIR:-/tmp}/webkit-probe.XXXXXX")}
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$work" || exit 70
tool="$work/webkit-visibility-probe"
if ! swiftc -O "$here/webkit-visibility-probe.swift" -o "$tool" > "$work/swiftc.log" 2>&1; then
    echo "PROBE-ERROR probe not built:"; cat "$work/swiftc.log"; exit 1
fi
echo "PROBE-INFO $(sw_vers -productVersion) ($(sw_vers -buildVersion)), image ${ImageVersion:-local}, $(sysctl -n hw.ncpu) CPUs, $(sysctl -n hw.model)"
"$tool" env
system_profiler SPDisplaysDataType 2>/dev/null | grep -E 'Chipset|Resolution|Display Type|Main Display|Online|Mirror' \
    | sed 's/^ */PROBE-DISPLAY /'
webcontent() { pgrep -f com.apple.WebKit.WebContent | sort; }
before=$(webcontent)
echo "PROBE-INFO WebContent processes before: $(echo "$before" | grep -c .)"

results="$work/results.txt"
: > "$results"
failures=0
for rep in $(seq 1 "$reps"); do
    for variant in a0-on a001-on a0-off a001-off a1-on; do
        "$tool" "$variant" "$rep" "$work/pages" > "$work/run.txt" 2>&1 &
        pid=$!
        waited=0
        while kill -0 "$pid" 2>/dev/null && [ "$waited" -lt 500 ]; do sleep 0.1; waited=$((waited + 1)); done
        if kill -0 "$pid" 2>/dev/null; then
            echo "PROBE-ABORT variant=$variant rep=$rep ended by the script after 50 s"
            kill -TERM "$pid" 2>/dev/null; sleep 1; kill -KILL "$pid" 2>/dev/null
        fi
        wait "$pid"; status=$?
        cat "$work/run.txt"
        cat "$work/run.txt" >> "$results"
        [ "$status" -eq 0 ] || { echo "PROBE-ABORT variant=$variant rep=$rep exit=$status"; failures=$((failures + 1)); }
    done
done
sleep 2
after=$(webcontent)
# Processes that started meanwhile and still run; other apps can also start some.
echo "PROBE-INFO WebContent processes after: $(echo "$after" | grep -c .), new and still running: $(comm -13 <(echo "$before") <(echo "$after") | tr '\n' ' ')"

# One line per variant and page.
echo "PROBE-SUMMARY variant page: pictures | picture wait ms | frames in 1.5 s | timer delay ms | visibility at start"
awk '/^PROBE variant=/ {
        for (i = 2; i <= NF; i++) { split($i, kv, "="); v[kv[1]] = substr($i, length(kv[1]) + 2) }
        key = v["variant"] " " v["page"]; keys[key] = 1
        pics[key] = pics[key] " " v["picture"]; waits[key] = waits[key] " " v["picture-wait"]
        js = v["js"]; f = "-"; d = "-"
        if (match(js, /"f":[0-9]+/)) f = substr(js, RSTART + 4, RLENGTH - 4)
        if (match(js, /"d":-?[0-9]+/)) d = substr(js, RSTART + 4, RLENGTH - 4)
        vis = "-"; if (match(js, /\[0,"[a-z]+",(true|false)\]/)) { vis = substr(js, RSTART + 4, RLENGTH - 5); gsub(/",/, "/", vis) }
        frames[key] = frames[key] " " f; delays[key] = delays[key] " " d; viss[key] = viss[key] " " vis
        delete v }
     END { n = asorti_keys(keys, order)
           for (i = 1; i <= n; i++) { k = order[i]
             printf "PROBE-SUMMARY %s:%s |%s |%s |%s |%s\n", k, pics[k], waits[k], frames[k], delays[k], viss[k] } }
     function asorti_keys(src, dst,   k, n, i, j, t) { n = 0; for (k in src) dst[++n] = k
           for (i = 2; i <= n; i++) { t = dst[i]; j = i - 1; while (j > 0 && dst[j] > t) { dst[j + 1] = dst[j]; j-- } dst[j + 1] = t }
           return n }' "$results"
echo "PROBE-RESULT failures=$failures results=$results"
[ "$failures" -eq 0 ]
