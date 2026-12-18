# Wupsy project guide

Wupsy is a native wallpaper and desktop-widget app for macOS 14+ on Apple silicon. It uses SwiftUI/AppKit,
Metal and macOS system frameworks. The package uses Swift 5 language mode with a Swift 6 toolchain. Supported
content includes media, local web content and editable native WSS scenes. External Wallpaper Engine projects,
containers and arbitrary shaders are unsupported. Effect contracts describe the current native
implementation, without import profiles or emulation of an external wallpaper runtime.

## Documentation rule

Binding for all contributors and agents:

- PROJECT.md is only the compact entry point: an overview of binding rules, the current project state and
  open work.
- Technical details are maintained only in the owning document.
- User guides, technical contracts and historical records stay separate, in all documents. User guides
  contain no historical test statistics.
- Completed work is not appended here as a development history.
- Keep internal analyses, progress and acceptance records, temporary guides and measurement
  data in the ignored local directories `docs/analysis/`, `docs/history/` or `dist/`.
  Share them for review when needed. Track lasting technical documentation, required
  resources and reusable development and test tools.
- Update or replace existing status information instead of adding historical paragraphs.
- Remove completed tasks from the open work.
- No redundant technical descriptions in several places.
- At the end of every development task, check the documentation for currency and unnecessary growth.
- A request to update PROJECT.md does not mean inserting the final report here.
- Public repository documentation contains no absolute, machine- or user-specific paths to private working
  files, measurement data, builds or external archives. Such paths may appear in local work and completion
  reports, not in published project documentation.

Orientation for size: about 150 to 250 lines. Completeness of binding rules comes first.

## Read only what the task needs

