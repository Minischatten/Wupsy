# Wupsy project guide

Wupsy is a native wallpaper and desktop-widget app for macOS 14+ on Apple silicon.
It uses SwiftUI/AppKit, Metal and macOS system frameworks.
The package uses Swift 5 language mode with a Swift 6 toolchain.
Supported content includes media, local web content and editable native WSS scenes.
External Wallpaper Engine projects, containers and arbitrary shaders are unsupported.
Effect contracts describe the current native implementation, without import profiles
or emulation of an external wallpaper runtime.

## Documentation rule

Binding for all contributors and agents:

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
  [scene format](WSS-SCENE-FORMAT.md), [JPEG resources](docs/WSS-JPEG-RESOURCES.md),
  [path clipboard format](docs/formats/WSS-PATH-CLIPBOARD.md).
- User guides, English and German, all in `docs/anleitungen/`: the overview of every
  guide is in the general guide ([English](docs/anleitungen/GUIDE.md#guides-for-every-topic),
  [Deutsch](docs/anleitungen/ANLEITUNG.md#anleitungen-zu-jedem-thema)); it covers the
  editor and one guide for each of the twelve effects. `docs/EDITOR.md` and
  `docs/EDITOR.de.md` only forward to the moved editor guides. Technical effect
  contracts stay in `docs/effects/`. One source per guide: the built-in manual reads these
  files ([manual contract](docs/MANUAL.md)).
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
- Feature ideas: [future ideas](docs/FUTURE-IDEAS.md).
- Historical records: [analyses](docs/analysis) (CI, pause, presentation, built-in
  manual, JPEG, Slime drain, mask-based drain, target drops, bubbles, bubble measurement and the
  [independent analysis of `7943738`](docs/analysis/Wupsy-Analysebericht-0.8.0.md)
  with [follow-up](docs/analysis/Wupsy-Analysebericht-0.8.0-Nachtrag.md)) and
  [development history](docs/history), including
  [acceptances after 0.8.0](docs/history/UNRELEASED-ACCEPTANCE.md) and the
  [0.9.1 acceptance records](docs/history/0.9.1-ACCEPTANCE.md).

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
- The built-in manual is native SwiftUI on the Foundation Markdown parser, adds no
  dependency, and reads `docs/anleitungen/` as its only source
  ([manual contract](docs/MANUAL.md)). It follows the global interface size only
  through `WupsyAppearanceScope`, with no scaling or setting of its own, and nothing is
  cut off or unreachable at 150 %
  ([binding requirement](docs/MANUAL.md#requirement-for-the-manual-window-h3-h4-h6)).
- Suitable JPEG images in the editor are stored natively after lossless metadata
  removal; everything else becomes PNG; masks stay PNG; WSS format version 1 is
  unchanged ([JPEG resources](docs/WSS-JPEG-RESOURCES.md)).

## Development rules

- Do not change accepted features without a concrete technical reason.
- While a rejected input draft exists, every further document change is locked,
  except for correcting the input, explicitly discarding changes and
  document-independent operation, see
  [numeric editing](docs/ARCHITECTURE.md#numeric-editing).
- Approved plans are implemented phase by phase, only after explicit approval of
  the project maintainer.
- Before a planned complete GitHub CI run, check compiler compatibility in the
  macOS 26 VM if Swift code changed since the last successful check, see
  [compatibility check](CONTRIBUTING.md#compiler-compatibility-check).
- Save the complete test log of every VM test run locally (for example with `tee`
  into an ignored folder), so skipped and failed tests can be identified by name
  afterwards; a filtered summary is not enough.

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
the FTP upload, have the project maintainer verify the public site in both
languages before closing the release.

A complete GitHub CI run is mandatory before every release. The release
procedure is in [distribution](DISTRIBUTION.md#github-releases); the checklist and
record of the last release are
[docs/releases/0.9.1-CHECKLIST.md](docs/releases/0.9.1-CHECKLIST.md) and
[docs/releases/0.9.1-RECORD.md](docs/releases/0.9.1-RECORD.md).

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
  their own. The project maintainer triggers them.
- GitHub CI confirms no on-screen Metal presentation. Cover those checks with
  `WUPSY_REQUIRE_METAL_PRESENTATION=1` on a physical Mac
  ([rules](docs/METAL-PRESENTATION.md#tests-that-require-presentation)).
- For CI failures or macOS 26 compatibility problems, reproduce and verify in
  the internal [macOS 26 test VM](CONTRIBUTING.md#macos-26-test-vm) before
  another complete CI run. Only the project maintainer starts and shuts it down.

## Performance measurement rules

Binding for all agents and contributors:

- Prefer short, targeted measurements.
- Limit the duration before starting.
- Agree long measurements first: more than 30 minutes needs the project
  maintainer's explicit prior approval.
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
[release text](docs/releases/0.9.1-DRAFT.md),
[acceptance records](docs/history/0.9.1-ACCEPTANCE.md)). The annotated tag `v0.9.1`
points to `93abd3239b55bcb30aaded3cd20bd17cb32a6c18`, the commit that the successful
GitHub CI run built. The 0.9.1 cycle is closed, including the website update.

Version 0.10.0 is in development on `main`. `VERSION` still reads 0.9.1; no release
date, checklist or release candidate exists yet. Completed, accepted and pushed so far
(2026-12-07 and 2026-12-08, none of it covered by a complete CI run):

- **Built-in manual** (H1 to H6c): window, sidebar, full-text search, keyboard use and
  VoiceOver within the documented scope, 13 bilingual chapters. Limits: no full
  accessibility claim; keyboard layouts other than German and macOS versions other than
  27 (host) and 26 (VM) not tested ([contract and results](docs/MANUAL.md)).
- **Historical library folders** (L1): empty legacy folders are removed at a regular
  start ([details](BACKUP-FORMAT.md#historical-library-folders)).
- **JPEG in WSS projects** (J1 to J5): color-correct decoding and native import with
  lossless metadata removal ([results](docs/WSS-JPEG-RESOURCES.md)). Accepted limits:
  many real photos fall back to PNG, no native Adobe-APP14 import is planned, metadata
  detection is a filter and no privacy guarantee, no pixel equality with 0.9.1 is claimed.
- **Slime path drain** (S1 to S4): path end `drain`, not a separate effect
  ([contract](docs/effects/SLIME.md), [analysis](docs/analysis/Schleimabfluss-Analyse-S1.md),
  [measurement](docs/SLIME-PERFORMANCE.md#abschlussmessung-pfadabfluss-auftrag-s4),
  [record](docs/history/SLIME-DEVELOPMENT.md#path-drain-0100-orders-s1-to-s4)).

Verification state:

- Last complete GitHub CI run: passed on `93abd3239b55bcb30aaded3cd20bd17cb32a6c18`
  (2026-12-07, 2355 tests, 0 failed, 27 skipped; the first two runs failed on test
  assumptions, see the [record](docs/releases/0.9.1-RECORD.md#github-ci)).
- Last recorded macOS 26 VM checks of Swift code: targeted runs for the manual, L1, JPEG
  (J3 to J5) and the Slime drain (S3a, 268 tests, 0 failures,
  [record](docs/history/SLIME-DEVELOPMENT.md#path-drain-0100-orders-s1-to-s4)), all on
  2026-12-08. They are targeted checks, not a complete
  [compatibility check](CONTRIBUTING.md#compiler-compatibility-check); its prerequisites are
  not documented for them, so that check stays due before the next complete CI run. The last
  complete check for a release candidate was that of 2026-12-07 on `5cb09bb`
  ([R5c](docs/releases/0.9.1-RECORD.md#vm-check-of-the-current-candidate-r5c)). The latest
  targeted run is that of the [bubble check](docs/analysis/Blasen-Abschlusspruefung-B5b.md)
  (2026-12-10).
- The CI runner and the test VM use virtualized GPUs without reliable on-screen
  Metal presentation ([presentation tests](docs/METAL-PRESENTATION.md)). macOS 14
  and 15 are not practically verified. Such checks must never be reported as passed.

## Release plan

Open and planned work needs a separate work order and explicit approval of the project
maintainer. Letter labels of earlier reports (A1 to D8 of the 2026-12-02 consolidation
report, A to D of the independent
[analysis of `7943738`](docs/analysis/Wupsy-Analysebericht-0.8.0.md)) keep their meaning
in those historical documents and are not current order names.

### Version 0.10.0 (in development)

Planned order of the remaining development:

1. Mask-based slime drain for painted slime areas: **complete** (drain mask, motions, both
   flow fields; [contract](docs/effects/SLIME.md#puddle-drain),
   [measurements](docs/SLIME-PERFORMANCE.md); basis
   [analysis](docs/analysis/Maskenabfluss-Analyse-G1.md),
   [prototype](docs/analysis/Maskenabfluss-Prototyp-G2.md), variant D stays deferred).
   Known and accepted: a resting puddle without a drain holds about 0.3 MiB more graphics
   memory than in 0.9.1, cause unexplained.
2. Target-bound drops (T1 to T4): **complete** (direct drops and hanging filaments fall into
   a chosen puddle; [contract](docs/effects/SLIME.md#target-puddle), analyses
   `docs/analysis/Zieltropfen-*`, [measurement](docs/SLIME-PERFORMANCE.md#abschlussprüfung-zielpfütze-auftrag-t4)).
   Accepted limits: a source below its target puddle in the layer list takes no effect
   (marked in the inspector); older Wupsy versions reject the new scene keys; the
   additional GPU time with many linked sources (0.43 to 0.90 ms in the ten-source load
   case) comes with the many more puddle hits and waves.
3. Air and soap bubbles (B1 to B5c): **complete** (own layer with three bubble types,
   refraction, bursting and a painted source; [contract](docs/effects/BUBBLES.md), analyses
   and reports `docs/analysis/Blasen-*`, [performance check](docs/analysis/Blasen-Leistung-B5a.md),
   [compatibility and regression check](docs/analysis/Blasen-Abschlusspruefung-B5b.md), both
   accepted; the test defects found there are fixed). Accepted limits: older Wupsy versions
   cannot open a scene with a bubble layer; no area budget; no confirmed on-screen
   presentation on macOS 26 (VM only); the measurement limits of the performance check.
4. Seed controls (K1, K1a): **complete** (numeric seed and dice for every effect with an
   editable seed, random seeds for newly added effects;
   [contract](docs/effects/COMMON.md#seeds-in-the-editor)). An adjustable fog seed is
   deliberately not implemented: the design benefit does not justify extending the model,
   scene format and renderer. It is not open work and is reconsidered only on concrete need
   ([analysis](docs/analysis/Nebel-Seed-Analyse-K1a.md)).
5. Click areas of inspector group headers (K2): **complete**. All effect and layer
   inspectors were checked: the only collapsible groups are ripple "Advanced settings"
   (ripple effects only) and the seven bubble groups, none nested or with own controls in
   its header. All use `WSSInputDisclosureGroup` with `fullWidthHeader: true`, as every new
   inspector group should (`WSSInspectorGroupHeaderTests`). Manually accepted, including
   Space key operation and VoiceOver (announcement, opening and closing); the slightly
   changed look of the ripple header is accepted.
6. Path tools on the Edit Canvas (P1 to P2e.2): **complete** and manually accepted
   (path aids, depth change editing, pen with path extension, whole-path transforms and
   path clipboard; analysis and reports `docs/analysis/Pfadwerkzeuge-*`,
   [contract](docs/effects/MUSIC-NOTES.md#pen-drawing-and-path-extension),
   [clipboard format](docs/formats/WSS-PATH-CLIPBOARD.md)). Not yet covered by a VM or
   CI run. Further path tools need their own order.
7. Parametric spiral generator for spatial Bézier paths
   ([idea](docs/FUTURE-IDEAS.md#easier-bézier-path-editing)): whether to build it is a
   later decision of the project maintainer.

Compiler warnings in app code (K3): **complete**. All four known warnings are fixed, the
production Release build with Swift 6.4.2 has none, and the manual function check passed.
Confirmation with Swift 6.3.3 follows at the next regular VM check. The decision on the
generator is open.

Music Notes layer limit raised from 8 to 16 (K4): **complete** and manually accepted,
including practical use with ten layers ([contract](docs/effects/MUSIC-NOTES.md#layer-limit),
[report](docs/analysis/Musiknoten-Ebenengrenze-K4.md)). Wupsy 0.9.1 and earlier reject
more than eight. Not yet covered by a VM or CI run.

Optional extension of the staff lines of open paths to the canvas edge (K5, K5a):
**complete** and manually accepted. Path start and end follow the travel direction, so
on a reversed path the start is the last anchor
([contract](docs/effects/MUSIC-NOTES.md#staff-extension-to-the-canvas-edge)). Wupsy 0.9.1
and earlier reject a wallpaper that uses it. Not yet covered by a VM or CI run.

Context links from the editor into the manual are not ordered
([idea](docs/FUTURE-IDEAS.md#context-help-from-the-editor)). A release of 0.10.0 needs a
complete CI run, the VM compatibility check and the README and website updates of
[Releases](#releases); these final release checks remain open. They also classify the
runtime warning "Publishing changes from within view updates", seen in
`WSSEditorLayerListPresentationTests`: caused by the test or a real product problem.

### Open observations and deferred work

Open observations are not defects with a proven cause. Only recurrence, or an order
above, opens an investigation; none is marked as fixed.

- Video preparation: one first preparation without a result for more than 90 s (25f, 25g),
  only simulated since; unexplained `EPERM` errors around temporary exports (23); one
  earlier failed Metal presentation test (25f). Details: [look-ahead](docs/ARCHITECTURE.md#playlist-video-look-ahead),
  [video cache](docs/ARCHITECTURE.md#video-cache-exports).
- Test incidents never investigated: one Starfield authoring failure and two window
  miniaturize timeouts in large runs ([record](docs/history/EDITOR-INPUT-VALIDATION.md)).
- A library window once not visible after wake; a one-time return to the previous Space
  after **Open Editors** ([windows](docs/ARCHITECTURE.md#windows-and-activation)).
- GIF: asynchronous file check and reuse of the opened source are not approved
  ([GIF validation](docs/GIF-VALIDATION.md#untersuchte-varianten)); remaining
  observations in [GIF memory](docs/GIF-MEMORY.md#offene-beobachtungen).

Deferred means neither fixed, discarded nor forgotten, and implies no promise for any
version. Any inclusion needs new approval.

- Compiler warnings in test code beyond the accepted one, seen in K3 and not
  investigated: `ManualAccessibilityTests`, `ManualDataTests`,
  `WSSEditorInvalidInputTests`, `WSSSlimePuddleDrainTests`, `WSSSlimeTargetPuddleTests`.
- General memory work ([open points](docs/SLIME-PERFORMANCE.md#offene-punkte)), further Slime
  examinations ([points](docs/SLIME-PERFORMANCE.md#mögliche-spätere-untersuchungspunkte)) and
  hardening of temporary editor files
  ([options](docs/EDITOR-TEMPORARY-FILES.md#deferred-hardening-options)).
- Widget timer rate and frequent window observers (findings B5 and B6 of the analysis
  report), automatic fullscreen pause, GIF decoding stage 2.
- Other ideas are in [future ideas](docs/FUTURE-IDEAS.md). Developer ID and notarization
  are a separate business decision.

## Known limitations

- Wired setups with several physical displays beyond the tested HDMI setup are only
  simulated in tests ([displays](docs/ARCHITECTURE.md#display-changes-and-display-loss)).
- Editing of playlists involved in a pending activation stays locked until it completes
  or is cancelled ([playlists](docs/ARCHITECTURE.md#cancelling-a-pending-activation)).
- Media transitions: readiness is no confirmed picture on glass, especially for web
  pages; delays depend on the case
  ([delays](docs/ARCHITECTURE.md#delays-when-changing-media)).
- Custom widget transparency relies on a private WebView key ([widgets](WIDGETS.md)).
  Web wallpaper scripts may access the network ([security](SECURITY.md)); HTML web
  wallpapers unload during pause and reload on resume (intended).
- Editor sessions or drafts kept open for days can lose temporary files; unsaved work can
  become unsaveable ([risk](docs/EDITOR-TEMPORARY-FILES.md#remaining-risk)).
- Applying very large GIFs blocks the main thread for up to about 140 ms
  ([GIF validation](docs/GIF-VALIDATION.md)); very large GIFs can need much memory,
  especially in the Original profile ([GIF memory](docs/GIF-MEMORY.md),
  [GIF playback](docs/GIF-PLAYBACK.md#verbleibende-einschränkungen)).
- The macOS color panel can intermittently fail to deliver a new
  [Starfield color](docs/effects/STARFIELD.md#known-limitation-color-picker-delivery).
- Single frames at scene time zero can show nothing for a Slime spawn rectangle
  ([Slime](docs/effects/SLIME.md)).
- Editor: Cmd+D alert in text fields, no text undo in numeric fields, no Revert or Save As
  for never saved wallpapers, and unconfirmed Starfield/Storm names are not applied by
  mouse delete or duplicate ([rejected input](docs/anleitungen/EDITOR.md#rejected-input)).
- Manual: search field placeholder clipped at 150 % in a very narrow window (accepted).
- One accepted deprecation [warning](CONTRIBUTING.md#compiler-warnings) remains in the
  test code.
