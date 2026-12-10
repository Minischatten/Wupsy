# Slime

Slime is a sortable native WSS layer. The hanging filament stretches, releases
one drop per cycle, and retracts to its anchor. Direct Drop grows and releases
one drop from the same kind of anchor without forming a long filament.
[Surface Flow](#surface-flow) moves a material segment along an open Bézier path.
Preview and desktop playback use the same analytic Metal renderers. The scene clock supplies time, so evaluating
a frame does not depend on earlier frames or on the display refresh rate.

## Plan and status

Slime is planned as a sortable native WSS layer with its own Metal draw path.
The approved sequence is:

1. Prototype a hanging filament, pinch-off, retraction and bounded fall.
2. Integrate the hanging mode into WSS and the editor.
3. Add independent drops and source regions.
4. Add surface flow guided by an open Bézier path, in the steps below.
5. Reactive slime puddles: an optional placed puddle or catch surface with
   temporary impact deformation, slowly decaying waves, optional small splashes
   and bounded transient spreading. Material accumulation must stay bounded.
   Evaluate whether existing Ripple techniques fit. Done in the
   [puddle steps](#puddle-steps).
6. Final targeted performance measurement of Slime (step 4.6 below). Done.

Optional later extensions, deferred and not required for the first complete
Slime version: scalar masks for surface flow. Local background distortion
(light refraction) was taken up again in phase 6 (6.1 analysis, 6.2 visual
prototype, 6.3 integration) and is described in [Light refraction](#light-refraction).

Phases 1 to 3.4.1, the phase 4 steps 4.1 to 4.6 and the steps 5.1 to 5.5 are
complete and accepted. **The planned Slime development is provisionally
complete.** The final measurement (4.6, accepted on 2026-11-30) found no need
for optimization. Separate and not part of this effect's open work: the
sporadically unconfirmed Metal presentations, see
[Metal presentation](../METAL-PRESENTATION.md).

Later extension ideas stay deferred. The
[Slime performance report](../SLIME-PERFORMANCE.md) holds the reference of phase
3.4 and the final measurement of 4.6, with the possible later points of
examination. Earlier reports are in the
[development history](../history/SLIME-DEVELOPMENT.md).

### Phase 4 steps

1. 4.1 Visual prototype in the debug preview, with the material correction
   4.1.1. Complete and accepted.
2. 4.2 [Shared path editing](MUSIC-NOTES.md#shared-path-editing) with Music
   Notes, without a visible change. Complete and accepted.
3. 4.3 Integration into WSS, inspector, Live Preview and desktop, one segment
   at a time. Complete and accepted.
4. 4.4 Several segments, emission interval, variations, seed and limits, with the
   organically merged overlaps of 4.4.1. Complete and accepted.
5. 4.5 [Optional falling drop](#drip-at-the-path-end) at the path end, with the
   timing label "Emission Interval" (4.5.1). Complete and accepted.
6. 4.5.2 [Perspective](#perspective) for surface flow, with its visual
   prototype (A), integration (B), path keyboard hints (B.1) and the
   [open arc template](#editing) (B.2). Complete and accepted.
7. 4.5.3 A Depth control, visual prototype: pixel exact split of continuous
   segments, behind and in front as in
   [Music Notes](MUSIC-NOTES.md#depth-changes), continuous transitions, self
   crossings and merging, with a comparison of merging across depth sides,
   perspective, and drops that keep the depth side of the actual exit anchor.
   Complete and accepted; each side merges for itself.
8. 4.5.3 B Regular [depth control](#depth-control) with image selection and
   controls shared with Music Notes. Complete and accepted.
9. 4.6 A measurement plan and 4.6 B
   [final measurement](../SLIME-PERFORMANCE.md#abschlussmessung-phase-46) of
   representative scenes after the puddles of phase 5. Complete and accepted.
   Single costs such as the split per pixel or skipping tiles of one depth side
   were not isolated.

### Puddle steps

The puddle is its own WSS layer type with a generated or an individually painted
shape. Both use one mask based surface: a raster mask, the
distance field and height profile derived from it, and the Slime material.

- 5.1 A Material prototype in the debug preview. Complete and manually
  accepted.
- 5.1 B Reactive prototype in the debug preview with direct drops: hits,
  sinking, reactions and provisional budgets. Complete and manually accepted.
- 5.1 B.1 Wave perspective and drops over budget in the prototype. Complete
  and manually accepted.
- 5.2 Regular [Slime Puddle layer](#slime-puddle) with the generated shape,
  with the German name correction 5.2.1. Complete and manually accepted,
  including the approximated display while a shape is being prepared. The
  technical limits and resource budgets stay until the final measurement.
- 5.3 Automatic drop detection and impact reactions for all three Slime
  sources, in three steps:
  - 5.3 A Shared [falling drop events](#falling-drop-events) of all three
    source modes. Complete and accepted.
  - 5.3 B Automatic [hits and taking up drops](#hits-and-taking-drops), with the
    layer order and depth rules and regular and short absorption. Complete and
    manually accepted.
  - 5.3 B.1 Correction of the shared [transform handles](#transform-handles).
    Complete and manually accepted.
  - 5.3 C [Impact reactions](#impact-reactions), inspector and integration, with
    the label correction 5.3 C.1. Complete and manually accepted.
- 5.4 [Custom shape](#custom-shape): brush editing with the existing mask
  tools, with an extendable paint area; 5.4 A the empty initial shape, 5.4 B
  handles beside the brush while the area is empty. Complete and manually
  accepted.
- 5.4.1 [Show Anchor](#show-anchor): the material at the anchor of the hanging
  filament can be hidden. Complete and manually accepted, including its
  visual limits.
- 5.4.2 [Independent formations](#independent-formations) within one source
  rectangle, “Number of Drip Sources” in the interface: analysis (A) and
  implementation (B) complete and manually accepted.
- 5.5 Optional [splashes](#splashes): 5.5 A, the visual prototype in the debug
  preview, and 5.5 B, the regular integration, are complete and manually
  accepted. The prototype view was removed.

Not binding and no condition for the first complete Slime version: a separate
floor or catch mask that takes drops landing beside a puddle, lets them spread
briefly and fade, without a lasting puddle or regular impact waves. Neither
analyzed nor implemented.

Accepted decisions from the prototypes:

- One mask based surface for generated and painted puddles; the inflated
  height. The unsmoothed distance is no option.
- A hit lies in the first large enough stretch of material. Drops over budget
  are absorbed instead of falling through; no inspector warning is needed.
- All three reactions, soft being the default, heavy for very viscous material
  and ringing deliberately reminding of thinner liquid or water. Wave
  perspective 25 to 100 %, default 100 %. The reaction budgets stay for now.
  Reaction strength is to be adjustable. These settings appear with 5.3, when
  they have an effect.
- Accepted limits: waves run straight past holes and bays, reactions are weak in
  very narrow parts, a very flat perspective makes the dent slit like, absorbed
  drops sink in a simple way and reactions are faint on dark or translucent
  material. No further liquid simulation.

### Slime Puddle

An own layer type, in the interface “Slime Puddle” and in German
„Schleimpfütze“, independent of Slime sources: a resting flat body of the
Slime material. Without impacts it is static and needs no continuous rendering.

WSS layer, strict: `type` `slimePuddle`, `name`, `visible`, `transform`
(center, size, scale, rotation as for images; canvas Y up) and `puddle`. The
reaction keys are optional and omitted at their defaults, so puddles saved
before them load and save unchanged; all other keys are required:

| Key | Range | Default | Meaning and reason for the range |
| --- | --- | --- | --- |
| `irregularity` | 0…0.4 | 0.22 | Lobes of the contour; more would pinch it apart. |
| `seed` | UInt32 | random from the "+" menu | Contour and undulation. |
| `doming` | 0…1 | 0 | Flat middle to the accepted domed profile. |
| `rimWidth` | 4…80 px | 22 | Below 4 px no rim is visible; above 80 px it is a dome. |
| `undulation` | 0…2 | 1 | None to twice the accepted strength. |
| `color`, `reflectionColor` | RGB 0…1 | as Slime | |
| `opacity` | 0…1 | 1 | |
| `gloss` | 0…2 | 1 | As Slime. |
| `impactReactions` | Bool | true | Optional. Dent, wave and contour bulge; drops are taken either way. |
| `reaction` | `soft`, `heavy`, `ringing` | `soft` | Optional. |
| `reactionStrength` | 0.25…2 | 1 | Optional. Factor on the strength from drop size and speed; below a quarter nothing shows. |
| `wavePerspective` | 0.25…1 | 1 | Optional. Below a quarter the rings read as lines. |
| `splashes`, `splashStyle`, `splashStrength`, `splashAdapts` | | off, `subtle`, 1, true | Optional, see [Splashes](#splashes). |
| `puddleID` | UUID | none | Optional, a layer key beside `puddle`. Permanent identity for drop sources that name this puddle, scene unique, see [Target puddle](#target-puddle). |
| `refraction`, `refractionStrength` | | off, 0.5 | Optional, as for Slime, see [Light refraction](#light-refraction). Omitted at their defaults. |

- Width and height (size times scale) 16…4096 px: below, the shape cannot be
  seen; above, the local surface is coarser than four scene pixels.
- At most 8 puddles per scene, separate from all Slime source budgets.
- The body alpha is 0.87 as for Slime. One coverage per pixel, so nothing adds
  opacity within a puddle; puddles and other layers compose in layer order.
- Nothing derived is stored. The same values give the same shape.
- A painted [custom shape](#custom-shape) replaces only the mask.
- Editor: add from the layer menu; move, resize freely at corners and edges,
  rotate. The inspector shows rotation in degrees. The canvas shows the puddle
  whether or not it is selected.

### Custom shape

The inspector offers “Generated Shape” („Generierte Form“, the default) and
“Custom Shape” („Individuelle Form“). The first switch to the custom shape
creates an empty mask over the unchanged rectangle and turns the brush on, so
painting can start at once.
Both shapes keep their data while the other one shows: switching back keeps the
painted mask, switching again restores it, also when it is empty, and painting
never changes the generator settings. The custom shape hides the contour irregularity; the seed
stays because it also shapes the surface undulation. Size, position and rotation
belong to the layer and are shared by both shapes.

File format, strict, in the `slimePuddle` layer:

- `shape`: `custom`; omitted for the generated shape (`generated` is accepted).
- `mask`: the image definition of other WSS masks, restricted to an 8-bit
  grayscale or opaque PNG with `encoding` `image`, `filter` `linear`, `edge`
  `clamp`, `mipmapped` false, `uvScale` [1, 1] and at most 2048 pixels per side.
  Required for `custom`; kept, referenced and validated while the generated
  shape shows. A missing, damaged or differently sized file fails to load.

The mask is the material area: coverage of one half and more is material,
antialiased pixels place the contour between pixels. It is no opacity map; the
puddle's opacity still applies to the whole body. It is stretched over the
puddle's rectangle, row 0 at its top, and follows scaling and rotation.

Editing, on the static canvas with the mask tools of the other WSS masks:

- “Brush” („Pinsel“) is a toggle because the puddle is also moved and resized
  on the canvas; only the first switch to the custom shape turns it on. While it
  is on, clicks reach no other layer; Escape or the toggle ends it, as does
  selecting something else.
- While the mask has no material (no texel covered by half or more), the usual
  transform frame stays beside the brush. The eight square handles resize, the
  round one rotates, and dragging the frame lines moves the area (within 6 pt, at
  most a fifth of the shorter side); everything else paints, and a handle drag
  never starts a stroke. Escape ends a handle drag before it ends the brush. The
  frame depends only on the current mask, so it disappears once material is
  painted, filled or imported, and returns after clearing, erasing everything,
  undo or reopening an empty shape. Outside the brush the whole puddle can be
  transformed as before, painted or not.
- An empty area is painted, filled or extended at the resolution of its current
  size (one mask pixel per scene pixel, at most 1024), whatever it was created
  with. An empty surface is not prepared and follows a resize at once.
- An antialiased round brush without opacity, sized in scene pixels and round in
  the scene also on stretched or turned puddles. “Eraser” („Radierer“) or Option
  at the start of a stroke removes material. A stroke continues across fast
  pointer movement and is clipped at the paint area.
- The Mask menu clears, fills or imports a PNG or JPEG mask, which is stretched
  over the rectangle. There is no remove; an empty mask is a valid state without
  material, hits or waves, still selectable and paintable.
- “Extend Paint Area” („Malfläche erweitern“) adds a chosen number of scene
  pixels of empty room on the left, right, top or bottom of the puddle's own
  rectangle. Whole mask pixels are added and the rectangle grows and moves with
  them, so painted material keeps its place and size, also when turned. It stops
  at 2048 mask pixels or 4096 scene pixels per side. It changes the layer's
  size, which the generated shape would also use.
- Every completed stroke, clear, fill, import, extension and shape switch is one
  undo step. Duplicates share the mask file until one of them is edited; saved
  masks are never rewritten, every change is a new `assets/editor-*.png`.

Preparation: while a stroke runs only the mask tint on the canvas follows the
pointer. Surface, distance field, height, normals and area labels are computed
after the stroke, not per pointer event; a running canvas or preview preparation
is cancelled or its result replaced by that of the newest mask. One completed
change is prepared up to three times (validation, canvas, Live Preview), reused
where their lifetimes overlap. Hits and waves always use the prepared surface of
the current mask.

Three resolutions are involved: the puddle's size in scene pixels (16…4096), the
stored mask (at most 2048 per side; created at one pixel per scene pixel and
at most 1024), and the prepared texture (at most 1024 per side including 10 px
padding). The 2048 limit of stored masks is provisionally accepted. Scaling a
puddle up does not add mask detail. Extending beyond about
1000 scene pixels per side makes the prepared texture coarser than one scene
pixel. Strokes thinner than about two prepared texels may vanish, gaps narrower
than that may close, and narrow parts have a flatter profile.

Resources of a custom shape: one grayscale PNG per saved mask state; at most
4 MB of mask bytes while a surface is prepared or painted, plus the brush
transaction's buffers during a stroke (about five bytes per mask texel). The
prepared surface costs the same as for a generated shape and counts towards the
128 MB image budget; an empty shape has a 3 × 3 surface. Single Release timings
are in the [history](../history/SLIME-DEVELOPMENT.md#phase-54-custom-puddle-shapes).
The [final measurement](../SLIME-PERFORMANCE.md#abschlussmessung-phase-46) led to
no change of resolution or budgets.

Test wallpaper: `Test-Wallpaper/WSS-Slime-Puddle-Custom-v1`.

### Puddle drain

A painted puddle can carry a second mask, the drain opening: where it covers a
texel of the slime area, the material ends and the slime sinks towards it. A
generated shape keeps the masks but does not apply them. Without a drain mask
nothing changes in file, memory or rendering.

File format, strict, in the `slimePuddle` layer (WSS stays version 1):

- `drainMask`: the image definition of `mask` (8-bit grayscale or opaque PNG,
  `encoding` `image`, `filter` `linear`, `edge` `clamp`, `mipmapped` false,
  `uvScale` [1, 1]). It needs `mask`, a different asset and the same `width`
  and `height`; otherwise the project fails to load. It is kept, referenced and
  validated while the generated shape shows.
- `drain`: optional object with the optional keys `motion` (`none`, `waves`,
  `detail`; default `detail`), `field` (`direct`, `smooth`; default `smooth`),
  `lowering` (0…1.5, default 1), `speed` (0…200 px/s, default 60) and `detail`
  (0…2, default 1). Defaults are not written. Without `drainMask` any `drain`
  key is rejected. Unknown keys and `null` are rejected.
- Wupsy 0.9.1 and earlier reject a layer with `drainMask` or `drain`.

Meaning: the settings of the G2/G2a analysis ([G2](../analysis/Maskenabfluss-Prototyp-G2.md))
are the technical basis. `motion` `none` only switches the movement off, the
lowering towards the opening stays; `waves` moves fronts towards the opening,
`detail` adds a moving surface structure (strength `detail`). `direct` follows
the shortest way to the opening (geodesic distance, 2 bytes per texel),
`smooth` the inflow of a potential (Poisson solution, 4 bytes per texel). The
ranges come from the analysis: 1 is the accepted strength of lowering and
structure; speed 60 px/s is the accepted wave speed; the upper limits (1.5, 2,
200) still look controlled in the analysis scenes.

Effective drain: only an opening that touches slime material has an effect. An
opening apart from the material, or without any covered texel, leaves the puddle
exactly as without a drain and does not activate animation.

Preparation (`WSSSlimeDrainPipeline`, three stages, bounded caches):

1. Base surface of the slime mask (as for any custom puddle, one cached base).
2. Flow field from base and opening for the chosen `field`: unaffected by
   lowering, speed, structure, motion, colour, opacity, refraction and
   visibility; at most two cached flows, concurrent requests for the same key
   share one computation, a superseded preparation cancels at stage borders.
3. Bake: the lowering is baked into the normals and thickness of the main
   texture; the flow texture holds a compact phase code (`r16Unorm`, direct) or
   phase and potential (`rg16Unorm`, smooth). A changed lowering or field
   re-prepares the surface and reuses the stages; changed speed or structure
   strength only change shader uniforms.

Static lowering (`motion` `none`, or speed 0) needs no flow texture and no
animation. Animated drains add the flow texture (2 or 4 bytes per texel, counted
with the puddle's texture bytes) in the same pass; there is no extra render pass
or blit. The waves and the structure derive their direction from the flow texture
in the shader and take their time only from the scene clock, so Pause freezes
them and previews use the deterministic time. A scene animates only while a
visible puddle (opacity above 0) has an effective animated drain.

Editor: with a painted shape selected, **Draw: Slime Area | Drain** chooses the
mask the brush paints. The drain mask is created empty at the grid of the slime
mask when first chosen; brush, eraser, size, undo, redo and Escape work as for the
shape (hard strokes, no brush opacity). **Remove Drain** deletes the mask and
resets the settings. The inspector shows motion, flow, lowering, speed and
structure strength while a drain mask exists; speed is hidden for `none`,
structure strength unless the motion is `detail`; settings persist while
switching. The opening is shown orange and striped over the slime area. Extending
the paint area extends both masks on one grid in one undo step; a new or renewed
slime mask of other dimensions takes the opening along, stretched over the same
rectangle (maximum of the covered pixels), in the same undo step. There is no
separate import of a drain mask. Saved masks are never rewritten; duplicates
share them until one is edited; the backup format is unchanged.

Drops over an opening are not absorbed there (the opening is no material); a
drop is only taken by material further along its path. Drops do not trigger
waves at the opening (tested on the production hit and frame path, as is the
backup and restore of both masks and all drain settings). For a grate, place a transparent image layer with the bars
above the puddle.

Limits: both masks together count towards the existing mask byte budgets; the
flow solution runs in Double precision with at most 6000 sweeps; very large
puddles (about 1000 scene pixels per side and more) use the coarser prepared
grid of the puddle. Targeted measurements of speed and memory are part of a
later step; the prototype values of G2/G2a are not product values.

Test wallpapers: `Test-Wallpaper/WSS-Slime-Drain-Mask-Floor-v1`, `…-Variants-v1`,
`…-Special-v1` (generator `scripts/generate-wss-slime-drain-mask-fixtures.py`).

### Transform handles

Shared Canvas geometry for all layer types: square handles resize, at the four
corners and where a layer allows it at the four edges; the one round handle on a
stem 28 pt above the top edge rotates and changes nothing else. A layer that
reaches clearly beyond the top of the canvas can have its rotation handle
outside the visible area; this is accepted, and moving the layer or the
inspector field helps.

Preparation (`WSSSlimePuddlePrepared`): a generated contour is rasterized to an
8-bit `WSSMaskBitmap` at one mask pixel per scene pixel, a custom shape brings
its stored mask; `WSSSlimePuddleField` then derives signed distance, height and
normals, at most 1024 texels per side (a technical starting limit). It runs only
when size, irregularity, seed, doming, rim width, undulation or the mask
change; position, rotation, material and visibility
reuse it. Equal surfaces share one `rgba16Snorm` texture; mask, height and
normal arrays are released, the signed distance stays for later hit tests. On
the canvas a puddle being resized shows its previous surface stretched until
the exact one is ready; playback waits for the exact one. No screen sized
texture and no readback. The textures count towards the 128 MB image budget.

Per puddle of W × H texels (size plus 10 px padding per side): 8 bytes texture
and 4 bytes retained distance per texel; 480 × 240 px about 1 MB and 0.5 MB, the
maximum about 8.4 MB and 4.2 MB. The
[final measurement](../SLIME-PERFORMANCE.md#abschlussmessung-phase-46) led to no
change of resolution, memory or number of puddles. It timed preparation in
Release only.

### Falling drop events

`WSSSlimeDropSources` is the one analytic source of the falling drops of all
three modes. It is prepared from a scene and renders nothing; the puddle hits
use it.

Identity and values:

- A source is its scene layer index. Hidden or fully transparent layers, speed
  zero and flows that shrink at their end have no source.
- An event is `(source, event index)`: the index of the event grid that also
  seeds its variations. Without variation it only names the event. The same
  parameters give the same events after copying and reopening.
- A drop carries the start of its event, release and end of its fall in scene
  seconds, the drop center at release and the unit direction in scene
  coordinates (Y up), its diameter, the fall law
  `min(distance, acceleration · t²)` and the fade length at its end.
- Material is a source value: color, reflection color, body alpha 0.87, layer
  opacity, gloss and the compensation of the perspective material variant.
- Depth is a source value for surface flow with an effective depth control: the
  target image's layer index and the side at the exit anchor, kept for the whole
  fall. A missing or hidden target gives none, as when drawing.

Agreement with the drawing: timing, release geometry and fall come from the
functions the renderers use (`intervalEvents`, `cycles`, the durations and the
hanging shape of `WSSSlimePrototype`, `flowSchedule`, `flowEvent` and
`dripFall`). `state(of:at:)` returns center, half width and half length and
visibility through the same frame functions.

Differences between the modes:

- Release: 0.85 (Direct Drop) or 3.8 (Hanging Thread) animation seconds after
  the start; surface flow at the release of its drip, in scene seconds.
- Fall acceleration: 96 times the layer's vertical scale for an emission
  interval; an automatic cycle also counts the fall in animation seconds, so it
  is multiplied by speed². Surface flow always uses 96.
- Distance: the layer distance less the way already covered at release.
- Size: size variation per event; surface flow includes the perspective size at
  the exit. A drip's state has a round width; its tail trails behind within it.
- Spawn rectangles move the origin per event.

Windows and bounds: `drops(from:to:)` returns the drops whose free fall overlaps
the window. A caller moves `from` back by the length of its reaction (about
2.5 s later). It walks each source's events newest first from `to` and stops at
the longest life of that source, so the work does not grow with the scene time;
there is no history or cache. `maximumDrops(window:)` bounds the result: per
source 8 drops already falling plus the events that the shortest actual gap
allows in the window. No valid source has a gap below about 0.27 s, so a 2.5 s
window holds at most 19 drops per source and about 300 per scene; the existing
budgets of 8 per source and 64 per scene of drops falling at once are
unchanged.

Resources: a few hundred bytes per source and an array per query; no textures or
passes. Each source has a static box around everything its drops reach, for a
cheap rejection per puddle. A changed source parameter needs a new value.

### Hits and taking drops

`WSSSlimePuddleInteraction` is prepared with the scene's resources, only where a
drop can reach a puddle; the static Canvas has none. Nothing is stored in WSS.

Which puddle a drop may meet:

- Only a puddle drawn before the drop's source, that is a source in front of the
  puddle: in painter order the puddle comes first, in the editor's layer list it
  is below the source.
- A surface flow with an effective depth control is decided by its sides
  instead of its own layer: a puddle drawn before the target image (below it in
  the layer list) is behind, one drawn after it (above it in the list) is in
  front, and only equal sides meet. Without an effective target the layer
  order applies.
- Hidden or fully transparent puddles and sources take no part.

Geometry, from the puddle's prepared distance field, so a painted shape works
the same way:

- The drop center follows its straight path. The first stretch of material that
  is at least a quarter of the drop diameter long (at least 2 px) and begins
  within the fall distance counts. The sink point lies near its middle with a
  seeded scatter, within the fall distance.
- One drop goes to one puddle: the one whose stretch begins first along the
  path, of equal ones the upper in the drawing order.
- Contact: the drop center stops 0.6 of its drawn half length before the sink
  point, so the leading end dips slightly past it, as in the prototype.
- Handover: the first moment anything of the drop could touch material of its
  puddle. From then on the puddle draws it and the source leaves out only that
  free drop; filament, retraction, flow segments and the rest at the path end
  stay. A hit drop does not fade before. Because nothing overlaps yet at the
  handover, the change of drawing step is invisible, also for a front depth drop
  whose puddle lies above the image.
- After contact the drop decelerates to the sink point, flattens, takes over
  the puddle material and is gone after 0.3 s. Per puddle at most three drops
  per 0.1 s sink fully (at most 12 at once); further ones are absorbed within
  0.15 s without the merging contour. No waves yet.
- Misses fall and fade exactly as before; no fall is extended.

Rendering and bounds: one query of the drop events per frame serves every
puddle and source; sources are prefiltered by their boxes, paths by the puddle
rectangle. A puddle draws its taken drops with single coverage in its own step
(its quad plus one quad per drop for the parts beyond it); surface flow drops
are drawn from their own capsules with the flow shading. Without taken drops the
puddle draws exactly as at rest. The drops of a frame go into small buffers whose
size follows from them: falling drops are bounded by the source budgets (64 per
scene) plus drops absorbed in the last 0.3 s. CPU work per frame is one short
march along the distance field per falling drop and candidate puddle; there is no
hit cache and no history.

Limits:

- A layer between a puddle and a source that covers the landing place hides the
  drop from the handover on, since it then belongs to the puddle's drawing step.
  For a front depth drop the layers between the image and the puddle lie below
  it instead.
- A drop that starts on material is not taken by that stretch.
- A flattening drop at a narrow tip can reach beyond the contour while it
  vanishes.
- Colors blend linearly while sinking; complementary colors pass through grey.

The rules and limits above are accepted. A puddle whose depth side is in front
lies above the drop's own drawing step; the handover resolves this, so the side
decides there. Test wallpaper: `Test-Wallpaper/WSS-Slime-Puddle-Hits-v1`.

### Target puddle

A direct drop or hanging filament source can name one puddle as its target. Its
drops then land anywhere on the material of that puddle instead of wherever the
stored fall distance happens to reach. Surface flow is unchanged and keeps no
target. Without a target everything above applies as before, including the
natural interaction with whatever puddle lies below.

Link, strict, permanent: the puddle layer carries an optional `puddleID` (a UUID,
scene unique), the source an optional `targetPuddle` with that UUID in its
`slime` object (the pattern of the image `depthID`). Name and position play no
role. The editor gives the puddle its ID when the first source links to it,
a duplicated puddle gets a new one, a duplicated source keeps its link. A
`targetPuddle` that no puddle has is valid and takes no effect; it never switches
to another puddle. Optional `targetPerspective` (boolean, default true, written
only as `false` and only together with a target) switches the perspective off.
The keys are omitted when unused, so existing wallpapers load and save
unchanged. WSS stays version 1. Wupsy versions before this one reject a layer
with these keys under strict field validation; a wallpaper that uses them needs
this version or later.

Whether the link takes effect is derived when the resources are prepared and
never stored. It does not when the puddle is missing, hidden or transparent, when
the source lies below the puddle in the layer list, or when the material cannot be
reached from the spawn region. The drops then hit no puddle (not another one), the
stored values stay and the inspector says why.

Layer order: the existing rule stays (a puddle must be drawn before its source, see
[Hits and taking drops](#hits-and-taking-drops)). A drop is handed over to the
puddle at its first contact, and for a source below the puddle the puddle would
already cover the source's own drawing; lifting this rule would need the puddle
to be drawn after the source and would change the drawing order for every wallpaper.
So a source below its target keeps the link but the link is marked and takes no
effect; nothing is reordered automatically.

Planning (`WSSSlimeTargetPlanner`, the accepted V2 selection of the prototype
stages, kept in the technical analyses `docs/analysis/Zieltropfen-*`):

- The impact point is chosen over the reachable area first and the start follows
  from it: a cross section table over the fall lines (at most 512 cells, about
  2 KB) gives each line a weight by its material length, a cell inside the line by
  inverse transform; a low discrepancy sequence with seeded jitter makes the points
  repeatable and independent of the order of evaluation. Points keep 0.6 times the
  drop radius from the contour; drain openings are not material. A point source
  uses the one fall line.
- A hanging filament releases at its tip; the target is chosen on the fall lines and
  the anchor line is derived from the actual drop size. The width of the filament
  does not change.
- With the perspective (default) the drop size follows the depth of the target
  point within the puddle (the factor of the puddle's wave perspective); without it
  every drop keeps its size.
- The fall distance is automatic with a valid link: the shortest that reaches the
  whole material, never limited by the stored value. The stored value stays and
  applies again without the link.
- Budgets stay: at most 8 falling drops per source, 64 per scene. The full area has
  priority over the rate: where the planned sources would exceed them, the effective
  interval of every linked fixed interval source grows by the same factor (steps of
  3 %), so the result depends on the scene, not on the layer order. Stored
  intervals are never overwritten; the inspector shows the effective one only when
  it is longer. Automatic cycle sources keep their cycle.
- The plan is a pure value derived from stored scene and prepared surface, kept in a
  256 entry cache and never encoded. The vertical extent of a prepared surface is
  measured once per placement. Moving, scaling or rotating a puddle, editing its
  mask, changing a source, switching modes and Undo prepare the plan again; there
  is no analysis of the mask per frame or per drop and no new GPU resource.

Editor: in the source's inspector the section "Target Puddle" ("Zielpfütze")
offers "None" and the puddles of the scene under their current layer names (same
names get a position, as for depth targets), a perspective switch while linked, the
automatic fall distance in place of the manual field, the effective interval when
lengthened, and a hint for a missing, hidden, misplaced or unreachable target. The
choice is one Undo step.

Tests: `WSSSlimeTargetAreaTests`, `WSSSlimeTargetThreadTests`,
`WSSSlimeTargetPuddleTests`, `WSSSlimePuddleBrightnessTests` (the brightness
regression of the wave shader), the backup and restore check
`LibraryRestoreTests.testTargetPuddleProjectsSurviveBackupAndRestoreByteForByte` (several sources on
named puddles, both modes, perspective on and off, manual values, both masks, budget case; files
byte for byte, links valid, planning intact afterwards). Test wallpaper: `Test-Wallpaper/WSS-Slime-Target-v1`.
Measurement and lifecycle: [Slime performance](../SLIME-PERFORMANCE.md#abschlussprüfung-zielpfütze-auftrag-t4).

### Impact reactions

All three source modes share one reaction, computed from the same hits that take
the drops; there is no second hit calculation. The inspector offers “React to
Drops” („Auf Tropfen reagieren“, with a tooltip that drops are absorbed either
way), the reaction (Soft/Weich, Heavy/Schwer, Ringing/Klingend), reaction
strength and wave perspective; settings, defaults and budgets are accepted.

- A dent with a soft rebound, one slow damped wave and a short contour bulge
  that matters near the edge. Soft is the default; heavy suits very viscous
  material, ringing deliberately reminds of thin liquid or water.
- Strength: `(diameter / 28)^1.5 · sqrt(impact speed / 450)`, bounded to
  0.35…1.5, times the puddle's reaction strength. The combined slope and the
  contour change are bounded in the shader, however many waves overlap.
- A wave begins at the contact time at the sink point and ends after 2 s,
  leaving the exact resting puddle. Nothing accumulates or grows.
- Budgets per puddle: only the first impact of each 0.1 s starts a wave; eight
  newer ones displace an older wave, which fades over 0.3 s, so at most 12 show.
  Taking a drop never depends on a wave.
- Wave perspective flattens dent, wave and bulge into ellipses across the
  puddle's own height, turning with it; slopes are not amplified. Shape,
  material, hits and fall stay.
- Waves stay in their connected area (an `r8Uint` label texture prepared with
  the surface, ready for painted shapes) and run straight within it, also past
  holes and bays.
- Reactions change only the puddle's normals and contour, never adding a layer
  of material.
- Switched off, drops are still taken and sink with the merging contour of the
  handover, without dent, wave or bulge.
- Playback, Live Preview and desktop show them; the editing Canvas and Library
  thumbnails show the resting puddle.

Accepted limits: waves run straight past holes and bays, are weak in very narrow
parts, make a slit like dent at 25 % perspective and are faint on dark or
translucent material.

Bounds and resources: with reactions the events of the last 2.5 s are looked at
(2 s wave, 0.3 s fade, two rasters), otherwise 0.5 s; `maximumDrops` bounds the
candidates, at most about 19 per source and 300 per scene. At most 12 waves per
puddle go to the shader in 384 bytes; taken drops in a small buffer. Per puddle
the prepared surface adds a label texture and labels of 1 byte per texel each.
Nothing is cached between frames. The
[final measurement](../SLIME-PERFORMANCE.md#abschlussmessung-phase-46) covers
several reacting puddles and the high load; pixel cost was not isolated.

Removed after integration: the reaction prototype of the debug preview with its
own hit and drawing code and comparison switches (drop sizes, impact point, fade
and fall through of drops over budget). Its synthetic shapes remain as test
shapes.

Test wallpapers: `Test-Wallpaper/WSS-Slime-Puddle-Reactions-v1` and
`WSS-Slime-Puddle-Impacts-v1`.

### Splashes

Optional small splashes where drops arrive on a puddle, beside dent, wave and
contour bulge. Inspector, among the impact reactions and only while they are on:
“Generate Splashes” („Spritzer erzeugen“, off by default) and, while on, “Splash
Style” („Spritzervariante“: Subtle/Dezent, Strong/Kräftig,
Elongated/Länglich), “Splash Strength (%)” („Spritzstärke (%)“, 25…200, default
100) and “Adapt to Reaction Style” („An Reaktionsvariante anpassen“, on by
default). The values are kept while splashes or reactions are off. Keys in
`puddle`, all optional and omitted at their defaults: `splashes` (Bool),
`splashStyle` (`subtle`, `strong`, `elongated`), `splashStrength` (0.25…2),
`splashAdapts` (Bool).

- `WSSSlimeSplash` derives the droplets from the waves of the puddle
  interaction, which carry an impact identity (event with drip source, source
  layer, puddle seed) and the strength before any fade. No second hit
  calculation, no history, no change of taking, waves or contour. Droplets are
  no drops: no hits, waves or further splashes. Every drop source splashes.
- Styles differ only in count, radius, height, reach, gravity and elongation.
  The strength scales height and reach and its root the radius; at 100 % the
  motion is that of the accepted prototype. Where a stronger splash would exceed
  the lifetime it falls faster.
- Adaptation: heavy lower, shorter, thicker, slower and one droplet less; ringing
  higher, wider, finer, faster and one more; soft unchanged. Off, the reaction
  has no influence.
- Along the surface a droplet slows down and spreads in the puddle's turned
  axes, flattened by the wave perspective; above it, it rises and falls straight
  up on screen. Splashes may leave the contour and pass holes; the mask does not
  clip them.
- Only the first wave of each 0.2 s splashes, at most 4 droplets of at most
  0.6 s: impacts that young start in at most four such spans, so at most 16
  droplets per puddle and 128 per scene. Drops absorbed without a wave do not
  splash. The hit and event windows are unchanged.
- Material: color, reflection color, opacity and gloss of the puddle with the
  Slime shading; no minimum brightness or opacity.
- Layer order: splashes are drawn in the pass of their puddle right after it, so
  they lie above their own puddle and every later layer covers them as it covers
  the puddle. No extra pass or texture. At most one instanced draw per splashing
  puddle, 144 bytes per impact (at most 576 per puddle) as inline constants.
  All these numbers are calculated upper bounds, not measurements; the
  [final measurement](../SLIME-PERFORMANCE.md#abschlussmessung-phase-46) shows
  the cost of representative loads.
- Live Preview and desktop show them; the static canvas and Library thumbnails
  show the resting puddle.

Accepted limits: faint on very dark or translucent material; a droplet over
translucent material of the same puddle looks denser there; no splashes while
impact reactions are off.

Test wallpaper: `Test-Wallpaper/WSS-Slime-Splashes-v1`.

### Surface flow decisions

- Surface flow is a third mode of the existing Slime layer.
- Path editing is shared with Music Notes as completely as possible.
- Segments of one layer merge visually into one organic surface; their
  deterministic lives stay independent. At most 8 segments per layer, 32 per
  scene and 128 geometric pieces per segment.
- Single material segments with a thickened head, a tapered tail and organic
  irregularities. Material always forms at the path start.
- Constant speed along the arc length. No lasting trail.
- At the path end the material collects, then contracts or forms a falling
  drop. Nothing accumulates there.
- A continuous stream is deferred.
- Speed 0 shows a resting segment in the middle of the path; Canvas and Library
  thumbnails always show this pose. Speeds between 0 and 1 px/s are rejected.
- Depth control belongs to surface flow alone. Each side merges for itself;
  where two bodies of different sides overlap, their opacity adds.
- Slime paths are open only; closed paths are deliberately deferred. It offers
  no path deletion; its templates are the straight line and the open arc.
- Perspective scales width, length and speed together along the path. Both
  materials are offered, attenuation by size being the default. With an active
  perspective the editing Canvas shows example segments.
- The path keyboard hints name ⌫ and ⌦, alike for Music Notes and Slime.
- The round material is binding for surface flow. A flatter variant is not
  pursued, and there is no material control for it.

Product decisions that apply beyond the sections below:

- The accepted Phase 1 material, with analytic normals for soft localized
  reflections, and the accepted post-release geometry (transient thickening,
  rounded tip, smooth deceleration into the anchor) are the visual basis.
- A per-event attribute (time, size, start position) is a pure function of the
  persisted layer seed and the event index. Later attributes reuse this.
- Published WSS effects keep their format and semantics. Unpublished internal
  Slime scenes get no migration or legacy mode.
- The Phase 3.4 results were accepted without Slime optimization.

Accepted known limitation: single frames at scene time zero (thumbnails, static
frames) can show nothing for a rectangle source.

## Development preview

`swift run --jobs 2 Wupsy --slime-preview` opens an isolated debug preview and
bypasses regular app startup. F switches between the filament and surface flow;
appending `flow` to the command starts with surface flow. In surface flow, Up
and Down select the test path, 1 to 5 pause at emergence, departure, mid path,
collecting and contracting, H shows the path, and
W, L, V, I, G, O, C and K cycle width, length, speed, irregularity, gloss,
opacity, material color and reflection color. Space, S, B, M, R, Left, Right
and Escape work in both views.

In the filament view, 1, 2 and 3 pause 0.1 s before, at and 0.1 s after
pinch-off, 4 and 5 pause 0.35 s and 0.8 s after it. Left and Right step by
1/60 s, R restarts and Escape closes.

## WSS v1

A Slime layer has `type: "slime"`, a required `transform`, and a required
`slime` object. Optional `visible` defaults to true. Optional `name` follows
the shared layer naming contract. All properties in the table except `mode`, `timing`, `dropInterval`, `intervalVariation`, `extraWait`, `sizeVariation`, `spawnRegion`, `regionWidth`, `regionHeight`, `variationSeed`, `showAnchor`, `formations`, `reflectionColor`, and `cycleOffset` are required in JSON.
Defaults apply when adding Slime in the editor.

| Key | Default | Range and meaning |
|---|---:|---|
| `mode` | `hangingThread` | Optional. `hangingThread`, `directDrop` or `surfaceFlow`. The encoder omits the default. |
| `timing` | `automaticCycle` | Optional. Also accepts `fixedInterval`. |
| `dropInterval` | 7 | Optional. 0.1…3600 scene seconds. Used with emission interval timing and preserved when switching to automatic. |
| `intervalVariation` | 0 | Optional. 0…0.5, a fraction of `dropInterval`. Emission interval timing only. The inspector edits 0…50%. |
| `extraWait` | 0 | Optional. 0…3600 scene seconds, maximum extra wait between cycles. Automatic timing only. |
| `variationSeed` | 1 | Optional. Integer 0…4,294,967,295. Selects the pattern of varied event times, drop sizes and start positions. |
| `spawnRegion` | `point` | Optional. `point` or `rectangle`. Applies to both modes. |
| `regionWidth` | 120 | Optional. 4…8192 scene px along the layer rotation. |
| `regionHeight` | 24 | Optional. 4…8192 scene px across it. |
| `formations` | 1 | Optional. Integer 1…4, see [Independent formations](#independent-formations). Kept without effect with a point source and in surface flow; omitted at 1. |
| `targetPuddle`, `targetPerspective` | none, true | Optional. Direct drop and hanging filament only, see [Target puddle](#target-puddle). The UUID of the `puddleID` of a puddle; the perspective flag is written only as false and only with a target. Kept in the other modes. |
| `showAnchor` | true | Optional, boolean. Hanging filament only, see [Show Anchor](#show-anchor). Kept in other modes; omitted while true. |
| `refraction`, `refractionStrength` | false, 0.5 | Optional, see [Light refraction](#light-refraction). The flag is written only while true, the strength only when not 0.5, 0…1. The inspector edits 0…100 % in whole percent. |
| `sizeVariation` | 0 | Optional. 0…0.5, a fraction of `dropSize`. The inspector edits 0…50%. |
| `color` | `{red:0.13, green:0.26, blue:0.15}` | SDR sRGB components, each 0…1 |
| `reflectionColor` | `{red:0.87, green:0.97, blue:0.93}` | Optional SDR sRGB components, each 0…1. Tints both reflection zones. |
| `opacity` | 1 | 0…1, composited opacity including highlights |
| `gloss` | 1 | 0…2, reflection strength |
| `width` | 18 | 9…36 scene px, full tube diameter at the first centerline sample |
| `length` | 97 | 24…300, maximum scene-pixel length of the 12-segment filament centerline at release, subject to fit within the fall distance |
| `speed` | 1 | 0…3, cycle rate multiplier. At 1, the minimum period is 7 seconds for Hanging Thread and 2.4 seconds for Direct Drop. At 0, the layer rests at its anchor. |
| `cycleOffset` | 0 | Finite normalized phase in `[0, 1)`. The inspector edits it as 0…99%. |
| `dropSize` | 19 | 9.5…38 scene px, full drop diameter perpendicular to the fall direction at release. With size variation, the nominal diameter |
| `direction` | 180 | 0…360°, in scene coordinates. 0° is up, 90° right, 180° down and 270° left. This aims the hanging filament and the released drop. |
| `distance` | 258 | 24…9,159 scene px from the anchor center to the final drop-center projection on the fall axis |

The transform uses the shared lower-left scene coordinates and radians.
Its center places the anchor. Effective width and height (`size × scale`)
must each be 4…128 logical scene units. The rotation handle turns the attachment pad to match the surface. The two
size controls scale the pad along its own axes. Width, filament length, drop
diameter and endpoint are stored in scene pixels and keep their geometric
meaning when either pad axis changes. The vertical size retains its previous
influence on falling acceleration. Nonuniform scaling cannot turn the
falling trajectory. The filament starts
along the pad normal, then turns smoothly toward gravity. Near opposing
directions the initial turn softens to avoid folding back over the pad. The
hanging drop and neck follow the actual filament tip and its tangent. On release
the drop starts from that same position and accelerates along the scene axis.

New layers start at half the canvas width and about 77% of its height, with a
64 × 64 attachment pad, so that the resting anchor can be grabbed on the Canvas
(32 × 32 before 0.9.1). This is only the initial value of a newly added layer:
the transform is required in a manifest, stored layers and duplicates keep
their size, and the pad geometry is still measured against 32. Through the
vertical size, drops of a new layer fall about 1.4 times as fast as with 32,
and the default Direct Drop cycle is 2.4 instead of about 2.5 seconds. The
static editing Canvas shows the resting anchor, and the same geometry model
drives editor Live Preview and desktop playback. On the Canvas, a selected
Slime layer in transform mode can be moved within at least 24 × 24 view points
around its center, along its own axes, at every zoom: an invisible area for the
pad, the spawn rectangle and the movement rectangle. Outline, sizes and
playback are unaffected. Handles keep priority, so a rectangle that is also
narrower than about 18 points on screen is grabbed above or below its middle.
This area also wins over images in front, like the rectangle itself. Existing
internal Slime files use the scene-relative direction directly, without
migration or a legacy mode. The
[alignment fixture](../../Test-Wallpaper/WSS-Slime-Alignment-v1/scene.wss.json)
contains five attachments and synthetic surfaces.

The offset advances the whole cycle by the stored fraction of a cycle and
wraps at the end. Speed remains independent. At zero speed the anchor rests
at phase zero and the offset remains stored. A missing offset defaults to
zero. Saving writes it explicitly. Strict Slime readers without this field
reject manifests that store it.

The editor places a new Slime layer at the midpoint of the largest gap between
stored phases, including the wrap from the last phase to the first. Ties use
the gap with the lowest start phase. Starting with an empty scene gives
0%, 50%, 25%, and 75% for the first four additions. Duplicate copies the
source value. Reorder, delete, save and reopen keep existing values.
Internal WSS values above 99% are displayed at the inspector's 99% ceiling
and preserved until edited. See the [four-cycle fixture](../../Test-Wallpaper/WSS-Slime-Cycles-v1/scene.wss.json).

The inspector allows at least 450 scene pixels and expands to the rounded
canvas span projected on the configured fall axis. A previously stored value
stays editable when the projection shrinks. The finite schema cap is the
rounded diagonal of the largest allowed canvas (8192 × 4096).

In E.1, the distance began at the drop center at the instant of release.
In E.2, the center of the attachment pad is the origin. The analytic
centerline retains its curve, and its 12 rendered segments are normalized to
the requested arc length at release. The hanging drop center includes the
tip's tangent offset. Only the signed projection of that entire offset
from the anchor onto the fall axis counts toward the endpoint. The detached
drop retains the release position perpendicular to the fall axis.

If the hanging geometry would leave less than 12 px or a quarter of the
total distance (whichever is smaller), the renderer proportionally shortens
the filament and the hanging drop's center offset throughout the cycle.
The entered length remains the maximum and the drop's diameter stays
independent. The filament tapers, gathers and retracts as before. Drop width
and height still vary organically around the specified reference diameter.

After release the center travels with quadratic acceleration up to the
remaining distance. The drop fades smoothly to zero as its center reaches
the endpoint. The fade starts up to 42 px times the longitudinal pad scale
before that point, limited to 42/147 of the remaining travel. The nominal
endpoint is therefore the point of zero opacity, rather than a hard cutoff
at the drop outline. The minimum
cycle is seven animation seconds. Long falls extend it to completion plus
50 ms. Viewport zoom, backing scale and preview size only change output
projection. The [spatial fixture](../../Test-Wallpaper/WSS-Slime-Spatial-v1/scene.wss.json)
shows three pad sizes, filament lengths and drop diameters at 800 px each.

### Show Anchor

The switch “Show Anchor” („Ansatz anzeigen“), only in Hanging Filament mode and
on by default, is a drawing option for slime that seems to come from an unseen
ceiling, from behind an object or out of a structure of the image.

Off, the attachment pad is not drawn. The filament starts at the same anchor
point and keeps its full width there once formed, so it ends in a rounded top
about half a filament width above the anchor; to hide that behind an object,
place the anchor correspondingly far behind its edge and the object's layer
above the slime. The short stub that only gathers in the pad is thinned away:
its radius, the neck and the still attached drop grow with the filament's
length beyond the resting 5 px (full from 18 px, or half the possible growth for
very short filaments). So nothing shows at rest, at cycle speed 0, before a
filament forms and after it has retracted, and there is no separate fade of the
filament. Released drops are unchanged. A spawn rectangle behaves the same.

Anchor position, size and rotation, all geometry, timing, variations, budgets,
drop events and puddle hits are exactly those of the shown anchor. The editor's
selection frame and handles stay available although the resting source is
invisible; the static canvas and a resting picture then show nothing of it.

Test wallpaper: `Test-Wallpaper/WSS-Slime-Anchor-v1`.

### Direct Drop

The anchor is still the center of the pad, with the existing transform,
rotation and effective pad dimensions. At normal tempo the drop grows over
0.85 animation seconds. Its center moves smoothly along the scene fall axis
to the release point, while its radii and coverage grow from a nearly invisible
bulge. The transverse diameter equals the stored reference size at release.
The free fall begins with the same center, shape and coverage. The release
offset counts toward the configured anchor-to-endpoint distance. A short fall
reduces this offset to reserve a visible free-fall segment.

The same quadratic fall and fade functions apply to the remaining travel,
including acceleration scaled by the pad's longitudinal size. Coverage reaches
zero at the endpoint. The cycle lasts at least 2.4 animation seconds and is
extended, if needed, to the end of the fall plus 50 ms. Speed scales the entire
cycle, speed zero shows the resting pad, and cycle offset advances the whole
cycle by its stored fraction. Each cycle contains at most one drop.

The inspector hides filament width and length for Direct Drop. Both values
are still saved and become editable again when switching to Hanging Thread.
Changing the mode keeps all parameter values, including speed and cycle
offset. The two modes can show different poses at the current scene time
because their periods differ. Undo, duplication and reopening preserve the
mode. Existing files without a mode retain Hanging Thread and the existing
cycle. Older strict readers reject the new `mode` field on Direct Drop files.
See the [synthetic mixed-mode fixture](../../Test-Wallpaper/WSS-Slime-Direct-Drop-v1/scene.wss.json).

### Emission Interval

The inspector offers two timings, **Automatic Cycle** (`automaticCycle`) and
**Emission Interval** (`fixedInterval`; German "Emissionsintervall"). The stored
value keeps its earlier name, as the label "Fixed Interval" no longer fitted
once an interval variation existed.

Automatic Cycle remains the default and uses the existing clock and poses.
With Emission Interval, each source starts one new event per interval in scene
seconds. Cycle speed scales formation and, for Hanging Thread, retraction.
Once released, a drop uses real scene seconds for the existing quadratic
fall, with acceleration scaled by the pad’s longitudinal size. Changing the
interval or cycle speed does not change that acceleration. Cycle offset
advances the schedule by the stored fraction of one interval. At scene time
zero there are no earlier events. Speed zero shows the resting source.

The interval must allow the 0.85-second attachment in Direct Drop, or the
3.8-second growth and 0.92-second retraction in Hanging Thread, divided by
cycle speed. It must also cover at least one eighth of the maximum fall
duration estimated from the full configured distance. With Emission Interval selected, the inspector shows the stored interval and its minimum, rounded
conservatively to milliseconds. The scene reserves up to
eight concurrent falling drops per source and up to 64 across all Slime layers.
The conservative budget for a source with Emission Interval is the ceiling of the full-distance
fall time divided by its interval. An animated automatic source reserves one.
Paused-at-zero-speed sources reserve zero. Hidden layers reserve the same
capacity as visible layers with the same timing. Invalid settings are
rejected before playback or save, so active drops are never culled for budget.

The renderer evaluates the latest event and at most eight earlier intervals
directly from scene time. Each fall ends at its own endpoint with zero
coverage. Earlier detached drops use separate local quads and blend
oldest first. The current source retains the existing combined shading where
its parts touch. All draws use the same pass and pipeline. Existing manifests
without either key retain their original automatic cycle. The encoder omits
default values. Older strict readers can reject manifests with `fixedInterval`
or a stored nondefault interval. The [overlap fixture](../../Test-Wallpaper/WSS-Slime-Overlapping-Drops-v1/scene.wss.json)
contains three sources with Emission Interval and one automatic reference.

### Time variation

Each timing has its own stored setting. `intervalVariation` affects only Emission Interval and `extraWait` only the automatic cycle. Both, and the seed,
are preserved while inactive and when the mode or timing changes. Variation
changes only the times at which events start. Each event then runs through the
same formation, release, retraction and fall as an unvaried one. With a value
of 0, the unvaried code path is used and the seed has no effect.

Events lie on a regular grid with a bounded, seeded shift. With period `P`,
offset `o` (`cycleOffset`), amplitude `a` and event index `k ≥ 0`:

```
T(k) = (k − o) · P + a · (2 · u(seed, k) − 1)
```

Neighbouring events are `P − 2a … P + 2a` apart. There is no cumulative drift,
and the mean spacing is `P`. Spacings are most often close to `P`, and a long
one tends to be followed by a shorter one.

| Timing | Period `P` | Amplitude `a` | Actual spacing |
|---|---|---|---|
| Fixed, variation `p`, interval `I` | `I` | `p · I / 2` | `I·(1−p) … I·(1+p)` |
| Automatic, `extraWait` `W`, cycle `D` | `D + W/2` | `W / 4` | `D … D+W` |

`D` is the unvaried cycle in scene seconds, including cycle speed. `W` is not
scaled by speed. An automatic cycle therefore never gets shorter and never
overlaps the next one. After a cycle ends, and before the first event, the
source shows the resting pose of phase zero.

There are no events with a negative index. As with a cycle offset, event 0 may
have started before scene time zero, by at most `a` more than the offset, so
the source can already be forming at time zero. If event 0 starts later, the
source rests until then. Speed zero shows the resting source.

The frame is evaluated from the scene time alone. The grid cell of the time is
found with an exact floating-point remainder, then at most three indices are
inspected to find the newest started event, and one index for each earlier
fall, at most eight falls. No history is kept, and the work does not grow with
the scene runtime or depend on the frame rate.

#### Seeded sample (persisted contract)

`u(seed, k)` is output `k` (counting from 0) of SplitMix64 started with the
state `seed << 32 | stream`, reduced to its upper 53 bits and divided by 2⁵³.
All arithmetic is unsigned modulo 2⁶⁴:

```
x = (seed << 32 | stream) + k · 0x9E3779B97F4A7C15
z = x + 0x9E3779B97F4A7C15
z = (z ^ (z >> 30)) · 0xBF58476D1CE4E5B9
z = (z ^ (z >> 27)) · 0x94D049BB133111EB
u = ((z ^ (z >> 31)) >> 11) / 2^53
```

The time stream is `0x534C544D` (`SLTM`), the size stream `0x534C535A`
(`SLSZ`), the position streams `0x534C5058` (`SLPX`) and `0x534C5059`
(`SLPY`). Later per-event attributes must use their own stream values with the
same seed and event index. The event index is
the grid position `k`; it stops advancing at 2⁵³, far beyond any real runtime.
Golden values in `WSSSlimeVariationTests` (time),
`WSSSlimeSizeVariationTests` (size) and `WSSSlimeSpawnRegionTests` (position)
guard the algorithm. Changing it,
the salt or the index handling would change the patterns of saved wallpapers.

#### Limits and validation

Emission Interval is validated against the shortest possible spacing. The inspector
minimum for the nominal interval is
`max(ready time, fall time / 8, 0.1 s) / (1 − p)`, rounded up to milliseconds,
and a source reserves `ceil(fall time / (I·(1−p)))` falls. The limits of eight
per source and 64 per scene are unchanged. A change to the variation or to
another parameter that violates them is rejected; nothing is adjusted
automatically and no visible drop is culled. An automatic source still
reserves one fall.

The inspector shows only the setting of the selected timing, the minimum and
actual spacing for Emission Interval, and the seed while the selected timing
or the drop size varies or a spawn rectangle is active. Duplicating a layer copies the seed, so both copies run identically
until one seed is changed. Only the editor assigns seeds, when a layer is added
([seeds in the editor](COMMON.md#seeds-in-the-editor)). Rendering uses no system
randomness.

The encoder omits `intervalVariation` and `extraWait` at 0. It writes
`variationSeed` if any variation is nonzero or the seed differs from 1.
Files without variation therefore stay unchanged, and older strict readers
reject only files that store the new keys. The
[time variation fixture](../../Test-Wallpaper/WSS-Slime-Time-Variation-v1/scene.wss.json)
compares both modes and timings with equal and different seeds.

### Size variation

With `sizeVariation` `v`, event `k` has the drop diameter

```
d(k) = dropSize · (1 + v · (2 · u(seed, k) − 1))
```

using the size stream, so it lies in `dropSize · (1 − v) … dropSize · (1 + v)`.
The event index is the grid position of the time schedule. It does not depend
on the time variation, the timing, the mode or the interval, and the size
variation draws nothing from the time stream. Actual diameters can reach
4.75…57 px and may leave the nominal range of `dropSize`; nothing is clamped.
At 0 the unvaried code path is used.

One event keeps its diameter through formation, growth, release, fall and
fade. It replaces `dropSize` wherever that value shapes the event: the drop
radii, the offset of the hanging drop from the filament tip, the release offset
of Direct Drop (and with it the length of its free fall) and the local render
quads. Filament width, neck, filament length, acceleration, direction and the
anchor-relative endpoint are unchanged. The resting source between events does
not depend on the diameter, so a change of events is not visible.

When a short fall distance limits the filament, all events of a layer share one
fit, taken from the smallest and the largest possible diameter. The filament
therefore never changes length from event to event, but it can be slightly
shorter than without size variation.

The automatic cycle period stays a property of the layer. It remains the period
of the nominal diameter, so event times do not change, with one exception. If
the longest fall would not complete within it (a smaller drop falls a little
further), the period is extended to that fall, and the event times of that layer
follow the longer period. The extension is below 1.8% of the full cycle at every
cycle speed. In seconds it is at most 0.125 s for Hanging Thread and 0.04 s for
Direct Drop at speed 1, and scales with 1/speed. It needs an attachment pad with
less than 16 px effective vertical size, large drops and strong variation. The
relative limit is the product decision; there is no absolute limit in seconds.
Emission Interval is unaffected. Fall times are bounded by the full
configured distance, so minimum interval, capacity reservation and the limits
of eight falls per source and 64 per scene do not depend on the size variation.
Drops of different sizes blend oldest first, as before.

The inspector shows the setting below Drop Size and, while it is active, the
actual diameter range in scene pixels. The encoder omits `sizeVariation` at 0.
Older strict readers reject files that store it. The
[size variation fixture](../../Test-Wallpaper/WSS-Slime-Size-Variation-v1/scene.wss.json)
compares both modes and timings, alone and combined with time variation.

### Spawn region

Both modes can start their events inside a rectangle instead of at one point:
a hanging filament or a direct drop. `point` is the default and uses the
unchanged code path.

Until Phase 3.3 D, Hanging Thread stored `spawnRegion` without using it. Such
a stored rectangle now takes effect. This is a deliberate product decision
(Nov 28): Slime has only been part of internal development builds, so there is
no extra compatibility field, migration or special case. Published Wupsy
features are unaffected.

The anchor (`transform.center`) is the center of the rectangle and
`transform.rotation` turns it. The rectangle shares that rotation with the
attachment pad; there is no second rotation. Width and height are scene pixels
and independent of pad size and scale, drop size and its variation, fall
distance, direction and acceleration. Rotating changes neither the scene fall
direction nor the endpoint distance. As before, pad rotation and size slightly
affect the release offset of Direct Drop.

Event `k` starts at

```
anchor + ex · (u(seed, SLPX, k) − 0.5) · regionWidth
       + ey · (u(seed, SLPY, k) − 0.5) · regionHeight
```

where `ex = (cos r, sin r)` and `ey = (−sin r, cos r)` in lower-left scene
coordinates. Positions are uniform over the rectangle. The relative position
depends only on seed, event index, region size and rotation, never on mode,
timing or size variation, and region settings do not change event times or sizes. The
position is fixed for the whole life of the event: formation, release, fall,
retraction and fade all happen relative to it, and the fall distance counts
from there.

Each event has its own attachment pad. Its coverage rises with a smoothstep
over the first 0.25 animation seconds and later falls to zero over 0.5
animation seconds. With speed 0, which includes the static editing Canvas, the
layer shows the unchanged resting pad at the anchor. No pad remains between
events, during extra waits or before the first event.

#### Lifetime of an event

Times are animation seconds since the start of the event, that is scene seconds
multiplied by the cycle speed.

| | Direct Drop | Hanging Thread |
|---|---|---|
| Pad fades in | 0 … 0.25 | 0 … 0.25, before the filament grows from 0.30 |
| Formation | growth until 0.85 | filament and drop until 3.8 |
| Release | 0.85 | 3.8 |
| Retraction | none | 3.8 … 4.72 |
| Pad fades out | 0.85 … 1.35 | 4.72 … 5.22 |

The hanging pad includes the short stub of the resting filament. Both fade
only after the retraction has completed, so no extended filament is ever
transparent. While the pad fades, shading hands over to a drop that overlaps
it. The detached drop falls from the same position until its endpoint; with Emission Interval its fall runs in scene seconds, as for a point source.

Events are at least as far apart as the release (Direct Drop) or the completed
retraction (Hanging Thread), with Emission Interval through the minimum interval and
in the automatic cycle through the period, which is longer than both fades. So
per source at most one filament is growing or retracting, and at most two pads
are visible: the current one and the fading one of the previous event. A scene
has at most 16 Slime layers, so at most 16 growing or retracting filaments and
32 pads. Falling drops keep the limits of eight per source and 64 per scene.
In the automatic cycle the pad is gone before the next event starts.
[Independent formations](#independent-formations) multiply these per source
numbers by their count.

Every event is drawn in its own local quads, projected around its own start
position; there is no shared bounding area. The fading previous event of a
hanging source is drawn with its filament stub, in at most two such quads. A
pad that has faded is not drawn,
and an event with neither pad nor drop issues no draw. Pass, pipeline, event
times, minimum interval, capacity reservation and the limits of eight falls per
source and 64 per scene are unchanged. A larger region creates no extra drops.
Start positions or drops outside the scene are clipped by the viewport; nothing
is moved back inside.

In the static editor a selected layer with an active rectangle shows it as a
dashed outline. The canvas handles then edit the region: drag to move the
anchor, drag a corner to change width and height independently, use the
rotation handle to turn region and pad together. Pad size is set only in the
inspector in this mode. A drag outside 4…8192 px keeps the last valid region.
The outline is an editor view and is never part of rendered output. Thumbnails
and other single frames at scene time zero can show nothing for a spawn
rectangle, because its first event has not formed yet.

The inspector shows Spawn Region in both modes and width and height only for a
rectangle. Switching the mode keeps the region settings. The encoder omits the three
keys at their defaults and writes
`variationSeed` for a stored rectangle. Older strict readers reject files that
store these keys. The
[spawn region fixture](../../Test-Wallpaper/WSS-Slime-Spawn-Region-v1/scene.wss.json)
compares point and rectangle sources, shapes, seeds and both timings. The
[hanging region fixture](../../Test-Wallpaper/WSS-Slime-Hanging-Region-v1/scene.wss.json)
does the same for hanging filaments and places one source of each mode over the
same region.

Slime blends source-over in layer order. In Automatic Cycle each visible active layer draws
one bounded local quad while shapes overlap, or two disjoint quads when the
drop is separate. The empty gap uses no fragments. Both draws use the same
render pass and share a pipeline with the other Slime layers.
It owns no external assets, offscreen textures, or per-display simulation
state. A scene may declare up to 16 Slime layers, including hidden layers,
within the general WSS layer limit. Hidden and zero-opacity layers skip
drawing. A visible layer with nonzero opacity and speed requires animation.

Unknown fields, null parameters, and values outside the stored limits fail
validation. The native SDR color well exposes reflection color directly below
material color. Material color tints the body, reflection color tints the
highlights, gloss sets their strength, and opacity controls the composite.
Reflection color has no effect at zero gloss.

An omitted reflection color uses the original Phase 2 color. Saving omits the
field when it equals the default, even if it was explicitly present on load.
Phase 2 readers without this extension reject a stored nondefault
`reflectionColor` as an unknown field. Older versions without Slime support
reject the unknown layer type. Published effects keep their previous meaning. Internal Slime files have no
legacy path for the former width/drop multipliers or the release-relative
distance. See the [synthetic
two-layer fixture](../../Test-Wallpaper/WSS-Slime-v1/scene.wss.json).

### Independent formations

A spawn rectangle of Hanging Thread or Direct Drop can run 1 to 4 independent
formation sequences, in the interface “Number of Drip Sources” („Anzahl der
Tropfquellen“),
entered below the region size, default 1. Each is the layer's own configuration
with two values changed (`WSSSlimeConfiguration.formation(_:)`); geometry,
material, timing, drawing and drop events exist once.

- Formation 0 is the layer exactly: its seed, cycle offset, event indices and
  random streams.
- Formation `s ≥ 1` uses the seed `floor(u(seed, SLFM, s) · 2³²)` and the cycle
  offset `fract(cycleOffset + s · 0.6180339887…)`. Both depend only on `s`, so
  raising the number adds formations without changing the others and lowering it
  removes the last ones. Nothing is stored or remembered.
- All timing settings apply to each formation on its own: automatic cycle or
  emission interval, cycle speed, interval variation, extra wait; size and start
  position are drawn per event from the formation's seed. Without variation each
  formation is strictly periodic; no period is altered. The layer's emission
  rate is the sum.
- The number counts growing, forming and retracting shapes, one per formation:
  a formation starts anew only after its release or retraction, as before.
  Fading pads and falling drops do not count. It is a maximum, not a number
  forced to be visible.
- With a point source, in surface flow and at cycle speed 0 only formation 0
  runs; the stored number is kept. The static canvas and Library thumbnails show
  formation 0 only.
- Formations are drawn one after the other with the usual local quads and
  blend source-over; overlapping translucent material looks denser. They neither
  merge nor avoid each other.

Event identity: `index | formation << 56`. Indices stay at or below 2⁵³ + 1, so
identities are unique and those of formation 0 unchanged. Drop events, puddle
takes and the hit scatter decode it in one place (`WSSSlimeFormation`). Puddle
rules and budgets are unchanged; `maximumDrops` counts releases per formation.

Budgets: the layer's eight falling drops are shared. In the automatic cycle one
drop per formation is reserved. With an emission interval each formation gets
`floor(8 / n)`: the minimum interval is
`max(release or retraction, fall time / floor(8 / n)) / (1 − variation)` and the
reservation `n · ceil(fall time / (interval · (1 − variation)))`. A shorter
interval, also reached by switching the spawn region or mode, is refused with
the advice to lower the number or increase the interval; nothing is dropped
silently. The scene limit of 64 is unchanged. At speed 1, no variation:

| Formations | Direct Drop, fall 258 px | Direct Drop, fall 1500 px | Hanging Thread |
|---|---|---|---|
| 1 | 0.85 s, reserves 2 | 0.85 s, 5 | 4.72 s, 1 |
| 2 | 0.85 s, 4 | 0.99 s, 8 | 4.72 s, 2 |
| 3 | 0.85 s, 6 | 1.98 s, 6 | 4.72 s, 3 |
| 4 | 0.85 s, 8 | 1.98 s, 8 | 4.72 s, 4 |

Bounds per layer at 4 formations: 4 forming or retracting shapes, 4 fading pads,
8 reserved falling drops, at most 16 draws (10 at 1); per scene at most 64
forming shapes and 64 fading pads. CPU frame evaluation and drop events grow
linearly with the number. No textures, passes, readback or event history are
added. These are calculated bounds; the
[final measurement](../SLIME-PERFORMANCE.md#abschlussmessung-phase-46) shows the
cost of representative loads.

Test wallpaper: `Test-Wallpaper/WSS-Slime-Formations-v1`.

## Surface flow

`mode: "surfaceFlow"` moves one material segment along an open Bézier path. A
bead swells for 0.8 s at the path start, the head moves at a constant speed
along the arc length, material collects at the end and contracts for 1.2 s.
In the automatic cycle the next segment starts after a further 0.5 s; with Emission Interval several segments follow each other on the path. Instead of
contracting, the material can leave the path end as a
[falling drop](#drip-at-the-path-end).

### Data

The layer has two further optional keys beside `transform` and `slime`:

- `region`: the movement rectangle, with the same limits as the
  [Music Notes region](MUSIC-NOTES.md#shared-path-editing).
- `path`: the [Music Notes path object](MUSIC-NOTES.md#stage-21-path-data-and-geometry),
  normalized to that rectangle. `closed` must be false and `enabled` true.
  `direction` `reverse` lets the material start at the last anchor and end at the
  first one. Up to step 4.4.1 surface flow stored this setting but ignored it:
  layers saved with `reverse` before step 4.5 now run the other way, among the
  internal test wallpapers layer 5 of `WSS-Slime-Surface-Flow-v1`.

Both are required in surface flow. In the other modes they are optional, still
validated and kept. `transform` stays required and keeps the attachment pad of
the falling modes.

Optional keys of the `slime` object, omitted at their defaults:

| Key | Default | Range and meaning |
|---|---:|---|
| `flowSpeed` | 60 | 0, or 1…600 scene px per second along the arc length |
| `flowWidth` | 24 | 6…96 scene px, body diameter |
| `segmentLength` | 220 | 24…2000 scene px of material |
| `headBulge` | 1.35 | 1…2, head diameter as a factor of the width. Inspector 100…200% |
| `tailTaper` | 0.6 | 0…1. At 1 the tail ends in a point. Inspector 0…100% |
| `irregularity` | 0.25 | 0…1. Inspector 0…100% |
| `flowEnd` | `shrink` | `shrink`, `drip` or `drain`, what happens at the path end |
| `drainIntake` | 2 | Optional, 1…8 slime widths. Only with `drain`; written only when it differs from 2. Older Wupsy versions reject a project with `drain` as a whole |
| `perspectiveAttenuation` | true | Material of small [perspective](#perspective) sizes: attenuated by size, or kept |

The layer additionally takes the optional objects `perspective` and `depth`
beside `region` and `path`.

`drain` is an end behavior of the existing Slime surface flow, not a separate
effect. With `drain` the body tapers continuously to nothing over the last `drainIntake`
slime widths of the path (soft taper, measured in the material, so perspective,
width variation and depth changes scale it). There is no bulge and no contraction;
the lifetime ends when the end is reached. `drainIntake` is kept hidden with the
other ends.

With `drip`, the falling modes' `dropSize`, `direction` and `distance` apply:
drop diameter, fall direction and fall distance from the path end. They are
hidden with `shrink` and kept.

`color`, `reflectionColor`, `opacity`, `gloss`, `cycleOffset`, `timing`,
`dropInterval` (here the emission interval), `intervalVariation`, `extraWait`,
`sizeVariation` (here of the flow width) and `variationSeed` are shared with the
other modes. All other Slime settings have no effect in surface flow and are
hidden but kept. The numeric ones remain required in JSON.

Surface flow files saved in step 4.3 can carry timing or variation settings
that were hidden then. They take effect now, as an unpublished internal format
gets no migration; a stored emission interval below the limit is rejected.

### Time

Every segment follows from the scene time alone. With path length `L`, segment
length `S` and speed `v`, a segment lives `0.8 + (L + S) / v + 1.2` scene
seconds; with a [falling drop](#drip-at-the-path-end) the last term differs. Speed and emission times are independent.

**Automatic cycle.** At most one segment per layer. Without extra wait and width
variation one cycle lasts the lifetime plus 0.5 s, and `cycleOffset` advances
the schedule by that fraction. With `extraWait` `W`, starts are `cycle … cycle +
W` apart, using the grid and shift of the
[time variation](#time-variation) with period `cycle + W/2` and amplitude `W/4`.

**Emission Interval.** A segment starts every `dropInterval` seconds, whether or
not earlier ones have ended. `intervalVariation` `p` gives gaps of
`I·(1−p) … I·(1+p)`. `cycleOffset` advances the schedule by that fraction of one
interval. A new segment never changes the course of an earlier one.

**Width variation.** Segment `k` has the width `flowWidth · (1 + sizeVariation ·
(2·u(seed, size, k) − 1))` for its whole life; head, taper and irregularity
follow that width. Length and speed do not vary. Times use the time stream and
widths the size stream of the
[seeded sample](#seeded-sample-persisted-contract), so neither changes the
other. Playback never changes the seed.

There are no events with a negative index, so a layer with offset 0 shows
nothing at scene time zero and fills its path during the first lifetime. Only
the newest events are inspected; work does not grow with the scene time.

Speed 0 is a still picture: one complete segment of the nominal width rests in
the middle of the path, or covers a path shorter than itself. Timing, variations
and cycle offset have no effect and the layer does not animate. Speeds between 0
and 1 are rejected, because they would make a cycle practically endless.

The static editing Canvas and Library thumbnails show this resting segment for
every surface flow layer, whatever its speed. Other single frames at scene time
zero can show nothing for surface flow; this is an accepted limitation.

### Drip at the path end

With `flowEnd: "drip"` nothing changes until the whole segment has arrived at
`T = 0.8 + (L + S) / v`. Then, with the drop radius `r = dropSize / 2`:

- **Forming, 0.9 s.** The collected material at the path end draws out along the
  fall direction. It starts as exactly the collected shape. Once its two ends
  separate, the middle narrows into a thread that parts before the release.
- **Release.** The drop center is `min(2.6·r, 0.35·distance)` from the path end.
  A remainder of radius `0.4·r` stays there and vanishes within 0.4 s.
- **Fall.** The drop falls `96·a²` px after `a` seconds, the acceleration of the
  falling modes, as a rounded teardrop. It ends with its center `distance` px
  from the path end and fades over the last `min(42, 2/7 of the fall)` px.

The fall direction is independent of the path tangent and the movement
rectangle, and the flow speed does not change the fall. With width variation the
drop varies by the same factor as its segment:
`dropSize · flowWidth(k) / flowWidth`. Material color, reflection color, opacity
and gloss are those of the layer; thread, drop and remainder form one surface
and add no opacity. There is no volume conservation.

A drop event lasts until `max(0.9 + sqrt(distance / 96), 1.3)` s after `T`. The
automatic cycle waits for that whole event, then 0.5 s. With Emission Interval released drops keep falling while later segments flow; segments that meet at the
path end merge visually like any others and release their own drops. Speed 0
shows the resting segment and no drop.

### Perspective

An optional size gradient along the path, only for surface flow including its
drip. Hanging thread and direct drop have none.

**Data.** `perspective` has the
[Music Notes form](MUSIC-NOTES.md#perspective-along-the-path): `enabled`,
`start`, `end`, all required when present, 10…200%, validated also while
disabled. Defaults when enabled are 100% → 30%. Both types share one value type;
`perspectiveAttenuation` is a Slime setting in the `slime` object, so the Music
Notes format is unchanged. Both are kept in the other modes. Older strict readers
reject files with these keys. Disabled, absent or 100%/100% takes the unchanged
path and picture; 50%/50% is a uniform scale.

**Gradient.** The factor `f` changes linearly with the arc length of the authored
path. "Start" belongs to the first anchor and "end" to the last, whatever the
direction.

**Width, length and speed** scale locally together. Lengths along the path are
measured in material coordinates `u = ∫ ds / f(s)`, pixels at 100%. Flow width,
segment length, flow speed and drop size are values at 100%, and the whole
segment geometry (head, taper, irregularity, sway, collection) is built in `u`
and then scaled by the local factor. With path length `L` and end factors `a`, `b`
along the course, the path in `u` is `U = L·ln(b/a)/(b−a)` (`L/a` for equal
factors) and the inverse is `s = L·a·(e^((b−a)·u/L) − 1)/(b−a)`, both evaluated
with `log1p` and `expm1`. There is no artificial minimum size.

**Time and limits.** `U` replaces `L` in all running times. Cycle, waiting,
minimum emission interval and segment budget follow; fall times do not change. A
perspective that would make a stored interval too short is rejected like any
other invalid setting.

**Material.** With attenuation, the default, small parts become more transparent
and less glossy, as small flows do. Without it, the material is shaded as at
100%. The material structure travels in `u`.

**Merging.** The merge width follows the local factor; two segments round over
the width of the smaller one, so that distant ones are not joined.

**Drip.** The drop, its thread and remainder take the factor of the exit anchor,
in addition to width variation, and keep it while falling. Forming time, fall
distance, direction and acceleration do not change.

**Static Canvas.** With an active perspective, the editing Canvas shows resting
segments at the start, middle and end of the path, shortened where needed to keep
1.5 flow widths apart; paths too short for that show two or one. The Library
thumbnail and playback at speed 0 keep the single centered segment.

### Depth control

An optional routing of parts of a surface flow behind or in front of one image
layer, only for surface flow including its drip.

**Data.** `depth` has the
[Music Notes form](MUSIC-NOTES.md#depth-changes): `enabled`, `target` (the
image's `depthID`), `start` and up to eight `changes` with `position` in percent
and `side`, strictly increasing within 0…100 exclusive. `includesStaff` is
rejected. It is validated also while disabled and kept in the other modes. Older
strict readers reject files with it.

**Reference.** As for Music Notes: the target is a visible source-over image.
Renaming and reordering keep it; a duplicated image gets a new identifier and
replacing the image file keeps it. With a hidden, removed or ineligible target,
or a disabled depth, the layer draws as without depth, and the settings stay.

**Order.** Behind parts are drawn right before the target image and front parts
right after it, in the same render pass; the image's own alpha covers. As for
Music Notes, layers between the flow and its target can then cover it or be
covered by it. Several routed layers of one target keep their layer order.
A change point placed on the target image shows as a straight edge there.

**Split.** Positions are percentages of the geometric arc length of the authored
path, independent of direction and perspective. Each pixel belongs to the side of
the path stretch it lies deepest in, which cuts a continuous body straight across.
Where another stretch, more than 2.5 radii plus 6 px further along the path,
covers the same pixel, the front one wins within a side. Both draws share the
coverage so that, without anything between them, they equal one draw.

**Merging.** Each side draws and merges only its own pieces, plus those within a
margin of a change, so that a continuous body stays whole. Segments of different
sides are not joined; where they overlap, they are two bodies and their opacity
adds.

**Drip.** Thread, remainder and drop keep the side of the exit anchor while they
fall. Depth changes no size, speed or timing.

**Clipboard.** Path shapes can be copied and pasted
([format](../formats/WSS-PATH-CLIPBOARD.md)); closed paths are refused.

**Transforming.** The whole path can be
[moved, scaled, rotated and mirrored](MUSIC-NOTES.md#whole-path-transforms).

**Drawing.** The path can be [drawn and extended with the pen](MUSIC-NOTES.md#pen-drawing-and-path-extension);
Slime paths stay open.

**Static Canvas and thumbnail.** The Canvas widens its resting segments so that
each change lies inside one, and the selected layer's path shows the
[path aids](MUSIC-NOTES.md#path-aids-on-the-edit-canvas) shared with Music Notes:
numbered ticks, solid and dashed sections, labeled ends and arrows. The ticks can
be [dragged, added and removed](MUSIC-NOTES.md#editing-change-points-on-the-canvas)
there. The Library
thumbnail routes its single resting segment the same way.

### Limits

At most 8 segments per layer and 32 per scene can be under way. Emission
Interval reserves `ceil(lifetime / (I·(1−p)))` segments, an automatic or
resting layer one; hidden layers count the same. The minimum interval is
`max(lifetime / 8, 0.1 s) / (1 − p)`, rounded up to milliseconds. Width
variation does not change times or the budget. These budgets are separate from
the 64 falling drops. A setting, path or rectangle that breaks a limit is
rejected before playback or save; a path drag keeps the last valid curve. No
visible segment is culled to fit.

With drip a segment counts as under way until 0.4 s after the release. Its drop
counts in the budget of falling drops shared with the other modes (8 per layer,
64 per scene): Emission Interval reserves `ceil(sqrt(distance / 96) / (I·(1−p)))`,
an automatic layer one. The minimum interval is that of the longer of both
occupations, `max(max(T + 1.3, sqrt(distance / 96)) / 8, 0.1 s) / (1 − p)`.

The path length decides the lifetime, so a longer path, a lower speed or a
longer segment raises the minimum interval. The inspector shows it. If Emission Interval cannot be selected because the stored interval is too
short, the inspector then shows the interval field so that it can be raised.

### Editing

The first switch to surface flow creates a movement rectangle over the whole
canvas and a straight path with two anchors. Switching modes keeps every
setting, the rectangle and the path. The path templates are **Straight line**,
which is also the one created automatically, and **Open arc**: three quarters of
a circle in the current rectangle, from the right over the top and the left to
the bottom, as an ordinary open path of four anchors. Music Notes does not offer
it. Closed paths are not supported; they are a deliberately deferred extension,
not a planned step. Path editing is the
[shared path editing](MUSIC-NOTES.md#shared-path-editing), without closed paths,
the closed template and path deletion. Outside path editing, the Canvas handles
move and resize the axis-aligned rectangle; corners and edges resize each side
independently, without rotation.

### Rendering and resources

`WSSSlimeFlow` computes each segment on the CPU from the shared arc length
table: a chain of at most 128 tapered pieces plus one bead at the start and one
at the end. A forming or falling drop replaces that chain with at most 38 pieces. The step 4.4 starting value of 48 pieces was not adopted: it would
change the accepted 4.3 picture and sample long segments coarsely.

`WSSSlimeFlowRenderer` draws all segments of a layer together in
non-overlapping 32 px tiles that list the pieces in reach, so coverage is
evaluated once per pixel. Overlaps within and between segments add no opacity
and no second reflection. The material shading function is the accepted one of
the other modes. Where opposing flanks meet in a crease, such as in a turn
tighter than half the width, the crease reflects nothing, which avoids a fine
bright line.

A single visible segment uses its own fragment function and looks as it always
has; so does a segment with no other near it. Several segments of one layer are
drawn as one organically merged surface: each is first shaded like a lone one,
the union of their contours rounds concave corners over up to 60% of the flow
width, overlapping segments count by how deep a pixel lies inside each, and an
end loses its rounding where another segment goes on beneath it. Contours facing
each other across a gap are not bridged. Coverage is the union, so overlaps add
no opacity. The merging is purely visual: every segment keeps its own
deterministic life, size and motion. Layers still blend over each other in layer
order. There is no user setting for it. Occasional small kinks in the contour at
junctions are accepted. The contour rounding does not weaken with a segment's
fading; segments fade only while they are small, and births and ends within
tested overlaps showed no jump.

A scene with surface flow adds two pipelines, one with routed depth two more. Parameter, path and rectangle
changes reuse all prepared resources; the first switch to surface flow only adds
those pipelines. Each visible layer uses one small shared buffer per frame and
one instanced draw, without offscreen textures or extra passes. The limit of 16
Slime layers also applies. Manifests that use this mode or its keys are rejected by older strict readers.
The [surface flow fixture](../../Test-Wallpaper/WSS-Slime-Surface-Flow-v1/scene.wss.json)
shows straight, curved, tight, short and reversed paths.
The [several segments fixture](../../Test-Wallpaper/WSS-Slime-Surface-Flow-Multi-v1/scene.wss.json)
shows even, varied, overlapping and seeded emissions beside the falling modes.
The [drip fixture](../../Test-Wallpaper/WSS-Slime-Surface-Flow-Drip-v1/scene.wss.json)
compares both end behaviors and shows slanted, reversed, repeated and varied
drops. The
[perspective fixture](../../Test-Wallpaper/WSS-Slime-Surface-Flow-Perspective-v1/scene.wss.json)
compares size gradients, both materials, reverse travel, overlap and drip. The
[depth fixture](../../Test-Wallpaper/WSS-Slime-Surface-Flow-Depth-v1/scene.wss.json)
routes flows around synthetic images.

## Light refraction

Optional since phase 6.3 for every Slime mode and for puddles, generated and
painted. The material shows the scene behind it, shifted along its surface
slope. Off by default; a file without the keys, `refraction` false or a strength
of 0 renders as before.

Settings (Slime and puddle): `refraction` (Bool, default false) and
`refractionStrength` (0…1, default 0.5, kept while the refraction is off). Both
are optional, `refraction` is written only while true and the strength only when
it is not 0.5. Older readers reject the unknown keys, so a wallpaper that uses
the feature needs a reader that knows them. Out of range or non finite
strengths are invalid.

**Scaling rule.** The offset is `slope × strength × min(30, 1.5 × r)` scene
pixels, where `r` is the local radius of the material (a puddle counts as 20).
It is converted to output pixels with the output pixels per scene pixel of the
current render (`WSSSlimeRefractionKit.scalePixels`), so that every render
resolution and preview size shows the same distortion. It fades from zero at the
contour to full strength about half a radius inside, and is multiplied by the
coverage. 100 % corresponds to variant D of the prototype, 50 % to variant C.

**Surface data.** The shaders reuse the slope and coverage that `shadeMaterial`
already uses (thread, drop and puddle in `WSSSlimePrototype.swift`, surface flow
in `WSSSlimeFlowRenderer.swift`, puddle with dent, wave and contour bulge in
`WSSSlimePuddleRenderer.swift`). No new geometry or material parameter exists.
Splashes are not refracted.

**Inactive path.** Without a visible refracting layer
(`WSSScene.hasSlimeRefraction`) the single direct pass is used: no scene
texture, no copy, no extra pass, no compiled pipeline. The refracting shader
variants (`SLIME_REFRACT`) are compiled on first use.

**Composition.** A scene with refraction is composed into a leased scene texture
(the one of the Storm lighting) and copied into the output at the end, because
the drawable cannot be read. Before each refracting layer the encoder ends, only
the area of the layer plus the largest offset is copied into the same pixels of
a second leased texture, and the layer is drawn again over its own copy with the
refracting pipelines. The area copy is a small render pass of its own
(`WSSSlimeRefractionKit.encodeCopy`, scissor on the area, load and store, exact
pixel reads), not a blit: a blit gives the same pixels but holds about 136 MiB
more graphics memory while the scene plays
([measurement](../SLIME-PERFORMANCE.md#grafikregionen-im-laufenden-rendern-091));
without the copy pipeline the Slime is drawn unrefracted. The refracting
pipelines read the copy and the target (framebuffer fetch): the result is
`shaded + (target + shifted − straight) × (1 − alpha)`, so that overlapping parts
of one layer keep each other, nothing outside the shape changes, and no
opacity is added. Every refracting layer has its own copy, so only what lies
behind it in the layer order is bent, layers in front stay sharp, and stacked
refracting layers see each other.

**Depth changes.** A refracting surface flow copies before the part behind the
target and again before the part in front of it, so that the front part also
bends the target image and what lies below it.

**Resources.** Scene and copy textures are leased per frame (two in flight each)
from `WSSStormLightingRenderContext`, the copies from its own pool, limited by
the same byte limit and released with the context when neither Storm lighting nor
refraction is in the scene. If a lease fails, the scene is drawn without
refraction.

Memory. While a refracting scene plays, the two textures are leased per frame in
output size. The area copy adds no blit work and therefore no further graphics
regions. The surface flow with several segments keeps no per-pixel body list
for the same reason. Causes, figures and open points are in the
[performance report](../SLIME-PERFORMANCE.md#grafikregionen-im-laufenden-rendern-091).

Limits. Refraction needs a translucent material to show; splashes and the
shadow lift of the Storm lighting are not bent; thin threads bend less by the
scaling rule; the first frame with refraction compiles the pipelines.
Acceptance wallpapers: [depth](../../Test-Wallpaper/WSS-Slime-Refraction-Depth-v1/scene.wss.json)
and [puddles](../../Test-Wallpaper/WSS-Slime-Refraction-Puddles-v1/scene.wss.json),
generated by `scripts/generate-wss-slime-refraction-fixtures.py`.
