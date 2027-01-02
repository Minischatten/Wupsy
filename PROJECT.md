# Wupsy project guide

Wupsy is a native wallpaper and desktop-widget app for macOS 14+ on Apple silicon. It uses SwiftUI/AppKit,
Metal and macOS system frameworks. The package uses Swift 5 language mode with a Swift 6 toolchain. Supported
content includes media, local web content and editable native WSS scenes. External Wallpaper Engine projects,
containers and arbitrary shaders are unsupported. Effect contracts describe the current native
implementation, without import profiles or emulation of an external wallpaper runtime.

## Documentation rule

Binding for all contributors and agents. Keep PROJECT.md a compact entry point for rules, current state
and open work. Aim for 150–250 lines, with complete rules taking priority.

- Keep technical details in the owning document. Separate user guides, contracts and historical records.
  Never include historical test statistics in user guides.
- Keep internal analyses, progress and acceptance records, temporary guides and measurements in ignored
  `docs/analysis/`, `docs/history/` or `dist/`. Share for review as needed. Track lasting technical
  documentation, required resources and reusable development and test tools.
- Replace stale status, remove completed work and avoid duplication. Never append development history here,
  including when asked to update PROJECT.md. Review documentation for accuracy and size after each task.
- Keep machine-specific absolute paths to private files, builds, measurements and external archives
  out of public repository documentation. They may appear in local reports.

## Read only what the task needs

