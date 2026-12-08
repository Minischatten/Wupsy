# Slime development history, phases 1 to 3.4.1

> Historical development reports and acceptance results, moved from PROJECT.md.
> Statements such as "next" or "pending" describe the time of writing. The
> current contract, product decisions and the approved plan are in the
> [Slime contract](../effects/SLIME.md). `dist/` paths are local and unversioned.

## Phase 1

Phase 1 is complete and visually accepted, including the Phase 1.1 material
refinement and the Phase 1.2 filament retraction. The accepted material uses
analytic normals derived from the filament and drop shapes for softer, localized
reflections. The project maintainer also visually accepted the post-release geometry,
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
[Slime contract](../effects/SLIME.md).

The targeted run on a Mac Studio with Apple M4 Max passed 51 tests with zero
failures. One optional generated-project test was skipped because its fixture
environment was absent. The two-layer Slime fixture completed Metal rendering
and confirmed on-screen presentation. A final run of all ten Slime tests passed,
including the updated Metal pixel and presentation checks. Formatting and Git
diff checks passed.

The signed ARM64 development Release app is at
`dist/slime-phase-2/Wupsy.app`. Bundle metadata, ad-hoc signature, English and
German localization, and the 14 Slime labels in each built language were
verified. The project maintainer accepted the integrated editor and desktop workflow.

### Phase 2.1

Slime now has an independent native SDR reflection color below the material
color. Omission in WSS retains the Phase 2 highlight RGB (0.87, 0.97, 0.93), and
saving omits that default. Nondefault values round-trip and are rejected by
older strict Slime readers. See the [Slime contract](../effects/SLIME.md).

Five Metal frames of the synthetic two-layer scene matched Phase 2 byte for
byte on the Mac Studio with Apple M4 Max. All 20 focused Slime and WSS codec
tests passed, including on-screen Metal presentation, material color and alpha
checks, the AppKit inspector color well, independent layer settings, undo/redo,
and save/reopen. Formatting and Git diff checks passed. The verified ARM64
development Release app is at `dist/slime-phase-2.1/Wupsy.app`, with valid
ad-hoc signature and all 15 Slime labels in both languages. The project maintainer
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
The project maintainer could not reproduce a sustained stall during intensive editing,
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
`dist/slime-phase-2.2B/Wupsy.app`. The project maintainer visually accepted the new
filament geometry and independent fall direction. Phase 2.2 B is complete.

At the project maintainer's request, Phase 2.2 D precedes Phase 2.2 C. Duplicate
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
The project maintainer accepted Phases 2.2 D and D.1. Duplicates are independent and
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
`dist/slime-phase-2.2C/Wupsy.app`. See the [Slime contract](../effects/SLIME.md).
The project maintainer manually accepted Phase 2.2 C. The independent cycles meet
the visual requirements.

Phase 2.2 E expands Slime fall distance using the scene span along the fall
axis and the longitudinal transform scale. Long falls extend the minimum
cycle as needed and preserve the existing acceleration. Disjoint quads keep
the gap between the attachment and the drop out of fragment work. See the
[Slime contract](../effects/SLIME.md). All 32 focused tests passed, including
long-fall Metal pixel checks and confirmed presentation of the synthetic tall
scene on Apple M4 Max. Formatting, Git diff, ARM64 bundle metadata and the
ad-hoc signature were verified. The development Release app is at
`dist/slime-phase-2.2E/Wupsy.app`. The project maintainer accepted the extended fall
distance, including long falls.
The review found that local Slime units made it difficult to predict where
drops would reach in the image.

Phase 2.2 E.1 stores the fall distance in scene pixels and converts it to the
local cap at render time. The existing acceleration, fade and cycle
calculation still use local units. The Inspector's upper bound uses the
canvas projection along the fall direction. See the [Slime contract](../effects/SLIME.md)
and the [equal-distance fixture](../../Test-Wallpaper/WSS-Slime-Fall-Pixels-v1/scene.wss.json).
All 32 targeted tests passed, including Metal pixel comparisons at two
output resolutions and confirmed screen presentation on Apple M4 Max.
Formatting, Git diff, ARM64 bundle metadata, the ad-hoc signature and both
localized labels were verified. The development Release app is at
`dist/slime-phase-2.2E.1/Wupsy.app`.
The project maintainer manually accepted the scene-pixel distance in E.1.

Phase 2.2 E.2 measures the projected drop endpoint from the anchor center
and stores filament length, reference width and reference drop diameter in
scene pixels. The pad transform sets the attachment dimensions separately.
See the [Slime contract](../effects/SLIME.md) and the
[800-pixel fixture](../../Test-Wallpaper/WSS-Slime-Spatial-v1/scene.wss.json).
The 32 targeted tests passed, including Metal pixel checks and confirmed
presentation on Apple M4 Max. The localized inspector labels, ARM64 bundle
and ad-hoc signature were verified. The development Release app is at
`dist/slime-phase-2.2E.2/Wupsy.app`. The project maintainer manually accepted Phase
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
[editor documentation](../anleitungen/EDITOR.md).

All 84 focused regression tests passed on Apple M4 Max, including confirmed
Metal presentation in the normal and expanded preview, a pending backward
step across a window transfer, pixel comparisons for all nine analytic
effects, and desktop pause and Library preview coverage. The project maintainer
manually accepted forward and backward stepping, Slime and Music Notes
timing, transfers between preview windows, and resuming playback.

Phase 2.2 F.1 keeps the playback button icon-only in both preview sizes.
Both focused regression tests passed on Apple M4 Max, covering playback
toggles, window transfers, localization and frame stepping. The project maintainer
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
- The Phase 3.4 results were accepted on Nov 28. The next regular intermediate CI run is due and is triggered by the project maintainer.

Phase 3.1 adds the Direct Drop mode to the existing Slime layer. The default
Hanging Thread keeps its accepted cycle. Both modes share the anchor, material,
fall direction and anchor-relative endpoint. Direct Drop grows a short bulge at
the pad, then evaluates one falling drop from scene time. The inspector hides
the filament dimensions in this mode and preserves them for a later switch.

The synthetic [Direct Drop fixture](../../Test-Wallpaper/WSS-Slime-Direct-Drop-v1/scene.wss.json)
covers light and dark backgrounds, several fall directions and a Hanging
Thread reference. On Apple M4 Max, 32 fixed-time Metal images matched the
previous Hanging Thread renderer byte for byte. The final run passed all 40
focused regressions, including confirmed Direct Drop presentation after frame
steps in both editor preview sizes, window transfer and exact resume timing.
The verified ARM64 development Release app is at
`dist/slime-phase-3.1/Wupsy.app`.

The project maintainer manually accepted the Direct Drop behavior in Phase 3.1.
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

The project maintainer manually accepted the Inspector units and the editor toolbar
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

