# Distribution and signing

The DMG layout tools require Python 3.11 or newer (including the interpreter used to create `.venv`).

`VERSION` is the single release-version source. `scripts/config.sh` defines paths and an optional `BUILD_NUMBER`. Builds write only to `dist/` unless `DIST_DIR` is explicitly supplied; development and check builds [supply it](../DEVELOPMENT-ARTIFACTS.md#building). Wupsy uses `com.wirdschonsoftware.wupsy`, its own Application Support and cache roots, and a fresh preference domain. There is no Ambient data migration. Only an explicit `build-app.sh --development` builds the separate `WupsyDev.app` ([rules](../../CONTRIBUTING.md#personal-checks-identifiers-and-test-data)); it is never distributed, and `build-dmg.sh` never builds it.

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
5. Download the `Wupsy-development` artifact from that run before its retention expires. It contains `Wupsy-<Version>.dmg`, `Wupsy-<Version>.dmg.sha256` and `Wupsy-<Version>.provenance`, with the version taken from `VERSION`. Confirm that the provenance file names the intended full SHA. Keep the original archive unchanged until the publication is finished ([retention](../DEVELOPMENT-ARTIFACTS.md#ci-runs-and-their-artifacts)).
6. In the directory containing both extracted files, verify the checksum:

   ```sh
   shasum -a 256 -c Wupsy-*.dmg.sha256
   ```

Test the downloaded DMG's installation and app startup before release. A maintainer then creates the release tag at the exact source commit used by the successful run and uploads the verified DMG, its matching `.sha256` file and the signed `appcast.xml` to a draft release as described in [signed updates](#signed-updates), rather than uploading the enclosing Actions artifact ZIP. The checksum refers to the DMG, not the artifact ZIP. Further release obligations (README files, website) are in [PROJECT.md](../../PROJECT.md#releases).

CI uses no signing secrets, neither for Apple nor for updates. It uploads development artifacts only; it does not create tags, publish GitHub releases or notarize the app. Preview releases must say they are ad-hoc signed, not Developer ID signed and not notarized. Verify that no personal wallpaper assets or local paths enter the archive. The local build procedure above remains an alternative for maintainers.

See [third-party notices](../../THIRD-PARTY-NOTICES.md) for current attribution and historical provenance limits. No personal wallpaper media is included. Branding reuse is separately described in [German](../../BRANDING.md) and [English](../../BRANDING.en.md), subject to existing rights.

## Findings of the 0.12.0 release checks

Wupsy 0.12.0 is released. The complete plan with every finding (A1 to A28), cause, correction and check stays readable
[at the release tag](https://github.com/Minischatten/Wupsy/blob/v0.12.0/docs/releases/DISTRIBUTION.md#release-plan-for-0120).
Kept here: rules and findings that still apply. Nothing below is approved for work; the tasks are in [future
ideas](../FUTURE-IDEAS.md).

### Open points and limits

- **macOS 14:** the corrections for keyboard navigation (A2) and the layer list (A8) include it as a precaution only. It was
  not checked.
- **Covered preview windows (A4, A6):** covering is the proven cause of the reproduced test failures and only the probable
  cause of the earlier ones. Floating windows of other tests can still cover a window; `WSSPreviewTransferTests` then report
  a failed presentation precondition.
- **Keyboard test (A5):** do not bring back the skip condition of `testArrowKeysMoveOneStep` as a precaution. If it fails,
  include its history from the release plan.
- **Slider keys (A11):** each key redraws the slider first, about 15 ms on the M4 Max and 47 ms in the macOS 15 machine. With
  very fast key repeat on a slow Mac the slider can continue briefly after the key is released.
- **Raised notes:** accepted are slightly uneven gloss in the drop of the clef with separated lines at rims of 3 to 4.5 %, a
  narrower ring in the dot of the clef with merged lines, and round thin strokes at around 3 %. Bevel and rim need more GPU
  time.
- **Refusal by older versions:** checked in the published 0.11.1 only, not in 0.10.0 and earlier. Its messages for notes above
  512 pixels and for the backup do not name the newer version.
- **Layer list (A16):** VoiceOver and other programs can select past the editor window. A short jump back is conceivable
  there and was not examined.
- **Closed windows (A18, A22):** why a window animation of AppKit sometimes never ends on macOS 26 is unknown. Whether it can
  hold a document in the running app after a pattern popover was closed with Escape is not proven either way.
- **Canvas image (A21):** if only the check `!Task.isCancelled` is removed, the test still passes, because the comparison of
  the view discards the result.
- **Manual (A23, A27):** the shortcuts do not react while Caps Lock is on, and ⌘[ and ⌘] can stay without effect on layouts
  for other scripts. Opening the manual while Wupsy is in the background could not be tested automatically.
- **Not run again on macOS 15** with targeted tests: the corrections of the manual shortcuts, its search field and initial
  focus, and of the editor draft (A23 to A27). The release app itself was checked there by hand.

### Sparkle 2.11.2

The flaw [GHSA-x8vx-9cjg-vr2f](https://github.com/sparkle-project/Sparkle/security/advisories/GHSA-x8vx-9cjg-vr2f) of
Sparkle 2.11.1 and earlier is fixed with the update to 2.11.2. The silent automatic mode stays a possible later
development. [Update limitations](../ARCHITECTURE.md#update-limitations)

Remaining risks:

- The administrator prompt stays possible in the short time at the end of the download.
- An installer started with administrator rights is not approved, but exists until it is withdrawn. 2.11.2 makes an
  attack on it harder and does not rule it out: the usual places of Wupsy fall under the remaining limitation.
- Updates from an installed 0.11.1 still run with Sparkle 2.11.1 and without the new checks.
- The withdrawal of a real installer with root rights was not tried with 2.11.2 (E4).
- A start from quarantine (App Translocation) was not checked.

### Widget slider and synthetic mouse A7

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

Limits: in a virtual machine that ignores the events, the test says nothing about dragging. In the CI
run of the release it was skipped on the GitHub runner.

### Undo of Bubbles sliders (A13)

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
  app. Cause and effect were not examined. `AttributeGraph: cycle detected` appeared in both virtual machines in
  `testReturnAndResetAlternate`, `testTextNumbersKeepTheFocusAfterReturnAndReset` and
  `testArrowKeysChangeNothingAfterAFocusChangeOrClosing`. Its cause was not examined, and nothing is known about
  whether it is harmless.
  `onChange(of: Double) action tried to update multiple times per frame` appeared while an early version of the drag
  test sent mouse events without a pause, also with the old code. The pause of 30 ms between them did not end these
  messages: they came back in the second V7 run, from the Undo steps of the same tests, see [skipped observer
  calls](#skipped-observer-calls-a15). Whether a real mouse can cause them is unknown.

### Skipped observer calls (A15)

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

### Deferred findings of V7

The project maintainer accepted on 2026-12-31 that these findings are examined in a [later
version](../FUTURE-IDEAS.md#swiftui-runtime-messages-and-the-focus-ring), not for 0.12.0. No message is hidden or
filtered, and no check for messages is weakened.

| Finding | Where | State |
|---|---|---|
| `Publishing changes from within view updates` | macOS 15, passing tests of `WSSEditorKeyboardNavigationTests`; 4,812 lines in V7.9, 3,806 in the runs of V7.10 | Cause and actual effect are not known. Not caused by V7.2: the log shows it before. The report of V7.5 said that the message appeared nowhere. That was wrong, it covered only the slider tests |
| `AttributeGraph: cycle detected` | macOS 26 and 15, three passing keyboard tests | Cause and effect are not known |
| Skipped calls of the observer of the document revision | Undo faster than the window draws | [A15](#skipped-observer-calls-a15) |
| `onChange(of: Double)` message | As above | Origin unexplained |
| `onChange(of: Optional<Int>)` message | macOS 27, manual window: `ManualScrollTests`, once in each of the three V7 runs | Cause and effect are not known. Missing in the reports of the first two runs, see the [third run](https://github.com/Minischatten/Wupsy/blob/v0.12.0/docs/releases/DISTRIBUTION.md#third-run-of-v7) |
| `Invalid view geometry: width is negative` | macOS 27, passing tests of settings and appearance; 24 per run | Cause and effect are not known |
| `Context leak detected, CoreAnalytics returned false` | macOS 27, many passing tests; the count varies between runs | Cause and effect are not known |
| Focus ring at the old position after Undo or Redo | macOS 27 | Known SwiftUI limitation, [A13](#undo-of-bubbles-sliders-a13) |

The slider tests corrected in V7.2 must still not log `Publishing changes from within view updates`; their check is
unchanged.

### Deferred findings of V8

Deferred by the project maintainer on 2027-01-01; no examination and no correction for 0.12.0
([later work](../FUTURE-IDEAS.md#small-findings-in-the-manual-window)).

| Finding | Where | State |
|---|---|---|
| `onChange(of: Optional<Int>)` message after fast jumps in the text of the manual | macOS 27 and 26, mainly under load; 1 and 3 in 180 test runs each | Known since [V7](#deferred-findings-of-v7). Also without the corrections A23 to A25 and without any key. No wrong result was seen; the cause is not finally proven |
| One text editor object of macOS stays in memory per opening of the manual with a search | macOS 27 and 26 | It holds no session, view or window. On macOS 27 the same with the former key handling. Size and cause are unknown |
| ⌘F less than a millisecond after Escape leaves the search field without the focus | Measured on macOS 27 | From one millisecond on it works. The same before the corrections |

## Distribution branding

The build is self-contained. scripts/make-icon.swift converts Brand/Wupsy-Logo-v2.png into the app icon; build-app.sh copies Brand/Wupsy-MenuBar-Icon-v1.png as the template menu icon. scripts/dmg-background.swift uses Brand/WSS_Logo.png for the disk-image background. No sibling project checkout is read.

The public filename is Wupsy-<Version>.dmg (and .dmg.sha256); arm64 is a property of the executable. Successful verification removes obsolete generated architecture-suffixed files only from the configured output directory, excluding symlinks/subdirectories.

The app build copies LICENSE, THIRD-PARTY-NOTICES.md, BRANDING.md and BRANDING.en.md into Contents/Resources, and Brand/LICENSE into Contents/Resources/Brand/LICENSE. The bundle verifier requires all five notice/policy files before signing. The DMG copies that complete app, so those documents accompany its app/icon/background graphics without changing the disk-image root layout.
