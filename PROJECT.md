# Wupsy project guide

Wupsy is a native wallpaper and desktop-widget app for macOS 14+ on Apple silicon.
It uses SwiftUI/AppKit, Metal and macOS system frameworks.
The package uses Swift 5 language mode with a Swift 6 toolchain.
Supported content includes media, local web content and editable native WSS scenes.
External Wallpaper Engine projects, containers and arbitrary shaders are unsupported.
Effect contracts describe the current native implementation, without import profiles
or emulation of an external wallpaper runtime.

## Read only what the task needs

Nur die für den aktuellen Auftrag erforderlichen Dokumente lesen.
Zusätzliche Dokumentation ausschließlich bei konkretem Bedarf.
Nicht vorsorglich alle Effektverträge laden.

This guide is a documentation entry point; it is not automatically loaded by Codex.
For an effect task, use the index, then open only the relevant effect contract.
Follow its shared/specialist links when the task requires that detail.

## Repository map

- `Sources/Wupsy`: app UI, library, native document/renderer, editor and lifecycle.
- `Sources/CArchive`: ABI declarations for system libarchive.
- `Tests`: isolated unit, filesystem, renderer, editor and recovery checks.
- `Test-Wallpaper`: synthetic fixtures and their parameter/rights descriptions.
- `scripts`: formatting, build/packaging and deterministic fixture generation.

## User files and ownership

Import copies content into the managed library; external originals stay unchanged.
Editing uses independent immutable asset generations; do not overwrite originals.
Never use productive user libraries, preferences or personal wallpapers for checks.
Use injected roots/preferences and synthetic fixtures; preserve Undo-owned assets.
Invalid/unsupported projects fail explicitly rather than being regenerated or converted.
Do not infer cleanup ownership from plausible names or paths.

## Git

**All Git commit messages must be written in English.**

## Documentation routes

- Product, usage and content: [README](README.md), [scene support](SCENE-SUPPORT.md).
- One effect/layer: [effect index](WSS-EFFECTS.md).
- Image-effect coordinates/stacks: [shared contracts](docs/effects/COMMON.md).
- JSON, assets, validation and codec: [scene format](WSS-SCENE-FORMAT.md).
- Editor workflows: [editor](docs/EDITOR.md).
- Ownership, save/preview and lifecycle: [architecture](docs/ARCHITECTURE.md).
- Backup and restore: [backup format](BACKUP-FORMAT.md), [restore transaction](RESTORE-TRANSACTION.md).
- Development/check commands: [contributing](CONTRIBUTING.md).
- Performance: [short benchmarks](docs/BENCHMARKS.md),
  [Slime reference measurement](docs/SLIME-PERFORMANCE.md).
- Packaging/signing: [distribution](DISTRIBUTION.md).
- Widget packages: [widgets](WIDGETS.md).
- Security reporting: [security](SECURITY.md).
- Attribution/history: [third-party notices](THIRD-PARTY-NOTICES.md).
- Branding rights: [Deutsch](BRANDING.md), [English](BRANDING.en.md).
- Independent technical analysis (German, snapshot of `7943738`):
  [analysis report](docs/analysis/Wupsy-Analysebericht-0.8.0.md).

Technical parameter/format contracts live at their linked owner, not in this guide.
Historical provenance and visual QA notes are distinct from current technical rules.

## Release README requirements

Before every release, review README.md and README.de.md for accuracy,
completeness and consistency with each other. Update both to match the
features shipping in that release. Keep general product descriptions
version-independent where possible and omit separate lists of unreleased
features. Document unreleased work in this guide or the relevant technical
documentation.

## Release website requirements

