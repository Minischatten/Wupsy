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
- Editor: [English](docs/EDITOR.md), [Deutsch](docs/EDITOR.de.md),
  [inspector units](docs/INSPECTOR-UNITS.md).
- User guides: Music Notes ([English](docs/anleitungen/MUSIC-NOTES.md),
  [Deutsch](docs/anleitungen/MUSIKNOTEN.md)), Slime, unreleased
  ([English](docs/anleitungen/SLIME.md), [Deutsch](docs/anleitungen/SCHLEIM.md)).
- Ownership, lifecycle, pause, import and diagnostics:
  [architecture](docs/ARCHITECTURE.md).
- Backup: [format](BACKUP-FORMAT.md),
  [restore transaction](RESTORE-TRANSACTION.md).
- Development, tests and macOS 26 VM: [contributing](CONTRIBUTING.md),
  [reorder QA](docs/LIBRARY-REORDER-QA.md).
- Performance: [benchmarks](docs/BENCHMARKS.md),
  [Slime](docs/SLIME-PERFORMANCE.md),
  [diagnostics overhead](docs/DIAGNOSTICS-PERFORMANCE.md),
  [Metal presentation](docs/METAL-PRESENTATION.md).
- Packaging and releases: [distribution](DISTRIBUTION.md),
  [release texts and records](docs/releases).
- Legal and security: [security](SECURITY.md),
  [third-party notices](THIRD-PARTY-NOTICES.md), branding
  ([Deutsch](BRANDING.md), [English](BRANDING.en.md)).
- Feature ideas: [future ideas](docs/FUTURE-IDEAS.md).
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
version. Update both feature descriptions when the release changes the
features covered by the website. After the FTP upload, have quality
control verify the public site in both languages before closing the release.