Read only documents needed for the task. Use the [repository map](CONTRIBUTING.md#code-and-documentation-map).
For effect work start with the index and relevant contract, following only needed shared or specialist links.
Codex does not load this guide automatically.

## User files, resources and safety

- Import copies content into the managed library; external originals stay unchanged.
- Editing uses independent immutable asset generations; do not overwrite originals.
- Automated tests use only injected roots/preferences and synthetic fixtures, never productive user libraries,
  preferences or personal wallpapers. Preserve Undo-owned assets.
- `build-app.sh` builds with the regular identifier. `--development` builds the separate `WupsyDev.app`, only when
  explicitly needed.
- Personal checks may use the regular app identifier and the real library after approval by the project
  maintainer and with a current, verified library backup. Deliberate destructive fault checks stay in separate
  environments ([rules](CONTRIBUTING.md#personal-checks-identifiers-and-test-data)).
- Invalid or unsupported projects fail explicitly rather than being regenerated or converted.
- Do not infer cleanup ownership from plausible names or paths.
- Every new or changed check script that deletes anything, on the host or in a VM, follows the binding [safety
  rules](CONTRIBUTING.md#safety-rules-for-destructive-check-scripts).

## Git

- **All Git commit messages must be written in English.**
- Commit and push only after explicit approval.
- Manual product acceptance comes first where the change requires it. For pure test or documentation changes,
  explicit acceptance can be based on the final report.

## Documentation routes

- Product and content: [README](README.md), [scene support](docs/formats/SCENE-SUPPORT.md), [widgets](docs/formats/WIDGETS.md).
- WSS: [effects index](docs/effects/WSS-EFFECTS.md), [shared contracts](docs/effects/COMMON.md), [scene
  format](docs/formats/WSS-SCENE-FORMAT.md), [JPEG resources](docs/WSS-JPEG-RESOURCES.md), [path
  clipboard](docs/formats/WSS-PATH-CLIPBOARD.md), [inspector units](docs/INSPECTOR-UNITS.md).
- All bilingual user guides live in `docs/anleitungen/` and are indexed by the general guide
  ([English](docs/anleitungen/GUIDE.md#guides-for-every-topic),
  [Deutsch](docs/anleitungen/ANLEITUNG.md#anleitungen-zu-jedem-thema)). The [built-in manual](docs/MANUAL.md)
  reads these guides as its sole source. `docs/EDITOR.md` and `docs/EDITOR.de.md` point to the editor guides.
  Effect contracts live in `docs/effects/`.
- [Architecture](docs/ARCHITECTURE.md), [editor temporary files](docs/EDITOR-TEMPORARY-FILES.md), [editor
  drafts](docs/EDITOR-DRAFTS.md), [resource cleanup](docs/WSS-RESOURCE-CLEANUP.md), [backup
  format](docs/formats/BACKUP-FORMAT.md), [restore transaction](docs/formats/RESTORE-TRANSACTION.md), [security](SECURITY.md).
- [Development, tests and VM](CONTRIBUTING.md), [reorder QA](docs/LIBRARY-REORDER-QA.md),
  [development artifacts](docs/DEVELOPMENT-ARTIFACTS.md), [benchmarks](docs/BENCHMARKS.md),
  [GIF playback](docs/GIF-PLAYBACK.md) and [Metal presentation](docs/METAL-PRESENTATION.md).
- [Distribution](docs/releases/DISTRIBUTION.md), [third-party notices](THIRD-PARTY-NOTICES.md), branding
  ([Deutsch](BRANDING.md), [English](BRANDING.en.md)) and [future ideas](docs/FUTURE-IDEAS.md).

## Key architecture decisions

Contracts and reasons are in [architecture](docs/ARCHITECTURE.md) and the [scene
format](docs/formats/WSS-SCENE-FORMAT.md).

- Native WSS scenes only: typed, strictly validated documents; no conversion or fallback for unsupported
  data.
- Imports are copied into the managed library; editor assets are immutable generations, and save, apply and
  restore have separate commit points.
- Effects are native Metal renderers driven by the scene clock; per-event attributes are deterministic
  functions of persisted seeds.
- Wupsy runs as an accessory app for its whole run, without a Dock icon ([windows and
  activation](docs/ARCHITECTURE.md#windows-and-activation)).
- Update windows never activate Wupsy unasked. Two accepted exceptions still come to the front: automatic
  offers and failure notices after an update restart. Do not revert this ([binding
  rule](docs/ARCHITECTURE.md#update-window-order)).
- Web wallpapers are trusted content with unrestricted network access; custom widgets run offline without
  scripts ([security](SECURITY.md)).
- Releases are ad-hoc signed, without Developer ID or notarization ([distribution](docs/releases/DISTRIBUTION.md)).
- The built-in manual is native SwiftUI on the Foundation Markdown parser, adds no dependency, and reads
  `docs/anleitungen/` as its only source ([manual contract](docs/MANUAL.md)). It follows the global interface
  size only through `WupsyAppearanceScope`, with no scaling or setting of its own, and nothing is cut off or
  unreachable at 150 % ([binding requirement](docs/MANUAL.md#requirement-for-the-manual-window-h3-h4-h6)).
- Suitable JPEG images in the editor are stored natively after lossless metadata removal; everything else
  becomes PNG; masks stay PNG; WSS format version 1 is unchanged ([JPEG
  resources](docs/WSS-JPEG-RESOURCES.md)).

## Development rules

- Do not change accepted features without a concrete technical reason.
- Use `WSSInputDisclosureGroup` with `fullWidthHeader: true` for new inspector group headers.
  `WSSInspectorGroupHeaderTests` covers the interaction.
- While a rejected input draft exists, every further document change is locked, except for correcting the
  input, explicitly discarding changes and document-independent operation, see [numeric
  editing](docs/ARCHITECTURE.md#numeric-editing).
- Approved plans are implemented phase by phase, only after explicit approval of the project maintainer.
- Before a planned complete GitHub CI run, check compiler compatibility in the macOS 26 VM if Swift code
  changed since the last successful check, see [compatibility
  check](CONTRIBUTING.md#compiler-compatibility-check).
- Save the complete test log of every VM test run locally (for example with `tee` into an ignored folder), so
  skipped and failed tests can be identified by name afterwards; a filtered summary is not enough.

### Proportionality

Checks, backups and documentation must be in proportion to the actual risk and size of the task. This does not
waive binding checks or the safety rules for deletion.

- Do not repeat a completed check without a concrete reason, such as a relevant change, a doubtful result or a
  binding rule that requires a new run.
- Reuse suitable existing backups and evidence, also where a rule requires them, as long as they still match the
  state in question. Avoid unnecessary additional backups.

## User-facing text and localization

Fully localize all user-facing changes in German and English with identical meaning, even for single-language requests.

## Inspector units

Use scene-image pixels for distances and sizes, seconds for time, degrees for angles, pixels per second for
linear speed, and particles per second for emission rates. Use percentages for normalized intensity and
opacity where meaningful, and percentages or clearly labeled factors for scaling. Keep dimensionless factors,
seeds and mathematical parameters in units that describe their actual meaning. Local, scene and viewport
coordinates must be labeled according to the actual calculation. The [Inspector units
inventory](docs/INSPECTOR-UNITS.md) records where labels, display conversions or changes to the effect model
would be needed.

## Development builds and manual acceptance

A complete, directly launchable ARM64 Release app is sufficient for manual acceptance during development.
Report the full path to `Wupsy.app`, and build into the build folder of the section (`DIST_DIR`, see
[below](#build-folders-and-evidence)) so earlier builds stay. Create a DMG only for release preparation or on
explicit request. Ordinary development tasks omit DMG creation, layout verification and checksum
verification. Continue running the relevant local tests, build checks and app-bundle checks.

### Build folders and evidence

Binding for every new check section; existing folders and Sparkle labs stay where they are. Details, release
retention and backup: [development artifacts](docs/DEVELOPMENT-ARTIFACTS.md).

- Temporary work, including the source copy with its `.build`, goes into one new folder per section beside
  the project: `../Wupsy-Bau/WUPSY-BAU-<id>/`. Never link build folders symbolically.
- Evidence and everything else to keep goes into `dist/<id>/`, with a `BESTAND.md` that names status, source
  state and dependencies.
- A build folder is dispensable only after acceptance, when nothing depends on it, the evidence is secured and
  source changes to be kept, including new files, are proven to be restorable. Deletion needs explicit approval.
- Keeping complete development app bundles or build folders permanently needs a stated reason. Temporary test
  data, settings and caches do not stay after a completed check
  ([rules](CONTRIBUTING.md#personal-checks-identifiers-and-test-data)).

## Releases

### README requirements

Before every release, review README.md and README.de.md for accuracy, completeness and consistency with each
other. Update both to match the features shipping in that release. Keep general product descriptions
version-independent where possible and omit separate lists of unreleased features. Document unreleased work
in this guide or the relevant technical documentation.

### Website requirements

Every release must include an update to the official [WirdSchonSoftware
website](https://wirdschonsoftware.com/). Update the displayed Wupsy version in both German and English for
each published version. The site carries a general product description that holds across versions: adjust it
only where a release changes stated facts, such as the number of effects, and present new features only on
GitHub in the release notes. After the FTP upload, have the project maintainer verify the public site in both
languages before closing the release.

Follow the [distribution procedure](docs/releases/DISTRIBUTION.md#github-releases). Verify the original CI DMG in a
clean checkout of the exact candidate. Final [manual acceptance](docs/releases/DISTRIBUTION.md#manual-release-acceptance)
requires `verify-release-vm.sh --artifact` with `--abnahme <file>` bound to commit, version, build and DMG
checksum. Only exit 0 qualifies. Exit 3 leaves layout unverified and `--nur-technisch` exits 4 on technical
success. Full mode is for development. `--require-manual` checks only the built-in manual.

### Signed updates

Every release needs a signed `appcast.xml` made with `scripts/update-release.py`. Any deviation stops the
release ([process](docs/releases/DISTRIBUTION.md#signed-updates)). Sign only the accepted original CI DMG, never change it
afterwards, and never relax the update settings. Only the project maintainer creates, backs up and uses the
private key and publishes. Agents never see, request or use it and never confirm its keychain prompts. It never
enters GitHub, the repository, logs or chats. Every new Sparkle version needs the [recheck of the late
withdrawal](CONTRIBUTING.md#recheck-after-every-sparkle-update) with real update installations.

Close every release with the [build folder
check](docs/UPDATE-CHECKLISTE.md#nach-der-veröffentlichung-bauordner-prüfen).

## Testing and GitHub CI

- Run targeted local tests and checks after each implementation, not repeated full runs. Report skipped
  checks. See [contributing](CONTRIBUTING.md).
- Before every commit that changes Swift sources or tests, the format check (`scripts/format.sh --check`)
  must pass; fix errors first or report them as an unresolved finding, never leave them for the release
  preparation or CI. With a differing local `swift-format`, the check with the CI-compatible toolchain (VM)
  stays part of the release preparation ([rule](CONTRIBUTING.md#development-and-checks)).
- The CI test step uses the optimized debug build, never plain `-O`; local builds stay unoptimized. After a
  toolchain change repeat the guard tests and safety counter-checks
  ([rules](CONTRIBUTING.md#optimized-test-build)).
- The CI time limit is 120 minutes for each test job and 90 minutes for the package job; no
  further test speed-ups without a concrete reason.
- The CI has an independent package job and two independent test jobs, each with its own test build and
  resource log. The release gate checks job results, artifact origin and complete test inventory coverage.
- Every release requires a full unfiltered local regression on a physical Mac, including a recorded pass
  for each [separate desktop test](CONTRIBUTING.md#split-test-run-and-resource-log-in-ci).
- GitHub workflows stay manually triggered (`workflow_dispatch`); there are no automatic runs on push.
- Additional manual CI runs follow larger completed development phases and relevant technical changes. A
  complete run is mandatory before every release.
- Development agents never start, query, monitor or wait for GitHub CI runs on their own. The project
  maintainer triggers them.
- GitHub CI confirms no on-screen Metal presentation. Cover those checks with
  `WUPSY_REQUIRE_METAL_PRESENTATION=1` on a physical Mac
  ([rules](docs/METAL-PRESENTATION.md#tests-that-require-presentation)).
- For CI failures or macOS 26 compatibility problems, reproduce and verify in the internal [macOS 26 test
  VM](CONTRIBUTING.md#macos-26-test-vm) before another complete CI run. Only the project maintainer starts
  and shuts it down.

### Test conditions and artifacts

- Regular functional tests must work reliably under ordinary background load. Normal use of the Mac, such as
  Safari playing a video, should generally remain possible while they run.
- Never assume background load as the cause of a test failure without a traceable investigation.
- Investigate time-dependent and repeatedly unstable tests for their test conditions and synchronization
  mechanisms. Never raise waiting times across the board or weaken test conditions to hide failures.
- Comparative performance measurements and explicitly time-critical special checks may still require a
  controlled environment with as little load as possible.
- Justify and agree necessary restrictions on the maintainer's personal use of the Mac beforehand.
- Never overwrite existing check artifacts without asking. If a name is taken, use a new, clearly named
  subfolder.

## Performance measurement rules

- Prefer short, targeted measurements.
- Limit the duration before starting.
- Agree long measurements first: more than 30 minutes needs the project maintainer's explicit prior approval.
- Reuse the existing reference scenes and measurement scripts.
- Do not repeat extensive series in full after every small change.
- Measurement processes must not depend on an AI conversation staying active.
- Against idle sleep or screen lock in longer series, `caffeinate` may be used (for example `caffeinate -dis
  -t 7200`): only for the work order and time limited, end the own process reliably after completion or
  abort, never end other `caffeinate` processes, no permanent system setting changes, no simulated input, no
  changes to browser or audio playback.

## Current state

Released: [Wupsy 0.11.1 (Build 9)](https://github.com/Minischatten/Wupsy/releases/tag/v0.11.1), 2026-12-26, commit
`f30a46d6f65452e861d2a94e19003df8d57f25c8`.

Next: 0.12.0. All planned sections are accepted and pushed; the feature freeze applies since `a812c95` (2026-12-29).
Not yet released:

- [Links, navigation and keyboard operation of the manual](docs/MANUAL.md).
- Music Notes: [raised notes](docs/effects/MUSIC-NOTES.md#raised-notes) with surface patterns and custom pattern images,
  and [color gradients](docs/effects/MUSIC-NOTES.md#color-gradient).
- [Text layers](docs/effects/TEXT.md) with gradients and the path link.
- Editor: [keyboard navigation](docs/ARCHITECTURE.md#editor-keyboard-navigation), [number
  fields](docs/ARCHITECTURE.md#numeric-editing), [slider steps and spoken values](docs/ARCHITECTURE.md#editor-sliders).
- [Reset buttons and global resets](docs/effects/COMMON.md#reset-to-defaults) in all effect inspectors.
- Starfield and Milky Way as a [still picture](docs/effects/STARFIELD.md#still-picture-on-the-editing-canvas) on the
  large editing canvas.
- [Causes of a failed update check](docs/ARCHITECTURE.md#causes-of-a-failed-search).

The last complete host regression [passed](docs/releases/DISTRIBUTION.md#results-of-v8-so-far) on 2027-01-01 on `38c805e`:
3,812 tests, 3,781 passed, 31 approved skips, no failure. The complete CI runs on `4e91c4a` (four failures), `38c805e`
([three failures](docs/releases/DISTRIBUTION.md#second-ci-run)) and `6c50e72` ([three failures and the time
limit](docs/releases/DISTRIBUTION.md#third-ci-run)) failed. All are corrected. The [fourth](docs/releases/DISTRIBUTION.md#fourth-ci-run)
passed on `2a31cd4`: 3,837 tests, 3,779 passed, 58 approved skips. The complete regression on that commit failed with one
[test error](docs/releases/DISTRIBUTION.md#simulated-restart-in-a-test-a28), corrected since. A fifth CI run and a complete
regression on the new commit are outstanding. There are 3,840 tests.

Preserve the [backup compatibility rules](docs/formats/BACKUP-FORMAT.md) when changing storage. Wupsy 0.11.1 and earlier
reject scenes with [note gradients](docs/formats/WSS-SCENE-FORMAT.md#music-notes-gradient), [raised
notes](docs/formats/WSS-SCENE-FORMAT.md#music-notes-relief) or [text layers](docs/formats/WSS-SCENE-FORMAT.md#text).

Report coverage gaps. All checks on a physical Mac ran on one model (M4 Max, macOS 27); macOS 26 and 15 are virtual
machines or GitHub runners. macOS 14 has no practical verification. macOS 15 is covered by the [artifact
checks](CONTRIBUTING.md#macos-15-artifact-check) of 0.10.0 and 0.11.1 and by partial test runs of development builds.
Update installations with Sparkle 2.11.1 ran with Wupsy only on macOS 26; the macOS 15 ones used 2.11.0. With the
embedded 2.11.2 they ran on macOS 15, 26 and 27, all between isolated test builds. For the
update check messages, being offline was only simulated, and an automatic check with a real timeout was not run.
Older Swift builds are outside the [supported toolchain](CONTRIBUTING.md#development-and-checks).
See also [accepted compiler warnings](CONTRIBUTING.md#compiler-warnings).

## Open work

Each item requires a separate order and explicit maintainer approval.

### Before the release of 0.12.0

The accepted [release plan](docs/releases/DISTRIBUTION.md#release-plan-for-0120) holds all open checks and the steps V1 to
V11. Each step needs its own approval; V1 to V7 were done on `2d0eaab`: version 0.12.0 (Build 10), release information, guides, the
checks on [macOS 26 and 15](docs/releases/DISTRIBUTION.md#results-of-v5), the [personal
checks](docs/releases/DISTRIBUTION.md#results-of-v6) and the [complete
regression](docs/releases/DISTRIBUTION.md#third-run-of-v7), accepted on 2026-12-31. Three CI runs (V8) failed, the fourth
passed; the corrections up to V8y are accepted, those in the manual also in personal checks of the candidates. Next, in this order: a
complete CI run started by the project maintainer, the complete local regression on the same commit, and the artifact
checks on macOS 26 and 15.

Findings to clarify. Causes and effects on the app are unconfirmed unless stated; a later passing run alone does not
close them.

- Four tests failed on macOS 15, also with 0.11.1: test errors, apart from a missing chain symbol in the path source
  submenu ([details](docs/releases/DISTRIBUTION.md#macos-15-findings-a1-and-a2)). Corrected and accepted; passed on
  macOS 26, check in CI.
- On macOS 15 and 26 the layer list of the editor shifts with every added layer until it is scrolled once, also in the
  editor of 0.11.1. Cause proven in macOS; corrected for systems before macOS 27 and accepted; check in CI
  ([details](docs/releases/DISTRIBUTION.md#layer-list-a8)).
- Sparkle 2.11.1 has a published security flaw. The update to 2.11.2 with a small correction (V3e.2) and its
  checks with real updates (V3e.3) are done and accepted; the first public update from 0.11.1 stays to be checked
  ([details](docs/releases/DISTRIBUTION.md#sparkle-security-update-v3e)).
- Keyboard navigation in the editor on macOS 15 had two product errors: the inspector did not scroll to a checkbox or
  disclosure triangle reached by Tab, and after Space on one of them the next Tab could jump. Corrected before macOS 26
  only and accepted; check in CI ([details](docs/releases/DISTRIBUTION.md#macos-15-findings-a1-and-a2)).
- `testTooManyFieldsAreAllDrawnCoarserAndFitTheBudget` failed on virtual Macs. Test error: it expected two different
  memory values of Metal to be equal. The budget holds and all fields are drawn. Corrected and accepted; check in CI
  ([details](docs/releases/DISTRIBUTION.md#text-field-budget-a3)).
- `WSSPlainNumberFieldTests` failed under heavy load on macOS 15. Test error: it read the hint of an invalid entry after
  a fixed wait. Corrected; check in CI ([details](docs/releases/DISTRIBUTION.md#number-field-hint-a9)).
- Three tests of `WSSPreviewFrameStepTests` failed once on the development Mac during M7, with one drawn frame too many:
  `testRotatingImageStepsInBothWindowsAndResumesAtSelectedTime`, `testSeveralFlowSegmentsStepPresentInBothWindowsAndResume`
  and `testSpawnRegionStepsPresentInBothWindowsAndResumeAtSelectedTime`. Test error: windows of other
  test processes cover the preview, and its reveal rightly adds draws ([rule](docs/METAL-PRESENTATION.md#paused-editor-frame-and-visibility)).
  Corrected and accepted; passed on macOS 26 and 15, check in CI.
- `testArrowKeysMoveOneStep` (`WSSFineSliderTests`) was skipped in every kept log. Test error; the arrow keys themselves
  work. Corrected and accepted, passed on macOS 15 and 26; check in CI
  ([history and points](docs/releases/DISTRIBUTION.md#keyboard-test-a5)).
- `WSSPreviewTransferTests` fail when windows of other test processes cover the preview: it then rightly keeps its old
  view until it is visible. Test error, corrected and accepted; passed on macOS 26 and 15, check in CI.
- `WidgetSliderValueTests.testMouse` failed in the virtual machines with macOS 15 and 26, because SwiftUI sliders ignore
  synthetic dragging there. Accepted as a limit of the VM; the slider works with a real mouse on both. An approved skip
  condition for this one test checks an ordinary slider first (V5.1, accepted); check in CI
  ([details](docs/releases/DISTRIBUTION.md#widget-slider-and-synthetic-mouse-a7)).
- Sliders in the editor lost steps when arrow keys came quickly or were held. Product error since 0.9.1, corrected and
  accepted (V7.2), checked with synthetic keys on macOS 27, 26 and 15. A physical keyboard check passed
  ([details](docs/releases/DISTRIBUTION.md#results-of-v7)).
- One Cmd+Z took back all arrow key and VoiceOver steps of a Bubbles slider at once. Product error, corrected and
  accepted (V7.5), found with a physical keyboard, whose repetition passed
  ([details](docs/releases/DISTRIBUTION.md#undo-of-bubbles-sliders-a13)).
- A closed editor kept its document in memory if its inspector had shown the shared slider. Product error since V7.2,
  never released, corrected and accepted with two test corrections (V7.9, V7.10)
  ([details](docs/releases/DISTRIBUTION.md#documents-of-closed-editors-a14)).
- Three tests for Undo steps of sliders failed in the second V7 run, because their steps came faster than the window
  draws. They now wait for the next frame (V7.9, V7.11), accepted. The cause of sporadic messages during the drag is
  not finally proven. The skipped observer calls are
  [deferred](docs/FUTURE-IDEAS.md#observer-calls-skipped-by-fast-undo)
  ([details](docs/releases/DISTRIBUTION.md#skipped-observer-calls-a15)).
- The light of raised notes and text used undefined values at edges and could differ between graphics chips and draws.
  Product error, never released, found by two tests in CI; corrected and accepted (V8f), passed in the second CI run
  ([details](docs/releases/DISTRIBUTION.md#undefined-light-at-edges-a17)).
- Three test errors from or after the CI run: the arrow keys of the layer list (A16), closed test windows that AppKit
  keeps alive on macOS 26 under load (A18), and the count of messages when a text field is removed (A19). Corrected and
  accepted ([details](docs/releases/DISTRIBUTION.md#results-of-v8-so-far)).
- After a jump in the manual the outline could briefly mark a wrong section on a busy Mac (A20). Minor product error, also
  in 0.11.1. Two further test errors: an image result before the cancellation (A21) and pattern popovers that tests closed
  the wrong way (A22). Corrected and accepted (V8q); check in CI ([details](docs/releases/DISTRIBUTION.md#second-ci-run)).
- In the manual, the shortcuts for Back and Forward did not react to real keys (A23), the search field did not give up the
  keyboard (A24), and its keys changed the search during a view update of SwiftUI (A25). Product errors, also in 0.11.1,
  found in the personal check of V8r. Corrected and accepted (V8s to V8s.2); check in CI
  ([details](docs/releases/DISTRIBUTION.md#manual-shortcuts-and-search-field-a23-to-a25)). Three small findings are
  [deferred](docs/releases/DISTRIBUTION.md#deferred-findings-of-v8).
- Two small product errors found by the third CI run, also in 0.11.1: the first backup of an edit could fail while another
  Wupsy process cleaned up ([A26](docs/releases/DISTRIBUTION.md#creation-of-an-editor-draft-a26)), and a newly opened manual
  could start in the search field ([A27](docs/releases/DISTRIBUTION.md#initial-focus-of-the-manual-a27)). Corrected and
  accepted (V8v), passed in the fourth CI run.
- One test of old imports failed in regressions longer than an hour. Test error, corrected and accepted (V8y); check in CI
  ([A28](docs/releases/DISTRIBUTION.md#simulated-restart-in-a-test-a28)).
- `AttributeGraph: cycle detected` appears in the virtual machines in three passing keyboard tests, also without that
  correction. Known and unexplained; its effect is not assessed and it is not examined for this release.
- On macOS 15, passing tests of keyboard navigation also log `Publishing changes from within view updates`. Cause and
  effect are unknown. These and further unexplained messages of V7 are
  [deferred](docs/releases/DISTRIBUTION.md#deferred-findings-of-v7).

Checks: a new CI run (V8), then the complete regression on the same commit, and the acceptance of the artifact (V9).

Release work, besides the standing [release rules](#releases):

- Compare the statements about completed checks with the results of V7 to V9 in the release information and both READMEs
  before signing. The guides, READMEs and release information match V5 and V6 (2026-12-30). After the first public
  update, also the sentence that updates were tested only between development builds.
- **Mandatory for this release:** the first automatic update installation between two published versions, from an
  installed 0.11.1. It was not possible for 0.11.1, because 0.11.0 has no Sparkle (accepted exception).
- With that update, view the release notes in the update window in German and English, also carried over from 0.11.1.

### After 0.12.0

Two separate technical projects come before the next larger feature extension. Both are only recorded, not started:

- an [independent release path for security updates](docs/FUTURE-IDEAS.md#independent-release-path-for-security-updates)
- a [systematic quality review of the automated tests](docs/FUTURE-IDEAS.md#systematic-quality-review-of-the-automated-tests)

### Later

- [Parametric spirals](docs/FUTURE-IDEAS.md#easier-bézier-path-editing), further path tools and
  [context help](docs/FUTURE-IDEAS.md#context-help-from-the-editor) await a decision.
- Depth changes for [text layers](docs/effects/TEXT.md) are [deferred](docs/FUTURE-IDEAS.md#text-and-letter-layers).
- Consider a specific restore message when the failure cause is certain. Keep the general fallback
  for ambiguous failures.
- Defer general memory work, further Slime measurements, [editor temporary file hardening](docs/EDITOR-TEMPORARY-FILES.md#deferred-hardening-options),
  widget timer and window observer frequency, automatic fullscreen pause and GIF decoding stage 2.
- GIF asynchronous apply validation and source reuse remain deferred ([limits](docs/GIF-PLAYBACK.md#verbleibende-einschränkungen)).
- See [future ideas](docs/FUTURE-IDEAS.md). Developer ID and notarization require a business decision.

### Open observations

Investigate only on recurrence or explicit request. Causes remain unconfirmed.

- Video preparation delays, temporary export `EPERM` and isolated Metal presentation failure,
  not shown to share the cause corrected in the desktop cover test
  ([look-ahead](docs/ARCHITECTURE.md#playlist-video-look-ahead), [cache](docs/ARCHITECTURE.md#video-cache-exports)).
- Canvas move mode getting stuck, invalid SwiftUI view geometry and a disappearing web cache file on removal.
- Isolated Starfield authoring failure and window minimization timeouts in large test runs.
- `testBubbleGroupsToggleOverTheirWholeRow` and `testMusicNotesTransferKeepsPlayer` failed once during M5 and passed later.
  Both passed in all three V7 runs. The second one is explained by covered windows (see
  `WSSPreviewTransferTests` above), although the M5 run itself cannot be proven.
- Library window missing after wake or a return to the previous Space after **Open Editors**
  ([windows](docs/ARCHITECTURE.md#windows-and-activation)).

## Known limitations

- The three [separate desktop tests](CONTRIBUTING.md#split-test-run-and-resource-log-in-ci) of
  `WSSInspectorNoticeSliderTests` fail in the VMs and pass on a physical Mac, known since 0.11.0.
- Respect [particle budgets](docs/effects/PARTICLES.md#limits-and-preparation) and known
  rendering limits at tight turns, retraces and depth changes.
- Wired setups with several physical displays beyond the tested HDMI setup are only simulated in tests
  ([displays](docs/ARCHITECTURE.md#display-changes-and-display-loss)).
- Editing of playlists involved in a pending activation stays locked until it completes or is cancelled
  ([playlists](docs/ARCHITECTURE.md#cancelling-a-pending-activation)).
- Media transitions: readiness is no confirmed picture on glass, especially for web pages; delays depend on
  the case ([delays](docs/ARCHITECTURE.md#delays-when-changing-media)).
- Custom widget transparency relies on a private WebView key ([widgets](docs/formats/WIDGETS.md)). Web wallpaper scripts
  may access the network ([security](SECURITY.md)); HTML web wallpapers unload during pause and reload on
  resume (intended).
- Editor sessions or drafts kept open for days can lose temporary files; unsaved work can become unsaveable
  ([risk](docs/EDITOR-TEMPORARY-FILES.md#remaining-risk)).
- Applying very large GIFs can briefly block the main thread. They can also use substantial memory
  in the Original profile ([GIF playback limits](docs/GIF-PLAYBACK.md#verbleibende-einschränkungen)).
- The macOS color panel can intermittently fail to deliver a new [Starfield
  color](docs/effects/STARFIELD.md#known-limitation-color-picker-delivery).
- Single frames at scene time zero can show nothing for a Slime spawn rectangle
  ([Slime](docs/effects/SLIME.md)).
- Editor: Cmd+D alert in text fields, no text undo in numeric fields, no Revert or Save As for never saved
  wallpapers, and unconfirmed Starfield/Storm names are not applied by mouse delete or duplicate ([rejected
  input](docs/anleitungen/EDITOR.md#rejected-input)).
- macOS 27: after Undo or Redo with the keyboard focus on a slider, the focus ring can stay at the old position until the
  next key. Value, number field and slider are correct. An ordinary SwiftUI slider does the same, so there is no correction
  in Wupsy; macOS 26 and 15 are not examined ([details](docs/releases/DISTRIBUTION.md#undo-of-bubbles-sliders-a13)).
- Undo steps faster than the window draws can make SwiftUI skip calls of an observer in the editor. The message of a
  refused layer could then stay until the next change; not observed, and unproven for normal use
  ([details](docs/releases/DISTRIBUTION.md#skipped-observer-calls-a15)).
- Manual: search field placeholder clipped at 150 % in a very narrow window (accepted).