Every release must include an update to the official
[WirdSchonSoftware website](https://wirdschonsoftware.com/). Update the
displayed Wupsy version in both German and English for each published
version. Update both feature descriptions when the release changes the
features covered by the website. After the FTP upload, have quality
control verify the public site in both languages before closing the release.

## Wupsy 0.8.0 release preparation

The local candidate is version 0.8.0 (build 4) for ARM64, based on
`cce284863797acf05d9f31092734239d688341fa`, the starting tip of local `main`
and `origin/main`. The current published release is
[v0.7.0](https://github.com/Minischatten/Wupsy/releases/tag/v0.7.0).
The release README review is complete for both languages. The public
release text is in the [bilingual draft](docs/releases/0.8.0-DRAFT.md).

Local verification on a physical Apple silicon Mac with macOS 27.2.1 and
Xcode 27.2 passed formatting, strict on-screen Metal presentation, and the
ARM64 Release build using the official packaging scripts and a separate
SwiftPM build directory. Bundle identity, version 0.8.0, build 4, minimum
macOS 14.0, English and German localization, and the ad-hoc app signature
were verified. The bundle inventory contains the expected localization,
Music Notes atlas, branding and notices, without personal wallpaper,
diagnostics or test fixtures. The license, branding and attribution copies
match the repository files.

The read-only DMG verification passed the disk image checksum, Finder
layout, Applications link, app metadata and signature checks. The embedded
app has the same file contents as the standalone app. Artifacts are in
`dist/release-0.8.0/`. The SHA-256 for `Wupsy-0.8.0.dmg` is
`ad51c89b8cbfb383aecf49f9d1c4afda1c8e0cc9bb6ea54a228d4295bb4b4dea`.

The complete local test run used
`WUPSY_REQUIRE_METAL_PRESENTATION=1 swift test --build-system swiftbuild --jobs 2`.
Of 1,560 test cases, 1,548 passed, one failed with six assertion failures,
and 11 were skipped. The failed
`WSSRemovedEffectTests` case still expected the old generic error path.
The decoder correctly rejected each unsupported effect and reported its
specific path. The assertion was updated to require that path, with no
product code change. The focused rerun covered removed effects, WSS failure
presentation, import and editor error localization, and strict Metal
presentation. It reported 24 passed, zero failed and one skipped. This
rerun covered the changed test and its related suites. The 11 skips in the
complete run were opt-in fixture, performance, or export tests. Test,
build and verification logs are alongside the artifacts.

The maintainer's Apple silicon macOS VM run for build 4 completed 1,560
tests with 1,547 passed, zero failed and 13 explained skips. The Release
build had zero warnings, and the built app started successfully. The run
used the standard VM Metal settings. Its report returned exit code 1
because the geometry warning scan matched `nan` inside `PanAnd` in an
XCTest status line. The [VM verification command](scripts/verify-release-vm.sh)
now excludes XCTest case and suite status lines and matches NaN and
Infinity as standalone terms. The updated report was checked against the
available physical-Mac logs and synthetic positive and negative examples.

The maintainer accepted the packaged DMG on a physical Mac. GitHub CI for
`65d9efd9f0c8d4ec924b8c2b88f315a356114690` passed formatting, packaging,
localization and app registration on macOS 26.7.2 (arm64, Swift 6.3.3).
Of 1,560 tests, 1,546 passed, one failed and 13 were skipped. The failed
`PerformanceDiagnosisTests` case had no desktop snapshot, desktop layer
count or editor snapshot at the assertion point. Both diagnoses had
already attached their measurement collectors. The test relied on the
first periodic samples surviving until a fixed delay expired. A late
sample and an intervening invalidation are both possible. The CI result
does not identify their order. The asserted values require no confirmed
Metal presentation.

The test now waits for the panel to grow within the existing time budget
and samples both diagnoses directly after the layout checks. All original
assertions and player identities remain in place. On the physical
Apple silicon Mac running macOS 27.2.1, the affected test passed ten
consecutive standalone runs. The subsequent `PerformanceDiagnosisTests`
group passed all five tests with zero failures and zero skips. Formatting
and Git diff checks passed. The existing DMG still matches the SHA-256
above, and the standalone app signature verifies. Version and build remain
0.8.0 and 4.

### Published release

[Wupsy 0.8.0 (Build 4)](https://github.com/Minischatten/Wupsy/releases/tag/v0.8.0)
was published on 2026-11-26 as the latest stable release. The annotated
tag `v0.8.0` points to `e8d613a57b02f7c56069c8782b7143a2106319ec`.
The uploaded `Wupsy-0.8.0.dmg` and `Wupsy-0.8.0.dmg.sha256` came
from the successful GitHub CI run accepted by the maintainer. The CI
image verified as ARM64, version 0.8.0, build 4, with a valid ad-hoc app
signature and the expected Finder layout.

The public release page and both assets were retrieved without
authentication. Both downloaded assets matched the upload files
byte-for-byte, and the downloaded DMG passed the published SHA-256
check. Its SHA-256 is
`864443c318ba9e0f716e4b83723d038ae84b9b89fad346c46f81e25a9589d3a8`.
The public `releases/latest` URL resolves to `v0.8.0`. The app's update
endpoint returned a published, stable `v0.8.0` with the expected release
URL. Under the existing version comparison, 0.7.0 sees an available
update and 0.8.0 is current.

Quality control subsequently accepted the actual in-app update from 0.7.0 to
0.8.0 (build 4) in a macOS VM. The update notice appeared with the app icon
and text centered as intended. The download link, installation and macOS
security approval worked. Wupsy 0.8.0 started with the existing library intact.
An initial manual functional check found no issues.

The Wupsy 0.8.0 product overview was published in German and English on the
official [WirdSchonSoftware website](https://wirdschonsoftware.com/).
After the FTP upload, quality control verified and accepted the public
site, including both project overviews, their links, both language
versions and the shared footer.

## User-facing text and localization

Binding development rule. Every new or changed user-facing text must be
localized completely, with the same meaning, in both supported languages,
German and English. This also applies when a task suggests the wording in only
one of the two.

## Development builds for manual acceptance

A complete, directly launchable ARM64 Release app is sufficient for manual
acceptance during development. Report the full path to `Wupsy.app`. Create a
DMG only for release preparation or on explicit request. Ordinary development
tasks omit DMG creation, layout verification and checksum verification. Continue
running the relevant local tests, build checks and app-bundle checks.

## Native wallpaper errors

Import, playback preparation and editor opening share localized WSS failure
messages with copyable technical details. Only a higher declared WSS version
or an unknown field, effect or layer type can suggest a newer Wupsy version.
Invalid data, resource failures and storage errors retain separate guidance.
See the [WSS format contract](WSS-SCENE-FORMAT.md).

## Web wallpaper import (finding A2, A2.1)

Status: completed. Quality control accepted A2 and A2.1 manually on
2026-11-28: single HTML file import, complete web folder import, the size of the
native import panel, content-specific import messages and the distinction
between files and project folders. Phase 3.3 remains deferred.

Reproduction on `7943738` with synthetic data and an injected library: importing
one standalone HTML file copied all nine entries of its parent folder, including
a second page, its resources, an unrelated text file and a subfolder. An
unrelated symlink in a subfolder made the same single-file import fail as
unsafe. Cause: the importer treated every non-GIF web source as a project and
copied the entry's parent folder, whether a file or a folder had been selected.

Correction: only an explicitly selected folder copies a project tree. See
[web import boundaries](docs/ARCHITECTURE.md#web-import-boundaries). A
successful single-file HTML import shows a notice (also covering drag and drop),
and rejected folders get a message matching their content. Existing library
entries are unchanged. Version and build
remain 0.8.0 and 4.

Consequences:

- The existing requirement of a top-level `index.html` for web folders is kept
  deliberately (maintainer decision, 2026-11-28). Selectable start files are not
  part of this correction.
- A project whose start page has another name can be imported with its resources
  only after renaming that page to `index.html`. Before, selecting that file
  copied the surrounding folder.
- A `preview.jpg` next to a single HTML file is no longer copied, so such an
  entry has no thumbnail from it.

Local checks: `WebImportTests` and `WebImportRenderingTests` (file and folder
import, links, rollback, reload, notices, WebView rendering and blocked reads
outside the managed folder) together with the existing import, library,
localization, backup and restore suites.

Results on 2026-11-28 (physical Apple silicon Mac, macOS 27.2.1, Swift 6.4.2):
the selected suites, including WSS import grouping, ran 162 tests with zero
failures. Formatting and Git diff checks passed. The ARM64 Release app in
`dist/a2-html-import/Wupsy.app` passed the bundle, localization and ad-hoc
signature checks. Synthetic acceptance data and German instructions are in
`dist/a2-html-import/testdaten/` (untracked). The full test suite was not
repeated.

For the next release, update README.md and README.de.md: a single HTML file is
imported alone, and web projects with local resources need folder import. The
release notes should mention that earlier single-file imports may contain
parent-folder copies.

### A2.1: import panel and hints

Manual acceptance confirmed the A2 behavior but found the import panel far too
wide. Cause: the long HTML hint in `NSOpenPanel.message`. A probe on macOS 27.2.1
measured 880 points without or with a short message and 1,535 points with the
long German one. The panel now says only to select files or project folders.
Folder rejections distinguish a likely web project without top-level
`index.html` from a folder without any supported project.

AppKit stores the expanded panel size in the app preferences
(`NSNavPanelExpandedSizeForOpenMode`). A machine that opened the wide A2 build
keeps that width until the panel is resized or the key is removed. The wide
build was never released, so the app does not migrate the value.

On 2026-11-28 the selected suites ran 166 tests with zero failures; formatting
and diff checks passed. The failure sheet was rendered offscreen and inspected
in German and English. The ARM64 Release app in
`dist/a2.1-import-hints/Wupsy.app` passed bundle, localization and ad-hoc
signature checks. Acceptance data is in `dist/a2.1-import-hints/testdaten/`
(untracked; the regression tests create their own synthetic data). This build
passed the manual acceptance recorded above.

Proposal, not implemented: before copying a web folder, measure it and ask for
confirmation above about 2,000 files or 1 GiB. Consider rejecting trees that a
library backup cannot hold: more than 100,000 files (a whole-backup limit) or
more than 29 path levels below the project root. The two confirmation values are
estimates and need checking against real projects.

## Desktop occlusion observer (finding A1)

Status: completed. Quality control accepted the correction manually, see
[manual acceptance](#a1-manual-acceptance).

Cause: the desktop window and the transition still each observed
`NSWindow.didChangeOcclusionStateNotification` with the renderer as observer.
Ending the transition observation removed both registrations, after the first
presented frame, on a transition error and on every resource release. A pending
frozen-desktop redraw was then no longer reconsidered after occlusion or Spaces
changes.

Correction: the renderer keeps one occlusion observer from creation until stop.
It reconsiders a pending recovery and draws a transition frame only while the
still view is installed. Occlusion changes still request no new frames. See
[native desktop pause](docs/ARCHITECTURE.md#native-desktop-pause).

The regression test in `WallpaperTransitionTests` covers a replacement with a
transition still and a release with reload. It failed in both passes before the
correction. It posts the occlusion notification itself, so it does not show
when macOS sends one. A user-visible effect was not reproduced, and no earlier
display problem is attributed to this defect.

A separate token for a temporary observer was considered. One permanent
observer needs no temporary registration, so there is nothing to remove or
duplicate. Further tests confirm one delivery per notification across
wallpaper changes and reloads, none after replacement or stop, and renderer
deallocation after stop.

Local checks on 2026-11-28 (physical Apple silicon Mac, strict Metal
presentation): the transition, readiness, apply, library playback, scene
playback, frame history, video cache, performance diagnosis, runtime
maintenance and render resolution suites ran 82
tests with zero failures and one skipped optional smoke test. Formatting passed.
The ARM64 Release app in `dist/a1-occlusion-observer/Wupsy.app` passed the
bundle, localization and ad-hoc signature checks; version and build remain
0.8.0 and 4. The full test suite was not repeated.

### A1 manual acceptance

Quality control accepted A1 on 2026-11-28. The checks covered normal wallpaper
playback, behavior after sleep, rapid switching between WSS wallpapers, and
paused GIF playback with a numbered test GIF, including the retained animation
position and correct resume. Transitions between WSS wallpapers felt
subjectively smoother. A causal link to the observer correction is not
established.

Limitations: the specific HDMI wake setup was not retested for this
acceptance. Wired multi-display setups and macOS 14/15 were not checked for A1.

## Settings and quick actions

Open Settings from the menu bar extra or the Library’s three-dot menu.
Appearance contains interface sizing. Playback contains All Displays, Pause on
Battery and Power Saving. Library opens the existing backup and restore flows.
General contains Launch at Login and automatic update checks.

The menu bar extra shows playback status and offers Open Wupsy, manual pause
or resume, desktop widget editing, Settings, a manual update check, About and
Quit. Picture quality, scene resolution, frame rate and Stop remain in the
Library window.

## WSS performance diagnosis

Open Performance Diagnostics from the Library’s three-dot menu for desktop
playback, or use the gauge button inside the Editor’s live preview. Both views
are optional and sample independently while open. The desktop panel starts
closed, selects a display independently of its own position, and can join
eligible full-screen Spaces. Expanded details include Wupsy process CPU
usage and memory figures. System CPU utilization and both GPU utilization
scopes are omitted, including placeholder rows. GPU render duration retains
its existing meaning. Closing a view stops its collection.
See [measurement semantics and diagnosis views](docs/ARCHITECTURE.md#wss-performance-measurement).
See [stage 4 resource comparison](docs/ARCHITECTURE.md#stage-4-resource-comparison)
for the local A/B measurements and their limits.

## Native desktop pause

Manual pause keeps the native WSS desktop window, player and Metal view
in place and stops frame submissions. It resumes at the confirmed scene
position with Trail history intact. Stop and system resource relief retain
their teardown path. Editor and Library previews keep independent playback.
Section 1 passed manual acceptance on a physical Mac with both synthetic test
wallpapers and several existing wallpapers. The desktop image stayed visible
during pause and animation resumed without visible disruption. The panel showed
lower CPU activity and a drop of roughly 10 MB in physical footprint after a
few seconds. Memory reduction was outside the acceptance criteria. The
difference between manual and benchmark footprint readings remains unexplained.

The targeted run passed 162 tests, including strict Metal presentation, with
four optional tests skipped. Across five pause cycles, the CLI benchmark showed
zero frame submissions and GPU completions during pause, constant scene time
and resumed rendering on the same player. It received no presentation
confirmations even during playback. Pixel-identical image retention was
therefore outside the benchmark's evidence.

Section 2 keeps native WSS display slots by display identity. Display sleep,
system sleep and inactive sessions can overlap with manual pause. Returning
from these events or changing drawable geometry can request a bounded
frozen-time redraw. Ordinary visibility changes do not request new frames.

Pause freezes the current desktop wallpaper and Resume continues its
animation. Stop ends playback, discards pending wallpaper changes and
clears manual pause. Explicitly applying the same or another wallpaper
clears manual pause and starts the requested playback when other effective
pause reasons allow it. Automatic Apply, reapply, playlist rotation and
recovery preserve manual pause. Library preview and Editor playback remain
independent.

Section 2 was manually accepted. Single-display checks covered pause and
resume, Spaces, Mission Control, display scaling, lock and unlock, and about
ten seconds of system sleep. The visible frame and manual pause survived
wake, and Resume continued playback immediately. Explicit Apply started
playback directly after Stop and during manual pause. Basic playback and
global pause and resume worked on both displays over AirPlay. The accepted
automated run passed 151 tests, including strict Metal presentation.

AirPlay latency limited visual verification in Section 2. Later physical
two-display HDMI checks in Section 3 confirmed GIF pause and resume through
sleep, wake and temporary display loss, as well as a wallpaper change with
coverage retained on the second display. Other wired display-topology
scenarios remain unverified.

The subsequent Cursor Trail change lets existing samples fade on their own
display after the pointer leaves. Reentry starts a disconnected segment at
the existing emission cadence. During desktop pause, samples still use
frozen scene time. When playback resumes with the pointer outside the
display, the remaining trail fades normally. The Cursor Trail correction
was manually accepted in a multi-display setup and is complete. The
accepted automated run passed 85 tests, including strict Metal presentation,
with two optional export tests skipped.
See [desktop pause](docs/ARCHITECTURE.md#native-desktop-pause).

Section 3 is complete. It extends retained desktop pause to static images, videos and
animated GIFs. Video keeps its queue, looper and layer while the playback
rate is zero and the health timer is stopped. GIF retains the visible image
and its remaining frame time without a timer. Display reconciliation keeps
existing players and starts new paused video and GIF slots at the beginning.
Both formats retain the existing resource relief policy. HTML wallpaper
continues to unload on pause.

The HDMI wake trace showed that both original display slots were retired
before wake, while their display IDs later returned unchanged. The last
return was about seven seconds after system wake. A wake transition now parks
missing slots with their windows hidden and retains their paused players.
It completes after five quiet seconds and at most fifteen seconds after
the system, displays and session are available. Slots still missing at
completion are retired. New displays use the normal initial state after
the transition. Parked slots are released after 30 seconds of awake time
if the surfaces remain unavailable.

The physical two-display HDMI retest passed. Both original GIF players
survived the temporary display and the TV's second disappearance. Both
retained the same frame and remaining frame time, stayed manually paused
through stabilization, and continued on the same players on resume.
Resources were released at application quit. The library window was
visible after wake. Earlier traces showed its identity surviving temporary
geometry and display changes, and the cause of the earlier visibility
issue remains undetermined. The temporary diagnostics have been removed.

The cleaned ARM64 release passed a physical sleep and wake retest. A
wallpaper change on both physical displays also passed. The second display
kept wallpaper coverage throughout the transition.

Explicit playlist activation uses the same manual-pause handoff as an
explicit wallpaper Apply. Existing system pause reasons still apply.
Playlist rotation, startup restoration and automatic recovery preserve
manual pause. Manual acceptance confirmed that explicit playlist activation
started playback directly from manual pause. The final targeted run passed
133 tests, including strict Metal presentation. The ARM64 release, bundle,
signature, format and German and English localization checks passed.

Automatic fullscreen pause is deferred. The practical check on macOS 27.2.1
did not yield a sufficiently reliable fullscreen signal after the KVO fix.

Library arrow-key navigation passed manual acceptance. It follows the visible
wallpaper grid and changes the selection and preview without applying a wallpaper.

## Interface size

The Settings window offers 100%, 125% and 150% under Appearance. Open it
from the Library’s three-dot menu or the Wupsy menu in the menu bar.
Library, editor and separately hosted Wupsy panels share one live,
UserDefaults-backed setting. See [interface sizing](docs/EDITOR.md#interface-size).
Canvas coordinates, zoom and wallpaper rendering use their existing units.

## Native music notes, stage 1

WSS v1 supports sortable Music Notes layers with seeded activity in an editable
rectangle, three note symbols and an optional treble clef, color, opacity, speed
and direction.
Symbol sizes are 4…512 logical canvas units, subject to the existing draw-time
region cap.
Optional hover oscillates perpendicular to travel and uses a vertical axis at
rest. The inspector offers independent strength and frequency for hover and
rocking, plus Reset to Defaults. See the
[Music Notes contract](docs/effects/MUSIC-NOTES.md).

Music Notes layers also support one freely placed symbol or one symbol fixed
at a percentage of the Bézier path. Single symbols can also rotate continuously
in either direction, in the image plane or about the local vertical axis.
Both reuse the note renderer. See
[single-symbol placement](docs/effects/MUSIC-NOTES.md#single-symbol-placement).

### Music Notes paths

- **Stage 2.1** supports the optional open or closed path model, strict WSS
  persistence and bounded CPU Bézier preparation. See the
  [path contract](docs/effects/MUSIC-NOTES.md#stage-21-path-data-and-geometry).
- **Stage 2.2** plays enabled paths in the Music Notes Metal renderer.
  Open paths fade at the restart, closed paths loop continuously, and both
  support forward and reverse travel. See the
  [playback contract](docs/effects/MUSIC-NOTES.md#stage-22-metal-path-playback).
- **Stage 2.3** adds inspector path controls and Canvas Bézier editing with
  coalesced Undo and throttled Live Preview updates. See the
  [authoring contract](docs/effects/MUSIC-NOTES.md#stage-23-path-authoring).

New paths start as a horizontal line. The inspector also offers an explicit
ellipse template. Switching Open/Closed toggles the closing segment and
preserves the authored anchor and grip coordinates. While editing a path,
Smooth Anchor aligns the selected anchor’s grips on demand.

Animated Music Notes can opt into per-note depth changes relative to a
selected source-over image layer. The five staff lines keep their layer
position by default and can opt into the same depth sections. See [depth changes](docs/effects/MUSIC-NOTES.md#depth-changes).

### Music Notes staff

Stage 3.1 adds optional WSS staff settings and bounded CPU geometry for five
static lines sharing the layer's movement frame and active curve. See the
[staff contract](docs/effects/MUSIC-NOTES.md#stage-31-staff-data-and-geometry).
Stage 3.2 composites the antialiased staff behind its notes in the same layer.
Stage 3.3 adds the staff Inspector and a passive preview for the selected layer
in the editing Canvas, using the same path and movement frame.

Open animated paths can optionally use an authored perspective taper for
both symbols and staff lines. See
[perspective along the path](docs/effects/MUSIC-NOTES.md#perspective-along-the-path).

## Native fog

WSS v1 supports a sortable Fog layer. Adding Fog activates the scalar mask
tools with a black full-scene mask. Existing unmasked fog stays fully enabled
and shows a virtual white mask on selection. Its first stroke starts from white. The editor tint follows fog height
and softness. Legacy preset IDs are accepted on load and omitted on save.
The inspector exposes density, softness, structure scale, height, native SDR
color selection, directional arrows, numeric X/Y drift, a numeric speed field
and a speed slider. Slider input stays local during dragging and commits the
final drift as one Undo step. Reset to Defaults restores the shared fog settings and preserves the mask. See the [Fog contract](docs/effects/FOG.md) and
[preview architecture](docs/ARCHITECTURE.md#workspace-gestures-and-close).

## Native Slime development

Slime is planned as a sortable native WSS layer with its own Metal draw path.
The approved sequence is:

1. Prototype a hanging filament, pinch-off, retraction and bounded fall.
2. Integrate the hanging mode into WSS and the editor.
3. Add independent drops and source regions.
4. Add surface flow guided by an open Bézier path.
5. Add scalar masks for surface flow.
6. Evaluate optional local background distortion.
7. Explore an optional placed slime puddle or catch surface with temporary impact
   deformation, slowly decaying waves, optional small splashes and bounded
   transient spreading. Material accumulation must stay bounded. Evaluate
   whether existing Ripple techniques fit when this phase is designed.

Phase 1 is complete and visually accepted, including the Phase 1.1 material
refinement and the Phase 1.2 filament retraction. The accepted material uses
analytic normals derived from the filament and drop shapes for softer, localized
reflections. Quality control also visually accepted the post-release geometry,
including transient thickening, a rounded tip and smooth deceleration into the
anchor. This prototype is the basis for future phases.

The isolated debug preview uses the existing playback clock and a bounded
procedural draw. It includes a green-tinted material and a lighter translucent
material on synthetic dark and light backgrounds. All four focused Slime tests
for Phase 1.2 passed on a Mac Studio with Apple M4 Max, including fixed-time
Metal pixel checks of the retracting tip. The debug window had already received
Metal drawable presentation callbacks during Phase 1.1 on that Mac.

From the repository root, run `swift run --jobs 2 Wupsy --slime-preview`.
Space pauses or resumes, S toggles quarter speed, B changes the background and M
changes the material. The 1, 2 and 3 keys pause 0.1 seconds before, at and 0.1
seconds after pinch-off. The 4 and 5 keys pause 0.35 and 0.8 seconds after
pinch-off for retraction inspection. Left and Right step by 1/60 second, R restarts and
Escape closes the preview. The launcher bypasses regular app startup.

### Phase 2

Slime is a sortable WSS v1 layer with the shared Metal renderer, Canvas anchor
placement, native SDR color selection and a German and English inspector. The
existing save, undo and playback paths manage it. The editing Canvas shows the
resting anchor and Live Preview shows the animated cycle. See the
[Slime contract](docs/effects/SLIME.md).

The targeted run on a Mac Studio with Apple M4 Max passed 51 tests with zero
failures. One optional generated-project test was skipped because its fixture
environment was absent. The two-layer Slime fixture completed Metal rendering
and confirmed on-screen presentation. A final run of all ten Slime tests passed,
including the updated Metal pixel and presentation checks. Formatting and Git
diff checks passed.

The signed ARM64 development Release app is at
`dist/slime-phase-2/Wupsy.app`. Bundle metadata, ad-hoc signature, English and
German localization, and the 14 Slime labels in each built language were
verified. Quality control accepted the integrated editor and desktop workflow.

### Phase 2.1

Slime now has an independent native SDR reflection color below the material
color. Omission in WSS retains the Phase 2 highlight RGB (0.87, 0.97, 0.93), and
saving omits that default. Nondefault values round-trip and are rejected by
older strict Slime readers. See the [Slime contract](docs/effects/SLIME.md).

Five Metal frames of the synthetic two-layer scene matched Phase 2 byte for
byte on the Mac Studio with Apple M4 Max. All 20 focused Slime and WSS codec
tests passed, including on-screen Metal presentation, material color and alpha
checks, the AppKit inspector color well, independent layer settings, undo/redo,
and save/reopen. Formatting and Git diff checks passed. The verified ARM64
development Release app is at `dist/slime-phase-2.1/Wupsy.app`, with valid
ad-hoc signature and all 15 Slime labels in both languages. Quality control
accepted both Phase 2 and Phase 2.1.

### Phase 2.2

The follow-up work is tracked in these sections:

- **2.2 A** Diagnose and correct the editor Live Preview stall.
- **2.2 B** Decouple Slime anchor rotation from gravity and refine filament geometry.
- **2.2 C** Add an individual Slime cycle offset.
- **2.2 D** Add general WSS layer duplication in the editor.
- **2.2 E (accepted)** Extend the fall distance beyond 450.
- **2.2 E.1 (accepted)** Use scene pixels for Slime fall distance and inventory inspector units.
- **2.2 E.2 (accepted)** Unify Slime spatial parameters and measure the endpoint from the anchor.
- **2.2 F (complete, manually accepted)** Add general forward and backward frame stepping for paused Editor Live Preview.
- **2.2 F.1 (complete, manually accepted)** Keep the expanded preview playback button icon-only.

Phase 2.2 A is complete and manually accepted. The reproduction trace showed
that an animated Slime preview lost MetalKit draw callbacks after returning
from the expanded preview window. The existing editor transfer renewal now
includes animated Slime. It replaces the player and MTKView on a real window
transfer during continuous playback and preserves prepared resources and
the playhead. A manually paused transfer retains the paused player.

The acceptance trace covered about eight minutes, with 53 window-transfer
renewals, two resume renewals and four editor performance overlay on/off cycles.
Quality control could not reproduce a sustained stall during intensive editing,
window transfers, performance overlay toggles or pause and resume. The trace
recorded zero GPU failures and zero missing drawables. An independent causal
relationship with the performance overlay was not established.

The temporary trace and its launch argument were removed after acceptance.
The regular performance overlay and collector remain in place. Permanent
regression tests cover Slime, Starfield and Music Notes transfers, paused
Slime transfers, and Metal presentation through the regular collector.
All 32 targeted tests passed on Apple M4 Max, including confirmed Metal
presentation after both Slime window transfers. Formatting, Git diff, ARM64
bundle metadata and the ad-hoc signature were verified. The final development
Release app is at `dist/slime-phase-2.2A-final/Wupsy.app`.

Phase 2.2 B separates the rotated attachment from scene-relative gravity.
The analytic centerline blends the pad normal into the fall direction.
The neck and hanging drop use the tip tangent, and the released drop
continues from the release position. The synthetic alignment fixture covers
horizontal, sloped and vertical surfaces, nonuniform scaling and a separate
fall direction. The Slime-only direction semantics apply directly to internal
test scenes. All 25 targeted tests passed, including Metal pixel checks,
confirmed presentation on Apple M4 Max and the transfer regression tests.
Formatting, Git diff, ARM64 bundle metadata, German and English labels,
and the ad-hoc signature were verified. The development Release app is at
`dist/slime-phase-2.2B/Wupsy.app`. Quality control visually accepted the new
filament geometry and independent fall direction. Phase 2.2 B is complete.

At quality control's request, Phase 2.2 D precedes Phase 2.2 C. Duplicate
Layer is available in the editor layer-row context menu and through Command-D
outside text editing. A copy is inserted immediately below its source in the
visible list and selected. The list retains manifest order. The transaction
assigns new editor layer and image-effect IDs, and a fresh persistent ID to
a copied image depth target. A copied Music Notes layer retains its existing
target and path. The candidate must pass manifest and native resource
validation. Copies share immutable assets until edited. Undo and Redo
restore the model, editor identities, selection and referenced generations.
The final focused run passed 46 tests on Apple M4 Max, including confirmed
Metal presentation of duplicated Slime layers and the Slime window transfer
regression. Formatting, Git diff, ARM64 bundle metadata, the ad-hoc signature
and both duplicate menu labels were verified. The development Release app
is at `dist/slime-phase-2.2D/Wupsy.app`.

Phase 2.2 D.1 moves the duplicate directly below its source in the layer list.
It is drawn immediately after the source. Selection, Undo and Redo follow the
duplicate, and other layers retain their order. The focused run passed 20 tests
with two opt-in export tests skipped. The targeted Slime transfer test passed on
its first run. A separate two-layer CursorTrail Metal test passed, checking shared
pointer input, separate sample histories, additive output and frozen history.
CursorTrail duplication remains available under the existing scene budget.
Formatting, Git diff, ARM64 bundle metadata and the ad-hoc signature passed.
The development Release app is at `dist/slime-phase-2.2D.1/Wupsy.app`.
Quality control accepted Phases 2.2 D and D.1. Duplicates are independent and
appear below the source. CursorTrail remains duplicable for its confirmed
creative use. Extended practical wallpaper editing produced no further render
stall.

Phase 2.2 C adds a persisted Slime cycle offset and a percentage field in the
inspector. New Slime layers use the midpoint of the largest circular phase gap,
with deterministic tie-breaking. Duplication retains the source offset exactly.
Zero speed still shows the resting anchor. The four-layer synthetic scene
uses identical speeds and distinct offsets. All 38 targeted tests passed,
including the real inspector field, prepared-resource reuse, duplicate and
save semantics, Metal pixel checks and confirmed presentation on Apple M4 Max.
Formatting, Git diff, ARM64 bundle metadata, the ad-hoc signature and both
inspector labels were verified. The development Release app is at
`dist/slime-phase-2.2C/Wupsy.app`. See the [Slime contract](docs/effects/SLIME.md).
Quality control manually accepted Phase 2.2 C. The independent cycles meet
the visual requirements.

Phase 2.2 E expands Slime fall distance using the scene span along the fall
axis and the longitudinal transform scale. Long falls extend the minimum
cycle as needed and preserve the existing acceleration. Disjoint quads keep
the gap between the attachment and the drop out of fragment work. See the
[Slime contract](docs/effects/SLIME.md). All 32 focused tests passed, including
long-fall Metal pixel checks and confirmed presentation of the synthetic tall
scene on Apple M4 Max. Formatting, Git diff, ARM64 bundle metadata and the
ad-hoc signature were verified. The development Release app is at
`dist/slime-phase-2.2E/Wupsy.app`. Quality control accepted the extended fall
distance, including long falls.
The review found that local Slime units made it difficult to predict where
drops would reach in the image.

Phase 2.2 E.1 stores the fall distance in scene pixels and converts it to the
local cap at render time. The existing acceleration, fade and cycle
calculation still use local units. The Inspector's upper bound uses the
canvas projection along the fall direction. See the [Slime contract](docs/effects/SLIME.md)
and the [equal-distance fixture](Test-Wallpaper/WSS-Slime-Fall-Pixels-v1/scene.wss.json).
All 32 targeted tests passed, including Metal pixel comparisons at two
output resolutions and confirmed screen presentation on Apple M4 Max.
Formatting, Git diff, ARM64 bundle metadata, the ad-hoc signature and both
localized labels were verified. The development Release app is at
`dist/slime-phase-2.2E.1/Wupsy.app`.
Quality control manually accepted the scene-pixel distance in E.1.

Phase 2.2 E.2 measures the projected drop endpoint from the anchor center
and stores filament length, reference width and reference drop diameter in
scene pixels. The pad transform sets the attachment dimensions separately.
See the [Slime contract](docs/effects/SLIME.md) and the
[800-pixel fixture](Test-Wallpaper/WSS-Slime-Spatial-v1/scene.wss.json).
The 32 targeted tests passed, including Metal pixel checks and confirmed
presentation on Apple M4 Max. The localized inspector labels, ARM64 bundle
and ad-hoc signature were verified. The development Release app is at
`dist/slime-phase-2.2E.2/Wupsy.app`. Quality control manually accepted Phase
2.2 E.2, completing acceptance of Phase 2 through Phase 2.2 E.2.

Earlier internal Slime test wallpapers are intentionally incompatible with
the accepted spatial schema. The old filament-width and drop-size multipliers
are now scene-pixel dimensions. Filament length is measured on the segmented
centerline, and fall distance is measured from the anchor. No migration or
legacy mode is provided for unpublished Slime scenes. Published WSS effects
retain their existing format and semantics.

Phase 2.2 F implements paused frame stepping in both editor preview sizes.
Each click moves the scene clock by one interval of the editor target frame
rate (currently 1/30 second). Rapid clicks
all count while rendering can skip intermediate targets. The first effective
step clears the editor’s transient CursorTrail history. Playback resumes at
the selected time and subsequent pointer input builds new trails. Paused window
transfers keep the player and prepared resources and renew only the MetalKit
view to recover drawable presentation in the destination window. See the
[editor documentation](docs/EDITOR.md).

All 84 focused regression tests passed on Apple M4 Max, including confirmed
Metal presentation in the normal and expanded preview, a pending backward
step across a window transfer, pixel comparisons for all nine analytic
effects, and desktop pause and Library preview coverage. Quality control
manually accepted forward and backward stepping, Slime and Music Notes
timing, transfers between preview windows, and resuming playback.

Phase 2.2 F.1 keeps the playback button icon-only in both preview sizes.
Both focused regression tests passed on Apple M4 Max, covering playback
toggles, window transfers, localization and frame stepping. Quality control
confirmed the corrected playback control in the final manual review.
Phases 2.2 F and F.1 are complete. The development Release app used for
acceptance is at `dist/slime-phase-2.2F.1/Wupsy.app`.

### Phase 3

- **3.1 (complete, manually accepted)** Add a direct drop at a point source.
- **3.1.1 (complete, manually accepted)** Clarify inspector units, remove duplicate editor button labels and analyze mixed import results.
- **3.1.2 (complete, manually accepted)** Group selected WSS components and report partial imports by item.
- **3.2 (complete, manually accepted)** Allow overlapping falls and an independent drop interval.
- **3.2.1 (complete, manually accepted)** Show the interval field and minimum only with fixed timing.
- **3.3 A (complete, manually accepted)** Deterministic variation of the drop interval.
- **3.3 B (complete, manually accepted)** Deterministic variation of the drop size.
- **3.3 C (complete, manually accepted)** Rectangular start region for Direct Drop.
- **3.3 D (complete, manually accepted)** Rectangular start region for hanging filaments.
- **3.3 D.1 (complete, manually accepted)** No black image when resuming the editor preview.
- **3.4 (complete, results accepted)** Joint performance measurement, see
  [Phase 3.4](#phase-34-performance-measurement-complete).
- **3.4.1 (complete, accepted)** Report review, reusable short benchmarks and
  performance rules.
- The Phase 3.4 results were accepted on Nov 28. The next regular intermediate CI run is due and is triggered by the project lead.

Phase 3.1 adds the Direct Drop mode to the existing Slime layer. The default
Hanging Thread keeps its accepted cycle. Both modes share the anchor, material,
fall direction and anchor-relative endpoint. Direct Drop grows a short bulge at
the pad, then evaluates one falling drop from scene time. The inspector hides
the filament dimensions in this mode and preserves them for a later switch.

The synthetic [Direct Drop fixture](Test-Wallpaper/WSS-Slime-Direct-Drop-v1/scene.wss.json)
covers light and dark backgrounds, several fall directions and a Hanging
Thread reference. On Apple M4 Max, 32 fixed-time Metal images matched the
previous Hanging Thread renderer byte for byte. The final run passed all 40
focused regressions, including confirmed Direct Drop presentation after frame
steps in both editor preview sizes, window transfer and exact resume timing.
The verified ARM64 development Release app is at
`dist/slime-phase-3.1/Wupsy.app`.

Quality control manually accepted the Direct Drop behavior in Phase 3.1.
Phase 3.1.1 labels the anchor center and effective pad sizes in scene pixels.
Opacity remains on the existing 0–1 scale. Gloss and cycle speed are factors.
At enlarged interface scales the editor's custom Save, Save As and Revert
buttons carry the visible title while the toolbar retains it as its palette
label. The development Release app is at `dist/slime-phase-3.1.1/Wupsy.app`.

The Direct Drop fixture contains `scene.wss.json` and `assets/panels.png`.
Before the Phase 3.1.2 correction, the Library processed input URLs
independently. The full folder or manifest imported one scene, while selecting
the manifest and PNG imported a scene and a separate image. Selecting the
manifest and the **assets directory** reproduced the reported mixed outcome.
The scene was committed, while source resolution rejected the assets directory
and reported the source-detection error as `storage / unsupported`.
A genuinely missing PNG rejects the scene without a Library entry.
Successful scenes retained byte-identical assets after a Library restart.
The mixed import's scene reopened in the editor and was accepted for desktop
playback. The test cases left no orphaned import directories. Ten focused
tests passed. The original drop's exact URLs could not be established.

Quality control manually accepted the Inspector units and the editor toolbar
labels in Phase 3.1.1. Phase 3.1.2 groups explicitly selected WSS projects
with selected paths they reference and with selected directories containing
those paths. The Library publishes each project through the existing managed
import transaction. If publication fails, the report identifies the project
and the components left unimported. Partial results name imported wallpapers
alongside the failed sources. Unsupported source detection has its own
diagnostic category. WSS manifest and asset errors retain their specific
messages. All 53 focused tests passed, including the extended import matrix,
file URL drop providers, reopening and applying the managed WSS scene,
localized diagnostics and injected rollback. The development Release app
is at `dist/slime-phase-3.1.2/Wupsy.app`.

Quality control manually accepted the Direct Drop mode, the Inspector units,
the editor button labels, and dragging related WSS project components into
Wupsy together without a misleading failure report. Phases 3.1 through 3.1.2
are complete.

Phase 3.2 adds optional fixed drop intervals to Hanging Thread and Direct Drop.
The interval uses scene seconds. Cycle speed scales formation and retraction,
while detached drops keep the same acceleration regardless of interval or
cycle speed in fixed timing. Scene validation reserves at most eight concurrent
falls per source and 64 per scene. The analytic renderer checks only nearby
events and draws earlier drops using separate local quads. The automatic timing
of existing scenes remains the default.

The synthetic [overlap fixture](Test-Wallpaper/WSS-Slime-Overlapping-Drops-v1/scene.wss.json)
contains both modes, multiple intervals, long falls and an automatic reference.
On Apple M4 Max, 44 fixed-time Metal images matched the previous automatic
renderer byte for byte. All 18 focused final tests passed, including separate
rendered drop areas, deterministic stepping, confirmed presentation in both
preview sizes, transfer and resume. The development Release app for manual
acceptance is at `dist/slime-phase-3.2/Wupsy.app`.

Phase 3.2.1 shows the interval field and minimum interval only with fixed
timing in both Slime modes. Switching to Automatic Cycle retains the
stored interval. Four focused Inspector, localization and animation tests
passed. The development Release app used for manual acceptance is at
`dist/slime-phase-3.2.1/Wupsy.app`.

Quality control manually accepted the fixed interval and the livelier
appearance from overlapping falls, the context-sensitive Inspector and
the unchanged Automatic Cycle. Phases 3.2 and 3.2.1 are complete.
Phase 3.3 follows. 3.3 A to 3.3 D.1 are complete.

### Phase 3.3 planning

Phase 3.3 is split into four tasks, with 3.3 D as a possible addition. Each is
implemented only after the project lead approves it explicitly.

- **3.3 A, deterministic time variation.** Optional variation of the gaps
  between drop events for point sources in both Slime modes. Fixed Drop
  Interval gets a percentage variation, with 0% retaining the current
  timing exactly. Automatic Cycle gets an optional variable idle wait
  without overlapping cycles. Formation, release, retraction, fall
  acceleration, direction, distance, material and drop size stay unchanged.
  The schedule is evaluated from scene time alone, without playback history
  or a history that grows with the scene runtime. Existing minimum intervals
  and the budgets of eight falls per source and 64 per scene hold at maximum
  variation and are not raised. The project lead approved the jittered grid
  model of the analysis report; see the decisions below.
- **3.3 B, drop size variation.** Deterministic variation of the drop size
  per event. Not implemented before 3.3 A is accepted.
- **3.3 C, rectangular start region.** A rectangular start region for direct
  drops. Not implemented before 3.3 B is accepted.
- **3.3 D, rectangular start region for hanging filaments.** Approved on Nov 28,
  see [below](#phase-33-d-rectangular-start-region-for-hanging-filaments-complete).
- **3.4, joint performance measurement.** CPU, GPU and memory measurement of
  the combined 3.3 features. It precedes the next regular intermediate CI run.

Design constraint for all parts: a per-event attribute (time, size, start
position) is a pure function of a persisted layer seed and the event index,
so later parts reuse the event addressing introduced by 3.3 A.

### Phase 3.3 A, deterministic time variation (complete)

Final product decisions of the project lead:

- Events use a seeded, jittered regular grid. Fixed Drop Interval offers
  0…50% variation; Automatic Cycle offers a separate maximum extra wait in
  scene seconds that only lengthens cycles. Both are stored independently and
  0 keeps the previous code path.
- Rejecting invalid combinations stays: validation uses the shortest spacing,
  the budgets of 8 and 64 falls are unchanged, nothing is adjusted silently.
- Event 0 may start before scene time zero; there are no negative indices.
- One shared `variationSeed` per layer serves time now and size and start
  position later, through separate hash streams. The hash is a persisted
  contract in the [Slime contract](docs/effects/SLIME.md).

Deviations from the analysis report: the seed is an editable Inspector field,
shown while the selected timing varies, with the UInt32 range, default 1,
label and exact integer entry of the other native seeds. Duplicating copies it
exactly, and no action assigns a new seed. When 3.3 B or C add variations, the
seed must also be visible while only those are active. Up to eleven indices
are inspected per source and frame (the report estimated nine). Performance
has not been measured; that remains Phase 3.4.

Checks on Nov 28: 156 targeted Slime, preview transfer, frame step,
localization, codec and numeric input tests passed. A temporary comparison
against commit `0ce20b4` gave byte-identical results for 96 Metal images of the
eight earlier Slime fixtures and 24 frame sweeps. The synthetic
[time variation fixture](Test-Wallpaper/WSS-Slime-Time-Variation-v1/scene.wss.json)
and the development Release app under `dist/slime-phase-3.3A/` were used for
manual acceptance. The 156 tests include a Metal check that equal seeds give
equal pixels and a changed seed does not. Formatting lint, `git diff --check`,
the arm64 Release build of version 0.8.0 (4), bundle verification and the
ad-hoc signature check passed. The complete test suite and GitHub CI were not
run.

Quality control manually accepted the deterministic time variation, both
timings and the numeric seed on Nov 28, without further corrections. Phase
3.3 A is complete.

### Phase 3.3 B, deterministic size variation (complete)

Implemented on `41d0d37`. Contract:
[size variation](docs/effects/SLIME.md#size-variation). Time model, spatial
semantics and the budgets of 8 and 64 falls are unchanged. With 0% variation the
previous behavior is retained completely.

Quality control manually accepted the deterministic size variation and the
actual size range in the Inspector on Nov 28.

Confirmed product decisions of the project lead (Nov 28):

1. Actual diameters may leave the nominal 9.5…38 px range, provided the whole
   resulting range is technically safe. Nothing is clamped or altered. The range
   is 4.75…57 px; the analytic geometry and per-frame render bounds follow it,
   and tests cover both extremes in both modes, including Metal rendering.
2. With a short fall distance, one common and possibly slightly shorter
   filament length for all events is accepted. Size variation causes no filament
   length variation. A test compares the filament between seeds.
3. The automatic period may be extended where the longest fall would otherwise
   be cut off. The limit is relative: below 1.8% of the full cycle. This
   replaces the earlier wording of less than 0.2 s, which holds at cycle speed 1
   but not for slow cycles, since the extension scales with 1/speed. A
   calculation over a replica of the period formula (pad sizes, filament length
   and tilt, drop size, variation, fall distance) found at most 1.77% for
   Hanging Thread (0.124 s at speed 1) and 1.62% for Direct Drop (0.039 s). It
   is not part of the test suite. A test checks that no fall is cut off; it
   fails without the extension. An automatic source keeps one event per period.

Checks on Nov 28: 168 targeted Slime, preview transfer, frame step,
localization, codec, duplication and numeric input tests passed with strict
Metal presentation. A temporary comparison against `41d0d37` of the nine earlier
Slime fixtures (Metal images and analytic frame sweeps) was byte-identical. The
synthetic [size variation fixture](Test-Wallpaper/WSS-Slime-Size-Variation-v1/scene.wss.json)
and the Release app under `dist/slime-phase-3.3B/` were used for manual
acceptance. Formatting lint, `git diff --check`, the arm64 Release build of
version 0.8.0 (4), bundle verification and the ad-hoc signature check passed.
The complete test suite and GitHub CI were not run. Performance remains Phase
3.4.

### Phase 3.3 C, rectangular spawn region (complete)

Implemented on `40ba335`. Contract:
[spawn region](docs/effects/SLIME.md#spawn-region). Time model, budgets of 8 and
64 falls and the renderer architecture are unchanged. Point is the default.

The pre-implementation check found that the attachment pad is always drawn, so
changing start positions would have made it jump. Canvas editing needed no
larger rework. Confirmed product decisions of the project lead (Nov 28):

1. In rectangle mode each event has its own pad at its seeded start position.
   It fades in gently and out after the release: no position jumps, abrupt
   transitions or permanently remaining pads. Overlapping events keep their own
   positions. The point source is unchanged.
2. In rectangle mode the canvas handles edit position, size and rotation of the
   region. Pad size is set only in the inspector. Pad and region rotate
   together; the scene fall direction is independent. Resizing the region
   changes neither pad size nor drop size.

Quality control accepted the rectangular start region functionally on Nov 28;
it behaves and looks as intended in the manual test so far. Broader practical
use follows when real wallpapers are built.

Accepted implementation choices: region size 4…8192 px, default 120 × 24;
pad fade 0.25 / 0.5 animation seconds; corner handles resize width and height
freely; the region outline is dashed.

Known limitations, accepted for now without follow-up work: single frames at
scene time zero (thumbnails, static frames) can show nothing for a rectangle source; a region only a few pixels high is
hard to grab for moving at low zoom (the anchor fields still work).

Checks on Nov 28: 333 targeted tests (Slime, preview transfer, frame step,
localization, codec, duplication, numeric input, canvas and transform filters)
passed with strict Metal presentation. A temporary comparison against `40ba335`
of the ten earlier Slime fixtures (120 Metal images and analytic frame sweeps)
was byte-identical. The synthetic
[spawn region fixture](Test-Wallpaper/WSS-Slime-Spawn-Region-v1/scene.wss.json)
and the Release app under `dist/slime-phase-3.3C/` were used for manual
acceptance. Formatting lint, `git diff --check`, the arm64 Release build of
version 0.8.0 (4), bundle verification and the ad-hoc signature check passed.
The complete test suite and GitHub CI were not run. Canvas dragging was tested
through the gesture and document code, not by hand. Performance remains Phase
3.4.

### Phase 3.3 D, rectangular start region for hanging filaments (complete)

Implemented on `b2500f4`. Quality control accepted it manually on
Nov 28: the regions work and look as expected, including the fade of the pad over
0.5 animation seconds after the filament has fully retracted. The known 3.3 C
limitations stay accepted for now. The acceptance found the preview issue handled
in [3.3 D.1](#phase-33-d1-black-image-on-resume-complete).
Contract: [spawn region](docs/effects/SLIME.md#spawn-region), including the
[lifetime of an event](docs/effects/SLIME.md#lifetime-of-an-event).

The pre-implementation check found that time model, minimum intervals, renderer
architecture and the budgets of 8 and 64 falls can stay unchanged. Positions
use the existing `SLPX`/`SLPY` streams and seed; there are no new fields.

Product decision of the project lead (Nov 28): a rectangle that a hanging layer
had stored without effect now takes effect. Slime has only been in internal
development builds, so the visible change of such test wallpapers is accepted,
with no compatibility field, migration or special case. Point sources and
Direct Drop rectangles are unchanged. Layer 11 of the 3.3 C fixture is such a
case and now spawns in its region.

Accepted implementation choice: the pad and the resting stub fade over 0.5
animation seconds after the retraction completes (4.72 s). Per source at most one filament grows or retracts and at most two pads are visible;
per scene at most 16 and 32.

Known limitations of 3.3 C remain and apply to both modes: single frames at
scene time zero can show nothing for a rectangle source, and very flat regions
are hard to grab at low zoom.

Checks on Nov 28: 372 targeted tests (Slime, preview transfer, frame step,
localization, codec, duplication, numeric input, canvas and transform filters)
passed with strict Metal presentation. A temporary comparison against `b2500f4`
of all earlier Slime fixtures, leaving out the one deliberately changed layer
above, was byte-identical in 132 Metal images and the analytic frame sweeps. The synthetic
[hanging region fixture](Test-Wallpaper/WSS-Slime-Hanging-Region-v1/scene.wss.json)
and the Release app under `dist/slime-phase-3.3D/` were used for manual
acceptance.
The complete test suite and GitHub CI were not run. Performance remains Phase
3.4.

### Phase 3.3 D.1, black image on resume (complete)

Finding of the 3.3 D acceptance: resuming the paused editor Live Preview showed a
short black image before playback continued correctly.

Reproduced by sampling our own preview window through the window server: for
about 25 to 50 ms after Play the preview area showed what lies behind it, black
in the enlarged preview and the window background in the normal one. Seen with
Slime point and rectangle sources, Starfield and Music Notes; the same code path
serves Fog and Storm. `b2500f4` shows the same, so this predates 3.3 D.

Cause: resuming after continuous playback renews the player and its MTKView (a
deliberate workaround for stalled MetalKit timers). The old view was released and
removed before the new one had presented a frame.

Correction: the stopped view stays below the new one until the new player reports
a presentation, see
[preview architecture](docs/ARCHITECTURE.md#workspace-gestures-and-close).
Player renewal, playhead handling and pause behavior are unchanged. Temporarily
one extra view with its drawables exists. Replacements during a window transfer
are unchanged.

Quality control accepted the correction manually on Nov 28: the black image no
longer appears on resume. The protection against preview stalls is kept.

Checks on Nov 28: `WSSPreviewResumeImageTests` samples both preview sizes,
repeated resumes, frame steps and resume after paused window transfers. Its
version without the final transfer cases failed in all 12 resumes on `b2500f4`
and passes with the correction, which reproduces the finding and shows the fix.
`WSSPreviewResumeHandoverTests` covers the single
covered view, its removal and the playhead. One Starfield assertion that required
immediate removal of the old view now allows it until presentation. 430 targeted
preview, effect, readiness and pause tests passed with strict Metal presentation.
The final transfer cases of the image test were added after that selection; they
passed in a following run of the two resume test classes.

Open observation: the first run of the three Starfield authoring tests after the
assertion change reported one failure whose message was not captured. 13 repeats
of these tests and the following full selection passed without failure. The cause
of that single failure is unknown and was not investigated further.

The complete test suite and GitHub CI have not been run. The Release app used for
acceptance is under `dist/slime-phase-3.3D.1/`.

### Phase 3.4, performance measurement (complete)

Measured on `b0f2524` on Nov 28 (Mac Studio M4 Max, macOS 27.2.1, ARM64
Release, 30 FPS). Full conditions, scenes, tables and limits are in the German
[Slime performance report](docs/SLIME-PERFORMANCE.md). It is the reference for
later performance comparisons (Phases 4 to 7). No product code changed.

- All 24 animated synthetic scenes held 30 presented FPS at the internal render
  sizes of 2560 × 1440 (desktop, on a 3840 × 2160 display) and 640 × 360 (editor
  preview surface), including near the limits of 16 layers, 8 falls per source
  and 64 per scene. The 25th scene is static and draws no frames.
- Desktop, Release app: complex scene about 3.6% of one core, 0.14 ms CPU
  encoding and 0.25 ms GPU time per frame; worst limit scene 3.8%, 0.25 ms and
  0.28 ms. The same 30 FPS loop without visible Slime: 3.4%, 0.09 ms, 0.24 ms.
- Spawn region size had no measurable effect; variation calculations are not
  measurable in frame times. Paused playback submitted nothing. A 20-minute run
  showed constant Metal memory and a footprint drift no larger than in a control
  run without Slime pixels.
- The project lead accepted the results on Nov 28: no Slime optimization.

Scenes come from
`scripts/generate-wss-slime-performance-fixtures.py`. Preview, offscreen and
long-run values used a temporary test harness that is not part of the
repository. Raw data, harness, original tools and scenes are kept locally under
`dist/slime-phase-3.4/` and in a backup outside the repository on the
measurement Mac; neither is versioned. The full test suite and GitHub CI were
not run.

Phase 3.4.1 corrected the offscreen table of the report (two delta columns and
the 640 × 360 column used a different statistic than the 2560 × 1440 column;
recalculated from the raw data, no new measurement) and added
`scripts/benchmark-slime.py` with the profiles quick (about 2 min), compare
(about 13 min) and full (about 26 min), see
[short benchmarks](docs/BENCHMARKS.md). No product code changed.

The project lead accepted Phases 3.4 and 3.4.1 on Nov 28, including these
limits:

- The data shows no Slime-related need for optimization on the tested hardware.
- The reusable benchmarks measure the desktop only.
- The profile durations are estimates. No profile has been run in full.
- A short function check (4 measurements) included an interruption and a resume.
- The comparison function has only been checked with a series against itself.

The next development phase is Phase 4, surfaces and Bézier paths.

## Editor: rejected numeric input

General editor fix after Phase 3.4.1, based on ecb07d8. It is not part of the
Slime phase, and Phase 4 is unchanged. Complete: on 2026-11-29 the project lead
had manually tested every version, including mouse delete and duplicate,
accepted the whole fix and released it for the development branch.

Summary of the accepted result:

- Closing and Revert to Saved work with invalid input.
- Save and Save As are refused with an understandable notice.
- Unwanted alert sounds on those actions and on blocked actions are gone.
- Invalid input can no longer be lost unnoticed.
- Layer and effect selection stay consistent with the inspector.
- Resource actions check before they open a file panel.
- While input is invalid, every document-changing action is refused.
- Mouse delete and duplicate work while a text field holds a valid value.
- Ordinary text editing and the Undo/Redo semantics are kept.
- German and English localization is a binding general rule, see
  [User-facing text and localization](#user-facing-text-and-localization).

Test history (targeted local runs, in order of the versions):

| Version | Result |
|---|---|
| Closing and reverting | 506 tests, no failure |
| Alert sound and saving | 687 tests, 1 widget timeout |
| Consistent handling | 930 tests, 925 passed, 4 skipped, 1 widget timeout |
| Complete lock | 901 tests, 6 skipped, no failure |
| Mouse delete and duplicate | 129 tests, no failure |

Binding rule. While the editor holds at least one invalid input, the document
does not change. The only exceptions are correcting that input, ordinary text
editing inside its field, and discarding changes through the confirmed close
and Revert to Saved actions. Display and diagnostic functions stay available:
playback, frame stepping, preview size, scrolling, window and interface size.
New editor controls and model writes must respect this: write the model only
through the paths that call `permitsDocumentChange()`, and make tool activation
call it.

Cause. Every numeric editor field is a `WSSParameterTextField`. Its
`textShouldEndEditing` refuses to resign while the draft is invalid, so
`makeFirstResponder(nil)` and therefore `WSSEditorDocument.finishEditing()`
return false. Window close and Revert to Saved used that result as a hard
precondition and did nothing. Quit and the restore-from-backup editor close
shared the same precondition. A draft over an unchanged model also left Revert
disabled, because only the model counted as a change.

Correction, in the shared path. Validation rules, the red hint and the refusal
to save are unchanged.

- Closing with a rejected draft (close button, Cmd+W, quit, restore) shows one
  warning with Cancel and Close Without Saving. Return and Escape cancel.
  Cancel keeps the draft, the hint, the focus and all other changes. The dialog
  for valid unsaved changes is unchanged.
- Revert to Saved discards the focused draft and then restores the saved
  version as one undoable step. It had no confirmation and none was added. It is
  now also enabled while only a draft exists.
- A rejected document is not interaction locked while its warning is open,
  because disabling the field would end the draft.
- The restore-from-backup close now commits valid drafts before it locks the
  editors. Previously a lock could swallow such a commit.

Rework after the first manual acceptance. Closing and Revert to Saved worked,
but still sounded the macOS alert, and Save As wrote a copy.

- Alert sound, cause: `NSTextField.textShouldEndEditing` calls `NSBeep` whenever
  the delegate refuses. The first correction still asked the rejected field to
  resign (close, revert) or removed it with its draft (Close Without Saving).
  Saving and discarding now validate with `finishInputInteractions()`, which
  commits through the field's coordinator and never asks a rejected field to
  resign. A draft is dropped before its window or document closes.
- Save As, cause: the Slime, fog and music notes inspectors are disabled while a
  save or a sheet is active. Disabling ended the field editor without validation,
  so the later check passed and the copy held the last valid values. Both save
  actions now check before the name request and before any lock or write, and a
  field with an active draft is no longer disabled. The same loss could drop a
  valid unconfirmed value from the copy.
- Save and Save As stay enabled and show "Cannot Save" with an OK button for a
  rejected draft. Save is now also enabled while only a draft exists.

Tests: `WSSEditorInvalidInputTests` uses the real editor window, field editor,
alert sheets and close paths, with fields of the image, ripple, Starfield, fog,
Slime, music notes and rain inspectors. It checks that no file or library entry
changes, and counts refused resignations, which are what AppKit makes audible.
The sound itself is not covered by an automated test. A one-off run under lldb
with a breakpoint on `NSBeep` recorded no call for close, Cancel, Close Without
Saving, Revert, Save and Save As; the previous code hit it for each close and
revert path. Audible acceptance is manual. Editor, draft, Save As, maintenance,
localization and authoring suites ran with the change.

Analysis of the remaining actions (before the third change). Every alert came
from the same refusal to resign. Most actions were blocked and kept the draft.
Defects found:

- Collapsing the ripple "Advanced settings" removed the field, dropped the
  rejected draft and lifted the refusal to save.
- A refused click on another layer or effect moved the list highlight while the
  inspector kept the old one.
- Adding or replacing an image opened the file panel and then failed with a
  message about a changed target layer.

The seven alerts found in 200 tests of 20 candidate suites were expected:
`WSSEditorInputFocusTests` (three, deliberate focus refusals) and
`LibraryCollectionResponderTests` (four, keys without a receiver). Other test
suites were not examined for sounds. That examination is closed.

Decisions of the project lead: implement all four recommendations. Keep the
standard alert for Tab and for clicking another input field. Keep playback,
frame stepping, preview size, scrolling and window and interface size working.
Report unclear cases instead of defining new behaviour.

Correction:

- `finishEditing()` validates first and never asks a rejected field to resign, so
  every blocked document action is quiet and keeps the focus. A refusal
  publishes, which brings list, picker and toggle displays back to the model.
- The editor window checks the input on mouse down over the layer list and the
  canvas, which would otherwise take the focus before any validation.
- `WSSInputDisclosureGroup` stays open while one of its fields holds a rejected
  draft. Use it for every collapsible section with numeric fields.
- The Slime mode, timing and spawn region pickers remove fields and are now
  refused as well. Other choices that remove fields were already guarded.
- Image and mask actions check before any file panel or resource operation and
  show "Action Not Possible".

Tests: `WSSEditorInvalidInputTests` additionally covers the blocked actions, the
list highlight, the disclosure section through accessibility, the Slime pickers,
image and mask actions and ordinary text editing. A run of the new tests under
lldb recorded a single `NSBeep` call, the one a test provokes on purpose. Mouse
clicks on the disclosure triangle and audible behaviour are manual checks.

Complete lock, decision of the project lead: the controls that still changed the
document (sliders, color wells and pickers, switches, further menus and brush
activation) are refused as well.

- One check, `permitsDocumentChange()`, guards the three places that write the
  model (`mutate`, parameter changes, fog drift) before an undo step is
  registered, and the activation of the mask and direction brushes. A refusal is
  quiet, shows the hint of an unconfirmed draft, keeps the focus and publishes so
  that controls show the model again.
- The check commits nothing, so the correction itself passes. A value that is in
  range but refused by the model stays rejected until it is edited.
- Brush diameter and opacity are tool settings and stay adjustable.

Tests: a sweep operates every slider, switch, menu, radio button, button and
color well of every inspector through accessibility with a rejected draft, and
checks model, selection, undo, displayed values, focus and the refusal to save.
A second test repeats a change after the correction. The directly affected
editor and authoring suites ran: 901 tests, 6 opt-in skips, no failure. Dragging
sliders with the mouse and the native color panel are manual checks.

`WidgetWindowLifecycleTests.testSessionResignDiscardsRestorationAndMaintenanceShutdownStaysWriteFree`
timed out waiting for a window miniaturize notification in two larger runs
during this fix. Its suite passed all eight tests when repeated alone both
times. It was not investigated.

Open cases (not changed):

- Cmd+D in a text field sounds the alert with valid and invalid input alike.
  Cmd+D and document delete commands stay inactive during text editing.
- Numeric fields have no text undo; Cmd+Z is the document command.
- A never saved wallpaper has no saved version, so Revert to Saved and Save As
  stay unavailable.

Mouse delete and duplicate. The trash button and the layer context menu were disabled while any text field had
the focus, also with valid input. Both are explicit mouse actions and now use
`performFromControl`: a valid value is committed first (its own undo step), then
the action runs, so a duplicate carries the new value. An invalid value refuses
the action quietly as before. Keyboard commands are unchanged: Cmd+D and the
delete keys stay with text editing, as does Edit > Delete. Tests use the real
trash button, the real context menu, undo and redo, an effect deletion and the
keyboard commands. Editor groups for editing, effects, structure, duplication,
focus, presentation and invalid input ran: 129 tests, no failure.

Known limitation: a name typed into the Starfield or Storm name field and not yet
confirmed is not applied by these actions; it takes effect only through its own
confirmation. This was concluded from the code and has not been verified in
practice.

## Performance measurement rules

Binding for all agents and contributors:

- Prefer short, targeted measurements.
- Limit the duration before starting.
- Agree long measurements first: more than 30 minutes needs the project lead's
  explicit prior approval.
- Reuse the existing reference scenes and measurement scripts.
- Do not repeat extensive series in full after every small change.
- Measurement processes must not depend on an AI conversation staying active.

## Open performance observations

Noted for possible separate investigation; none has been investigated or fixed:

- A running 30 FPS frame loop uses about 212 MiB more physical footprint than a
  static scene (about 315 against 103 MiB on the desktop), also without visible
  Slime. Cause unknown.
- During pause the physical footprint drops sharply (about 315 to 121 MiB) while
  Metal allocation stays largely unchanged (49.9 MiB).
- The diagnosis label `sceneShader` reports “WSS clouds v1” for pure Slime
  scenes.

## GitHub CI strategy

Decision of the project lead, which replaces the earlier open question:

- The existing GitHub workflows stay manually triggered (`workflow_dispatch`).
  Their files are not changed by this decision.
- There are no automatic CI runs on each push.
- Targeted local checks remain mandatory after each implementation.
- Additional manual CI runs are planned after larger completed development
  phases and after relevant technical changes.
- A complete CI run remains mandatory before every release.
- Development agents never start, monitor or wait for GitHub CI runs on
  their own. The project lead triggers them.
- The next regular intermediate CI run takes place after Phase 3.3 is
  complete, including the joint performance measurement of Phase 3.4.

### CI intermediate run on ecb07d8

The manually triggered run on `ecb07d84d822f32d933ee3f3ca9e6ca46714e73f`
(macOS 26.7.2, arm64, Swift 6.3.3) failed: 1,698 tests, 1,676 passed, 15
skipped, 7 failed, none unexpected. Format check, Release and debug builds, app
verification and DMG creation succeeded. The full analysis, in German, is the
[CI failure analysis](docs/analysis/CI-Analyse-ecb07d8.md).

**Common cause.** The runner uses an `Apple Paravirtual device` that confirms no
on-screen Metal presentation. Both test groups assumed a confirmation. A physical
Mac confirms it. Neither Phase 3.3 D.1 nor the A1 product change is the cause.

- Six tests in `WSSPreviewFrameStepTests` required silence 500 ms after
  restoring a paused preview. Without confirmation the player draws the paused
  frame up to three times, about 380 ms apart, so the third draw arrived later.
- `testDesktopOcclusionReachesFrozenPlayerAfterTransitionAndReload` required the
  transition still to be gone. The still stays until a frame is confirmed. The
  occlusion assertions of that test passed in CI.

**Local reproduction** (macOS 27.2.1, Swift 6.4.2) on a copy of `ecb07d8`: all 7
passed unchanged and with strict presentation, and all 7 failed at the same
assertions with simulated missing confirmation. Six values matched CI exactly.
The hanging region test showed 3 instead of 2 draws, CI 2 instead of 1. The cause
of this difference is not established; an unavailable drawable or a late first
attempt are guesses.

**Decisions of the project lead** (Nov 29): product behavior stays unchanged,
including the bounded retries, the unchanged scene time, the retained still,
3.3 D.1 and A1. Only the tests are corrected, plus one read-only property.

**Corrections.**

- `WSSStaticPlayer.isEditorFrameSettled` is true when no editor draw is
  scheduled, waiting for a slot or awaiting presentation, and both GPU slots are
  free. It takes the two semaphore slots without waiting and returns them at once;
  only the main actor takes slots. Draw scheduling and rendering are unchanged.
  A request that used up its three attempts counts as settled although it stays
  pending, and a later surface or size change can revive it. A plain AppKit
  redraw that is requested but not yet encoded is not visible to the property.
- The six frame-step tests wait for this state with a bounded timeout, require
  one to three completed draws, then keep the 420 ms silence, scene time and
  resume checks.
- The transition test counts confirmed presentations through the existing
  performance collector. With a confirmation, or in strict mode, only the player
  view may remain. Without one, the only other view allowed is the visible still
  directly below the player. The occlusion checks always run.

**Verification** on the physical Mac: the 7 tests passed normally, with
`WUPSY_REQUIRE_METAL_PRESENTATION=1`, and with missing confirmation simulated in
a temporary copy (once with no editor callback, once with zero timestamps; all
other presentation timestamps zero in both). Negative controls in that copy
failed as intended: a still that is never removed, an unexpected extra view, and
endless redraws. 51 tests of the frame-step, preview resume, desktop transition,
renderer readiness and Starfield authoring classes passed normally (1 skipped, it
needs strict presentation) and strictly (none skipped). Format and diff checks
passed. The full suite was not run.

**Remaining limits.** CI cannot check that the still is removed after a
presented frame, or that a paused frame is confirmed. Other presentation checks
are skipped or relaxed there too. Run the affected classes with
`WUPSY_REQUIRE_METAL_PRESENTATION=1` on a physical Mac to cover them. Whether
the corrections pass in CI is unknown until the project lead triggers a run.

**Acceptance.** The project lead accepted the corrections on Nov 29, based on the
test results and the three negative controls (still never removed, unexpected
extra view, endless redraws), without further manual testing or a Release build.
A final review of `isEditorFrameSettled` found no blocking wait, every acquired
slot returned on all paths including a partial acquisition, and no lasting change
of render state. The next GitHub CI run is still pending.

### CI intermediate run on 2563af6

The manually triggered run on `2563af61edd1c43434cbf6284e2f97f893e17eda` failed:
1,723 test cases, 15 skipped, two failed cases with four failed assertions. The
seven tests corrected before passed, as did format check, Release and debug
builds, localization check and DMG creation. Analyses, in German:
[both failures](docs/analysis/CI-Analyse-2563af6.md) and
[failure A under macOS 26](docs/analysis/CI-Analyse-FehlerA-macOS26.md).

**Failure A, `testControlsWorkAfterTheDraftIsCorrected`** (Ripple, Rain,
CursorTrail). A faulty test assumption, proven by logging in the macOS 26 VM. The
test sent two decrements directly one after the other. Under macOS 26 the second
one still started from the slider value shown before the first and set the same
target again, so increment and decrements cancelled out on these continuous
sliders. Correction of the draft, document lock and single actions worked.

**Failure B, `testSlots…BoundedRetries`** (8 instead of 7). A faulty test
assumption: the third permitted draw attempt came after the fixed 200 ms wait.
Slowing the retries reproduced the CI message exactly.

**Corrections** (tests only, no product change):

- A: checks that no rejected draft and no hint remain, performs one action per
  effect (increment, or decrement at the maximum), waits within a bound for the
  document change and reports effect, control, class and values. Returned flags
  of accessibility actions are not used as evidence.
- B: waits for `isEditorFrameSettled` instead of 200 ms and 160 ms, and flushes
  pending redraws and waits for the settled state instead of 140 ms. The limit of
  three attempts and the 130 ms silence check are unchanged. The attempts without
  a drawable are now limited to three as well.

**Stronger document lock test.** The sweep
`testNoControlChangesTheDocumentWhileADraftIsRejected` had the same flaw: it
checked only after all three actions, so unwanted changes could cancel out. It now
checks after every single action. After cancelling the draft it repeats the
actions with valid input: every switch, color well and slider direction (except an
increment at the maximum) must change the document, and buttons, menus and radio
buttons must do so at least once per kind. Each change is undone. The test takes
about 2.5 minutes.

**Verification** (Nov 29), classes `WSSEditorInvalidInputTests` and
`WSSPreviewFrameStepTests`:

- Mac Studio: 39 passed normally; the 14 frame-step tests passed with strict
  presentation.
- macOS 26 VM: 39 passed.
- Counter-proofs in temporary copies: an ineffective draft lock fails the sweep
  (Mac, all inspectors: 132 failures; VM, limited to Ripple, Rain and CursorTrail:
  49), including their sliders. Retries slowed to 120 ms (Mac and VM) and 300 ms
  (Mac) pass B. Retries that never end fail B.

The full suite was not run. Whether the corrections pass on GitHub CI is unknown
until the project lead triggers a run.

### macOS 26 test VM

A UTM virtual machine on the Mac Studio runs targeted tests under macOS 26.

- Access: SSH alias `wupsy-vm`. Keys, passwords and the SSH configuration stay
  outside the repository.
- Separate working copy `~/WupsyVM/Wupsy`, with logs in `~/WupsyVM/logs`. The
  host repository is only read.
- Check the environment before a run: `sw_vers`, `xcodebuild -version`,
  `swift --version`. On Nov 29: macOS 26.6.2, Xcode 26.6, Swift 6.3.3.
- Synchronize the state under test from the repository root and compare the
  checksums; both outputs must match:

  ```bash
  git ls-files -z | rsync -a --checksum --from0 --files-from=- ./ wupsy-vm:WupsyVM/Wupsy/
  git ls-files -z | xargs -0 shasum | shasum
  git ls-files -z | ssh wupsy-vm 'cd ~/WupsyVM/Wupsy && xargs -0 shasum | shasum'
  ```

  Only files known to Git are copied: add a new file to the index first. Files
  deleted or renamed in the repository stay in the copy until removed there.
- In `~/WupsyVM/Wupsy`: `swift build --build-tests --build-system swiftbuild
  --jobs 4`, then `swift test --skip-build --build-system swiftbuild --filter …`.
- Graphical AppKit, SwiftUI and Metal tests run directly over SSH while the user
  is logged in and the screen unlocked. A run in the Aqua session gave the same
  results.
- The virtual GPU confirms no on-screen Metal presentation, as on GitHub CI.
- Only the project lead starts and shuts down the VM.
- Both software departments may use it, but never the same working copy at the
  same time.

**Workflow.** For CI failures or relevant macOS compatibility problems, use the
VM for targeted reproduction and verification before another complete GitHub CI
run. The VM complements the physical Mac and GitHub CI and replaces neither; the
final complete CI run stays mandatory.

**Acceptance.** The project lead accepted the corrections for both failures on
Nov 29, based on the report and the verification on the Mac Studio and in the VM,
without manual product testing. The next GitHub CI run is pending.

**Open technical points**, documented only, nothing implemented:

- Synchronizing the VM working copy can leave files behind that were deleted in
  the repository. A reliable synchronization including deletions is to be
  examined separately.
- The longer document lock test reduces the time left within the 60-minute limit
  of the GitHub CI job. The job on `2563af6` took about 50 minutes; the sweep took
  59 seconds there and now takes about 2.5 minutes on the Mac Studio and the VM.

### Inspector units

Use scene-image pixels for distances and sizes, seconds for time, degrees for
angles, pixels per second for linear speed, and particles per second for
emission rates. Use percentages for normalized intensity and opacity where
meaningful, and percentages or clearly labeled factors for scaling. Keep
dimensionless factors, seeds and mathematical parameters in units that
describe their actual meaning. Local, scene and viewport coordinates must be
labeled according to the actual calculation. The
[Inspector units inventory](docs/INSPECTOR-UNITS.md) records where labels,
display conversions or changes to the effect model would be needed.

## Findings from the independent analysis

Identifiers refer to the [analysis report](docs/analysis/Wupsy-Analysebericht-0.8.0.md).
Only A1 and A2 are confirmed code defects. Both are corrected and manually
accepted.

Completed:

- A1: stopping the transition-window observation also removed the desktop
  window's occlusion observer. Corrected and accepted, user impact unconfirmed,
  see [desktop occlusion observer](#desktop-occlusion-observer-finding-a1).
- A2: single HTML import copied the parent folder. Corrected and accepted, see
  [web wallpaper import](#web-wallpaper-import-finding-a2-a21).

Open investigations: B3 (macOS 14/15 unverified), B7 (GIF size limits), C1
(concurrent video cache export), C2 (GPU counter on a stalled command buffer),
C3 (decode cost of very large images).

Known limitations: B1 (web wallpaper scripts and network access, documented in
SECURITY.md), C4 (the Starfield color picker issue below).

Optional improvements: B2 (guard the private WebView key), B5 (widget timer
rate), B6 (window update observers), the test and style notes in section D.

Undecided: B4. The GitHub CI strategy is decided, see
[GitHub CI strategy](#github-ci-strategy).

## Future optional improvements

### Web wallpaper thumbnails

Observed during A2 manual acceptance: imported HTML/HTM wallpapers have no
regular preview image in the Library. Documented only; no investigation or
implementation has started. To investigate later:

- static previews for single HTML/HTM wallpapers and complete web projects;
- public WebKit snapshot APIs;
- integration with the existing preview and cache architecture;
- bounded load and wait times;
- no additional permanently running WebViews;
- compliance with the existing security requirements;
- a sensible fallback when preview creation fails;
- support for already imported web wallpapers.

### Seed reroll button

An optional button that generates a new seed, for all native effects with a
numeric seed, designed uniformly. Manual number entry stays available. Not part
of Phase 3.3 A and not implemented.

Phases 3.3 C, 3.3 D, 3.3 D.1 and 3.4 are complete. Phase 4 follows after
explicit approval. The GitHub CI strategy is decided, see [GitHub CI strategy](#github-ci-strategy).

## Known limitations

- **Unconfirmed Starfield and Storm names.** Mouse delete and duplicate do not
  apply a name that is typed but not yet confirmed. Concluded from the code, not
  verified in practice. See
  [rejected numeric input](#editor-rejected-numeric-input).

- **Intermittent Starfield color picker delivery.** The macOS color panel can
  show a new selection while the editor preview retains the previous color.
  In the Nov 20 GUI trace (`wupsy-color-panel-trace(1).log`, 15:13:57–15:14:06),
  the panel continued to emit color-change notifications without invoking
  either Starfield color binding setter. The preview continued rendering
  other scene revisions. Window and focus changes and shooting-star toggles
  are possible triggers. None has been confirmed, and the exact cause is unknown.