The project maintainer manually accepted the Direct Drop mode, the Inspector units,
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

The synthetic [overlap fixture](../../Test-Wallpaper/WSS-Slime-Overlapping-Drops-v1/scene.wss.json)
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

The project maintainer manually accepted the fixed interval and the livelier
appearance from overlapping falls, the context-sensitive Inspector and
the unchanged Automatic Cycle. Phases 3.2 and 3.2.1 are complete.
Phase 3.3 follows. 3.3 A to 3.3 D.1 are complete.

### Phase 3.3 planning

Phase 3.3 is split into four tasks, with 3.3 D as a possible addition. Each is
implemented only after the project maintainer approves it explicitly.

- **3.3 A, deterministic time variation.** Optional variation of the gaps
  between drop events for point sources in both Slime modes. Fixed Drop
  Interval gets a percentage variation, with 0% retaining the current
  timing exactly. Automatic Cycle gets an optional variable idle wait
  without overlapping cycles. Formation, release, retraction, fall
  acceleration, direction, distance, material and drop size stay unchanged.
  The schedule is evaluated from scene time alone, without playback history
  or a history that grows with the scene runtime. Existing minimum intervals
  and the budgets of eight falls per source and 64 per scene hold at maximum
  variation and are not raised. The project maintainer approved the jittered grid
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

Final product decisions of the project maintainer:

- Events use a seeded, jittered regular grid. Fixed Drop Interval offers
  0…50% variation; Automatic Cycle offers a separate maximum extra wait in
  scene seconds that only lengthens cycles. Both are stored independently and
  0 keeps the previous code path.
- Rejecting invalid combinations stays: validation uses the shortest spacing,
  the budgets of 8 and 64 falls are unchanged, nothing is adjusted silently.
- Event 0 may start before scene time zero; there are no negative indices.
- One shared `variationSeed` per layer serves time now and size and start
  position later, through separate hash streams. The hash is a persisted
  contract in the [Slime contract](../effects/SLIME.md).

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
[time variation fixture](../../Test-Wallpaper/WSS-Slime-Time-Variation-v1/scene.wss.json)
and the development Release app under `dist/slime-phase-3.3A/` were used for
manual acceptance. The 156 tests include a Metal check that equal seeds give
equal pixels and a changed seed does not. Formatting lint, `git diff --check`,
the arm64 Release build of version 0.8.0 (4), bundle verification and the
ad-hoc signature check passed. The complete test suite and GitHub CI were not
run.

The project maintainer manually accepted the deterministic time variation, both
timings and the numeric seed on Nov 28, without further corrections. Phase
3.3 A is complete.

### Phase 3.3 B, deterministic size variation (complete)

