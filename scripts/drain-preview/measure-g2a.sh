#!/bin/bash
# Short GPU/memory runs of the G2a prototype: original (8 byte flow texture, lowering in the
# shader) against the compact layouts (geodesic 2 byte, Poisson 4 byte, lowering baked), for a
# simple scene (1) and a complex one (13, floor with two grates), and a reference without a drain.
# Usage: bash scripts/drain-preview/measure-g2a.sh OUTPUT_DIR      (about 6 minutes)
# Each run draws at 30 frames per second for 10 s; footprint and vmmap are taken at 6 s.
# The CPU fields of the preparation are not kept (--no-cache), so that the numbers show the
# graphics side; the CPU side is reported by the runs with "keep" in their name.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
APP="${DRAIN_PREVIEW_APP:-$ROOT/dist/G2a/DrainPreview.app/Contents/MacOS/DrainPreview}"
OUT="${1:?output directory}"
mkdir -p "$OUT"
caffeinate -dis -t 900 &
CAFFEINATE=$!
trap 'kill $CAFFEINATE 2>/dev/null' EXIT
run() {
    local name="$1"; shift
    "$APP" --bench 10 "$@" > "$OUT/$name.bench" 2>&1 &
    local pid=$!
    sleep 6
    footprint "$pid" > "$OUT/$name.footprint" 2>&1
    vmmap -summary "$pid" > "$OUT/$name.vmmap" 2>&1
    wait "$pid"
    local regions size
    regions=$(grep -E "^IOAccelerator \(graphics\)" "$OUT/$name.vmmap" | awk '{print $NF}')
    size=$(grep -E "^IOAccelerator \(graphics\)" "$OUT/$name.vmmap" | awk '{print $3}')
    echo "$name | $(grep BENCH "$OUT/$name.bench" | sed 's/BENCH //') regions=${regions:-?} graphicsResident=${size:-?}"
}
for scene in 1 13; do
    run "s$scene-reference" --scene $scene --variant B --drain off --no-cache
    for field in geodesic poisson; do
        compact=single2
        [ "$field" = poisson ] && compact=dual4
        for variant in A B C; do
            run "s$scene-$field-$variant-original" --scene $scene --variant $variant --field $field --layout original --no-cache
            run "s$scene-$field-$variant-compact" --scene $scene --variant $variant --field $field --layout $compact --no-cache
        done
    done
done
run "s13-poisson-C-compact-keep" --scene 13 --variant C --field poisson --layout dual4
run "s13-poisson-C-original-keep" --scene 13 --variant C --field poisson --layout original
