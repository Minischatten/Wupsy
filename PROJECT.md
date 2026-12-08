# Wupsy project guide

Wupsy is a native wallpaper and desktop-widget app for macOS 14+ on Apple silicon.
It uses SwiftUI/AppKit, Metal and macOS system frameworks.
The package uses Swift 5 language mode with a Swift 6 toolchain.
Supported content includes media, local web content and editable native WSS scenes.
External Wallpaper Engine projects, containers and arbitrary shaders are unsupported.
Effect contracts describe the current native implementation, without import profiles
or emulation of an external wallpaper runtime.

## Documentation rule

Binding for both software departments and all agents:

- PROJECT.md is only the compact entry point: an overview of binding rules, the
  current project state and open work.
- Technical details are maintained only in the owning document.
- User guides, technical contracts and historical records stay separate, in all
  documents. User guides contain no historical test statistics.
- Completed work is not appended here as a development history.
- Historical test results, build paths, checksums, diagnosis traces and interim
  reports do not belong here.
- Update or replace existing status information instead of adding historical
  paragraphs.
- Remove completed tasks from the open work.
- No redundant technical descriptions in several places.
- At the end of every development task, check the documentation for currency and
  unnecessary growth.
- A request to update PROJECT.md does not mean inserting the final report here.
- Public repository documentation contains no absolute, machine- or
  user-specific paths to private working files, measurement data, builds or
  external archives. Such paths may appear in local work and completion reports,
  not in published project documentation.

Orientation for size: about 150 to 250 lines. Completeness of binding rules
comes first.

## Read only what the task needs

