#!/bin/bash
# Signing key for Wupsy updates: login keychain plus an encrypted copy in KeePassXC.
# Only the maintainer runs this for the production key, in an own terminal window.
#   update-key.sh create                      new key in the login keychain
#   update-key.sh public                      prints the public key
#   update-key.sh backup <database.kdbx>      copies the key into a new KeePassXC entry
#   update-key.sh check-backup <database.kdbx>  proves that the copy can sign
#   update-key.sh restore <database.kdbx>     only on a Mac without this key
# Options: --account <name> (default from update-settings.json), --entry <title>,
#          --key-file <file> (key file of the database)
# The private key is never shown, never an argument and never written unencrypted.
# It passes only through this shell's memory and pipes. Here-strings are avoided
# because the system bash writes them to a temporary file.
set -euo pipefail
set +x
umask 077
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SERVICE="https://sparkle-project.org"
ATTACHMENT="sparkle-private-key"
KEEPASS="/Applications/KeePassXC.app/Contents/MacOS/keepassxc-cli"
# Tools of the official Sparkle 2.11.1 package (checksum in Package.swift).
GENERATE_KEYS_SHA256=c37679f98d9121981cf7b2d18592fdc8b44931bffa604acf10c9e11791b6222e
SIGN_UPDATE_SHA256=43c249771bafc3aa581228abae00731a012d324691b8292860896635050be76b
fail() { printf 'ABBRUCH: %s\n' "$*" >&2; exit 1; }
usage() { sed -n '4,10p' "$0" | cut -c 3- >&2; exit 2; }
tool() {
    local path
    path="$(find "$ROOT/.build/artifacts" -path '*/Sparkle/bin/'"$1" -not -path '*/old_dsa_scripts/*' 2>/dev/null | head -n 1)"
    [ -n "$path" ] || fail "$1 fehlt. Bitte zuerst einmal ausführen: swift package --disable-keychain --disable-netrc resolve"
    [ "$(shasum -a 256 "$path" | cut -d ' ' -f 1)" = "$2" ] || fail "$1 ist nicht das offizielle Werkzeug aus Sparkle 2.11.1."
    printf '%s' "$path"
}
crypto() { xcrun swift "$ROOT/scripts/update-crypto.swift" "$@"; }

[ $# -ge 1 ] || usage
COMMAND="$1"; shift
ACCOUNT="$(/usr/bin/plutil -extract keychainAccount raw -o - "$ROOT/scripts/update-settings.json")"
ENTRY="" DATABASE="" OPTIONS=()
while [ $# -gt 0 ]; do
    case "$1" in
        --account|--entry|--key-file)
            [ $# -ge 2 ] || usage
            case "$1" in
                --account) ACCOUNT="$2" ;;
                --entry) ENTRY="$2" ;;
                --key-file) OPTIONS+=(--key-file "$2") ;;
            esac
            shift 2 ;;
        -*) usage ;;
        *) [ -z "$DATABASE" ] || usage; DATABASE="$1"; shift ;;
    esac
done
[[ "$ACCOUNT" =~ ^[a-z0-9-]+$ ]] || fail 'Ungültiger Kontoname.'
[ -n "$ENTRY" ] || ENTRY="Sparkle-Signaturschlüssel ($ACCOUNT)"
GENERATE="$(tool generate_keys $GENERATE_KEYS_SHA256)"
SIGN="$(tool sign_update $SIGN_UPDATE_SHA256)"
# Reads attributes only; macOS asks for nothing.
exists() { security find-generic-password -s "$SERVICE" -a "$ACCOUNT" > /dev/null 2>&1; }
public() {
    exists || fail "Im Schlüsselbund gibt es keinen Schlüssel für das Konto $ACCOUNT."
    "$GENERATE" --account "$ACCOUNT" -p
}
is_key() { [[ "$1" =~ ^[A-Za-z0-9+/]{43}=$ ]]; }
needs_database() {
    [ -n "$DATABASE" ] || usage
    [ -f "$DATABASE" ] || fail "Datenbank nicht gefunden: $DATABASE"
    [ -x "$KEEPASS" ] || fail 'KeePassXC ist nicht unter /Applications installiert.'
    codesign --verify --strict -R='anchor apple generic and certificate leaf[subject.OU] = "G2S7P7J672"' \
        /Applications/KeePassXC.app || fail 'KeePassXC hat keine gültige Signatur des Herstellers.'
}
keepass() {
    local action="$1"; shift
    "$KEEPASS" "$action" ${OPTIONS[@]+"${OPTIONS[@]}"} "$@"
}
# Reads the copy from the database into KEY and derives its public key.
read_copy() {
    printf 'KeePassXC fragt jetzt nach dem Kennwort der Datenbank.\n' >&2
    KEY="$(keepass attachment-export --stdout "$DATABASE" "$ENTRY" "$ATTACHMENT")" \
        || fail 'Die Kopie konnte nicht gelesen werden.'
    is_key "$KEY" || { KEY=""; fail 'Der Anhang in der Datenbank ist kein gültiger Schlüssel.'; }
    COPY_PUBLIC="$(printf '%s' "$KEY" | crypto public)"
}

