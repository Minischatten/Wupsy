#!/bin/bash
# Runs one test command and prints diagnostics into the same log while it runs:
# a heartbeat with the active test, load and the relevant processes, selected
# system messages, and stack samples of a test that runs unusually long.
#
#   scripts/ci-test-diagnostics.sh run <label> -- <command> [arguments...]
#
# The command's output passes through unchanged and its exit status is returned
# unchanged. Diagnostics never fail the command: a missing tool or permission is
# reported once as DIAG-NOTE. Everything it starts ends with it.
#
# Settings (environment):
#   DIAG_DIR          folder for long output (stack samples); default: a temporary folder
#   DIAG_INTERVAL     heartbeat seconds, default 2
#   DIAG_PROBE_AFTER  seconds after which a running test is sampled, default 30
#   DIAG_FOCUS        regex of tests (Class.method) sampled earlier, after DIAG_FOCUS_AFTER
#   DIAG_FOCUS_AFTER  seconds, default 8
#   DIAG_LONG         regex of tests that regularly run long; sampled after DIAG_LONG_AFTER
#   DIAG_LONG_AFTER   seconds, default 90
#   DIAG_LOG_LINES    maximum system message lines per run, default 300
#   DIAG_WINDOWS      process name (e.g. xctest) whose windows are counted read-only
#                     with ci-window-watch.swift (compiled into DIAG_DIR); off if empty
#   DIAG_WINDOWS_INTERVAL  seconds between window polls, default 0.5
#   DIAG_WINDOWS_REPORT    regex of the test whose start prints the full window
#                     inventory, default DIAG_FOCUS
# Bash 3.2 compatible (macOS /bin/bash).

if [ "$1" != run ] || [ -z "$2" ] || [ "$3" != -- ] || [ -z "$4" ]; then
    echo "usage: $0 run <label> -- <command> [arguments...]" >&2
    exit 64
fi
label=$2
shift 3

interval=${DIAG_INTERVAL:-2}
probe_after=${DIAG_PROBE_AFTER:-30}
focus=${DIAG_FOCUS:-}
focus_after=${DIAG_FOCUS_AFTER:-8}
long=${DIAG_LONG:-}
long_after=${DIAG_LONG_AFTER:-90}
log_lines=${DIAG_LOG_LINES:-300}
windows=${DIAG_WINDOWS:-}
windows_interval=${DIAG_WINDOWS_INTERVAL:-0.5}
windows_report=${DIAG_WINDOWS_REPORT:-${focus:-^$}}
state=$(mktemp -d "${TMPDIR:-/tmp}/ci-diag.XXXXXX") || exit 70
# Stack samples are kept after the run; the working state is removed.
out=${DIAG_DIR:-}
if [ -z "$out" ]; then out=$(mktemp -d "${TMPDIR:-/tmp}/ci-diag-samples.XXXXXX") || out=$state; fi
mkdir -p "$out" 2>/dev/null || out=$state
: > "$state/current"

note() { echo "DIAG-NOTE $label: $*"; }
now() { date +%H:%M:%S; }

# One ps call: count, CPU sum and maximum, RSS of a process family.
processes() {
    ps -axo pcpu=,rss=,comm= 2>/dev/null | awk '
        function add(k, c, r) { n[k]++; cpu[k] += c; if (c > max[k]) max[k] = c; rss[k] += r }
        { c = $1 + 0; r = $2 / 1024; $1 = ""; $2 = ""; name = $0; total += c
          if (name ~ /xctest$/) add("xctest", c, r)
          else if (name ~ /WebKit\.WebContent/) add("webcontent", c, r)
          else if (name ~ /WebKit\.(GPU|Networking)/) add("webkit-other", c, r)
          else if (name ~ /\/WindowServer$/) add("windowserver", c, r)
          else if (name ~ /\/Dock$/) add("dock", c, r)
          else if (name ~ /\/Wupsy$/) add("wupsy", c, r) }
        END {
          printf "cpu-sum=%.0f%%", total
          split("xctest webcontent webkit-other windowserver dock wupsy", keys, " ")
          for (i = 1; i <= 6; i++) { k = keys[i]
            if (n[k]) printf " %s=%d/%.0f%%/max%.0f%%/%dM", k, n[k], cpu[k], max[k], rss[k]
            else printf " %s=0", k }
          printf "\n" }'
}

