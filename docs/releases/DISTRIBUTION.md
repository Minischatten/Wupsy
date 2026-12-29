# Distribution and signing

The DMG layout tools require Python 3.11 or newer (including the interpreter used to create `.venv`).

`VERSION` is the single release-version source. `scripts/config.sh` defines paths and an optional `BUILD_NUMBER`. Builds write only to `dist/` unless `DIST_DIR` is explicitly supplied. Wupsy uses `com.wirdschonsoftware.wupsy`, its own Application Support and cache roots, and a fresh preference domain. There is no Ambient data migration. Only an explicit `build-app.sh --development` builds the separate `WupsyDev.app` ([rules](../../CONTRIBUTING.md#personal-checks-identifiers-and-test-data)); it is never distributed, and `build-dmg.sh` never builds it.

## Development builds

```sh
./scripts/build-app.sh
LAYOUT_PYTHON="$PWD/.venv/bin/python" ./scripts/build-dmg.sh
```

Without `SIGNING_IDENTITY`, the app receives an ad-hoc signature. These signatures do **not** establish Apple developer identity or notarization. The initial public preview uses this development-signing path. SHA-256 checksums detect accidental changes but do not replace Apple signing.

The DMG contains `Wupsy.app` and an `Applications` symlink to `/Applications`, with the shared WSS layout: 640×550 Finder window, 80-pixel icons at (165,130) and (475,130), a light installation area and a black WSS branding area. The generated 640×480 background uses the unchanged `Brand/WSS_Logo.png`; the volume icon uses the current Wupsy app icon. Copy the app using Finder, wait for completion, eject the image, and launch the copied app from Applications. No setup app, custom copy process, Finder automation, or privileged helper is used.

`build-app.sh` assembles a fresh bundle from the current Release executable before signing. `build-dmg.sh` mounts the final compressed image read-only, verifies its structure and embedded app signature, and detaches it normally before reporting success. It does not install or launch Wupsy. The build output reports version, build number, and source HEAD; local uncommitted changes are included in a local build.

### Embedded Sparkle framework

The app embeds the official [Sparkle](https://sparkle-project.org/) 2.11.1 package, which installs updates from the [signed feed](#signed-updates).

- `Package.swift` names the address and SHA-256 checksum of the release archive. SwiftPM stops the build on any other content. The archive is not part of the repository, so the first build needs network access.
- `build-app.sh` copies the framework unchanged into `Contents/Frameworks` and signs only the app afterwards. Sparkle's own ad-hoc signatures stay. `verify-app.py` compares every file, link and executable bit with a pinned digest and allows no other native code, library or search path.
- Wupsy itself is arm64 only. Sparkle also contains Intel code, which stays because removing it would change the official framework.
- Info.plist always contains the strict update settings. `scripts/update-settings.json` is the only source of the production key and feed address. While its `publicKey` is empty, builds carry neither: Sparkle refuses to start, so a missing configuration never leads to unverified updates. Once it is set, `verify-app.py` rejects every build with other values.
- For isolated tests, `UPDATE_TEST_PUBLIC_KEY` and `UPDATE_TEST_FEED_URL` (only `https://localhost:<port>/…`) add test values to an app build. `build-dmg.sh` and `verify-dmg.py` reject such a build.
- `python3 scripts/test-verify-app.py <Wupsy.app>` proves that damaged or relaxed copies are rejected.
- SwiftPM looks for GitHub credentials in the keychain when it downloads the archive and can wait for a macOS prompt. The download is public. The build scripts turn this off; for other first builds run `swift package --disable-keychain --disable-netrc resolve` once.

A new Sparkle version needs a separate decision: new address and checksum, `SPARKLE_DIGEST` (`verify-app.py --digest <Sparkle.framework>`), license text, and the binding [recheck of the late withdrawal](../../CONTRIBUTING.md#recheck-after-every-sparkle-update) with real update installations.

Wallpaper files are never included. New wallpaper imports are copied into the user’s managed Application Support library; historical external entries retain their existing paths.

## Signed updates

Binding for every release from the first one that contains the production key. Installed copies accept an
update only if both the feed and the DMG carry a valid Ed25519 signature of the key inside the installed app.
Personal steps are in the [checklist](../UPDATE-CHECKLISTE.md) (German).

### Responsibilities

| Who | What |
|---|---|
| GitHub Actions | builds and checks the DMG, records its origin; never has a signing key |
| Project maintainer, in person | creates, backs up and uses the private key; confirms every keychain prompt; publishes |
| Development agents | prepare, check and compare files; never see, request or use the production key, never confirm its prompts, never publish |

### Signing key

- The private key lives in the maintainer's login keychain (account `wupsy`), with an encrypted copy as an
  attachment in KeePassXC and the separately stored backups of that database. It never goes to GitHub, the
  repository, project files, logs, chats or build output. Only the public key is versioned.
- `scripts/update-key.sh` creates, backs up, checks and restores it with the official Sparkle 2.11.1 tools and
  `keepassxc-cli`. The key passes only through memory and pipes. Do not use `generate_keys -x`: it writes the
  key unencrypted to disk.
- Choose **Allow**, not **Always Allow**, in the keychain prompts. A signature then always needs the password.
- `check-backup` proves that the copy belongs to the public key and can sign. It leaves the keychain
  unchanged. Never delete the production key to test the backup.

**Loss of keychain and backup.** Existing installations can never be updated again: without Developer ID and
with the strict settings Sparkle has no fallback. Create a new key, publish a release that contains it and
announce that everyone has to install it manually once. Never relax the settings instead.

**Suspected compromise.** Stop publishing. Secure the GitHub account first (sessions, tokens, password): the
feed address is fixed, so a stolen key alone reaches users only together with control over the releases or the
connection to them. Check the published files with `published`. Then rotate the key and tell users to install the new version
manually from the release page, because an attacker could sign an update for the old key as well.

**Planned rotation.** `SUAllowsKeyRotationBeforeExtraction` is off, so feed and DMG always have to match the key
that is already installed. One transition release contains the new public key and is still signed with the old
private key; every later one is signed only with the new key. Whoever skips the transition release must install
manually, so it should stay the latest release for a long time. Keep the old key until then.
`update-release.py` deliberately rejects such a release, because signature and embedded key differ. A rotation
needs its own decision, an extension of the tool and a test with real updates.

### From the CI image to the release

`scripts/update-release.py` does all of this from a clean checkout of the release commit. It needs the Python
environment of the [layout check](#python-environment-for-the-layout-check). Every deviation ends with exit
status 1 and stops the release. There is no option to skip a check.

1. `prepare` copies the original CI DMG into a new release folder and checks it. Nothing is signed.
2. `sign` repeats all checks on that copy, signs it with the key from the login keychain, writes
   `appcast.xml`, signs it and verifies both signatures with Apple's CryptoKit instead of Sparkle's code.
   A signature that does not match the public key inside the DMG leaves no appcast behind.
3. `verify` repeats the complete check at any time without the private key.
4. The maintainer creates a **draft** release with exactly the three files of `upload/`, downloads them again
   and runs `compare`: every byte must be equal.
5. The maintainer publishes the draft as the latest release, not as a pre-release. DMG and feed become
   available together.
6. `published` downloads the files from the public addresses, compares every byte and checks tag, commit,
   "latest" state and file list.
7. Update an installed previous version through Wupsy.

The DMG is never changed or rebuilt after step 1. Never publish an unsigned or foreign file "for now".

Checked in steps 1 to 3, besides the [artifact checks](#release-artifact-checks):

- clean checkout; origin file of the CI run and [manual acceptance](#manual-release-acceptance) for exactly this
  commit, version, build and checksum; tag matches the version and does not point elsewhere;
- version **and** build higher than in the published DMG, which must be the latest release on GitHub;
- Info.plist equal to the one the sources generate: bundle ID, version, build, minimum macOS, production key,
  feed address and all strict settings (S9d: a feed that promises another version than the DMG contains);
- the pinned Sparkle 2.11.1 framework file by file, and the code signature of the app, the framework and each
  helper for all architectures (C2: damaged embedded helper);
- arm64, minimum macOS in the executable, license files equal to the sources, no test addresses, key files, logs
  or other unexpected content;
- release notes in German and English: present, different, in the expected language, valid plain text;
- feed: signed as a whole, exactly one update, only the known elements, all values equal to the DMG, exact size
  and address, valid archive signature. No deltas, linked notes or other formats.

A missing or swapped language always stops a release. The app still shows the other language if one is missing;
that fallback is only for unexpected cases and never a reason to publish.

The checks prevent faulty releases. They do not remove the known runtime risks of Sparkle during an installation
(see [architecture](../ARCHITECTURE.md#update-installation)).

Tests: `<layout python> scripts/test-update-release.py <DMG from build-dmg.sh>` runs the complete way and all
counter-checks with a throwaway key, without keychain or network. Run it after every change to these scripts and
before the first signature of a release.

### Incomplete or faulty releases

- **Before publishing:** delete the draft, correct the cause and start with a new release folder. A changed DMG
  needs a new CI run and a new acceptance.
- **Feed missing or wrong, DMG correct:** automatic checks stay silent and manual checks report an error; nobody
  gets an unverified update. Upload the verified `appcast.xml` of the release folder and run `published`.
- **Faulty app:** mark the previous release as the latest one again, so that its feed is served. If that release
  has no feed, checks fail safely. Then publish a corrected release with a higher version and build. Sparkle never
  goes back to an older version, so users who already updated need the corrected one.
- Never replace a published DMG and never reuse a version or build number.

The automatic GitHub search in Wupsy is only a hint. The offer itself always comes from the signed feed, so every
latest release must contain one.

## Apple-trusted releases

Apple Developer ID and notarization require Apple Developer Program membership. Open-source status alone does not provide a fee waiver. Qualifying organizations may apply through Apple's program.

- [Membership comparison](https://developer.apple.com/support/compare-memberships/)
- [Developer ID](https://developer.apple.com/developer-id/)
- [Fee-waiver eligibility](https://developer.apple.com/help/account/membership/fee-waivers)

`build-app.sh` currently stops when `SIGNING_IDENTITY` is set: the embedded Sparkle components would have to be signed again first, which is not implemented. The steps below describe the path before Sparkle.

After the account holder installs a Developer ID Application certificate and private key in Keychain:

```sh
export SIGNING_IDENTITY='Developer ID Application: Your Name (TEAMID)'
export LAYOUT_PYTHON="$PWD/.venv/bin/python"
./scripts/build-dmg.sh
```

This signs Wupsy first and the DMG last, with hardened runtime on executables and secure timestamps. It verifies each signature. Signatures must be tested with actual credentials before describing a release as trusted.

Store notarization credentials directly in Keychain, outside the repository:

```sh
xcrun notarytool store-credentials WupsyNotary
export NOTARY_PROFILE=WupsyNotary
./scripts/notarize.sh
```

The script rejects ad-hoc artifacts, submits the DMG, requires an **Accepted** result, staples and validates its ticket, assesses the DMG with Gatekeeper, and regenerates the checksum. If rejected, use the submission ID with `notarytool log` and resolve the reported issue. The Developer ID/notarization path has not been exercised without an enrolled account and certificate.

Do not commit certificates, private keys, provisioning files, Keychain databases, tokens, or passwords. Do not upload signing material to an issue. Test an actual quarantined download on a separate Mac before publishing a trusted release, including copying the app, ejecting the image before first launch, and opening the copied app. The DMG ticket is stapled; individual extracted app bundles are not separately stapled by this script.

## GitHub releases

The `macOS` workflow in `.github/workflows/ci.yml` runs only through `workflow_dispatch`; pushes and pull requests do not start it. The project maintainer triggers runs; development agents never start, query, monitor or wait for them ([binding rules](../../PROJECT.md#testing-and-github-ci)). A complete run is mandatory before every release.

Before the final CI run, complete the [compiler and formatter compatibility
checks](../../CONTRIBUTING.md#compiler-compatibility-check) on the compatible toolchain
and the [physical Mac presentation checks](../METAL-PRESENTATION.md#tests-that-require-presentation).
The full unfiltered local regression on a physical Mac is mandatory. In the release
record, identify the tested commit, machine, log and passing result for each
[desktop test](../../scripts/ci-desktop-tests.txt). Verify one start and one successful
completion per identity. Missing, skipped or failed cases block release. If the
candidate changed, document both commits and check the diff including product
code, test helpers, fixtures and build settings. Renew the physical checks if
relevant inputs changed or the evidence cannot be matched to the candidate.
Repeat relevant accessibility checks with VoiceOver enabled when controls change.
Release notes describe verified compatibility, signing and user-visible limits.
Published release notes are kept with the [GitHub releases](https://github.com/Minischatten/Wupsy/releases).

The workflow has three independent jobs that run in parallel, and a release gate. Each job runs on `macos-26` with a 90-minute time limit; a newer run on the same ref cancels the one in progress.

**Package and check the release artifact** (`package`):

1. Check out the commit and print the Swift and swift-format versions.
2. Check formatting (`scripts/format.sh --check`).
3. Create `.venv` and install the pinned DMG layout tools (`scripts/requirements-dmg.txt`).
4. Run `scripts/build-dmg.sh`. It builds the ARM64 Release app through `build-app.sh` and creates the DMG ([release artifacts](#release-artifact-checks)).
5. Check the DMG against its checksum and write `Wupsy-<Version>.provenance` with commit, run ID, run attempt, version, build and checksum (`scripts/ci-release-gate.sh record`). The step fails if the checked-out commit is not the run's commit.
6. Upload the DMG, its checksum and the provenance file as the `Wupsy-development` artifact, kept for seven days.

The artifact is uploaded whatever the test jobs do. A failed check in steps 1–5 prevents the upload. A successful package job alone is no release approval.

**Tests, part 1 of 2** and **Tests, part 2 of 2** (`tests`, one job per part):

1. Check out the same commit.
2. Register the app's document and drag types with Launch Services (`scripts/register-test-app.sh`), from the same Info.plist as the release build, so that the tests, which run outside the app bundle, find them.
3. Build the tests with the [optimized debug test build](../../CONTRIBUTING.md#optimized-test-build) options (`--build-system swiftbuild --jobs 2 -Xswiftc -O -Xswiftc -assert-config -Xswiftc Debug`). Assertions and standard library debug checks stay active; never use plain `-O`.
4. List the suite, select the part and upload the selection ([split test run](../../CONTRIBUTING.md#split-test-run-and-resource-log-in-ci)).
5. Run the part. Require successful execution, the expected XCTest totals and exactly one start and completion per selected identity. The slider press without a value change must pass.

**Release gate** (`release-gate`, on `ubuntu-latest`) runs after the three jobs, also after failures, and fails unless all of these hold for the run's commit (`scripts/ci-release-gate.sh check`):

- The package job and both test jobs succeeded.
- The artifact holds exactly the DMG, its checksum and the provenance file; the DMG matches the checksum; the provenance names this commit, this run and this version.
- Both selection downloads succeeded. Each named archive goes directly into its own
  `selection/test-selection-part-1` or `selection/test-selection-part-2` directory.
- Both jobs listed the same complete suite for this commit and used the workflow's
  pattern and compiler options. Each part matches its computed selection. The two
  CI parts and the three physical desktop identities cover the inventory exactly
  once. The gate reports those identities separately. Their successful execution
  must be verified from the physical Mac record before release.

A run qualifies for a release only when the release gate succeeded; the run is then shown as successful. **Re-run failed jobs** repeats only the failed jobs and the release gate in the same run, for the same commit; the artifact and results of successful jobs stay. A repeated package job replaces the artifact with one of the same commit and run. Never combine jobs or artifacts of different runs, and never re-run a job of a run whose commit is not the intended release commit.

### Release artifact checks

The build scripts fail unless these checks pass:

- App (`build-app.sh`): arm64 only, macOS minimum and SDK version in the executable, product identity and required resources (`verify-app.py`), English and German localization, and a strict signature check.
- DMG (`build-dmg.sh`): image verification, then on the read-only mounted image its layout, contents and app identity (`verify-dmg.py`) and the embedded app signature. The `.sha256` file is written afterwards.

### Checking a CI release artifact

`scripts/verify-release-vm.sh --artifact` checks a release DMG that GitHub Actions
already built. It starts no product build and no test run, and it leaves the DMG,
its checksum file and the checkout unchanged. It creates no replacement app or DMG.
Run it in the macOS 26 VM from a clean checkout of the release commit (see
[source synchronization](../../CONTRIBUTING.md#source-synchronization)); the script comes
from that checkout. The final release check requires a confirmed manual acceptance
file; a purely technical check must be requested explicitly and is never a release
approval ([acceptance file](#manual-release-acceptance)).

```sh
# 1. Purely technical check; also writes an unconfirmed acceptance template (exit 4 on success)
scripts/verify-release-vm.sh --artifact /path/to/Wupsy-0.9.1.dmg \
    --sha256-datei /path/to/Wupsy-0.9.1.dmg.sha256 \
    --layout-python ~/WupsyVM/venvs/release-layout/bin/python \
    --nur-technisch --abnahme-vorlage /path/to/abnahme-0.9.1.json \
    <full commit SHA> 0.9.1 <build>

# 2. The maintainer performs the manual checks and edits the template by hand
#    (areas, overall result, confirming person, date).

# 3. Final release check; exit 0 only with technical and manual checks passed
scripts/verify-release-vm.sh --artifact /path/to/Wupsy-0.9.1.dmg \
    --sha256-datei /path/to/Wupsy-0.9.1.dmg.sha256 \
    --layout-python ~/WupsyVM/venvs/release-layout/bin/python \
    --abnahme /path/to/abnahme-0.9.1.json \
    <full commit SHA> 0.9.1 <build>
```

Options: `--sha256 <hex>` instead of or beside `--sha256-datei` (two values must
agree); `--layout-python` names a Python with the packages of
`scripts/requirements-dmg.txt`. Exactly one of `--abnahme <file>` and `--nur-technisch`
is required; `--abnahme-vorlage <new file>` belongs to the technical check, refuses an
existing file and writes only after the technical check passed. Commit SHA, version and
build are all required. The expected checksum should come from the published release or
the CI run, not from a file next to the DMG alone. `--require-manual` of `verify-app.py`
is unrelated: it concerns the built-in manual.

The checks, in order: inputs (regular file, name `Wupsy-<version>.dmg`, well-formed
values); source state (macOS, arm64, checkout HEAD equals the SHA, no changed tracked
files, `VERSION` and build number equal the expected values); SHA-256; `hdiutil
verify`; read-only mount; layout and contents of the image (`verify-dmg.py`); app
identity, resources, notices byte-identical to the checkout, arm64, ad-hoc signature
(`verify-app.py` and the signature checks of the full mode); macOS minimum 14.0 in the
executable; image detached; DMG and checksum file unchanged; checkout unchanged; then
step 12 reads the manual acceptance file (skipped with `--nur-technisch`). Its own
temporary files are removed.

#### Python environment for the layout check

The layout check needs the pinned packages of `scripts/requirements-dmg.txt`
(`ds-store==1.3.4`, `mac-alias==2.2.4`), which require Python 3.11 or newer. The
macOS 26 VM ships only Python 3.9, which stays untouched. Set up a separate
environment once, without administrator rights and without changing `PATH`:

```sh
# 1. Download uv (aarch64-apple-darwin tarball) from its GitHub release page and
#    compare it with the published .sha256 file, then unpack it into ~/WupsyVM/tools.
# 2. Install Python 3.13 into the tools folder and create the environment:
export UV_PYTHON_INSTALL_DIR=~/WupsyVM/tools/python UV_PYTHON_PREFERENCE=only-managed
~/WupsyVM/tools/uv-dl/uv-aarch64-apple-darwin/uv venv --seed --python 3.13 ~/WupsyVM/venvs/release-layout
# 3. Install the pinned packages the regular way (never --ignore-requires-python):
~/WupsyVM/venvs/release-layout/bin/python -m pip install -r scripts/requirements-dmg.txt
~/WupsyVM/venvs/release-layout/bin/python -m pip check
```

Installed on 2026-12-06: CPython 3.13.18 (arm64), `ds-store 1.3.4`, `mac-alias 2.2.4`,
`pip check` clean. The environment lives outside the repository and is reused for every
artifact check through `--layout-python`; recreate it only if the VM is set up anew.
With the system Python the layout step reports "not verified" and the script exits
with 3. The earlier 0.9.0 trial with Python 3.9 and `--ignore-requires-python` was
only a trial and is not a valid check.

Proof run on the unchanged 0.9.0 CI DMG (version 0.9.0, build 5, source
`5c8fa7f99bae4c40416dbfb08811409c797f9615`, SHA-256 `d62e7165…9af0c3`) with this
environment: exit 0, all eleven steps passed, layout check executed, no build, no
test run, DMG and checkout unchanged, nothing left mounted or in temporary folders.

Exit codes: 0 technical and manual checks passed; 1 a check failed, or the acceptance is
pending, failed, invalid, incomplete or does not match the candidate; 2 wrong call
(missing, duplicate or conflicting options, existing template file); 3 passed, but the
layout check could not run because its Python packages are missing (reported as not
verified, never as passed); 4 only with `--nur-technisch`: the technical check passed, no
release approval. A technical failure or a bad acceptance is always exit 1: exit 3 never hides it
and a passed acceptance never upgrades exit 3, which is no release approval. Only exit 0 is a
complete one. The full mode keeps its
exit codes (0 or 1) and its summary states that it is no complete release approval.

### Manual release acceptance

The acceptance file is JSON (`format` `wupsy-release-acceptance-1`) kept with the local
release evidence. It is never versioned or published automatically and is never created,
confirmed or derived by a script: `--abnahme-vorlage` writes only an unconfirmed template
(overall result `pending`, all areas `pending`, no person, no date) from the checked
candidate data. Fields: `candidate` (`commit`, `version`, `build`, `dmgSha256`, all
lowercase strings and equal to the checked candidate, the checksum being the one verified
in step 03), `result` (`pending`, `passed` or `failed`), `confirmedBy`, `confirmedOn`
(`YYYY-MM-DD`) and `areas` (`id`, `title`, `result`, optional `reason` and `note`).
Area results are `pending`, `passed`, `failed` and `not-applicable`.

Binding base areas, none of which may be removed: `installation-start` (installation,
launch, basic operation), `wiedergabe-editor` (wallpaper playback and editor),
`kompatibilitaet-darstellung` (compatibility and display on the target system),
`update-benutzerdaten` (update and preservation of existing user data) and
`release-spezifisch` (functions named in the release notes). Further areas may be added;
each counts as required. An area may be `not-applicable` only with a non-empty `reason`.

Accepted only if: all fields valid and unknown fields absent, candidate equal in all four
values, all base areas present, no area `pending` or `failed`, at least one `passed`,
overall result `passed` with person and date. Any contradiction (for example overall
`passed` with a failed area) is invalid. A blanket overall result without the individual
area results does not suffice. Reusing a file for another candidate fails on the commit,
version, build or checksum. The check code is `scripts/release-acceptance.py`; its tests
are `python3 scripts/test-release-acceptance.py`.

What it does not prove: the artifact contains no commit information. The source state
rests on the SHA given by the caller, the matching checkout, version, build and notice
files, and the verified release checksum. It does not replace the complete CI
test run, a check on physical Apple silicon, the update test or the VoiceOver checks. It
reads the manual acceptance but cannot judge whether the manual checks were really done:
that rests on the confirming person. The release approval stays with the maintainer.

### Building a release candidate

Before step 1, change the version-dependent values in one preparation commit: `VERSION`, the default `BUILD_NUMBER` in `scripts/config.sh` (it rises by one per release, CI sets none), the expected values in `OverviewActionsTests.testBuildMetadataDefaults`, the defaults of the full mode in `scripts/verify-release-vm.sh` and `ShellSuccessPaths.BUILD_NUMBER` in `scripts/test-release-acceptance.py`, which must equal the default build number. Everything else (Info.plist, DMG name, About window, update check) is derived.

1. If Swift code changed since the last successful check, run the [compiler compatibility check](../../CONTRIBUTING.md#compiler-compatibility-check) in the macOS 26 VM first.
2. Push the intended source commit to `main` and note its full SHA.
3. In GitHub, open **Actions → macOS → Run workflow**, select `main` and start one run. Confirm that the run's commit matches the intended SHA.
4. Wait for the run to finish with a successful **Release gate** job. If a job failed or was aborted, **Re-run failed jobs** in the same run is allowed; start a new run instead after a code change.
5. Download the `Wupsy-development` artifact from that run before its retention expires. It contains `Wupsy-<Version>.dmg`, `Wupsy-<Version>.dmg.sha256` and `Wupsy-<Version>.provenance`, with the version taken from `VERSION`. Confirm that the provenance file names the intended full SHA.
6. In the directory containing both extracted files, verify the checksum:

   ```sh
   shasum -a 256 -c Wupsy-*.dmg.sha256
   ```

Test the downloaded DMG's installation and app startup before release. A maintainer then creates the release tag at the exact source commit used by the successful run and uploads the verified DMG, its matching `.sha256` file and the signed `appcast.xml` to a draft release as described in [signed updates](#signed-updates), rather than uploading the enclosing Actions artifact ZIP. The checksum refers to the DMG, not the artifact ZIP. Further release obligations (README files, website) are in [PROJECT.md](../../PROJECT.md#releases).

CI uses no signing secrets, neither for Apple nor for updates. It uploads development artifacts only; it does not create tags, publish GitHub releases or notarize the app. Preview releases must say they are ad-hoc signed, not Developer ID signed and not notarized. Verify that no personal wallpaper assets or local paths enter the archive. The local build procedure above remains an alternative for maintainers.

See [third-party notices](../../THIRD-PARTY-NOTICES.md) for current attribution and historical provenance limits. No personal wallpaper media is included. Branding reuse is separately described in [German](../../BRANDING.md) and [English](../../BRANDING.en.md), subject to existing rights.

## Release plan for 0.12.0

Accepted on 2026-12-29, feature freeze since `a812c95`. Every step needs its own approval. Remove this section after
the release. Findings and their details are in [PROJECT.md](../../PROJECT.md#before-the-release-of-0120), standing
rules in [releases](../../PROJECT.md#releases) and [testing](../../PROJECT.md#testing-and-github-ci).

### Open points

Clarify before the release:

| No. | Finding | Affects | Needed |
| --- | --- | --- | --- |
| A1 | Four failing editor and restore tests | macOS 15, also 0.11.1 | Reproduce in the app, find the cause |
| A2 | Tab stops twice, one navigation test does not end | macOS 15 | Reproduce in the app, find the cause |
| A3 | `testTooManyFieldsAreAllDrawnCoarserAndFitTheBudget` | Virtual Macs, probably CI | Decision before the CI run |
| A4 | Three `WSSPreviewFrameStepTests` failed once. Test error: a covered and then revealed window rightly draws again. Corrected in V2a.1, accepted on 2026-12-29 | Development Mac | Check on macOS 26 and 15 (V5) and in CI (V8) |
| A5 | `testArrowKeysMoveOneStep` skipped in every kept log. Test error; the arrow keys work. Corrected in V2a.1, accepted on 2026-12-29 | All | Check on macOS 26 and 15 (V5) and in CI (V8), see [below](#keyboard-test-a5) |
| A6 | `WSSPreviewTransferTests` fail next to window tests of other processes, among them `testMusicNotesTransferKeepsPlayer`. Test error, cause proven in V2a.1: a covered window rightly keeps the old view. Corrected in V2a.2, accepted on 2026-12-29: the tests always establish visible windows | Development Mac | Check on macOS 26 and 15 (V5) and in CI (V8) |

Closing checks of A4 to A6 on the development Mac (V2a.2, accepted on 2026-12-29), without a failure:

- `WSSPreviewTransferTests`: 3 runs alone, 1 with required presentation; next to window tests of other processes 8 runs,
  5 with required presentation. 9 tests each.
- All three classes together with their neighbors: 103 passed and 1 skipped with required presentation, 124 passed and
  6 skipped without it. The skips are the tests' own conditions.
- The test build shows only the two accepted deprecation warnings.

Limits: covering is the proven cause of the reproduced A4 and A6 failures and only the probable cause of the earlier
ones. Floating windows of other tests can still cover a window; `WSSPreviewTransferTests` then report a failed
presentation precondition. [Limit of A4](../METAL-PRESENTATION.md#paused-editor-frame-and-visibility): a missing drawable.

#### Keyboard test A5

History, from Git, documents and kept logs:

- 2026-11-14 to 17, a different test: a focus check in `PlaylistButtonHitAreaTests` depended on macOS keyboard
  navigation. A controlled comparison in the macOS 26 VM proved this; the check became a separate test that is skipped
  when the setting is off. It still is.
- 2026-12-04 (`8a4e474`): `testArrowKeysMoveOneStep` was added with its skip condition from the start. It needed a real
  key window, which a test process in the background does not get, and keyboard navigation in System Settings.
- 2026-12-06 (`9bcddad`): the number field moved in front of the slider. Shift+Tab was then the wrong direction, which
  the skip hid.
- GitHub runner: kept logs show both tests skipped. For the playlist test the reason was keyboard navigation being off.
  For the arrow key test the log does not say which of its two conditions was missing. No kept record shows a failure of
  either test there. The project maintainer remembers keyboard tests failing with keyboard navigation off, and probably
  on the runner too; the runner part is not confirmed.

The corrected test needs no active app, key window or system setting. It replaces four answers of AppKit within the test
process, sends real key events to its window and restores the answers afterwards. It also passed with the answer for
keyboard navigation forced to off, while the playlist test was skipped. All four answers were restored after the test.
This was a simulation in the test process; the real setting was on and was not changed.

Known risk: `WSSEditorKeyboardNavigationTests` replace the same answers and four of them fail on macOS 15 (A2). Whether
A5 is affected there is open.

To confirm in V5 (macOS 26 and 15) and V8 (GitHub runner):

- The test passes reliably and is not skipped, on the runner too.
- V5: it passes with macOS keyboard navigation on and off.
- No personal or system setting changes unintentionally, all replaced answers are restored, and later keyboard tests are
  not affected.

If it fails again, include this history in the analysis. Do not bring back the skip condition as a precaution. Changing
personal macOS settings needs prior approval.

Check before the release:

| No. | Check | Step |
| --- | --- | --- |
| B1 | [Compiler and formatter compatibility](../../CONTRIBUTING.md#compiler-compatibility-check) with the CI toolchain | V5 |
| B2 | Targeted tests on macOS 26: everything after the path link and the bubble and particle counts | V5 |
| B3 | Targeted tests on macOS 15: everything after the overall check of the text layers (S5), including the path link | V5 |
| B4 | Open scenes and backups with note gradients (also turned off), raised notes and text in the published 0.11.1 | V6 |
| B5 | Note gradients on the desktop; short look at very fine slanted rims of raised notes for a dot pattern | V6 |
| B6 | Representative VoiceOver checks of the candidate, see below | V6 |
| B7 | Complete unfiltered regression with confirmed presentation, the three desktop tests and A5 | V7 |
| B8 | Complete CI run with release gate | V8 |
| B9 | System requirements and hardware recommendations; name what is not verified | V4 |
| B10 | Release information, both READMEs, third-party notices, version 0.12.0 (Build 10), checklist | V4 |
| B11 | Built-in manual of the candidate (`--require-manual`) | V4 |
| B12 | Artifact check and manual acceptance on macOS 26 | V9 |
| B13 | [Artifact check on macOS 15](../../CONTRIBUTING.md#macos-15-artifact-check), decided for 0.12.0 too | V9 |
| B14 | `scripts/test-update-release.py` before the signature | V10 |
| B15 | Backup check of the signing key, recommended, maintainer only | V10 |

VoiceOver, checked personally by the project maintainer during development and not to be repeated in full: keyboard
navigation, value entry and single reset in the shared number fields, text layers with the rotation control, spoken
values of the editor sliders and the widget size sliders, single and global resets, and the reading area of the manual.
No personal VoiceOver check is recorded for the controls of the note gradients and the messages of a failed update
check. V6 covers these two and a few representative samples of the rest on the candidate.

Accepted deviations, unchanged:

- `WebImportRenderingTests` and the three desktop slider tests in the VMs ([rules](../../CONTRIBUTING.md#macos-26-test-vm)).
- `testKilledInTheMiddleOfACopy` can miss the copy on HFS+ and occasionally on APFS in the VM. Nine
  `WSSResourceCleanupTests` fail on volumes without clone support. Both stay part of the regression; their improvement
  is [moved to the next development phase](../FUTURE-IDEAS.md#next-development-phase).
- [Known limitations](../../PROJECT.md#known-limitations), coverage gaps and accepted compiler warnings.

Watch in the complete regression: `testBubbleGroupsToggleOverTheirWholeRow`, and `testMusicNotesTransferKeepsPlayer`
(A6). Investigate them if they fail again, like the other [open observations](../../PROJECT.md#open-observations).

Only during or after publication:

- First automatic update from an installed 0.11.1 (mandatory), with the release notes in the update window in German
  and English.
- Check of the published files and feed, then "up to date" in the app.
- Website in both languages: version and number of effects.
- Status in `PROJECT.md` and `docs/effects/TEXT.md`, release record, build folder check.

### Steps

1. **V1** Documentation and inventory: done.
2. **V2** Clarify A1 to A5: A4 and A5 on the development Mac (V2a; test corrections in V2a.1, A6 and closing checks in
   V2a.2), A1 and A2 in the macOS 15 VM, a proposal for A3. Results are causes and proposals, no fixes apart from the
   approved test corrections.
3. **V3** Approved fixes only, with targeted tests.
4. **V4** Release documents and candidate (B9 to B11).
5. **V5** Compatibility of the candidate (B1 to B3) and A4 to A6, with the [keyboard points](#keyboard-test-a5). Areas
   checked in V2 and unchanged since are not repeated.
6. **V6** Personal checks (B4 to B6), representative, no repetition of all development acceptances.
7. **V7** Complete regression (B7), once after all fixes. Heavy image comparisons run in the
   [optimized test build](../../CONTRIBUTING.md#optimized-test-build).
8. **V8** CI (B8) with A4 to A6 and the [keyboard points](#keyboard-test-a5), started by the project maintainer after
   V5 and V7 have passed.
9. **V9** Artifact acceptance (B12, B13) within the seven days the artifact is kept.
10. **V10** Signature and publication (B14, B15) by the project maintainer.
11. **V11** First automatic update, website, record and closing.

If product code changes after V7, reassess the affected checks and repeat the regression on the final state.

## Distribution branding

The build is self-contained. scripts/make-icon.swift converts Brand/Wupsy-Logo-v2.png into the app icon; build-app.sh copies Brand/Wupsy-MenuBar-Icon-v1.png as the template menu icon. scripts/dmg-background.swift uses Brand/WSS_Logo.png for the disk-image background. No sibling project checkout is read.

The public filename is Wupsy-<Version>.dmg (and .dmg.sha256); arm64 is a property of the executable. Successful verification removes obsolete generated architecture-suffixed files only from the configured output directory, excluding symlinks/subdirectories.

The app build copies LICENSE, THIRD-PARTY-NOTICES.md, BRANDING.md and BRANDING.en.md into Contents/Resources, and Brand/LICENSE into Contents/Resources/Brand/LICENSE. The bundle verifier requires all five notice/policy files before signing. The DMG copies that complete app, so those documents accompany its app/icon/background graphics without changing the disk-image root layout.
