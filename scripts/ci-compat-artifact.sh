#!/bin/bash
# Selection, validation and unpacking of the development artifact for the macOS 15
# artifact check (.github/workflows/macos15-compat.yml). Never part of the release gate.
#
#   ci-compat-artifact.sh resolve <run id>           ubuntu job: asks the GitHub API for the run and
#                                                    its artifacts (GH_TOKEN, GITHUB_REPOSITORY) and
#                                                    validates them
#   ci-compat-artifact.sh validate-run <run id> <run.json> <artifacts.json>
#                                                    the validation of `resolve` on saved API answers
#   ci-compat-artifact.sh verify <artifact dir>      checksum, content and provenance of the download
#                                                    against $COMPAT_DIR/origin.txt; writes expect.env
#   ci-compat-artifact.sh mount <artifact dir> <workdir>
#                                                    verifies the disk image, copies Wupsy.app to
#                                                    <workdir>/app/Wupsy.app
#
# Everything is rejected that is missing, expired, incomplete, from another repository,
# from another workflow or not unambiguously the artifact of this one run. The run's
# conclusion is recorded, not required: the artifact is uploaded whatever the tests do.
# Exit status 0 only if everything holds; 1 otherwise; 2 on a wrong call.
set -uo pipefail
DIR="${COMPAT_DIR:-${RUNNER_TEMP:-/tmp}/compat}"
REPO="${GITHUB_REPOSITORY:-}"
WORKFLOW_PATH=".github/workflows/ci.yml"
ARTIFACT_NAME="Wupsy-development"
usage() {
    sed -n '2,/^set -/p' "$0" | sed '$d' | cut -c3- >&2
    exit 2
}
fail() { echo "::error::$*"; exit 1; }
field() { sed -n "s/^$1=//p" "$2" 2>/dev/null | head -n 1; }

validate_run() {
    local run_id="$1" run_json="$2" art_json="$3"
    [[ "$run_id" =~ ^[0-9]+$ ]] || fail "The run id must be a number."
    [ -n "$REPO" ] || fail "GITHUB_REPOSITORY is not set."
    mkdir -p "$DIR"
    python3 -I - "$run_id" "$REPO" "$WORKFLOW_PATH" "$ARTIFACT_NAME" "$run_json" "$art_json" "$DIR/origin.txt" <<'PY' || exit 1
import json, re, sys
run_id, repo, wf_path, art_name, run_file, art_file, out = sys.argv[1:8]
def err(m):
    print("::error::" + m)
    sys.exit(1)
try:
    run = json.load(open(run_file))
    arts = json.load(open(art_file))
except (OSError, ValueError) as e:
    err("The answer of the GitHub API cannot be read: %s" % e)
if str(run.get("id")) != run_id:
    err("The API returned run %s, not %s." % (run.get("id"), run_id))
if (run.get("repository") or {}).get("full_name") != repo:
    err("Run %s belongs to another repository." % run_id)
if (run.get("head_repository") or {}).get("full_name") != repo:
    err("Run %s was started from a fork or another repository; only runs of this repository are accepted." % run_id)
if not str(run.get("path", "")).startswith(wf_path):
    err("Run %s is not a run of %s (it is %s)." % (run_id, wf_path, run.get("path")))
if run.get("status") != "completed":
    err("Run %s is not completed (%s); wait until its package job has finished." % (run_id, run.get("status")))
sha = str(run.get("head_sha", ""))
if not re.fullmatch(r"[0-9a-f]{40}", sha):
    err("Run %s has no valid commit." % run_id)
cands = [a for a in arts.get("artifacts", []) if a.get("name") == art_name]
if len(cands) == 0:
    err("Run %s has no artifact %s (missing or never uploaded)." % (run_id, art_name))
if len(cands) > 1:
    err("Run %s has %d artifacts named %s; the choice is ambiguous." % (run_id, len(cands), art_name))
a = cands[0]
if a.get("expired"):
    err("The artifact %s of run %s has expired (%s)." % (art_name, run_id, a.get("expires_at")))
wr = a.get("workflow_run") or {}
if str(wr.get("id")) != run_id or wr.get("head_sha") != sha:
    err("The artifact does not belong to run %s at commit %s." % (run_id, sha))
if not a.get("size_in_bytes"):
    err("The artifact is empty.")
rows = [("run_id", run_id), ("run_attempt", run.get("run_attempt")), ("head_sha", sha),
        ("head_branch", run.get("head_branch")), ("event", run.get("event")),
        ("conclusion", run.get("conclusion")), ("run_created_at", run.get("created_at")),
        ("artifact_id", a.get("id")), ("artifact_size_bytes", a.get("size_in_bytes")),
        ("artifact_expires_at", a.get("expires_at")), ("artifact_digest", a.get("digest") or "not provided")]
with open(out, "w") as f:
    for k, v in rows:
        f.write("%s=%s\n" % (k, v))
print("".join("%s=%s\n" % r for r in rows), end="")
if run.get("conclusion") != "success":
    print("::warning::Run %s concluded with '%s': the artifact exists, but the run is no release approval." % (run_id, run.get("conclusion")))
PY
}

resolve() {
    local run_id="$1" tmp
    [[ "$run_id" =~ ^[0-9]+$ ]] || fail "The run id must be a number."
    [ -n "$REPO" ] || fail "GITHUB_REPOSITORY is not set."
    tmp="$(mktemp -d)"
    gh api "repos/$REPO/actions/runs/$run_id" > "$tmp/run.json" || fail "Run $run_id could not be read (does it exist in $REPO?)."
    gh api --paginate "repos/$REPO/actions/runs/$run_id/artifacts?per_page=100" --jq '.artifacts[]' | python3 -I -c '
import json, sys
dec = json.JSONDecoder(); s = sys.stdin.read().strip(); items = []
while s:
    o, i = dec.raw_decode(s); items.append(o); s = s[i:].lstrip()
json.dump({"artifacts": items}, open(sys.argv[1], "w"))' "$tmp/artifacts.json" || fail "The artifacts of run $run_id could not be read."
    validate_run "$run_id" "$tmp/run.json" "$tmp/artifacts.json"
}

