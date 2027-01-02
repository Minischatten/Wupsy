# Contributing

Wupsy is a native macOS app derived from Ambient. Keep upstream copyright and license notices, identify sources for new code/assets and never include personal wallpaper packages, keys or local library data.

## Development and checks

Use Xcode with a Swift 6 toolchain, selected by xcode-select. The package uses Swift 5 language mode, system frameworks and the pinned [Sparkle package](docs/releases/DISTRIBUTION.md#embedded-sparkle-framework), which the first build downloads.

**Development toolchain.** Known to build the project: Swift 6.3.3 (Xcode 26.6, the macOS 26 test VM) and Swift 6.4.2 (Xcode 27.2, the development Mac), and the regular macOS workflow on `macos-26`. A minimum compiler version has not been established, and older Swift compilers need not be supported. One older toolchain was tried: Swift 6.2.4 (Xcode 26.3 on a `macos-15` runner, December 2026) stops with "the compiler is unable to type-check this expression in reasonable time" at six expressions (`WSSColorClipboard.swift:47`, `WSSRippleEffect.swift:53` and `:71`, `WSSSlimePuddleField.swift:225` and `:235`, `WSSStaticResources.swift:1172`). By decision these are not rewritten for it. The development toolchain and the deployment target are separate: the deployment target is macOS 14.0 (`Package.swift`, `scripts/config.sh`) and says which systems the finished app runs on; it says nothing about which compiler builds it, and an app built with the regular toolchain is the thing whose macOS 14 and 15 compatibility is checked. Python is needed only for the packaging layout tools (3.11+) and the standalone procedural fixture generators (3.10+).

```sh
bash scripts/format.sh --check
swift test --build-system swiftbuild --jobs 2
bash scripts/build-app.sh
```

For focused changes, first run the relevant test filters. The complete suite includes renderer and native AppKit tests that may need a real macOS display session; optional environment-dependent skips must be reported rather than hidden. Automated tests use synthetic fixtures and injected roots/preferences, never productive user data; for personal checks see [below](#personal-checks-identifiers-and-test-data). See [distribution](docs/releases/DISTRIBUTION.md) for bundle/signature checks and optional packaging.

Formatting is xcrun swift-format using .swift-format. The format script without --check edits source, tests and Swift scripts; run it deliberately. CI checks formatting/tests and builds a development DMG without signing secrets or automatic publication.

**Format rule (binding).** Before every commit that changes Swift sources or Swift tests, the format check (`bash scripts/format.sh --check`) must pass completely. Fix format errors before asking for the commit approval, or report them explicitly as an unresolved finding. Do not leave the check to the release preparation or to CI. If the local `swift-format` differs from the CI toolchain, the check with the CI-compatible toolchain (the macOS 26 VM) stays part of the release preparation. No new hooks, background processes or extra automation scripts.

### Isolated benchmark launches

For each interactive playback check, make a fresh app copy and generate an uppercase UUID with `uuidgen`. Set `WUPSY_BENCHMARK_DOMAIN` to `com.wirdschonsoftware.wupsy.benchmark.<UUID>`, give the copy that identifier plus `.host`, then ad-hoc sign it. Beside the copy create `BenchmarkRuns/<UUID>/` with these inputs.

- Set both `HOME` and `CFFIXED_USER_HOME` to the absolute path of its fresh `Home` directory. Create `Library/{Preferences,Caches,Application Support}` under it.
- Put the synthetic managed library `Wupsy-benchmark-no-library.json`, its `Wallpapers` tree, `Wupsy-benchmark-playlists.json` and `initial.json` in the run directory. The initial settings require a Boolean `manuallyPaused` and allow an optional `activeWallpaper` string.

Run the copy's executable with exactly `--benchmark --isolated-benchmark <UUID>`. Check stderr for both paths and the suite. Invalid paths, inconsistent identifiers and reused runs abort startup. Prepare a fresh copy for each retry. Ordinary `--benchmark` requires none of these settings. Start it through
`check_data.py run`, so that the settings and caches macOS stores outside `Home` are removed at the end:

```sh
python3 scripts/check_data.py run --identifier <domain> --identifier <domain>.host -- <executable> --benchmark --isolated-benchmark <UUID>
```

### Personal checks, identifiers and test data

Binding for every new check.

**Personal checks.** A separate development identifier is no general requirement. Realistic checks with the
regular identifier `com.wirdschonsoftware.wupsy` and the real library are allowed if the project maintainer has
approved them and a current, verified library backup exists. A backup is current as long as it contains everything
the maintainer wants to keep; unimportant test wallpapers added since then need no new backup. The maintainer decides
this when approving the check. Automated tests keep using isolated synthetic data. Deliberate destructive fault checks, such as interrupted
writes, damaged files or forced failures, stay in separate check environments. Procedures written for a separate
test account, such as the [restore acceptance](docs/formats/RESTORE-TRANSACTION.md#safe-manual-acceptance), keep
their own conditions.

**Development identifier.** The fixed, optional identifier for development builds is
`com.wirdschonsoftware.wupsydev`. Regular development builds use either it or the regular identifier, never
changing ones.

- **Default:** `build-app.sh` builds `Wupsy.app` with the regular identifier. Started normally, it uses the real
  library and settings, and the rule for personal checks applies.
- **Only when explicitly needed:** `build-app.sh --development` builds `WupsyDev.app`, shown as "Wupsy Dev", from the
  same program code. It keeps library, playlists, drafts, caches, temporary editor folders and settings
  [apart](docs/ARCHITECTURE.md#identity-data-and-isolation), starts with an empty library and takes nothing over.
  Launching at login and updates are locked, and the app contains neither update key nor feed. `verify-app.py`
  accepts it only with `--development`; release and disk image checks reject it.

Both apps can run at the same time but then both draw on the desktop. Quit the other one for visual checks.

**Other identifiers.** Automated tests and special check environments may use a different identifier only where it
is technically necessary, for example for the [isolated benchmark launches](#isolated-benchmark-launches), whose
UUID the app verifies. The editor list check and the preview programs have fixed identifiers of their own. A new name contains `wupsy` and the unique identifier of the check, so that everything it
leaves can be attributed later.

**Temporary test data.** Test data, settings and caches do not stay permanently after a completed check. This
includes what macOS stores outside the build folder under the identifier, such as preferences, caches and
Application Support. Record identifiers and storage places in the section's
[`BESTAND.md`](docs/DEVELOPMENT-ARTIFACTS.md#bestandmd). Required evidence, measurements, reports and check
environments still in use are kept. Tests and check apps [remove their own data](#temporary-files-of-tests). If new
leftovers appear, find and fix the cause instead of only removing them by hand again and again. All
other leftovers need the approval of the project maintainer. Every deletion follows the
[safety rules](#safety-rules-for-destructive-check-scripts).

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

`RuntimeWarningLog` finds SwiftUI and layout warnings logged since it was created. Use it instead of reading the log by
date: a process also returns the warnings of earlier tests. SwiftUI calls `onDismiss` before a sheet is detached. Wait
for `NSWindow.didEndSheetNotification` before opening the next one. The output of a test run is not enough: on macOS 26
some of these warnings are only in the system log, which this helper reads.

Key and mouse events in tests must look like real ones. Arrow keys carry the marks `numericPad` and `function`, brackets
need the modifiers of the keyboard layout, and a click needs its mouse-up in the event queue (`ManualShortcutTests`).

A test window that only carries content gets `animationBehavior = .none`. On macOS 26 under load the window animation of
AppKit can otherwise keep the closed window and its document alive, which fails later release tests. A test that counts
messages of an editor document must hold the preview (`preparePreview`), which publishes when it becomes ready.

A test closes a popover the way a person does, for example with Escape, and waits until it is gone. Closing its window
directly keeps the window behind it alive on macOS 26. In simplified test windows also set `animates = false` when the
popover is about to open. `Task.yield()` guarantees no order: wait for a provable event instead.

`WidgetSliderValueTests.testMouse` is the only test with a skip condition for synthetic mouse events. It skips only in a
virtual machine whose ordinary SwiftUI slider provably ignores the same events, never on a physical Mac
([rule and limits](docs/releases/DISTRIBUTION.md#widget-slider-and-synthetic-mouse-a7)). Do not copy the condition to
other tests without approval.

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

Run the full local regression on a physical Mac without any test filter, including
the [desktop tests](scripts/ci-desktop-tests.txt). Each of these three tests needs
a working synthetic mouse drag and must pass for release. A skip is insufficient.
Keep all tests in the same target. Adding another method to the class leaves it in CI.
Changing the desktop list requires explicit review and approval.

- Each parallel CI job builds and lists the entire target with the optimized debug
  options above. [ci-test-part.sh](scripts/ci-test-part.sh) uses
  [ci-inventory.py](scripts/ci-inventory.py) to partition full SwiftPM identities
  (`Module.Class/method`). Part 1 uses `--filter` with `TEST_PART_1` from
  `.github/workflows/ci.yml`. Part 2 uses one `--skip` expression combining that
  pattern and the three escaped, anchored desktop identities. Selection fails
  if part 1 would include a desktop test or either CI part would be empty.
- Each job uploads its full list (`all.txt`), selected list (`part.txt`) and
  commit, part, pattern, options and counts (`source.txt`) before execution.
  XCTest starts and completions must each match the selected names exactly once.
  Runtime skips stay visible. The press without a value change
  (`testAPressWithoutChangeKeepsTheNotice`) stays in CI and must pass.
- The [release gate](docs/releases/DISTRIBUTION.md#github-releases) verifies both selections
  against the checked-out desktop list. Run `python3 scripts/test-ci-inventory.py`
  for offline selection and gate regression checks.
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

### macOS 15 artifact check

`.github/workflows/macos15-compat.yml` ("macOS 15 artifact check") checks a development
build on macOS 15 that the macOS workflow has already built with the regular toolchain.
It compiles nothing and runs **no XCTest suite**. It is started manually, is independent of
the macOS workflow and its release gate, uploads logs only and publishes nothing, so it is
**no release evidence**. It runs on standard runners only (free for this public repository);
the `macos-15` image is retired on 2027-11-29.

- **Start:** Actions, "macOS 15 artifact check", input `run_id`: the number at the end of the
  address of a completed run of the macOS workflow (`ci.yml`) of this repository. The run
  must still hold its artifact `Wupsy-development` (kept for 7 days); the run itself may have
  failed tests, which the summary then states.
- **Selection and origin** (`scripts/ci-compat-artifact.sh`): rejected are a run of another
  repository, fork or workflow, a run that is not completed, a missing, expired, empty or
  ambiguous artifact, content other than DMG, checksum and provenance file, a wrong or
  different checksum, a provenance file whose commit, repository, run, attempt, version or
  file name contradicts the run, and a disk image that does not verify.
- **App** (`scripts/ci-compat-app.sh check`): arm64 only, exactly one macOS platform, minos 14.0,
  the SDK the app was built with (recorded, not compared with the runner's), Info.plist version
  and build as in the provenance, ad-hoc signature, strict `codesign` verification including
  nested code, the bundle check of `verify-app.py` with the Sparkle framework, linked
  libraries and weak imports in the log. The deployment target is read from `scripts/config.sh`
  of the checked-out commit.
- **Isolated start** (`smoke`): the isolated benchmark launch above with an empty synthetic
  library. It shows that the program loads under macOS 15 (no missing library or symbol),
  reaches its isolated initialization, keeps running for 15 s and leaves no crash report. A
  quit through an Apple event is reported as controlled; if only SIGTERM ends the program,
  the summary says "regular program quit NOT verified" and it is not counted as a pass.
- **Not covered:** an interactive start (menu bar, wallpapers, windows, rendering), GPU
  behavior, real displays, and macOS 14. A pass does not replace the manual check in a
  macOS 15 VM.
- **Records:** artifact `macos15-compat-check` with provenance of the runner (image, OS),
  origin of the artifact, stage table with the kind of cause for the first failing stage, logs
  and crash reports; the same in the job summary.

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

### Temporary files of tests

Every test process uses `wupsy-tests-<UUID>` in the temporary directory of the user, also for what the editor
stages. It is set up before the first test (`Tests/WupsyTestStart`, `TestTemporaryFolder.swift`), and
`FileManager.temporaryDirectory` returns it in the test module. Processes started by a test inherit it. Do not
use `NSTemporaryDirectory()` for test data.

**Settings.** Name the preference domain of a test with `testDomain("Name")`, never with a plain string. It
returns a complete path inside the test folder, and `cfprefsd` keeps the file there. With a plain name the file
lands in `~/Library/Preferences`, whatever `HOME` or `CFFIXED_USER_HOME` say, and stays there empty after the
test has cleared it. A test checks the sources for this.

**Cleanup.** The process that created the folder removes it at its end, and only this exact folder. After a crash
or a kill a watcher (`scripts/check_data.py watch`) does so. Only a power failure leaves the folder behind.

**Check apps** with an identifier of their own run through `scripts/check_data.py`, on the command line or as a
module as in `scripts/editor-list/check.py`. If the script itself was killed, `check_data.py finish <record>`
completes the cleanup of that run; the path of the record is printed at the start. The counter-checks need no app:
`python3 scripts/test-check-data.py`.

### Isolated copies for builds

- Never copy a used build folder, including its generated build files, as the base for another build.
- For isolated instrumentation and counter-checks use fresh source clones, each with its own build folder. They are
  additional environments and need a [reason](docs/DEVELOPMENT-ARTIFACTS.md#building).

Generated build files can contain absolute paths. Building a copy can then change or delete files outside its
own build folder.

## Safety rules for destructive check scripts

Binding for every new or changed check script, on the host as well as in any VM. Existing scripts are not
revised as a whole. Background: in a check, a failed `source` left a variable empty, and a script emptied
the whole `~/Library/Caches` folder of the VM user.

1. **Fixed list.** Delete only through one shared function, and only what stands literally and completely in a
   list of allowed paths. No assembled paths, no wildcards.
2. **Refuse instead of guessing.** Empty, relative or ambiguous paths (`..`, `//`, trailing slash) and paths
   redirected by symbolic links end the script.
3. **Test identifier.** The last path component must contain the unique identifier of the check. Even a wrong
   list entry then never hits a parent folder such as `Caches`, `Library` or the home folder.
4. **All or nothing.** Check all targets first. If one is not allowed, delete none.
5. **Stop on errors.** Scripts end on unset variables, and every `source` is checked for success.
   `rsync --delete` and `defaults delete` count as deleting. Any unexpected deviation ends the run.
6. **Right environment.** Scripts verify before their first step that they run on the intended machine and volume, for a
   VM that they run in exactly that VM.
7. **Trial run.** Before the first real run, counter-checks with dummies show that forbidden targets are
   refused.
8. **Secure first, then clean up.** Copy logs and check data and compare them by checksum.
9. **Verify the restore before deleting a backup.** The restored state must match the backup.
10. **Incidents** are reported at once, and the faulty script is kept as evidence.

### Approved exceptions to rule 3

Older leftovers often carry no check identifier in their name. The project maintainer can approve an exception to
rule 3 for them, under these conditions:

- The approval is explicit, comes before the run and names rule 3, the exact targets as a checked, fixed path
  list, and the operation. For a long list, its checksum identifies it.
- It covers only this list and this operation, including a later step only if the approval names it. It is no
  precedent for other cleanups. This also holds for the exceptions of the cleanup after 0.12.0.
- It lifts rule 3 only. All other rules stay in force, and parent folders such as `Caches`, `Library` or the home
  folder are never a target.
- Every target is clearly attributable to Wupsy. A matching time alone is not enough; unclear targets stay.
- The approval and the list are kept with the log of the operation.

### Build folder of the macOS 26 VM

Standing approval of the project maintainer since 2027-01-02, for exactly one folder: `~/WupsyVM/Wupsy/.build` of the
test user in the [macOS 26 VM](#macos-26-test-vm). It may be deleted completely without asking again when needed, for example
after removed or renamed resources, with outdated or faulty build products, for a required complete rebuild, to free
space, or when the build products are no longer needed after a development phase. Only for this folder, the missing
identifier in the last path component (rule 3) is permanently approved.

All other rules stay in force. In particular, before every deletion:

- The VM and its volume are clearly identified.
- The target is checked as a complete, resolved absolute path. No symbolic link is followed.
- No build or test process uses the folder.
- It holds no relevant evidence and no permanently needed tool that exists only there.
- Any unexpected deviation ends the run.

The approval is no duty: keep the folder while reusing it makes sense. It never covers another `.build`, in particular
none on the development Mac and none in a permanent check environment.

### Tests that fill a volume

Binding rule. Such tests, for example `testFullVolume` with `WUPSY_OPERATION_VOLUME`, run only on a clearly identified,
successfully mounted synthetic test volume of limited size. If mounting fails or is not clearly confirmed, stop at once.

- Right before **every** start, prove that the path is the mount point of exactly the image created for this check, that it
  is a different volume from its parent folder, and that its total size is the small size chosen for the image. An existing
  folder proves nothing.
- Every failed or unclear step ends the script with an error before the test starts. Never continue without the proof, and never
  use a folder on a real volume instead.

Reason: on 2027-01-02 mounting failed unnoticed, and the test wrote 825 GB to the work volume before it was stopped.

### Data of the development identifier

For exactly these literal targets, `wupsydev` in any letter case counts as the identifier that rule 3 demands. This
is no permission to delete: every cleanup needs the approval of the project maintainer for that one operation, and
`WupsyDev.app` must not be running. All other rules stay in force.

- `~/Library/Application Support/WupsyDev`
- `~/Library/Caches/WupsyDev`
- `~/Library/Caches/com.wirdschonsoftware.wupsydev`
- `~/Library/HTTPStorages/com.wirdschonsoftware.wupsydev`
- `~/Library/HTTPStorages/com.wirdschonsoftware.wupsydev.binarycookies`
- `~/Library/Preferences/com.wirdschonsoftware.wupsydev.plist`
- `~/Library/WebKit/com.wirdschonsoftware.wupsydev`
- `WupsyDev` directly in the temporary folder of the user (`getconf DARWIN_USER_TEMP_DIR`)
- `com.wirdschonsoftware.wupsydev` directly in the cache folder of the user (`getconf DARWIN_USER_CACHE_DIR`)

A script contains the complete resolved paths. Never search for the beginning of a name: the regular identifier is
the beginning of both.

### Data of a check run

A check run may remove temporary data without a separate approval if all of these hold:

- The run created the data itself. For a folder of its own, the run created it under a new UUID. For data that
  macOS stores under the identifier of a check app, every target was verified as absent before the start.
- Before the start, the run recorded its identifier and the complete resolved paths of all targets. This record
  is the fixed list of rule 1. Its paths may be built only from the fixed places in `scripts/check_data.py` and
  the exact identifier.
- Only `scripts/check_data.py` deletes, or the test process its own folder, and only after the processes of the
  run have ended.
- If the cleanup was interrupted, it may be completed for exactly this record.

Never allowed on this basis: data of the regular app or of `WupsyDev`, backups, required evidence, data of
another run, and any selection by the beginning of a name, by age or by time. Leftovers without a record need
the approval of the project maintainer. All other rules stay in force.

## Recheck after every Sparkle update

Binding for every change of the embedded Sparkle version, also for minor versions. The late withdrawal
depends on [observed behavior of Sparkle 2.11.2](docs/ARCHITECTURE.md#update-limitations), and unit tests
cannot show whether a new version keeps it. Before such a change is accepted, repeat these checks with real
update installations between two isolated test builds:

1. Cancel at 50 %, 90 % and 100 %, right after the download and before the extraction, each more than seven
   seconds after the search. Sparkle's own timers hide the fault in shorter runs. Keep the main thread busy in
   some runs, otherwise a cancel at 100 % is rarely late.
2. Quit normally right after a late cancel. The cancelled update must not be installed and no helper may stay.
3. Lose the write access at 100 % and enter the administrator password (in a VM).
4. Search and install again right after a late cancel, and cancel late several times in a row.
5. Read Sparkle's source for the points named under update limitations.
6. Run `SparkleFeedErrorTests`: it shows whether the [causes of a failed
   search](docs/ARCHITECTURE.md#causes-of-a-failed-search) are still recognized.

Any deviation stops the change of the Sparkle version.

Single exception, decided by the project maintainer on 2026-12-30 and only for 2.11.2: in step 3 the prompt is cancelled
instead of answered with a password. The code of the withdrawal and of the connections did not change from 2.11.1. The
withdrawal of a real installer with root rights is therefore unchecked with 2.11.2. Step 3 applies in full to every
later version.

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
  `swift --version` (January 2027: macOS 26.7.4, Xcode 26.6, Swift 6.3.3).
- Synchronize from the repository, see [source synchronization](#source-synchronization).
- In `~/WupsyVM/Wupsy`: `swift build --build-tests --build-system swiftbuild
  --jobs 4`, then `swift test --skip-build --build-system swiftbuild --filter …`.
- Graphical AppKit, SwiftUI and Metal tests run directly over SSH while the user
  is logged in and the screen unlocked; an Aqua session run gave the same results.
- Only the project maintainer starts and shuts down the VM. Several agents or
  contributors may use it, never the same working copy at the same time.
- Known limitation under macOS 26.6.2 and 26.7.4 (VM): `WebImportRenderingTests`
  (`testStandaloneFileRendersAndCannotReadSiblingFolders`,
  `testProjectFolderRendersLocalResourcesFromManagedCopy`) fail deterministically,
  also alone. A web page loaded with `loadFileURL(_:allowingReadAccessTo:)` can then
  read a file outside the allowed folder, but only in the temporary folder of the user
  (`$TMPDIR`), where the tests keep their files. This does not depend on XCTest or
  Wupsy code. In Application Support, from where Wupsy loads its managed copies, the
  limit works, also with the real `Wupsy.app` (checked for 0.10.0 on macOS 26.7.4). The
  CI (macOS 26.7.3) and the physical Mac pass; why the CI differs from the VM is
  unknown. Do not change or skip the tests for it.

### Storage in the VM

Special rules for the VMs, in addition to the general rules for [development
artifacts](docs/DEVELOPMENT-ARTIFACTS.md). Evidence goes to `dist/<id>/` on the Mac, compared by checksum.

**macOS 26 VM**, `~/WupsyVM`:

- **One environment.** `~/WupsyVM/Wupsy` is the reusable compiler and test environment. Extra build copies need a
  [reason](docs/DEVELOPMENT-ARTIFACTS.md#building) and are named in the report.
- **Free space.** Measure it before every build. Below 25 GB, a cleanup proposal comes before further extensive build
  products.
- **Size.** Once `~/WupsyVM` takes up more than 20 GB, review its content and causes and say so in the report.
- **Next build.** Since the cleanup of 2027-01-02 `~/WupsyVM` holds only the source copy and Python for the layout
  check, about 120 MB, and no build products; the SwiftPM cache of the user is kept. Run `sync-vm.py`, then a complete build; `--skip-build` works only
  after it. `verify-release-vm.sh` needs a new clean checkout.

Approved exceptions to these limits cover only their own case.

**macOS 15 VM:** it mainly checks the compatibility of finished apps. No permanent build environment is kept there
unless explicitly needed and approved.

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
  after removing or renaming resource files ([standing approval](#build-folder-of-the-macos-26-vm)).
- Tests without a VM: `python3 scripts/test-sync-vm.py`; tests of the manual-acceptance logic and its
  connection to `verify-release-vm.sh`: `python3 scripts/test-release-acceptance.py` (synthetic data, no DMG).
- The synchronized copy is no Git checkout and serves checks of the working tree.
  `scripts/verify-release-vm.sh` needs a Git checkout: run it in a separate
  checkout of the release commit beside it, never in `~/WupsyVM/Wupsy`
  (`sync-vm.py` refuses a destination with `.git`). Pass the full commit SHA as
  the first argument; version and build default to the release being prepared.
  The same script has an artifact mode for an existing CI release DMG, without a
  build or test run ([usage](docs/releases/DISTRIBUTION.md#checking-a-ci-release-artifact)). The final
  release check requires a manual acceptance file (`--abnahme`); `--nur-technisch` is never
  a release approval; the full mode is a development check only
  ([acceptance](docs/releases/DISTRIBUTION.md#manual-release-acceptance)). Its
  layout check uses a separate Python 3.13 environment in `~/WupsyVM/venvs/release-layout`
  ([setup](docs/releases/DISTRIBUTION.md#python-environment-for-the-layout-check)).

### Compiler compatibility check

Binding rule. Before a planned complete GitHub CI run, if Swift code changed
since the last successful check, run all three in the VM:

- `scripts/build-app.sh` (optimized ARM64 release build)
- `swift build --build-tests --build-system swiftbuild`
- `swift test list --skip-build --build-system swiftbuild` after the test build, with
  the same options as that build. It must exit with 0, which proves that the test
  bundle and its libraries load, and list the complete test inventory: compare the
  `WupsyTests.` lines with the inventory of the same source state on the host.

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
- [Editor](docs/anleitungen/EDITOR.md), [architecture](docs/ARCHITECTURE.md), [scene format](docs/formats/WSS-SCENE-FORMAT.md), [effect contracts via the index](docs/effects/WSS-EFFECTS.md), [Trail](docs/effects/WSS-TRAIL.md), [backup](docs/formats/BACKUP-FORMAT.md) and [restore](docs/formats/RESTORE-TRANSACTION.md) define the current contracts.

## Change requirements

Preserve saved precision, strict validation, resource limits and immutable asset ownership. A display-format change must not round stored data. A renderer change needs deterministic CPU/GPU checks where applicable and separate visual review. Test behavior and safety properties; do not replace reference values merely to make tests pass.

Save, Save As, active-wallpaper refresh, playlist switching and restore have distinct commit points. Keep stale-result rejection, cancellation and failure behavior explicit; consult architecture and restore contracts before changing them. Unsupported project data must fail with an actionable error rather than disappear or invoke a fallback converter.

Use independent immutable generations for image/mask/field edits. Do not overwrite original media, remove old generations needed by Undo or perform automatic cleanup of unproven ownership; the only permitted removal of resource files follows the [cleanup contract](docs/WSS-RESOURCE-CLEANUP.md). Filesystem tests must cover failure and symlink/path boundaries.

New code/media must have documented origins and compatible permissions; algorithm names alone are not evidence of implementation provenance. Report security issues using [SECURITY.md](SECURITY.md).
