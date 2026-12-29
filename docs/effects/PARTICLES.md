# Native Particles layers

Extent and kept content of "Reset to Defaults": [Common rules](COMMON.md#whole-effect).

A sortable WSS v1 layer with deterministic particle placement and analytic motion. A visible
layer draws at its position in painter order. The effect requires no scene image asset.
The editor can create and edit particle layers through its independent-effect menu and inspector.

The large Edit Canvas draws the native particle layer at scene time zero on demand.
It uses the same population, placement, appearance and blend as playback at that
time. The separate Live Preview retains its own playhead.

## Editor

The inspector groups source geometry, distribution and seed, motion, appearance, colors,
particle glow and twinkle, light band, perspective and depth changes. It uses the shared numeric-input
validation and commits a slider drag as one change. The source picker retains a frame when
switching between a rectangle and a Bézier path. It retains the existing curve when opening
or closing it and rejects invalid geometry. New point and straight-line sources start at
the scene center, and new frames use the central portion of the scene unless an existing
frame supplies their dimensions. A source change preserves unrelated style and motion
values. It resets an incompatible movement to stationary, clears an unsupported
crosswise-motion flag and clears light-band, perspective and depth settings when the new source has no path.
The entire transition is one Undo step.

Point and line controls use the shared source-handle overlay and canvas transaction.
Rectangles and Bézier frames use the standard canvas transform. Bézier anchors, grips,
templates, pen, extension, transforms and placement from the clipboard go through the
[shared path tools](MUSIC-NOTES.md) and [path format](../formats/WSS-PATH-CLIPBOARD.md).
Paste at Original Position also replaces the frame. A path edit preserves particle and band parameters. Only a Bézier source participates
in path clipboard exchange. Line endpoints use scene coordinates.

The seed uses [the shared field and dice](COMMON.md#seeds-in-the-editor) for particles and
band structure. Compatible snapshots share prepared particle populations, paths and
band correction geometry. A seed or count change selects a different population buffer.
A geometry change updates the stations and band correction when needed. A style change
alone reuses compatible resources. Canvas drawing remains on demand at time zero.

## Scene format

`type` is `"particles"`. `source` is required. Other fields below may be omitted and then
take the indicated defaults. Unknown keys, explicit nulls, invalid enums and invalid
numeric values are rejected, including on hidden layers.

| Layer field | Meaning and default |
|---|---|
| `name`, `visible` | Optional layer name and visibility, which defaults to true |
| `source` | Typed source object, defined below |
| `distribution` | `balanced` (default) or `random` |
| `count`, `seed` | Integer count 0…1,024 (320) and UInt32 seed (184) |
| `bandWidth` | Full width before lateral placement, 0…200 px (144), for line and Bézier sources |
| `motion`, `appearance` | Parameter objects, with defaults below |
| `pathLink` | Optional UUID of a [path group](../formats/WSS-SCENE-FORMAT.md#path-groups); only with a `bezier` source |

`lightBand`, `perspective` and `depth` are optional objects for line and Bézier sources.
Omitting them leaves the corresponding feature off. WSS remains at version 1. A
reader without Particles rejects that layer under strict validation. A reader with
an earlier Particles implementation rejects feature fields it does not support,
including disabled objects. Existing scenes that omit these fields render as before.

### Perspective

The shared [perspective object](MUSIC-NOTES.md#perspective-along-the-path) contains `enabled`, `start`
and `end`. The two scale percentages must each be in 10…200 even when disabled.
An active straight line or open Bézier path interpolates scale linearly by geometric
arc length from the authored start to the authored end. Reversing motion keeps both
values at their authored ends. On closed paths, perspective is neutral and the stored
object is retained for reopening the path later.

The factor scales particle size, halo, spread width, crosswise position and motion,
and the band core and halo. The band structure scales laterally by the local factor
and longitudinally by the integral of its reciprocal along the path. Local strip
correction detects folds using the scaled radii. Its eligible projections use
distance normalized by their local scale. The scene coverage budget includes the
largest effective scale above 100 % as a conservative bound.

### Depth changes

Particles use the [shared depth contract](MUSIC-NOTES.md#depth-changes) for open and
closed Bézier paths and for lines. The object contains `enabled`, `target`,
`start` and `changes`. Each of up to eight changes specifies a `position` in
geometric arc-length percent and an explicit `side`. Positions are strictly
ordered between 0 and 100. At a mark the new side takes effect. At the closed seam,
the first section begins again. The Music Notes field `includesStaff` is invalid here.

An active target is a visible Source-over image with the matching depth identifier.
An ineligible or absent target leaves the layer in painter order. For an eligible
target, the existing composition draws the source immediately behind or in front
of it. A particle's center determines the side of its entire sprite and halo. For
a band, the fragment's geometric progress determines its side, including through
corrected spans. Depth filtering adds no end caps and uses the same structure
coordinates and seed on both sides. Two independent branches at a crossing can
have different sides. Multiple branches merged into one local correction group
still compete for one contribution and therefore one side at a given pixel.

The target's actual rendered alpha, image effects and projected pose govern
occlusion. At an exactly edge-on X or Y pose, or with zero layer opacity, the
particle layer draws once at the target. For a visible image the renderer uses
one draw per drawable piece for a uniform depth side and draws both sides for
mixed depth. The layer uses the same population and path buffers on both sides.
Routing requires no new render passes, mask textures or persistent buffers.
Drawing overlapping sprites on separate sides can change source-over blending order
even where the target is transparent. Minor pixel differences are accepted.

The inspector and Canvas share the path depth controls with Music Notes and
surface flow. Shape templates and geometry-only paste preserve the target and
numeric depth positions. Paste with Settings can replace perspective and depth independently.
The resulting perspective participates in the usual quad area validation. Stretching a Bézier curve remaps marks to their points
on the transformed curve, and extension preserves marks on the original portion.
The Edit Canvas uses the existing unanimated image pose and particle time zero.

### Light band

| Field | Accepted values and default |
|---|---|
| `enabled` | Boolean, false |
| `thickness` | Full width 0.5…32 scene pixels, 3 |
| `color` and `opacity` | SDR RGB object, default (1, 0.70, 0.26), and opacity 0…1, default 0.65 |
| `halo` and `glow` | Additional radius 0…32 scene pixels, 8, and intensity 0…1, default 0.50 |
| `structure` | Optional object, below |

The structure object accepts `enabled` (false), `profile` (`grain` by default, or
`porous`), `strength` (0…1, default 0.60), `size` (2…36 scene pixels, default 6)
and `softness` (0…1, default 0.28). The renderer validates all fields even when
disabled. A light band requires a line or an enabled Bézier source. Its color, thickness
and opacity are independent of the particle appearance and `bandWidth`. It uses
premultiplied source-over and draws immediately behind particles on the same layer.
It remains visible when particle count or particle opacity is zero.

The strip expands the shared path samples along their normals, with round caps at
open ends and a wrapped structure coordinate on closed paths. The two profiles
modulate alpha in arc-length and cross-path coordinates using a separate domain of
the layer seed. Core and halo use the same structure field at different softness.
A disabled structure or zero strength selects a fragment pipeline without structure
work. The band is time-independent in playback and Edit Canvas.

Sharp chord or normal changes and reversed strip triangles activate local correction.
The fold test includes the effective halo and output filter width. A corrected span
uses the nearest segment to evaluate coverage and geometric structure coordinates.
Adjacent regular spans still use the strip. Independent spans retain source-over
blending at crossings. If several branches fall within one merged correction span,
the nearest segment can suppress a second contribution there. Extreme retraces can
also show short fragments and a change of structure at the turn.

The renderer reuses the shared path table and caches correction geometry by path,
band thickness, effective halo, perspective factors and output filter width. Color and structure edits
reuse that geometry. Regular geometry uses one strip draw and no correction buffer.
Corrected geometry adds one instanced draw for its correction groups and uses a strip
draw for each remaining regular span in the same pass.

### Sources and allowed motion

Positions use scene pixels, with origin at bottom left and positive Y up.

| Source `type` | Source fields | Allowed `motion.kind` |
|---|---|---|
| `scene` | Entire canvas | `stationary`, `directed`, `drift` |
| `rectangle` | `region` with `x`, `y`, `width`, `height` | `stationary`, `directed`, `drift` |
| `point` | `center` pair and `radius` from 0 to 200 px | `stationary`, `directed`, `drift` |
| `line` | `start` and `end` pairs, length 0.01…8,192 px, optional `reverse` default false | `stationary`, `path`, `directed` |
| `bezier` | `region` and enabled `path` using [Music Notes path geometry](MUSIC-NOTES.md) | `stationary`, `path` |

Line and point coordinates are bounded to ±1,000,000 px. Regions use the Music Notes
geometry limits and Bézier curves pass the existing anchor, flattening and arc-table
checks. A closed track uses the same cyclic arc coordinate for motion and the spatial
color gradient. A directed source specifies birth positions. Particles may travel
outside it. Balanced path distribution uses jittered, equally spaced arc intervals.
The balanced area distribution uses a seed-dependent low-discrepancy sequence with jitter.

### Motion and appearance

| Field in `motion` | Accepted values and default |
|---|---|
| `kind` | `stationary` by default |
| `speed`, `variation` | 0…300 px/s (62), 0…0.75 (0) for path and directed motion |
| `direction`, `spread` | −180…180° (90), directional half-spread 0…90° (26) |
| `driftRadius`, `driftFrequency`, `driftVariation` | 0…96 px (12), 0…1 Hz (0.11), 0…0.75 (0.30) |
| `crossEnabled`, `crossRadius`, `crossFrequency` | false, 0…70 px (12), 0…1 Hz (0.22). Enabled only for stationary or path movement on a line or Bézier path. |

Inactive numeric parameters retain their values and are validated. Path motion follows the
authored direction and arc length. Open paths fade around the restart. Directed motion
uses repeating, independently phased lifetimes with an opacity envelope. Drift and
cross motion are bounded oscillations. Zero speed or zero applicable radius or frequency
stops that motion contribution.

| Field in `appearance` | Accepted values and default |
|---|---|
| `shape`, `blend` | `soft`, `sharp`, `star`, `mixed` (default). `sourceOver` (default) or `additive` |
| `size`, `sizeVariation` | 0.5…32 px (5), 0…0.90 (0.60) |
| `opacity`, `opacityVariation` | 0…1 (0.92), 0…0.90 (0.45) |
| `color`, `endColor`, `colorVariation` | SDR RGB objects with channels in 0…1. Default base RGB (1, 0.66, 0.25), optional end color, variation 0…1 (0.26) |
| `stars` | Fraction of stars for `mixed`, 0…1 (0.09) |
| `halo`, `glow` | Additional radius 0…48 px (9), intensity 0…1 (0.46) |
| `twinkle`, `frequency` | 0…1 (0.76), 0…4 Hz (0.85) |

The two-color gradient uses spatial progress, or normalized age for particles emitted
from a directed point source. Blending uses premultiplied source-over or additive RGB
with unchanged destination alpha.

## Limits and preparation

A scene admits up to eight particle layers, 4,096 particles and a summed conservative
quad area of 24,000,000 square scene pixels at 1×. The budget counts declared
populations, including hidden ones. The area formula uses the maximum size variation,
the star multiplier where applicable, the active halo and a one-scene-pixel filter
margin. It estimates overdraw and is separate from the existing scene budgets for
other effects. These limits apply during validation.

Effective particle populations use one instanced draw each in the existing color pass.
Band-only layers require no particle pipeline or population. The band shares the path buffer.
The immutable instance records require 64 bytes each. A path sample requires 16 bytes.
Population buffers are keyed by seed and count. Compatible changes reuse buffers, including
edits that change style or reverse motion. Without an effective particle population or band
there is no renderer or allocated geometry. Zero halo strength or radius removes the halo
contribution. Path tables are only uploaded for path sources. There are no particle textures
or simulation targets.

The scene clock supplies time. Periods are reduced in Double before uploading bounded
phases. Index-addressed random streams keep placement, motion and appearance stable
across unrelated changes. The independent band structure stream derives from the same seed. A zero population, zero opacity or hidden layer does not affect
animation scheduling. A stationary layer can still animate if twinkling or transverse
motion is active.
