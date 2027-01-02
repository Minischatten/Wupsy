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

The app embeds the official [Sparkle](https://sparkle-project.org/) 2.11.2 package, which installs updates from the [signed feed](#signed-updates).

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
- `scripts/update-key.sh` creates, backs up, checks and restores it with the official Sparkle 2.11.2 tools and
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
- the pinned Sparkle 2.11.2 framework file by file, and the code signature of the app, the framework and each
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

The workflow has three independent jobs that run in parallel, and a release gate. Each job runs on `macos-26`; the time limit is 90 minutes for the package job and 120 minutes for each of the two test jobs. A newer run on the same ref cancels the one in progress.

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
| A1 | Four failing editor and restore tests. Causes found in V2b: test errors, the flows work in the app; one cosmetic difference, see [below](#macos-15-findings-a1-and-a2) | macOS 15, also 0.11.1 | Corrected in V3a, all four pass on macOS 15, accepted on 2026-12-30. Passes on macOS 26, chain symbol visible (V5). Check in CI (V8) |
| A2 | Tab does not stop twice, the tests misread the position. Behind it are two product errors on macOS 15, confirmed in the app in V2b, see [below](#macos-15-findings-a1-and-a2) | macOS 15 | Corrected in V3b for systems before macOS 26, accepted on 2026-12-30. Check in CI (V8) |
| A3 | `testTooManyFieldsAreAllDrawnCoarserAndFitTheBudget`. Test error, cause proven in V2c; the budget holds, see [below](#text-field-budget-a3) | Virtual Macs, probably CI | Corrected in V3c, passes on all three systems, accepted on 2026-12-30. Check in CI (V8) |
| A4 | Three `WSSPreviewFrameStepTests` failed once. Test error: a covered and then revealed window rightly draws again. Corrected in V2a.1, accepted on 2026-12-29 | Development Mac | Passes on macOS 26 and 15 (V5). Check in CI (V8) |
| A5 | `testArrowKeysMoveOneStep` skipped in every kept log. Test error; a single arrow key works (fast keys: A11). Corrected in V2a.1, accepted on 2026-12-29, on macOS 15 on 2026-12-30 | All | Passes on macOS 26 with keyboard navigation off and on (V5). Check in CI (V8), see [below](#keyboard-test-a5) |
| A6 | `WSSPreviewTransferTests` fail next to window tests of other processes, among them `testMusicNotesTransferKeepsPlayer`. Test error, cause proven in V2a.1: a covered window rightly keeps the old view. Corrected in V2a.2, accepted on 2026-12-29: the tests always establish visible windows | Development Mac | Passes on macOS 26 and 15 (V5). Check in CI (V8) |
| A7 | `WidgetSliderValueTests.testMouse` fails: the widget size slider ignores synthetic dragging, as ordinary system sliders without Wupsy code do there. With a real mouse it works, checked by the project maintainer on macOS 15 and 26. Accepted on 2026-12-30 as a limit of synthetic mouse events in the VM. Fails the same way in the macOS 26 VM (V5): there an ordinary SwiftUI slider ignores them, an ordinary AppKit slider follows | macOS 15 and 26 VM, probably CI | Narrow skip condition for this one test approved and added in V5.1, accepted on 2026-12-30, see [below](#widget-slider-and-synthetic-mouse-a7). In full on the development Mac. Its behavior in CI is only shown in V8 |
| A8 | The layer list of the editor shifts with every added layer until it is scrolled once; the top rows are cut off although there is room. Product error, cause proven in macOS itself, see [below](#layer-list-a8) | macOS 15 and 26, also the editor of 0.11.1; not macOS 27; 14 unchecked | Corrected in V3d for systems before macOS 27, accepted on 2026-12-30. Check in CI (V8) |
| A9 | `WSSPlainNumberFieldTests` fails at changing places next to other test processes. Test error, cause proven in V3c; the fields work, see [below](#number-field-hint-a9) | macOS 15 VM under load, possibly CI | Corrected in V3c.1, passes on all three systems, on macOS 15 also under load. Check in CI (V8) |
| A10 | Embedded Sparkle 2.11.1 has a published security flaw, fixed in 2.11.2, see [below](#sparkle-security-update-v3e) | All, also 0.11.1 | Done: updated with an additional correction (V3e.2) and checked without a deviation (V3e.3), accepted on 2026-12-30 |
| A11 | Editor sliders lose steps for fast or held arrow keys, and SwiftUI logs `Publishing changes from within view updates`. One cause, a product error since 0.9.1, see [below](#results-of-v7) | All | Corrected in V7.2, accepted on 2026-12-30, also with a physical keyboard. Passed in the [third V7 run](#third-run-of-v7). Check in CI (V8) |
| A12 | `testSettingsOfTestsStayInTheirFolder` and `WSSSliderValueTests.testBubbles` failed in the first V7 run. Test errors, see [below](#results-of-v7) | Development Mac | Corrected in V7.1 and V7.2, accepted on 2026-12-30. Passed in the [third V7 run](#third-run-of-v7). Check in CI (V8) |
| A13 | One Undo takes back all arrow key or accessibility steps of a Bubbles slider. Product error, in the code since 0.10.0, see [below](#undo-of-bubbles-sliders-a13) | All | Corrected in V7.5, accepted on 2026-12-30, also with a physical keyboard and mouse. Passed in the [third V7 run](#third-run-of-v7). Check in CI (V8) |
| A14 | A closed editor keeps its document in memory if its inspector showed the shared slider. Product error since V7.2, never released, found by `testFieldsEndWithTheirLastUser` in the second V7 run, see [below](#documents-of-closed-editors-a14) | All | Corrected in V7.9, with test corrections in V7.10, accepted on 2026-12-31. Passed in the [third V7 run](#third-run-of-v7). Check in CI (V8) |
| A15 | Three tests for Undo steps of sliders failed in the second V7 run, because SwiftUI reported several updates within one frame and skipped observer calls, see [below](#skipped-observer-calls-a15) | Development Mac | Test sequence adapted in V7.9 (Undo steps) and V7.11 (drag), accepted on 2026-12-31. Passed in the [third V7 run](#third-run-of-v7). Product unchanged, [deferred](../FUTURE-IDEAS.md#observer-calls-skipped-by-fast-undo). Check in CI (V8) |
| A16 | `testALongListKeepsItsPositionAndFollowsTheArrowKeys` failed in the first CI run. Test error, cause proven, see [below](#arrow-keys-in-the-layer-list-a16) | GitHub runner, slow main thread | Corrected in V8g, passes on macOS 27, 26 and 15, accepted on 2026-12-31. Passed in the [second CI run](#second-ci-run) |
| A17 | `testChangesNeedNoNewFieldsAndTurnedOffIsThePlainNote` and `testSixModesOnRaisedNotes` failed in the first CI run. Product error in the light of raised notes and text, never released, see [below](#undefined-light-at-edges-a17) | Depends on the graphics chip | Corrected in V8f, passes on all three systems, accepted on 2026-12-31. Passed in the [second CI run](#second-ci-run) |
| A18 | `testFieldsEndWithTheirLastUser` failed in the first CI run. Cause proven on macOS 26: AppKit keeps closed test windows alive, see [below](#closed-windows-kept-by-appkit-a18). The editor is protected | macOS 26 under load | Test windows corrected in V8j and V8k, accepted on 2027-01-01. The test failed again in the second CI run, for another reason (A22) |
| A19 | `testRemovingTheFieldPublishesTheTypedStepOnlyAfterwards` counts five messages or none instead of one under load. Test error, cause proven, see [below](#messages-when-a-text-field-is-removed-a19) | macOS 26 under load, possibly CI | Corrected in V8l, accepted on 2027-01-01. Passed in the [second CI run](#second-ci-run) |
| A20 | `ManualScrollTests` failed in the second CI run: after a jump the outline of the manual marked a wrong section. Product error, minor, in the code since 0.10.0, see [below](#late-position-reports-in-the-manual-a20) | All, slow main thread | Corrected in V8q, passes on macOS 27, 26 and 15, accepted on 2027-01-01. Check in CI (V8) |
| A21 | `testImageResultArrivingAfterCancellationIsIgnored` failed in the second CI run. Test error, see [below](#image-result-before-the-cancellation-a21) | GitHub runner | Corrected in V8q, accepted on 2027-01-01. Check in CI (V8) |
| A22 | `testFieldsEndWithTheirLastUser` failed again in the second CI run. Test error: an earlier test closed a popover the wrong way, see [below](#pattern-popovers-in-tests-a22) | macOS 26 | Corrected in V8q, accepted on 2027-01-01. Check in CI (V8) |
| A23 | The shortcuts of the manual for Back and Forward do nothing with real keys: ⌘← and ⌘→ on every keyboard, ⌘[ and ⌘] on keyboards that type the brackets with Option. Product error, see [below](#manual-shortcuts-and-search-field-a23-to-a25) | All, also 0.11.1 | Corrected in V8s, accepted on 2027-01-01, also with a physical German keyboard. Check in CI (V8) |
| A24 | The search field of the manual keeps the keyboard: Escape does nothing while it is empty, and clicks elsewhere do not end typing. Product error, see [below](#manual-shortcuts-and-search-field-a23-to-a25) | All, also 0.11.1 | Corrected in V8s.1, accepted on 2027-01-01, also personally. Check in CI (V8) |
| A25 | Escape, ↑ and ↓ in that field change the search during a view update, and SwiftUI logs `Publishing changes from within view updates`. Product error without a visible effect so far, see [below](#manual-shortcuts-and-search-field-a23-to-a25) | macOS 27 and 26, same code in 0.11.1 | Corrected in V8s.2, accepted on 2027-01-01, also personally. Check in CI (V8) |
| A26 | `testCleanupInAnotherProcessNeverHarmsAWorkingEditor` failed in the third CI run: the first backup of an edit can fail if another Wupsy process cleans up at that moment. Product error, rare and minor, see [below](#creation-of-an-editor-draft-a26) | All, also 0.11.1 | Corrected in V8v, passes on macOS 27 and 26, accepted on 2027-01-01. Passed in the fourth CI run |
| A27 | `testRealArrowKeysGoBackAndForward` and `testBackForwardAndCloseShortcuts` failed in the third CI run: a newly opened manual could start in the search field, where ⌘← and ⌘→ do not navigate. Product error, see [below](#initial-focus-of-the-manual-a27) | All with keyboard navigation off (the macOS default), also 0.11.1 | Corrected in V8v, accepted on 2027-01-01, also personally. Passed in the fourth CI run |
| A28 | `testOldImportsNeedProofOfTheirAge` failed in the local regression of V8x. Test error: it only passes within the first hour of a test run, see [below](#simulated-restart-in-a-test-a28) | All, runs longer than 60 minutes | Corrected in V8y, accepted on 2027-01-02. Check in CI (V8) |

Closing checks of A4 to A6 on the development Mac (V2a.2, accepted on 2026-12-29), without a failure:

- `WSSPreviewTransferTests`: 3 runs alone, 1 with required presentation; next to window tests of other processes 8 runs,
  5 with required presentation. 9 tests each.
- All three classes together with their neighbors: 103 passed and 1 skipped with required presentation, 124 passed and
  6 skipped without it. The skips are the tests' own conditions.
- The test build shows only the two accepted deprecation warnings.

Limits: covering is the proven cause of the reproduced A4 and A6 failures and only the probable cause of the earlier
ones. Floating windows of other tests can still cover a window; `WSSPreviewTransferTests` then report a failed
presentation precondition. [Limit of A4](../METAL-PRESENTATION.md#paused-editor-frame-and-visibility): a missing drawable.

#### macOS 15 findings A1 and A2

Examined in V2b on macOS 15.8.4 with `6c30cae`, in the test process and in a separate development app with synthetic
data. A1 is corrected in V3a and accepted. Both product errors of A2 are corrected in V3b and accepted.

A1:

- `testPickersThatRemoveFieldsAreRefusedAndKeepShowingTheModel` and `testControlsWorkAfterTheDraftIsCorrected`: test
  error. macOS 15 reports three menus of the editor as pop-up buttons too, so the tests operate the wrong menus by
  index. In the app the Slime pickers are refused while a value is invalid and work after the correction.
- `testTheContextMenuLinksAndUnlinksTheClickedRow`: SwiftUI on macOS 15 leaves out the chain symbol in the source
  submenu. Linking and unlinking work, and the entry names group and layer count. Cosmetic.
- `testCompletionIconIsCenteredWithoutMovingTextOrResizing`: test error. macOS 15 centers the text of every alert, the
  test expects it at the left. Restore, message and restart work in the app.

A2, with macOS keyboard navigation on:

- Tab reaches every control once per round. On macOS 15 SwiftUI gives checkboxes and disclosure triangles focus views
  outside the scrolled content, at outdated positions; the tests compare exactly these positions.
- Product error: the inspector does not scroll to such a control. The focus can be partly or completely out of view.
- Product error: when Space on such a control adds or removes other controls, the next Tab jumps to an earlier place,
  often the start of the inspector. All controls stay reachable by going on with Tab.
- `testSettingsThatAppearAndDisappearKeepTheFocusAndTheOrder` never recognizes its control and then presses Space on
  whatever has the focus. If that is a menu, it opens and waits for input. This was the endless run at `0703aa5`; with
  `6c30cae` the test fails after about 34 seconds.
- `testTheGradientOfNotesIsReachedAndChangedWithTheKeyboard` and
  `testTheKeyboardResetMovesTheFocusToEveryKindOfControl`, found in V3d: test errors with the same origin, no further
  product error. After the reset of a checkbox the whole inspector holds the focus for it; Space and Tab work there.

Cause of the jump, proven in V3b: when controls appear or disappear, AppKit calculates the key view loop again by
position. The focus view is sorted at its outdated position, and the next Tab continues from there. SwiftUI itself knows
the right neighbor.

Correction (V3b), only in `WSSEditorNativeWindow` and only **before macOS 26**, because macOS 26 and 27 do not show the
faults. macOS 14 is included as a precaution only; it was not checked.

- From such a focus view SwiftUI moves the focus. Behind the last control of the inspector it would start again at the
  first one, for example behind the switch for the rotation of an image; there the window continues along the loop of
  AppKit. All other controls keep the handling so far.
- The inspector scrolls to the view with the focus ring of the control. AppKit has no public name for that view; without
  it the inspector would stay where it is, as before.
  [Details](../ARCHITECTURE.md#editor-keyboard-navigation).

Accepted on 2026-12-30 by the project maintainer after a personal check on macOS 15, including what VoiceOver says. The
limited use of the non-public `designatedFocusRingView` before macOS 26 is accepted with these restrictions. A
practical check on macOS 14 is still missing.

#### Text field budget A3

Examined in V2c on the development Mac and in the macOS 15 VM. Test error, no product error:

- The app plans with the size Metal names for a texture in a heap, in whole pages. The test expects the `allocatedSize`
  of the finished textures to be exactly the same. Metal does not promise that. On the development Mac 254 of 255 sizes
  are equal; a virtual Mac allocates a little more than the texels alone and thus less than planned.
- The plan was never below the allocation. In the VM the whole alphabet is drawn at 256 instead of 512 texels, uses 90
  of 128 MiB, and every letter is in the picture. A scene close to the limit gets coarser, or its edit is refused,
  slightly earlier there than necessary.
- The logs of macOS 26 show the same two numbers.

Corrected in V3c, only the test, and accepted on 2026-12-30. It now requires:

- The full resolution would need more than the budget, and all fields are coarser.
- What Metal names in advance for the finished textures, and the memory they really take, are two values. Each stays
  within 128 MiB.
- Every contour has a field with its own box and size, and every contour is in the picture, for both layers of the
  scene.
- The need the app calculates before computing equals what Metal names for the finished textures, and is never below the
  memory they take.

No higher budget, no tolerance for memory, no distinction of virtual Macs, no change of the app. `WSSTextResourceTests`
passes completely on the development Mac, macOS 26.7.4 and macOS 15.8.4, without a skip. There the final test notices no
reduction (real memory over the budget), a missing, a wrong and an empty field, and a plan that is too small.

#### Number field hint A9

Found in V3b, examined in V3c on macOS 15.8.4. Test error, no product error:

- Only the hint below the number fields is affected, when it appears after an invalid entry and when it goes. Values,
  texts and focus were always right.
- The field decides at once and passes the hint on in the next turn of the main thread; SwiftUI shows it in an update
  after that. The test waits a fixed 40 ms. On a busy system both the hint and the end of that wait are due at the same
  time, and the test looks before SwiftUI has updated.
- 294 observed steps in each run. Alone, none was read too early; next to three computing tests 30, next to three window
  tests 25, next to pure processor load 36. In all 91 cases the hint was already passed on and the view not yet updated;
  in all others it was. Other tests or windows are thus not needed, only load.
- The hint always came and went, also under load, at the latest 1.2 s after the entry. On macOS 26 the same load of
  three computing tests caused no early read.

Corrected in V3c.1 on 2026-12-30, only the test: before the two checks of the hint it waits until the hint is there or
gone, at most 10 s, and otherwise ends with a clear failure. All other checks are unchanged. The class passes on the
development Mac, macOS 26.7.4 and macOS 15.8.4, there also under the load in which the former test reported 35 errors.
In V3c the same correction noticed a hint that never comes, one that stays, and an invalid entry that changes the value.

#### Layer list A8

Found by the project maintainer, examined on 2026-12-30 on macOS 15.8.4, 26.7.4 and 27.3.1. Cause accepted on the same
day.

- macOS 15 and 26 insert a row with an assumed height of 24 points, measure it afterwards and scroll the list by the
  difference: 10, 17 and 23 points per layer at text sizes of 100, 125 and 150 %. On macOS 15 the same happens in an
  ordinary SwiftUI list without Wupsy code when rows are inserted at the top. Only the display is affected.
- After any real change of the scroll position it stops for this list. Why is internal to macOS and not known.
- No connection with A2: other code, a list instead of the inspector, and it needs no keyboard navigation.

Correction (V3d): `WSSLayerRowHeight` names the height of a layer row to the list (`defaultMinListRowHeight`), without
touching the scroll position. It applies **before macOS 27**, because macOS 26 shows the same fault and macOS 27 does
not. macOS 14 is included as a precaution only; it was not checked.

- Effect rows below an image become as tall as layer rows there: 34 instead of 24 points at 100 %. Layer rows keep
  their height, and macOS 27 stays unchanged.
- `WSSEditorLayerListScrollTests` covers this in real editor windows. Rows are read only after the last change, because
  reading them while a row is inserted hides the fault. Without the correction all seven tests fail on macOS 15.

#### Corrections in V3

Each part needs its own approval. All parts run on the development Mac and on macOS 15; macOS 26 follows in V5,
apart from V3b, V3c and V3d, which already ran there.

| Part | Product | Tests | Repeat |
| --- | --- | --- | --- |
| V3a (A1) | Name title and icon explicitly in the path source submenu | Find the Slime menus by identifier or value, not by index; compare the alignment of the restore message with an ordinary alert of the same system | `WSSEditorInvalidInputTests`, `WSSPathGroupMarkTests`, `WSSPathLinkInterfaceTests`, `LibraryRestoreRestartTests` |
| V3b (A2) | Tab from the focus views of macOS 15 through SwiftUI, scrolling to the view with the focus ring, both before macOS 26 | Controls identified by accessibility, visibility of each stop, Space only on the intended control. New: Tab after Space for several kinds of switches, scrolling only to hidden controls, rounds for Slime, images and, without keyboard navigation, Slime and text | `WSSEditorKeyboardNavigationTests`, `WSSFineSliderTests`, `WSSInspectorResetTests`, `WSSPlainNumberFieldTests`, `WSSImageNumberFieldTests`, `WSSTextEditorTests`, `WSSEditorWindowTests`, `WSSEditorInvalidInputTests`, `WSSEditorLayerListScrollTests` |
| V3c (A3) | None | `testTooManyFieldsAreAllDrawnCoarserAndFitTheBudget`, as described above | `WSSTextResourceTests` with the deliberate errors, `WSSTextRenderingTests`, `WSSTextSettingTests`, `WSSTextLayerFormatTests` |
| V3c.1 (A9) | None | The two checks of the hint in `WSSPlainNumberFieldTests` wait for the expected state | `WSSPlainNumberFieldTests`, on macOS 15 also under load |
| V3d (A8) | Name the row height to the layer list before macOS 27 | New `WSSEditorLayerListScrollTests`: added layers stay completely visible at every text size, the assumed height matches the real one, long lists keep their position | `WSSEditorLayerListPresentationTests`, `WSSEditorLayerOrderTests`, `WSSEditorLayerDuplicationTests`, `WSSEditorActivationTests`, `WSSEditorEffectSelectionTests`, `WSSPathGroupMarkTests`, `WSSEditorKeyboardNavigationTests` |
| V3e (A10) | Sparkle 2.11.2 | See [below](#sparkle-security-update-v3e) | See [below](#sparkle-security-update-v3e) |

Checks of V3d on 2026-12-30: the new class and its seven neighbors pass on the development Mac and on macOS 26. On
macOS 15 they pass except for six tests of `WSSEditorKeyboardNavigationTests`, which belong to
[A2](#macos-15-findings-a1-and-a2) and are corrected in V3b. Accepted on 2026-12-30. No new compiler warning. The app
was checked on all three systems at every text size.

V3a is accepted on 2026-12-30. All 67 tests of its four classes pass on the development Mac and on macOS 15 without a
skip, and they notice a wrong menu, a missing icon and a changed restore message. No new compiler warning.

Naming title and icon also makes the chain symbol visible on macOS 27, which hides images in menus unless the app asks
for them. Accepted for all versions, without a distinction by version. The test sees that an icon is set, not whether
macOS shows it; look at the menu on macOS 26 in V5.

Checks of V3b on 2026-12-30: all 31 tests of `WSSEditorKeyboardNavigationTests` pass on the development Mac, macOS 26
and macOS 15, among them the six that failed on macOS 15, with controls appearing and disappearing, for notes, Slime,
text and images. The eight neighboring classes pass too, with one exception. Without either part of the correction the
tests fail on macOS 15. The exception is A9. No new compiler warning. Keyboard navigation on and off was simulated in
the test process; the real setting was not changed.

V3b keeps the own handling of Tab for all controls without such a focus view, because the system skipped fields in a
scrolled inspector.

#### Sparkle security update V3e

Binding section, finished after the other corrections and before V4. The feature freeze does not apply to it.
Done: the analysis V3e.1, the update V3e.2 and the checks V3e.3, without a deviation, are accepted on 2026-12-30,
including the remaining risks and limits below.

Advisory [GHSA-x8vx-9cjg-vr2f](https://github.com/sparkle-project/Sparkle/security/advisories/GHSA-x8vx-9cjg-vr2f),
published on 2026-12-30, severity high: up to 2.11.1 another program on the same Mac can gain administrator rights
through Sparkle's installation helper. All of this has to come together: the helper has no Team ID, the installer runs
with administrator rights, and the other program is already running and waits for the update. 2.11.2 fixes it. A
limitation remains: if the installer runs with administrator rights and the user can rename a folder in the path of the
app, the app folder is still open to attack.

Result for Wupsy, from the source code of both versions, without a trial:

- The first condition applies: Wupsy embeds Sparkle unchanged with its ad-hoc signatures, also in 0.11.1. The EdDSA
  signatures do not protect against this flaw.
- The second one normally does not. Wupsy refuses an update if the app or its folder is not writable or belongs to
  someone else, and repeats this check during the download. The exclusion is **not complete**: if the rights are lost at
  the very end of the download, Sparkle still asks for an administrator password
  ([limitation](../ARCHITECTURE.md#update-limitations)). A program of the same user could cause this on purpose.
- In the current flow no public interface of Sparkle refuses administrator rights. Only its silent automatic mode does,
  which has no progress and no cancellation and contradicts the accepted rules.
- The feed offers nothing newer, so 0.11.1 starts no installer until the next release.

Decisions of the project maintainer on 2026-12-30:

- **E1** Update to 2.11.2 with the corrections below.
- **E2** Regular publication with 0.12.0, no separate security release. A note in both languages in the update
  information of 0.12.0, which 0.11.1 shows before the installation. No general advice to install manually; only whoever
  sees an administrator prompt cancels it and installs manually.
- **E3** The same note on the website in both languages, with the release of 0.12.0 and not before.
- **E4** Single exception from entering an administrator password in the
  [recheck](../../CONTRIBUTING.md#recheck-after-every-sparkle-update), only for 2.11.2. The rule stays for later
  versions.
- **E5** The silent automatic mode stays a possible later development and is not implemented.

Approved note for the update information (V4) and the website (V11), not published yet:

> Sicherheitshinweis: Wupsy braucht für dieses Update kein Administratorpasswort. Erscheint trotzdem eine
> Passwortabfrage, brich sie ab und lade Wupsy von der Downloadseite. Diese Version enthält eine Sicherheitskorrektur
> der Updatekomponente Sparkle.

> Security note: Wupsy needs no administrator password for this update. If you are asked for one anyway, cancel and
> download Wupsy from the download page. This version contains a security fix for the Sparkle update component.

V3e.2, done:

1. Framework and tools 2.11.2 from the one official package, checked by checksum. `sign_update` and `generate_keys` are
   byte-identical to those of 2.11.1. No change of the update configuration.
2. Right before the approval, Wupsy withdraws an update whose installer is not provably its own and running with exactly
   the rights of the user, and repeats the location check. It refuses updates when it runs as root itself
   ([details](../ARCHITECTURE.md#update-limitations)).
3. User guides: cancel an administrator prompt during an update and install manually.

Remaining risks:

- The administrator prompt stays possible in the short time at the end of the download.
- An installer started with administrator rights is not approved, but exists until it is withdrawn. 2.11.2 makes an
  attack on it harder and does not rule it out: the usual places of Wupsy fall under the remaining limitation.
- The first update from 0.11.1 to 0.12.0 still runs with Sparkle 2.11.1 and without the new checks.
- The withdrawal of a real installer with root rights was not tried with 2.11.2 (E4).

V3e.3, done on 2026-12-30 with isolated test builds, test keys and test data, all as expected:

| Check | System | Result |
| --- | --- | --- |
| Real installation from 2.11.1 (source of 0.11.1) to 2.11.2, then a second one from 2.11.2 | macOS 27.3.1, 26.7.4, 15.8.4 | Both installed and restarted, app byte-identical to the offered build, library unchanged, no prompt |
| Valid feed; invalid feed signature, changed archive, missing archive signature | macOS 27.3.1 | Installed; the three others refused, app unchanged |
| Cancel at 50, 90 and 100 %, after the download, before the extraction, each also with a busy main thread | macOS 27.3.1 | Never installed, no helper left. The old engine as counter-check installs the cancelled update, as expected |
| Quit after a late cancel, six late cancels in a row, new search and installation | macOS 27.3.1, one run each of cancel and quit on 26.7.4 | As above, the new installation works |
| Approved update, quitting refused | macOS 27.3.1 | Withdrawn |
| No write permission before the update, lost at 25 and 90 % | macOS 26.7.4 | Refused or withdrawn with the right message, no prompt |
| Write permission lost after the last check, administrator prompt cancelled | macOS 26.7.4 | Prompt cancelled, right message, app and library unchanged, no helper left, next installation works |
| Library backup before the update, release notes in both languages | macOS 26.7.4 | Backup complete, notes in the language of the app, no quarantine on the installed app |
| App replaced by another copy after the preparation | macOS 27.3.1 | Before the approval Wupsy withdraws; after it Sparkle 2.11.2 refuses the installation |
| Test disk image, `test-update-release.py`, versions of framework and tools | macOS 27.3.1 | All eleven parts pass |

Limits of V3e.3:

- The [exception E4](../../CONTRIBUTING.md#recheck-after-every-sparkle-update) applies: no password was entered.
- If the app is replaced after the approval, Wupsy has already quit. Sparkle writes the reason to the system log only.
- A start from quarantine (App Translocation) and macOS 14 were not checked.
- The first public update from 0.11.1 to 0.12.0 stays mandatory after the publication.

Limits: do not run published exploit scripts on the development Mac or the existing virtual machines, and request no
administrator rights for checks. Use only isolated test data and the intended test keys. The production signing key
stays untouched.

#### macOS 15 checks already done

V2b, unchanged `6c30cae`: 225 tests passed, 2 failed (A3 and A7) and 2 were skipped by their own conditions. Covered are
the format, changes, clipboard, tools, transforms and lifecycle of the path link, slider values, count sliders, update
errors and presentation, the starfield canvas, note gradients, and format, settings, resources and rendering of text.
They count for V5 while these areas stay unchanged. V3a, V3b and V3d do not touch them; only `WSSTextResourceTests` had
to run again, done in V3c. The path link interface tests ran in V3a, the reset, text editor and number field tests and
everything the correction of A2 touches in V3b. Still outstanding are A4 and A6.

#### Widget slider and synthetic mouse A7

The size slider of a widget works with a real mouse, checked personally on macOS 15 and macOS 26. In both virtual
machines ordinary SwiftUI sliders ignore synthetic mouse events. The project maintainer approved on 2026-12-30 a skip
condition for `WidgetSliderValueTests.testMouse` only (V5.1):

- The test first sends the same events to an ordinary SwiftUI slider without Wupsy code, in an equal window.
- The reference follows: the complete previous test runs, and a slider of Wupsy that stays put fails.
- The reference provably does not follow and macOS reports a virtual machine (`kern.hv_vmm_present`): the test is
  skipped with this reason. Proof means that no drag changed the value, not even late, while the slider is shown where
  the events go and works through accessibility.
- Anything else fails: a missing, hidden or broken reference, one that follows only partly or late, and one that does
  not follow on a physical Mac.
- The macOS version, CI and the result of the Wupsy slider decide nothing, and a virtual machine alone skips nothing.

Results with the final state: in full and passed on the development Mac (macOS 27); skipped after the reference check on
macOS 26 and 15, while the other two tests of the class passed. Counterproofs on all three systems failed as they
should, among them a broken Wupsy slider and a broken reference.

Limits: in a virtual machine that ignores the events, the test says nothing about dragging. The behavior on the GitHub
runner is only shown in V8: skipped, passed or, with an unclear reference, failed.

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

macOS 15 (V2b): the test passed in the background with the real setting off and on and with the answer forced to off.
All answers were restored, and two keyboard navigation tests passed after it. A2 does not affect it: the slider has a
focus view of its own inside the scrolled content. The setting was changed with approval and put back.

To confirm in V5 (macOS 26) and V8 (GitHub runner):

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
| B3 | Targeted tests on macOS 15: everything after the overall check of the text layers (S5), including the path link. Partly done in V2b, see [below](#macos-15-checks-already-done) | V5 |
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

Watched in the complete regression: `testBubbleGroupsToggleOverTheirWholeRow` and `testMusicNotesTransferKeepsPlayer`
(A6), both passed in all three V7 runs. Investigate them if they fail again, like the other [open
observations](../../PROJECT.md#open-observations).

Only during or after publication:

- First automatic update from an installed 0.11.1 (mandatory), with the release notes in the update window in German
  and English.
- Check of the published files and feed, then "up to date" in the app.
- Website in both languages: version, number of effects and the [security note](#sparkle-security-update-v3e).
- Status in `PROJECT.md` and `docs/effects/TEXT.md`, release record, build folder check.

### Remaining checks in V5 and V6

Taken from the results of V2, V3 and V3e. A result counts while its area is unchanged. V4 changed the version, texts and
guides only.

**V5, macOS 26 VM:**

- B1: release build, test build and test inventory with the CI toolchain, plus the format check. Swift code changed
  since the last such check.
- B2: note gradients, slider and widget slider values, starfield canvas, restore, drafts and backup with the new layers,
  path link interface, and the update classes with their messages.
- A4, A5 and A6. A5 with macOS keyboard navigation on and off; changing the setting needs approval.
- A look at the chain symbol in the path source menu.

**V5, macOS 15 VM:** A4 and A6, and the update classes changed in V3e.2.

Already done on both systems and not repeated: keyboard navigation, invalid input, number fields, inspector resets, text
editor (V3b); layer list (V3d); text format, setting, rendering and budget (V3c); real update installations (V3e.3). On
macOS 15 also the areas [listed above](#macos-15-checks-already-done) and A5.

**V6, personal checks:**

- B4 in the published 0.11.1, with isolated data: one scene each with a note gradient, a turned off note gradient, raised
  notes, a changed surface image size, notes above 512 and text, and one backup that contains such a scene. Expected: a
  clear refusal, the library stays unchanged. Also a scene without new properties, saved by 0.12.0, which should open.
- B5: note gradients on the desktop, and very fine slanted rims.
- B6: VoiceOver for the gradient controls and a failed update check, with a few representative samples of the rest.

### Results of V5

Source state `dead184`, accepted on 2026-12-30.

- **B1**, macOS 26.7.4, Xcode 26.6, Swift 6.3.3: format check, release build, test build, also with the options of the
  CI, and an inventory of 3,790 tests, equal to the development Mac. No new compiler warnings.
- **B2**, macOS 26: 501 tests, 498 passed, 2 skipped by their own conditions (measurements and review pictures on
  request), 1 failed: `WidgetSliderValueTests.testMouse` (A7).
- **A4 and A6:** passed twice each on macOS 26 and macOS 15.8.4. **A5:** passed on macOS 26 with keyboard navigation off
  and on, without a skip, and two keyboard navigation tests passed after each run. The setting was changed with approval
  and put back.
- **Update classes**, macOS 15: 116 tests, no failure. This completes B3.
- **Chain symbol:** visible in the path source menu on macOS 26.

### Results of V6

Accepted on 2026-12-30 with V6.1 to V6.3, including the limits below. The feature freeze stays, no further changes of
appearance are planned.

- **B4**, published 0.11.1 on macOS 26: it refuses every scene with a new property, also a turned off or hidden one, and
  a backup that contains such a scene. The library stays unchanged. Scenes without new properties open, also with notes
  of 512 pixels, and a matching backup is offered for the restore. Its messages for notes above 512 and for the backup
  do not name the newer version; the release information does. 0.10.0 and earlier were not tried.
- **B5**: note gradients on the desktop accepted. Fine slanted rims showed dashes, uneven values along the clef with
  merged lines showed dots. Both are corrected in the [shading](../effects/MUSIC-NOTES.md#shading) (V6.2, V6.3).
- **B6**: VoiceOver passed for the gradient controls, a failed update check and the samples.
- Checks of the correction: 260 tests of 27 classes for notes, patterns and text on the development Mac, macOS 26 and
  macOS 15, no failure, 2 skipped without their test scenes. Round and flat notes and text are pixel-identical to before.

Accepted limits: slightly uneven gloss in the drop of the clef with separated lines at rims of 3 to 4.5 %, a narrower
ring in the dot of the clef with merged lines, and around 3 % thin strokes are round while wide ones keep their rim.
Raised notes with bevel or rim need more GPU time, on the M4 Max in 4K for example 0.20 instead of 0.15 ms for four large
clefs with separated lines and 5.0 instead of 2.7 ms for 4 × 128. The merged clef takes 2.3 MiB of memory and about
60 ms of preparation more.

### Results of V7

The first complete run on 2026-12-30 (`bbcae15`, 3,793 tests in one process) passed 3,760 tests and skipped the 31
approved ones. Two failed. The causes and corrections (V7.1, V7.2) were accepted on 2026-12-30.

- `testSettingsOfTestsStayInTheirFolder`: rightly reported that `WSSEditorLayerListScrollTests` kept its settings
  outside the test folder. That test file now uses `testDomain` like the others.
- `testBubbles`: SwiftUI reports a returning slider shortly before its number field exists, and the test read in
  between. This state was reproduced; that it also caused the one failure in V7 is the likely explanation, not
  observed there. The test now reads both once both exist. A field that stays missing still fails it.
- **Arrow keys** (A11): the slider changed the model during a SwiftUI update. That caused the warning, and further
  keys started at an outdated value. In the app 40 delivered keys gave 2 steps. Now each delivered key is one step,
  carried out [after the event](../ARCHITECTURE.md#editor-sliders), and the warning no longer appears. Four new tests
  cover this.

Targeted checks of the correction: 355 tests on the development Mac (macOS 27; 354 passed, 1 approved skip) and 104
each in the virtual machines with macOS 26 and 15, all passed. In both machines the app itself carried out every
synthetic key.

Accepted limits:

- A physical keyboard was checked by the project maintainer later, on 2026-12-30; VoiceOver was not repeated.
- Each key redraws the slider first: about 15 ms on the M4 Max, 47 ms in the macOS 15 machine. With very fast key
  repeat on a slow Mac the slider can continue briefly after the key is released.
- The three drag tests of `WSSInspectorNoticeSliderTests` fail in both virtual machines, where synthetic dragging has
  known limits. They pass on the development Mac.
- `AttributeGraph: cycle detected` appears in the virtual machines in three passing tests:
  `testReturnAndResetAlternate`, `testTextNumbersKeepTheFocusAfterReturnAndReset` and
  `testArrowKeysChangeNothingAfterAFocusChangeOrClosing`. On macOS 15 the old product code logs it too. The cause was
  not examined, and nothing is known about whether it is harmless.

The first physical keyboard check on 2026-12-30 failed because of A13 and rejected the candidate from `3592f24`.

The second complete run on 2026-12-30 (`d0bc126`, 3,800 tests in one process, after a passed check with a physical
keyboard) passed 3,765 tests and skipped the 31 approved ones. Four failed: `testFieldsEndWithTheirLastUser` (A14) and
three `WSSFineSliderTests` for Undo steps (A15).

#### Third run of V7

Passed and accepted on 2026-12-31, after a personal check of the candidate. V7 is complete.

- **Run:** `2d0eaab`, one test process without a filter, optimized test build, confirmed presentation, on the
  development Mac (M4 Max, macOS 27), 11:50 to 12:48, 58 minutes.
- **Result:** 3,801 tests, each started and completed exactly once: 3,770 passed, 31 skipped, no failure.
- **Skips:** exactly the approved list, with the same reasons as in the second run.
- **Mandatory tests:** all 22 passed: the three desktop tests, A5, A7, both memory tests (A14), the three Undo tests
  (A15), the other new slider tests, the edges of raised notes, the corrected tests of the first run and the two
  observations `testBubbleGroupsToggleOverTheirWholeRow` and `testMusicNotesTransferKeepsPlayer`.
- **Display:** on during the whole run, no lock and no screen saver, checked every second. The temporary sleep
  prevention ended with the run.
- **Test environment:** no new settings file and no new entry in the user's caches or application support. Left over:
  seven empty temporary folders and three WebKit cache folders (20 KB), and one crash report of Sparkle's `Autoupdate`
  in a test app, which names the test process as the one that ended it, as in the second run. Wupsy and the test process
  did not crash.
- **Evidence:** complete log, evaluation, system log and state before and after are kept locally with the release
  evidence. SHA-256 of the log: `43239e74e35a9e78c47661a2e15ab995bd86208f37d3baa1d366d82985596801`.

Runtime messages of the run. For the unexplained ones it is not shown that they are harmless.

| Message | Count | Where |
|---|---|---|
| `onChange(of: Double)` and `onChange(of: UInt64) … multiple times per frame` | 0 | Slider tests; six in the second run |
| `onChange(of: Optional<Int>) … multiple times per frame` | 1 | By time, the passing `ManualScrollTests.testJumpsScrollTheReadingAreaAcrossAndWithinChapters` |
| `AttributeGraph: cycle detected` | 0 | |
| `Publishing changes from within view updates` | 2 | Only `RuntimeWarningLogTests`, on purpose |
| `Invalid view geometry: width is negative` | 24 | Passing tests, by time mostly `testSettingsWindowFitsAtAllInterfaceScales` |
| `Context leak detected, CoreAnalytics returned false` | 804 | Many passing tests; 802 in the first run, 1,340 in the second |

**Correction:** the `Optional<Int>` message also appeared once each in the first and second run. Their reports did not
name it, because the evaluation searched the raw log and only a part of the system log.

#### Undo of Bubbles sliders (A13)

The sliders of Bubbles treated every change as part of a mouse drag. Arrow keys and accessibility steps report no end of a
drag, so all of them stayed one open step until Undo closed it. The code is the same in 0.10.0 and 0.11.1; there it was
only read, not run. Now each effective single step is one Undo step, and a whole mouse drag stays one.

- **Tests:** three new ones for arrow keys, accessibility steps and dragging. They count the Undo steps, take back and
  restore each one, and compare model, number field and slider position (the value reported to accessibility). Two
  existing tests now count too. `WSSCountSliderTests` had expected the old behavior and was adapted.
- **Results:** 95 targeted tests each on macOS 27, 26 and 15, all passed, none skipped.
- **Counter-checks** on macOS 27 and 15: with the code of `3592f24` the tests for keys and accessibility fail, and
  without grouping of a drag the drag test fails. None ran on macOS 26.

Accepted limits:

- **Dragging before macOS 27** is reproduced: in the virtual machines the AppKit slider ends its tracking at once, so
  the test replaces that loop. This does not prove dragging with a real mouse there.
- **Focus ring:** on macOS 27 the ring of a focused slider can stay at the old position after Undo or Redo until the
  next key. An ordinary SwiftUI slider without Wupsy code does the same, and the four examined Wupsy sliders did so
  before V7.2 already. Accepted as a known SwiftUI limitation without a correction. Not examined on macOS 26 and 15.
- **Runtime messages:** `Publishing changes from within view updates` did not appear in the slider tests. An earlier
  statement that it appeared nowhere was wrong: on macOS 15, passing tests of `WSSEditorKeyboardNavigationTests` log it,
  in V7.5 and V7.9 alike. The log of the virtual machine shows it before V7.2 too, also from development builds of the
  app. Cause and effect were not examined. `AttributeGraph: cycle detected` appeared in both virtual machines in the
  three tests named above. Its cause was not examined, and nothing is known about whether it is harmless.
  `onChange(of: Double) action tried to update multiple times per frame` appeared while an early version of the drag
  test sent mouse events without a pause, also with the old code. The pause of 30 ms between them did not end these
  messages: they came back in the second V7 run, from the Undo steps of the same tests, see [skipped observer
  calls](#skipped-observer-calls-a15). Whether a real mouse can cause them is unknown.

#### Documents of closed editors (A14)

Since V7.2 the shared slider kept a function for key steps in its state, and that function kept the whole view. The two
kept each other in memory. A closed editor whose inspector had shown such a slider therefore kept its document, with its
textures, until Wupsy quit, once per editor window. Product error, never released; wrong values or lost data were not
seen, the amount of memory was not measured. Now the state holds only the position binding and whether the slider is
enabled.

- **Affected layers:** all five with this slider: Music Notes, Fog, Bubbles, Particles and Text.
- **Test:** `testAClosedEditorReleasesItsDocumentWithEverySliderInspector` closes an editor for each of them, with the
  slider only shown and after arrow keys, and expects document and window controller to be released.
- **Counter-check** on macOS 27: with the product code of `d0bc126` it reports all ten cases, in three of three runs.
- **Results of V7.9:** 103 targeted tests in one process on macOS 27, 26 and 15 each, and repeated short sequences in
  one process (keyboard navigation, sliders, then the resource test). Every slider test and the new test passed
  everywhere. `testFieldsEndWithTheirLastUser` passed on macOS 27, but failed on macOS 26 and 15 in all five runs each.
- **First cause there, a test error:** before macOS 27 the drag test replaces a system function (`replaceTracking`). The
  replacement was never released and kept the document of the drag. V7.10 releases it after the original function is
  back, also after a failed check.
- **Second cause, the order of events:** all texts share one renderer, so an editor that an earlier test closed can be
  its last user. On macOS 15, call stacks show two ways to its release, both on the main thread: AppKit drops the views
  of the closed window in later timer events, and a cancelled canvas preparation ends. The resource test blocked that
  thread and checked at once. Timing suggests that the slowest measured case, 1.3 s, belongs to the AppKit timer that
  empties the row cache of the layer list after about 2 s. The renderer was released in every measured case.
- **Adapted test:** it now ends as soon as the renderer is released and fails after 3 s, above those 2 s. The letter
  field, which no other test uses, must still be released at once.
- **Counter-checks of V7.10**, three runs each: with the old `replaceTracking` the resource test fails on macOS 26 and
  15, with the new one it passes. A renderer held on purpose fails the test on all three systems; one that is released
  with the next event passes.
- **Results of V7.10**, the large run (103 tests) and eight short sequences per system: the resource test passed in
  every one. macOS 26 passed completely. On macOS 27 the drag test failed in the large run and in one sequence, see
  [A15](#skipped-observer-calls-a15).
- **Display of the virtual machine:** on macOS 15 one Undo test failed in the large run of V7.10 with `the window shows
  no new frame`, because the display had gone to sleep for more than two minutes. An error of the test setup, not of
  Wupsy or the test. Every long run now keeps the display on with `caffeinate`, without changing system settings.
- **Final checks (V7.11)** of the adopted state on macOS 27, 26 and 15, with the display on: per system the large run
  (103 tests) and two short sequences (12 tests each), all passed, none skipped. No `onChange` message on any system.
  `AttributeGraph: cycle detected` appeared on macOS 26 and 15, `Publishing changes from within view updates` 1,406
  times on macOS 15, see [deferred findings](#deferred-findings-of-v7).

#### Skipped observer calls (A15)

Undo and Redo steps that follow each other faster than the window draws make SwiftUI log `onChange(of: UInt64)` and
`onChange(of: Double) action tried to update multiple times per frame`. That happened in the three tests for Undo steps
of sliders, only at the letter spacing of text layers, and in short sequences only after keyboard navigation tests in
the same process, in about one of three runs. What those tests leave behind is unknown.

- **Proven:** SwiftUI skips calls of an observer in the editor. In all eleven failures with additional output one or two
  calls of the observer of the document revision in `WSSEditorView` were missing. The next step was observed again, and
  model, number field, slider and Undo steps were always correct.
- **Possible effect:** the observer removes the message of a refused layer, such as a reached limit, once the layer
  could be added. If the last call of a sequence is skipped, that message could stay until the next change. A message
  that really stayed was not observed.
- **Normal use:** possible, for example with a held Cmd+Z, but not proven. The observer has been in the code since
  0.9.1. Whether calls were skipped there is unknown.
- **Origin of the `Double` message:** unexplained. Wupsy has no such observer; SwiftUI's own slider is only a guess.
- **Tests:** `checkUndo` now waits for the next frame of the window before each following step. That is a condition, not
  a fixed pause, and a missing frame fails the test. The check for runtime messages is unchanged. Undo faster than the
  frame rate is therefore no longer tested.
- **Drag test:** in V7.10 both messages came back on macOS 27 in two of nine runs, at the letter spacing. The system log
  places them within the drag, not in the Undo steps. There the test paused for a fixed 30 ms. Since V7.11 it waits for
  the next frame of the window instead; a missing frame fails the test.
- **Not proven:** the exact cause of the sporadic messages during the drag. Several updates within one frame fit, but
  the messages could not be caused on purpose. The runs without them, nine of nine on macOS 27 in a separate copy, are
  an indication that the change works, no proof that the messages are gone for good.
- **Product:** unchanged for 0.12.0; the later examination is an [open
  task](../FUTURE-IDEAS.md#observer-calls-skipped-by-fast-undo).
- **Results of V7.9:** no message and no failure in any run on the three systems. On macOS 27 the three tests ran nine
  times each after navigation tests, all passed; before the change 7 of 24 failed there.

#### Deferred findings of V7

The project maintainer accepted on 2026-12-31 that these findings are examined in a [later
version](../FUTURE-IDEAS.md#swiftui-runtime-messages-and-the-focus-ring), not for 0.12.0. No message is hidden or
filtered, and no check for messages is weakened.

| Finding | Where | State |
|---|---|---|
| `Publishing changes from within view updates` | macOS 15, passing tests of `WSSEditorKeyboardNavigationTests`; 4,812 lines in V7.9, 3,806 in the runs of V7.10 | Cause and actual effect are not known. Not caused by V7.2: the log shows it before. The report of V7.5 said that the message appeared nowhere. That was wrong, it covered only the slider tests |
| `AttributeGraph: cycle detected` | macOS 26 and 15, three passing keyboard tests | Cause and effect are not known |
| Skipped calls of the observer of the document revision | Undo faster than the window draws | [A15](#skipped-observer-calls-a15) |
| `onChange(of: Double)` message | As above | Origin unexplained |
| `onChange(of: Optional<Int>)` message | macOS 27, manual window: `ManualScrollTests`, once in each of the three V7 runs | Cause and effect are not known. Missing in the reports of the first two runs, see [above](#third-run-of-v7) |
| `Invalid view geometry: width is negative` | macOS 27, passing tests of settings and appearance; 24 per run | Cause and effect are not known |
| `Context leak detected, CoreAnalytics returned false` | macOS 27, many passing tests; the count varies between runs | Cause and effect are not known |
| Focus ring at the old position after Undo or Redo | macOS 27 | Known SwiftUI limitation, [A13](#undo-of-bubbles-sliders-a13) |

The slider tests corrected in V7.2 must still not log `Publishing changes from within view updates`; their check is
unchanged.

### Results of V8 so far

The first complete CI run on 2026-12-31 (run 52961611622, `4e91c4a`) failed. Of 3,798 selected tests 3,736 passed, 58 were
skipped as expected and four failed (A16 to A18). The package job succeeded, the release gate refused the run, and its
artifact must not be published. The runner also logged `AttributeGraph: cycle detected` 178 times, a
[deferred finding](#deferred-findings-of-v7).

All causes were examined and the corrections accepted by 2027-01-01 (V8e to V8l). The complete local
regression of that state passed on 2027-01-01 (V8o, `38c805e`): 3,812 tests, 3,781 passed, the 31 approved skips, no
failure. Evidence and reports are kept locally.

#### Second CI run

The run on 2027-01-01 (run 53139393147, `38c805e`) failed too. Of 3,809 selected tests 3,748 passed, 58 were skipped as expected and three
failed (A20 to A22). A16, A17 and A19 passed there; the failure of A18 came back for another reason (A22). Its artifact
must not be published. `AttributeGraph: cycle detected` appeared 175 times, a
[deferred finding](#deferred-findings-of-v7).

The causes were examined in V8p, the corrections made in V8q and accepted on 2027-01-01. **Proven locally with targeted
tests, not yet on GitHub.** The corrected state (V8r, `1cc8c58`) had 3,816 tests, four of them new. The personal check of its
candidate then found A23 and A24. With the [corrections in the manual](#manual-shortcuts-and-search-field-a23-to-a25) there
are 3,833 tests.

#### Third CI run

The run on 2027-01-01 (run 53176804893, `6c50e72`) failed as well:

- Part 1 was cancelled at the time limit of 90 minutes. Of 1,632 selected tests 1,529 had passed, 11 were skipped as
  expected and three had failed (A26, A27). 89 tests had not finished: one was running, 88 had not started, among them all of
  `WSSEditorWindowReleaseTests`.
- Part 2 succeeded: 2,151 of 2,198 tests passed, 47 were skipped as expected.
- The package job got no runner, so there is no artifact. The release gate refused the run.
- The earlier failures A16, A17 and A19 to A22 passed. `AttributeGraph: cycle detected` appeared 171 times, a
  [deferred finding](#deferred-findings-of-v7).

The causes were examined in V8u and corrected in V8v, both accepted on 2027-01-01. They
passed in the [fourth run](#fourth-ci-run). Seven tests are new, all in part 1; there are 3,840 tests.

**Time limit.** Part 1 needed about 92 minutes, part 2 took 85.5. Equal tests differed by up to ten minutes between runs.
The two test jobs therefore have 120 minutes now. That is the only change of the workflow: the package job keeps 90
minutes, and selection, parts, skips, waiting times in tests, runner and release gate are unchanged. A higher limit does
not help if GitHub assigns no runner.

#### Fourth CI run

The run on 2027-01-01 (run 53198170314, `2a31cd4`) **passed completely**, evaluated in V8x and accepted: 3,837 tests
selected, 3,779 passed, the 58 approved skips, no failure, package job and release gate successful. All tests that had
failed in CI before, the 89 unfinished ones of the third run and the seven new ones passed. Part 1 took 84.6 minutes, part 2
took 81.0. `AttributeGraph: cycle detected` appeared 171 times, a [deferred finding](#deferred-findings-of-v7).

The three original artifacts are secured and checked: sizes and checksums equal the logs, the DMG matches its checksum and its
provenance file, and both test selections equal the expected ones. They stay as evidence only. The source commit changes with
A28, so this DMG is **not for publication**.

The complete local regression on the same commit then failed with one test error (A28): of 3,840 tests 3,808 passed and the 31
approved skips were skipped. It counts as not passed.

#### Arrow keys in the layer list (A16)

- **Cause:** the test sent the keys directly to the list and bypassed the editor window, which hands the new row to the
  document at once. Without it a redraw in between puts the list back to the old row for a moment, and the next key
  started there. Real keys always pass the window.
- **Correction (V8g, test only):** keys go through the window. After the unchanged pause of 120 ms the test waits for the
  list, the document and the visible part, at most 100 × 20 ms. No key is repeated.
- **Checks:** four new tests prove that a late but correct change is accepted and that a lost key, a wrong layer and a
  hidden selection are found. With a slowed main thread the old way was late in 51 steps, the new one in none.
- **Open:** VoiceOver and other programs can also select past the window. A short jump back is conceivable there and was
  not examined.

#### Undefined light at edges (A17)

- **Cause:** the light uses differences between the four pixels of a 2 × 2 block. Empty pixels ended before these were
  calculated, which leaves the values of their neighbors undefined. The M4 Max always used the same ones, the graphics of
  the runner did not.
- **Correction (V8f, product code):** only completely empty blocks end early
  ([rule](../effects/MUSIC-NOTES.md#shading)). Settings and formats are unchanged.
- **Effect on the picture:** in 125 comparison scenes at 1920 × 1080 about 2 % of the drawn area changes, only in its light
  and by at most 98 of 255 steps; coverage changes nowhere. Checked and accepted by eye.
- **Checks:** three new tests in `WSSReliefDerivativeTests` replace exactly the undefined values. No picture may depend
  on them, and the former order must fail. All 28 classes for notes, relief and text passed on macOS 27, 26 and 15.
- **Release information:** unchanged, because raised notes and text are new in 0.12.0.

#### Closed windows kept by AppKit (A18)

- **Cause:** on macOS 26 under heavy load an internal window animation of AppKit (`_NSWindowTransformAnimation`) sometimes
  never ends and keeps the closed window for good. This also happens in a window without any Wupsy code. The simplified
  test windows kept their content, and so the document with its renderer. Why the animation does not end is unknown.
- **The editor is protected:** it takes the content out of its window when it closes
  ([rule](../ARCHITECTURE.md#windows-and-activation)). In 322 checked closings at most an empty window stayed.
- **Correction (V8j, V8k, tests only):** the windows in `WSSTextEditorTests` and `WSSSliderValueTests` have no animation.
  Under load the resource test failed before in 33 of 168 checks (V8j) and 31 of 130 (V8k), afterwards in none of 168 and
  332. Its limit of 3 seconds is unchanged.
- **Permanent check:** `WSSEditorWindowReleaseTests` closes the real editor window, after an edit and right after opening,
  and finds a document or renderer that is still held. Without the protection all four tests fail. Under load 140 of 140
  passed.
- **Diagnosis:** if the resource test fails again, `ReleaseDiagnosis` prints what holds the object. It changes neither the
  limit nor the result (V8h).
- **Not proven:** the animation was not observed on the GitHub runner itself. In the last series the diagnosis named it
  in only one of four affected processes; for the others the comparison is the evidence.

#### Messages when a text field is removed (A19)

Found while A18 was examined; it did not fail in CI. Typed text is taken over once, with one Undo step.

- **Five messages:** one belongs to the finished input, four to the preview, which under load became ready while the test
  counted.
- **No message:** if more than 1.5 seconds pass after the input, the field rightly ends the step itself, before the test
  removes it.
- **Correction (V8l, test only):** the test holds the preview, removes the field right after the input and also requires
  exactly one Undo step. Under load 1,248 of 1,248 runs passed, while the former sequence failed in 7 of 564.
- **Counter-checks:** a message during the removal, an input that never ends, a doubled message and a doubled Undo step
  were each found in five of five runs.

#### Late position reports in the manual (A20)

- **Cause:** after a change of chapter the new reading area once reports the old position. The session ignores reports for
  0.6 s after a jump. If the main thread is busy longer, the old one is accepted and the outline briefly marks a wrong
  section. The text is at the right place, and the marking corrects itself. Also in 0.11.1.
- **Correction (V8q, product code):** `ManualDocumentView` passes on positions only after the current jump has arrived
  ([behavior](../MANUAL.md)). The 0.6 s are unchanged.
- **Checks:** three new tests cover a main thread blocked for up to 1,000 ms, jumps in a row with scrolling right
  afterwards, and the keyboard focus. All 124 tests of the manual passed on macOS 27, 26 and 15.
- **Counter-check:** without the correction the first test finds the wrong sections on macOS 27 (from 550 ms) and 26. The
  test with jumps in a row also passes without it; it only secures the behavior.
- **Release information:** one sentence under the fixes, because published versions are affected.

#### Image result before the cancellation (A21)

- **Cause:** `Task.yield()` guarantees no order. On the runner the result arrived before the cancellation, so the test did
  not reach its case. Why the runner scheduled it that way is unknown. The renderer is correct.
- **Correction (V8q, test only):** the test proves by the access date of the file that decoding has begun, that no result
  arrived before the cancellation, and waits until the late one was handled.
- **Checks:** under load 80 of 80 runs passed on macOS 27 and 60 of 60 on macOS 26. With the cancellation check removed
  from a separate copy it failed in five of five on each.
- **Limit:** if only `!Task.isCancelled` is removed, the test passes, because the comparison of the view still discards the
  result.

#### Pattern popovers in tests (A22)

- **Cause:** two tests in `WSSImageImportDialogTests` closed the window of the pattern popover directly. On macOS 26 the
  test window, its document and a renderer then stay in memory.
- **The window animation matters here too:** after closing with Escape a document still stayed in 9 of 64 processes. The
  trace showed the animation of A18 holding the closed popover. Without the animation it was none of 64.
- **Correction (V8q, tests only):** the tests close with Escape, wait until the popover is gone and turn its animation off.
  The resource test and its limit of 3 seconds are unchanged.
- **Checks on macOS 26:** the resource test passed 89 of 89 times after these tests, and failed six of six times with the
  old closing. macOS 27 does not show the error.
- **The real editor releases everything:** a new test in `WSSEditorWindowReleaseTests` closes a real editor window with an
  open pattern popover and its normal animation. Document, contents and renderer were released in 42 of 42 single runs.
- **Open:** whether the animation can hold a document in the running app after Escape is not proven either way.

#### Manual shortcuts and search field (A23 to A25)

Found in the personal check of V8r, corrected in V8s, V8s.1 and V8s.2. The [behavior](../MANUAL.md) is described in the manual
contract.

- **Shortcuts (A23).** The window accepted only events with no mark but Command. macOS marks every arrow key as a function key
  on the numeric pad, and many keyboards need Option for the brackets. The earlier tests used events without these marks.
  Wupsy now asks macOS which character the key types with the held modifiers, so no keyboard layout is fixed in the code.
  Modifiers that the bracket does not need still make another shortcut. While the search field is edited, ⌘← and ⌘→ move
  the insertion point.
- **Search field (A24).** Escape always leaves the field and still clears the text. A click outside the field and the results
  ends typing and keeps text and results. SwiftUI would leave the focus in the field, so the window takes it away.
- **Keys of the search (A25).** As for the sliders (A11), the field only notes Escape, ↑ and ↓, and the window carries each key
  out right after its delivery, before the next event. Nothing is delayed, combined or filtered. Closing the window drops
  noted keys.
- **Checks:** 17 new tests: five for the shortcuts, with twelve keyboard layouts, and twelve for the search field, among them
  fast and held keys, changes of direction, Return, Escape and a new search right afterwards, and closing. All 141 tests of the
  manual passed on macOS 27 and 26. Under load the tests of the search field passed 180 of 180 times on each, without the
  message of A25. The project maintainer checked every part in the candidate with a physical keyboard.
- **Counter-checks**, the same on both systems: the former shortcuts, the former Escape, clicks that keep the focus, keys
  carried out at once, later or combined, and keys kept after closing were each found.
- **Release of resources:** after six openings with a search and arrow keys, every session, view and window was released. A
  deliberately held window is found.
- **Correction of an earlier statement:** the report of V8s.1 said that the message of A25 does not appear on macOS 26. That was
  wrong. There it is only in the system log, which was not read. The new tests read it.
- **Release information:** one sentence each for A23 and A24, because published versions are affected.

#### Creation of an editor draft (A26)

- **Cause:** Wupsy creates a folder for the first backup of an edit and then locks it. If another Wupsy process removes the
  still empty folder at that moment, macOS usually reports that it does not exist, but rarely "Invalid argument"
  (`EINVAL`). Wupsy treated that as a storage error instead of trying again with a new folder. The lock was not involved.
- **Effect:** only with two Wupsy processes at once. The first backup failed and was tried again after ten seconds at the
  earliest.
- **Correction (V8v, product code):** `EINVAL` leads to the existing further attempt only if the folder is proven to be
  gone. If it exists, or if that cannot be determined, it stays a storage error. Locks, checks of ownership and security,
  the limit of eight attempts, drafts in use and the cleanup rules are unchanged, and so is opening an existing draft.
- **Checks:** all 152 tests of the editor backup and its working folders passed on macOS 27 and 26. In the new test two
  processes clean up constantly while 2,000 drafts are created. With the correction it passed 16 of 16 times on each system,
  twelve of them under load, without a single `EINVAL`; the former code failed in every run, with 593 to 1,372 such errors.
  The failed CI test passed 8 of 8 times under load on each.
- **Existing drafts** stayed unchanged file by file, in content and timestamps.
- **Counter-checks:** always treating `EINVAL` as removed, treating an unclear answer as removed, and trying again after any
  error were each found.

#### Initial focus of the manual (A27)

- **Cause:** with keyboard navigation off, AppKit gives the focus of a new window only to text fields. It chose the search
  field if the content was laid out before the window appeared, as with a saved window position or on a small screen. Since
  A23, ⌘← and ⌘→ belong to the insertion point there. The personal check of A23 ran with keyboard navigation on.
- **Correction (V8v, product code):** a newly built window gives up a text field that has the focus when it is first shown.
  ⌘F, clicks, text editing, a manual that is already open and the focus with keyboard navigation on are unchanged.
- **Checks:** all 146 tests of the manual passed on macOS 27 and 26. Five are new: small and large screen, with and without a
  saved position, keyboard navigation on and off, opening again and at a place, ⌘F right afterwards, and the kept focus of an
  open manual. On macOS 26, with a simulated small screen, the former code failed in the same two tests with the same eight
  messages as in CI; with the correction they passed. The project maintainer confirmed the correction in the candidate with
  keyboard navigation off.
- **Counter-checks:** the former code, giving up the focus at every showing, and treating a hidden window as new were each
  found.
- **Release information:** unchanged. Its sentence about the shortcuts (A23) now also holds right after opening.

#### Simulated restart in a test (A28)

- **Cause:** the test checks that Wupsy removes unfinished imports of earlier versions only if they are at least one hour older
  than the last start of the Mac. It simulated a restart two hours after the creation of the test object. XCTest creates all test
  objects when a run starts, the folders only when the test runs. After more than 60 minutes the folders were rightly too new.
  In the regression the test ran about 26 seconds too late; in the third CI run three minutes were left.
- **Correction (V8y, one line, test only):** the time is computed when it is used, in all six places of the file. Product code,
  the age limit, the protection of new folders, assertions, waiting times and skips are unchanged.
- **Checks:** with the unchanged test build and test objects that seemed 3,626 seconds older, the same failure appeared; with
  3,590 seconds it did not. With the correction all 21 executable tests of the class passed, up to a seeming distance of 24 hours.
  The two tests that need a volume of their own were skipped as usual.
- **Counter-checks:** seven deliberate product errors in the age limit and in the checks of the folder were each found, with and
  without the distance.

#### Deferred findings of V8

Deferred by the project maintainer on 2027-01-01; no examination and no correction for 0.12.0
([later work](../FUTURE-IDEAS.md#small-findings-in-the-manual-window)).

| Finding | Where | State |
|---|---|---|
| `onChange(of: Optional<Int>)` message after fast jumps in the text of the manual | macOS 27 and 26, mainly under load; 1 and 3 in 180 test runs each | Known since [V7](#deferred-findings-of-v7). Also without the corrections above and without any key. No wrong result was seen; the cause is not finally proven |
| One text editor object of macOS stays in memory per opening of the manual with a search | macOS 27 and 26 | It holds no session, view or window. On macOS 27 the same with the former key handling. Size and cause are unknown |
| ⌘F less than a millisecond after Escape leaves the search field without the focus | Measured on macOS 27 | From one millisecond on it works. The same before the corrections |

#### Limits

The load in the virtual machine is artificial. V8h to V8l and A21 and A22 were checked on macOS 27 and 26 only. On
macOS 15 the tests of A20 ran without a counter-check. The corrections of V8q, V8s to V8s.2 and V8v passed in the
regression of V8x, which failed because of A28; a complete regression without a failure is outstanding. Those of V8s to V8s.2 and V8v were not checked on macOS 15. For A27 the small screen and, on
macOS 27, the keyboard setting were simulated inside the test process. Opening the manual while Wupsy is in the background
could not be tested automatically. The shortcuts do not react while Caps
Lock is on, and on layouts for other scripts, for example Russian, ⌘[ and ⌘] can stay without effect; ⌘← and ⌘→ do
not depend on the layout. The known runtime messages stay deferred.

### Steps

1. **V1** Documentation and inventory: done.
2. **V2** Clarify A1 to A5: A4 and A5 on the development Mac (V2a; test corrections in V2a.1, A6 and closing checks in
   V2a.2), A1, A2 and A5 in the macOS 15 VM (V2b), A3 (V2c). All causes and proposals are there, accepted on 2026-12-30.
3. **V3** Approved fixes only, with targeted tests, in [parts](#corrections-in-v3): done. V3a to V3d, V3c.1 and
   V3e, the [Sparkle security update](#sparkle-security-update-v3e), are accepted.
4. **V4** Release documents and candidate (B9 to B11): done, accepted on 2026-12-30. The project maintainer
   reviewed the release information in both languages, started the regular local candidate, confirmed version 0.12.0
   (Build 10) and sampled the editor and other basic functions. The personal checks of V6 remain. Checks for V5 and V6
   are in the [overview](#remaining-checks-in-v5-and-v6).
5. **V5** Compatibility of the candidate (B1 to B3) and A4 to A6, with the [keyboard points](#keyboard-test-a5):
   done, accepted on 2026-12-30, see [results](#results-of-v5). V5.1, the
   [skip condition for A7](#widget-slider-and-synthetic-mouse-a7), is accepted too.
6. **V6** Personal checks (B4 to B6): done, accepted on 2026-12-30 with V6.1 to V6.3, see [results](#results-of-v6).
   The statements about tested systems in guides, READMEs and release information were compared afterwards.
7. **V7** Complete regression (B7), once after all fixes: done, accepted on 2026-12-31. The first two runs had two and
   four failures, the [third](#third-run-of-v7) passed on `2d0eaab`. Heavy image comparisons run in the [optimized test
   build](../../CONTRIBUTING.md#optimized-test-build).
   Product code changed afterwards (A17), and the repetition passed on `38c805e` (V8o, 3,812 tests). It changed again with
   A20 and A23 to A27. The regression on `2a31cd4` (V8x) failed with one test error (A28), so a further complete regression follows, this time **after** a successful CI run and on exactly the
   same commit. Expected: 3,840 tests, 3,809 passed, the same 31 skips, no failure.
8. **V8** CI (B8) with A4 to A6 and the [keyboard points](#keyboard-test-a5), started by the project maintainer: three
   runs failed, the [fourth](#fourth-ci-run) passed on `2a31cd4`. A28 changed test code afterwards, so a fifth follows on the
   new commit. Product code is unchanged, so no new candidate and no new personal check are needed. Expected:
   3,837 selected tests (1,639 and 2,198), 3,779 passed, 58 skips; or 3,780 and 57 if
   the [mouse test of the widget slider](#widget-slider-and-synthetic-mouse-a7) can run. All tests run again. Then the complete local regression (V7).
9. **V9** Artifact acceptance (B12, B13) within the seven days the artifact is kept.
10. **V10** Signature and publication (B14, B15) by the project maintainer.
11. **V11** First automatic update, website, record and closing.

If product code changes after V7, reassess the affected checks and repeat the regression on the final state.

## Distribution branding

The build is self-contained. scripts/make-icon.swift converts Brand/Wupsy-Logo-v2.png into the app icon; build-app.sh copies Brand/Wupsy-MenuBar-Icon-v1.png as the template menu icon. scripts/dmg-background.swift uses Brand/WSS_Logo.png for the disk-image background. No sibling project checkout is read.

The public filename is Wupsy-<Version>.dmg (and .dmg.sha256); arm64 is a property of the executable. Successful verification removes obsolete generated architecture-suffixed files only from the configured output directory, excluding symlinks/subdirectories.

The app build copies LICENSE, THIRD-PARTY-NOTICES.md, BRANDING.md and BRANDING.en.md into Contents/Resources, and Brand/LICENSE into Contents/Resources/Brand/LICENSE. The bundle verifier requires all five notice/policy files before signing. The DMG copies that complete app, so those documents accompany its app/icon/background graphics without changing the disk-image root layout.
