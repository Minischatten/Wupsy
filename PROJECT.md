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

Nur die für den aktuellen Auftrag erforderlichen Dokumente lesen.
Zusätzliche Dokumentation ausschließlich bei konkretem Bedarf.
Nicht vorsorglich alle Effektverträge laden.

This guide is a documentation entry point; it is not automatically loaded by Codex.
For an effect task, use the index, then open only the relevant effect contract.
Follow its shared/specialist links when the task requires that detail.
Documents under `docs/history/`, `docs/analysis/` and release records are
historical and are not current technical rules.

## Repository map

- `Sources/Wupsy`: app UI, library, native document/renderer, editor and lifecycle.
- `Sources/CArchive`: ABI declarations for system libarchive.
- `Tests`: isolated unit, filesystem, renderer, editor and recovery checks.
- `Test-Wallpaper`: synthetic fixtures and their parameter/rights descriptions.
- `scripts`: formatting, build/packaging and deterministic fixture generation.
- `docs`: architecture, editor, effects, guides, releases, analyses and history.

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

- Product, usage and content: [README](README.md), [scene support](SCENE-SUPPORT.md).
- One effect/layer: [effect index](WSS-EFFECTS.md).
- Image-effect coordinates/stacks: [shared contracts](docs/effects/COMMON.md).
- JSON, assets, validation and codec: [scene format](WSS-SCENE-FORMAT.md).
- Editor workflows and input behavior: [editor](docs/EDITOR.md),
  [Editor (Deutsch)](docs/EDITOR.de.md).
- User guide for Music Notes: [English](docs/anleitungen/MUSIC-NOTES.md),
  [Deutsch](docs/anleitungen/MUSIKNOTEN.md).
- User guide for Slime (unreleased feature):
  [English](docs/anleitungen/SLIME.md), [Deutsch](docs/anleitungen/SCHLEIM.md).
- Ownership, save/preview, lifecycle, pause, import, settings and performance
  diagnostics: [architecture](docs/ARCHITECTURE.md).
- Inspector units inventory: [Inspector units](docs/INSPECTOR-UNITS.md).
- Backup and restore: [backup format](BACKUP-FORMAT.md),
  [restore transaction](RESTORE-TRANSACTION.md).
- Development, test commands and macOS 26 VM: [contributing](CONTRIBUTING.md).
- Performance: [short benchmarks](docs/BENCHMARKS.md),
  [Slime measurements](docs/SLIME-PERFORMANCE.md),
  [diagnostics overhead](docs/DIAGNOSTICS-PERFORMANCE.md).
- Metal presentation behavior and presentation tests:
  [Metal presentation](docs/METAL-PRESENTATION.md),
  [analysis (German)](docs/analysis/Metal-Praesentationsanalyse.md),
  [desktop pause analysis (German)](docs/analysis/Desktop-Pause-Analyse.md).
- Library reorder checklist: [reorder QA](docs/LIBRARY-REORDER-QA.md).
- Packaging, signing and GitHub releases: [distribution](DISTRIBUTION.md).
- Widget packages: [widgets](WIDGETS.md).
- Security reporting: [security](SECURITY.md).
- Attribution/history: [third-party notices](THIRD-PARTY-NOTICES.md).
- Branding rights: [Deutsch](BRANDING.md), [English](BRANDING.en.md).
- Release texts: [docs/releases](docs/releases);
  [0.8.0 release record](docs/releases/0.8.0-RECORD.md).
- Independent analysis (German, snapshot of `7943738`):
  [report](docs/analysis/Wupsy-Analysebericht-0.8.0.md),
  [follow-up](docs/analysis/Wupsy-Analysebericht-0.8.0-Nachtrag.md).
- CI failure analyses (German):
  [ecb07d8](docs/analysis/CI-Analyse-ecb07d8.md),
  [2563af6](docs/analysis/CI-Analyse-2563af6.md),
  [failure A on macOS 26](docs/analysis/CI-Analyse-FehlerA-macOS26.md),
  [c75e159](docs/analysis/CI-Analyse-c75e159.md),
  [0c86ac3](docs/analysis/CI-Analyse-0c86ac3.md) (runtime and time limit).
- Development history: [Slime](docs/history/SLIME-DEVELOPMENT.md),
  [editor input validation](docs/history/EDITOR-INPUT-VALIDATION.md),
  [image replacement acceptance](docs/history/EDITOR-IMAGE-REPLACEMENT.md).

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
version. Update both feature descriptions when the release changes the
features covered by the website. After the FTP upload, have quality
control verify the public site in both languages before closing the release.