Implemented on `41d0d37`. Contract:
[size variation](../effects/SLIME.md#size-variation). Time model, spatial
semantics and the budgets of 8 and 64 falls are unchanged. With 0% variation the
previous behavior is retained completely.

The project maintainer manually accepted the deterministic size variation and the
actual size range in the Inspector on Nov 28.

Confirmed product decisions of the project maintainer (Nov 28):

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
synthetic [size variation fixture](../../Test-Wallpaper/WSS-Slime-Size-Variation-v1/scene.wss.json)
and the Release app under `dist/slime-phase-3.3B/` were used for manual
acceptance. Formatting lint, `git diff --check`, the arm64 Release build of
version 0.8.0 (4), bundle verification and the ad-hoc signature check passed.
The complete test suite and GitHub CI were not run. Performance remains Phase
3.4.

### Phase 3.3 C, rectangular spawn region (complete)

Implemented on `40ba335`. Contract:
[spawn region](../effects/SLIME.md#spawn-region). Time model, budgets of 8 and
64 falls and the renderer architecture are unchanged. Point is the default.

The pre-implementation check found that the attachment pad is always drawn, so
changing start positions would have made it jump. Canvas editing needed no
larger rework. Confirmed product decisions of the project maintainer (Nov 28):

1. In rectangle mode each event has its own pad at its seeded start position.
   It fades in gently and out after the release: no position jumps, abrupt
   transitions or permanently remaining pads. Overlapping events keep their own
   positions. The point source is unchanged.
2. In rectangle mode the canvas handles edit position, size and rotation of the
   region. Pad size is set only in the inspector. Pad and region rotate
   together; the scene fall direction is independent. Resizing the region
   changes neither pad size nor drop size.

The project maintainer accepted the rectangular start region functionally on Nov 28;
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
[spawn region fixture](../../Test-Wallpaper/WSS-Slime-Spawn-Region-v1/scene.wss.json)
and the Release app under `dist/slime-phase-3.3C/` were used for manual
acceptance. Formatting lint, `git diff --check`, the arm64 Release build of
version 0.8.0 (4), bundle verification and the ad-hoc signature check passed.
The complete test suite and GitHub CI were not run. Canvas dragging was tested
through the gesture and document code, not by hand. Performance remains Phase
3.4.

### Phase 3.3 D, rectangular start region for hanging filaments (complete)

Implemented on `b2500f4`. The project maintainer accepted it manually on
Nov 28: the regions work and look as expected, including the fade of the pad over
0.5 animation seconds after the filament has fully retracted. The known 3.3 C
limitations stay accepted for now. The acceptance found the preview issue handled
in [3.3 D.1](#phase-33-d1-black-image-on-resume-complete).
Contract: [spawn region](../effects/SLIME.md#spawn-region), including the
[lifetime of an event](../effects/SLIME.md#lifetime-of-an-event).

The pre-implementation check found that time model, minimum intervals, renderer
architecture and the budgets of 8 and 64 falls can stay unchanged. Positions
use the existing `SLPX`/`SLPY` streams and seed; there are no new fields.

Product decision of the project maintainer (Nov 28): a rectangle that a hanging layer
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
[hanging region fixture](../../Test-Wallpaper/WSS-Slime-Hanging-Region-v1/scene.wss.json)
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
[preview architecture](../ARCHITECTURE.md#workspace-gestures-and-close).
Player renewal, playhead handling and pause behavior are unchanged. Temporarily
one extra view with its drawables exists. Replacements during a window transfer
are unchanged.

The project maintainer accepted the correction manually on Nov 28: the black image no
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
[Slime performance report](../SLIME-PERFORMANCE.md). It is the reference for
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
- The project maintainer accepted the results on Nov 28: no Slime optimization.

Scenes come from
`scripts/generate-wss-slime-performance-fixtures.py`. Preview, offscreen and
long-run values used a temporary test harness that is not part of the
repository. Raw data, harness, original tools and scenes are not versioned. The
full test suite and GitHub CI were not run.

Phase 3.4.1 corrected the offscreen table of the report (two delta columns and
the 640 × 360 column used a different statistic than the 2560 × 1440 column;
recalculated from the raw data, no new measurement) and added
`scripts/benchmark-slime.py` with the profiles quick (about 2 min), compare
(about 13 min) and full (about 26 min), see
[short benchmarks](../BENCHMARKS.md). No product code changed.

The project maintainer accepted Phases 3.4 and 3.4.1 on Nov 28, including these
limits:

- The data shows no Slime-related need for optimization on the tested hardware.
- The reusable benchmarks measure the desktop only.
- The profile durations are estimates. No profile has been run in full.
- A short function check (4 measurements) included an interruption and a resume.
- The comparison function has only been checked with a series against itself.

The next development phase is Phase 4, surfaces and Bézier paths.

## Phase 4.1, surface flow prototype

Built on `f4f2ef9` on Nov 29 after the Phase 4 analysis was accepted. The debug
preview gained surface flow with five synthetic paths (straight, S curve, tight
turn, short path, self-crossing). The mode is not part of WSS or the inspector.

Checks on a Mac Studio with Apple M4 Max (debug build, macOS 27.2):

- All 101 tests matching `Slime` passed, among them 8 new flow tests:
  determinism, speed along the arc length, short path, continuity, bounded
  geometry, tiled against single-tile pixels, opacity at overlaps and
  independent material settings.
- A one-time comparison rendered both existing modes (automatic, fixed interval
  with size variation, spawn rectangle; nine times, two materials) before and
  after sharing the shading function: the output was byte-identical.
- The preview launched with surface flow and reported presented Metal
  drawables. Offscreen frames of all paths were inspected; keyboard control and
  the path guide were not operated by hand.
- No performance measurement, no full test suite, no GitHub CI.

Observed limits: turns tighter than half the width merge on the inner side and
can show a fine highlight line there; path parts closer than the width merge;
very long thin segments are sampled coarsely (128 pieces); the prototype
allocates its GPU buffers every frame.

## Phase 4.1.1, material correction

The round material was chosen on Nov 29. The flat trial and its preview key
were removed.

Cause of the fine bright line in tight turns: a rendering artifact, not a
natural reflection. In the crease between two flanks the shader blended
opposing slopes. The result seemed to face the viewer and caught both lights
in a transition about as wide as the blend softness, independent of the
material width. It disappeared at gloss 0. The fix removes reflection only
where the cross-slopes of the blended pieces disagree.

Checks (same Mac, debug build):

- One-time comparison with and without the fix: of 25 preview poses (five paths,
  five moments, 640 x 480) only the mid-path pose of the tight turn changed
  (156 of 5,271 covered pixels). At four times that scale, gloss 0 output was
  identical, and changes stayed at the creases of the tight turn and the
  crossing, with a faint change on the outer side of the turn.
- All 102 tests matching `Slime` passed, among them a new crease test. The
  renderer of the existing modes was not touched in this step.
- The preview launched and reported presented drawables.
- No performance measurement, no full test suite, no Release app, no GitHub CI.

### Acceptance

The project maintainer visually accepted phases 4.1 and 4.1.1 on Nov 29, including the
round material and the corrected reflection in tight turns. The limits listed
for 4.1 remain, except the highlight line fixed in 4.1.1. The tests were not
repeated for the commit because no product code changed after the 102 tests.

## Phase 4.2, shared path editing

Built on `1e5104f` on Nov 29. Path editing now works on `WSSPathLayer`; the
inspector controls moved to `WSSPathControls`. Music Notes is the only path
layer. The path geometry, the renderers, the file format and the surface flow
prototype were not changed.

Checks (Mac Studio M4 Max, debug build):

- One-time comparison against `1e5104f`, byte-identical: 25 offscreen frames of
  the path fixture (as stored, with staff lines, with perspective, anchored
  single symbol, linear; five times each) with the encoded models, eight German
  light-appearance inspector snapshots (linear, path, editing, anchor selected
  for the open and the closed layer) and four overlay drawings.
- 153 targeted tests passed (Music Notes, shared path editing, invalid editor
  input, canvas transforms, surface flow, effect localization), among them 6 new
  ones. In the first run one new test failed because it expected a drag to be
  locked in the document; drags are refused at the canvas, as before, and the
  corrected tests check that.
- No full test suite, no performance measurement, no GitHub CI.

The project maintainer manually accepted phase 4.2 on Nov 29 with the existing Music
Notes functions: editing existing paths, adding anchors, smoothing and moving,
saving, running and paused Live Preview, and single frame steps in both
directions. No visible regression was found. The tests were not repeated for
the commit because no product code changed after them. Open for 4.3: the Slime
movement rectangle transform.

## Phase 4.3, surface flow integration

Built on `0de1b25` on Nov 29. Surface flow became the third Slime mode with the
shared path editing, the movement rectangle transform, WSS keys, inspector,
resting pose for Canvas and thumbnails and the
`WSS-Slime-Surface-Flow-v1` fixture. The prototype's visual behaviour was taken
over; speed 0 now shows a resting segment instead of the start bead, and speeds
between 0 and 1 px/s are rejected. The renderer now uses one buffer per segment
and frame instead of three, and honours the output crop.

Checks (Mac Studio M4 Max, debug build, macOS 27.2):

- One-time comparison against `0de1b25`, byte-identical: for eleven falling-mode
  Slime fixtures and the Music Notes path fixture the encoded manifest, six
  playback frames, the static Canvas frame and the thumbnail, plus five Slime
  inspector snapshots.
- Broad targeted run of 496 tests (Slime, Music Notes, shared path editing,
  editor input, preview, canvas, localization, duplication, scene) with
  `WUPSY_REQUIRE_METAL_PRESENTATION=1`. Only schedule and fall tests in three
  Slime files failed, because they iterated over all modes. They now iterate
  over the two falling modes. The following run of all 116 tests matching
  `Slime` passed.
- New tests cover format and strict validation, mode switching, path editing,
  rectangle transform with save and reopen, duplication, determinism, speed 0,
  rendering, resource reuse and real Metal presentation, window transfer and
  frame steps.
- Playback, thumbnail and inspector images were inspected. No manual operation
  of the app, no full test suite, no performance measurement, no GitHub CI.

The project maintainer manually accepted phase 4.3 on Nov 29, including the handling of
invalid input and the resulting save restrictions. The deviations and product
decisions of the report were accepted.

Test clarification before the commit: no test failure remains open. The 18
restricted loops are in the fixed interval, size variation and time variation
tests, and each checks falling drops, their schedule, capacity, variation or the
inspector controls of those settings. No general Slime test was narrowed, and
the format round trip of the surface flow tests covers all three modes. The 496
tests were not repeated; that run had no failure outside these three files, and
no product code changed after it.

## Phase 4.4, several surface flow segments

Built on `5a9d449` on Nov 29. Surface flow gained the automatic cycle with extra
wait, a fixed interval with variation, width variation with the shared seed, the
limits of 8 segments per layer and 32 per scene, joint drawing of the segments
of a layer and the `WSS-Slime-Surface-Flow-Multi-v1` fixture. The piece limit
stayed at 128 instead of 48.

Overlaps: drawing the segments as pieces of one shape added no opacity but
left hard edges where the front of a segment lay on another. They are now
blended per segment. A synthetic measure of the largest neighbor step at such a
front fell only from 29 to 23 of 255; in the fixture the outlines are visibly
softer. A soft contour remains and is left to visual acceptance.

Checks (Mac Studio M4 Max, debug build, macOS 27.2):

- One-time comparison against `5a9d449`, byte-identical: for the surface flow
  fixture, eleven falling-mode Slime fixtures and the Music Notes path fixture
  the encoded manifest, playback frames, the static Canvas frame and the
  thumbnail; for surface flow also four size, speed and offset variants.
- Broad targeted run: 513 tests passed with
  `WUPSY_REQUIRE_METAL_PRESENTATION=1`, before the blending of segments was
  changed.
- After that change all 137 tests matching `Slime`, `SurfaceFlow` or
  `SeveralFlow` passed with the same setting. In one earlier run of this set,
  and once more repeated alone, the three window transfer tests reported no
  confirmed Metal presentation, including the two for falling modes; they passed
  in the final run without a code change in their paths. The Mac was in use.
- Playback and inspector images were inspected. No manual operation of the app,
  no full test suite, no performance measurement, no GitHub CI.

## Phase 4.4.1, merged overlap

The project maintainer accepted the function of 4.4 on Nov 29 but not yet the look of
overlaps, which could read as several bodies on top of each other. A merged
rendering was added beside the existing one for comparison, with a temporary
keyboard switch.

Checks (same Mac, debug build):

- The existing rendering is byte-identical to a reference taken before the
  trial: nine playback times and the thumbnail of every Slime and Music Notes
  fixture.
- New tests: no difference without overlap, only small added coverage and no
  added opacity, no tile seams, gradual begin and end of an overlap, eight
  segments, the switch and its redraw of a paused preview. While writing them a
  fading segment was found to change visibility abruptly in the merged
  rendering, and a later change altered segments without overlap; both fixed.
- A run of 296 tests matching `Slime`, `SurfaceFlow`, `SeveralFlow`,
  `MusicNotes` or `Localization` with `WUPSY_REQUIRE_METAL_PRESENTATION=1`,
  before the last shader corrections, had three window transfer tests with no
  confirmed Metal presentation, two of them for falling modes. The immediate
  repetition of the 21 transfer and frame step tests passed. This is the same
  unexplained observation as in 4.4; covered test windows remain only an
  assumption. The final run of all 144 tests matching `Slime`, `SurfaceFlow` or
  `SeveralFlow` passed with the same setting.
- Comparison images for separate, touching, slightly and strongly overlapping,
  differently wide, tightly curved, translucent, matte and glossy segments and
  layer 4 of the fixture were inspected. Small kinks in the contour remain at
  some junctions of the merged rendering.
- No full test suite, no performance measurement (4.6), no GitHub CI.

### Decision and acceptance

The project maintainer compared both renderings on Nov 29, chose the merged one (B)
and accepted phases 4.4 and 4.4.1, including the occasional small contour kinks.
The previous overlap rendering, the keyboard switch, its notice and its strings
were removed; the path for single segments was kept. No further visual change
was made.

Checks after the removal:

- The output is byte-identical to the merged rendering before the removal: eleven
  playback times and the thumbnail of every Slime and Music Notes fixture.
- 295 tests matching `Slime`, `SurfaceFlow`, `SeveralFlow`, `MusicNotes` or
  `Localization` ran with `WUPSY_REQUIRE_METAL_PRESENTATION=1`. Four failed.
  Three assertions in two older overlap tests described the removed rendering:
  two identical segments on top of each other no longer look like one, and a
  large, nearly invisible synthetic segment already rounds the contour of a
  visible one. Real segments never coincide and fade only while small. The tests
  now check opacity and area, and births and ends within real overlaps frame by
  frame.
- The fourth was one window transfer test of a falling mode with no confirmed
  Metal presentation. The following run of the 27 flow overlap, schedule and
  transfer tests passed. This observation remains unexplained.
- No full test suite, no performance measurement, no Release app, no GitHub CI.

## Phase 4.5, drip at the path end

Approved on Nov 29, starting from `8b84efc`. The optional end behavior was added
to surface flow; the contract is in the [Slime document](../effects/SLIME.md#drip-at-the-path-end).

Found on the way: surface flow had ignored the path direction `reverse` since
step 4.3, although its contract, the inspector, the arrow and the 4.3 report
said otherwise. It now applies. Stored reverse flow layers therefore run the
other way than before; forward layers are unchanged. Among the internal test
wallpapers this affects layer 5 of `WSS-Slime-Surface-Flow-v1` ("Reverse,
wide"), which had run forward; no other earlier fixture stores `reverse` for
surface flow. No migration, as the format is unpublished.

A first transition, built from a few large round pieces, showed hard seams and a
separate small ball. It was replaced by chains of closely spaced pieces that
draw out as one surface before narrowing. A faint highlight can remain where
the thread meets the drop shortly before it parts.

Checks (same Mac, debug build):

- With all paths forward, eleven playback times and the thumbnail of every
  earlier Slime and Music Notes fixture are byte-identical to `8b84efc`.
- 346 tests matching `Slime`, `SurfaceFlow`, `SeveralFlow`, `MusicNotes`,
  `Localization`, `Inspector` or `WSSPreview` passed with
  `WUPSY_REQUIRE_METAL_PRESENTATION=1`, including the new drip tests and a drip
  frame step and window transfer test. The sporadic missing presentation after a
  window transfer did not occur in this run; it remains unexplained.
- Rendered stills of the transition and of the new fixture were inspected. No
  manual operation of the app, no full test suite, no performance measurement
  (4.6), no GitHub CI.

## Phase 4.5.1, timing label

The project maintainer accepted the function and look of 4.5 on Nov 29 and asked for one
wording change before closing it: the timing "Fixed Interval" / "Fixed Drop
Interval" is now "Emission Interval" in all three Slime modes, as the old name no
longer fitted with interval variation. The drop interval field of the falling
modes, the messages and the guides follow. Only text changed; `fixedInterval`,
`dropInterval`, timing and pictures are as before.

The reverse direction regression test now renders the layer and follows the
picture: reversed material moves from the last anchor towards the first.

Checks (same Mac): 193 tests matching `WSSSlimeFlow`, `WSSSlimeSurfaceFlow`,
`WSSSlimeFixedInterval`, `Variation`, `SpawnRegion`, `Localization` or
`Inspector` passed with `WUPSY_REQUIRE_METAL_PRESENTATION=1`. With the reversal
temporarily disabled the new reverse test failed as expected. No full test
suite, no performance measurement, no GitHub CI.

### Acceptance

The project maintainer manually accepted 4.5 and 4.5.1 on Nov 29: the transition from
the surface flow to the falling drop, all wording changes including "Emission
Interval (s)" in all three modes, and the reverse direction fix with its render
regression test. A step 4.5.2, perspective control for Slime, was added before
4.6.

## Phase 4.5.2, perspective

An analysis on Nov 29, without any change to the repository, recommended sharing
values, format and controls with Music Notes, scaling width, length and speed of
surface flow locally, and leaving the falling modes alone. The project maintainer
accepted these recommendations provisionally and approved a prototype.

### 4.5.2 A, visual prototype

Added to the debug preview only. The flow geometry and renderer got hooks that
are inactive without a perspective; the material and local merge width live in a
separate compile variant of the shader. The WSS format and inspector are
unchanged.

Checks (same Mac, debug build):

- Eleven playback times and the thumbnail of every Slime and Music Notes fixture
  are byte-identical to `f267e52`.
- New tests for neutral, equal and nearly equal factors, the closed form against
  numeric integration, running times, local scaling, reverse direction, the drop
  transition, determinism, the shader variant with neutral values, material
  compensation and local merge width.
- 72 tests matching `WSSSlimeFlow`, `WSSSlimeSurfaceFlow`, the flow frame step
  tests and the two Music Notes perspective tests passed with
  `WUPSY_REQUIRE_METAL_PRESENTATION=1`.
- Rendered comparison images were inspected, and the preview was started once
  and presented its first frames. No manual operation, no full test suite, no
  performance measurement, no GitHub CI.

The project maintainer accepted the prototype on Nov 29: width, length and speed (C),
no width-only option, no artificial minimum size, and both materials as a user
switch, attenuation being the default.

### 4.5.2 B, integration

The prototype math and shader values moved into the regular surface flow; the
comparison variants and preview keys were removed. The shader variant of the
prototype became part of the one shader. The contract is in the
[Slime document](../effects/SLIME.md#perspective).

Checks (same Mac, debug build):

- Eleven playback times and the thumbnail of every earlier Slime and Music Notes
  fixture are byte-identical to `f267e52`.
- New tests cover format, numerics, direction, materials, local merge, drip,
  timing and budgets, Canvas poses, editor and inspector, and a perspective
  frame step and window transfer test.
- 359 tests matching `Slime`, `SurfaceFlow`, `SeveralFlow`, `MusicNotes`,
  `Localization`, `Inspector` or `WSSPreview` ran with
  `WUPSY_REQUIRE_METAL_PRESENTATION=1`; three window transfer tests reported no
  confirmed Metal presentation (hanging region, filament and surface flow), as
  did an immediate repetition. Later the five transfer tests passed on a copy of
  `f267e52` and twice on the new state, without any code change. The cause
  remains unknown. No test waits were changed.
- Rendered playback, Canvas, thumbnail and inspector images were inspected. No
  manual operation of the app, no full test suite, no performance measurement
  (4.6), no GitHub CI.

The project maintainer accepted 4.5.2 B on Nov 29, functionally and visually, with no
visible flicker even at 100% → 10%.

### 4.5.2 B.1, keyboard hints

The path editing removes the selected anchor with key codes 51 (⌫) and 117 (⌦).
The hint shared by Music Notes and Slime and the guides now name exactly these;
the keyboard handling is unchanged. 117 tests matching `WSSMusicNotesPath`,
`Localization` or the shared Slime path editing passed, including a new check of
Forward Delete. Closed paths, an open arc template and depth control were only
analyzed. The unconfirmed Metal presentations of 4.5.2 B and their passing
repetitions stay documented above, with no known cause.

### 4.5.2 B.2, open arc template

The project maintainer accepted the analysis largely: no closed Slime paths for now, an
open three quarter circle for Slime only, and depth control next as a separate
visual prototype. The arc is built from the ellipse anchors as a circle in the
movement rectangle, so no format change was needed.

Checks: 187 tests matching `WSSSlimeOpenArc`, `WSSSharedPathEditing`,
`WSSMusicNotes`, `WSSSlimeSurfaceFlow`, `WSSSlimeFlowPerspective` or
`Localization` passed. Eleven playback times and the thumbnail of every earlier
Slime and Music Notes fixture are byte-identical to `f267e52`. No full test
suite, no performance measurement, no GitHub CI.

### Acceptance of 4.5.2

The project maintainer manually checked and accepted on Nov 29 the perspective control,
both materials, the open arc template and the corrected keyboard hints, that is
all of 4.5.2 A, B, B.1 and B.2. The window transfer tests that reported no
confirmed Metal presentation, and their later passing repetitions on both the
earlier and the new state, remain unexplained.

## Phase 4.5.3 A, depth control prototype

Approved on Nov 29 from `86c161f`, as a visual prototype in the debug preview.
Surface flow is split per pixel by path position into a draw behind and one in
front of a synthetic image, so that without an image both equal one draw. Two
merge variants across sides are offered: one shared surface (A), or one surface
per side whose pieces reach a margin past each change (B).

Checks (same Mac, debug build):

- Eleven playback times and the thumbnail of every Slime and Music Notes fixture
  are byte-identical to `86c161f`.
- 7 prototype tests: split without image against one draw (translucent, all
  scenes and settings), whole bodies with separate merging, variants differing
  only at crossings of different sides, covering by opaque and translucent
  images, drop sides, geometric progress with perspective and reverse, and
  determinism and keys.
- 90 tests matching `WSSSlimeDepth`, `WSSSlimeFlow`, `WSSSlimeSurfaceFlow`,
  `WSSSlimeOpenArc`, `WSSMusicNotesDepth`, flow frame steps and the surface flow
  window transfer passed with `WUPSY_REQUIRE_METAL_PRESENTATION=1`; no missing
  presentation occurred.
- Rendered stills were inspected, and the preview was started once and presented
  its first frames. No manual operation, no full test suite, no performance
  measurement, no GitHub CI.

The project maintainer accepted the prototype on Nov 29 with the separate merging (B),
including the added opacity where different sides overlap.

## Phase 4.5.3 B, depth control

Variant B moved into the regular surface flow; the prototype, its preview keys and
variant A were removed. The Music Notes depth data and inspector controls are
shared; the contract is in the [Slime document](../effects/SLIME.md#depth-control).
Music Notes has no change markers on the Canvas, so numbered ticks were added for
Slime only.

Checks (same Mac, debug build):

- Eleven playback times and the thumbnail of every earlier Slime and Music Notes
  fixture are byte-identical to `86c161f`.
- New tests: strict storage, routing only for active surface flow, an unchanged
  surface under a transparent image (with perspective, reverse, drip, several
  segments and tight turns), covering by opaque and translucent images, separate
  merging at a crossing, geometric progress and drop side, Canvas poses and
  ticks, editor reference handling, the shared inspector, the fixture thumbnail,
  Metal presentation and a depth frame step and window transfer test.
- 378 tests matching `Slime`, `SurfaceFlow`, `SeveralFlow`, `MusicNotes`,
  `Localization`, `Inspector`, `WSSPreview` or `LayerDuplication` passed with
  `WUPSY_REQUIRE_METAL_PRESENTATION=1`; no presentation was missing this time.
- Rendered playback and Canvas images of the fixture were inspected. No manual
  operation of the app, no full test suite, no performance measurement (4.6), no
  GitHub CI.

### Acceptance of 4.5.3

The project maintainer manually checked and visually accepted on Nov 29 the regular
depth control, that is all of 4.5.3 A and B, including the numbered ticks and the
widened resting segments on the Canvas.

The plan changed: reactive puddles come before the final performance measurement
4.6; masks and light refraction are deferred as optional extensions that the
first complete Slime version does not need. The investigation of the missing
Metal presentations follows the final measurement and stays open although the
last run passed completely.

## Phase 5.1 A, puddle material prototype

After the read only puddle analysis and its supplement on painted shapes, the
puddle architecture was accepted in principle: own layer type, generated and
painted shapes on one mask based surface with distance field, height profile and
the Slime material. 5.1 A adds only the resting shape and material to the debug
preview, with eight synthetic shapes.

Findings during development: three sine waves as surface undulation looked like
a regular grid and were replaced by seeded value noise; the pixel contour of
the mask showed as stripes in the rim reflections until the height was smoothed
slightly; a slight lean of the lying surface keeps wide flat areas darker so
that the lit rim stands out. The shared material function is unchanged.

Checks: new puddle tests (11) and all Slime tests (183 together) passed with
required Metal presentation; 17 Slime and Music Notes reference renderings
(without the depth fixture, which needs image assets) were byte identical to the
4.5.3 state.

### Acceptance of 5.1 A

The project maintainer visually accepted the material prototype in principle, with the
common mask based surface for generated and painted shapes.

## Phase 5.1 B, reactive puddle prototype

Direct drops hit the prototype puddle, sink and cause a viscous reaction; eleven
situations in the debug preview. The padding of the surface field grew from 4 to
10 px for the contour bulge and the merging meniscus. The heavy reaction variant
was strengthened after it hardly differed from rest.

Checks: puddle tests (24) passed; 18 Slime and Music Notes reference renderings,
now including the depth fixture, were byte identical to a build of the committed
state 6e58da2.

### Acceptance of 5.1 B

The project maintainer visually accepted the reactive prototype in principle and liked
all three reactions. Round waves on flat puddles and drops falling through the
puddle over budget were to be improved before the integration.

## Phase 5.1 B.1, wave perspective and drops over budget

Added the wave perspective, the short absorption of drops over budget and the
restriction of the drop lists to the drops each pass can use. New situations:
a round puddle and twelve nearly simultaneous impacts.

Checks: puddle tests (29) passed; 18 reference renderings including the depth
fixture were byte identical to the committed state 6e58da2.

### Acceptance of 5.1 B.1

The project maintainer visually accepted the prototypes 5.1 A, B and B.1, including the
documented limits.

## Phase 5.2, regular Slime Puddle layer

The puddle became a layer type with the generated shape, in the editor, preview,
thumbnail and desktop. The debug material view and the two distance based height
methods were removed; the reactive drop view stays for 5.3. The contour of the
prototype generator is unchanged apart from a floor for very deep lobes and a
smaller margin for small puddles; the default seed and settings of new layers
are chosen by the editor.

Checks: puddle tests and targeted editor, Slime, Music Notes and library tests;
18 reference renderings including the depth fixture byte identical to 6e58da2.
Test wallpaper: `Test-Wallpaper/WSS-Slime-Puddle-v1`.

### Acceptance of 5.2 and name correction 5.2.1

The project maintainer manually checked and accepted the regular puddle layer,
functionally and visually, including the briefly approximated display during
shape preparation. 5.2.1 changed only the German name from „Slime-Pfütze“ to
„Schleimpfütze“. Phases 5.1 A to 5.2.1 were committed together.

## Phase 5.3 A, shared falling drop events

Phase 5.3 was split into 5.3 A (events), B (hits) and C (reactions). 5.3 A added
`WSSSlimeDropSources` without a visible change. The renderers now take their
event ages, durations and drip fall from shared functions, so that the events
cannot drift from the drawing.

The existing test with an extreme scene time found a crash that the new grid
index of the unvaried cycles had introduced; the index is bounded now. Checks:
all Slime and Music Notes tests (300) passed with required Metal presentation,
and 19 reference renderings, including the depth and puddle fixtures, were byte
identical to af46f0f.

## Phase 5.3 B, hits and taking up drops

The project maintainer accepted 5.3 A and decided: only sources above a puddle reach it,
and a puddle's depth side follows from its place relative to the target image.

For a front depth drop the puddle lies above the image and therefore above the
drop's own drawing step. Handing the drop over at its first touch of the
material resolves this without any visible change. A first version of the
distance beyond the field overestimated it and moved the handover to the
contact; it is a lower bound now. The prototype's rule for a cut off stretch
also rejected short stretches by their random scatter; the regular rule applies
it only where the fall distance cuts.

### Phase 5.3 B.1, rotation handle

The manual check found that the puddle could not be turned with the mouse. The
shared handle geometry returned only corners and edges for layers that resize at
their edges, without a rotation handle; the fifth handle, the bottom edge, was
drawn round and stemmed from the top, and resized. No earlier layer type had
both edge resizing and rotation. The rotation handle now follows all resize
handles. A regression test drives the Canvas with mouse events.

### Acceptance of 5.3 A, B and B.1

The project maintainer accepted 5.3 A technically, 5.3 B functionally and visually
including its hit, layer and depth rules, and after 5.3 B.1 the corrected
handles: the rotation handle looks and behaves like that of image layers. A
rotation handle outside the visible canvas is an accepted limit. The three
steps were committed together. 5.3 C is the next approved step.

## Phase 5.3 C, impact reactions

The accepted reactions of 5.1 B and B.1 moved into the regular puddle, with
inspector settings and optional file keys. The reaction prototype of the debug
preview was removed; its synthetic shapes became test shapes.

Checks: 717 targeted tests passed (one optional skipped) with required Metal
presentation; 19 reference renderings including the depth, puddle and hit
fixtures were byte identical to 29fa6fa.

### Acceptance of 5.3 C and label correction 5.3 C.1

The project maintainer manually accepted the reactions, visually and functionally, with
all settings, variants, defaults and budgets. 5.3 C.1 changed only the switch
label to „Auf Tropfen reagieren“ / “React to Drops” and added its tooltip.
Next is 5.4.

## Phase 5.4, custom puddle shapes

The existing scalar mask mechanisms (bitmap, immutable generations, brush
transaction, canvas session, overlay, mask menu, model undo) gained a puddle
slot instead of a second editor. New is only what differs: a hard brush in scene
pixels, a chosen eraser, a brush toggle instead of direct paint, the shape mode
and the paint area extension. Extending needs no change of the mask or transform
architecture, because the rectangle and whole mask pixels grow together; it was
integrated directly. Prepared surfaces are cached by mask content as well,
because equal relative paths of two wallpapers may hold different masks.

A drop falling through a hole is taken by material further down its path, as the
established rule says: the first sufficiently large stretch.

Checks: 885 targeted tests passed (one optional skipped) with required Metal
presentation; 22 reference renderings of all earlier Slime and Music Notes
fixtures were byte identical to 9e24187.

A single release measurement of one surface preparation: about 7 ms for a
340 × 160 puddle, 70 to 80 ms around 1000 × 500 and 160 ms at the 1024 × 1024
texture limit. PNG encoding of the mask added 4 to 14 ms. This is not the
planned performance measurement.

Observation for the later Metal presentation investigation, reported with the
5.4 order: in earlier local runs the project maintainer routinely clicked Safari back
to the front after Wupsy test windows appeared. In the latest runs the test
windows were deliberately left alone, and no missing presentation confirmation
has been reported since. This supports the assumption of a dependency on window
visibility or activation but does not prove it. The investigation has to
distinguish: a test expecting a really visible window; establishing and
verifying that precondition reliably; behaviour when covered or activated in the
background; actual restoration once visible again; and a product defect against
an unreliable test setup. A test expecting visible presentations should
establish and verify its window preconditions itself, without depending on
chance user interaction. No blanket weakening of the checks and no isolated wait
increases.

### Acceptance of 5.4 and the empty initial shape 5.4 A

The project maintainer manually accepted 5.4. 5.4 A changes only the first switch to
the custom shape: instead of taking over the generated mask it creates an empty
one and turns the brush on, so the starting shape no longer has to be removed.
Existing masks, also empty ones, are restored unchanged. Checks: 128 puddle and
mask tests passed with required Metal presentation.

### Acceptance of 5.4 A and handles on empty areas 5.4 B

The project maintainer manually accepted 5.4 A. Because the automatic brush hid the
transform frame, a new empty area could only be sized after leaving the brush or
with the paint area extension. 5.4 B keeps the shared frame while the mask has no
material. Moving would collide with painting inside, so the frame lines move the
area. Resolution is adapted when an empty area is first painted, filled or
extended instead of after each resize, which adds no undo steps. Checks: 224
puddle, mask, canvas and path editing tests passed with required Metal
presentation.

### Acceptance of 5.4, 5.4 A and 5.4 B

The project maintainer manually accepted painted shapes with both operating
improvements, including the documented technical limits. The 2048 pixel limit of
stored masks is accepted provisionally; resolution and resource budgets are
judged at the final performance measurement. The checks of the three steps
(885, 128 and 454 passed tests, 22 identical references) suffice together with
the manual acceptance. The three steps were committed together.

Manual acceptance with a private wallpaper raised two use cases, planned as
[5.4.1 and 5.4.2](../effects/SLIME.md#puddle-steps): hiding the anchor of the
hanging filament, and several independent originations within one source
rectangle. 5.4.1 is next.

## Phase 5.4.1, optional anchor

Removing only the pad would have left a round blob of the filament's resting
stub, 5 px long and as wide as the filament, at rest and after every retraction.
The hidden anchor therefore also scales the radii of the filament, neck and
attached drop with the filament's growth beyond that stub. The factor is part of
the computed frame but used only for drawing; drop events and hits read the same
frames as before. In the shader the pad is left out of the surface union.

Checks: 23 reference renderings of all earlier Slime and Music Notes fixtures
were byte identical to 681ea54.

### Acceptance of 5.4.1

The project maintainer manually accepted the switch, also with a private wallpaper,
including its documented visual limits. The checks suffice together with the
acceptance: 661 targeted tests passed with required Metal presentation, 23
identical references. The one skipped test was
`ScenePlaybackTests.testOptionalWSSReferencePlaybackSmoke`, an opt-in smoke test
that runs only when all native reference fixture environment variables are set.
5.4.2 is next, starting with its separate analysis.

Further observation for the Metal presentation investigation: during the local
5.4.1 test runs the project maintainer brought the Mail application to the front to read
a message. No failed presentation test was reported nevertheless. When this
happened within the run is not known, so it neither confirms nor refutes the
assumption about window visibility.

## Phase 5.4.2, independent formations

5.4.2 A analyzed three variants; independent formations inside one layer were
chosen over a shared overlapping schedule, which would have changed the event
and interval logic and meant nothing for the automatic cycle, and over creating
several layers in the editor. Project maintainer decisions for 5.4.2 B: timing per
formation, 1 to 4, the label “Independent Formations”, no hidden variation of
the periods.

Checks: a source with several formations renders byte identical to the same
formations as separate layers; 24 reference renderings of all earlier Slime and
Music Notes fixtures were byte identical to bbb20e2; 753 targeted tests passed
with required Metal presentation, one optional smoke test skipped because its
native reference fixture variables were not set.

### Acceptance of 5.4.2

The project maintainer accepted independent formations functionally, with the synthetic
wallpaper and a private one, including the documented limits. The only change
before the commit is the wording: the setting is called “Number of Drip Sources”
(„Anzahl der Tropfquellen“) instead of “Independent Formations”, with the tooltip
and related messages adjusted. Identifiers, stored keys and behaviour are
unchanged. The checks (753 targeted tests, one optional skipped, 24 identical
references) suffice with the manual acceptance; after the wording change only
the formation and localization tests were run. The calculated resource bounds
remain for the final performance measurement. Next is 5.5, optional splashes.

## Phase 5.5 A, splash prototype

Splashes were prototyped in the debug preview on the existing waves, three
variants on two pages of synthetic cases. Checks: 271 Slime tests passed with
required Metal presentation, 25 reference renderings were byte identical to
7463f40, and the preview presented Metal drawables on screen. The variants await
a manual judgement; nothing of the splashes is part of wallpapers.

## Phase 5.5 B, optional splashes

The project maintainer accepted all three prototype variants, subtle preferred. The
regular splashes are drawn by the puddle renderer in the puddle's own step of
the render pass; the prototype's separate pass, preview window and variant keys
were removed. The inspector range of 25 to 200 % strength was kept. At 100 % the
droplets equal the prototype's in a comparison of some 267,000 values.

Checks: 767 targeted tests passed with required Metal presentation, one
optional smoke test skipped because its native reference fixture variables were
not set; 25 reference renderings of all earlier Slime and Music Notes fixtures
were byte identical to 7463f40.

### Acceptance of 5.5

The project maintainer accepted 5.5 A and B visually and functionally, explicitly
including the covering of splashes by image layers above, the documented visual
limits and the resource bounds as calculated, not measured. The checks of 5.5 B
suffice with the manual acceptance. Both steps were committed together.

With 5.5 the planned functional development of Slime is complete. Remaining:
the final performance measurement of the whole effect, the separate
investigation of the sporadic Metal presentation problems, and final
documentation and acceptance checks. Documented later ideas stay deferred.

## Phase 4.6, final performance measurement

4.6 A prepared the binding plan on `173046d`: scene groups for surface flow,
puddles, drip sources, a combined scene and a high load, harness blocks for
derived load, mask preparation, editor preview surface and stability, and the
profiles quick, compare and full of the existing benchmark script. The 25 scenes
of phase 3.4 are still generated byte identically.

4.6 B measured with a fresh Release build. All 34 runs and four blocks were
valid within 22.8 minutes, followed by 4.3 minutes of comparison with the
archived 3.4 app. Results:
[final measurement](../SLIME-PERFORMANCE.md#abschlussmessung-phase-46).

### Observations for the Metal investigation

- In the function check of 4.6 A, two runs of the Release app had no confirmed
  presentation while the GPU completed about 30 frames per second. A regular
  Wupsy of the 5.5 B build was running at the same time.
- After it had been quit, the validity test of 4.6 B confirmed every
  presentation. The Release build had been rebuilt in between, a further changed
  factor.
- The full series then passed although the desktop was partly covered by other
  windows.
- That the regular app's window covered the measurement window is an
  **unconfirmed hypothesis**.

### Acceptance of 4.6

The project maintainer accepted 4.6 A and B on 2026-11-30,
including the known limits of the measurement. No further measurement or
optimization is required. The planned Slime development is provisionally
complete; deferred ideas stay deferred.

## Phase 6, optional light refraction

Numbers 1 to 5.5 were taken; the phase kept the number 6 originally planned for
it. The deferred extension was taken up on 2026-12-01 from `639b8f9`.

### 6.1, feasibility analysis

Read only. The composition draws the whole scene in one encoder into the output,
so no earlier content can be read. Variants: A image bound (wrong for several
images, other effects and depth changes), B scene bound and C its local form.
Recommended: B in the form C on the scene texture that the Storm lighting
already uses, with the offset from the slope and coverage that all Slime shaders
compute. Accepted.

### 6.2, visual prototype

An isolated debug window with four fields (off, weak, medium, strong), over an
artificial background, for drop, flow and puddle with waves. The scene went into
its own texture, only the area of the layer was copied, and the shaders shifted
their lookup into the copy. Measured in a 1200 × 900 window: 4 passes instead of
1 with one field, 10 with four, GPU 0.09 to 0.33 ms, 60 presented fps in all
cases. Accepted visually; the prototype was removed in 6.3.

### 6.3, integration

- Settings `refraction` and `refractionStrength` for Slime and puddles, file,
  inspector (German and English), see the [contract](../effects/SLIME.md#light-refraction).
- The prototype's replacing write was changed to framebuffer fetch: overlapping
  parts of one layer kept each other, and the shader returns the target where
  nothing is drawn (a first version wrote black over tiles without slime; found
  in review pictures, now covered by a test).
- Composition, copy areas, depth changes, Storm lighting and leases as described
  in the contract. Area of the copy: from the geometry (flow capsules plus tile
  reach, thread and drop quads, puddle rectangle with padding) plus the largest
  offset.
- Tests: `WSSSlimeRefractionTests` (file, off and zero strength equal and without
  textures, distortion only inside the contour, strength, resolutions, layer
  order, overlaps, depth changes, puddle reactions, Storm lighting, lease
  release), the editor test (undo, redo, duplicate, save, invalid values), the
  acceptance wallpapers and a refracting preview transfer test.
- Release comparison at 2560 × 1440, Balanced, 30 fps:
  [measurement](../SLIME-PERFORMANCE.md#messung-phase-63).

### 6.4, memory investigation

With refraction active the process footprint rose by about 165 MiB of graphics
memory, while the reported Metal allocation rose by about 30 MiB. Measured over
repeated activations in one session: the amount is the same in every cycle, is
released on deactivation and in full when the renderer stops, and is the same for
a puddle and for drops. About 29 MiB are the two known textures; about 135 MiB
are not attributed. Shader and pipeline compilation is ruled out as the main
cause. The measurement was short, so no general guarantee of freedom from leaks
follows. Accepted for now; a cross-effect memory investigation is deferred (see
`PROJECT.md`). Details: [performance report](../SLIME-PERFORMANCE.md#speicheruntersuchung-phase-64).

### Completion of phase 6

Phases 6.1 to 6.4 were accepted on 2026-12-01 and committed together as "Add
optional scene refraction to slime materials". Light refraction is noted for the
next release. The planned Slime development is again provisionally complete.

## Path drain (0.10.0, orders S1 to S4)

Completed and accepted on 2026-12-08. The path end behavior `drain` is an addition to
the existing Slime surface flow, not a separate effect and not a new layer type.

- **S1 (analysis):** accepted with twelve binding decisions, among them: extend
  `WSSSlimeFlow` instead of a new effect, the path end as the drain target, a continuous
  taper of the radius to zero without bulge, contraction, fade-out or swirl, no
  functional coupling to the puddle, no drain for hanging threads and direct drops, and
  the drain before the air and soap bubbles ([analysis](../analysis/Schleimabfluss-Analyse-S1.md)).
- **S2 and S3 (prototype and product integration):** the intake length is adjustable
  (`drainIntake`, 1 to 8 slime widths, default 2, decided in S3); WSS format version 1
  stays unchanged, the field is written only when it differs from the default
  ([contract](../effects/SLIME.md)).
- **S4 (final check):** targeted comparison with the state before the drain showed
  no regression within the measurement spread; the drain needs no shader and no
  additional GPU resources ([measurement](../SLIME-PERFORMANCE.md#abschlussmessung-pfadabfluss-auftrag-s4)).
- **Not part of this work:** a drain for painted slime areas. It is not analysed;
  see [future ideas](../FUTURE-IDEAS.md#mask-based-slime-drain).
- **Targeted VM check (S3a, before the S3 commit):** macOS 26.6.2, test targets built,
  268 targeted tests with 4 skipped and 0 failures, format check passed, byte-exact backup
  and restore of a drain project including `drainIntake`, no confirmed Metal presentation in
  the VM. This is a targeted check, not the complete
  [compatibility check](../../CONTRIBUTING.md#compiler-compatibility-check); its prerequisites
  (including the release app build) are not documented for the drain. No test log and no
  commit assignment remain in the repository. S4 changed only documentation.
