#!/usr/bin/env python3
"""Manual release acceptance file: template, check and overall verdict.

Used by scripts/verify-release-vm.sh --artifact. Standard library only.
This tool never confirms an acceptance: a template is always pending, and
`check` only reads what the maintainer wrote.

  release-acceptance.py template <file> <commit> <version> <build> <dmg-sha256>
  release-acceptance.py check <file> <commit> <version> <build> <dmg-sha256>
  release-acceptance.py verdict --failed 0|1 --unverified 0|1 --mode abnahme|technisch

Exit codes: template 0 written, 1 refused or failed, 2 bad call.
check 0 accepted, 1 not accepted (pending, failed, invalid, incomplete, mismatch), 2 bad call.
verdict 0 complete release check passed, 1 failed, 3 partly unverified (no approval),
4 technical-only check passed (no release approval), 2 bad call.
"""
import json
import os
import re
import sys
from datetime import date

FORMAT = 'wupsy-release-acceptance-1'
AREA_RESULTS = ('pending', 'passed', 'failed', 'not-applicable')
OVERALL_RESULTS = ('pending', 'passed', 'failed')
# Binding base set. More areas may be added per release; none of these may be removed.
CORE_AREAS = (
    ('installation-start', 'Installation, Programmstart und grundlegende Bedienung'),
    ('wiedergabe-editor', 'Wallpaper-Wiedergabe und Editor'),
    ('kompatibilitaet-darstellung', 'Kompatibilität und Darstellung auf dem Zielsystem'),
    ('update-benutzerdaten', 'Update und Erhalt vorhandener Benutzerdaten'),
    ('release-spezifisch', 'Release-spezifische Funktionen laut Release Notes'),
)
TOP_KEYS = {'format', 'candidate', 'result', 'confirmedBy', 'confirmedOn', 'areas'}
CANDIDATE_KEYS = {'commit', 'version', 'build', 'dmgSha256'}
AREA_KEYS = {'id', 'title', 'result', 'reason', 'note'}


class FormatError(ValueError):
    pass


def candidate_problems(commit, version, build, sha256):
    problems = []
    if not re.fullmatch(r'[0-9a-f]{40}', str(commit)):
        problems.append('Commit-ID ist nicht 40-stellig hexadezimal (Kleinbuchstaben)')
    if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', str(version)):
        problems.append('Version ist ungültig')
    if not re.fullmatch(r'[0-9]+', str(build)):
        problems.append('Buildnummer ist ungültig')
    if not re.fullmatch(r'[0-9a-f]{64}', str(sha256)):
        problems.append('DMG-Prüfsumme ist nicht 64-stellig hexadezimal (Kleinbuchstaben)')
    return problems


def make_template(commit, version, build, sha256):
    problems = candidate_problems(commit, version, build, sha256)
    if problems:
        raise FormatError('; '.join(problems))
    return {
        'format': FORMAT,
        'candidate': {'commit': commit, 'version': version, 'build': build, 'dmgSha256': sha256},
        'result': 'pending',
        'confirmedBy': None,
        'confirmedOn': None,
        'areas': [{'id': i, 'title': t, 'result': 'pending', 'reason': None} for i, t in CORE_AREAS],
    }


def write_template(path, commit, version, build, sha256):
    """Create the template; never overwrite an existing file."""
    text = json.dumps(make_template(commit, version, build, sha256), indent=2, ensure_ascii=False) + '\n'
    with open(path, 'x', encoding='utf-8') as handle:
        handle.write(text)


def _no_duplicates(pairs):
    seen = {}
    for key, value in pairs:
        if key in seen:
            raise FormatError(f'Doppelter Schlüssel {key!r}')
        seen[key] = value
    return seen


def load(path):
    try:
        with open(path, 'r', encoding='utf-8') as handle:
            return json.loads(handle.read(), object_pairs_hook=_no_duplicates)
    except (OSError, UnicodeDecodeError) as error:
        raise FormatError(f'Abnahmedatei nicht lesbar: {error}')
    except json.JSONDecodeError as error:
        raise FormatError(f'Abnahmedatei ist kein gültiges JSON: {error}')