case "$COMMAND" in
create)
    [ -z "$DATABASE" ] || usage
    exists && fail "Für das Konto $ACCOUNT gibt es schon einen Schlüssel. Es wurde nichts verändert."
    "$GENERATE" --account "$ACCOUNT" > /dev/null || fail 'Der Schlüssel wurde nicht erzeugt.'
    printf 'Schlüssel im Anmeldeschlüsselbund erzeugt, Konto %s.\nÖffentlicher Schlüssel (darf jeder sehen):\n%s\n' "$ACCOUNT" "$(public)"
    ;;
public)
    [ -z "$DATABASE" ] || usage
    public
    ;;
backup)
    needs_database
    PUBLIC="$(public)"
    printf 'macOS fragt jetzt, ob „security" auf den Schlüssel zugreifen darf.\nGemeint ist das Passwort für den Schlüsselbund „Anmeldung", also dein Benutzerkennwort am Mac.\nBitte eingeben und „Erlauben" wählen, nicht „Immer erlauben".\n'
    KEY="$(security find-generic-password -s "$SERVICE" -a "$ACCOUNT" -w)" || fail 'Der Zugriff wurde nicht erlaubt.'
    is_key "$KEY" || { KEY=""; fail 'Der Eintrag im Schlüsselbund ist kein gültiger Schlüssel.'; }
    [ "$(printf '%s' "$KEY" | crypto public)" = "$PUBLIC" ] || { KEY=""; fail 'Privater und öffentlicher Schlüssel passen nicht zusammen.'; }
    printf 'KeePassXC fragt nun zweimal nach dem Kennwort der Datenbank.\n'
    keepass add --username "$ACCOUNT" --url "$SERVICE" --notes "Oeffentlicher Schluessel: $PUBLIC" "$DATABASE" "$ENTRY" \
        || { KEY=""; fail 'Der Eintrag wurde nicht angelegt. Gibt es ihn schon?'; }
    keepass attachment-import "$DATABASE" "$ENTRY" "$ATTACHMENT" <(printf '%s' "$KEY") \
        || { KEY=""; fail 'Der Schlüssel wurde nicht gespeichert. Bitte den leeren Eintrag in KeePassXC löschen.'; }
    KEY=""
    printf 'Gespeichert als „%s". Bitte jetzt mit check-backup prüfen.\n' "$ENTRY"
    ;;
check-backup)
    needs_database
    PUBLIC="$(public)"
    read_copy
    [ "$COPY_PUBLIC" = "$PUBLIC" ] || { KEY=""; fail 'Die Kopie gehört zu einem anderen öffentlichen Schlüssel.'; }
    WORK="$(mktemp -d)"
    trap 'rm -rf "$WORK"' EXIT
    head -c 4096 /dev/urandom > "$WORK/probe.bin"
    SIGNATURE="$(printf '%s\n' "$KEY" | "$SIGN" --ed-key-file - -p "$WORK/probe.bin")" || SIGNATURE=""
    KEY=""
    [[ "$SIGNATURE" =~ ^[A-Za-z0-9+/]{86}==$ ]] || fail 'Mit der Kopie konnte nicht signiert werden.'
    crypto verify "$PUBLIC" "$SIGNATURE" "$WORK/probe.bin" > /dev/null || fail 'Die Signatur der Kopie ist ungültig.'
    printf 'x' >> "$WORK/probe.bin"
    ! crypto verify "$PUBLIC" "$SIGNATURE" "$WORK/probe.bin" > /dev/null 2>&1 || fail 'Die Gegenprobe ist fehlgeschlagen.'
    printf 'BESTANDEN: Die Kopie in KeePassXC ist vollständig und kann gültig signieren.\nÖffentlicher Schlüssel: %s\n' "$PUBLIC"
    ;;
restore)
    needs_database
    exists && fail "Für das Konto $ACCOUNT gibt es schon einen Schlüssel. Es wurde nichts verändert."
    read_copy
    "$GENERATE" --account "$ACCOUNT" -f <(printf '%s' "$KEY") > /dev/null || { KEY=""; fail 'Der Schlüssel wurde nicht wiederhergestellt.'; }
    KEY=""
    [ "$(public)" = "$COPY_PUBLIC" ] || fail 'Der wiederhergestellte Schlüssel weicht ab.'
    printf 'Wiederhergestellt im Anmeldeschlüsselbund, Konto %s.\nÖffentlicher Schlüssel: %s\n' "$ACCOUNT" "$COPY_PUBLIC"
    ;;
*) usage ;;
esac