A complete GitHub CI run is mandatory before every release. The release
procedure is in [distribution](DISTRIBUTION.md#github-releases).

## Testing and GitHub CI

- Run targeted local tests and checks after each implementation, not repeated
  full runs. Report skipped checks. See [contributing](CONTRIBUTING.md).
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

## Current state

Latest release:
[Wupsy 0.8.0 (Build 4)](https://github.com/Minischatten/Wupsy/releases/tag/v0.8.0),
published 2026-11-26, ARM64, ad-hoc signed
([release record](docs/releases/0.8.0-RECORD.md)). `VERSION` and the build number
are unchanged on `main`.

Accepted on `main`, not yet released:

- New effects **Slime** and **Slime Puddle**, including optional
  [light refraction](docs/effects/SLIME.md#light-refraction)
  ([contract](docs/effects/SLIME.md); guides [English](docs/anleitungen/SLIME.md),
  [Deutsch](docs/anleitungen/SCHLEIM.md)). Development is provisionally complete;
  about 165 MiB more graphics memory with active refraction is accepted for now.
- Editor: [magnetic snapping](docs/ARCHITECTURE.md#editor-magnetic-snapping),
  [front layer on top](docs/ARCHITECTURE.md#layer-list-order) in the layer list,
  clear [resource limit](docs/ARCHITECTURE.md#editor-resource-limits) messages,
  layer duplication, paused frame stepping, no black image on preview resume and
  consistent handling of invalid input.
- Windows: no Dock icon while editing, **Open Editors** in the menu bar extra and
  a working Command-W ([architecture](docs/ARCHITECTURE.md#windows-and-activation)).
- Import: grouped WSS sources with partial-result reports; a single HTML file is
  imported alone.
- Playback fixes: desktop occlusion observer, and no time jump after a
  [covered desktop pause](docs/ARCHITECTURE.md#native-desktop-pause).
- Quality: hardened [Metal presentation](docs/METAL-PRESENTATION.md) tests,
  compiler warnings cleaned up (one accepted), optimized CI test build.
- Maintenance: custom widgets no longer depend on a private WebView key being
  present ([widgets](WIDGETS.md)), corrected `sceneShader`
  [diagnosis label](docs/ARCHITECTURE.md#cli-benchmark-output), plain Starfield
  help texts and a mirroring
  [VM synchronization](CONTRIBUTING.md#source-synchronization).

Verification state:

- Last complete GitHub CI run: passed on `44fd643` (2026-12-01,
  [analysis](docs/analysis/CI-Analyse-0c86ac3.md#abschließender-github-ci-vergleich-44fd643)).
- Last successful
  [compatibility check](CONTRIBUTING.md#compiler-compatibility-check):
  `28aa65b` (2026-12-01, Swift 6.3.3).
- Light refraction, magnetic snapping and the maintenance changes, including the
  new Objective-C target `WupsyObjC`, are newer than both and not yet built or
  tested in the VM or in CI.
- The [source synchronization](CONTRIBUTING.md#source-synchronization) was
  verified against the VM copy on 2026-12-02.
- The updated DMG layout tools ([distribution](DISTRIBUTION.md), Python 3.11+)
  passed a local DMG build and visual check; no CI run has used them yet.

## Release plan

Priorities decided by management and project lead on 2026-12-02. Implementation
needs separate work orders.

### Version 0.9.0

All tasks below are planned for 0.9.0.

Release:

- Set version and build number, and prepare release notes and a release record.
  Pass version, build and commit to `scripts/verify-release-vm.sh`; its defaults
  still describe 0.8.0.
- README.md and README.de.md: add Slime and Slime Puddle including refraction,
  magnetic snapping (including transparent margins) and **Open Editors**; state
  that a single HTML file is imported alone and that web projects with local
  resources need folder import.
- Highlight **Open Editors** as a user feature of its own, prominently in the
  German and English release notes, README files and WSS website product
  description: covered, minimized and never saved editors are directly reachable
  from the menu bar icon. Also cover running without a Dock icon (no Command-Tab
  entry) and the corrected standard Command-W.
- Release notes cover every change under [Current state](#current-state),
  including: light refraction (Refraction and Strength, off by default); the
  changed layer list (front layer at the top, no layer numbers, copies above their
  source, indented image effects, one FX mark for effect layers); resource limit
  messages; earlier single-file HTML imports may contain copies of the parent
  folder; older versions may reject scenes with new features.
- Remove the availability note about 0.8.0 from both Slime user guides.
- Run the VM compatibility check (release task A1), including the new
  Objective-C target `WupsyObjC`, then a complete CI run on the release state.
  Keep the synchronized working copy and the separate Git checkout for
  `scripts/verify-release-vm.sh` apart
  ([source synchronization](CONTRIBUTING.md#source-synchronization)).
- Accept the release DMG manually, including the update from 0.8.0.
- Publish and update the website as described in [Releases](#releases).

### Version 0.9.1

Maintenance and comfort update: bug hunting and stability, memory and resource
management, sensible improvements of existing features, ease of use and further
documentation. No new effects. The actual scope is set after the 0.9.0 release,
according to the available test options. Unconfirmed suspicions are investigated
first and not treated as confirmed defects. Hardware-dependent checks happen only
when test options are available.

Planned features ([details](docs/FUTURE-IDEAS.md#planned-for-091)): web wallpaper
thumbnails in the Library, and a static display of Music Notes on the editor
Canvas.

Candidates, memory investigation (separate observations that need no common
cause; do not add up their figures):

- A running frame loop against a static scene, also without visible Slime, and
  the sharp footprint drop during pause at almost unchanged Metal allocation
  ([performance report](docs/SLIME-PERFORMANCE.md#bewertung-des-optimierungsbedarfs)).
- Additional process memory in Slime surface flow
  ([later examinations](docs/SLIME-PERFORMANCE.md#mögliche-spätere-untersuchungspunkte)).
- Additional graphics memory with light refraction and process memory remaining
  after wallpaper changes, with proposed counter-checks
  ([6.4](docs/SLIME-PERFORMANCE.md#speicheruntersuchung-phase-64)).
- The unexplained difference between manual and benchmark pause readings
  ([0.8.0 record](docs/releases/0.8.0-RECORD.md)).

Candidates, investigations and stability:

- GIF size limits (B7), concurrent video cache export (C1), GPU counter on a
  stalled command buffer (C2), decode cost of very large images (C3); finding
  numbers from the
  [analysis report](docs/analysis/Wupsy-Analysebericht-0.8.0.md).
- Widget timer rate and frequent window observers (analysis findings B5, B6).
- Wired multi-display topologies beyond the tested HDMI setup, and an earlier
  library window visibility issue after wake.
- From code reading: a visibility notification during the third outstanding
  attempt of a paused preview frame would be ignored
  ([Metal presentation](docs/METAL-PRESENTATION.md#limits-and-open-findings)).
- Unexplained test observations, to follow up if they recur: one uncaptured
  Starfield authoring failure and two window miniaturize timeouts in
  `WidgetWindowLifecycleTests` in large runs.
- Later Slime performance examinations
  ([details](docs/SLIME-PERFORMANCE.md#mögliche-spätere-untersuchungspunkte)):
  double frame computation in surface flow with depth control, preparation time of
  the largest painted puddle mask, slightly higher CPU in the complex 3.4
  reference scene, and further [benchmarks](docs/BENCHMARKS.md).

Candidates, ease of use and documentation:

- Confirmation or limits for very large web folder imports
  ([web import boundaries](docs/ARCHITECTURE.md#web-import-boundaries)).
- Editor limit messages that are unconfirmed or still general
  ([resource limits](docs/ARCHITECTURE.md#editor-resource-limits)).
- The editor items under [Known limitations](#known-limitations).
- Review the remaining German and English user guides for missing translations,
  outdated or incomplete descriptions, matching content and clear structure.
- Where needed, write German and English user guides for released native effects,
  modeled on the Music Notes guides.

### Not scheduled

- macOS 14 and 15 remain practically unverified (analysis finding B3) while no
  test environments are available; keep the README compatibility note.
- Automatic fullscreen pause stays deferred without a reliable public interface.
- Developer ID and notarization are a separate business decision.
- Later versions: [other future ideas](docs/FUTURE-IDEAS.md#later-versions),
  further [Slime extensions](docs/effects/SLIME.md) such as closed paths, scalar
  masks and a continuous stream, [Storm](docs/effects/STORM.md) phase
  synchronization between displays and event jitter, and section D of the
  analysis report.

## Known limitations

- A jump back to the previous Space after choosing an editor under
  **Open Editors** was observed, but could not be reproduced afterwards. The cause
  is unexplained; investigate again only if it recurs
  ([windows](docs/ARCHITECTURE.md#windows-and-activation)).
- Custom widget transparency: a future macOS that still accepts the private
  WebView key but ignores it would go unnoticed ([widgets](WIDGETS.md)).
- Web wallpaper scripts may access the network (B1, see [security](SECURITY.md));
  web wallpapers unload during pause.
- The macOS color panel can intermittently fail to deliver a new
  [Starfield color](docs/effects/STARFIELD.md#known-limitation-color-picker-delivery).
- Single frames at scene time zero can show nothing for a Slime spawn rectangle;
  very flat regions are hard to grab ([Slime](docs/effects/SLIME.md)).
- Editor: Cmd+D alert in text fields, no text undo in numeric fields, no Revert or
  Save As for never saved wallpapers, and unconfirmed Starfield/Storm names are
  not applied by mouse delete or duplicate
  ([rejected input](docs/EDITOR.md#rejected-input)).
- One accepted deprecation [warning](CONTRIBUTING.md#compiler-warnings) remains
  in the test code.