def _text(value):
    return isinstance(value, str) and value.strip() != ''


def evaluate(data, commit, version, build, sha256):
    """Return (status, problems). status: accepted | pending | failed | invalid.

    Only `accepted` is a successful manual acceptance for exactly this candidate."""
    invalid, open_items = [], []
    if not isinstance(data, dict):
        return 'invalid', ['Oberste Ebene ist kein Objekt']
    extra = set(data) - TOP_KEYS
    missing = TOP_KEYS - set(data)
    if extra:
        invalid.append(f'Unbekannte Felder: {sorted(extra)}')
    if missing:
        invalid.append(f'Fehlende Felder: {sorted(missing)}')
    if invalid:
        return 'invalid', invalid
    if data['format'] != FORMAT:
        invalid.append(f'Nicht unterstütztes Format {data["format"]!r}')

    cand = data['candidate']
    if not isinstance(cand, dict) or set(cand) != CANDIDATE_KEYS:
        invalid.append('Kandidatenangaben unvollständig oder mit unbekannten Feldern')
    else:
        want = {'commit': commit, 'version': version, 'build': build, 'dmgSha256': sha256}
        for key, label in (('commit', 'Commit-ID'), ('version', 'Version'),
                           ('build', 'Buildnummer'), ('dmgSha256', 'DMG-Prüfsumme')):
            if not isinstance(cand[key], str) or cand[key] != want[key]:
                invalid.append(f'{label} passt nicht zum geprüften Kandidaten '
                               f'(Datei {cand[key]!r}, erwartet {want[key]!r})')

    overall = data['result']
    if overall not in OVERALL_RESULTS:
        invalid.append(f'Ungültiges Gesamtergebnis {overall!r}')
    by, on = data['confirmedBy'], data['confirmedOn']
    if on is not None:
        try:
            if not isinstance(on, str) or not re.fullmatch(r'\d{4}-\d{2}-\d{2}', on):
                raise ValueError
            date.fromisoformat(on)
        except ValueError:
            invalid.append(f'Ungültiges Bestätigungsdatum {on!r} (erwartet JJJJ-MM-TT)')
    if by is not None and not _text(by):
        invalid.append('Bestätigende Person ist leer oder kein Text')

    areas = data['areas']
    results = []
    if not isinstance(areas, list) or not areas:
        invalid.append('Keine Prüfbereiche')
        areas = []
    ids = set()
    for index, area in enumerate(areas):
        name = f'Bereich {index + 1}'
        if not isinstance(area, dict):
            invalid.append(f'{name}: kein Objekt')
            continue
        if set(area) - AREA_KEYS or not {'id', 'title', 'result'} <= set(area):
            invalid.append(f'{name}: Felder fehlen oder sind unbekannt')
            continue
        if not _text(area['id']) or not _text(area['title']):
            invalid.append(f'{name}: id oder title leer')
            continue
        name = f'Bereich {area["id"]}'
        if area['id'] in ids:
            invalid.append(f'{name}: doppelt')
        ids.add(area['id'])
        result = area['result']
        if result not in AREA_RESULTS:
            invalid.append(f'{name}: ungültiges Ergebnis {result!r}')
            continue
        results.append(result)
        if result == 'not-applicable' and not _text(area.get('reason')):
            invalid.append(f'{name}: „nicht zutreffend“ braucht eine Begründung (reason)')
        if result == 'pending':
            open_items.append(f'{name}: ausstehend')
        if result == 'failed':
            open_items.append(f'{name}: fehlgeschlagen')
    for core_id, _ in CORE_AREAS:
        if core_id not in ids:
            invalid.append(f'Pflichtbereich {core_id} fehlt')

    if invalid:
        return 'invalid', invalid
    any_failed = 'failed' in results
    any_pending = 'pending' in results
    if overall == 'passed':
        contradictions = []
        if any_failed:
            contradictions.append('Gesamtergebnis „passed“, aber ein Bereich ist fehlgeschlagen')
        if any_pending:
            contradictions.append('Gesamtergebnis „passed“, aber ein Bereich ist ausstehend')
        if 'passed' not in results:
            contradictions.append('Gesamtergebnis „passed“, aber kein Bereich ist bestanden')
        if not _text(by):
            contradictions.append('Gesamtergebnis „passed“ ohne bestätigende Person')
        if on is None:
            contradictions.append('Gesamtergebnis „passed“ ohne Bestätigungsdatum')
        if contradictions:
            return 'invalid', contradictions
        return 'accepted', []
    if overall == 'failed':
        if not any_failed:
            return 'invalid', ['Gesamtergebnis „failed“, aber kein Bereich ist fehlgeschlagen']
        return 'failed', open_items
    # overall pending
    if by is not None or on is not None:
        return 'invalid', ['Gesamtergebnis „pending“, aber Person oder Datum sind eingetragen']
    if any_failed:
        return 'invalid', ['Gesamtergebnis „pending“, aber ein Bereich ist fehlgeschlagen']
    return 'pending', open_items or ['Gesamtergebnis nicht bestätigt']


