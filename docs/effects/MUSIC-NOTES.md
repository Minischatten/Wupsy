# Music Notes

Original Wupsy implementation and artwork. The built-in 256 × 256 R8 atlas
keeps the original three 64 × 64 geometric note tiles in its top row.
A separate padded 96 × 192 tile contains the treble clef, drawn from original
Bézier contours and rasterized with 4 × 4 supersampling. The atlas is covered
by the project license and uses no font or external artwork. The clef samples
its own tall tile and uses a quad that is half as wide as it is high, so
`size` still denotes the long axis of the quad. Rotation uses the same
centered local coordinate system as the square legacy symbols.

A WSS-v1 layer has `type: "musicNotes"`, an optional `visible` flag (default
true), a required `region` and a required `musicNotes` configuration. The region
uses logical canvas coordinates (lower-left origin). Each dimension is 1…8192,
area is at most 32 Mi logical square units and origin components are bounded to
±1,000,000. The editor initially fills the canvas and supports moving and
scaling the axis-aligned rectangle. Music Notes previously inherited the
general proportional corner drag unless Shift was held. Its corners now
resize both dimensions independently, and midpoint handles resize only the
corresponding dimension. The opposite edge or corner stays fixed. Region
resizing keeps the normalized anchors and grips, rebuilds playback and staff
geometry in logical canvas coordinates, and preserves the staff spacing.

| Field | Default | Bounds |
|---|---|---|
| `count` | 12 | Integer 0…128 |
| `size` | 48 | 4…1024 logical units (up to Wupsy 0.11.1: 512), further capped at 48% of the smaller region side at draw time |
| `color` | white | SDR sRGB `red`, `green`, `blue` components in 0…1 |
| `opacity` | 0.85 | 0…1 |
| `direction` | 90 | 0…360°, counterclockwise from right |
| `speed` | 24 | 0…256 logical units/sec |
| `hover`, `rotation` | false, false | Independent Boolean switches |
| `hoverStrength` | 12 | Optional, 0…25% of drawn symbol size |
| `hoverFrequency` | 0.23 | Optional, 0.05…1 Hz |
| `rotationStrength` | 100 | Optional, 0…200% of the original 0.32-radian rocking amplitude |
| `rotationFrequency` | 0.13 | Optional, 0.05…1 Hz |
| `seed` | 1 | UInt32 |
| `symbols` | quarter, eighth, double | Nonempty ordered array of unique IDs from `quarter`, `eighth`, `double`, `trebleClef` |

