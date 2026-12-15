#!/bin/bash
# Builds and runs scripts/webkit-visibility-probe.swift and prints a summary per
# measuring case. Needs only the Swift compiler, no Wupsy build.
#
#   scripts/webkit-visibility-probe.sh [repetitions] [work folder]
#
# Every round runs, each in its own new process:
#   short   a0-on            cold process, test limits 1 s / 300 ms (reference C)
#   warm    a0-on a1-on a0-off  warm-up page, then measure and anim (case A)
#   product a0-on a1-on      cold process, anim with product limits 6 s / 1.5 s (case B)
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
    for run in "short a0-on" "warm a0-on" "product a0-on" "warm a1-on" "product a1-on" "warm a0-off"; do
        mode=${run% *}; variant=${run#* }
        "$tool" "$mode" "$variant" "$rep" "$work/pages" > "$work/run.txt" 2>&1 &
        pid=$!
        waited=0
        while kill -0 "$pid" 2>/dev/null && [ "$waited" -lt 500 ]; do sleep 0.1; waited=$((waited + 1)); done
        if kill -0 "$pid" 2>/dev/null; then
            echo "PROBE-ABORT mode=$mode variant=$variant rep=$rep ended by the script after 50 s"
            kill -TERM "$pid" 2>/dev/null; sleep 1; kill -KILL "$pid" 2>/dev/null
        fi
        wait "$pid"; status=$?
        cat "$work/run.txt"
        cat "$work/run.txt" >> "$results"
        [ "$status" -eq 0 ] || { echo "PROBE-ABORT mode=$mode variant=$variant rep=$rep exit=$status"; failures=$((failures + 1)); }
    done
done
# WebContent processes end on their own when their app has gone; allow up to 20 s.
waited=0
while :; do
    after=$(webcontent)
    left=$(comm -13 <(echo "$before") <(echo "$after") | tr '\n' ' ')
    [ -z "${left// /}" ] || [ "$waited" -ge 20 ] && break
    sleep 1; waited=$((waited + 1))
done
# Processes that started meanwhile and still run; other apps can also start some.
echo "PROBE-INFO WebContent processes after: $(echo "$after" | grep -c .), new and still running after ${waited} s: $left"

# One line per case: the values of all rounds, in round order. Times are ms after
# the window was ordered front.
echo "PROBE-SUMMARY case: pictures | frames at request | content process | page start | load finished | frame 1 | frame 10 | frames 1.5 s after frame 1 | median frame interval | longest interval@start | timer delay | request 1 | picture 1 done | visibility at start | first visibility change"
awk '/^PROBE mode=/ {
        for (i = 2; i <= NF; i++) { n = index($i, "="); v[substr($i, 1, n - 1)] = substr($i, n + 1) }
        key = v["mode"] " " v["variant"] " " v["page"] " " v["limits"]
        if (!(key in seen)) { seen[key] = 1; order[++count] = key }
        split("pictures frames-at-request process page-start finish frame1 frame10 frames-1500-after-first interval-median interval-max timer-delay request1 done1 vis vis-change1", f, " ")
        for (i = 1; i <= 15; i++) { x = (f[i] in v) ? v[f[i]] : "-"; out[key, i] = out[key, i] " " x }
        delete v }
     END { for (c = 1; c <= count; c++) { k = order[c]; line = "PROBE-SUMMARY " k ":"
             for (i = 1; i <= 15; i++) line = line (i > 1 ? " |" : "") out[k, i]
             print line } }' "$results"
echo "PROBE-RESULT failures=$failures results=$results"
[ "$failures" -eq 0 ]