Nur die für den aktuellen Auftrag erforderlichen Dokumente lesen. Zusätzliche
Dokumentation ausschließlich bei konkretem Bedarf. Nicht vorsorglich alle
Effektverträge laden. For an effect task, use the index, then open only the
relevant effect contract and, if needed, its shared or specialist links. Codex
does not load this guide automatically. Documents under `docs/history/`,
`docs/analysis/` and release records are historical, not current technical rules.
The repository map is in [contributing](CONTRIBUTING.md#code-and-documentation-map).

## User files, resources and safety

- Import copies content into the managed library; external originals stay unchanged.
- Editing uses independent immutable asset generations; do not overwrite originals.
- Never use productive user libraries, preferences or personal wallpapers for
  checks. Use injected roots/preferences and synthetic fixtures; preserve
  Undo-owned assets.
- Invalid or unsupported projects fail explicitly rather than being regenerated
  or converted.
- Do not infer cleanup ownership from plausible names or paths.

## Git

- **All Git commit messages must be written in English.**
- Commit and push only after explicit approval.
- Manual product acceptance comes first where the change requires it. For pure
  test or documentation changes, explicit acceptance can be based on the final
  report.

## Documentation routes

- Product and content: [README](README.md), [scene support](SCENE-SUPPORT.md),
  [widgets](WIDGETS.md).
- Effects: [index](WSS-EFFECTS.md), [shared contracts](docs/effects/COMMON.md),
  [scene format](WSS-SCENE-FORMAT.md).
- User guides, English and German, all in `docs/anleitungen/`: the overview of every
  guide is in the general guide ([English](docs/anleitungen/GUIDE.md#guides-for-every-topic),
  [Deutsch](docs/anleitungen/ANLEITUNG.md#anleitungen-zu-jedem-thema)); it covers the
  editor and one guide for each of the eleven effects. `docs/EDITOR.md` and
  `docs/EDITOR.de.md` only forward to the moved editor guides. Technical effect
  contracts stay in `docs/effects/`. One source per guide: the built-in manual reads these
  files ([manual data layer](docs/MANUAL.md)).
- Editor details: [inspector units](docs/INSPECTOR-UNITS.md).
- Ownership, lifecycle, pause, import and diagnostics:
  [architecture](docs/ARCHITECTURE.md),
  [temporary editor files](docs/EDITOR-TEMPORARY-FILES.md).
- Backup: [format](BACKUP-FORMAT.md),
  [restore transaction](RESTORE-TRANSACTION.md).
- Development, tests and macOS 26 VM: [contributing](CONTRIBUTING.md),
  [reorder QA](docs/LIBRARY-REORDER-QA.md).
- Performance: [benchmarks](docs/BENCHMARKS.md),
  [Slime](docs/SLIME-PERFORMANCE.md),
  [static wallpaper memory](docs/STATIC-WALLPAPER-MEMORY.md),
  [diagnostics overhead](docs/DIAGNOSTICS-PERFORMANCE.md),
  [GIF playback](docs/GIF-PLAYBACK.md),
  [Metal presentation](docs/METAL-PRESENTATION.md).
- Packaging and releases: [distribution](DISTRIBUTION.md),
  [release texts and records](docs/releases).
- Legal and security: [security](SECURITY.md),
  [third-party notices](THIRD-PARTY-NOTICES.md), branding
  ([Deutsch](BRANDING.md), [English](BRANDING.en.md)).
- Feature ideas: [future ideas](docs/FUTURE-IDEAS.md), including a possible built-in user manual ([note](docs/FUTURE-IDEAS.md#built-in-user-manual)).
- Historical records: [analyses](docs/analysis) (CI, pause, presentation and the
  [independent analysis of `7943738`](docs/analysis/Wupsy-Analysebericht-0.8.0.md)
  with [follow-up](docs/analysis/Wupsy-Analysebericht-0.8.0-Nachtrag.md)) and
  [development history](docs/history), including
  [acceptances after 0.8.0](docs/history/UNRELEASED-ACCEPTANCE.md).

## Key architecture decisions

Contracts and reasons are in [architecture](docs/ARCHITECTURE.md) and the
[scene format](WSS-SCENE-FORMAT.md).

- Native WSS scenes only: typed, strictly validated documents; no conversion or
  fallback for unsupported data.
- Imports are copied into the managed library; editor assets are immutable
  generations, and save, apply and restore have separate commit points.
- Effects are native Metal renderers driven by the scene clock; per-event
  attributes are deterministic functions of persisted seeds.
- Wupsy runs as an accessory app for its whole run, without a Dock icon
  ([windows and activation](docs/ARCHITECTURE.md#windows-and-activation)).
- Web wallpapers are trusted content with unrestricted network access; custom
  widgets run offline without scripts ([security](SECURITY.md)).
- Releases are ad-hoc signed, without Developer ID or notarization
  ([distribution](DISTRIBUTION.md)).

## Development rules

- Do not change accepted features without a concrete technical reason.
- While a rejected input draft exists, every further document change is locked,
  except for correcting the input, explicitly discarding changes and
  document-independent operation, see
  [numeric editing](docs/ARCHITECTURE.md#numeric-editing).
- Approved plans are implemented phase by phase, only after explicit approval of
  the project lead.
- Before a planned complete GitHub CI run, check compiler compatibility in the
  macOS 26 VM if Swift code changed since the last successful check, see
  [compatibility check](CONTRIBUTING.md#compiler-compatibility-check).

## User-facing text and localization

Binding development rule. Every new or changed user-facing text must be
localized completely, with the same meaning, in both supported languages,
German and English. This also applies when a task suggests the wording in only
one of the two.

## Inspector units

Use scene-image pixels for distances and sizes, seconds for time, degrees for
angles, pixels per second for linear speed, and particles per second for
emission rates. Use percentages for normalized intensity and opacity where
meaningful, and percentages or clearly labeled factors for scaling. Keep
dimensionless factors, seeds and mathematical parameters in units that
describe their actual meaning. Local, scene and viewport coordinates must be
labeled according to the actual calculation. The
[Inspector units inventory](docs/INSPECTOR-UNITS.md) records where labels,
display conversions or changes to the effect model would be needed.

## Development builds and manual acceptance

A complete, directly launchable ARM64 Release app is sufficient for manual
acceptance during development. Report the full path to `Wupsy.app`, and build
into a separate folder (`DIST_DIR=$PWD/dist/<task>`) so earlier builds stay.
Create a DMG only for release preparation or on explicit request. Ordinary
development tasks omit DMG creation, layout verification and checksum
verification. Continue running the relevant local tests, build checks and
app-bundle checks.

## Releases

### README requirements

Before every release, review README.md and README.de.md for accuracy,
completeness and consistency with each other. Update both to match the
features shipping in that release. Keep general product descriptions
version-independent where possible and omit separate lists of unreleased
features. Document unreleased work in this guide or the relevant technical
documentation.

### Website requirements

Every release must include an update to the official
[WirdSchonSoftware website](https://wirdschonsoftware.com/). Update the
displayed Wupsy version in both German and English for each published
version. The site carries a general product description that holds across
versions: adjust it only where a release changes stated facts, such as the number
of effects, and present new features only on GitHub in the release notes. After
the FTP upload, have quality control verify the public site in both languages
before closing the release.

A complete GitHub CI run is mandatory before every release. The release
procedure is in [distribution](DISTRIBUTION.md#github-releases); the binding
checklist for 0.9.1 is [docs/releases/0.9.1-CHECKLIST.md](docs/releases/0.9.1-CHECKLIST.md).

## Testing and GitHub CI

- Run targeted local tests and checks after each implementation, not repeated
  full runs. Report skipped checks. See [contributing](CONTRIBUTING.md).
- Before every commit that changes Swift sources or tests, the format check
  (`scripts/format.sh --check`) must pass; fix errors first or report them as an
  unresolved finding, never leave them for the release preparation or CI. With a
  differing local `swift-format`, the check with the CI-compatible toolchain (VM)
  stays part of the release preparation ([rule](CONTRIBUTING.md#development-and-checks)).
- The CI test step uses the optimized debug build, never plain `-O`; local builds
  stay unoptimized. After a toolchain change repeat the guard tests and safety
  counter-checks ([rules](CONTRIBUTING.md#optimized-test-build)).
- The CI time limit stays 90 minutes; no further test speed-ups without a
  concrete reason.
- GitHub workflows stay manually triggered (`workflow_dispatch`); there are no
  automatic runs on push.
- Additional manual CI runs follow larger completed development phases and
  relevant technical changes. A complete run is mandatory before every release.
- Development agents never start, query, monitor or wait for GitHub CI runs on
  their own. The project lead triggers them.
- GitHub CI confirms no on-screen Metal presentation. Cover those checks with
  `WUPSY_REQUIRE_METAL_PRESENTATION=1` on a physical Mac
  ([rules](docs/METAL-PRESENTATION.md#tests-that-require-presentation)).
- For CI failures or macOS 26 compatibility problems, reproduce and verify in
  the internal [macOS 26 test VM](CONTRIBUTING.md#macos-26-test-vm) before
  another complete CI run. Only the project lead starts and shuts it down.

## Performance measurement rules

Binding for all agents and contributors:

- Prefer short, targeted measurements.
- Limit the duration before starting.
- Agree long measurements first: more than 30 minutes needs the project lead's
  explicit prior approval.
- Reuse the existing reference scenes and measurement scripts.
- Do not repeat extensive series in full after every small change.
- Measurement processes must not depend on an AI conversation staying active.
- Against idle sleep or screen lock in longer series, `caffeinate` may be used
  (for example `caffeinate -dis -t 7200`): only for the work order and time
  limited, end the own process reliably after completion or abort, never end
  other `caffeinate` processes, no permanent system setting changes, no
  simulated input, no changes to browser or audio playback.

## Current state

Latest release:
[Wupsy 0.9.1 (Build 6)](https://github.com/Minischatten/Wupsy/releases/tag/v0.9.1),
published 2026-12-07, ARM64, ad-hoc signed
([release record](docs/releases/0.9.1-RECORD.md),
[release text](docs/releases/0.9.1-DRAFT.md)). The annotated tag `v0.9.1` points to
`93abd3239b55bcb30aaded3cd20bd17cb32a6c18`, the commit that the successful GitHub CI run built (later commits only
document); the 0.9.0 release (tag `v0.9.0` on `5c8fa7f`, [record](docs/releases/0.9.0-RECORD.md))
is closed. The 0.9.1 cycle is closed: R1 to R9 are completed, including the update of the
WirdSchonSoftware website (2026-12-07). Steps and results:
[checklist](docs/releases/0.9.1-CHECKLIST.md) and
[record](docs/releases/0.9.1-RECORD.md).

Verification state:

- Last complete GitHub CI run: passed on `93abd3239b55bcb30aaded3cd20bd17cb32a6c18` (2026-12-07, third run:
  2355 tests, 2328 passed, 0 failed, 27 skipped; the first two runs failed on test
  assumptions, see the [record](docs/releases/0.9.1-RECORD.md#github-ci)). The CI DMG
  passed the artifact check in the macOS 26 VM and is the published file.
- Last successful
  [compatibility check](CONTRIBUTING.md#compiler-compatibility-check) of the
  product: the VM check of 2026-12-07 on `5cb09bb`; later commits changed only tests
  and documents ([R5c](docs/releases/0.9.1-RECORD.md#vm-check-of-the-current-candidate-r5c)).
- The CI runner and the test VM use virtualized GPUs without reliable on-screen
  Metal presentation ([presentation tests](docs/METAL-PRESENTATION.md)). macOS 14
  and 15 are not practically verified, and wired setups with several physical
  displays are only simulated in tests.
- The [source synchronization](CONTRIBUTING.md#source-synchronization) was
  verified against the VM copy on 2026-12-02.

### Accepted since 0.9.0 (released in 0.9.1)

All items are completed, manually or technically accepted and pushed. Results,
measurements, binding rules and acceptance details are in the
[0.9.1 acceptance records](docs/history/0.9.1-ACCEPTANCE.md) and the linked
contracts; they are not repeated here. "Fixed" means a defect that was
reproduced and corrected; "safeguarded" a risk closed by a protection without a
known trigger; "accepted limit" a known, deliberately accepted restriction.

| Topic (work orders) | Result | Classification |
| --- | --- | --- |
| Memory (investigation M0 to M3, M9; 1.4, 1.5b, 1.6c, 1.7b) | Less graphics and process memory: refraction render-pass copy, surface flow without body list, static wallpaper loading and resume, Library preview renderer released while the main window is closed ([graphics regions](docs/SLIME-PERFORMANCE.md#grafikregionen-im-laufenden-rendern-091), [static wallpapers](docs/STATIC-WALLPAPER-MEMORY.md), [preview](docs/LIBRARY-PREVIEW-MEMORY.md)). Investigation closed. | Fixed: animated Library preview frozen after reopening (also in 0.9.0). Accepted limits: more memory with only 2560 × 1440 sources in Balanced; brief placeholder when the Library opens. |
| Color copy and paste in the editor | 14 color fields, own lossless clipboard format plus HEX ([editor](docs/anleitungen/EDITOR.md#copying-and-pasting-colors)). | Accepted limit: conversion limits between sRGB/linear and Float/Double; HEX has no alpha. |
| Seamless settings changes (16 to 16d) | Profile, frame rate and resolution keep the window ([architecture](docs/ARCHITECTURE.md#settings-changes-while-a-scene-plays)). | Fixed: paused scene lost on profile change (also in 0.9.0). Accepted limits: HTML web wallpapers still unload; a video handoff briefly uses a second player; a video export shows no status. |
| Resource and integrity protection (17a, 17b) | Limits and integrity checks for images, GIFs and web project folders, selective WSS import ([limits](docs/ARCHITECTURE.md#picture-resource-limits), [web](docs/ARCHITECTURE.md#web-project-limits)). Completed. | Safeguarded. The synchronous file check on the main thread is a separate matter (work order 29). |
| Web thumbnails (18, 18b) | Static previews from an isolated capture process ([contract](docs/ARCHITECTURE.md#web-wallpaper-thumbnails)). | Accepted limit: about 0.2 to 0.3 s and 20 MiB extra per capture, 12 s limit. |
| Slime handling (19, 19b) | Larger new sources (64 × 64), easier grabbing of flat sources ([contract](docs/effects/SLIME.md#wss-v1)). | Accepted: no further enlargement. |
| Static Music Notes in the canvas (20) | Notes and staff lines shown on the editor canvas ([contract](docs/effects/MUSIC-NOTES.md#static-canvas-display)). | Completed. |
| Responsiveness of editor controls (21, 21b) | Dense slider tick marks removed ([sliders](docs/ARCHITECTURE.md#editor-sliders)). | Fixed. Both speed sliders accepted with actual VoiceOver under macOS 26 and 27 (see the release record). |
| GIF playback (22, 22b) | Background decoding and color conversion ([GIF playback](docs/GIF-PLAYBACK.md)). | Completed for 0.9.1. Accepted limits: black until the first frame; slower instead of skipping under overload. Stage 2 not approved. |
| Video export reliability (23, 23b) | Temporary export cleanup, controlled Quit, one additional attempt for a paused editor frame ([video cache](docs/ARCHITECTURE.md#video-cache-exports), [Metal](docs/METAL-PRESENTATION.md#paused-editor-frame-and-visibility)). | Fixed: leftover export folders. Safeguarded: parallel export, Quit during export, visibility notification. Closed without change: GPU counter. |
| RendererReadinessTests (24) | Outdated test replaced by separate tests ([record](docs/history/IMAGE-DECODE-TEST.md)). | Test fix, no product change. HEIC file verified under macOS 26 (order 32). |
| Display changes and playback stability (25 to 25d) | Interruptions never end a playlist; a pending activation can be cancelled ([displays](docs/ARCHITECTURE.md#display-changes-and-display-loss)). | Fixed. |
| Seamless media transitions (25f) | The old wallpaper stays until the new one is ready ([transitions](docs/ARCHITECTURE.md#media-transitions)). | Completed. Accepted limit: about 227 MB temporary extra footprint during video preparation. |
| Look-ahead video preparation (25g) | The next playlist video file is prepared in advance ([look-ahead](docs/ARCHITECTURE.md#playlist-video-look-ahead)). | Completed. See the delay cases below. |
| Playlist choice and marking (26, 26b) | Double click plays from an entry, single click marks ([choosing](docs/ARCHITECTURE.md#choosing-an-entry), [mark](docs/ARCHITECTURE.md#marked-entry)). | Completed. Accepted limit: no automatic scrolling during rotation. |
| GIF memory after Stop (28) | Investigation of resources held after Stop and media changes; existing implementation kept ([record and decision](docs/GIF-MEMORY.md)). | Closed without product change. No leak proven in the cases examined; the retained memory is held in ImageIO/CoreGraphics. Accepted limit: very large GIFs in the Original profile leave memory retained after Stop (about 1 GiB at 4096 × 4096). |
| File check on the main thread (29) | Investigation of the synchronous image and GIF check during Apply; existing implementation kept, asynchronous check feasible but not approved ([record and decision](docs/GIF-VALIDATION.md)). | Closed without product change. Accepted limit: applying very large GIF files blocks the main thread for up to about 140 ms (314 MiB, synthetic file; duration follows file size and block structure). |
| Temporary editor files (27) | Investigation of loss and cleanup of temporary editor files; existing implementation kept ([record and decision](docs/EDITOR-TEMPORARY-FILES.md)). | Closed without product change. Accepted limit: long open sessions can lose temporary files. |

### Delays when changing media

No general guarantee of delay-free media changes exists. The old wallpaper always
stays until the new one is ready; what differs is how long that takes:

- **First activation with a video not yet prepared:** waits for the whole
  preparation; no look-ahead can exist yet.
- **Automatic rotation, look-ahead finished in time:** no extra wait for the file;
  renderer preparation remains (readiness rules in
  [transitions](docs/ARCHITECTURE.md#media-transitions)).
- **Automatic rotation, look-ahead still running:** the due change takes the
  running job over and waits for it.
- **Manual jump or double click:** a job for the chosen video is taken over if
  one exists; otherwise preparation starts then, with the same wait as the first
  activation. Only the immediately following entry is prepared ahead.
- **Existing cache copy, original usable, Original profile:** no preparation.
  Images, scenes, GIFs and web pages need no export, only their readiness.

## Release plan

Priorities were set by management and project lead; implementation needs separate
work orders. Project-wide labels from earlier reports (A1 to D8 of the 2026-12-02
consolidation report, and A to D of the independent
[analysis of `7943738`](docs/analysis/Wupsy-Analysebericht-0.8.0.md), which use the
same letters with different meanings) stay as written in those historical
documents. The current plan uses only the work order numbers below and the named
checks.

### Version 0.10.0 (in development)

Built-in manual, decided on the basis of the
[feasibility report](docs/analysis/Handbuch-Machbarkeit-0.10.md); contract in
[docs/MANUAL.md](docs/MANUAL.md). Native SwiftUI display on the Foundation Markdown
parser, no new dependency, `docs/anleitungen/` stays the only source. Orders:

| Order | Content | State |
| --- | --- | --- |
| H1 | Feasibility study | Accepted. |
| H2 | Data layer, manifest, build integration, checks | Completed and accepted on 2026-12-07 (targeted tests, ARM64 build, macOS 26 VM). |
| H3 | Renderer for all elements, scaling 100/125/150 % via `WupsyAppearanceScope` | Completed and accepted on 2026-12-07 (visual acceptance with `dist/ManualPreview.app`: selection, links, scale change, wide tables at 150 %, Slime guide at all scales). |
| H4 | AppKit window, left sidebar, right table of contents ([layout](docs/MANUAL.md#manual-window-and-navigation-h4)), history, language switch (stored permanently), entry points, German and English texts, release on close, scaling with an open manual | Done and accepted 2026-12-07, including H4b/H4c (⌘? on a German keyboard: real events are characters "/", ignoring "?", ⌘⇧; fixed by `keyboardShortcut("/", ⌘⇧, localization: .custom)`; not checked on a US keyboard). |
| H5 | Integrated full-text search ([design](docs/MANUAL.md#search-h5)): toolbar field, ⌘F, results replace the chapter list or float when it is hidden, marks in the reading area, navigation through `ManualSession` | Done and accepted 2026-12-08 (12 manual checks on the host, 189 targeted tests, macOS 26 VM 193 tests, measured: first search about 105 ms, typical query about 18 ms, about +1.8 MB live heap while searching, released on close). Also fixed: jump into another chapter now scrolls to the target. Known limits: no stemming, current manual language only. VoiceOver stays in H6. |
| H6a | Accessibility and keyboard use ([design](docs/MANUAL.md#accessibility-and-keyboard-h6a)): real heading hierarchy instead of text areas, named regions, table rows with column hints, calm search announcement | Done and accepted 2026-12-08 within the described manual scope (toolbar, areas, reading area, text, search by keyboard); rotor, link and table navigation not confirmed; no full accessibility claim. 14 tree tests, host 207, VM 207. "List" announcement is SwiftUI's lazy stack, documented. |
| H6b | Resources and parallel playback ([results](docs/MANUAL.md#resources-and-playback-h6b)): complete app, real desktop renderer, 20 open/close cycles, independence of playback, editor and manual | Done and accepted 2026-12-08 (manual check passed). Measured, no product change; `ManualIndependenceTests` added; host 208, VM 208 targeted tests. Accepted: the footprint level that remains after first use and the brief FPS dips during intensive use and scale changes. Unattributed live-heap growth of about 0.3 MiB over 20 cycles is documented; no upper bound or absence of leaks is claimed. Playback measured with one representative animated scene only. |
| H6c | Final integration ([results](docs/MANUAL.md#final-integration-h6c)): bilingual chapter "Tastaturkurzbefehle" / "Keyboard Shortcuts" (`TASTENKUERZEL.md` / `SHORTCUTS.md`, chapter id `shortcuts`, group "Getting started" after the general guide), determined from the implementation, linked from the guide and the editor guide; manual now 13 chapters, 26 files; README DE/EN extended (manual assigned to the development version) | Done and accepted 2026-12-08, with H1 to H6 the whole manual. `expectscroll`: the preview app shows no window in this environment and its cause was not investigated; the script step was not run, the scroll and navigation flows were checked automatically on the real window by `ManualScrollTests` instead (accepted as replacement, regression point closed). Host 209 (2 skipped), VM (macOS 26.6.2) 209 targeted tests. Documented limits stay: no full accessibility claim (H6a), resource measurements of H6b with one scene and unattributed live-heap growth, keyboard layouts other than German and macOS versions other than 27 (host) and 26 (VM) not tested, search field placeholder clipped at 150 % in a very narrow window (accepted). |
| L1 | Historical library folders `NativeProjects`, `Packages`, `Loose` ([details](BACKUP-FORMAT.md#historical-library-folders)): empty ones are removed at a regular app start after recovery, restore transaction unchanged | Completed and accepted on 2026-12-08 (automated tests on host and VM, manual full backup/restore run on the Mac). |
| J1, J2 | JPEG in WSS projects: analyses ([J1](docs/analysis/JPEG-Originale-in-WSS-Analyse.md), [J2](docs/analysis/JPEG-Originale-in-WSS-Analyse-J2.md)) | Accepted as basis. Decisions: JPEG stays original, no automatic format choice, format v1, limits and masks unchanged. |
| J3 | JPEG decoding and renderer compatibility ([results](docs/WSS-JPEG-RESOURCES.md)): JPEG resources are decoded once through ImageIO into 8-bit sRGB, bit-identical to the editor's PNG import; PNG, masks and renderer unchanged; import metadata of PNG/HEIC/TIFF/JPEG verified clean | Completed and accepted on 2026-12-08: host and macOS 26 VM checks passed (185 targeted tests, ARM64 app build and verification), manual visual check of the test projects passed, release-app measurements accepted. The higher short load peak is accepted; several large layers do not stack their buffers; no further memory work in this stage. |
| J4 | Native JPEG import in the editor ([results](docs/WSS-JPEG-RESOURCES.md#nativer-jpeg-import-im-editor-auftrag-j4)): suitable sRGB/untagged 8-bit JPEGs without EXIF rotation are stored as `assets/editor-<UUID>.jpg` after lossless structural metadata removal (coded picture data verified byte-identical, data behind the end marker removed); everything else (rotation, other profiles, gray, CMYK, MPF/gain-map/ISO 21496 identifiers, attached pictures or unclassifiable trailing data, unclear cases) uses the PNG normalization as before; only padding or plain-text trailing data is removed; truncated or damaged JPEGs are rejected; inspector shows the stored format; masks stay PNG; no format version change | Completed and accepted on 2026-12-08 (incl. J4a additional-data rule): host and macOS 26 VM tests passed, manual check passed. Identifier detection is a filter, not proof; integrity check covers structure only; no privacy guarantee beyond the documented limits. |
| J5 | JPEG overall integration and final checks ([results](docs/WSS-JPEG-RESOURCES.md#gesamtintegration-und-abschlussprüfungen-auftrag-j5-stand-2dda588)): 0.9.1 compatibility (real app headless, 0.9.1 source editor operations, byte-identical resources), production-code backup/restore round trip, 11 real CC0 photos, optimized-test-process and release-app memory comparison, manual sections DE/EN, README, format document | Completed and accepted on 2026-12-08 (incl. J5a manual checks in the macOS 26 VM: handbook, menu-driven backup/restore with identical resource hashes incl. 8 native JPEGs, real 0.9.1 shows J4 projects without visible differences; this is not a proof of pixel equality). No product change. Whole JPEG development J1–J5 incl. J3a/J4a is completed. Accepted limitations: many real photos fall back to PNG (e.g. Adobe APP14, MPF/gain map, other profiles); no native Adobe-APP14 support planned. |
| S1 | Slime drain (gully) feasibility and reuse analysis ([report](docs/analysis/Schleimabfluss-Analyse-S1.md)): analysis only, based on `9edabb9` | Accepted on 2026-12-08. Decisions ([section 18](docs/analysis/Schleimabfluss-Analyse-S1.md#18-akzeptierte-architekturentscheidungen-nach-abnahme-von-s1-2026-12-08)): extension of surface flow with a path-end behavior `drain` (architecture A+C, no new effect or layer type), path end as target, continuous taper without collecting bulge, no coupling to puddles, drain before air and soap bubbles; mask drain only optionally later; intake length open. |
| S2 | Slime drain prototype: feasibility proof in a debug path only (no WSS format, no editor setting, no shader or GPU change), four named taper variants, isolated preview with a synthetic gully | Accepted on 2026-12-08: variant C (soft taper, intake 2 widths) preferred, D (6 widths) also valuable. Prototype switches and preview removed in S3. |
| S3 | Slime drain product integration: `flowEnd: "drain"` with the soft taper, optional `drainIntake` (default 2, range 1…8 widths) in the existing end picker, WSS version 1 unchanged, no shader or GPU change, review wallpaper `Test-Wallpaper/WSS-Slime-Drain-v1` | Completed and accepted on 2026-12-08 (S3 and S3a). Manual function check of the S3 release app passed; limited manual VoiceOver check passed (new controls selectable and read aloud). macOS 26.6.2 VM: test targets built, swift-format lint clean, targeted tests (268, 4 skipped, 0 failures) and backup/restore of a drain project with `drainIntake` byte for byte passed; the baseline image comparison is skipped there by design (reference recorded on Apple M4 Max, VM has a paravirtual device); no Metal presentation in the VM is claimed. Nothing committed. S4 (user documentation, final measurement) is next. |
| Mask drain | Separate use case: drain for painted slime areas (drain brush, several drains, movement toward drain areas, local lowering) | Not analysed, see [FUTURE-IDEAS](docs/FUTURE-IDEAS.md); no statement on feasibility. |
| Next | Planned order afterwards: slime drain S4, then air and soap bubbles, parametric spiral generator for spatial Bézier paths. | Planned; no existing image resources converted. Intake length: adjustable, default 2 widths (decided in S3). |
| Later | Context links from the editor ([contexts](docs/MANUAL.md#manifest)) | Not ordered. |

Binding requirement for H3, H4 and H6: the manual follows the global interface size 100,
125 and 150 % through `WupsyAppearanceScope` only, with no own scaling and no extra
setting, at 150 % without cut-off text, overlapping controls or unreachable wide
tables; a change with an open manual keeps chapter and manual language
([details](docs/MANUAL.md#requirement-for-the-manual-window-h3-h4-h6)). The Format guide stays
unchanged for now.

### Version 0.9.1

Maintenance and comfort update: stability, memory and resource management,
improvements of existing features, ease of use, documentation. No new effects.
**Feature freeze since 2026-12-05:** no further comfort functions, effects or
independent extensions. Allowed: necessary fixes, stability work and the work
orders below. New ideas are recorded but not added to the scope. Everything
accepted so far stays part of 0.9.1.

Binding order of the remaining work (decided 2026-12-05). The investigation orders
(30 and following) do not approve productive changes; follow-up orders, lettered as
before, are decided by management after each result. Orders 28, 29 and 30 are closed.

| Order | Topic | Scope and documented state |
| --- | --- | --- |
| 30 | Editor limit messages | Completed and accepted on 2026-12-06 (with 30c to 30e; 30b was reverted in full). Understandable resource messages in German and English, separate texts for Save, Save As and first save, explanation of disabled add entries, refused-addition messages for seven layer kinds and the Rain sliders clear when the attempt would succeed. Limits, resource lifetime, Undo/Redo, save order and file format unchanged. No further orders derived. Details: [messages](docs/EDITOR-TEMPORARY-FILES.md#messages-for-lost-and-unusable-files), [record](docs/history/0.9.1-ACCEPTANCE.md). |
| 31, 31b | User guides | Completed and accepted on 2026-12-06. German and English guides, all in `docs/anleitungen/`: general guide, editor guide (moved, old paths forward) and one guide for each of the eleven effects, with an overview in both general guides. README wording prepared in the [draft](docs/releases/0.9.1-README-DRAFT.md); the READMEs change only at release. Not verified: macOS 14 and 15, VoiceOver, update test 0.9.0 to 0.9.1. A built-in manual stays a non-binding [idea](docs/FUTURE-IDEAS.md#built-in-user-manual), not part of 0.9.1. Order 32 and the release preparation follow. |
| 32, 32b | VM compatibility and artifact check | Completed and accepted on 2026-12-06. HEIC test picture verified under macOS 26.6.2 without any change ([record](docs/history/IMAGE-DECODE-TEST.md#check-under-macos-26)). `scripts/verify-release-vm.sh --artifact` checks an existing release DMG without a build or test run, with a Python 3.13 environment in the VM for the layout check ([usage](DISTRIBUTION.md#checking-a-ci-release-artifact)); proven on the 0.9.0 CI DMG (exit 0, eleven steps). |
| Release (R1 to R9) | Publishing 0.9.1 | Plan accepted on 2026-12-06. R1 to R9 are completed and accepted: preparation, VM and strict hardware checks, the corrections of the first two failed GitHub CI runs (R5a to R5f: tests made deterministic), the successful third CI run on `93abd3239b55bcb30aaded3cd20bd17cb32a6c18` (R5), the artifact check (R6), the update from 0.9.0 in the VM and the installation on the physical Mac (R7), and publication on 2026-12-07 with the public check and the update path of 0.9.0 (R8). R9, the update of the WirdSchonSoftware website (version number only, byte-identical to the prepared file), is completed on 2026-12-07; the release is closed. Binding steps: [release checklist](docs/releases/0.9.1-CHECKLIST.md). |

### Open observations and limits of verification

These are not defects with a proven cause. Only recurrence, or an order above,
opens an investigation; none is marked as fixed.

- One first video preparation without a result for more than 90 s (25f, 25g);
  a hanging preparation was only simulated. No export time limit exists.
- One earlier failed run of a Metal presentation test (25f).
- Cause of the `EPERM` errors seen around temporary exports (23) unexplained.
- Test observations never investigated, recorded only as incidents: one uncaptured
  Starfield authoring failure and two window miniaturize timeouts in
  `WidgetWindowLifecycleTests` in large runs
  ([record](docs/history/EDITOR-INPUT-VALIDATION.md)).
- A library window once not visible after wake; a one-time return to the previous
  Space after **Open Editors** ([windows](docs/ARCHITECTURE.md#windows-and-activation)).
- File check on the main thread: asynchronous check (variant B) and reuse of the opened source (variant D) are possible later optimizations, not approved for any version ([GIF validation](docs/GIF-VALIDATION.md#untersuchte-varianten)).
- GIF memory after Stop: remaining observations, none a work order, in [GIF memory](docs/GIF-MEMORY.md#offene-beobachtungen).
- Not verifiable here: macOS 14 and 15 (keep the README compatibility note), wired
  setups with several physical displays beyond the tested HDMI setup, on-screen
  Metal presentation on the CI runner and in the VM. Such checks must never be
  reported as passed.

### Deferred

Deferred means neither fixed, discarded nor forgotten, and implies no promise for
0.9.2. Any inclusion needs new approval. Ideas are in
[future ideas](docs/FUTURE-IDEAS.md).

- Original JPEG files inside WSS scenes: removed from the 0.9.1 scope; planned for 0.10.0
  (see version 0.10.0, orders J1–J5).
- Further general memory work: copy texture pool lifecycle, the 24 regions of every
  running frame loop, drawables of static wallpapers after a redraw, process memory
  after wallpaper changes, lifecycle check M7 on other chips
  ([open points](docs/SLIME-PERFORMANCE.md#offene-punkte)), and the unexplained
  manual versus benchmark pause readings
  ([0.8.0 record](docs/releases/0.8.0-RECORD.md)).
- Hardening of temporary editor files (options B1, C and D1), without a target
  version; user reports of lost files reopen the investigation
  ([options](docs/EDITOR-TEMPORARY-FILES.md#deferred-hardening-options)).
- Further Slime performance examinations
  ([points](docs/SLIME-PERFORMANCE.md#mögliche-spätere-untersuchungspunkte)).
- Known editor limitations ([below](#known-limitations)) and the Cmd+D alert.
- Widget timer rate and frequent window observers (findings B5 and B6 of the
  analysis report).
- Further GIF decoding optimization (stage 2) and importing a GIF as a video.
- Automatic fullscreen pause, without a reliable public interface.
- Easier Bézier path editing, brightness per wallpaper, seed reroll, further Slime
  extensions, [Storm](docs/effects/STORM.md) synchronization, new effects.
- Developer ID and notarization: a separate business decision.

## Known limitations

- Wired setups with several physical displays beyond the tested HDMI setup are
  unverified; tests only simulate them
  ([displays](docs/ARCHITECTURE.md#display-changes-and-display-loss)).
- While a playlist activation is pending, editing of the involved playlists stays
  locked until it completes or is cancelled
  ([playlists](docs/ARCHITECTURE.md#cancelling-a-pending-activation)).
- Media transitions: readiness is no confirmed picture on glass, especially for
  web pages; delays depend on the case described under
  [delays when changing media](#delays-when-changing-media).
- Custom widget transparency: a future macOS that still accepts the private
  WebView key but ignores it would go unnoticed ([widgets](WIDGETS.md)).
- Web wallpaper scripts may access the network (see [security](SECURITY.md));
  HTML web wallpapers unload during pause and reload on resume (intended).
- Editor sessions or unsaved drafts kept open for several days can lose temporary
  files; the loss is detected, but unsaved work can become unsaveable
  ([temporary editor files](docs/EDITOR-TEMPORARY-FILES.md#remaining-risk)).
- Applying very large GIF files blocks the main thread for the duration of the file
  check, up to about 140 ms in the synthetic cases examined
  ([GIF validation](docs/GIF-VALIDATION.md)).
- Very large GIFs can still need much memory, especially in the Original profile
  ([GIF memory](docs/GIF-MEMORY.md), [GIF playback](docs/GIF-PLAYBACK.md#verbleibende-einschränkungen)).
- The macOS color panel can intermittently fail to deliver a new
  [Starfield color](docs/effects/STARFIELD.md#known-limitation-color-picker-delivery).
- Single frames at scene time zero can show nothing for a Slime spawn rectangle
  ([Slime](docs/effects/SLIME.md)).
- Editor: Cmd+D alert in text fields, no text undo in numeric fields, no Revert or
  Save As for never saved wallpapers, and unconfirmed Starfield/Storm names are
  not applied by mouse delete or duplicate
  ([rejected input](docs/anleitungen/EDITOR.md#rejected-input)).
- One accepted deprecation [warning](CONTRIBUTING.md#compiler-warnings) remains
  in the test code.
