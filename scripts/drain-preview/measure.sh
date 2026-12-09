#!/bin/bash
# Short GPU/memory runs of the G2 prototype against an animated reference without a drain.
# Usage: bash scripts/drain-preview/measure.sh OUTPUT_DIR      (about 4 minutes)
# Each run draws at 30 frames per second for 22 s; footprint and vmmap are taken at 12 s.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
APP="${DRAIN_PREVIEW_APP:-$ROOT/dist/G2/DrainPreview.app/Contents/MacOS/DrainPreview}"
OUT="${1:?output directory}"
mkdir -p "$OUT"
caffeinate -dis -t 900 &
CAFFEINATE=$!
trap 'kill $CAFFEINATE 2>/dev/null' EXIT
run() {
    local name="$1"; shift
    "$APP" --bench 22 "$@" > "$OUT/$name.bench" 2>&1 &
    local pid=$!
    sleep 12
    footprint "$pid" > "$OUT/$name.footprint" 2>&1
    vmmap -summary "$pid" > "$OUT/$name.vmmap" 2>&1
    wait "$pid"
    echo "$name: $(grep BENCH "$OUT/$name.bench")"
}
run s1-reference     --scene 1  --variant B --drain off
run s1-B             --scene 1  --variant B
run s1-C             --scene 1  --variant C
run s1-D             --scene 1  --variant D
run s1-B-poisson     --scene 1  --variant B --field poisson
run s1-B-norefr      --scene 1  --variant B --refraction off
run s1-reference-norefr --scene 1 --variant B --drain off --refraction off
run s12-reference    --scene 12 --variant B --drain off
run s12-B            --scene 12 --variant B
run s12-D            --scene 12 --variant D
run s13-reference    --scene 13 --variant C --drain off
run s13-C            --scene 13 --variant C