A complete GitHub CI run is mandatory before every release. The release
procedure is in [distribution](DISTRIBUTION.md#github-releases).

## Testing and GitHub CI

- Run targeted local tests and checks after each implementation, not repeated
  full runs. Report skipped checks. See [contributing](CONTRIBUTING.md).
- The CI test step uses the optimized debug build
  `-Xswiftc -O -Xswiftc -assert-config -Xswiftc Debug`; never plain `-O`
  ([rules](CONTRIBUTING.md#optimized-test-build)). Local builds stay unoptimized.
  `AssertionConfigurationGuardTests` guards the test and the product module
  independently. After a toolchain change repeat the guard tests and the safety
  counter-checks. Optimization finished and successful
  ([analysis](docs/analysis/CI-Analyse-0c86ac3.md#abschließender-github-ci-vergleich-44fd643)):
  the time limit stays 90 minutes, no further test speed-ups without a concrete
  reason.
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

## Current release

[Wupsy 0.8.0 (Build 4)](https://github.com/Minischatten/Wupsy/releases/tag/v0.8.0),
published 2026-11-26, ARM64, ad-hoc signed. See the
[release record](docs/releases/0.8.0-RECORD.md).

## Development state

On `main`, not yet released (version still 0.8.0, build 4):

- **No Dock icon while editing**, **Open Editors** in the menu bar extra and a
  working Command-W ([architecture](docs/ARCHITECTURE.md#windows-and-activation)):
  window activation phase 2 completed, manual acceptance passed on 2026-12-01.
  Spaces and App Exposé were not checked.
- **Slime**, a new native effect ([contract and plan](docs/effects/SLIME.md)):
  its planned development is provisionally complete (phases 1 to 5.5 and the
  [final measurement](docs/SLIME-PERFORMANCE.md#abschlussmessung-phase-46) 4.6,
  accepted without need for optimization).
  Surface flow is the third Slime mode, with several segments that merge visually
  and an optional falling drop at the path end. 4.5.2 added surface flow
  [perspective](docs/effects/SLIME.md#perspective) and an open arc template,
  4.5.3 [depth control](docs/effects/SLIME.md#depth-control) shared with Music
  Notes. Phase 5.2 added the [Slime Puddle layer](docs/effects/SLIME.md#slime-puddle)
  (generated shape, resting; accepted with 5.2.1); 5.3 A to B.1 added automatic
  [hits and taking up drops](docs/effects/SLIME.md#hits-and-taking-drops) and
  fixed the puddle's missing rotation handle (accepted). 5.3 C added the impact
  reactions (accepted with the label correction C.1). 5.4 added painted
  [custom shapes](docs/effects/SLIME.md#custom-shape) of puddles (accepted
  with 5.4 A and B). 5.4.1 added the optional
  [anchor visibility](docs/effects/SLIME.md#show-anchor) of the hanging
  filament (accepted). 5.4.2 added up to four
  [independent drip sources](docs/effects/SLIME.md#independent-formations)
  within a source rectangle (accepted). 5.5 added optional
  [splashes](docs/effects/SLIME.md#splashes) of puddles (accepted).
  Scalar masks for other Slime sources are a deferred, optional extension.
  Phase 6 (accepted and committed 2026-12-01) added optional
  [light refraction](docs/effects/SLIME.md#light-refraction): refraction and
  strength settings for Slime and puddles, scene texture with a copy of the area
  of each refracting layer, depth changes on both sides, Storm lighting shared.
  Measurements: [performance report](docs/SLIME-PERFORMANCE.md#messung-phase-63)
  and [memory investigation](docs/SLIME-PERFORMANCE.md#speicheruntersuchung-phase-64)
  (about 165 MiB more graphics memory while active, accepted for now).
  Slime development is provisionally complete again.
- Editor [magnetic snapping](docs/ARCHITECTURE.md#editor-magnetic-snapping) of
  moved image layers to canvas edges and middle lines, with visible-content or
  full image bounds ([guide](docs/EDITOR.md#magnetic-snapping)): completed,
  manual acceptance passed on 2026-12-02, including thresholds and guide design.
- Slime user guides in German and English: written and editorially accepted.
- Editor layer list shows the front layer at the top, without layer numbers
  ([architecture](docs/ARCHITECTURE.md#layer-list-order)), with indented effect
  rows and one FX mark for every effect, including the Option-arrow correction
  (accepted). Stored and drawing order are unchanged. Native alert dialogs keep
  their leading-aligned titles (decided).
- Editor actions name an exceeded
  [resource limit](docs/ARCHITECTURE.md#editor-resource-limits) instead of
  reporting invalid scene data (accepted; the raindrop limit was also checked
  manually, some special limits are not confirmed, see
  [resource limits](docs/ARCHITECTURE.md#editor-resource-limits)).
- Editor: layer duplication, paused frame stepping, no black image on preview
  resume, and consistent handling of invalid input.
- Import: grouped WSS sources with partial-result reports; a single HTML file is
  imported alone (A2).
- Desktop occlusion observer fix (A1).
- Metal presentation investigation closed (accepted): covered windows caused the
  reproduced failures, no renderer fault was found, and presentation tests and
  benchmark validation were hardened
  ([Metal presentation](docs/METAL-PRESENTATION.md)). App code unchanged.
- Desktop pause corrected (accepted): no time jump after cover; scene time and
  CursorTrail freeze at the last submitted frame
  ([architecture](docs/ARCHITECTURE.md#native-desktop-pause)).
- Last complete GitHub CI run: passed on `44fd643` on 2026-12-01 with the
  optimized debug test build (Swift 6.3.3, 1968 tests, 22 skipped, 0 failures, job
  about 37 minutes of the 90-minute limit; one run, not a guaranteed run time;
  the unoptimized run on `1ce93ea` took about 69 minutes).
- Last successful Swift
  [compatibility check](CONTRIBUTING.md#compiler-compatibility-check): `28aa65b`
  on 2026-12-01 (Swift 6.3.3, release app and test targets; the three editor test
  classes using the accessibility test helper also passed there).
- Compiler warning cleanup completed (accepted 2026-12-01), confirmed with Swift
  6.4.2 and 6.3.3. One deliberately accepted accessibility
  [warning](CONTRIBUTING.md#compiler-warnings) remains in the test code.
- DMG layout tools updated to ds-store 1.3.4 and mac-alias 2.2.4, which require
  Python 3.11+ ([distribution](DISTRIBUTION.md); macOS requirements unchanged).
  Local DMG build, technical verification and manual visual check passed on
  2026-12-01; no CI run with them yet (the run on `1ce93ea` predates them).

## Open work

For the next release:

- Highlight **Open Editors** as a user feature of its own, prominently in the
  German and English release notes, README files and WSS website product
  description: covered, minimized and never saved editors are directly
  reachable from the menu bar icon. Also cover running without a Dock icon (no
  Command-Tab entry) and the corrected standard Command-W.
- Update README.md and README.de.md: a single HTML file is imported alone, and
  web projects with local resources need folder import.
- Mention in the release notes that earlier single-file imports may contain
  copies of the parent folder.
- Remove the availability note about 0.8.0 from both Slime user guides.
- New feature for the release notes: optional Slime light refraction (Refraction
  and Strength in the material settings of Slime and puddles, off by default).
  The Slime user guides, editor guides and the Slime contract already describe
  it; the README files stay limited to released features.
- New feature for the release notes and, at release time, the README files:
  magnetic snapping in the editor, including transparent margins.
- Mention in the release notes the visible change of the editor's layer list:
  front layer at the top, no layer numbers, copies appear above their source,
  indented image effects, one FX mark for effect layers and clear messages for
  resource limits.

Deferred, no obstacle for the next release: one cross-effect memory
investigation of the unexplained memory observations. They are listed
separately and need no common cause; their figures stay in the technical
documents and are not to be added up:

- Generally animated rendering against a static picture.
- Additional process memory in Slime surface flow.
- Additional graphics memory with light refraction
  ([6.4](docs/SLIME-PERFORMANCE.md#speicheruntersuchung-phase-64)).
- Process memory that remains after wallpaper changes (newly observed in 6.4).

Counter-checks proposed in 6.4 for it: Metal allocation counters and the leases
held at the same time, the influence of additional render passes, of framebuffer
fetch, and of the intermediate buffers and their resource management.

Documentation, later and as separate tasks (technical effect contracts and user
guides stay separate):

- Review the German and English user guides: missing translations, outdated or
  incomplete feature descriptions, matching content and clear structure. Known:
  the German editor guide lacks Storm, Starfield and interface size, and the
  English one describes Starfield under the “Storm” heading.
- Where needed, write standalone German and English user guides for released
  native effects, modeled on the Music Notes guides.

No further development step is approved.

Closed Slime paths, scalar masks for surface flow and the
other documented later Slime ideas are deferred, not required.

Open investigations:

- macOS 14 and 15 are unverified (B3).
- GIF size limits (B7), concurrent video cache export (C1), GPU counter on a
  stalled command buffer (C2), decode cost of very large images (C3).
  Details: [analysis report](docs/analysis/Wupsy-Analysebericht-0.8.0.md).
- Wired multi-display topologies beyond the tested HDMI setup are unverified.
- Unexplained: the footprint difference between manual and benchmark pause
  readings, and an earlier library window visibility issue after wake.
- Unconfirmed, from code reading: a visibility notification during the third
  outstanding attempt of a paused preview frame would be ignored
  ([Metal presentation](docs/METAL-PRESENTATION.md#limits-and-open-findings)).
- A running 30 FPS frame loop uses about 212 MiB more physical footprint than a
  static scene (about 315 against 103 MiB), also without visible Slime. Cause
  unknown.
- During pause the footprint drops sharply (about 315 to 121 MiB) while Metal
  allocation stays largely unchanged (49.9 MiB).
- The diagnosis label `sceneShader` reports “WSS clouds v1” for pure Slime scenes.
- Unexplained, not investigated: one uncaptured Starfield authoring test failure
  on 2026-11-28, and two window miniaturize timeouts in
  `WidgetWindowLifecycleTests` in large runs (the suite passed alone).

Possible later Slime performance examinations, none currently required
([details](docs/SLIME-PERFORMANCE.md#mögliche-spätere-untersuchungspunkte)):

- Surface flow with depth control computes its frames twice per frame (code
  reading; its share of the cost is not measured).
- Surface flow adds about 57 MiB of process footprint at unchanged reported
  Metal allocation (cause unknown).
- Preparing the largest painted puddle mask takes about 152 ms.
- The complex 3.4 reference scene needs slightly more CPU than before (+0.41
  points of a core, +0.077 ms encoding).

Open technical points for testing:

- The test code keeps one accepted deprecation
  [warning](CONTRIBUTING.md#compiler-warnings).
- VM synchronization leaves files behind that were deleted or renamed in the
  repository. A reliable synchronization including deletions is to be examined.

Optional improvements, not started:

- **Static Music Notes example pose on the editor Canvas** (quality control,
  Nov 29). A representative arrangement of notes along the movement path,
  visible whether or not the layer is selected, like the resting pose of Slime
  surface flow. Playback and Live Preview stay unchanged.

- **Easier Bézier path editing** (quality control, Nov 29, not binding):
  drawing nicely curved paths is rather laborious for Music Notes and Slime. To
  examine later: smoothing a whole path, coupled grips, freehand drawing with
  curve fitting, and parametric path generators for spatial movement, such as an
  open spiral around an arm or another elongated object (start and end, width at
  both, number and sense of turns, generated anchors and depth changes), then
  editable with the existing tools, possibly shared by Slime and Music Notes and
  within the anchor and depth change limits.
- **Web wallpaper thumbnails.** Imported HTML wallpapers have no regular Library
  preview. To examine: static previews for single files and projects via public
  WebKit snapshot APIs, the existing preview/cache architecture, bounded load
  times, no permanent extra WebViews, existing security requirements, a fallback
  on failure and already imported wallpapers.
- **Optional brightness control per wallpaper** as a possible future design
  option (not started).
- **Seed reroll button** for all native effects with a numeric seed, designed
  uniformly, with manual entry retained.
- Confirmation or limits for very large web folder imports, see
  [web import boundaries](docs/ARCHITECTURE.md#web-import-boundaries).
- Findings B2, B5, B6 and section D of the analysis report. B4 is covered by the
  CI strategy above.
- Benchmarks beyond the desktop measurement, see
  [short benchmarks](docs/BENCHMARKS.md).

Deferred: automatic fullscreen pause (no reliable signal yet).

## Known limitations

- Running without a Dock icon: behavior with Spaces and App Exposé is unchecked.
- Web wallpaper scripts may access the network (B1, see [security](SECURITY.md));
  web wallpapers unload during pause.
- The macOS color panel can intermittently fail to deliver a new
  [Starfield color](docs/effects/STARFIELD.md#known-limitation-color-picker-delivery).
- Single frames at scene time zero can show nothing for a Slime spawn rectangle;
  very flat regions are hard to grab ([Slime](docs/effects/SLIME.md)).
- Editor: Cmd+D alert in text fields, no text undo in numeric fields, no Revert
  or Save As for never saved wallpapers, and unconfirmed Starfield/Storm names
  are not applied by mouse delete or duplicate
  ([rejected input](docs/EDITOR.md#rejected-input)).
- Releases are ad-hoc signed, without Developer ID or notarization
  ([distribution](DISTRIBUTION.md)).