memory() {
    local free pressure swap
    free=$(memory_pressure -Q 2>/dev/null | awk -F': ' '/percentage/ {print $2}')
    pressure=$(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null)
    swap=$(vm_stat 2>/dev/null | awk '/Swapouts/ {gsub(/\./, "", $2); print $2}')
    echo "free=${free:-?} pressure=${pressure:-?} swapouts=${swap:-?}"
}

# Prints the first frames of the main thread of a sample file into the log.
summarize_sample() { # <file> <process name>
    awk '/^Call graph:/ {on = 1; next}
         on && /Thread_.*com\.apple\.main-thread/ && n == 0 {print; n = 1; next}
         on && n >= 1 && n < 28 {print; n++}
         n >= 28 {exit}' "$1" 2>/dev/null | cut -c1-160 | sed "s/^/DIAG-STACK $label $2 | /"
}

probe() { # <test> <seconds>
    local tag file pid
    tag=$(date +%H%M%S)
    echo "DIAG-PROBE $(now) $label: $1 running for $2 s, sampling"
    for name in xctest Dock; do
        pid=$(pgrep -nx "$name" 2>/dev/null)
        [ -n "$pid" ] || { note "no $name process to sample"; continue; }
        file="$out/sample-$tag-$name.txt"
        if sample "$pid" 1 -mayDie -file "$file" > /dev/null 2>&1; then
            summarize_sample "$file" "$name"
        else
            note "sample of $name not possible"
        fi
    done
    pid=$(pgrep -x WindowServer 2>/dev/null | head -1)
    file="$out/sample-$tag-WindowServer.txt"
    if [ -n "$pid" ] && sudo -n true 2>/dev/null \
        && sudo -n sample "$pid" 1 -mayDie -file "$file" > /dev/null 2>&1; then
        summarize_sample "$file" WindowServer
    else
        note "sample of WindowServer not possible (needs sudo without password)"
    fi
    log show --last 30s --style compact --predicate \
        '(process == "WindowServer" OR process == "Dock" OR process == "xctest") AND (messageType == error OR messageType == fault)' \
        2>/dev/null | tail -n 25 | cut -c1-200 | sed "s/^/DIAG-RECENT $label | /"
}

heartbeat() {
    local beat=0 test started elapsed probed="" count line
    while [ ! -e "$state/stop" ]; do
        beat=$((beat + 1))
        test=""; started=""
        read -r started test < "$state/current" 2>/dev/null
        elapsed=""
        if [ -n "$started" ]; then
            elapsed=$(($(date +%s) - started))
        fi
        line="DIAG-HB $(now) $label test=${test:--} t=${elapsed:--}s load=$(sysctl -n vm.loadavg 2>/dev/null | awk '{print $2}') $(processes)"
        if [ $((beat % 5)) -eq 1 ]; then line="$line $(memory)"; fi
        if [ $((beat % 30)) -eq 1 ]; then
            line="$line disk=$(df -g / 2>/dev/null | awk 'NR == 2 {print $4}')G"
        fi
        echo "$line"
        if [ -n "$elapsed" ]; then
            limit=$probe_after
            if [ -n "$focus" ] && echo "$test" | grep -Eq "$focus"; then limit=$focus_after
            elif [ -n "$long" ] && echo "$test" | grep -Eq "$long"; then limit=$long_after; fi
            # At most two samples per test: at the limit and at three times the limit.
            count=$(printf '%s\n' "$probed" | grep -c "^$started $test$")
            if { [ "$count" -eq 0 ] && [ "$elapsed" -ge "$limit" ]; } \
                || { [ "$count" -eq 1 ] && [ "$elapsed" -ge $((limit * 3)) ]; }; then
                # In the background, so the heartbeat goes on; one probe at a time.
                if [ ! -e "$state/probing" ]; then
                    probed=$(printf '%s\n%s' "$probed" "$started $test")
                    touch "$state/probing"
                    ( probe "$test" "$elapsed"; rm -f "$state/probing" ) &
                    echo $! > "$state/probe.pid"
                fi
            fi
        fi
        sleep "$interval"
    done
}

