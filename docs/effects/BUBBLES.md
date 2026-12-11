# Bubbles

`bubbles` is a native layer type (additive WSS v1 extension) for air bubbles in water and soap
bubbles. It has no textures of its own: the material is procedural and every bubble is a pure
function of the settings, the seed and the scene time. Analysis and decisions:
[B1](../analysis/Blasen-Analyse-B1.md), measurements:
[B2e](../analysis/Blasen-Messung-B2e.md), productive check: [B3](../analysis/Blasen-Integration-B3.md).
The editor integration is described in [Editor](#editor); the user guides are
[Bubbles](../anleitungen/BUBBLES.md) and [Blasen](../anleitungen/BLASEN.md).

## Document

```json
{"type": "bubbles", "name": "optional", "visible": true, "bubbles": { ...all fields... }}
```

Only `type`, `name`, `visible`, `bubbles` and the optional `mask` (see
[Mask source](#mask-source)) are accepted on the layer. `visible` defaults to true. In `bubbles` **every field is required**; an unknown key, a `null`, a wrong type or a
value outside its range rejects the whole file (strict, like Slime). Only `refractionImage` and
`type` are optional. Older Wupsy versions reject a file with a bubble layer as a whole.

`type` (`decorative` / `airBubble` / `soap`) is the type the user chose as the starting point of
the look. It does not affect rendering and is always written. A file without it (written before
the field existed) gets the type of the nearest material preset once when read, without changing
any value; an unknown value is invalid. Builds without the field reject files that contain it.

| Group | Fields (range) |
|---|---|
| Material | `opacity` 0…1, `bodyOpacity` 0…0.6, `rimStrength` 0…1.5, `rimPower` 0.5…8, `glow` 0…1, `red`/`green`/`blue` 0…1, `tintAmount` 0…1, `spatial` 0.5…1.5, `keyLight`, `fillLight`, `counterLight` 0…1.5, `highlightSize` 0.3…3, `darkRing` 0…1 (0 = off), `darkRingWidth` 0.03…0.4, `wobble` 0…0.25, `flatten` 0…0.3, `wobbleFrequency` 0.1…4 |
| Film | `film` `off` / `palette` (F1) / `interference` (F2), `filmGain` 0…12, `filmThickness` 0.1…3, `filmSpeed` 0…5, `filmGradient` 0…2 |
| Refraction | `refraction` `none` (R0) / `image` (R1) / `scene` (R2), `refractionStrength` 0…1.5, `lens` `shrinking` / `magnifying`, `refractionImage` (asset path of an image layer, R1 only) |
| Source | `source` `scene` / `region` / `line` / `point` / `mask`, `regionX/Y/Width/Height`, `sourceX/Y`, `lineLength`, `lineAngle` −90…90, `spread` 0…1000 |
| Time | `slots` 1…512, `life` 1…60 s, `lifeSpread` 0…0.9, `regularity` 0…1, `emptyStart`, `seed` (UInt32) |
| Motion | `direction` 0…360° (0 up, 90 right), `directionSpread` 0…180, `speed` 0…300, `speedSpread` 0…1, `buoyancy` −40…80, `swayAmplitude`/`swayFrequency`, `turnAmplitude`/`turnFrequency`, `growth` 0…2 |
| Size | `sizeMin` 3…300 ≤ `sizeMax` 3…400, `sizeSkew` 0.5…4, `depthEffect` 0…1 |
| End | `end` `leave` / `fade` / `widen` / `tear` / `tearDroplets` / `ring`, `popShare` 0…1, `popDuration` 0.05…1.5, `fadeFraction` 0.05…1, `dropletCount` 2…12 |

Coordinates are scene units with the origin at the lower left, Y up. Material, source and
motion are independent of each other.

## Mask source

With `source: "mask"` bubbles are born in the painted areas of the layer's `mask`, an image
descriptor like every scalar mask (8-bit gray PNG, `encoding` `image`, `filter` `linear`, `edge`
`clamp`, `uvScale` `[1,1]`, not mipmapped, at most 512 texels on each side). The mask spans the
whole canvas; row 0 is the top. It stays in the file while another source is chosen. Builds
without this source reject such files.

- The chance of a texel is proportional to its gray value; the number of bubbles does not change
  with the strength of the paint. Without a mask or with an all-black one there are no bubbles.
- The mask decides only where a bubble starts. Motion, lifetime and drawing ignore it.
- `WSSBubblesMaskDistribution` holds the summed gray values (4 bytes per texel, at most 1 MiB),
  computed on the CPU when the scene is prepared. A binary search with the event's `posA` picks
  the texel and the place across it, `posB` the place along it; no new random stream. There is
  no GPU texture of the mask.
- Tables exist only for visible, effective layers with this source, one for each mask picture,
  and are released when no layer draws from them.
- Because the model is stateless, a changed mask places all bubbles anew. The editor changes the
  mask once, at the end of a brush stroke.

## Time and determinism

Each slot has its own time grid: event `k` starts at `(k − phase) × period + jitter`, so the
equilibrium exists at time 0 (`emptyStart` leaves out events that would start before 0).
At most one event of a slot is alive, so the live count never exceeds `slots`. Every attribute
has its own SplitMix64 stream (`seed << 32 | stream`, index × 0x9E3779B97F4A7C15); changing one
setting never changes another attribute. The state is computed in closed form from the age, in
`Double` on the CPU: pausing, resuming, stepping, seeking, thumbnails and very long scene
times (checked up to 3·10⁸ s) give the same picture for the same time. Slot order equals depth
order (far to near). The random streams are the bubbles' own; no other effect's seeds changed.

In the editor's Live Preview, switching `emptyStart` on (edit, Undo, Redo or Revert) restarts that
layer: the preview keeps its scene time, and the layer counts from the first picture drawn after
the change (`WSSBubblesRestart`, kept by the document, never stored). Without it nothing would
change after the first life cycle, because no event from before the start is left. Other layers,
the static canvas and playback of the saved scene are not affected; the desktop starts at time 0.

## Rendering

One implementation for the desktop, the live preview and the other render paths
(`WSSBubblesRenderer`, drawn in layer order inside the composition chain). One instanced draw
per layer; a second one only for bursts with droplets. No compute, no blit, no arrays in the
fragment shader, no external textures.

| Refraction | Extra textures | Extra passes | Notes |
|---|---|---|---|
| R0 | none | none | plain premultiplied blend |
| R1 | none | none | looks up the picture of the image layer named by `refractionImage` through the layer's current playback pose; draws like R0 without a usable source |
| R2 | shared | shared | uses the scene texture, the area copy and the leases of Slime refraction; only the area the bubbles can reach is copied |

A file whose R1 `refractionImage` names no image layer of the scene is rejected on loading. At
run time (an image layer that was removed or an unavailable pipeline) the layer draws without
refraction. Several refracting layers, also together with refracting Slime layers, use one
scene copy (`hasSceneRefraction`).

R1 resolves the first image layer in painter order whose asset path matches. Hidden layers
and layers with zero layer opacity remain eligible. The lookup samples the raw, uploaded
image with its existing alpha representation, independently of layer opacity, effects and
later copies of the asset. A visible, effective Bubbles layer already requires scene ticks,
including when its selected image would otherwise be dormant.

The image draw and R1 use one evaluated pose per animated source and frame. The signed
basis preserves mirrored UVs on the back face. For an animated image the R1 contribution
fades by smoothstep between 1/64 and 1/8 of its original area, which works independently
of authored scale and output resolution. At or below the lower limit, including exactly
edge-on, the layer uses R0 and skips inversion. A non-finite or numerically degenerate basis
also uses R0. This only changes the lens contribution. The existing instances, material,
movement and draw order are retained.

Inactive paths cost nothing: a scene without an effective bubble layer has no renderer; the
shader library and each pipeline are built when first drawn; the droplet pipeline and its
buffer exist only after the first drawn droplet; instance buffers are pooled per renderer and
released with it (on pause, stop or scene change the resources are released as for every
other layer).

## Limits

Hard limits per scene: at most 8 bubble layers and 512 `slots` in total. Nothing removes
visible bubbles dynamically. GPU cost follows the covered quad area, not the count (B2e: about
0.02 ms per Mpx without and 0.05 ms per Mpx with film F2 at 2560×1440). The quad area of a frame
is available as `WSSBubblesModel.Frame.quadArea`.
The productive check [B5a](../analysis/Blasen-Leistung-B5a.md) measured at most 2.8 ms GPU per
frame in its extreme cases (up to 3840×2160). There is no area budget. The final compatibility
check is [B5b](../analysis/Blasen-Abschlusspruefung-B5b.md).

## Static editor canvas

The large editor canvas draws every bubble layer as a still picture with the productive renderer,
so material, tint, rim, glow, film, deformation, depth, both refraction variants and the layer
order are those of the wallpaper. `WSSStaticComposition` keeps the layer and sets `showsStill`
(never stored); only then the scene encoder takes `WSSBubblesModel.still` instead of `frame`.
Playback, desktop, thumbnails and Live Preview are unchanged.

- `still` is a function of configuration, seed and mask: the first event of every slot at its
  birth place, fully visible, with half of its growth. No time, no motion, no births, fading,
  bursts or droplets; `emptyStart` does not apply.
- All slots are shown (at most 512 per scene). At a point they would hide each other: there it
  shows min(n, round(2.5·√n)) of n in a disc of radius max(spread, 1.5·largest radius).
- Redraws happen on demand only (paused `MTKView`, no timer). Changes of a bubble layer reuse the
  prepared canvas resources; a new mask picture prepares the canvas again after the stroke, which
  decodes its images again, as for a painted Slime puddle. A mask is read only for visible,
  effective layers with the source Mask.
- Scenes without bubbles prepare nothing for them. With bubbles the canvas holds its own renderer
  (pipelines built on first draw, instance buffers of a few ten KiB) and, for the source Mask, its
  own table beside the one of Live Preview (at most 1 MiB per mask).

## Editor

- **Adding:** the "+" menu has one entry, Bubbles. A
  new layer uses the decorative preset on top of the defaults (40 slots, source whole scene, rising at 60 px/s,
  lifetime 14 s, fading end) with a random seed (`WSSSeedField.randomSeed`, also used by the
  dice; the model's default stays 1) and is selected. Per-scene limits are reported by
  `WSSEditorLimitError` (`bubblesLayers`, `bubblesSlots`).
- **Type:** the inspector menu "Type" lists Air Bubbles, Decorative Bubbles and Soap Bubbles
  (sorted by name) and shows the stored `type`. Choosing another entry applies its material
  preset; editing values changes neither the type nor anything else.
- **Number of bubbles** (`slots`): field and slider below the type; the slider stops at what the
  scene budget leaves. Fewer bubbles are visible than there are slots: each slot pauses between
  its events and bubbles leave the picture (about 40 % visible with the defaults,
  [numbers](../analysis/Blasen-Editor-B4b.md#plätze-und-sichtbare-blasen)).
- **Material presets** overwrite only these parameters: `bodyOpacity`, `rimStrength`, `rimPower`,
  `glow`, `red`, `green`, `blue`, `tintAmount`, `spatial`, `keyLight`, `fillLight`, `counterLight`,
  `highlightSize`, `darkRing`, `darkRingWidth`, `wobble`, `flatten`, `wobbleFrequency`, `film`,
  `filmGain`, `filmThickness`, `filmSpeed`, `filmGradient`, `refractionStrength`, `lens`. Every
  other parameter, including the refraction mode and image, opacity, source, motion, lifetime,
  end and seed, is kept. Values: see [B4 report](../analysis/Blasen-Editor-B4.md).
- **Mask:** the source Mask uses the common mask tools (create, import, paint, Option-erase,
  brush size in scene pixels, opacity, clear, fill, remove; one Undo step per stroke) with the
  brush active directly, as for rain. Imported pictures larger than 512 texels are averaged down.
  Other sources hide the tools and keep the mask.
- **Region frame:** while a bubble layer with source Region is selected, the canvas shows the
  common dashed editing frame with four corner and four edge handles, without rotation. Dragging
  inside moves the region, a handle resizes it (the opposite side stays); the inspector numbers
  and the frame follow each other. One drag is one Undo step, Escape restores the start. Values
  are rounded to hundredths of a scene pixel; a drag beyond the allowed ranges keeps the last
  valid region. The frame is an editor overlay and never part of the rendered wallpaper; it marks
  only where bubbles are born.
- **Line and point:** with those sources the canvas shows a blue line with two end handles, or a
  point marker, instead of a frame; shown, closed and reached through images like the region
  frame. Dragging an end keeps the other end; the angle stays within ±90°, so past the vertical
  the ends swap their role in the stored values. Dragging the line or point moves it, keeping
  length and angle. The ends of a very short line are drawn apart. One drag is one Undo step,
  Escape restores the start, values are rounded to hundredths. Spread has no handle.
- **Rejected bubble count:** the message replaces the hint below the count in the same place, so
  nothing moves; the field keeps the focus.
- **Context rules:** region fields only for the region source; line fields for the line source;
  point fields for point and line (position, spread); film fields unless the film is off; the dark
  rim width only while the dark rim is above 0; refraction strength, lens and image only while
  refracting (image only for the background image); burst share and duration for the bursting
  ends, fade share for fading ends, droplet count for tearing with droplets. Hidden values are
  stored unchanged.
- **Image reference (R1):** the picker lists the distinct pictures of the image layers. Choosing
  the background image picks the first image layer when nothing valid is chosen and is refused
  when the scene has no image layer. Deleting the last layer with that picture sets the refraction
  to off in the same Undo step; replacing the picture of a layer moves the reference to the new
  picture; a remaining layer with the same picture keeps it. A reference left over while the
  refraction is off is kept and checked again when it is switched on.
- **Seed:** `WSSSeedField` (field with exact `UInt32` entry and a dice button) is reusable by other
  effects; rolling changes only the seed and is one Undo step.
- **Sliders:** a drag updates the preview at once and is one Undo step.