STATUS_TEXT = {
    'accepted': 'Manuelle Abnahme bestätigt',
    'pending': 'Manuelle Abnahme AUSSTEHEND',
    'failed': 'Manuelle Abnahme FEHLGESCHLAGEN',
    'invalid': 'Manuelle Abnahme UNGÜLTIG oder passt nicht zum Kandidaten',
}


def check_file(path, commit, version, build, sha256):
    problems = candidate_problems(commit, version, build, sha256)
    if problems:
        raise FormatError('Aufruf: ' + '; '.join(problems))
    try:
        data = load(path)
    except FormatError as error:
        return 'invalid', [str(error)]
    return evaluate(data, commit, version, build, sha256)


def verdict(failed, unverified, mode):
    """Overall result of an artifact check as (text, exit code).

    A failure always wins (exit 1), also over unverified parts. Exit 3 is never a release
    approval, whatever the manual acceptance says; only exit 0 is a complete one."""
    if failed:
        return 'FEHLGESCHLAGEN (Exit-Code 1)', 1
    if unverified:
        return ('UNVOLLSTÄNDIG GEPRÜFT, KEINE RELEASE-FREIGABE (Exit-Code 3): Teile der technischen '
                'Prüfung (DMG-Layout) sind nicht verifiziert'), 3
    if mode == 'technisch':
        return ('NUR TECHNISCH GEPRÜFT, KEINE RELEASE-FREIGABE (Exit-Code 4): '
                'manuelle Abnahme nicht geprüft'), 4
    return 'VOLLSTÄNDIGE RELEASE-PRÜFUNG BESTANDEN (Exit-Code 0): technische und manuelle Prüfung', 0


def main(argv):
    command = argv[1] if len(argv) > 1 else ''
    args = argv[2:]
    try:
        if command in ('template', 'check') and len(args) == 5:
            path, commit, version, build, sha256 = args
            if command == 'template':
                write_template(path, commit, version, build, sha256)
                print(f'Abnahmevorlage geschrieben (alles ausstehend, unbestätigt): {path}')
                return 0
            status, problems = check_file(path, commit, version, build, sha256)
            print(STATUS_TEXT[status])
            for problem in problems:
                print(f'  - {problem}')
            return 0 if status == 'accepted' else 1
        if command == 'verdict' and len(args) == 6 and args[0::2] == ['--failed', '--unverified', '--mode']:
            failed, unverified, mode = args[1], args[3], args[5]
            if failed not in ('0', '1') or unverified not in ('0', '1') or mode not in ('abnahme', 'technisch'):
                raise IndexError
            text, code = verdict(failed == '1', unverified == '1', mode)
            print(text)
            return code
    except FileExistsError:
        print(f'Abnahmedatei existiert bereits und wird nicht überschrieben: {args[0]}', file=sys.stderr)
        return 1
    except FormatError as error:
        print(f'Fehler: {error}', file=sys.stderr)
        return 2 if command == 'check' else 1
    except (OSError, IndexError) as error:
        print(f'Fehler: {error}', file=sys.stderr)
        return 1 if isinstance(error, OSError) else 2
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv))