# Passes every line through and records the active test.
follow() {
    local line name count=0 failed=0
    while IFS= read -r line; do
        printf '%s\n' "$line"
        case $line in
            "Test Case '-["*"]' started.")
                name=${line#*-[}; name=${name%%]*}; name=${name/ /.}
                echo "$(date +%s) $name" > "$state/current"
                echo "$(date +%s) $name" >> "$state/tests" ;;
            "Test Case '-["*"]' passed ("* | "Test Case '-["*"]' skipped ("*)
                count=$((count + 1)); : > "$state/current" ;;
            "Test Case '-["*"]' failed ("*)
                count=$((count + 1)); failed=$((failed + 1)); : > "$state/current" ;;
        esac
    done
    echo "$count $failed" > "$state/counts"
}

children=""
watcher=""
stop() {
    touch "$state/stop" 2>/dev/null
    # The window watcher prints its summary after the stop file; give it a moment.
    if [ -n "$watcher" ]; then
        for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$watcher" 2>/dev/null || break; sleep 0.5; done
    fi
    [ -e "$state/probe.pid" ] && children="$children $(cat "$state/probe.pid")"
    for pid in $children; do kill "$pid" 2>/dev/null; done
    for pid in $children; do wait "$pid" 2>/dev/null; done
    children=""
}
aborted() {
    local started test
    read -r started test < "$state/current" 2>/dev/null
    echo "DIAG-RESULT $(now) $label: interrupted by signal during ${test:--}"
    stop
    rm -rf "$state"
    exit 143
}
trap aborted TERM INT HUP

begin=$(date +%s)
echo "DIAG-PHASE start $(now) $label commit=${GITHUB_SHA:-local} interval=${interval}s probe=${probe_after}s focus=${focus:--}/${focus_after}s long=${long:--}/${long_after}s"
echo "DIAG-INFO $label: $(sw_vers -productVersion 2>/dev/null) ($(sw_vers -buildVersion 2>/dev/null)), $(sysctl -n hw.ncpu 2>/dev/null) CPUs, $(($(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1073741824)) GB, NSUnbufferedIO=${NSUnbufferedIO:-unset}"

heartbeat &
children="$children $!"
if [ -n "$windows" ]; then
    source_file="$(cd "$(dirname "$0")" && pwd)/ci-window-watch.swift"
    tool="$out/ci-window-watch"
    if [ ! -x "$tool" ] || [ "$source_file" -nt "$tool" ]; then
        swiftc -O "$source_file" -o "$tool" > "$state/swiftc.log" 2>&1 \
            || { note "window watcher not built: $(head -c 300 "$state/swiftc.log")"; tool=""; }
    fi
    if [ -n "$tool" ]; then
        : > "$state/tests"
        "$tool" "$windows" "$state" "$windows_interval" "$windows_report" "$label" &
        watcher=$!
        children="$children $watcher"
    fi
fi
if command -v log > /dev/null 2>&1; then
    log stream --style compact --level default --predicate \
        '(process == "WindowServer" AND (messageType == error OR messageType == fault) AND NOT subsystem == "com.apple.CFBundle") OR (process == "Dock" AND messageType == fault) OR eventMessage CONTAINS[c] "unresponsive" OR eventMessage CONTAINS[c] "hang detected"' \
        2>/dev/null > >(awk -v max="$log_lines" -v label="$label" '
            # Only message lines; the header and continuation lines are left out.
            !/^[0-9][0-9][0-9][0-9]-/ { next }
            ++n <= max { print "DIAG-LOG " label " | " substr($0, 12, 210); fflush() }
            n == max + 1 { print "DIAG-NOTE " label ": system message limit reached"; fflush() }') &
    children="$children $!"
else
    note "log stream not available"
fi

"$@" 2>&1 | follow
status=${PIPESTATUS[0]}
stop
read -r count failed < "$state/counts" 2>/dev/null
echo "DIAG-RESULT $(now) $label exit=$status tests=${count:-?} failed=${failed:-?} duration=$(($(date +%s) - begin))s samples=$out"
rm -rf "$state"
exit "$status"