Nur die für den aktuellen Auftrag erforderlichen Dokumente lesen. Zusätzliche Dokumentation ausschließlich
bei konkretem Bedarf. Nicht vorsorglich alle Effektverträge laden. For an effect task, use the index, then
open only the relevant effect contract and, if needed, its shared or specialist links. Codex does not load
this guide automatically. The repository map is in
[contributing](CONTRIBUTING.md#code-and-documentation-map).

## User files, resources and safety

- Import copies content into the managed library; external originals stay unchanged.
- Editing uses independent immutable asset generations; do not overwrite originals.
- Never use productive user libraries, preferences or personal wallpapers for checks. Use injected
  roots/preferences and synthetic fixtures; preserve Undo-owned assets.
- Invalid or unsupported projects fail explicitly rather than being regenerated or converted.
- Do not infer cleanup ownership from plausible names or paths.

## Git

- **All Git commit messages must be written in English.**
- Commit and push only after explicit approval.
- Manual product acceptance comes first where the change requires it. For pure test or documentation changes,
  explicit acceptance can be based on the final report.

## Documentation routes

- Product and content: [README](README.md), [scene support](SCENE-SUPPORT.md), [widgets](WIDGETS.md).
- WSS: [effects index](WSS-EFFECTS.md), [shared contracts](docs/effects/COMMON.md), [scene
  format](WSS-SCENE-FORMAT.md), [JPEG resources](docs/WSS-JPEG-RESOURCES.md), [path
  clipboard](docs/formats/WSS-PATH-CLIPBOARD.md), [inspector units](docs/INSPECTOR-UNITS.md).
- All bilingual user guides live in `docs/anleitungen/` and are indexed by the general guide
  ([English](docs/anleitungen/GUIDE.md#guides-for-every-topic),
  [Deutsch](docs/anleitungen/ANLEITUNG.md#anleitungen-zu-jedem-thema)). The [built-in manual](docs/MANUAL.md)
  reads these guides as its sole source. `docs/EDITOR.md` and `docs/EDITOR.de.md` point to the editor guides.
  Effect contracts live in `docs/effects/`.
- [Architecture](docs/ARCHITECTURE.md), [editor temporary files](docs/EDITOR-TEMPORARY-FILES.md), [backup
  format](BACKUP-FORMAT.md), [restore transaction](RESTORE-TRANSACTION.md), [security](SECURITY.md).
- [Development, tests and VM](CONTRIBUTING.md), [reorder QA](docs/LIBRARY-REORDER-QA.md),
  [benchmarks](docs/BENCHMARKS.md), [GIF playback](docs/GIF-PLAYBACK.md) and
  [Metal presentation](docs/METAL-PRESENTATION.md).
- [Distribution](DISTRIBUTION.md), [third-party notices](THIRD-PARTY-NOTICES.md), branding
  ([Deutsch](BRANDING.md), [English](BRANDING.en.md)) and [future ideas](docs/FUTURE-IDEAS.md).

## Key architecture decisions

Contracts and reasons are in [architecture](docs/ARCHITECTURE.md) and the [scene
format](WSS-SCENE-FORMAT.md).

- Native WSS scenes only: typed, strictly validated documents; no conversion or fallback for unsupported
  data.
- Imports are copied into the managed library; editor assets are immutable generations, and save, apply and
  restore have separate commit points.
- Effects are native Metal renderers driven by the scene clock; per-event attributes are deterministic
  functions of persisted seeds.
- Wupsy runs as an accessory app for its whole run, without a Dock icon ([windows and
  activation](docs/ARCHITECTURE.md#windows-and-activation)).
- Web wallpapers are trusted content with unrestricted network access; custom widgets run offline without
  scripts ([security](SECURITY.md)).
- Releases are ad-hoc signed, without Developer ID or notarization ([distribution](DISTRIBUTION.md)).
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

## User-facing text and localization

Binding development rule. Every new or changed user-facing text must be localized completely, with the same
meaning, in both supported languages, German and English. This also applies when a task suggests the wording
in only one of the two.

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
Report the full path to `Wupsy.app`, and build into a separate folder (`DIST_DIR=$PWD/dist/<task>`) so
earlier builds stay. Create a DMG only for release preparation or on explicit request. Ordinary development
tasks omit DMG creation, layout verification and checksum verification. Continue running the relevant local
tests, build checks and app-bundle checks.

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

A complete GitHub CI run is mandatory before every release. See the [distribution procedure](DISTRIBUTION.md#github-releases).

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
- The CI time limit stays 90 minutes; no further test speed-ups without a concrete reason.
- The CI has an independent package job and two independent test jobs, each with its own test build and
  resource log; a release gate checks the job results, the artifact's origin and complete test coverage
  ([details](CONTRIBUTING.md#split-test-run-and-resource-log-in-ci)).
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

## Performance measurement rules

Binding for all agents and contributors:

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

Latest release: [Wupsy 0.10.0 (Build 7)](https://github.com/Minischatten/Wupsy/releases/tag/v0.10.0),
published 2026-12-15. The tag `v0.10.0` points to `4a3dd8c`, the commit built by the successful CI run
49639623240; later commits change only documentation. The original CI artifact passed the artifact
checks on a physical Mac and in the macOS 26 VM, and the update from 0.9.1 kept library, playlists and
settings. Accepted limitations: macOS 14 is not practically verified (macOS 15 was, see the release plan), the VM and CI cannot
confirm on-screen Metal presentation, and wired multi-display setups are tested only as listed under
known limitations. Releases stay ad-hoc signed without notarization.
The [built-in manual](docs/MANUAL.md) is complete for 0.10.0. Its 15 chapters
span 30 German and English files, including a dedicated Particles chapter in both languages and updated
effect and editor guides covering image rotation. Targeted manual tests and user acceptance passed.

Other accepted work includes [historical library
folders](BACKUP-FORMAT.md#historical-library-folders), [native JPEG](docs/WSS-JPEG-RESOURCES.md), [Slime
drains and target drops](docs/effects/SLIME.md), [bubbles](docs/effects/BUBBLES.md), [editor
seeds](docs/effects/COMMON.md#seeds-in-the-editor), and [Music Notes and path
tools](docs/effects/MUSIC-NOTES.md). [Editor image paste](docs/ARCHITECTURE.md#editor-image-clipboard) is manually accepted.
K9 editor preview transfers are manually accepted, including after screen lock and unlock. See the
[transfer contract](docs/ARCHITECTURE.md#workspace-gestures-and-close). This includes static scenes in playback:
they reuse the existing retry, stay on demand and add no persistent render resources or background
mechanisms. The unchanged strict test confirms a positive presentation time on a physical Mac, and
manual testing passed.
Image-layer rotation is accepted for playback, editing and storage. See the [WSS format](WSS-SCENE-FORMAT.md#image-rotation).

[Particles](docs/effects/PARTICLES.md) is accepted, including save, backup, restore and performance
checks on physical Apple silicon. The [resource limits](docs/effects/PARTICLES.md#limits-and-preparation)
remain in effect. Accepted rendering limits include [local band correction at tight turns and
retraces](docs/effects/PARTICLES.md#light-band) and minor pixel differences with perspective and
[depth compositing](docs/effects/PARTICLES.md#depth-changes).

[Path transfer](docs/formats/WSS-PATH-CLIPBOARD.md) passed manual testing on a real wallpaper.
Proportional fitting remains available. Exact placement copies the full geometry, including frame
origin and size. Perspective and depth changes transfer independently, with verified image identity
or explicit target selection. Effects stay independent. WSS and backup formats, rendering and
cache architecture are unchanged. Path transfer adds no persistent render resources or background tasks.

[Linked paths](WSS-SCENE-FORMAT.md#path-groups): Music Notes, Slime and Bézier Particles layers form a
group through a scene-local `pathLink`.
Every member stores its complete path, and geometric group changes are atomic. Effect settings stay
per member, playback synchronizes nothing, and only the existing effect budgets limit a group. Links are
managed only from the layer list context menu ([contract](docs/effects/MUSIC-NOTES.md)). Group numbers and
colors are presentation only. Accepted limitation: the native source submenu shows no chain symbols.

The investigated SwiftUI publishing causes are fixed. Targeted checks and manual Release tests passed.
The original window state behind four warnings could not be reproduced exactly. A controlled test
confirmed the fix in the command observer. The separate invalid view geometry message remains a
SwiftUI framework observation with no demonstrated product defect.

Choosing Settings from the menu bar icon now brings the window to the front and gives it focus.
Automatic wallpaper playback continues without taking focus.

Seven of nine known test compiler warnings and the K3 product warnings are fixed. The builds in the
release validation show only the two [accepted accessibility warnings](CONTRIBUTING.md#compiler-warnings).

The last complete CI run covered 0.10.0. The [compatibility check](CONTRIBUTING.md#compiler-compatibility-check)
has passed; later Swift changes require it again. Report coverage gaps, including the absence of
practical verification on macOS 14.

## Release plan

Open and planned work needs a separate work order and explicit approval of the project maintainer.

- A [parametric spiral generator](docs/FUTURE-IDEAS.md#easier-bézier-path-editing) remains a maintainer
  decision. [Context help](docs/FUTURE-IDEAS.md#context-help-from-the-editor) is unordered. Further path
  tools need their own order.
- macOS 15 check completed (accepted): no incompatibility found. The [artifact check](CONTRIBUTING.md#macos-15-artifact-check) of the
  released 0.10.0 DMG (build 7, SDK 26.5, minos 14.0) passed on macOS 15.8.3 (no compile, no XCTest). A
  practical check in the macOS 15.8.4 VM with a development build including the T1 fix (wallpaper types,
  playback, playlists, widgets, editor, backup/restore, preview teardown, quit and restart) found no macOS 15
  defect and no crash; the T1 message did not appear (no comparison with the uncorrected build). It was a
  manual representative check on a virtual GPU, not a full release acceptance. Building with older Swift is not a requirement (Swift
  6.2.4 fails to type-check six expressions; not fixed by decision, see
  [toolchain](CONTRIBUTING.md#development-and-checks)). Not covered: macOS 14, on-screen Metal, real
  displays, performance. GitHub has no macOS 14 runner since 2026-11-02.

- T5 (repeated `preview.jpg` console messages for web wallpapers without their own picture, T2c O1) is
  complete and manually accepted, no CI: `ImageLoader.thumbnail` returns `nil` without a decode attempt for a
  web page (no GIF) without `preview.jpg`; generation is unchanged. Tests: `WebPreviewDecodeTests`.

- T3 (backup of file names with decomposable characters) is complete and manually accepted, no CI: the read
  path normalizes names to NFC ([format](BACKUP-FORMAT.md#limits-and-security)). For the release notes of the
  next release: new backups with such names cannot be restored by older Wupsy versions.

- T6 (binding manual release acceptance) is complete and accepted: the final check
  `verify-release-vm.sh --artifact` needs `--abnahme <file>` with a confirmed JSON acceptance bound to
  commit, version, build and DMG checksum; `--nur-technisch` ends with exit 4 and is no release approval;
  exit 3 (unverified layout) is none either; the full mode is a development check
  ([acceptance](DISTRIBUTION.md#manual-release-acceptance)). `--require-manual` concerns only the built-in
  manual. Tests: `scripts/test-release-acceptance.py` (39, synthetic, with substitute tools). Still open: the
  first full use with a real release DMG must be checked at the next release.

- T10, editor responsiveness, is planned. Its first step is a reproducible cause analysis of the
  main-thread load during geometric editing in large scenes, which also occurs without links. No
  optimization is decided yet.

### Open observations and deferred work

Open observations are not defects with a proven cause. Only recurrence, or an order above, opens an
investigation; none is marked as fixed.

- Video preparation: one first preparation without a result for more than 90 s (25f, 25g), only simulated
  since; unexplained `EPERM` errors around temporary exports (23); one earlier failed Metal presentation test
  (25f). Details: [look-ahead](docs/ARCHITECTURE.md#playlist-video-look-ahead), [video
  cache](docs/ARCHITECTURE.md#video-cache-exports).
- SwiftUI: one "Publishing changes from within view updates" message in 0.10.0 (macOS 26 VM, R7), cosmetic.
  T1a/T1a.2 traced it to the teardown of the last scene hero host (`dismantleNSView` -> `select(nil)` ->
  `request(offset:)` published `state = .loading`); reproduced in the VM only. T1b: `request` publishes
  `.loading` only while a wallpaper is selected; `state` is meaningful only with `wallpaperID`. Regression
  tests in `WSSLibraryLivePreviewTests`. Done, manually accepted, no CI.
- Path sampling and gesture feedback (T4, B1) done, manually accepted (Mac, macOS 15 VM), no CI: open paths try
  1025/2049/4097 table entries after 513 (limits and 2 px cap unchanged, closed paths untouched, no 4097 for
  them); refused path edits show path-specific de/en texts, refused anchor/grip releases a non-modal reason line.
  Stage costs were measured only with another Wupsy running and 2560 px drawables: valid for comparison only.
  Open observation: a canvas move mode that once hung is not reliably reproduced; investigate only with new
  concrete evidence (Space/focus handling untouched).
- A single message when a web wallpaper is removed (cache file vanishes under the view) was seen once in a
  VM log and is not reproduced; investigate only on recurrence.
- Test incidents never investigated: one Starfield authoring failure and two window miniaturize timeouts in
  large runs.
- A library window once not visible after wake; a one-time return to the previous Space after **Open
  Editors** ([windows](docs/ARCHITECTURE.md#windows-and-activation)).
- GIF: asynchronous apply validation and source reuse are deferred. See
  [GIF playback limits](docs/GIF-PLAYBACK.md#verbleibende-einschränkungen).

Deferred means neither fixed, discarded nor forgotten, and implies no promise for any version. Any inclusion
needs new approval.

- General memory work, further Slime measurements and hardening of temporary editor files
  ([options](docs/EDITOR-TEMPORARY-FILES.md#deferred-hardening-options)).
- Widget timer rate and frequent window observers, automatic
  fullscreen pause, GIF decoding stage 2.
- Other ideas are in [future ideas](docs/FUTURE-IDEAS.md). Developer ID and notarization are a separate
  business decision.

## Known limitations

- Wired setups with several physical displays beyond the tested HDMI setup are only simulated in tests
  ([displays](docs/ARCHITECTURE.md#display-changes-and-display-loss)).
- Editing of playlists involved in a pending activation stays locked until it completes or is cancelled
  ([playlists](docs/ARCHITECTURE.md#cancelling-a-pending-activation)).
- Media transitions: readiness is no confirmed picture on glass, especially for web pages; delays depend on
  the case ([delays](docs/ARCHITECTURE.md#delays-when-changing-media)).
- Custom widget transparency relies on a private WebView key ([widgets](WIDGETS.md)). Web wallpaper scripts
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
- Manual: search field placeholder clipped at 150 % in a very narrow window (accepted).
