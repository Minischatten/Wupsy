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
  [Deutsch](docs/anleitungen/MUSIKNOTEN.md)), Slime
  ([English](docs/anleitungen/SLIME.md), [Deutsch](docs/anleitungen/SCHLEIM.md)).
- Ownership, lifecycle, pause, import and diagnostics:
  [architecture](docs/ARCHITECTURE.md).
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
- Against idle sleep or screen lock in longer series, `caffeinate` may be used
  (for example `caffeinate -dis -t 7200`): only for the work order and time
  limited, end the own process reliably after completion or abort, never end
  other `caffeinate` processes, no permanent system setting changes, no
  simulated input, no changes to browser or audio playback.

## Current state

Latest release:
[Wupsy 0.9.0 (Build 5)](https://github.com/Minischatten/Wupsy/releases/tag/v0.9.0),
published 2026-12-02, ARM64, ad-hoc signed
([release record](docs/releases/0.9.0-RECORD.md),
[release text](docs/releases/0.9.0-DRAFT.md)). The tag `v0.9.0` points to the
release commit `5c8fa7f`. The website is updated and publicly verified; the
0.9.0 release is closed. Accepted and unreleased: the 0.9.1 memory changes and
picture resource limits (see [Release plan](#release-plan)) and copy and paste
for editor color fields
(accepted on 2026-12-04, [editor](docs/EDITOR.md#copying-and-pasting-colors)).

Verification state:

- Last complete GitHub CI run: passed on `5c8fa7f` (2026-12-02,
  [result](docs/releases/0.9.0-RECORD.md#github-ci-on-5c8fa7f)).
- Last successful
  [compatibility check](CONTRIBUTING.md#compiler-compatibility-check):
  `5c8fa7f` (2026-12-02, Swift 6.3.3,
  [result](docs/releases/0.9.0-RECORD.md#a1-on-5c8fa7f)).
- The CI runner and the test VM use virtualized GPUs without reliable on-screen
  Metal presentation ([presentation tests](docs/METAL-PRESENTATION.md)); macOS 14
  and 15 are not practically verified.
- The [source synchronization](CONTRIBUTING.md#source-synchronization) was
  verified against the VM copy on 2026-12-02.

## Release plan

Priorities decided by management and project lead on 2026-12-02. Implementation
needs separate work orders.

### Version 0.9.1

Maintenance and comfort update: bug hunting and stability, memory and resource
management, sensible improvements of existing features, ease of use and further
documentation. No new effects. The actual scope is still to be set,
according to the available test options. Unconfirmed suspicions are investigated
first and not treated as confirmed defects. Hardware-dependent checks happen only
when test options are available.

Static web wallpaper thumbnails in the Library (D1, work orders 18 and 18b) are
completed and manually accepted on 2026-12-04, including the end of an endless
page script with its short-lived capture process after about 12 s. The additional
start time and temporary memory of that process are accepted
([contract, lifecycle and limits](docs/ARCHITECTURE.md#web-wallpaper-thumbnails)).
The larger initial size of newly added Slime sources (work order 19, 64 × 64
instead of 32 × 32) is completed and manually accepted on 2026-12-04, also on a
4K canvas, including the faster falling of drops from new sources. A further
enlargement is not wanted, with smaller canvases in mind
([contract](docs/effects/SLIME.md#wss-v1)).

Grabbing very flat Slime sources (work order 19b) is completed and manually
accepted on 2026-12-04: a selected Slime layer moves within an invisible area of
at least 24 × 24 view points. Handles keep priority, also with the accepted
behavior of extremely narrow regions
([contract](docs/effects/SLIME.md#wss-v1)).

The static display of Music Notes and their staff lines on the editor Canvas
(D3, work order 20) is completed and manually accepted on 2026-12-04, including
the staff lines in layer order and the limited redraw rate while dragging a path
([contract](docs/effects/MUSIC-NOTES.md#static-canvas-display)).

Responsiveness of numeric input fields in the editor (work orders 21 and 21b) is
completed and manually accepted on 2026-12-04. The cause was the roughly 1000
tick marks of the Music Notes and Fog speed sliders, present since 0.9.0. Both
now run without marks at the same resolution and step size; the inspector update
fell from about 215 ms to about 30 ms of main-thread blocking
([measurements, slider rule and limits](docs/ARCHITECTURE.md#editor-sliders)).
Supplementary manual check noted for the next release acceptance: operate both
speed sliders with VoiceOver actually enabled.

Open work item, analysis and implementation not yet approved: keep suitable
original image files, JPEG first, inside WSS scenes instead of converting them to
RGBA PNG
([details](docs/FUTURE-IDEAS.md#original-image-files-inside-wss-scenes)).

Resource protection (work order 17) is completed: decisions E1 to E6, approved on
2026-12-04, are implemented and accepted
([decisions](docs/ARCHITECTURE.md#picture-resource-limits)): limits and integrity
checks for images and GIFs (E1, E2, E6), limits and confirmation for web project
folders ([web](docs/ARCHITECTURE.md#web-project-limits), E3, E4) and the
selective scene import ([scenes](docs/ARCHITECTURE.md#native-scene-import), E5).
Remaining limits are listed there.

Image decoding failure test coverage (work order 24) is completed and
technically accepted on 2026-12-05; no product code changed
([record](docs/history/IMAGE-DECODE-TEST.md)).

Open check task, for the next regular VM check before the final 0.9.1 CI run: run
the new `RendererReadinessTests` with their synthetic HEIC file under macOS 26 and
confirm that the intended decoder failure is reached there too. If the file
decodes there, investigate the cause and work out a test solution that holds
across platforms; no unconditional skip or weakened test.

Display changes and playback stability (work orders 25 to 25d) are completed and
accepted on 2026-12-05 from the reports, automated tests with simulated displays
and manual checks. Binding rules:
**temporary interruptions and changes of playback quality or frame rate never end
an active playlist permanently**, and **a pending playlist activation can always
be cancelled with the playlist switch**
([displays](docs/ARCHITECTURE.md#display-changes-and-display-loss),
[settings during a transition](docs/ARCHITECTURE.md#settings-changes-during-a-transition),
[cancelling](docs/ARCHITECTURE.md#cancelling-a-pending-activation)). Cancelling a
pending change from playlist A to B keeps A active. Unloading and reloading web
wallpapers on pause and resume is intended. This closes the earlier multi-display
and wake investigation item.

Complete media transitions (work order 25f, variant A of investigation 25e) are
completed and accepted on 2026-12-05 from the report, automated tests and the
manual check: the shown wallpaper stays during a first video preparation, also
between playlist entries with unprepared videos. The remaining delay of a first
playlist round is within the scope of 25f. Binding rules
([media transitions](docs/ARCHITECTURE.md#media-transitions)): **on a normal
change the old wallpaper stays until the new one is ready**, **temporary
interruptions discard neither a manual selection nor a pending playlist change**,
and **ending a playlist and stopping playback are different actions**. About
215 MB additional temporary process footprint during video preparation was
accepted in advance, and 25f measured about 227 MB with Metal peaks up to 321 MB;
this is no general approval for permanent additional renderers. The observation
of work order 25d, an empty desktop after switching off an active playlist during
a video change, is resolved without a separate restore path. Open observations:
one first video preparation without a result for more than 90 s, cause unknown,
and one earlier failed run of a Metal presentation test
([record](docs/history/SEAMLESS-MEDIA-SWITCHES.md#abnahme-und-offene-beobachtungen)).

For release preparation: the public README files still describe the released
behavior; update their playback paragraph with the
[prepared wording](docs/history/SEAMLESS-MEDIA-SWITCHES.md#vorgemerkter-readme-text).

Preparing the next playlist video in advance (work order 25g, variant B) is
completed and accepted on 2026-12-05 from the report, automated tests, strict
Metal checks, measurements and the manual check: with long enough intervals the
extra wait for a first video preparation is gone, and the complete media
transitions of 25f still behave as expected
([rules](docs/ARCHITECTURE.md#playlist-video-look-ahead),
[results](docs/history/SEAMLESS-MEDIA-SWITCHES.md#umsetzung-von-b-25g)).
Binding rules: **only the file of the immediately following video is prepared, at
once after the current entry is shown, without a player or renderer**, and **a due
change takes over the running preparation**. Open observations, causes unknown and
not marked as fixed: the earlier video preparation without a result for more than
90 s, and a process footprint of about 359 MB that did not fall within about 20 s
after stopping a large GIF
([record](docs/history/SEAMLESS-MEDIA-SWITCHES.md#abnahme-von-b-und-offene-beobachtungen)).
No general export time limit exists.

Choosing and following playlist entries (work orders 26 and 26b) is completed and
accepted on 2026-12-05 from the reports, automated tests and the manual check of
double click, marking and following
([double click](docs/ARCHITECTURE.md#choosing-an-entry),
[mark](docs/ARCHITECTURE.md#marked-entry),
[record](docs/history/SEAMLESS-MEDIA-SWITCHES.md#einträge-wählen-und-verfolgen-26-und-26b)).
Binding rules: **a single click on a playlist row plays nothing**, **the full
interval begins when the chosen entry is shown**, **the library cards keep
applying outside any playlist**, **the mark requests no playback and is not
saved**, and **"Current" keeps naming only the shown entry**. Accepted scroll
behavior: the list scrolls to the shown entry only when its page opens; during
rotation the mark moves without scrolling, and automatic scroll following is not
required. This completes the playlist improvements of work orders 25 to 26b; no
further playlist extension is ordered.

Reliability corrections (work orders 23 and 23b) are completed and manually
accepted on 2026-12-05; the practical check of the release app showed no unusual
behavior or new problem.

- Fixed fault: temporary video export folders left behind after rapid profile
  changes; removal is now retried within the job
  ([video cache](docs/ARCHITECTURE.md#video-cache-exports)).
- Safeguarded technical risks: regular Quit during a video export, two exports
  publishing the same cache file (C6/C1,
  [video cache](docs/ARCHITECTURE.md#video-cache-exports)) and a visibility
  notification during the last attempt of a paused editor frame (C7,
  [Metal presentation](docs/METAL-PRESENTATION.md#paused-editor-frame-and-visibility)).
- Closed without change: the suspected GPU counter fault (C6/C2) is not
  sufficiently supported
  ([counter](docs/ARCHITECTURE.md#desktop-command-buffer-counter)), and the other
  pause, resume and stop sequences examined in order 23 are sufficiently covered.
- The remaining verification limits are accepted and need no further order
  ([video cache](docs/ARCHITECTURE.md#video-cache-exports), counter, Metal
  presentation).

GIF playback (work orders 22 and 22b) is completed, manually accepted on
2026-12-05, and the investigation of GIF playback performance is closed: one
serial background queue per player opens, decodes, scales and converts into the
display color space; at most one frame is prepared; under overload the animation
runs evenly slower instead of skipping to catch up
([architecture, timing, measurements, acceptance, limits](docs/GIF-PLAYBACK.md)).
Targeted tests passed (176, one skipped by its environment switch); no full
suite, no CI. Parallel decode and conversion (stage 2) is not approved and not
required for 0.9.1; no further GIF optimization is ordered.

Settings changes, accepted on 2026-12-04: quality profile, scene frame rate and
scene resolution keep the desktop window of WSS scenes, images, videos and GIFs.
During a pause the last picture stays and the latest choice applies on resume
([pause](docs/ARCHITECTURE.md#settings-changes-during-a-pause)); during playback
the change happens in the existing renderer
([scenes](docs/ARCHITECTURE.md#settings-changes-while-a-scene-plays),
[images, GIFs and videos](docs/ARCHITECTURE.md#profile-changes-while-images-gifs-and-videos-play)).
This closes the paused-scene defect also present in the published 0.9.0.
Remaining limits: HTML web wallpapers still unload during pause and rebuild during
playback; a change during an Apply or first preparation, or after a renderer
failure, rebuilds; a video handoff briefly uses a second player and holds the
picture; a video export shows no preparation status. Absence of visible flashes
rests on manual checks, and multiple displays are only simulated in tests.

Memory work: the investigation M0–M3 and M9 explains the graphics memory steps of
a running scene on the M4 Max
([graphics regions](docs/SLIME-PERFORMANCE.md#grafikregionen-im-laufenden-rendern-091)).
First change, accepted on 2026-12-03: light refraction copies in a render pass
instead of a blit (135 to 136 MiB less while it plays, pixel identical,
[verification and limits](docs/SLIME-PERFORMANCE.md#prüfung-abnahme-und-grenzen)).
Second change, accepted on 2026-12-03: the Slime surface flow keeps no per-pixel
body list (about 56 MiB less, more GPU time, rare 1/255 rounding differences in
synthetic stress cases,
[results](docs/SLIME-PERFORMANCE.md#änderung-oberflächenfluss-ohne-körperliste)).
Both together save 24 graphics regions or 192 MiB in a scene with refraction and
multi-segment surface flow
([combined](docs/SLIME-PERFORMANCE.md#beide-änderungen-zusammen)).

Third change, accepted on 2026-12-04: static scenes draw a single frame on resume,
and the image conversion buffer and the readback of transition and thumbnail
pictures use own pages. This saves memory after loading, with 4K and with mixed
source sizes. Known observation point: switching only between
2560 × 1440 sources in Balanced keeps more memory; no handling by resolution
([static wallpaper memory](docs/STATIC-WALLPAPER-MEMORY.md#entscheidung)).

Fourth change, accepted on 2026-12-04: closing the main window releases the
Library's live preview renderer, reopening rebuilds it (45 to 48 MiB less while
closed). This also fixes the animated preview that stayed frozen after reopening,
a defect present in 0.9.0. The placeholder briefly visible during the rebuild is
accepted behavior and needs no further optimization
([preview renderer](docs/LIBRARY-PREVIEW-MEMORY.md#abnahme)).

Candidates, memory (separate observations; do not add up their figures):

- The graphics memory of every running frame loop, extra drawables of static
  wallpapers after a redraw, process memory and the transition picture remaining
  after wallpaper changes and the lifecycle of the refraction texture pool
  ([open points](docs/SLIME-PERFORMANCE.md#offene-punkte)).
- The unexplained difference between manual and benchmark pause readings
  ([0.8.0 record](docs/releases/0.8.0-RECORD.md)).

Candidates, investigations and stability:

- Small maintenance task: a check mode in `scripts/verify-release-vm.sh` for an
  existing CI release artifact, without a new build and a full test run
  ([0.9.0 record](docs/releases/0.9.0-RECORD.md#verification-script)).
- More robust long-term management of temporary editor files: a staging file
  removed from the temporary directory by macOS or another process is lost, since
  no descriptor keeps it
  ([staging files](docs/FLOW-RESOURCE-LIFETIME.md#staging-files-and-descriptors)).
- Widget timer rate and frequent window observers (analysis findings B5, B6).
- Unexplained test observations, to follow up if they recur: one uncaptured
  Starfield authoring failure and two window miniaturize timeouts in
  `WidgetWindowLifecycleTests` in large runs.
- Later Slime performance examinations
  ([details](docs/SLIME-PERFORMANCE.md#mögliche-spätere-untersuchungspunkte)):
  double frame computation in surface flow with depth control, preparation time of
  the largest painted puddle mask, slightly higher CPU in the complex 3.4
  reference scene, and further [benchmarks](docs/BENCHMARKS.md).

Candidates, ease of use and documentation:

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

- Wired setups with several physical displays beyond the tested HDMI setup are
  unverified; tests only simulate them. A library window once not visible after
  wake is unexplained and not proven fixed; investigate only if it recurs
  ([displays](docs/ARCHITECTURE.md#display-changes-and-display-loss)).
- While a playlist activation is pending, editing of the involved playlists stays
  locked until it completes or is cancelled
  ([playlists](docs/ARCHITECTURE.md#cancelling-a-pending-activation)).
- Media transitions: readiness is no confirmed picture on glass, especially for
  web pages; the first preparation of a playlist video still delays its entry
  ([media transitions](docs/ARCHITECTURE.md#media-transitions)).
- A jump back to the previous Space after choosing an editor under
  **Open Editors** was observed, but could not be reproduced afterwards. The cause
  is unexplained; investigate again only if it recurs
  ([windows](docs/ARCHITECTURE.md#windows-and-activation)).
- Custom widget transparency: a future macOS that still accepts the private
  WebView key but ignores it would go unnoticed ([widgets](WIDGETS.md)).
- Web wallpaper scripts may access the network (B1, see [security](SECURITY.md));
  web wallpapers unload during pause.
- Very large GIFs can still need much memory, especially in the Original profile;
  about 839 MiB process memory stayed after Stop with a 4096 × 4096 test GIF, and
  complete release is not proven. Multiple physical displays were not checked
  live ([GIF playback](docs/GIF-PLAYBACK.md#verbleibende-einschränkungen)).
- Possible later examination of the general Apply process, not approved: the file
  check of images and GIFs still runs synchronously on the main thread
  ([GIF playback](docs/GIF-PLAYBACK.md#verbleibende-einschränkungen)).
- The macOS color panel can intermittently fail to deliver a new
  [Starfield color](docs/effects/STARFIELD.md#known-limitation-color-picker-delivery).
- Single frames at scene time zero can show nothing for a Slime spawn rectangle
  ([Slime](docs/effects/SLIME.md)).
- Editor: Cmd+D alert in text fields, no text undo in numeric fields, no Revert or
  Save As for never saved wallpapers, and unconfirmed Starfield/Storm names are
  not applied by mouse delete or duplicate
  ([rejected input](docs/EDITOR.md#rejected-input)).
- One accepted deprecation [warning](CONTRIBUTING.md#compiler-warnings) remains
  in the test code.
