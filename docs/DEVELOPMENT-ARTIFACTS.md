# Development artifacts

Where temporary builds, evidence, published releases and permanent check environments belong, and how long
they stay. Goal: after a release, whole build folders can be judged at once instead of single files.

The rule applies to every check section started after its introduction. Existing folders are not moved, and
the existing Sparkle labs stay unchanged in their places: their tools use fixed and composed paths. The [safety
rules for destructive check scripts](../CONTRIBUTING.md#safety-rules-for-destructive-check-scripts) apply
without exception. For the macOS 26 VM, see [storage in the VM](../CONTRIBUTING.md#storage-in-the-vm).

## Areas

The folders beside the project lie next to the checkout, on the same volume. Each is created when first needed.

| Area | Content | Lifetime | Backup |
| --- | --- | --- | --- |
| `../Wupsy-Bau/WUPSY-BAU-<id>/` | source copy with `.build`, caches, test homes, test apps and test images | temporary, until released for deletion | no, except while [needed](#backup) |
| `dist/<id>/` | `BESTAND.md`, logs, measurements, own check programs, source changes to keep | permanent | yes |
| `../Wupsy-Pruefumgebungen/<name>/` | new check environments that stay in use | until explicitly replaced | yes, with needed build products |
| `../Wupsy-Archiv/<version>/` | release evidence; published files of the kept versions | [by version](#published-releases) | yes |
| `docs/analysis/`, `docs/history/`, `docs/releases/` | local reports and release records | permanent | yes |
| `scripts/` | reusable tools | permanent | Git |

`<id>` is the section and its start date, for example `U4a-20270105`. It is unique and never reused.

**Temporary** is what can be produced again or has no further use. **Permanent** is what is still needed:
evidence, raw measurements, reports, own check programs, release evidence and check environments in use.

Complete development app bundles and build folders are not kept permanently by default. Keeping one needs a reason
in `BESTAND.md`, for example that another check or a permanent tool depends on it, or that a finding can only be
shown with exactly this binary. That a rebuild does not give the same binary is no reason by itself; version,
source state and checksum are usually enough as evidence. If it is unclear whether something is still needed, it
stays until that is clarified.

Test data, settings and caches outside the build folder are temporary too
([rules](../CONTRIBUTING.md#personal-checks-identifiers-and-test-data)).

Build products can be either:

- **Reproducible temporary build products** serve only their own section, and nothing depends on them after it.
- **Permanently needed build products** are used by a check environment or a permanent tool, directly or
  through composed paths, for example a lab program that a script copies out of `.build`. They count as part
  of that environment even if they could be built again. The folder name `.build` alone never makes something
  temporary.

The regular `.build` of the checkout stays where it is; normal builds and tests keep using it.

## Published releases

GitHub Releases is the primary archive of older published installers. Locally:

- The current published version and the one directly before it are kept with all their published files.
- Older published installers need not be kept.
- Checksums, provenance files, signed appcasts, acceptance records and publication evidence stay permanently
  for every version.
- Installers and apps that a check depends on stay regardless of their age.
- Temporary CI artifacts are no release archive, see [CI runs and their artifacts](#ci-runs-and-their-artifacts).

Before an older local installer is deleted, download it from the public GitHub release and compare it with
the stored checksum. Keep the log. If the download is missing or differs, the local file stays. Approval and
safety rules apply as for every deletion. It is accepted that older original installers may not be
recoverable if the GitHub repository is lost completely.

## CI runs and their artifacts

Binding rule. Evidence and build products of a CI run are treated differently.

- **Permanent evidence of every run:** the relevant original logs, the report, the commit hash, run and artifact IDs, sizes
  and checksums of the artifacts, and the provenance file.
- **Superseded runs:** a run is superseded when a later commit becomes the release candidate. Its DMG files and complete
  artifact archives need not be kept, packed or unpacked. The evidence above is enough.
- **Current release artifact:** the original `Wupsy-development` archive of the run that is to be released stays unchanged
  until the artifact checks and the publication are finished. Afterwards the rules for [published
  releases](#published-releases) apply.
- **Test selections:** the archives `test-selection-part-*` serve the acceptance of their run. Once the lists in them
  are saved and compared, the archives need not be kept.
- Make no further copies of build products that can be produced again. One checked copy of the current release artifact
  is enough.

This rule deletes nothing by itself. Before a later cleanup, check that the evidence is complete and that no other check
needs the file. Every deletion needs its own approval and follows the [safety
rules](../CONTRIBUTING.md#safety-rules-for-destructive-check-scripts).

## Building

- **Standard:** a new source copy inside the build folder, with its own `.build` beside its sources. Tools that
  look for `.build` in their source folder work there unchanged. Never synchronize over an older copy.
- **Direct builds:** `swift build` and `swift test` may use `--scratch-path` with a folder inside the build
  folder. This does not suit tools that expect `.build/artifacts` or `.build/out` in their source folder, such
  as `build-app.sh`, `update-release.py`, `update-key.sh` and `editor-list/check.py`.
- Never replace a build folder with a symbolic link.
- Test apps go into the build folder through `DIST_DIR`.
- A source copy without Git cannot name its commit. Record it in `BESTAND.md`. Tools that read the Git state,
  such as `sync-vm.py`, `verify-release-vm.sh` and `benchmark-slime.py`, need a real checkout.
- Use an isolated test home where it suits the purpose of the check. Do not use one if it would change the
  macOS behavior under examination. Record the choice. Real user data is used only under the
  [rules for personal checks](../CONTRIBUTING.md#personal-checks-identifiers-and-test-data).

## BESTAND.md

Every section has exactly one, in `dist/<id>/`, from its start. A new permanent check environment has its own
in its folder. Keep it current when a dependency appears.

```text
Kennung:            U4a-20270105
Zweck:              …
Status:             in Arbeit | abgenommen, Bauordner benötigt | abgenommen, Bauordner entbehrlich | Bauordner gelöscht
Bauordner:          ../Wupsy-Bau/WUPSY-BAU-U4a-20270105
Quellstand:         <Commit>, Änderungen: <Datei, SHA-256> oder keine
Wiederherstellung:  nachgewiesen am <Datum>, Protokoll <Datei> | nicht nötig, weil …
Test-Home:          isoliert | regulär, weil …
Testdaten:          <Kennungen und Ablageorte außerhalb des Bauordners, Stand der Bereinigung> oder keine
Benötigt:           <andere Abschnitte, Prüfumgebungen, Werkzeuge> oder nichts
Benötigt von:       <andere Abschnitte, Prüfumgebungen, Werkzeuge> oder nichts
Bauprodukte:        <dauerhaft benötigte Bauordner und Programme mit Nutzer> oder nur temporäre
Dauerhaft:          <Dateien mit Grund>
```

## When a build folder is dispensable

All conditions must hold. Otherwise the folder stays.

1. The section is accepted.
2. No other check and no permanently needed tool depends on the folder. Check the entries of all `BESTAND.md`
   files, text references, symbolic links and paths that scripts compose. An unclear dependency counts as one.
3. Everything permanent is copied out and compared by checksum.
4. Source changes that must be kept are proven to be completely restorable, including new files. Restore them
   from the recorded commit and the saved changes into an empty folder and compare every file with the
   original copy in both directions: content, permissions and links, without build products. A plain
   `git diff` leaves out new files. Until this succeeds and its log is saved, the source copy must not be
   deleted.

The status alone deletes nothing. Deletion needs the approval of the project maintainer and follows the safety
rules, with a literal list. The target is always the whole `WUPSY-BAU-<id>` folder, never its parent and never
a folder inside it, so its name carries the identifier. The [release
checklist](UPDATE-CHECKLISTE.md#nach-der-veröffentlichung-bauordner-prüfen) contains the regular check. A
shared deletion tool is written only when there is an actual need.

## Backup

The project maintainer makes the backups. Agents start none and change none. To be backed up are the areas
marked above, the existing measurement archive and the ignored local documents, which Git does not contain.
Virtual machines and their copies are decided separately.

Only reproducible temporary build products are left out. Permanently needed ones must be complete after a
restore, so they are backed up:

- **Existing labs:** `dist` including every `.build` still in it. These were kept on purpose. A general
  exclusion pattern for `.build` must not apply there.
- **Checkout:** `.build/artifacts`, where release tools and the Sparkle recheck find `sign_update`. The rest of
  this `.build` is reproducible.
- **New environments:** the build products named in their `BESTAND.md`.
- **`Wupsy-Bau`:** left out, except for folders with the status `Bauordner benötigt`.

The backup must preserve symbolic links, permissions and extended attributes; framework bundles and code
signatures depend on them. Restore to the original paths, because the labs use fixed ones. Tools outside the
project, such as the Python installation behind a virtual environment, are not covered by it.

Key material is separate: the production key only as described under [signing
key](releases/DISTRIBUTION.md#signing-key), and folders with test keys never unencrypted in a general backup. New key
material never goes into `Wupsy-Bau`, `dist` or the archive.
