#!/bin/bash
# Run from the transferred checkout on an Apple silicon macOS VM.
# Full check (build, release checks, complete test run):
#   verify-release-vm.sh <full commit SHA> [version] [build]
# Artifact check (existing release DMG only; no build, no test run). The final
# release check needs a confirmed manual acceptance file; a purely technical
# check must be requested explicitly and is never a release approval:
#   verify-release-vm.sh --artifact <Wupsy-version.dmg> \
#       (--sha256 <hex> | --sha256-datei <file>) [--layout-python <python>] \
#       (--abnahme <file> | --nur-technisch) [--abnahme-vorlage <new file>] \
#       <full commit SHA> <version> <build>
set -u
set -o pipefail
umask 077
export GIT_OPTIONAL_LOCKS=0 LC_ALL=C

while IFS= read -r name; do
    case "$name" in AMBIENT_*|WUPSY_*) unset "$name" ;; esac
done < <(compgen -e)
unset BUILD_NUMBER SIGNING_IDENTITY

usage() {
    {
        [ -z "${1:-}" ] || printf 'Eingabefehler: %s\n' "$1"
        printf 'Aufruf Vollprüfung:\n  %s <vollständiger Commit-SHA> [Version] [Build]\n' "$0"
        printf 'Aufruf Artefaktprüfung (kein Build, kein Testlauf):\n'
        printf '  %s --artifact <Wupsy-Version.dmg> (--sha256 <Hex> | --sha256-datei <Datei>) \\\n' "$0"
        printf '      [--layout-python <Python>] (--abnahme <Datei> | --nur-technisch) \\\n'
        printf '      [--abnahme-vorlage <neue Datei>] <vollständiger Commit-SHA> <Version> <Build>\n'
        printf '  --abnahme <Datei>: Abschlussprüfung, verlangt die bestätigte manuelle Abnahme.\n'
        printf '  --nur-technisch: nur technische Prüfung, nie eine Release-Freigabe (Exit 4 bei Erfolg).\n'
        printf '  --abnahme-vorlage <Datei>: schreibt nach erfolgreicher technischer Prüfung eine\n'
        printf '    unbestätigte Vorlage (nur mit --nur-technisch; überschreibt nie eine Datei).\n'
        printf 'Exit-Codes Artefaktprüfung: 0 technisch und manuell bestanden, 1 Prüfung fehlgeschlagen oder\n'
        printf '  Abnahme ungültig/unvollständig/nicht passend, 2 Aufruf fehlerhaft, 3 bestanden, aber Teile\n'
        printf '  nicht verifiziert (Layoutprüfung), 4 nur technische Prüfung bestanden, keine Freigabe.\n'
        printf 'Der Vollmodus ist keine Release-Freigabe (keine manuelle Abnahme).\n'
    } >&2
    exit 2
}

