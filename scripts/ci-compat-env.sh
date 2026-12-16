#!/bin/bash
# Provenance, stage records and summary of the macOS 15 artifact check
# (.github/workflows/macos15-compat.yml). Never part of the release gate.
#
#   ci-compat-env.sh provenance <job>        prints and records the environment, checks
#                                            the expected OS and architecture
#   ci-compat-env.sh stage <name> -- <cmd>   runs a command, records outcome and seconds
#   ci-compat-env.sh summary <dir>...        Markdown summary of downloaded job records
#
# Records live in $COMPAT_DIR (default $RUNNER_TEMP/compat). A stage that fails keeps
# its exit status, so the step fails with the original status.
set -uo pipefail
DIR="${COMPAT_DIR:-${RUNNER_TEMP:-/tmp}/compat}"

provenance() {
    local job="$1" out="$DIR/provenance.txt" failed=0
    mkdir -p "$DIR"
    {
        echo "job=$job"
        echo "artifact_run_id=${ARTIFACT_RUN_ID:-}"
        echo "commit=$(git rev-parse HEAD 2>/dev/null)"
        echo "github_sha=${GITHUB_SHA:-}"
        echo "ref=${GITHUB_REF_NAME:-}"
        echo "run_id=${GITHUB_RUN_ID:-}"
        echo "run_attempt=${GITHUB_RUN_ATTEMPT:-}"
        echo "runner_image=${ImageOS:-unknown} ${ImageVersion:-unknown}"
        echo "runner_name=${RUNNER_NAME:-}"
        echo "runner_os_arch=${RUNNER_OS:-} ${RUNNER_ARCH:-}"
        echo "macos=$(sw_vers -productVersion 2>/dev/null) ($(sw_vers -buildVersion 2>/dev/null))"
        echo "machine=$(uname -m)"
        echo "kernel=$(uname -r)"
        echo "cpu=$(sysctl -n machdep.cpu.brand_string 2>/dev/null) cores=$(sysctl -n hw.ncpu 2>/dev/null) model=$(sysctl -n hw.model 2>/dev/null)"
        echo "memory_gib=$(( $(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1073741824 ))"
        echo "developer_dir=${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null)}"
        echo "xcode=$(xcodebuild -version 2>/dev/null | tr '\n' ' ')"
        echo "sdk=$(xcrun --sdk macosx --show-sdk-version 2>/dev/null) $(xcrun --sdk macosx --show-sdk-path 2>/dev/null)"
        echo "timeout_minutes=${JOB_TIMEOUT_MINUTES:-}"
    } | tee "$out"
    # Expectations: the job runs on macOS 15, ARM64. Xcode only provides the inspection tools
    # (vtool, codesign, hdiutil); nothing is compiled, so its version is recorded, not checked.
    local major
    major=$(sw_vers -productVersion 2>/dev/null | cut -d. -f1)
    if [ "$major" != "${EXPECT_MACOS_MAJOR:-15}" ]; then
        echo "::error::Expected macOS ${EXPECT_MACOS_MAJOR:-15}, found ${major:-unknown}. Runner provisioning, not a Wupsy result."
        failed=1
    fi
    if [ "$(uname -m)" != "arm64" ]; then
        echo "::error::Expected an arm64 runner. Runner provisioning, not a Wupsy result."
        failed=1
    fi
    if [ -n "${GITHUB_SHA:-}" ] && [ "$(git rev-parse HEAD)" != "$GITHUB_SHA" ]; then
        echo "::error::Checked out $(git rev-parse HEAD), but the run is for $GITHUB_SHA."
        failed=1
    fi
    printf 'provenance\t%s\t%s\t0\n' "$([ "$failed" -eq 0 ] && echo ok || echo fail)" "$failed" >> "$DIR/stages.txt"
    return "$failed"
}

stage() {
    local name="$1"
    shift
    [ "${1:-}" = "--" ] && shift
    mkdir -p "$DIR"
    local start end status
    start=$(date +%s)
    "$@"
    status=$?
    end=$(date +%s)
    printf '%s\t%s\t%s\t%s\n' "$name" "$([ "$status" -eq 0 ] && echo ok || echo fail)" "$status" "$((end - start))" >> "$DIR/stages.txt"
    return "$status"
}

classify() {
    case "$1" in
        provenance) echo "Runner provisioning (infrastructure, not a product result)" ;;
        resolve) echo "Run or artifact selection (wrong run id, expired or ambiguous artifact; not a product result)" ;;
        artifact-verify) echo "Artifact integrity or origin (checksum, content, provenance); the artifact is rejected" ;;
        artifact-mount) echo "Disk image could not be verified or opened (artifact or runner problem)" ;;
        app-check) echo "Metadata of the built app (architecture, deployment target, signature, version)" ;;
        smoke-start) echo "Program start under macOS 15: the built program did not reach its isolated initialization" ;;
        *) echo "Unclassified" ;;
    esac
}

summary() {
    echo "## macOS 15 artifact check"
    echo
    echo "This run checks an already built development artifact on macOS 15. It compiles nothing, runs no XCTest suite and is **no release evidence**."
    local d
    for d in "$@"; do
        [ -f "$d/provenance.txt" ] || { echo; echo "### $(basename "$d"): no record (job did not start or was cancelled)"; continue; }
        echo
        echo "### $(grep '^job=' "$d/provenance.txt" | head -1 | cut -d= -f2-)"
        echo
        echo '```'
        grep -E '^(commit|ref|run_id|run_attempt|artifact_run_id|runner_image|macos|machine|cpu|memory_gib|xcode)=' "$d/provenance.txt"
        echo '```'
        echo
        echo "| Stage | Result | Exit | Seconds | If it fails |"
        echo "|---|---|---|---|---|"
        if [ -f "$d/stages.txt" ]; then
            while IFS=$'\t' read -r name result code secs; do
                if [ "$result" = ok ]; then note="-"; else note=$(classify "$name"); fi
                echo "| $name | $result | $code | $secs | $note |"
            done < "$d/stages.txt"
        fi
        for f in origin.txt app-info.txt smoke-result.txt; do
            if [ -f "$d/$f" ]; then
                echo
                echo "**$f**"
                echo '```'
                cut -c1-400 "$d/$f"
                echo '```'
            fi
        done
    done
}

case "${1:-}" in
    provenance) shift; provenance "${1:?job name}" ;;
    stage) shift; stage "$@" ;;
    summary) shift; summary "$@" ;;
    *) echo "usage: ci-compat-env.sh provenance <job> | stage <name> -- <cmd> | summary <dir>..." >&2; exit 2 ;;
esac
