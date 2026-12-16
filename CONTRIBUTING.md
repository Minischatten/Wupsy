# Contributing

Wupsy is a native macOS app derived from Ambient. Keep upstream copyright and license notices, identify sources for new code/assets and never include personal wallpaper packages, keys or local library data.

## Development and checks

Use Xcode with a Swift 6 toolchain, selected by xcode-select. The package uses Swift 5 language mode and system frameworks. Python is needed only for the packaging layout tools (3.11+) and the standalone procedural fixture generators (3.10+).

```sh
bash scripts/format.sh --check
swift test --build-system swiftbuild --jobs 2
bash scripts/build-app.sh
```

For focused changes, first run the relevant test filters. The complete suite includes renderer and native AppKit tests that may need a real macOS display session; optional environment-dependent skips must be reported rather than hidden. Use synthetic fixtures and injected roots/preferences, never productive user data. See [distribution](DISTRIBUTION.md) for bundle/signature checks and optional packaging.

Formatting is xcrun swift-format using .swift-format. The format script without --check edits source, tests and Swift scripts; run it deliberately. CI checks formatting/tests and builds a development DMG without signing secrets or automatic publication.

**Format rule (binding).** Before every commit that changes Swift sources or Swift tests, the format check (`bash scripts/format.sh --check`) must pass completely. Fix format errors before asking for the commit approval, or report them explicitly as an unresolved finding. Do not leave the check to the release preparation or to CI. If the local `swift-format` differs from the CI toolchain, the check with the CI-compatible toolchain (the macOS 26 VM) stays part of the release preparation. No new hooks, background processes or extra automation scripts.

### Isolated benchmark launches

For each interactive playback check, make a fresh app copy and generate an uppercase UUID with `uuidgen`. Set `WUPSY_BENCHMARK_DOMAIN` to `com.wirdschonsoftware.wupsy.benchmark.<UUID>`, give the copy that identifier plus `.host`, then ad-hoc sign it. Beside the copy create `BenchmarkRuns/<UUID>/` with these inputs.

- Set both `HOME` and `CFFIXED_USER_HOME` to the absolute path of its fresh `Home` directory. Create `Library/{Preferences,Caches,Application Support}` under it.
- Put the synthetic managed library `Wupsy-benchmark-no-library.json`, its `Wallpapers` tree, `Wupsy-benchmark-playlists.json` and `initial.json` in the run directory. The initial settings require a Boolean `manuallyPaused` and allow an optional `activeWallpaper` string.

Run the copy's executable with exactly `--benchmark --isolated-benchmark <UUID>`. Check stderr for both paths and the suite. Invalid paths, inconsistent identifiers and reused runs abort startup. Prepare a fresh copy for each retry. Ordinary `--benchmark` requires none of these settings.

## Test and CI notes

