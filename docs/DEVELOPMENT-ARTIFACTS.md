# Development artifacts

Where temporary builds, evidence, published releases and permanent check environments belong, and how long
they stay. Goal: after a development and release phase, `Wupsy-Bau` can be removed completely.

This is the leading document for storage and retention. Two subjects are kept elsewhere: the [safety rules for
destructive check scripts](../CONTRIBUTING.md#safety-rules-for-destructive-check-scripts), which apply to every
deletion without exception, and the special rules for [storage in the VMs](../CONTRIBUTING.md#storage-in-the-vm).
The rules apply to every new section. Older evidence is not moved or rewritten.

## Areas

The folders beside the project lie next to the checkout, on the same volume. Each is created when first needed.

| Area | Content | Lifetime | Backup |
| --- | --- | --- | --- |
| `../Wupsy-Bau/WUPSY-BAU-<id>/` | build products and justified additional environments: source copies, caches, test homes, test apps and test images | temporary, until released for deletion | no, except while [needed](#backup) |
| `dist/<id>/` | `BESTAND.md`, logs, measurements, own check programs, source changes to keep | permanent | yes |
| `../Wupsy-Pruefumgebungen/<name>/` | reusable check environments that stay in use | until explicitly replaced | yes, with needed build products |
| `../Wupsy-Archiv/<version>/` | release evidence; published files of the kept versions | [by version](#published-releases) | yes |
| `../Wupsy-Messdaten/<name>/` | relevant measurement series and comparison data | permanent | yes |
| `docs/analysis/`, `docs/history/`, `docs/releases/` | local reports and release records | permanent | yes |
| `scripts/` | reusable tools | permanent | Git |

`<id>` is the section and its start date, for example `U4a-20270105`. It is unique and never reused.

**Temporary** is what can be produced again or has no further use. **Permanent** is what is still needed, see
[evidence](#evidence). Tools, scripts and evidence that are still needed must not exist only in `Wupsy-Bau`. Build
products that a check environment or a permanent tool needs, directly or through composed paths, belong to that
environment and not in `Wupsy-Bau`, even if they could be built again. The folder name `.build` alone never makes
something temporary.

Complete development app bundles and build folders are not kept permanently by default. Keeping one needs a reason
in `BESTAND.md`, for example that a permanent tool depends on it, or that a finding can only be
shown with exactly this binary. That a rebuild does not give the same binary is no reason by itself; version,
source state and checksum are usually enough as evidence. If it is unclear whether something is still needed, it
stays until that is clarified.

Test data, settings and caches outside the build folder are temporary too
([rules](../CONTRIBUTING.md#personal-checks-identifiers-and-test-data)).

### Permanent check environments

- **Benchmark:** `../Wupsy-Pruefumgebungen/Benchmark-BM1/`, the independent measuring app for other Macs with sources, Git
  history, tools, the delivered disk image and `BESTAND.md`. Its tools find their own place. A rebuild at this
  place has not been tried yet; the first one downloads the Sparkle package.
- **Update labs:** `dist/U2a`, `dist/U2b.3`, `dist/U3e`, `dist/U3i.6` and `dist/V3e.1-20261230` to `dist/V3e.3-20261230`. They
  stay in their places, because their tools use fixed and composed paths. Build products in `Wupsy-Bau` that they
  used are deleted, so a new check has to build these first.
- **macOS 26 VM:** see [storage in the VMs](../CONTRIBUTING.md#storage-in-the-vm).

## Evidence

Kept permanently:

- reports and recorded acceptances
- relevant logs and measured values
- scripts to reproduce a finding and the test data they need
- relevant source changes that exist nowhere else
- commit hashes, checksums and provenance
- relevant comparison pictures and selected raw data

Compress large raw data without loss where possible. If data can be produced again, check whether scripts, input
data and meaningful results are enough as evidence. Do not archive intermediate products or whole working
environments only because a check used them. Every relevant finding must stay traceable.

Historical results, checksums and provenance are never changed. When a file they name has been deleted, add
when and by which approval, and where the same content still exists.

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
  and checksums of the artifacts, the provenance file and the test selection lists.
- **Current release artifact:** the original `Wupsy-development` archive of the run that is to be released stays unchanged
  and complete until the artifact checks and the publication are finished. One checked copy is enough.
- **Superseded or failed runs:** a run is superseded when a later commit becomes the release candidate. Its archives, DMG
  files and app copies are not archived permanently. The evidence above is enough.
- **After the publication:** the signed release folder in `../Wupsy-Archiv/<version>/` holds the published files. The CI
  archive and the copies from the draft, download and control steps are then redundant.
- **Test selections:** once the lists in the archives `test-selection-part-*` are saved and compared, the archives need not
  be kept.

This rule deletes nothing by itself. Redundant copies may go only after a successful comparison of their content, a
check that the evidence is complete and no other check needs the file, and an explicit approval.

## Building

**One reusable environment per development system.** On the development Mac this is the checkout with its regular
`.build`, in the macOS 26 VM the synchronized copy `~/WupsyVM/Wupsy`. A new section does not justify a new clone or a
new compiler environment. Do not change sources while a build or test run uses them, and never let two
sections build in the same environment at the same time.

**Additional environments** need a concrete technical reason, for example:

- comparative measurements between two source states
- targeted counter-checks
- isolated security and update checks
- incompatible compiler or dependency versions
- release checks that need a clean checkout of the exact commit

Record the reason and the expected duration in `BESTAND.md`. When the reason is gone, propose the environment
for cleanup.

- Each additional environment is a fresh source copy inside the build folder, with its own `.build` beside its
  sources. Never synchronize over an older copy and never [copy a used build
  folder](../CONTRIBUTING.md#isolated-copies-for-builds).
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

### Free space

Measure the free space before every larger build and every extensive check. On the development Mac, when
`Wupsy-Bau` exceeds 30 GB in total, review its content and tell the project maintainer the causes and possible
cleanups. The 30 GB are a reporting threshold, no fixed limit and no permission to delete. The limits for the VMs are
under [storage in the VMs](../CONTRIBUTING.md#storage-in-the-vm).

## BESTAND.md

Every section has exactly one, in `dist/<id>/`, from its start. A new permanent check environment has its own
in its folder. Keep it current when a dependency appears.

```text
Kennung:            U4a-20270105
Zweck:              …
Status:             in Arbeit | abgenommen, Bauordner benötigt | abgenommen, Bauordner entbehrlich | Bauordner gelöscht
Bauordner:          ../Wupsy-Bau/WUPSY-BAU-U4a-20270105 | keiner
Umgebung:           regulär | zusätzlich, weil …, voraussichtlich bis …
Quellstand:         <Commit>, Änderungen: <Datei, SHA-256> oder keine
Wiederherstellung:  nachgewiesen am <Datum>, Protokoll <Datei> | nicht nötig, weil …
Test-Home:          isoliert | regulär, weil …
Testdaten:          <Kennungen und Ablageorte außerhalb des Bauordners, Stand der Bereinigung> oder keine
Benötigt:           <andere Abschnitte, Prüfumgebungen, Werkzeuge> oder nichts
Benötigt von:       <andere Abschnitte, Prüfumgebungen, Werkzeuge> oder nichts
Bauprodukte:        <dauerhaft benötigte Bauordner und Programme mit Nutzer> oder nur temporäre
Dauerhaft:          <Dateien mit Grund>
```

## Closing a section

At the end of every section, check and record in `BESTAND.md`:

1. Which build products does the next section really need?
2. Which additional environments are no longer needed?
3. Which evidence must be kept? Copy it in time to its permanent place and compare it by checksum.
4. Which temporary data is dispensable?
5. Are there unexpected leftovers of tests? Then [find the
   cause](../CONTRIBUTING.md#personal-checks-identifiers-and-test-data).

Propose dispensable items together and briefly. Combine small steps instead of ordering a cleanup for each one, but
do not let outdated items pile up until the next release. Delete nothing outside procedures that are
already explicitly approved. The only standing approval for a build folder covers the regular [`.build` of the macOS 26
VM](../CONTRIBUTING.md#build-folder-of-the-macos-26-vm).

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
rules, with a literal list. The target is always the whole `WUPSY-BAU-<id>` folder and never
a folder inside it, so its name carries the identifier. `Wupsy-Bau` itself is never deleted recursively; once it is
empty, it may be removed if the approval names it. The [release
checklist](UPDATE-CHECKLISTE.md#nach-der-veröffentlichung-bauordner-prüfen) contains the regular check. A
shared deletion tool is written only when there is an actual need.

## Backup

The project maintainer makes the backups. Agents start none and change none. To be backed up are the areas
marked above and the ignored local documents, which Git does not contain.
Virtual machines and their copies are decided separately.

Only reproducible temporary build products are left out. Permanently needed ones must be complete after a
restore, so they are backed up:

- **Update labs:** `dist` including every `.build` still in it. These were kept on purpose. A general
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