verify() {
    local art="$1" origin="$DIR/origin.txt"
    [ -f "$origin" ] || fail "No origin record ($origin); resolve the run first."
    [ -d "$art" ] || fail "The artifact directory $art is missing."
    local found dmg prov sum
    found="$(cd "$art" && find . -mindepth 1 | sed 's|^\./||' | LC_ALL=C sort | tr '\n' ' ')"
    dmg="$(cd "$art" && ls Wupsy-*.dmg 2>/dev/null | head -n 1)"
    [ -n "$dmg" ] || fail "The artifact holds no DMG (found: '$found')."
    [[ "$dmg" =~ ^Wupsy-([0-9]+\.[0-9]+\.[0-9]+)\.dmg$ ]] || fail "Unexpected DMG name $dmg."
    local version="${BASH_REMATCH[1]}"
    prov="Wupsy-$version.provenance"
    local wanted
    wanted="$(printf '%s\n' "$dmg" "$dmg.sha256" "$prov" | LC_ALL=C sort | tr '\n' ' ')"
    [ "$found" = "$wanted" ] || fail "Artifact content is '$found', expected '$wanted'."
    [ -s "$art/$dmg" ] || fail "The DMG is empty."
    (cd "$art" && shasum -a 256 -c "$dmg.sha256") || fail "The DMG does not match its checksum file."
    sum="$(shasum -a 256 "$art/$dmg" | cut -d ' ' -f 1)"
    local p="$art/$prov"
    [ "$(field commit "$p")" = "$(field head_sha "$origin")" ] || fail "Provenance commit $(field commit "$p") differs from the commit $(field head_sha "$origin") of run $(field run_id "$origin")."
    [ "$(field repository "$p")" = "$REPO" ] || fail "Provenance repository '$(field repository "$p")' differs from $REPO."
    [ "$(field run_id "$p")" = "$(field run_id "$origin")" ] || fail "Provenance run $(field run_id "$p") differs from run $(field run_id "$origin")."
    local pa oa
    pa="$(field run_attempt "$p")" oa="$(field run_attempt "$origin")"
    [[ "$pa" =~ ^[0-9]+$ ]] && [ "$pa" -ge 1 ] && [ "$pa" -le "${oa:-0}" ] || fail "Provenance run attempt '$pa' is not valid for a run with attempt '$oa'."
    [ "$(field version "$p")" = "$version" ] || fail "Provenance version $(field version "$p") differs from the file name ($version)."
    [ "$(field dmg "$p")" = "$dmg" ] || fail "Provenance names $(field dmg "$p"), not $dmg."
    [ "$(field sha256 "$p")" = "$sum" ] || fail "Provenance checksum differs from the DMG."
    [ "$(field sha256 "$p")" = "$(cut -d ' ' -f 1 "$art/$dmg.sha256")" ] || fail "Provenance checksum differs from the checksum file."
    local build
    build="$(field build "$p")"
    [[ "$build" =~ ^[0-9]+$ ]] || fail "Provenance build '$build' is not a number."
    {
        echo "artifact=$dmg"
        echo "sha256=$sum"
        echo "version=$version"
        echo "build=$build"
        echo "provenance_run_attempt=$pa"
        echo "provenance_commit=$(field commit "$p")"
        echo "checked_out_commit=$(git rev-parse HEAD 2>/dev/null)"
    } | tee -a "$DIR/origin.txt"
    printf 'EXPECT_VERSION=%s\nEXPECT_BUILD=%s\n' "$version" "$build" > "$DIR/expect.env"
    echo "Artifact verified: $dmg, build $build, commit $(field commit "$p"), run $(field run_id "$p")."
}

mount_dmg() {
    local art="$1" work="$2" dmg mnt
    dmg="$(cd "$art" && ls Wupsy-*.dmg | head -n 1)"
    [ -n "$dmg" ] || fail "The artifact holds no DMG."
    mnt="$work/mnt"
    mkdir -p "$mnt" "$work/app"
    hdiutil verify "$art/$dmg" || fail "hdiutil verify rejected the disk image."
    hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mnt" "$art/$dmg" || fail "The disk image could not be mounted."
    local rc=0
    if [ -d "$mnt/Wupsy.app" ] && [ ! -L "$mnt/Wupsy.app" ]; then
        rm -rf "$work/app/Wupsy.app"
        ditto "$mnt/Wupsy.app" "$work/app/Wupsy.app" || rc=1
    else
        echo "::error::The disk image holds no Wupsy.app as a real directory."
        rc=1
    fi
    hdiutil detach -quiet "$mnt" || { echo "::warning::The disk image could not be detached cleanly."; }
    [ "$rc" -eq 0 ] || exit 1
    echo "Wupsy.app copied to $work/app."
}

case "${1:-}" in
    resolve) [ $# -eq 2 ] || usage; resolve "$2" ;;
    validate-run) [ $# -eq 4 ] || usage; validate_run "$2" "$3" "$4" ;;
    verify) [ $# -eq 2 ] || usage; verify "$2" ;;
    mount) [ $# -eq 3 ] || usage; mount_dmg "$2" "$3" ;;
    *) usage ;;
esac