The CI strategy is binding and summarized in
[PROJECT.md](PROJECT.md#testing-and-github-ci). Virtual machines and the GitHub
runner use a paravirtual GPU that confirms no on-screen Metal presentation, so CI
cannot check that a transition still is removed after a presented frame or that
a paused frame is confirmed; other presentation checks are skipped or relaxed
there. Run affected classes with `WUPSY_REQUIRE_METAL_PRESENTATION=1` on a
physical Mac. Tests that require presentation use the shared window setup, see
[Metal presentation](docs/METAL-PRESENTATION.md#tests-that-require-presentation).
Tests that depend on the decode size of pictures use a simulated display
(`PausedSettingsChangeTests.Fixture(display:)`) and expected widths written out
by hand per geometry, never the display of the machine. Tests of GIF timing run
the real player on `ManualGIFScheduler` instead of comparing wall clock gaps with
narrow upper bounds. Real-time tests may check order and lower bounds only.
Tests must not assume a confirmation, a fixed delay for bounded
retries (wait for `isEditorFrameSettled`), or that two directly consecutive
accessibility actions add up.

### Optimized test build

The CI compiles the tests in the debug configuration with extra optimization:

```sh
swift build --build-tests --build-system swiftbuild --jobs 2 -Xswiftc -O -Xswiftc -assert-config -Xswiftc Debug
```

Local `swift test` and `swift build` stay unoptimized (nothing is set in
`Package.swift`). The options above are optional locally (`swift test` accepts the
same ones); the build then needs about 2.7 times the compile time and the tests
run about 2.4 times faster.

### Split test run and resource log in CI

The CI runs the whole suite in two parallel jobs. Each job makes its own test build
with the options above and runs one part with `--skip-build`
(`scripts/ci-test-part.sh`):

```sh
swift test --skip-build … --filter '^WupsyTests\.([A-V]|WSS[A-E])'   # part 1
swift test --skip-build … --skip   '^WupsyTests\.([A-V]|WSS[A-E])'   # part 2
```

- The pattern is `TEST_PART_1` in `.github/workflows/ci.yml`. Both parts use the
  same pattern, so together they run every test exactly once (2,886 tests, 1,232 and
  1,654, checked against `swift test list`). A job stops if its part would be
  empty, and fails if XCTest reports fewer or more tests than its part selects.
  Never remove a test or skip one to move it between the parts.
- Each job uploads its selection (`test-selection-part-1`/`-2`: the listed suite,
  its part, commit, pattern and options). The release gate checks that both jobs
  listed the same suite of the same commit and that the parts are disjoint and
  complete ([release gate](DISTRIBUTION.md#github-releases)).
- The test jobs register the app's document and drag types with
  `scripts/register-test-app.sh`: a bundle with only the Info.plist of the release
  build (`scripts/app-info-plist.sh`), checked with `scripts/check-app-types.swift`.
  They need no release build.
- A failure in one part does not stop the other part or the packaging.
- `NSUnbufferedIO=YES` makes the test output appear while the tests run. Without it
  the output arrives in blocks of 16 KB, and the last lines of an aborted run are
  missing.
- `scripts/ci-resource-log.sh run <phase> -- <command>` runs a command and prints a
  `RESLOG` line (memory pressure, memory, compressor, swap, disk, process sizes)
  about every 30 seconds into the step log: in the package job around the release
  build, in each test job around its test build and its part. It changes neither
  output nor exit status of the command and stops its sampler on every path.

- **Never plain `-O` (or `-Ounchecked`).** It removes `assert`, `assertionFailure`
  and the standard library debug checks, such as the bounds checks of unsafe buffer
  pointers, and tests would pass over defects without any message.
  `-assert-config Debug` keeps them. `DEBUG` and `-enable-testing` stay defined.
- **Both modules are protected independently.**
  `AssertionConfigurationGuardTests` checks the test module and, through the
  debug-only `AssertionConfigurationProbe`, the `Wupsy` module: a controlled side
  effect inside `assert` proves that assertions are evaluated, and
  `_isDebugAssertConfiguration()` (public but underscored standard library function,
  true only for the debug assert configuration) proves the standard library checks.
  No assertion fails on purpose. Do not set optimization flags per module.
- **`-assert-config` is not a guaranteed compiler interface** (hidden option).
  After every toolchain change repeat the guard tests and the safety counter-checks
  in an isolated checkout. The product and test-module guards must pass with the regular debug
  configuration and with `-O -assert-config Debug`. Plain `-O` must fail both guards. Optimizing only
  the product with plain `-O` must fail the product guard while the test-module guard passes.
- The first full CI run with this build took about 37 instead of 69 minutes (a single
  run, not a guaranteed run time).

### macOS 15 compatibility check

`.github/workflows/macos15-compat.yml` ("macOS 15 compatibility check") is started manually
and is independent of the macOS workflow and its release gate. It is **no release
evidence**; it uploads logs only, never an app, and publishes nothing. It runs on the
standard `macos-15` runner (ARM64, 3 cores, 7 GB) with Xcode 26.3 (Swift 6.2.x), the
newest toolchain of that image; every job fails at once if the OS, the architecture or
the toolchain differs. Standard runners are free for this public repository (larger
runners are billed and are not used). The image will be retired on 2027-11-29.

- **Build job:** the regular `scripts/build-app.sh` (no DMG), then
  `scripts/ci-compat-app.sh check` (arm64, `minos 14.0`, SDK, Info.plist, ad-hoc
  signature) and `scripts/ci-compat-app.sh smoke`: an isolated benchmark-mode start
  with an empty synthetic library. It proves that the program loads under macOS 15,
  reaches the isolated initialization and runs for 15 s without a crash report. It is
  not an interactive start: menu bar, wallpapers, windows and rendering are not
  checked. A quit through an Apple event is reported separately; the SIGTERM fallback
  is a warning, not a pass.
- **Input `scope`:** `representative` (default) builds the tests with the options of the
  macOS workflow and runs the classes of `scripts/ci-compat-classes.txt`
  (`scripts/ci-compat-select.sh`). A class without a test, an empty selection or a
  different number of reported tests fails the job. `full` runs the whole suite in the
  two parts of the macOS workflow with its unchanged scripts; the last job checks that
  both parts are disjoint and complete. A class list needs maintenance when classes
  are renamed.
- **Records:** every job writes provenance (commit, run, image, OS, Xcode, Swift, SDK,
  options, hardware) and a stage table (`scripts/ci-compat-env.sh`) into the job summary
  and the artifact `macos15-compat-*`. The table names the first failing stage and
  what kind of cause it points to: provisioning or toolchain, compiler or build
  system, metadata, program start, test selection, or tests. A failing test needs its
  own cause analysis.
- **Limits:** a build error under Swift 6.2 says nothing about a Wupsy built with a newer
  toolchain, and a pass does not cover Metal presentation, GPU performance, the menu
  bar, real displays or macOS 14. The test options are those of the macOS workflow;
  a toolchain that rejects one of them fails the job instead of dropping it.
- **Later variant (not implemented):** to check an app built with the regular newer
  toolchain on macOS 15, add a job on `macos-15` that downloads the artifact `Wupsy-development` of an earlier
  macOS workflow run (input `run-id`, permission `actions: read`, artifacts are kept for
  7 days), verifies its checksum and provenance file, mounts the DMG and runs
  `scripts/ci-compat-app.sh check` and `smoke` on the app. It needs no Swift 6.2 build.

### Compiler warnings

Product and test sources should compile without warnings. Fix the cause instead
of suppressing a warning. Local helper functions in tests that touch AppKit need
`@MainActor`, and known accessibility selectors are written with
`#selector(NSAccessibilityProtocol.…)`.

Two accessibility deprecation warnings are accepted in tests. Keep both visible.

- [AccessibilityTestSupport.swift](Tests/WupsyTests/AccessibilityTestSupport.swift)
  uses `NSApp.accessibilitySetValue(_:forAttribute:)` to enable `AXEnhancedUserInterface`.
  Without it, SwiftUI exposes no child controls to the test process. Editor and manual
  tests need those controls to inspect and operate the actual accessibility tree.
  The public protocol has no equivalent setter. Reuse `enableEnhancedUserInterface()`,
  which documents the alternatives already tried.
- [ManualAccessibilityTests.swift](Tests/WupsyTests/ManualAccessibilityTests.swift)
  uses `accessibilityAttributeValue(_:)` to read `AXHeadingLevel` from the manual window's
  accessibility tree. The public protocol has no equivalent getter. The test verifies
  that the first heading exposes level 1 and a later heading exposes level 2.
  Inferring levels from the source document would bypass that check.

Revisit each exception only when an equivalent public API has been demonstrated
or the existing call stops working.

## macOS 26 test VM

**Internal WirdSchonSoftware development and test environment.** It is not
available to or required from outside contributors. A UTM virtual machine on the
Mac Studio runs targeted tests under macOS 26. For CI failures or relevant macOS compatibility problems, reproduce and
verify there before another complete GitHub CI run. It complements the physical
Mac and CI and replaces neither.

- Access: SSH alias `wupsy-vm`. Keys, passwords and the SSH configuration stay
  outside the repository.
- Separate working copy `~/WupsyVM/Wupsy`, logs in `~/WupsyVM/logs`. The host
  repository is only read.
- Check the environment first: `sw_vers`, `xcodebuild -version`,
  `swift --version` (Nov 29: macOS 26.6.2, Xcode 26.6, Swift 6.3.3).
- Synchronize from the repository, see [source synchronization](#source-synchronization).
- In `~/WupsyVM/Wupsy`: `swift build --build-tests --build-system swiftbuild
  --jobs 4`, then `swift test --skip-build --build-system swiftbuild --filter …`.
- Graphical AppKit, SwiftUI and Metal tests run directly over SSH while the user
  is logged in and the screen unlocked; an Aqua session run gave the same results.
- Only the project maintainer starts and shuts down the VM. Several agents or
  contributors may use it, never the same working copy at the same time.
- Known limitation under macOS 26.6.2 (VM): `WebImportRenderingTests`
  (`testStandaloneFileRendersAndCannotReadSiblingFolders`,
  `testProjectFolderRendersLocalResourcesFromManagedCopy`) fail deterministically,
  also alone. A web page loaded with `loadFileURL(_:allowingReadAccessTo:)` can then
  read a file outside the allowed folder. A minimal program without XCTest is
  restricted correctly on the same system, and a small XCTest package without Wupsy
  code reproduces the failure there but not on macOS 27.2.1. The CI (macOS 26.7.3) and
  the physical Mac pass. The cause inside the XCTest process is unknown, and it is
  not checked yet with the real `Wupsy.app` under 26.6.2 (open, part of the release
  artifact check, synthetic files only). Do not change or skip the tests for it.

### Source synchronization

```bash
python3 scripts/sync-vm.py
python3 scripts/sync-vm.py --check
```

- Source state: the working tree content of every file in the Git index,
  including uncommitted changes. Add new files to the index first; unknown files
  in build directories (`Sources`, `Tests`, `scripts`, `Test-Wallpaper`,
  `Package*.swift`) stop the run. The script prints commit, uncommitted changes
  and a digest of the file contents.
- A tracked symbolic link is synchronized as a link when its target is relative and
  stays inside the source tree (`Sources/Wupsy/Manual`, see
  [manual](docs/MANUAL.md#build-integration)); other links are refused.
- The destination is fixed to `~/WupsyVM/Wupsy`. Deleted and renamed files are
  removed there only if an earlier run recorded them in `.wupsy-sync/`. Build
  folders, logs and other directories stay.
- Unknown files in build directories of the copy (for example leftovers of the
  earlier procedure) also stop the run. Check them, then use
  `--quarantine-extras`, which moves them to `~/WupsyVM/quarantine/`.
- Success ends with `OK` and exit code 0; every copied file is then verified by
  SHA-256. After a failure the copy is marked incomplete. Run `--check` before a
  build if the copy or the source may have changed since.
- The incremental `.build` folder can keep removed bundle resources; delete it
  after removing or renaming resource files.
- Tests without a VM: `python3 scripts/test-sync-vm.py`.
- The synchronized copy is no Git checkout and serves checks of the working tree.
  `scripts/verify-release-vm.sh` needs a Git checkout: run it in a separate
  checkout of the release commit beside it, never in `~/WupsyVM/Wupsy`
  (`sync-vm.py` refuses a destination with `.git`). Pass the full commit SHA as
  the first argument; version and build default to the release being prepared.
  The same script has an artifact mode for an existing CI release DMG, without a
  build or test run ([usage](DISTRIBUTION.md#checking-a-ci-release-artifact)). Its
  layout check uses a separate Python 3.13 environment in `~/WupsyVM/venvs/release-layout`
  ([setup](DISTRIBUTION.md#python-environment-for-the-layout-check)).

### Compiler compatibility check

Binding rule. Before a planned complete GitHub CI run, if Swift code changed
since the last successful check, run both in the VM:

- `scripts/build-app.sh` (optimized ARM64 release build)
- `swift build --build-tests --build-system swiftbuild`

A newer Swift on the host and a debug build do not prove that the code compiles
with the VM's Swift version.
The check is not needed after every development phase or small change, and not
for documentation-only changes. The project maintainer decides when to run it and
starts the VM when needed.

## Code and documentation map

Start with [PROJECT.md](PROJECT.md) and read only the contracts needed for the current task.

- Sources/Wupsy: SwiftUI/AppKit UI, managed library, native document/renderer, editor, widgets and lifecycle.
- Sources/CArchive: public ABI declarations for the dynamically linked system libarchive, not a vendored implementation.
- Sources/WupsyObjC: the few calls that need Objective-C exception handling.
- Tests: isolated unit, filesystem, renderer, editor, playback and recovery checks.
- Test-Wallpaper: self-generated fixtures and their parameter/rights descriptions.
- scripts: build/verification, formatting and deterministic fixture generation.
- [Editor](docs/anleitungen/EDITOR.md), [architecture](docs/ARCHITECTURE.md), [scene format](WSS-SCENE-FORMAT.md), [effect contracts via the index](WSS-EFFECTS.md), [Trail](WSS-TRAIL.md), [backup](BACKUP-FORMAT.md) and [restore](RESTORE-TRANSACTION.md) define the current contracts.

## Change requirements

Preserve saved precision, strict validation, resource limits and immutable asset ownership. A display-format change must not round stored data. A renderer change needs deterministic CPU/GPU checks where applicable and separate visual review. Test behavior and safety properties; do not replace reference values merely to make tests pass.

Save, Save As, active-wallpaper refresh, playlist switching and restore have distinct commit points. Keep stale-result rejection, cancellation and failure behavior explicit; consult architecture and restore contracts before changing them. Unsupported project data must fail with an actionable error rather than disappear or invoke a fallback converter.

Use independent immutable generations for image/mask/field edits. Do not overwrite original media, remove old generations needed by Undo or perform automatic cleanup of unproven ownership. Filesystem tests must cover failure and symlink/path boundaries.

New code/media must have documented origins and compatible permissions; algorithm names alone are not evidence of implementation provenance. Report security issues using [SECURITY.md](SECURITY.md).
