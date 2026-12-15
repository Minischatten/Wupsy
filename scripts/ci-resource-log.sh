#!/bin/bash
# Resource log for long CI steps. Runs one command and prints one compact line
# every RESLOG_INTERVAL seconds (default 30) to the step log, so that the
# progress survives an aborted runner.
#
#   scripts/ci-resource-log.sh run <phase> -- <command> [arguments]
#
# The exit status is always the status of the command. The log is a side effect
# only: it never changes the result, whatever fails inside it. The sampler is
# stopped when the command ends, on every path out of this script.
#
# Values come from vm_stat, sysctl, memory_pressure, df, ps and footprint. A value
# that cannot be read stays empty, nothing is estimated. RSS (ps) and the physical
# footprint (footprint) differ and are labeled separately. footprint reads only
# processes of the same user.

LC_ALL=C
export LC_ALL
INTERVAL="${RESLOG_INTERVAL:-30}"

line() {
    local vm pg free_pct level anon wired comp swapouts disk
    vm=$(vm_stat 2>/dev/null)
    pg=$(printf '%s\n' "$vm" | sed -n 's/.*page size of \([0-9][0-9]*\) bytes.*/\1/p')
    pages_mb() {
        printf '%s\n' "$vm" | awk -F: -v key="$1" -v pg="${pg:-16384}" \
            '$1 == key { gsub(/[^0-9]/, "", $2); printf "%d", $2 * pg / 1048576 }'
    }
    free_pct=$(memory_pressure -Q 2>/dev/null | sed -n 's/.*free percentage: *\([0-9]*\)%.*/\1/p')
    level=$(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null)
    anon=$(pages_mb "Anonymous pages")
    wired=$(pages_mb "Pages wired down")
    comp=$(pages_mb "Pages occupied by compressor")
    swapouts=$(printf '%s\n' "$vm" | awk -F: '$1 == "Swapouts" { gsub(/[^0-9]/, "", $2); print $2 }')
    disk=$(df -k "${HOME:-/}" 2>/dev/null | awk 'NR == 2 { printf "%.1f", $4 / 1048576 }')
    local rss
    rss=$(ps -axo rss=,comm= 2>/dev/null | awk '
        { n = split($0, f, " "); r = f[1]; c = $0; sub(/^ *[0-9]+ +/, "", c); sub(/.*\//, "", c)
          if (c == "xctest") x += r
          else if (c ~ /^swift-/ || c == "swiftc") s += r
          else if (c ~ /^com\.apple\.WebKit\./) w += r
          else if (c == "WindowServer") ws += r }
        END { printf "xctest=%dM swift=%dM webkit=%dM windowserver=%dM",
              x / 1024, s / 1024, w / 1024, ws / 1024 }')
    local fp="" pid
    for pid in $(pgrep -x xctest 2>/dev/null); do
        fp="$fp $(footprint -p "$pid" 2>/dev/null | sed -n 's/.*Footprint: \([0-9.]* [KMG]B\).*/\1/p' | head -1 | tr -d ' ')"
    done
    printf 'RESLOG %s %s free=%s%% pressure=%s anon=%sM wired=%sM compressed=%sM swapouts=%s disk=%sG rss: %s footprint(xctest):%s\n' \
        "$(date +%H:%M:%S)" "$1" "$free_pct" "$level" "$anon" "$wired" "$comp" "$swapouts" "$disk" "$rss" "${fp:- -}"
}

sampler() {
    # $1 phase, $2 stop file. Sleeps in one-second slices, so that it ends at once
    # when the stop file appears and never outlives the step by more than a second.
    local waited
    while [ ! -e "$2" ]; do
        line "$1" 2>/dev/null
        waited=0
        while [ "$waited" -lt "$INTERVAL" ] && [ ! -e "$2" ]; do
            sleep 1
            waited=$((waited + 1))
        done
    done
}

run() {
    local phase="$1"
    shift
    [ "${1:-}" = "--" ] && shift
    if [ "$#" -eq 0 ]; then
        echo "usage: ci-resource-log.sh run <phase> -- <command> [arguments]" >&2
        return 64
    fi
    local stop pid=""
    stop=$(mktemp -u "${TMPDIR:-/tmp}/reslog-stop.XXXXXX" 2>/dev/null) || stop=""
    stop_sampler() {
        [ -n "$pid" ] || return 0
        : > "$stop" 2>/dev/null
        local i=0
        while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 100 ]; do
            sleep 0.1
            i=$((i + 1))
        done
        kill "$pid" 2>/dev/null
        wait "$pid" 2>/dev/null
        pid=""
        rm -f "$stop"
    }
    trap 'stop_sampler' EXIT
    trap 'stop_sampler; exit 143' TERM INT HUP
    echo "RESLOG-PHASE start $phase commit=${GITHUB_SHA:-unknown} interval=${INTERVAL}s"
    if [ -n "$stop" ]; then
        sampler "$phase" "$stop" &
        pid=$!
    else
        echo "RESLOG-PHASE sampler not started (no temporary file)"
    fi
    "$@"
    local status=$?
    stop_sampler
    echo "RESLOG-PHASE end $phase exit=$status"
    ( line "$phase-end" ) 2>/dev/null
    return "$status"
}

case "${1:-}" in
    run)
        shift
        run "$@"
        exit $?
        ;;
    *)
        echo "usage: ci-resource-log.sh run <phase> -- <command> [arguments]" >&2
        exit 64
        ;;
esac