A 512-unit draw in a region-capped mode requires both region sides to be at least roughly 1067
logical units, a 1024-unit draw roughly 2134. The requested size remains in the manifest even when the
region limits the drawn size. The same 64-pixel atlas tiles are filtered
when enlarged, so very large flat silhouettes can look softer. [Raised notes](#raised-notes)
use finer contours of their own.

All configuration fields except the four motion overrides are required.
Omitted overrides use the original values above. Unknown fields, nulls and invalid
parameters are rejected even on hidden layers. A scene permits up to sixteen
declared layers and 512 declared notes including hidden layers
([layer limit](#layer-limit)). A reader without support for the layer rejects its type. Earlier readers reject the
`trebleClef` ID. It is an opt-in choice and is excluded from new-layer and
reset defaults. The symbol uses the existing linear and path movement and
shares color, opacity, hover and rotation with the other choices. Scenes with no Music Notes
layer use the existing render preparation.

### Layer limit

The limit of sixteen layers is a rule of scene validation
(`WSSMusicNotesLayer.maximumLayers`). The renderer has no fixed-size array,
buffer or slot for layers: it prepares resources for the layers a scene
actually contains and issues their draws one by one, so a scene with fewer
layers does no additional work. The note budget of 512 is unchanged, an
average of 32 notes per layer when all sixteen are used.

Per used layer: one instanced note draw, one 2 KiB seed buffer per distinct
seed, a path table of up to 32,784 bytes and, with a staff, its vertex buffers
(at most 1,966,080 bytes, plus 983,040 bytes with depth routing) and one R8
coverage mask of up to the output size. These per-layer bounds are unchanged;
their sum for sixteen layers with staffs is twice that of eight.

Up to Wupsy 0.9.1 the limit was eight. It was introduced with the effect
without a documented technical reason. The scene format is unchanged (version
1, same fields), so older scenes load as before. Wupsy 0.9.1 and earlier reject
a scene with more than eight Music Notes layers as invalid, also from a backup.

A NOTE stream of the existing SplitMix64 generator produces stable positions,
symbol selectors and motion phases. Prepared resources share one atlas and
one 2 KiB immutable buffer per distinct seed across the layers. Compatible
preview edits reuse these resources. The shader uses bounded phases from the
shared clock. One instanced draw per visible, nonempty layer composites
premultiplied source-over at its painter-order position. Wrapped quads continue
at the opposite edge and feather into the rectangle. Hover oscillates perpendicular
to travel (vertically at zero speed). The default frequency is 0.23 Hz
and the default amplitude is 12% of the drawn note size. Gentle rocking is an
independent in-plane oscillation with a default frequency of 0.13 Hz and
amplitude of 0.32 radians (about 18.3° in each direction). The shader keeps
the same seeded phase offsets for both movements. The existing switches and
a strength of zero suppress the corresponding movement without discarding
its settings.
There is no timed gap at slow speeds. A note uses at most four quads, with
nonintersecting copies degenerate. An abrupt direction edit can reposition
notes in the live preview. A layer with zero count or opacity does not animate, nor does a
layer with zero speed and neither additional movement active.

The inspector offers numeric speed and angle editing, a direction grid and
the native SDR color well. Gentle Motion offers separate strength (%) and
frequency (Hz) sliders and numeric fields for hover and rotation. Slider
changes update Live Preview during the drag, with one Undo step per gesture. The speed slider updates its own numeric display
during dragging and commits one model/preview update on release. The static
editing Canvas shows the notes at rest, and the Live Preview shows their motion
([static Canvas display](#static-canvas-display)).

Reset to Defaults restores the notes and staff settings and switches to linear movement.
It retains the movement rectangle, layer order, visibility and any saved curve, whose direction returns to forward.
Single settings follow the [shared rules](COMMON.md#reset-to-defaults).

## Surface rendering

The [optional surface](../formats/WSS-SCENE-FORMAT.md#music-notes-surface) uses the same local coordinates
in regional and path draws, including free and anchored symbols. Atlas coverage remains independent.
Use the original quad corners with Y flipped. `stretch` uses that full UV range. For `fill`, scale the
offset from the center by (min(1,r), min(1,1/r)), where r is symbol aspect (clef 0.5, others 1) divided
by image aspect. Rotation, perspective and signed spin width transform the quad with its texture.
Both depth sides use the note layer's image. Staff lines and the depth target are independent.

Optional image size (25–400%) and rotation (−180…180°, counterclockwise) apply around the note center before
the mapping. Outside of its bounds the image then repeats mirrored. At the defaults of 100% and 0° nothing is stored
and sampling is unchanged. All six modes and the texture brightness pattern use the same transform.

Let b be note RGB, h the existing atlas coverage times fade and opacity, s the intensity and (p,a)
the filtered premultiplied RGBA sample. Use the existing color space without extra linearization.
For brightness y use the dot product of clamped unpremultiplied RGB (guard zero alpha) with
(0.2126, 0.7152, 0.0722). Normalize the deviation d from 128/255 separately toward black (−1)
and white (+1).

- `darken`, `modulate` and `lightAndShadow` target b × y, b × (1 + d) and b blended toward black
  or white by |d| respectively. Blend the target into b by s × a.
- `imageColor` gives b × (1 − s × a) + s × p. All four color modes clamp RGB and premultiply by h,
  preserving h as output alpha. Transparent texture pixels retain the note color.
- `alphaMask` and `luminanceMask` multiply h by 1 − s + s × mask. Use a or the weighted sum of p
  respectively, counting alpha once. Premultiply b by the resulting alpha.

### Preparation and lifetime

Charge the complete logical RGBA8 mip chain down to 1 × 1 once per distinct stored image against the
128 MiB scene budget, even when hidden or disabled. Halve each dimension rounding down to at least one.
Count the base only once if shared with a compatible image layer. Admission includes CPU validation
and does not reserve Metal storage. Preparation with active surfaces also checks actual image allocations
including mips against the budget alongside existing resources.

Only visible, enabled surfaces with drawable symbols and either positive intensity or an active
[texture brightness pattern](#surface-patterns) require the textured
pipeline pair and image binding. Check single-symbol opacity or positive count and note opacity.
Transient fades and edge-on frames do not change demand. Compatible immutable images share an entry
within the prepared resource set. Filter premultiplied pixels linearly across texels and mip levels
with clamped edges. Preparation builds the mips. Drawing adds no pass or draw call.

The fast update requires unchanged image definitions, seeds and active image set alongside the existing
geometry checks. Mode, mapping and positive intensity changes reuse textures. Demand changes trigger
preparation. Replaced snapshots follow player and in-flight command ownership. Stop releases player
bindings independently of document and undo ownership. Static canvas and paused editor redraw on demand.
Desktop pause retains the frozen scene. Surfaces introduce no clock or continuous frame requests.

### Bundled texture sources

Run `swift scripts/generate-note-textures.swift NEW_DIRECTORY` on macOS with Swift and AppKit.
The [generator](../../scripts/generate-note-textures.swift) produces the six original Wupsy
`NoteTexture-<id>.png` files at 1024 × 1024 using only pixel indices, normalized pixel centers
and fixed constants. No input artwork, random state, downloads or additional packages are needed.

| ID | Construction |
| --- | --- |
| waves | Three phase-shifted sine channels with a sinusoidal horizontal offset |
| metal | Horizontal brightness variation with deterministic row and column grain |
| weave | Crossed sine waves and a lower-frequency product |
| grid | White lines on transparent pixels from modular row and column tests |
| marble | Nested sine waves with narrow veins shaped by a twelfth power |
| fade | White with alpha increasing across the horizontal axis |

Compare generated files with the checked-in resources before considering any update. AppKit PNG
encoding may vary across system versions. Builds use the checked-in files directly. The picker caches
small ImageIO thumbnails on the CPU. The catalog ID only controls labeling after import.

## Color gradient

The optional layer object [`gradient`](../formats/WSS-SCENE-FORMAT.md#music-notes-gradient) replaces the note
color as the base color in every placement, below material, light, image and pattern. It is off without the key.
Calculation, values and defaults are those of [text](TEXT.md#color-gradient): `WSSColorGradient` with its shader
function, the parameters in `WSSColorGradient.Parameter` and the controls in `WSSColorGradientControls`.

- Its area is the contour box of the drawn symbol, taken from `MusicNotesContours.json`. Place and size are given in
  note coordinates before rotation, spin, perspective and the enlargement for shadow and outline, so the gradient
  belongs to the note. The box is the same for flat and raised notes; an added outline continues the end colors.
- There is no choice between note and layer: every note carries a gradient of its own.
- Shadow keeps its color. Staff lines are not affected.
- Notes with a gradient have their own compiled shader variants (`NOTE_GRADIENT`), flat and raised, with and without
  image and pattern. The code of all other notes stays the same after preprocessing, so existing scenes keep their
  exact pixels. The first gradient of a combination triggers the usual preparation, which reuses the motif fields.
  For raised notes this also applies when a scene opened with a gradient loses its last one.
- Kind, colors, angle and position only set shader values: no field, texture or preparation.
- The first activation starts with the shown note color. Turning it off sets `enabled` to false and keeps the rest.
  Material presets set the stored note color, not the gradient. **Reset to Defaults** removes the gradient,
  **Reset Raised Effect** does not.

## Raised notes

The optional layer object [`relief`](../formats/WSS-SCENE-FORMAT.md#music-notes-relief) gives all symbols
of a layer raised edges and a lit material (German interface name: Plastische Wirkung). It is off without
the key. Flat notes keep the atlas, their shaders and their exact
pixels, also beside raised layers.

Binding design decisions for 0.12.0:

- Two treble clefs. The one whose lines pass over and under each other (`separated`) is the default,
  the connected one (`joined`) stays available.
- Three edge profiles: round, bevelled and raised rim.
- An artificial environment reflection. The Slime light is not offered for notes, Slime is unchanged.
- Shadow and thicker outline are independent options, both off by default.
- Color or [gradient](#color-gradient), metallic effect and gloss are independent. Light is set per layer. All six image modes combine
  with the relief. Small notes become calmer automatically.
- Five material presets: gold, silver, copper, lacquer and matte.
- Five surface patterns and one from an own image, raised or engraved. The face is smooth by default.

### Inspector

The collapsible group **Raised Effect** (**Plastische Wirkung**) follows the surface group in every
placement. Only its switch shows while the relief is off. The first activation creates the default
settings and applies gold. Turning it off sets `enabled` to false and keeps everything else, so the next
activation returns the same look. The clef choice shows only while a treble clef is selected, shadow and
outline settings only while the option is on. The same applies to the surface pattern, whose size and
direction show only for patterns that have them.

Shares appear in percent of the stored value. Every number has a field, a reset button while it differs
from its default (the edge width from that of its profile), and a slider except for the light direction, which has the direction grid.

| Setting | Range | Default |
|---|---|---|
| Metallic effect, gloss | 0–100% | 100%, 82% |
| Edge width | 0.5–15% of the note height | round 11%, bevelled 3%, raised rim 4.5% |
| Edge height | 0–200% | 90% |
| Light direction | 0–360° | 125° |
| Light intensity, reflection | 0–200% | 100% |
| Shadow opacity, distance, softness | 0–100%, 0–8%, 0.2–5% | 55%, 3%, 3% |
| Added outline thickness | 0–3% | 1% |
| Pattern strength | 0–150% | 70%, texture brightness 100% |
| Pattern size | 1.5–15% of the note height | 5% |
| Pattern direction | −90…90° | grooves and weave 45°, hammered and diamonds 0° |
| Custom image: strength, size, direction | 0–150%, 10–200% of the note height, −180…180° | 70%, 40%, 0° |

Choosing a profile changes an edge width that still has the default of the previous profile. An own
width stays. Choosing a pattern does the same with its strength, size, direction and appearance. Grooves
and hammered start engraved, the others raised.

**Custom Image** (**Eigenes Bild**) shows a preview, Choose or Replace, Remove, and values of its own. The
choice offers the six [bundled textures](#bundled-texture-sources) and own files, like the surface. Image
and values stay while another pattern is chosen and are independent of the surface image.

Choosing the entry without a stored image opens the choice at once. Pattern and image change together in one
Undo step after a successful import. Until then, and after Cancel or a rejected file, the previous pattern
stays. After Remove the notes are smooth, a hint says so, and the button offers a new choice.

Presets are starting values and are not stored. The menu shows the preset whose values the layer has
now, otherwise **Individual**.

| Preset | Color (RGB) | Metallic | Gloss |
|---|---|---|---|
| Gold | 0.89, 0.66, 0.26 | 100% | 82% |
| Silver | 0.86, 0.87, 0.89 | 100% | 85% |
| Copper | 0.86, 0.50, 0.35 | 100% | 80% |
| Lacquer | unchanged | 0% | 95% |
| Matte | unchanged | 0% | 10% |

A preset sets the existing note color of the current placement. Linear and path notes, the free symbol
and the attached symbol each keep a color of their own, as before. The relief itself applies to all.

**Reset Raised Effect** restores the defaults above and keeps it on, without touching the color or any
other note setting. **Reset to Defaults** of the whole layer removes the relief. A slider drag is one Undo step.
Changes to these settings reuse prepared motifs.

### Motif fields

`MusicNotesContours.json` holds the contours: ellipses, polygons and strokes, and for the separated clef
a center line with width and level. `WSSReliefField` turns any coverage mask into a field and knows
nothing about notes, so other shapes such as letters can use it. Each texel holds the signed distance
to the contour, a bulge and its slope. Only the separated clef has a height rule of its own and a second
texture with the distance to the whole shape, the shading at crossings and the distance to the upper line.
The joined clef has a second texture with exact distance and stroke width, see Shading.

A motif is 512 texels high plus a margin of 10%, in a tile fitted to its bounds, with a full mip chain in
`rgba16Snorm`. Fields of 1024 texels showed no convincing gain for notes of 2048 drawn pixels but need
four times the memory. All four motifs with the separated clef take about 11.8 MiB together. Scenes prepare only the
motifs they draw, off the main thread, and share them process-wide while any scene uses them. The scene
texture budget counts them. Settings changes reuse prepared motifs. A new motif, or the first combination
with an image, triggers the usual preparation.

### Surface patterns

`WSSReliefPattern` holds grooves, weave, hammered, diamonds, texture brightness and custom images. It works on places in
shape units and knows nothing about notes, like the fields, so other shapes such as letters can use it.

A pattern adds its slope to that of the edge before the light, so highlights, reflections, material and
color react to it. It starts within the edge, which keeps its shape, and only inside a raised rim. Engraved
patterns use the negative slope. Hollows get a little darker. Lines narrower than one repetition stay
smooth. The pattern turns with the note while the light stays.

Below 7 pixels per repetition a pattern fades out evenly and is gone at 3. The pixel size comes from the
drawn note, so perspective, turns and the resolution are included. Slopes are also averaged over about a
pixel.

Grooves, weave and diamonds are computed in the shader. Hammered reads a repeating tile of 16 × 16
irregular dents with 32 texels each (`rgba16Snorm` with mips, about 2.7 MiB). It is computed once, shared
process-wide while any scene draws the pattern, and counted in the texture budget. Direct computation
looked the same but added about 0.85 ms instead of 0.06 ms GPU time per frame (96 notes, 1440p, M4 Max).

Texture brightness takes the height from the surface image, including its size and rotation. It needs an
enabled image and works at an image intensity of 0, where only the structure shows. Images have 8 bits per
channel, so soft gradients can show fine steps when enlarged.

A custom image is drawn like hammered, from a tile (`WSSReliefTile`). `WSSPictureTile` converts it once
during preparation, off the main thread: brightness becomes height, transparent places are low, the longer
side has 512 texels. Contrast is evened out between the 1st and 99th percentile, and slopes are scaled so that
the steepest places with structure match those of hammered. Even ground does not count, and noise of a nearly even
image stays low. Tiles take at most 2.7 MiB, are shared by content and counted in the texture budget. The
stored image is charged like a surface image. Only the tile is on the GPU.

The image stands upright around the middle of the note's bounds and repeats mirrored, which avoids breaks
at its borders. Lettering is therefore reversed in every other repetition, and an image with an overall
gradient shows a crease where it turns. Narrow strokes show the image as well. For the fade-out one
repetition counts as eight, a typical size of details.

Patterns have their own shader variants, custom images another one, prepared only where a scene uses them.
Changing pattern values reuses everything. The first pattern of a scene, another image and the change
to or from a custom image trigger the usual preparation without new motif fields.

### Shading

The edge profile follows from distance and stroke radius. Where a stroke is too thin for the profile, it
changes smoothly to a round one, so narrow parts do not flicker. Bevels and rims of notes keep their form down
to a half stroke width of 0.8 edge widths and are round from 0.45. Text keeps its own limits (1.9 and 1). On the
edges of bevels and rims four looks per pixel give the light, which avoids dashes along slanted contours; only
right at the crossings of separated strokes it is one. The clef with joined strokes takes distance and stroke
width for bevels and rims from its strokes themselves, in a second texture of 2.3 MiB, because the small unevenness
of values from the mask would show as waves and dots. Where strokes meet, their widths pass gently into each other.
These edges have their own shader, prepared for every raised note, so round
notes keep their exact picture and the profile can change without a new preparation. The normal turns with the note, the
light and the reflected surroundings stay fixed on screen. Gloss is reduced where the normal varies
within a pixel. Color modes of the image change the material color, mask modes also shape the shadow.

That variation is the difference between the four pixels of a 2 × 2 block (`dfdx`, `dfdy`). Every pixel of a partly
covered block must therefore reach this calculation; before it, only completely empty blocks may end (`quad_all`).
Otherwise the value is undefined and differs between graphics chips. Text follows the same rule, and
`WSSReliefDerivativeTests` checks both.

Shadow and thicker outline enlarge the drawn quad and take part in the fade at the region edge and along
a path. All draws stay instanced, without additional passes.

A note has no real thickness. Turned to the side it becomes a line, as the flat note does.

## Static Canvas display

The editing Canvas pictures every visible Music Notes layer, selected or not,
with the playback renderer. Animated layers rest where playback starts: the
Canvas composition sets travel speed to zero and turns hover and rocking off.
On an active path the notes therefore sit at their half-slot offsets along the
whole curve, without the fade of open path ends. Linear movement shows the
seeded starting positions with the edge feathering of the movement rectangle.
Notes stand upright and exactly on their route. Count, size, color, opacity,
symbols, seed, staff lines, perspective, depth changes and layer order apply as
in playback. Single symbols show their neutral pose. The picture redraws only
after edits and starts no clock. Playback, Live Preview, thumbnails of other
renderers and the stored scene are unaffected.

## Stage 2.1 path data and geometry

A music notes layer can contain one optional layer-level `path` object.
Omitting it preserves the original manifest spelling. If present, the four
fields below are required. The object and its anchors reject unknown fields
and explicit nulls. Older strict readers reject layers with this field.

```json
{
  "enabled": true,
  "closed": false,
  "direction": "forward",
  "anchors": [
    {"position":[0.1,0.2],"incoming":[0.1,0.2],"outgoing":[0.25,0.55]},
    {"position":[0.9,0.7],"incoming":[0.65,0.65],"outgoing":[0.9,0.7]}
  ]
}
```

- `direction` accepts `forward` or `reverse`. Preparation always follows authored
  anchor order. Playback traverses the table in the configured direction.
- Every position and grip is an absolute normalized pair within the region's
  lower-left coordinate frame. Both components are finite and in 0…1. A segment
  connects an anchor to the next using the first anchor's outgoing grip and the
  second anchor's incoming grip. Open and closed paths have 2…16
  anchors. Closed paths implicitly join the last to the first. Older readers
  that required three closed anchors reject a two-anchor closed path.
- Consecutive anchors, including the closed join, must differ by at least 0.01
  logical canvas units after X/Y scaling. Identical adjacent anchors and
  effectively zero segments are rejected. Collapsed grips, nonadjacent repeated
  positions and self-crossings are allowed within the preparation limits.
  Hidden layers and disabled paths use the same validation. Disabling a path
  preserves its geometry in the manifest.

The CPU adaptively subdivides cubic segments in logical canvas units using a
per-piece chord deviation and control polygon excess tolerance of at most
0.01 units. Short segments lower the tolerance to 0.01% of the original
control polygon length. Subdivision allows at most 16 levels and 4,096
accepted edges across the path. Cumulative chord lengths define the
approximate path length and the equally spaced table entries.

Preparation prefers 257 entries when every table chord covers at least 96%
of its nominal interval and interpolation deviates from the flattened curve
by at most the smaller of 0.25 units and 8% of an interval. Otherwise it tries
513 entries. Intervals without an interior anchor join must cover at least
90% of the nominal distance and deviate by at most the smaller of 1 unit and
12% of the interval. At an authored join, the deviation may reach the smaller
of 2 units and 49% of the interval. This allows sharp corners, which can still
reduce local speed within that interval. Paths exceeding these bounds fail
validation, except that a path can additionally try finer tables when the
smaller ones fail: 1025 and 2049 entries for a closed path, 1025, 2049 and 4097
for an open one (the same tables serve Slime and Particles). In those tables the
joins and the return segment of a closed path can deviate by up to half an
interval (factor 0.500001), capped at two units, and shorter chords are allowed
at tight turns. This preserves the authored return segment across sharp joins.
Open paths use the same factor at their joins. The smallest table that meets the
bounds is used, so no valid path changes its table. The check compares both
interpolants at the same cumulative distance. The sampling check is a fidelity
test of a uniform table, not a resource limit: the corner deviation of two
units stays the limit, which is why a very long path with sharp corners can
still be rejected after the 4097 entries.

Each entry occupies 16 bytes (two Float32 position components and two
Float32 unit tangent components). The original tables use 4,112 or 8,208 bytes and remain unchanged when they
meet the bounds. Refined tables use 16,400, 32,784 or (open paths only) 65,552 bytes. In all cases origin
and length are stored separately. Positions are offsets
from the first anchor in logical canvas units. The table origin is relative
to the movement region. Tangents are estimated from adjacent samples, with
a one-sided fallback at reversals. Closed tables duplicate the first
position and tangent at the final entry. A smooth authored join yields a
smooth sampled join. The table is derived CPU data and is never serialized.

## Stage 2.2 Metal path playback

An enabled path replaces linear movement. Missing and disabled paths use the
Stage 1 render path, including its region wrap and edge feathering. Path mode
uses the region as its coordinate frame. Sprites at the boundary can extend
beyond it and are cropped by the ordinary canvas projection.

The renderer spaces notes at half-slot offsets along the path. Speed is in
logical canvas units per second, with period equal to length divided by speed.
At speed zero the notes stay at those offsets. Hover and rotation can animate
independently. The CPU reduces playback time to one shared normalized phase
per active layer. Each vertex reads and interpolates two adjacent 16-byte
entries by direct index. Every path note uses a single quad and layers still
draw once in painter order with the existing atlas, instance buffer and
premultiplied source-over composition.

Open paths fade to zero at the end and restart at zero opacity. The fade at
each end corresponds to 0.25 seconds at the current speed where possible, capped
at 20% of the path per end. A small normalized lower bound protects Float
evaluation at extreme low speeds. Stationary notes are fully visible. Closed
paths use their duplicate endpoint with no fade. Reverse travel reverses the
table coordinate and keeps the authored tangent convention for hover. Hover
uses the local normal with the same configurable strength and frequency.
Its amplitude tapers locally if nearly opposite tangents cancel. Rotation is independent of the path tangent. The tangent does not align the
symbol artwork to the path.

A prepared path uploads 4,112 or 8,208 bytes for the regular tables, up to
32,784 bytes for a refined closed path.
Document path copies cache one CPU table by curve and region dimensions.
Compatible preview changes reuse GPU tables when the curve and dimensions
match, including direction, speed, visibility or translation edits. Geometry
and region size changes replace the affected table. A disabled path loaded
from disk needs no GPU table. Disabling an already prepared, unchanged path
can retain its buffer for reuse. The preview keeps the renderer and running
playhead for compatible updates. In-flight draws retain the old resource
snapshot through completion.

Very short paths at high speeds can complete a cycle between display frames,
so an open-path fade can be undersampled or missed. Speed is never clamped.
Changing the direction, curve or period while playing can reposition notes at
the current playhead. A sharp authored join can reduce local apparent speed.
The [asset-free path fixture](../../Test-Wallpaper/WSS-Music-Notes-Paths/README.md)
contains an open S-curve and a closed reverse ellipse for desktop or Live
Preview review.

## Stage 2.3 path authoring

Use the Music Notes inspector to switch between Linear and Path, choose
Open or Closed and select Forward or Reverse. The first activation creates an
editable horizontal line with two anchors within the movement rectangle.
Linear keeps the saved curve,
and activating Path restores it. Delete Path removes the saved curve as a
separate undoable action. Reset to Defaults selects linear motion and forward
direction and preserves the curve.

A selected visible layer with an active path shows a passive curve alongside
the normal transform handles. Linear movement hides that curve.
Edit Path replaces the rectangle handles with a thin, noninteractive blue guide
for the same movement bounds. The curve overlay and its anchors remain editable. The selected anchor
shows its incoming and outgoing grips where they participate in a segment.
The [path aids](#path-aids-on-the-edit-canvas) show start, end and direction. Drag an anchor to move it and its two grips within the
rectangle. Drag a grip to adjust its side independently. Very short or
collapsed grips have a screen-space handle so they remain reachable when zoomed
out. Double-click a segment to split it with de Casteljau subdivision, which
preserves the cubic shape. ⌫ (Delete, key code 51) or ⌦ (Forward Delete,
117) removes the selected anchor
within the path limits. Open/Closed only adds or removes the closing segment
and preserves every anchor and grip, including on a two-anchor path that
retraces itself. The Path Templates menu explicitly replaces the curve with
an open straight line or a closed four-anchor ellipse in one Undo step. It
keeps the existing travel direction and all non-path settings, including
staff and depth-change percentages. Grip previews transition smoothly near
a collapsed handle. An active drag uses the window-pointer displacement at
its initial Canvas scale so a layout update alone cannot move a control point.


In Edit Path, **Smooth Anchor** aligns the selected anchor’s active grips
along the bisector of the incoming and outgoing chord directions in Canvas
units. The action keeps shorter nonzero grip lengths and caps each grip at
one third of its neighboring chord. Collapsed grips start at that cap.
Frame bounds shorten the grips along the shared axis. Open endpoints use the
single adjacent chord and preserve their unused grip. Closed paths wrap the
neighbor lookup across the seam. Near reversals, closed two-anchor paths,
or a frame edge that leaves no room for an active grip leave the curve as it
was. A valid change is one Undo step. Ordinary dragging and insertion retain
their existing behavior. Depth and perspective values retain their authored
percentages along the resulting curve.

The curve overlay redraws with the pointer. The existing Live Preview receives
only valid drafts, at most about 30 times per second. It shares the playback
clock, atlas and instance resources for compatible geometry updates. The large
Canvas remains a static composition with the path overlay; its resting notes
and staff lines follow the same valid drafts. On release the
latest valid draft becomes one Undo step. Escape restores the original curve
during a drag, or leaves Path Editing when idle. Leaving the mode restores the
rectangle handles. Saving, selecting another layer, and other editor
transaction boundaries finish the current drag. If a candidate violates the
geometry or sampling limits, the last valid curve remains the working value.

The inspector shows a quiet hint when the open-path fade would span fewer than
two frames at the editor preview rate. It does not change the stored speed.

## Pen drawing and path extension

Editor only, for every `WSSPathLayer` with an active path (Music Notes and Slime
surface flow): `WSSPathDrawing.swift` (draft and geometry),
`WSSPathDrawingEditing.swift` (document, bar), `WSSPathDrawingCanvas.swift`
(input and drawing). No change to the scene format, renderer or limits.

- The draft is editor state in scene units. The document changes only on finish, in
  one Undo step. While drawing, Undo removes the last anchor, Redo is off, and the
  canvas gives every click to the pen (Space pan and zoom stay). A change of
  selection, visibility, path or movement rectangle, or entering another canvas
  mode, discards the draft; other settings do not.
- Click: anchor with collapsed grips. Drag: mirrored grips. Finish: Return,
  double-click or button, at least two anchors. Closing (Music Notes only): click
  on the first anchor, at least three. At most 16 anchors.
- Points are limited to the image (or the movement rectangle where it reaches
  further). The rectangle only grows, in whole units, when an anchor or grip lies
  outside; then all anchors are renormalized and the curve stays where it was. A
  larger rectangle can raise the 48 % cap on the drawn note size.
- The press that chooses an end never shapes a grip, however far it moves. A
  further drag on the chosen end sets that anchor's grip towards the new section;
  with nothing added yet, a double click there does not finish.
- Extension keeps the stored numbers of existing anchors (unless the rectangle
  grows) and changes only the unused grip at the chosen end. Percentages of arc
  length that mark places (`depth.changes`, `anchorPosition`) are converted so
  that they stay at the same places. Perspective values are not converted: they
  keep belonging to the first and last anchor.
- A new path replaces the old one and leaves those percentages as they are, like a
  template. Direction is kept in both cases.
- A result the layer or scene rejects (for example the Slime emission interval
  limit) is not written; the draft stays open with the reason.

## Whole-path transforms

Editor only, for every `WSSPathLayer` with an active path:
`WSSPathTransform.swift` (geometry, depth places, document) and
`WSSPathTransformControls.swift` (inspector group). The results are ordinary
paths; no change to the scene format, renderer or limits.

- Move, proportional and independent scale change only the movement rectangle,
  around its center. Mirroring and quarter turns rewrite the unit coordinates
  exactly; a quarter turn swaps the sides of the rectangle.
- A free angle fits a new rectangle around all turned anchors and grips, centered
  on the old center, in whole units. Nothing is clamped. Its shorter side stays at
  least as long as needed for the unchanged drawn note size (48 % cap). Where the
  cap was in force and both sides of the fitted rectangle must be longer than the
  old shorter side, notes are drawn larger, at most at their set size.
- Uneven scaling, by number or by the frame, converts `depth.changes` and
  `anchorPosition` so that they stay at the same points of the curve: by flattened
  piece and share along it, not by nearest point. All other changes keep the
  stored percentages. Perspective values never change.
- The round frame handle rotates the path, not the rectangle. Shift on a corner
  keeps the proportions. A gesture is computed from the state at its start and is
  one Undo step.
- A result the path, region or scene rejects (rectangle limits, sampling budget,
  Slime emission interval) changes nothing. A refusal of the path itself (too long,
  too complex, invalid movement rectangle, anchors too close) is explained as such,
  in the wording of the action (drawing or change), and never as a damaged scene file.

**Refusals.** A path operation started with a button or menu (transform
buttons, path templates, Paste Path) reports a refusal in a warning sheet with
one OK button (`showingRefusal`). Gestures and pen drawing open no sheet: a
frame drag keeps the last valid state, and the pen bar shows its own hint.
An anchor or grip released at a position the path calculation refuses keeps the last
valid shape (including valid steps of the same gesture) and shows the reason in a
non-modal line above the canvas, with a hint on what to do. The line stays until the
next successful change of that path or until the layer or the mode is left. Escape
cancels without a message. Slime, Music Notes and Particles share this display.

## Path clipboard

Editor only (`WSSPathClipboard.swift`), for every `WSSPathLayer`: **Copy Path**
and **Paste Path** exchange the shape as text. **Paste at Original Position** also transfers the frame via the
[path clipboard format](../formats/WSS-PATH-CLIPBOARD.md), which defines format,
limits, placement and what the target layer keeps. **Paste with Settings…** can also
transfer perspective and depth independently. The editor checks the pasteboard generation,
working revision, selection and image identity before committing the combined candidate. Pasting writes an ordinary
path as one Undo step; copying changes nothing. Both are unavailable while the
pen is active. There are no keyboard shortcuts, so text fields keep ⌘C and ⌘V.

## Shared path editing

Music Notes, Slime surface flow and Bézier Particles share path editing. `WSSPathLayer` is the whole contract:
the optional path, perspective and depth, the movement rectangle it is normalized to, visibility,
whether the path is active, whether closed paths are allowed, and a subject name.

Shared: anchor and grip edits, insertion, removal, smoothing, templates,
direction, canvas overlay and hit testing, mouse and keyboard handling, draft
validation while dragging, cancel, Undo and the inspector controls
(`WSSPathControls`). The path type, several editor members and the localized
strings keep their Music Notes names.

Specific to Music Notes: the Linear or Path switch, staff lines in the overlay,
the short fade hint, perspective, depth changes and playback.

A layer without closed paths gets no path type control and no closed template,
and a closed result is rejected without changing the layer. Technical error
identifiers from the shared geometry carry the subject of the edited layer
instead of `musicNotes`. Moving and resizing the movement rectangle still use
the layer's canvas transform and are not part of this contract.

Path groups: the optional layer key `pathLink` links Music Notes, Slime,
Bézier Particles and [text](TEXT.md#path-link) layers that share one path geometry; the invariant and its
validation (`WSSPathLink.swift`) are in the [scene format](../formats/WSS-SCENE-FORMAT.md#path-groups).
The path tools edit a whole group (`WSSPathGroupChange.swift`): dragging anchors
and grips, inserting, removing and smoothing anchors, templates, opening and
closing, and drawing or extending with the pen write the new anchors, `closed`
and movement rectangle to every member and validate the complete scene before
anything is installed, also for each draft of a canvas gesture. Direction,
enablement, perspective, depth and all other settings stay with each member; a
pen extension moves the depth change points, the anchored single-symbol place and the place of text
of every member by the same map. Groups with Slime offer no closed shapes.
Refusals name the member a conflict belongs to, and a shared scene budget as a
shared cause. Whole-path transforms (move, turn, scale, stretch, mirror) and
moving, resizing and turning the movement rectangle on the canvas change the
whole group the same way: an uneven stretch moves every member's depth change
points, anchored single-symbol place and text place by one map from the start of the
gesture, and a free turn refits the rectangle to the shortest side the largest
notes of any Music Notes member need. A free single symbol moves on its own and
keeps its position when the shared rectangle moves; Linear Music Notes move
within the shared rectangle. A pasted path (fitted, at its original position or
with settings) becomes the geometry of the whole group in one Undo step; selected
perspective and depth settings, and the pasted direction, apply to the target
layer only, and a refusal changes no member. Switching a linked Bézier Particles
source between open and closed path changes the group like the path type picker.

Group lifecycle (`WSSPathLinkLifecycle.swift`), each change one Undo step that
restores and redoes the exact UUIDs. Linking gives a target the geometry and
movement rectangle of a source and adds it to the source's group, or creates a
new UUID where the source has none; the target keeps all its other settings,
and linking two layers of the same group changes nothing. A target in another
group, the same layer, a layer type without groups or a layer without path data
is refused; groups are never merged. Unlinking removes `pathLink` from one
layer and keeps its path, rectangle and settings. Deleting a member keeps the
others. Whenever a group is left with one member, the same step removes its
`pathLink`; stored single-member groups still load unchanged. A duplicated
member stays in the group. Deleting a member's Music Notes path or switching a
member's Particles source away from a Bézier path, or taking a member's text off its
path by another arrangement or its reset, needs the member unlinked first; an explicitly confirmed combined operation unlinks and changes in one
step. Disabling a path, hiding a layer and mode changes that keep the path
keep the link.

In the editor (`WSSPathLinkControls.swift`) links are managed only from the
context menu of a layer list row; the clicked layer is the target, whatever is
selected. An unlinked layer with path data offers **Link with Another Path**: it
takes the path of the chosen layer. The submenu lists every other layer with path
data by its list name, numbered by list position where names repeat, with group
number and size of an existing group; a closed path is not selectable for a layer
that allows no closed path. A linked layer offers **Unlink Path (Group n)**. This
includes layers with an inactive path, Slime outside surface flow and hidden
layers; their mode, path state and visibility stay. The path templates menu holds
templates only. Group numbers and colors are presentation only and never saved: a
group keeps its number for the editor session while it exists (also through
Undo), a new group takes the smallest free number, and opening a scene numbers
groups in list order; colors repeat after eight groups, numbers do not. The layer
list and the path controls show the number in the group color; the path controls
also name the other members and offer no link action. **Delete Path**, a
Particles source without a path, a text arrangement other than **Along a path** and the reset of linked text ask before the combined operation (Cancel is the
default) and run it only for the unchanged layer, selection and model.

## Stage 3.1 staff data and geometry

A Music Notes layer can carry an optional layer-level `staff` object alongside
`path`. Omit it for a layer with no staff configuration. The object is
preserved when disabled, and these five fields are required when present. The two
optional extension fields are described under
[Staff extension to the canvas edge](#staff-extension-to-the-canvas-edge).

| Field | Model default | Bounds |
|---|---|---|
| `enabled` | false | Boolean |
| `spacing` | 12 | 1…256 logical canvas units |
| `width` | 1.5 | 0.25…64 logical canvas units, strictly less than spacing |
| `color` | white | SDR sRGB `red`, `green`, `blue` components in 0…1 |
| `opacity` | 0.45 | 0…1 |

Numeric values must be finite. Explicit null and unknown fields are invalid,
including inside the color object. The same rules apply to disabled staff and
hidden layers. Older strict readers reject a manifest containing `staff`.
Stage 3.1 persists settings and prepares CPU geometry. Stage 3.2 renders it
in desktop playback and Live Preview.

An enabled path supplies the middle line. Preparation uses the existing
adaptive Bézier subdivision in logical canvas units after X/Y scaling. It keeps
authored segment boundaries and uses the incident edge normals there. The
existing equally spaced playback table, validation and animation keep their
Stage 2 behavior. Linear movement uses the line through the region center at
the configured heading, from one rectangle intersection to the other. The
other lines use the same ends shifted by their respective perpendicular offsets.
A disabled saved path is ignored for this calculation.

Five bands are centered at −2, −1, 0, +1 and +2 times the spacing. The mesh
uses flat ends for open lines and the same join at a closed seam as at interior
points. It limits miter length to twice the offset distance, bevels sharper
turns, and uses separate flat cross sections at nearly reversing tangents.
The spacing is preserved as the nominal offset even on tight bends. A CPU
diagnostic flags sharp joins and locally folded offsets; distant
self-intersections remain as authored. Tight offsets and bevels can overlap,
especially on retraced segments. These cases do not invalidate the path.

The triangle list is grouped into five line ranges. Each vertex is a pair of
Float32 coordinates relative to a separate region-local origin. A single-entry
CPU cache is keyed by region size, curve (or linear heading), width and spacing.
A cache miss for a curve runs the same bounded adaptive subdivision as playback
to recover its exact edge sequence. Translation, playback direction, speed,
color and opacity can use the existing mesh. Each of the at most 4,096 edges
contributes at most 12 vertices per line, including the following join.
The maximum is 245,760 vertices (1,966,080 bytes, about 1.875 MiB of vertex
payload per layer). This bound excludes temporary CPU working arrays and cache
metadata. Meshes are derived data and are never serialized.

## Stage 3.2 Metal staff rendering

A visible enabled staff with positive opacity is composited immediately before
its notes, at the same painter-order position. The staff uses independent SDR
color and opacity and is visible at zero note count, opacity or speed. Its
presence does not change note instancing, playback or animation scheduling.

The staff uses the Stage 3.1 triangle list. On a coverage-cache miss one
small render pass writes opaque samples into a memoryless multisample
attachment and resolves them into an R8 texture. Both attachments are clipped
to the projected visible mesh bounds. The device uses eight samples per pixel
where supported and four otherwise. Repeated coverage of the same sample is
idempotent, including at tight folds, joins and self-crossings. In the main
render pass one quad reads the resolved coverage at actual render-pixel
coordinates, applies staff color and opacity once, and composites premultiplied
source-over. Uncovered pixels contribute zero. This preserves existing layer
ordering and keeps backing scale and the main scene target unchanged. Without
a separate coverage pass, direct source-over triangles would accumulate
opacity at overlaps; a per-pixel stencil could prevent duplicates but would
need a stencil attachment and still would not combine fractional coverage at
crossings. Extremely thin strokes can still lose coverage at some subpixel
positions when heavily reduced.

The vertex buffer length matches the triangle list (8 bytes per vertex).
The regression fixtures use 26,880 bytes for the open S-curve and 983,040
bytes for a complex four-turn loop at the 4,096-edge subdivision limit.
The absolute bound remains 1,966,080 bytes per staff, including bevels.
The resolved mask adds one byte per covered bounding-box pixel before
hardware padding. A 600 × 120 box would use about 70 KiB, and a box filling
a 3840 × 2160 target about 7.9 MiB. Up to one completed mask per prepared
staff is cached. In-flight changes can temporarily retain additional masks;
the multisample attachment uses tile memory. With unchanged projection, the
steady-state cost is one staff draw plus the existing note draw if applicable.

Geometry keys include region dimensions, enabled curve shape or linear
heading, width and spacing. Style and note playback edits reuse the GPU mesh
and mask. Region translation and projection changes reuse the mesh and rebuild
the projected mask. Masks are published for reuse only after GPU completion.
In-flight command buffers retain their encoded resources through completion.


## Stage 3.3 staff authoring

Use the Music Notes Inspector’s Staff section to show or hide the five lines.
When enabled, the section offers numeric spacing and thickness in logical
canvas units, an SDR color well, and an opacity slider and numeric field.
Numeric fields show their bounds and reject invalid drafts. Thickness must
remain strictly smaller than spacing. A slider gesture updates Live Preview
and registers one Undo step, while field edits, colors and toggles are
independently undoable. Disabling the staff retains its style. Reset to
Defaults removes the optional staff configuration, restoring its off state
and model defaults. It preserves the movement frame and the authored curve
while switching to Linear as before.

The editing Canvas draws the staff of every visible layer with the same Metal
mesh and coverage as playback, in painter order and with depth changes. During
a path drag it follows the valid drafts together with the resting notes. The
path guide and its markers draw above it. App-wide UI scaling applies to the
Inspector and existing handles, independently of staff geometry.
The Inspector shows a quiet hint when the current prepared staff flags sharp
joins or locally folded offsets; it retains the authored spacing.


## Staff extension to the canvas edge

Optional Booleans `staff.extendStart` and `staff.extendEnd` continue the five
lines of an enabled **open** path beyond the start or the end of its travel,
matching the canvas markers: with `direction` `forward` the start is the first
anchor and the end the last one, with `reverse` it is the other way round.
Changing the direction keeps both values. The editor
stores `true` or omits the field, so a scene without the option keeps its
encoded form; null and non-Boolean values are invalid. Readers before 0.10.0
reject a manifest containing either field. Closed paths, Linear movement, a
disabled staff and single-symbol modes ignore the stored values.

Each of the five lines continues as a straight strip along the Bézier tangent of
the anchor at that end (a handle shorter than 0.5 units is skipped for the next
control point). It starts at the flat cross section of the existing mesh and keeps the
offset, width, perspective factor and depth progress (0 or 1) of that end.
The strip is clipped to the canvas rectangle, not the movement frame. A line
whose end lies outside the canvas and points back into it is not extended.
Path, playback table, note instancing, perspective progress and depth change
positions are untouched; perspective and depth keep counting along the anchor
order, whatever the direction of travel.

The strips are added to the existing triangle list, so there is no additional
draw call or render pass. They add at most 180 vertices (1,440 bytes, plus 720
bytes of depth progress). The coverage mask covers the enlarged mesh bounds, at
most one byte per output pixel. With an option on, the geometry key also
includes the region position and canvas size, so moving the movement frame
rebuilds the mesh. With both options off the key, mesh and mask are as before.

With perspective, the outer lines of the path converge or diverge towards the
centre line while the extension keeps the spacing of the end constant. The
angle between them is about atan(2 × spacing × change of the factor / path
length) for the outermost lines, which only shows on short paths with a strong
change.

## Single-symbol placement

The optional layer-level `placement` selects `animatedPath`, `freeSingle`
or `anchoredSingle`. Omission keeps the existing animation, including either
linear or Bézier travel. The existing `musicNotes` settings remain valid and
retain the animation style. The optional `freeSymbol` and `anchoredSymbol`
objects store the independent `symbol`, `size`, `color` and `opacity` for each
single mode. Their defaults are quarter note, 48 logical units, white and
0.85 opacity. Symbols use the existing IDs and validation bounds.

- **Free.** The optional `freePosition` is a pair of finite logical canvas
  coordinates in −1,000,000…1,000,000, with the origin at the lower left. It
  defaults to the center of the movement region. The Canvas draws the neutral
  symbol and supports picking and dragging it, with one Undo step per drag.
  The Inspector also accepts X/Y coordinates. Moving the symbol leaves the
  movement region and stored path unchanged. The full 4…1024 size range applies
  without the region cap.
- **Attached.** The optional `anchorPosition` is a finite percent in 0…100,
  default 50. It follows the authored order, independent of travel direction.
  On an open path, 0 and 100 are the separate endpoints. On a closed path they
  coincide. An attached symbol reuses the Bézier playback table and updates as
  the path changes. When the path is disabled or absent, the symbol stays at the
  movement-region center until Path is enabled. The existing region size cap
  applies. Optional Boolean `alignToPath` defaults to false. When active on a
  path, the authored tangent controls the baseline orientation. The existing
  gentle rotation is added to that orientation.

Both modes reuse the atlas and path pipeline with one instance at a fixed
base position and no travel fade or periodic copies. The shared gentle motion
controls still animate the symbol about its base position in Live Preview and
desktop playback. With no active gentle motion, a single symbol does not
advance the playback clock on its own. The static editing Canvas shows the
neutral pose. Lines render only in the animated mode, and mode changes keep
their data and both single-symbol styles. Reset clears the placement overrides
and returns to the previous animated defaults. All new fields are strictly
validated even in inactive modes; explicit nulls and unknown fields are invalid.
Earlier strict readers reject manifests containing these fields.


### Single-symbol rotation modes

The Inspector calls the existing sinusoidal movement Gentle Rocking. The
`rotation`, `rotationStrength` and `rotationFrequency` fields keep their
existing names, ranges and defaults. Animated notes continue to use them.

Each single-symbol style (`freeSymbol` and `anchoredSymbol`) may additionally
store these optional fields:

| Field | Values | Default |
|---|---|---|
| `rotationMode` | `none`, `rocking`, `continuous` | Existing `musicNotes.rotation` decides between `none` and `rocking` |
| `spinPeriod` | 5…300 seconds per revolution | 60 |
| `spinDirection` | `clockwise`, `counterclockwise` | `clockwise` |
| `spinAxis` | `imagePlane`, `vertical` | `imagePlane` |

Continuous rotation and rocking are mutually exclusive. Hover is independent.
Spin settings remain saved when another mode is selected. Metal applies the
signed wrapped turn about the same symbol center, on top of the optional
path tangent. The clock is reduced modulo the period before conversion to
Float. The static editing Canvas continues to display the neutral pose.


The axis selector appears only under continuous rotation. In the image plane
the symbol spins as before. For the vertical axis, the vertex shader
multiplies the local X offset by the signed cosine of the spin angle. The
local height and center stay fixed. Keeping the UVs and disabling face culling
shows the mirrored back. At exact quarter turns the quad collapses without
invalid coordinates. The projection precedes any path-tangent orientation.
The clockwise setting represents the right edge initially moving toward the
viewer; counterclockwise represents the left edge moving toward the viewer.
Under orthographic projection and identical treatment of both faces, both
directions look the same.

## Depth changes

The depth data, image references and inspector controls are shared with
[Slime surface flow](SLIME.md#depth-control), without the staff option.

Enable Path in the animated placement mode and choose a source-over image
in the Depth Changes section. Set the starting side and up to eight change
points. Each point starts a new section at its authored percent and has its
own side. Positions must be strictly increasing and greater than 0 and
less than 100. The Inspector supports adding, editing and removing points
with separate Undo actions. The Bézier editor retains its existing handles.
Reset removes the note layer's depth configuration.

The optional layer object `depth` contains `enabled`, `target` (an image
layer UUID), `start` and `changes`. `start` and each change's `side` are
`inFront` or `behind`; each change has a `position` in percent. The image
stores its optional identifier in `depthID`. Reordering or renaming does
not change that identifier. A hidden, missing or ineligible image, an
inactive path, a disabled depth configuration or single-symbol placement
uses the ordinary painter order. The configuration is retained so it can be
restored by Undo or re-enabled. Duplicate image identifiers are invalid.
Scenes without these fields retain their original rendering; older strict
readers reject scenes that include them.

The composition schedules each source's behind notes immediately before
the selected image and its front notes immediately after it, in the same
Metal render pass. The existing final image draw supplies its true alpha
including effects and layer opacity; there is no additional silhouette
texture. The note center's authored path position selects exactly one side,
including in reverse playback. In a closed loop 100% is equivalent to 0%;
a different final section and starting side produce a defined depth change
at that crossing. A side switch under an opaque silhouette can immediately
cover or reveal part of the note without changing its position or size.
Staff lines remain at the original layer slot by default. Other draws retain their
relative order; the depth-routed notes are now ordered at the target, so
layers originally between source and target can cover or be covered by them.

Depth routing adds one instanced draw per active source, a 48-byte uniform
payload per path-note draw, and no new textures or persistent GPU buffers.
The bounded shader test checks at most eight points per vertex. The routing
plan is prepared with each resource snapshot. Playback and its clock are
shared with regular path notes.


### Path aids on the Edit Canvas

Editor-only drawing in `WSSMusicNotesPathOverlay` (layout in
`WSSPathOverlayGuides.swift`), shared with Slime surface flow. It is redrawn only
when the static canvas updates, takes no events itself (the canvas hit-tests its
marks, see below), and does not appear in the animated preview, on the desktop or
in thumbnails.

- For a selected visible layer with an active path, in both modes: a labeled
  **Start** at the beginning of travel (square) and **End** (orange dot); with
  reverse direction they swap ends. A closed path has only **Start**, at its first
  anchor. Filled arrows point along the travel direction, one per 160 screen
  points, at most eight, none below 24 points; they move aside or are left out
  where a label, tick or editable anchor is.
- While depth changes are enabled (animated path placement only), numbered ticks
  mark the change points at their share of the arc length from the first anchor.
- While the depth changes also take effect (`WSSMusicNotesDepth.plan` routes the
  layer, so the target is a visible source-over image), sections in front are
  solid and sections behind are dashed. This shows the configured side, not the
  per-pixel cover by the image's alpha.
- The inspector gives every section as text. Focusing a position field, using a
  side picker or pressing a change heading highlights its tick (larger, ringed
  number). The highlight is editor state: not saved, no Undo.

#### Editing change points on the canvas

`WSSDepthCanvasEditing.swift`, for the selected visible path layer with enabled
depth changes, also while the target takes no effect. Only
`depth.changes` is written; path, other parameters, scene format and renderer are
untouched.

- A press on a tick or number selects it; moving 3 points starts a drag. Anchors and
  grips (path edit mode) and the resize and rotation handles of the movement frame
  win over a mark; a mark wins over moving the frame and over selecting a layer.
  Space pan and active brushes keep their input.
- The drag searches only 12 screen points of arc length around the current place,
  in steps of 4 points of pointer movement, so crossings and nearby stretches do not
  capture the mark. Values are tenths of a percent, kept 0.1 away from the
  neighbors, 0 and 100; a closed path does not wrap across its seam.
- One Undo step per drag; Escape restores the model from before the drag.
- The context menu removes the mark under the pointer, or adds one at the path
  position under it (two entries at a crossing), switching to the other side than
  the section it splits. It uses the same layer operations and the limit of eight as
  the inspector.

### Apply depth changes to staff lines

The Inspector offers Notes Only (the default) and Notes and Staff Lines
when staff is enabled and a visible source-over image is selected. Optional
`depth.includesStaff: true` applies the same sections to all five lines.
Omitted or false retains the original staff draw. A missing, hidden or
ineligible target restores the original order for both symbols and staff.

Staff triangles carry the normalized cumulative distance of their
centerline endpoints. The existing coverage pass interpolates this value
at each MSAA sample, including when a boundary cuts through a triangle.
The authored path controls all five bands together. Closed paths map 100%
to 0% as for symbols; each face of the seam uses its adjacent section.
The shader and mesh keep the original position, spacing and width.

The same R8 mask encodes disjoint front and back sample counts. At a
self-intersection where areas of different depths overlap, the front
section wins at each overlapping sample. This avoids applying staff opacity
twice. The main pass composites these counts on their respective sides of the
image draw and accounts for mixed coverage at antialiased boundaries.
No separate mask texture, new pipeline or per-line draws are needed.

The optional GPU distance buffer uses four bytes per existing vertex,
up to 983,040 bytes per routed staff. The cached mask uses the same dimensions
and storage as before. A coverage-cache miss adds one mesh draw. The
composite adds one quad draw per routed staff. Moving depth boundaries
invalidates coverage but reuses the geometry and vertex buffers.

## Perspective along the path

The Perspective inspector controls apply to animated notes on an active open
path. Enable Perspective to use the default 100% at the authored start and
30% at the end. Use Swap Start and End to reverse the size gradient
independently of travel direction. Values are 10…200%. Both endpoints
interpolate linearly over normalized arc length, so the default center factor
is 65%. A closed or disabled path suspends the effect and retains its saved
values, avoiding a discontinuity at a closed join. Selecting Linear or a
single-symbol placement also suspends the effect. Reset clears the settings.

The optional layer object `perspective` takes `enabled`, `start` and `end`.
All fields are required when present and validated even while disabled.
The value type and its inspector controls are shared with
[Slime surface flow](SLIME.md#perspective), which has its own settings beside
them. Omitted, disabled and enabled 100%/100% settings use the original geometry
and renderer behavior. Older strict readers reject this optional field.

The Metal path shader multiplies the usual drawn symbol size by the local
factor and still caps the result at 48% of the smaller region side and at 512
units, or at the configured size where that is larger. Hover amplitude uses the resulting symbol size. The path position,
travel speed and rocking angles are unchanged. The shader receives a
16-byte uniform vector; no new textures, pipelines, instance data or draw
calls are required.

The same factor scales the stroke offsets and widths at each flattened
centerline sample. The staff holds the original centerline, sample
positions, topology and vertex limits. Only an effective perspective change
invalidates staff geometry and coverage. The editing Canvas uses that same
mesh. The depth sections still use the original arc-length percentages and
the existing mask counts, with unchanged alpha and painter-order rules.