MODE=full
ARTIFACT="" ARTIFACT_SHA256="" ARTIFACT_SHA256_FILE="" LAYOUT_PYTHON_BIN="python3"
ACCEPTANCE_FILE="" ACCEPTANCE_TEMPLATE="" TECHNICAL_ONLY=0
absolute() { case "$1" in /*) printf '%s' "$1" ;; *) printf '%s/%s' "$PWD" "$1" ;; esac; }
if [ "${1:-}" = "--artifact" ]; then
    MODE=artifact
    shift
    [ $# -ge 1 ] || usage 'Das DMG fehlt.'
    ARTIFACT="$1"
    shift
    positional=()
    while [ $# -gt 0 ]; do
        case "$1" in
            --nur-technisch)
                [ "$TECHNICAL_ONLY" -eq 0 ] || usage '--nur-technisch doppelt angegeben.'
                TECHNICAL_ONLY=1; shift ;;
            --sha256|--sha256-datei|--layout-python|--abnahme|--abnahme-vorlage)
                [ $# -ge 2 ] || usage "Wert für $1 fehlt."
                case "$1" in
                    --abnahme) [ -z "$ACCEPTANCE_FILE" ] || usage '--abnahme doppelt angegeben.'; ACCEPTANCE_FILE="$(absolute "$2")" ;;
                    --abnahme-vorlage) [ -z "$ACCEPTANCE_TEMPLATE" ] || usage '--abnahme-vorlage doppelt angegeben.'; ACCEPTANCE_TEMPLATE="$(absolute "$2")" ;;
                    --sha256) [ -z "$ARTIFACT_SHA256" ] || usage '--sha256 doppelt angegeben.'; ARTIFACT_SHA256="$2" ;;
                    --sha256-datei) [ -z "$ARTIFACT_SHA256_FILE" ] || usage '--sha256-datei doppelt angegeben.'; ARTIFACT_SHA256_FILE="$2" ;;
                    --layout-python) LAYOUT_PYTHON_BIN="$2" ;;
                esac
                shift 2 ;;
            -*) usage "Unbekannte Option $1." ;;
            *) positional+=("$1"); shift ;;
        esac
    done
    [ ${#positional[@]} -eq 3 ] || usage 'Commit-SHA, Version und Build sind in der Artefaktprüfung alle drei erforderlich.'
    EXPECTED_HEAD="${positional[0]}"
    EXPECTED_VERSION="${positional[1]}"
    EXPECTED_BUILD="${positional[2]}"
    if [ -z "$ARTIFACT_SHA256" ] && [ -z "$ARTIFACT_SHA256_FILE" ]; then
        usage 'Erwartete Prüfsumme fehlt (--sha256 oder --sha256-datei).'
    fi
    if [ -n "$ACCEPTANCE_FILE" ] && [ "$TECHNICAL_ONLY" -eq 1 ]; then
        usage '--abnahme und --nur-technisch schließen sich aus.'
    fi
    if [ -n "$ACCEPTANCE_FILE" ] && [ -n "$ACCEPTANCE_TEMPLATE" ]; then
        usage '--abnahme-vorlage gehört zur technischen Prüfung und passt nicht zu --abnahme.'
    fi
    if [ -z "$ACCEPTANCE_FILE" ] && [ "$TECHNICAL_ONLY" -eq 0 ]; then
        usage 'Die Abschlussprüfung braucht --abnahme <Datei>; eine rein technische Prüfung muss --nur-technisch ausdrücklich angeben.'
    fi
    if [ -n "$ACCEPTANCE_TEMPLATE" ]; then
        if [ -e "$ACCEPTANCE_TEMPLATE" ] || [ -L "$ACCEPTANCE_TEMPLATE" ]; then
            usage "Die Abnahmevorlage existiert bereits und wird nicht überschrieben: $ACCEPTANCE_TEMPLATE"
        fi
        [ -d "$(dirname "$ACCEPTANCE_TEMPLATE")" ] || usage 'Der Ordner der Abnahmevorlage existiert nicht.'
    fi
else
    [ -n "${1:-}" ] || usage
    case "$1" in -*) usage "Unbekannte Option $1." ;; esac
    EXPECTED_HEAD="$1"
    EXPECTED_VERSION="${2:-0.12.0}"
    EXPECTED_BUILD="${3:-10}"
fi
ROOT="$(git rev-parse --show-toplevel)" || exit 1
cd "$ROOT" || exit 1
LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/wupsy-release-vm.XXXXXXXX")" || exit 1
export DIST_DIR="$LOG_DIR/dist" SWIFTPM_BUILD_DIR="$LOG_DIR/swiftpm"
APP="$DIST_DIR/Wupsy.app"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
steps=()
codes=()
failed=0
build_started=0
tests_started=0

run() {
    local step="$1" rc
    shift
    printf '\n== %s ==\n' "$step"
    "$@" 2>&1 | tee "$LOG_DIR/$step.log"
    rc=$?
    steps+=("$step")
    codes+=("$rc")
    if [ "$rc" -ne 0 ]; then
        failed=1
        printf 'FEHLER [%s] Exit-Code %s\n' "$step" "$rc"
    fi
    return "$rc"
}

skip() {
    local step="$1" reason="$2"
    printf 'Übersprungen. %s\n' "$reason" | tee "$LOG_DIR/$step.log"
    steps+=("$step")
    codes+=("übersprungen")
}

equal() {
    if [ "$2" != "$3" ]; then
        printf '%s: erwartet %s, gefunden %s\n' "$1" "$3" "$2" >&2
        return 1
    fi
    printf '%s %s\n' "$1" "$2"
}

preflight() (
    sw_vers && xcodebuild -version && swift --version || exit 1
    equal Architektur "$(uname -m)" arm64 || exit 1
    equal HEAD "$(git rev-parse HEAD)" "$EXPECTED_HEAD" || exit 1
    for path in VERSION scripts/config.sh scripts/build-app.sh scripts/verify-app.py "$LSREGISTER"; do
        if [ ! -r "$path" ]; then
            printf 'Datei fehlt oder ist nicht lesbar: %s\n' "$path" >&2
            exit 1
        fi
    done
    source scripts/config.sh || exit 1
    equal Version "$VERSION" "$EXPECTED_VERSION" || exit 1
    equal Build "$BUILD_NUMBER" "$EXPECTED_BUILD" || exit 1
    equal App-Pfad "$APP_PATH" "$APP" || exit 1
    printf 'Lokale Release-Änderungen sind zulässig. Tests laufen ohne strikte Metal-Präsentation.\n'
)

diff_check() {
    local rc=0
    git diff --check || rc=1
    git diff --cached --check || rc=1
    git diff HEAD --check || rc=1
    return "$rc"
}

verify_app() (
    local binary="$APP/Contents/MacOS/Wupsy" resources="$APP/Contents/Resources"
    local arch signature notice
    python3 scripts/verify-app.py "$APP" "$EXPECTED_VERSION" "$EXPECTED_BUILD" || exit 1
    plutil -lint "$APP/Contents/Info.plist" || exit 1
    arch="$(xcrun lipo -archs "$binary")" || exit 1
    equal Architektur "$arch" arm64 || exit 1
    xcrun vtool -show-build "$binary" || exit 1
    codesign --verify --deep --strict --verbose=2 "$APP" || exit 1
    signature="$(codesign -dv --verbose=2 "$APP" 2>&1)" || exit 1
    printf '%s\n' "$signature"
    printf '%s\n' "$signature" | grep -Fx 'Signature=adhoc' >/dev/null || exit 1
    for notice in LICENSE THIRD-PARTY-NOTICES.md BRANDING.md BRANDING.en.md Brand/LICENSE; do
        cmp "$ROOT/$notice" "$resources/$notice" || exit 1
    done
    printf 'Bundle, Signatur und Hinweise geprüft. Deutsch und Englisch wurden im Build geprüft.\n'
)

geometry_warnings() {
    awk '
        /^[[:space:]]*Test (Case|Suite)[[:space:]]/ { next }
        {
            line = tolower($0)
            invalid_number = "(^|[^[:alnum:]_])(nan|infinity|non[-[:space:]]finite)([^[:alnum:]_]|$)"
            if (line ~ /invalid frame dimension|negative or non[-[:space:]]finite|invalid geometry/ ||
                (line ~ /geometry|(^|[^[:alnum:]_])(frame|position|size)([^[:alnum:]_]|$)/ &&
                 line ~ invalid_number) ||
                line ~ /onchange.*multiple times per frame/) {
                if (!seen[$0]++) print
            }
        }
    ' "$@"
}

report() {
    local rc=0 build_log="$LOG_DIR/04-release-build.log" test_log="$LOG_DIR/07-tests.log"
    if [ "$build_started" -eq 1 ]; then
        awk '
            match($0, /(^|[[:space:]])(warning|Warning):[[:space:]]*/) {
                message = substr($0, RSTART + RLENGTH)
                sub(/[[:space:]]+$/, "", message)
                if (length(message)) print message
            }
        ' "$build_log" | sort -u > "$LOG_DIR/build-warnings.txt" || return 1
        awk 'END { printf "Unterschiedliche Buildwarnungen nach Meldungstext: %d\n", NR }' "$LOG_DIR/build-warnings.txt"
        cat "$LOG_DIR/build-warnings.txt"
    else
        printf 'Buildwarnungen nicht ausgewertet. Der Build wurde nicht gestartet.\n'
    fi
    if [ "$tests_started" -eq 0 ]; then
        printf 'XCTest und SwiftUI-Geometriewarnungen nicht ausgewertet. Die Tests wurden nicht gestartet.\n'
        return 0
    fi

    printf '\nXCTest-Gesamtergebnis\n'
    awk '
        /^Test Suite '\''All tests'\'' (passed|failed) at / {
            suite = $0
            summary = ""
            if (getline > 0 && $0 ~ /Executed [0-9]+ tests?/) summary = $0
        }
        END {
            if (suite == "" || summary == "") {
                print "Kein vollständiger XCTest-Abschluss im Protokoll."
                exit 1
            }
            print suite
            print summary
            if (suite ~ / failed at /) exit 1
        }
    ' "$test_log" || rc=1
    awk '
        /^Test Case / && / (passed|failed|skipped) \(/ {
            name = $0
            sub(/ (passed|failed|skipped) \(.*/, "", name)
            if ($0 ~ / failed \(/) status[name] = "failed"
            else if ($0 ~ / skipped \(/ && status[name] != "failed") status[name] = "skipped"
            else if (!(name in status)) status[name] = "passed"
        }
        END {
            for (name in status) count[status[name]]++
            printf "Bestanden %d | Fehlgeschlagen %d | Übersprungen %d (Testfälle, eindeutig)\n",
                   count["passed"], count["failed"], count["skipped"]
        }
    ' "$test_log" || rc=1

    printf '\nFehlgeschlagene und übersprungene Tests mit Diagnosen\n'
    awk '
        /^Test Case / && / (failed|skipped) \(/ ||
        /Test skipped -|: error: -\[/ ||
        /(^|[[:space:]])(Fatal error|error):/ {
            if (!seen[$0]++) { print; found = 1 }
        }
        END { if (!found) print "Keine entsprechenden Meldungen im Testprotokoll." }
    ' "$test_log" || rc=1

    printf '\nSwiftUI-Geometriewarnungen im Build- und Testprotokoll\n'
    if geometry_warnings "$build_log" "$test_log" > "$LOG_DIR/geometry-warnings.txt"; then
        if [ -s "$LOG_DIR/geometry-warnings.txt" ]; then
            cat "$LOG_DIR/geometry-warnings.txt"
            rc=1
        else
            printf 'Keine Treffer.\n'
        fi
    else
        printf 'Geometriewarnungssuche konnte nicht abgeschlossen werden.\n'
        rc=1
    fi
    return "$rc"
}

# ---------------------------------------------------------------------------
# Artifact mode: checks an existing release DMG. It never builds the product,
# never runs the product tests and never writes into the artifact, the checksum
# file or the checkout. Everything it creates lives in one temporary directory.
# ---------------------------------------------------------------------------
unverified=0
MOUNT=""

artifact_cleanup() {
    if [ -n "$MOUNT" ] && mount | grep -F " on $MOUNT " >/dev/null 2>&1; then
        hdiutil detach -quiet "$MOUNT" || hdiutil detach -force -quiet "$MOUNT"
    fi
    if [ -n "$MOUNT" ] && mount | grep -F " on $MOUNT " >/dev/null 2>&1; then
        printf 'Das Image ist noch eingebunden; temporäre Dateien bleiben in %s\n' "$LOG_DIR" >&2
        return
    fi
    rm -rf "$LOG_DIR"
}

artifact_state() {
    printf '%s %s ' "$(stat -f '%z %m' "$1")" "$(shasum -a 256 "$1" | awk '{print $1}')"
}

artifact_inputs() (
    local name want file_hash file_name
    [ -e "$ARTIFACT" ] || { printf 'DMG fehlt: %s\n' "$ARTIFACT" >&2; exit 1; }
    [ -f "$ARTIFACT" ] && [ ! -L "$ARTIFACT" ] || { printf 'DMG ist keine reguläre Datei: %s\n' "$ARTIFACT" >&2; exit 1; }
    [ -r "$ARTIFACT" ] || { printf 'DMG ist nicht lesbar: %s\n' "$ARTIFACT" >&2; exit 1; }
    name="$(basename "$ARTIFACT")"
    [[ "$EXPECTED_HEAD" =~ ^[0-9a-f]{40}$ ]] || { printf 'Commit-SHA ist nicht 40-stellig hexadezimal: %s\n' "$EXPECTED_HEAD" >&2; exit 1; }
    [[ "$EXPECTED_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { printf 'Ungültige Version: %s\n' "$EXPECTED_VERSION" >&2; exit 1; }
    [[ "$EXPECTED_BUILD" =~ ^[0-9]+$ ]] || { printf 'Ungültige Buildnummer: %s\n' "$EXPECTED_BUILD" >&2; exit 1; }
    equal Dateiname "$name" "Wupsy-$EXPECTED_VERSION.dmg" || exit 1
    want=""
    if [ -n "$ARTIFACT_SHA256" ]; then
        want="$(printf '%s' "$ARTIFACT_SHA256" | tr 'A-F' 'a-f')"
        [[ "$want" =~ ^[0-9a-f]{64}$ ]] || { printf 'Ungültige SHA-256-Prüfsumme: %s\n' "$ARTIFACT_SHA256" >&2; exit 1; }
    fi
    if [ -n "$ARTIFACT_SHA256_FILE" ]; then
        [ -f "$ARTIFACT_SHA256_FILE" ] && [ ! -L "$ARTIFACT_SHA256_FILE" ] || { printf 'Prüfsummendatei fehlt oder ist keine reguläre Datei: %s\n' "$ARTIFACT_SHA256_FILE" >&2; exit 1; }
        [ "$(wc -l < "$ARTIFACT_SHA256_FILE" | tr -d ' ')" = 1 ] || { printf 'Die Prüfsummendatei muss genau eine Zeile enthalten.\n' >&2; exit 1; }
        read -r file_hash file_name < "$ARTIFACT_SHA256_FILE"
        file_hash="$(printf '%s' "$file_hash" | tr 'A-F' 'a-f')"
        file_name="${file_name#\*}"
        [[ "$file_hash" =~ ^[0-9a-f]{64}$ ]] || { printf 'Ungültige Prüfsumme in der Prüfsummendatei.\n' >&2; exit 1; }
        equal 'Dateiname in der Prüfsummendatei' "$file_name" "$name" || exit 1
        if [ -n "$want" ] && [ "$want" != "$file_hash" ]; then
            printf 'Widerspruch: --sha256 und Prüfsummendatei nennen verschiedene Werte.\n' >&2
            exit 1
        fi
        want="$file_hash"
    fi
    printf 'DMG %s\nErwartete SHA-256 %s\n' "$name" "$want"
    printf '%s\n' "$want" > "$LOG_DIR/erwartete-sha256.txt"
)

artifact_preflight() (
    sw_vers || exit 1
    for tool in xcrun codesign hdiutil plutil shasum python3; do
        command -v "$tool" >/dev/null || { printf 'Werkzeug fehlt: %s\n' "$tool" >&2; exit 1; }
    done
    equal Architektur "$(uname -m)" arm64 || exit 1
    equal HEAD "$(git rev-parse HEAD)" "$EXPECTED_HEAD" || exit 1
    local dirty
    dirty="$(git status --porcelain --untracked-files=no)" || exit 1
    if [ -n "$dirty" ]; then
        printf 'Der Checkout hat Änderungen an verfolgten Dateien; die Quellstandzuordnung wäre nicht belastbar:\n%s\n' "$dirty" >&2
        exit 1
    fi
    for path in VERSION scripts/config.sh scripts/verify-app.py scripts/verify-dmg.py scripts/release-acceptance.py; do
        if [ ! -r "$path" ]; then
            printf 'Datei fehlt oder ist nicht lesbar: %s\n' "$path" >&2
            exit 1
        fi
    done
    source scripts/config.sh || exit 1
    equal Version "$VERSION" "$EXPECTED_VERSION" || exit 1
    equal Build "$BUILD_NUMBER" "$EXPECTED_BUILD" || exit 1
    printf 'Checkout sauber. Kein Build und kein Testlauf in diesem Modus.\n'
)

artifact_checksum() (
    local want got
    want="$(cat "$LOG_DIR/erwartete-sha256.txt")" || exit 1
    got="$(shasum -a 256 "$ARTIFACT" | awk '{print $1}')" || exit 1
    artifact_state "$ARTIFACT" > "$LOG_DIR/dmg-vorher.txt" || exit 1
    equal SHA-256 "$got" "$want" || exit 1
)

artifact_hdiutil_verify() { hdiutil verify "$ARTIFACT"; }

artifact_attach() (
    hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$MOUNT" "$ARTIFACT" || exit 1
    mount | grep -F " on $MOUNT " | grep -F 'read-only' >/dev/null || {
        printf 'Das Image ist nicht schreibgeschützt eingebunden.\n' >&2
        exit 1
    }
    ls -A "$MOUNT"
)

artifact_layout() (
    local image="$ARTIFACT"
    if ! "$LAYOUT_PYTHON_BIN" -c 'import ds_store, mac_alias' >/dev/null 2>&1; then
        printf 'Layoutwerkzeuge (ds-store, mac-alias) fehlen für %s. Übergeben Sie --layout-python.\n' "$LAYOUT_PYTHON_BIN" >&2
        exit 77
    fi
    "$LAYOUT_PYTHON_BIN" scripts/verify-dmg.py "$MOUNT" "$EXPECTED_VERSION" "$EXPECTED_BUILD" "$image"
)

artifact_minos() (
    local out minos
    out="$(xcrun vtool -show-build "$APP/Contents/MacOS/Wupsy")" || exit 1
    printf '%s\n' "$out"
    minos="$(printf '%s\n' "$out" | awk '$1 == "minos" { print $2 }')"
    equal 'Mindestversion macOS (Mach-O)' "$minos" "$MACOS_DEPLOYMENT_TARGET" || exit 1
)

artifact_unchanged() (
    local before after
    before="$(cat "$LOG_DIR/dmg-vorher.txt")" || exit 1
    after="$(artifact_state "$ARTIFACT")" || exit 1
    equal 'DMG (Größe, Änderungszeit, SHA-256)' "$after" "$before" || exit 1
    if [ -n "$ARTIFACT_SHA256_FILE" ]; then
        equal Prüfsummendatei "$(shasum -a 256 "$ARTIFACT_SHA256_FILE" | awk '{print $1}')" "$(cat "$LOG_DIR/sha256-datei-vorher.txt")" || exit 1
    fi
)

artifact_detach() (
    hdiutil detach -quiet "$MOUNT" || exit 1
    if mount | grep -F " on $MOUNT " >/dev/null; then
        printf 'Das Image ist noch eingebunden.\n' >&2
        exit 1
    fi
    printf 'Image ausgehängt.\n'
)

artifact_checkout_clean() (
    local dirty
    dirty="$(git status --porcelain --untracked-files=normal)" || exit 1
    if [ -n "$dirty" ]; then
        printf 'Der Checkout wurde verändert:\n%s\n' "$dirty" >&2
        exit 1
    fi
    printf 'Checkout unverändert.\n'
)

if [ "$MODE" = artifact ]; then
    export PYTHONDONTWRITEBYTECODE=1
    trap artifact_cleanup EXIT
    MOUNT="$(cd "$LOG_DIR" && pwd -P)/mount"
    mkdir "$MOUNT" || exit 1
    if [ -n "$ARTIFACT_SHA256_FILE" ] && [ -f "$ARTIFACT_SHA256_FILE" ]; then
        shasum -a 256 "$ARTIFACT_SHA256_FILE" | awk '{print $1}' > "$LOG_DIR/sha256-datei-vorher.txt"
    fi
    printf 'Artefaktprüfung (kein Build, kein Testlauf)\n'
    ok=1
    attached=0
    for entry in 01-eingaben:artifact_inputs 02-ausgangslage:artifact_preflight \
                 03-pruefsumme:artifact_checksum 04-dmg-integritaet:artifact_hdiutil_verify \
                 05-dmg-einbindung:artifact_attach; do
        if [ "$ok" -eq 1 ]; then
            run "${entry%%:*}" "${entry#*:}" || ok=0
        else
            skip "${entry%%:*}" 'Eine vorherige Prüfung ist fehlgeschlagen.'
        fi
    done
    mount | grep -F " on $MOUNT " >/dev/null 2>&1 && attached=1
    if [ "$ok" -eq 1 ]; then
        APP="$MOUNT/Wupsy.app"
        source scripts/config.sh
        # Layout and contents of the image. Missing tools are reported, never passed.
        printf '\n== 06-dmg-layout ==\n'
        artifact_layout 2>&1 | tee "$LOG_DIR/06-dmg-layout.log"
        rc=${PIPESTATUS[0]}
        steps+=(06-dmg-layout)
        if [ "$rc" -eq 0 ]; then codes+=(0)
        elif [ "$rc" -eq 77 ]; then codes+=("nicht verifiziert"); unverified=1
        else codes+=("$rc"); failed=1; printf 'FEHLER [06-dmg-layout] Exit-Code %s\n' "$rc"; fi
        run 07-app-bundle-signatur verify_app
        run 08-app-mindestversion artifact_minos
    else
        for step in 06-dmg-layout 07-app-bundle-signatur 08-app-mindestversion; do
            skip "$step" 'Eine vorherige Prüfung ist fehlgeschlagen.'
        done
    fi
    if [ "$attached" -eq 1 ]; then run 09-dmg-aushaengen artifact_detach; else skip 09-dmg-aushaengen 'Das Image wurde nicht eingebunden.'; fi
    if [ -f "$LOG_DIR/dmg-vorher.txt" ]; then run 10-artefakt-unveraendert artifact_unchanged; else skip 10-artefakt-unveraendert 'Es liegt kein Zustand vor der Prüfung vor.'; fi
    run 11-checkout-unveraendert artifact_checkout_clean
    # Manual acceptance: only read, never created or derived from the technical checks.
    # It must belong to exactly this candidate (SHA-256 as verified in step 03).
    if [ -n "$ACCEPTANCE_FILE" ]; then
        if [ -s "$LOG_DIR/erwartete-sha256.txt" ]; then
            run 12-manuelle-abnahme python3 scripts/release-acceptance.py check "$ACCEPTANCE_FILE" \
                "$EXPECTED_HEAD" "$EXPECTED_VERSION" "$EXPECTED_BUILD" "$(cat "$LOG_DIR/erwartete-sha256.txt")"
        else
            skip 12-manuelle-abnahme 'Es liegt keine geprüfte Prüfsumme des Kandidaten vor.'
            failed=1
        fi
    else
        skip 12-manuelle-abnahme 'Nicht geprüft (--nur-technisch).'
    fi
    if [ -n "$ACCEPTANCE_TEMPLATE" ]; then
        if [ "$failed" -eq 0 ] && [ "$unverified" -eq 0 ]; then
            run 13-abnahmevorlage python3 scripts/release-acceptance.py template "$ACCEPTANCE_TEMPLATE" \
                "$EXPECTED_HEAD" "$EXPECTED_VERSION" "$EXPECTED_BUILD" "$(cat "$LOG_DIR/erwartete-sha256.txt")"
        else
            skip 13-abnahmevorlage 'Die technische Prüfung ist nicht vollständig bestanden.'
        fi
    fi
    if [ "$TECHNICAL_ONLY" -eq 1 ]; then verdict_mode=technisch; else verdict_mode=abnahme; fi
    result="$(python3 scripts/release-acceptance.py verdict --failed "$failed" --unverified "$unverified" --mode "$verdict_mode")"
    verdict_code=$?
    if [ -z "$result" ] || [ "$verdict_code" -eq 2 ]; then result='FEHLGESCHLAGEN (Gesamtauswertung nicht möglich)'; verdict_code=1; fi
    {
        printf '\n%-30s %s\n' 'Prüfschritt' 'Exit-Code'
        for ((i=0; i<${#steps[@]}; i++)); do
            printf '%-30s %s\n' "${steps[$i]}" "${codes[$i]}"
        done
        printf '%-30s %s\n' 'Gesamtergebnis' "$result"
        if [ "$TECHNICAL_ONLY" -eq 1 ]; then
            printf '\nKEINE RELEASE-FREIGABE: Die manuelle Abnahme wurde nicht geprüft (--nur-technisch).\n'
        fi
        if [ "$unverified" -ne 0 ]; then
            printf '\nKEINE VOLLSTÄNDIGE FREIGABE: Das DMG-Layout ist nicht verifiziert. Auch eine bestandene\n'
            printf 'manuelle Abnahme wertet das nicht auf; Layoutwerkzeuge bereitstellen und neu prüfen.\n'
        fi
        printf '\nUmfang: Diese Prüfung betrachtet nur das übergebene Artefakt. Sie startete weder einen\n'
        printf 'Produkt-Build noch einen Testlauf und ersetzt weder den CI-Testlauf noch die Prüfung auf\n'
        printf 'physischer Apple-Silicon-Hardware, den Update-Test oder die VoiceOver-Prüfungen. Die\n'
        printf 'manuelle Abnahme wird nur gelesen (Schritt 12), nie erzeugt. Die Freigabe bleibt beim\n'
        printf 'Projektverantwortlichen.\n'
        printf 'Quellstand: Das Artefakt enthält keine Commit-Angabe. Belegt sind nur der erwartete SHA\n'
        printf '(Checkout-HEAD), Version und Build der Konfiguration, die Hinweisdateien (byteidentisch\n'
        printf 'zum Checkout) und die übergebene Prüfsumme. Ein Beweis des Bauquellstands ist das nicht.\n'
    } | tee "$LOG_DIR/00-zusammenfassung.log"
    exit "$verdict_code"
fi

printf 'Protokolle %s\n' "$LOG_DIR"
if run 01-ausgangslage preflight; then
    run 02-formatierung /bin/bash scripts/format.sh --check
    run 03-git-diff diff_check
    build_started=1
    if run 04-release-build /bin/bash scripts/build-app.sh; then
        if run 05-app-bundle-signatur verify_app; then
            if run 06-app-registrierung "$LSREGISTER" -f "$APP"; then
                tests_started=1
                run 07-tests swift test --build-system swiftbuild --jobs 2
            else
                skip 07-tests 'Die App-Registrierung ist fehlgeschlagen.'
            fi
        else
            skip 06-app-registrierung 'Die Bundle- oder Signaturprüfung ist fehlgeschlagen.'
            skip 07-tests 'Es liegt keine geprüfte und registrierte Release-App vor.'
        fi
    else
        skip 05-app-bundle-signatur 'Der Release-Build ist fehlgeschlagen.'
        skip 06-app-registrierung 'Es liegt kein erfolgreicher Release-Build vor.'
        skip 07-tests 'Es liegt kein erfolgreicher Release-Build vor.'
    fi
else
    for step in 02-formatierung 03-git-diff 04-release-build 05-app-bundle-signatur 06-app-registrierung 07-tests; do
        skip "$step" 'Die Prüfung der Ausgangslage ist fehlgeschlagen.'
    done
fi

run 08-auswertung report
run 09-git-status git status --short --branch --untracked-files=normal

{
    printf '\n%-30s %s\n' 'Prüfschritt' 'Exit-Code'
    for ((i=0; i<${#steps[@]}; i++)); do
        printf '%-30s %s\n' "${steps[$i]}" "${codes[$i]}"
    done
    printf '%-30s %s\n' 'Gesamtergebnis' "$failed"
    printf '\nKEINE VOLLSTÄNDIGE RELEASE-FREIGABE: Dieser Vollmodus ist eine Entwicklungs- und VM-Prüfung.\n'
    printf 'Er prüft weder ein CI-Artefakt noch die manuelle Abnahme (siehe --artifact).\n'
    printf '\nProtokolle %s\n' "$LOG_DIR"
    if [ -d "$APP" ]; then printf 'Release-App %s\n' "$APP"; fi
} | tee "$LOG_DIR/00-zusammenfassung.log" || failed=1

exit "$failed"
