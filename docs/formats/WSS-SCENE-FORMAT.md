# Native WSS scene format, version 1

Supported image effect types are `flow`, `ripple` and `clouds`; native `rain` and
`cursorTrail` layers remain supported. Native `storm` layers add visible seeded lightning and optional global illumination;
see the [Storm contract](../effects/STORM.md). Native `fog` layers composite soft drifting haze in painter order;
see the [Fog contract](../effects/FOG.md). Unknown effect types, including the removed
`surfaceAdvection` and `waterSurface`, fail explicitly, even on hidden layers or
inside effect chains. No legacy normalization, migration or fallback is performed.
This boundary also applies to native projects in backup/restore/recovery payloads.

A native scene is an ordinary directory with `scene.wss.json` at its root and
wallpaper-owned PNG assets. It is independent of Wallpaper Engine and its shaders,
materials, texture containers and runtime resources. It is not an archive format.
Import either the directory or that exact entry file. The entry's `format` must be
`wss-scene` and its integer `version` must be `1`. A directory containing this entry
is treated as native even if other project metadata exists; malformed native input
never falls back to another parser.

```
wallpaper/
  scene.wss.json
  assets/
    background.png
    mask.png
```

## Minimal document

```json
{
  "format": "wss-scene",
  "version": 1,
  "title": "Example",
  "canvas": { "width": 1920, "height": 1080 },
  "layers": [
    {
      "image": "assets/background.png",
      "transform": { "center": [960, 540], "size": [1920, 1080] },
      "composition": "replace"
    }
  ]
}
```

`WSSSceneDocumentV1` is a file DTO and maps into `WSSScene`; internal renderer types
are not the serialization contract. All unknown fields are rejected, including
metadata fields. Unknown versions/effects are errors. No migrations or speculative
forward-compatible interpretation are performed. Null is rejected for all fields except mask, where absence and null both mean no mask. This is enforced by the shared decoder field validator before decodeIfPresent defaults can apply.

## Canvas and layers

Canvas dimensions are positive integers, at most 8192 per axis and 32 Mi pixels
in total. `title` is required, nonblank and at most 1024 UTF-8 bytes. Optional
`background` is an RGB array in 0…1, default `[0,0,0]`.

There are 1…128 ordered image, Rain, CursorTrail, Storm, Starfield, Fog, Music Notes, Bubbles, Particles or Slime layers, drawn from first to last.

All layer types accept optional `name` display metadata. The string must be
single-line, contain no control characters, and have 1…256 characters after
trimming surrounding whitespace. Duplicate names are allowed. An omitted
name uses the existing editor label for that layer. The name is independent
of layer order, asset paths, and layer identifiers and references.

Existing image entries without `type` retain exactly their former meaning.
`type: "image"` is also accepted. Each image layer has:

- `image`: required relative PNG path or explicit image descriptor (see asset boundary).
- `transform.center`: required `[x,y]` in logical canvas units. Origin is at the
  lower left, positive x right, positive y up. The image quad is centered here.
- `transform.size`: required positive `[width,height]`, each at most 8192.
- `transform.scale`: optional positive `[x,y]`, default `[1,1]`, at most 100.
- `transform.rotation`: optional radians, default 0, positive counterclockwise.
- `opacity`: optional finite number in 0…1, default 1. Applied once after the
  image effect stack, including its masks. With `sourceOver`, this scales both
  premultiplied RGB and sampled alpha before blending. With `replace`, opacity
  interpolates between the existing framebuffer and the legacy replacement.
  Zero leaves the framebuffer intact and one gives full replacement.
- `visible`: optional boolean, default true.
- `composition`: optional `sourceOver` (default) or `replace`. These retain the
  renderer's existing premultiplied-alpha/source-over and replacement contracts.
- `animation`: optional image rotation block, omitted when disabled. See [Image rotation](#image-rotation).
- `effects`: optional array, default empty; ordered Flow/Ripple/Clouds stages, including mixtures and repeats, subject to the [shared effect budgets](../effects/COMMON.md#ordered-stacks).

All numbers must be finite. Center/rotation magnitudes and resulting transform
components are limited to 1,000,000. PNG origin/UV is top-left; the existing image
vertex mapping relates it to canvas coordinates. Raster density does not change
logical geometry or animation speed.

## Image rotation

The optional image-layer `animation` object accepts the following keys.

| Key | Value |
| --- | --- |
| `axis` | `x`, `y`, or `z`. |
| `mode` | `continuous` or `pendulum`. |
| `periodSeconds` | 0.25…300 seconds for a full cycle. |
| `direction` | `positive` or `negative`. Positive Z rotation is counterclockwise in scene coordinates. |
| `startAngleDegrees` | −180…180 degrees. For pendulum motion this is the midpoint. |
| `halfRangeDegrees` | 1…180 degrees. Required for `pendulum`, omitted for `continuous`. |

The first five keys are required when the block is present. Unknown keys, nulls and
out-of-range values are rejected even on hidden layers. The editor enables rotation
with Y, continuous motion, 8 s, positive direction and 0° start angle. Switching to
pendulum sets the half range to 35°. Disabling rotation removes the block.
Enabling it again uses the editor defaults. Undo restores the previous block.
Layer duplication and image replacement retain the block.

The playback pose is evaluated from scene time. Continuous motion adds a full
signed turn per cycle. Pendulum motion adds a signed sinusoidal offset to the
start angle. Orthographic X and Y rotations scale one projected axis by the
signed cosine, naturally mirroring the back face. An exactly edge-on image
contributes no draw. Z rotates both axes around the texture center. The Edit
Canvas and image-effect sizing use the stored base transform. During playback,
image-based bubble refraction samples its original source texture through the
same projected pose as the image draw. See the [Bubbles contract](../effects/BUBBLES.md#rendering).

WSS stays at version 1. Existing wallpapers require no migration. Earlier Wupsy
decoders without image rotation reject the new field under strict validation.
An otherwise supported scene without the field remains readable in those versions.

## Validation diagnostics

The decoder reads the format marker and declared version before validating
the root field set. It rejects unsupported versions and applies strict field
validation to supported versions. Unknown fields and layer or effect types
carry the object path in technical details. A higher version or unknown
feature can prompt a conditional upgrade hint. Other validation failures
report the applicable data or resource error.

## Fog masks

The WSS v1 decoder accepts the historical `preset` strings `ground` and
`atmosphere`. They do not affect the decoded layer. Opening an older project
leaves its manifest untouched. The encoder omits `preset` when saving fog.

The WSS v1 `fog` layer accepts an optional layer-level `mask` using the
explicit scalar asset descriptor below. Missing or null means full coverage.
A present black mask means zero coverage. The mask is sampled over the full
logical canvas before fog alpha is premultiplied. This additive schema change
requires no migration. Older versions of Wupsy reject the new field in fog
layers under strict field validation.

## Clouds and mask

Clouds parameters, JSON spellings and examples belong to the [Clouds contract](../effects/CLOUDS.md).
Image-mask effect strength and coordinates belong to [shared image rules](../effects/COMMON.md#shared-coordinates-and-validation).

A Clouds/Ripple mask may also use the same explicit asset object as an image:
`asset`, `encoding`, `width`, `height`, `uvScale`, `filter`, `edge`, `mipmapped`.
This v1 spelling preserves explicit padded source UVs;
string PNG references retain their existing behavior. Mask contracts require
`filter: "linear"`, `edge: "clamp"`, `mipmapped: false`; image encoding/dimension/path
validation also applies. Conflicting contracts for one asset are rejected. Older
readers reject the object spelling rather than silently losing its UV scale.

Scalar masks use linear red intensity and clamped edges. Channel decoding does not
use the color-image premultiplication/conversion path. Unsupported layouts,
including nonopaque premultiplied mask data, are rejected. Layer-specific UV and
coverage semantics belong to the corresponding effect/layer contract.

## Asset and resource boundary

String image references support files ending in `.png` with a PNG signature, a single image and supported 8-bit decoded pixels. Assets are at most 8192 per axis and 32 Mi pixels.
Native image reads are bounded to 128 MiB per asset. The base decoded-image accounting limit is 128 MiB and includes allocated field/region/Rain texture contributions. Scalar masks have a separate 32-MiB resource-owner limit. All referenced assets, including hidden layers, must be readable during preparation/import.

Explicit image descriptors contain exactly asset, encoding, width, height, uvScale, filter, edge and mipmapped. encoding image accepts a single PNG/JPEG payload whose decoded dimensions equal the declared dimensions (JPEG payloads are decoded into 8-bit sRGB through ImageIO as of the development version for 0.10.0); encoding rgba8 requires exactly width×height×4 straight RGBA bytes. Dimensions are 1…8192 with at most 32 Mi pixels; uvScale contains two finite components in (0,1]. filter is linear or nearest; edge is clamp or repeat; mipmapped is boolean. The same asset cannot have conflicting descriptors. These are native data contracts, not external texture containers. Mask descriptors additionally require linear/clamp/non-mipmapped sampling and valid scalar data.

Example explicit image value:

```json
{"asset":"assets/background.png","encoding":"image","width":1920,"height":1080,"uvScale":[1,1],"filter":"linear","edge":"clamp","mipmapped":false}
```

Paths are nonempty, relative, slash-separated components. Empty components, `.`
and `..`, backslashes, NUL, colons, absolute paths and tilde paths are rejected.
Root/asset paths may not traverse symlinks, and the manifest and referenced assets
must be regular files. Managed import does not search or copy unreferenced files
or folders of the source. Scene JSON reads are bounded to 2 MiB; file reads are bounded as specified above. Hidden/neutral stages do not bypass validation. Asset errors identify WSS data, never an engine shader.

## Library and playback

Native entries use `kind: scene` and `sceneSource: nativeWSS`, with no scenePlaybackMode. Missing/obsolete source metadata and playback modes are rejected, never interpreted as legacy imports. Reading does not migrate data.

The managed store validates the source through actual native WSS preparation,
copies the manifest and the files it refers to into a staging area
([native scene import](../ARCHITECTURE.md#native-scene-import)), validates the
copy, then claims
a collision-safe `Wallpapers/WSS/<name>` directory atomically. Persisted paths are
relative. Import rollback/removal use the existing managed ownership safeguards.
The original source is not needed after import.

Playback is native document → validated WSSScene → native PNG assets → existing
WSS resources → WSS player. Static/animated rendering, timing, pause/resume and
resolution policy remain those of the existing WSS renderer. No external parser, resource provider or shader fingerprint participates in this path.

## Native Particles layers

A `type: "particles"` layer declares an analytic particle population. The v1 schema,
defaults, validation and scene budgets are in the [Particles contract](../effects/PARTICLES.md).
Older readers without the layer type reject the scene under strict validation. Readers
with early Particles support also reject feature fields they do not recognize, including
path perspective and depth changes. Existing v1 scenes retain their interpretation.

## Native Rain layers (additive v1 extension)

See the [Rain layer contract](../effects/RAIN.md) for its grammar, example,
parameters, region, mask, composition and instance budget.

## Ripple v1

See the [Ripple contract](../effects/RIPPLE.md) for required/optional JSON,
parameters, mask semantics and compatibility.

## Flow and ordered stacks

See the [Flow contract](../effects/FLOW.md) for descriptors, byte formats and
JSON; [shared stacks](../effects/COMMON.md#ordered-stacks) define ordering and budgets.
The [Ripple contract](../effects/RIPPLE.md) owns its spatial extension fields.

## Non-destructive native editing

The editor works on a typed native document and independently owned immutable asset generations. Import copies source content; editing the managed copy never rewrites the external original. Missing/invalid project data is an error, never permission to regenerate it. Runtime history and editor session state are not serialized. See [editor workflows](../anleitungen/EDITOR.md) and [architecture](../ARCHITECTURE.md).

## Native cursorTrail layer

See the [CursorTrail contract](../effects/WSS-TRAIL.md) for its v1 layer grammar, JSON example,
parameter/encoding rules, simulation, authoring and scene-wide history budget.

## Semantic codec and internal manifest save

The typed v1 document is the persistence source; runtime scenes are derived from it.
Canonical encoding may normalize key order, whitespace, omitted defaults, Clouds
primary-field spelling and absent/null masks. Transform values, ordered nodes,
resource paths, explicit asset contracts, sampling and seeds retain their meaning.
Unknown fields and unsupported versions remain errors; the 2-MiB manifest limit
applies to encoded candidates too. No editor state is added to the format.

The editor supports native Ripple, Clouds and Flow controls, Rain/profile and Trail authoring, as described in [the editor guide](../anleitungen/EDITOR.md).
Save never activates a different wallpaper. If its UUID is already active, the
running desktop refreshes to the committed snapshot; playlist state is preserved.
Image Add/Replace is limited to PNG/JPEG normalization and immutable generations (development version for 0.10.0: suitable JPEG input is stored natively, see below).
Save validates the exact encoded bytes and all referenced assets through native
preparation, checks the loaded manifest/asset fingerprints, and publishes the
`scene.wss.json` manifest last with an atomic replacement. Existing assets remain untouched.
See [architecture](../ARCHITECTURE.md) for the save lifecycle and failure contract.

The editor workspace also permits visibility, image opacity/numeric transforms,
layer reorder and layer deletion (at least one layer remains). Session layer/effect IDs, selection, edit targets, split positions
and canvas navigation are never serialized. Resource inspection is read-only;
manifest saves may change the referenced subset of known project assets without
deleting assets. New images use exclusively installed immutable generation paths. Session undo retains access to unchanged old assets.
The static Edit Canvas composites image layers without effects, Rain, Trail or Storm;
this working representation does not redefine native playback/effect semantics.
The separate Live Preview shows the full working wallpaper.

Direct Canvas move/scale/rotation edits existing image transform fields or maps a
session-only Storm authoring frame into its existing position/direction/length/spread
fields; see the [Storm contract](../effects/STORM.md).
Gesture state and handles are session-local; size and scale retain their existing
separate meaning, with positive scales and no new persisted fields.


Image Add/Replace does not change WSS version 1. Normalized eight-bit RGBA sRGB PNGs
use existing explicit `encoding: "image"` contracts, full UV and app-controlled
`assets/editor-<UUID>.png` paths. In the development version for 0.10.0, a JPEG that is
complete, eight-bit, three-component, sRGB or untagged, without EXIF rotation and without
multi-picture, gain-map or unclassifiable extra data is stored instead as `assets/editor-<UUID>.jpg`
with the same explicit `encoding: "image"` contract (declared dimensions equal the decoded ones), after
lossless removal of metadata segments and trailing data; the coded picture data are unchanged. All other JPEG
sources, and PNG, HEIC and TIFF, still become PNG. Masks stay PNG. Version 0.9.1 reads such files through
the same explicit descriptor, but without the 0.10.0 color normalization the decoded pixels can
differ slightly (see [JPEG resources](../WSS-JPEG-RESOURCES.md)). Generations are staged outside the project until
Save, installed exclusively before the manifest commit, and never overwrite existing
assets. Replace preserves all layer/effect semantics except the image resource and
its image contract; aspect ratio changes map into the unchanged quad. Session ownership,
revisions, undo, staging paths and publication receipts are not serialized. Complete
unreferenced generations may remain after failed saves or crashes; the next successful
save removes them under the [cleanup contract](../WSS-RESOURCE-CLEANUP.md).


Save As creates a self-contained new managed native WSS project at
`Wallpapers/WSS/<new UUID>/`, with the confirmed Library/manifest title and the current
Working model. Existing v1 resource references/contracts remain valid inside B, but
all referenced bytes have independent physical ownership. Session-only generations
are copied too. Output is limited to 512 MiB. WSS remains `wss-scene`, version 1;
no new identity, history, toolbar or editor state fields are serialized.

The whole project is validated and exclusively published before the new Library entry
is atomically persisted, which is the Save-As commit point. After a failed Library
publication the project is taken back, at the latest at the next start; see
[resource cleanup](../WSS-RESOURCE-CLEANUP.md). A is unchanged.
Successful Save As switches the same editor window to clean B with empty Undo/Redo,
without changing desktop or playlist references. Normal Save retains its separate
manifest-last commit contract and active-UUID refresh rule.

The internal scalar-mask editing foundation keeps this v1 format unchanged. An
adopted edit of a supported Ripple/Clouds/Rain/Fog mask creates a new
lossless scalar PNG with an explicit linear/clamp/non-mipmapped descriptor, preserving
dimensions and UV scale. Only the selected effect slot references that generation;
other users of a shared original mask retain their original reference. Original files
are never modified. Session target IDs, brush/stroke state and undo are not serialized.
Mask generations use the same catalog, exclusive asset publication and manifest-last
Save as image generations, and are physically copied by Save As. Canvas Brush state,
selected-only overlays and cursor geometry are editor-local and add no format fields.
Supported mask creation/painting and Flow field/region editing use independent immutable generations and the same save safeguards; see [the editor guide](../anleitungen/EDITOR.md).

## Starfield

Native `type: "starfield"` layers generate bounded seeded stars directly in painter
order. See the [Starfield contract](../effects/STARFIELD.md) for required fields,
validation, animation, resource limits and compatibility. Optional
`starfield.shootingStars` adds seeded meteors (disabled when absent). No additional
assets or format-version change. Optional `starfield.milkyWay` adds a bounded
procedural galactic band, disabled when absent; its parameter and resource contract
is also defined in the Starfield contract.

## Music Notes

The sortable `musicNotes` layer uses built-in symbol artwork and can optionally reference a surface image. A scene accepts up to sixteen Music Notes layers with 512
notes together (up to Wupsy 0.9.1: eight layers; earlier readers reject more,
the format version stays 1). Its `musicNotes.size` accepts 4…1024 logical canvas units
(default 48, up to Wupsy 0.11.1 at most 512; earlier readers reject larger values). The same range
applies to the size of single symbols. The renderer caps the drawn size at 48% of the smaller region
side without changing the saved value. Stage 2.1 adds an optional layer-level
`path` field. Omission preserves the original WSS-v1 spelling, and explicit null
is invalid. Stage 3.1
adds the optional layer-level `staff` object with required `enabled`, `spacing`,
`width`, `color` and `opacity` fields when present. Omission keeps the staff off.
Optional Booleans `staff.extendStart` and `staff.extendEnd` extend the lines of
an open path to the canvas edge
([contract](../effects/MUSIC-NOTES.md#staff-extension-to-the-canvas-edge));
older readers reject them.
Explicit null, unknown fields and invalid values are rejected even for hidden
layers and disabled staff. The object configures five static lines rendered behind the notes. It adds no
asset references and keeps format version 1.
Both open and closed Music Notes paths accept 2…16 anchors. Earlier
readers that require at least three anchors for a closed path reject a
closed two-anchor path. The path fields and encoding are otherwise unchanged.
The ordered `musicNotes.symbols` array accepts `quarter`, `eighth`, `double`
and `trebleClef`. Entries must be unique and at least one is required. The
clef is optional in the editor and earlier readers reject its ID.
The `musicNotes` configuration also accepts four optional numeric fields for
gentle motion. `hoverStrength` is 0…25 percent (default 12) and
`rotationStrength` is 0…200 percent (default 100). `hoverFrequency` and
`rotationFrequency` accept 0.05…1 Hz, defaulting to 0.23 and 0.13 respectively.
The existing Boolean switches are unchanged. Invalid values and explicit nulls
are rejected. Older strict readers reject manifests containing these overrides.
Optional layer-level `placement` values are `animatedPath` (default),
`freeSingle` and `anchoredSingle`. The latter two can store separate styles in
`freeSymbol` and `anchoredSymbol` (`symbol`, `size`, `color`, `opacity`).
`freePosition` stores a pair of Canvas coordinates, `anchorPosition` a percent
along the stored path and `alignToPath` optional tangent alignment. These fields
do not change the default rendering when omitted. Free symbols use the saved
size without the region cap. The single modes render without staff lines.
Each single-symbol style also supports optional `rotationMode` (`none`,
`rocking` or `continuous`), `spinPeriod` (5…300 seconds, default 60), and
`spinDirection` (`clockwise` or `counterclockwise`, default `clockwise`). Optional
`spinAxis` accepts `imagePlane` (default) or `vertical` and applies only to
continuous rotation.
Without `rotationMode`, the existing `musicNotes.rotation` Boolean determines
whether the symbol rocks. Invalid values, unknown keys and nulls are rejected.
An optional Music Notes `depth` object accepts `enabled`, a target image
UUID in `target`, the initial side in `start`, and up to eight `changes` of
`position` and `side`. Positions are percentages strictly increasing within
(0, 100), and sides are `inFront` or `behind`. Image layers can carry the
optional scene-unique UUID `depthID`. Missing or unavailable targets fall
back to the ordinary layer order and preserve settings. Unknown fields and
explicit nulls are rejected.
Optional Boolean `depth.includesStaff` uses the same depth sections for the
five staff lines. Omission or false preserves note-only depth routing.
Optional layer-level `perspective` contains Boolean `enabled` and numeric
`start` and `end` (10…200 percent). It defaults to off, with 100 and 30 as
the Inspector's starting values. It applies only to animated notes and
staff on active open paths. Inactive settings remain stored.
See the [Music Notes contract](../effects/MUSIC-NOTES.md) for fields, bounds,
playback status and older-reader compatibility.

### Music Notes surface

The optional layer key `surface` applies to all symbols in every placement. Omission preserves the original
representation. A present object requires all five fields shown below. Unknown keys, nulls, invalid types
and unknown enum cases are rejected.

```json
{
  "surface": {
    "image": {
      "asset": "assets/stone.png", "encoding": "image", "width": 1024, "height": 1024,
      "uvScale": [1, 1], "filter": "linear", "edge": "clamp", "mipmapped": true
    },
    "enabled": true, "mode": "modulate", "intensity": 1, "mapping": "fill"
  }
}
```

Two optional numbers place the image on the symbol: `scale` (0.25…4, default 1) and `rotation`
(−180…180°, counterclockwise, default 0). The editor writes them only when they differ from the default.
Wupsy 0.11.1 and earlier reject a surface that contains either.

The example shows the initial settings. `intensity` is finite in 0…1. Mapping is `fill` or `stretch`.
See [surface rendering](../effects/MUSIC-NOTES.md#surface-rendering) for the six mode values.
The image uses the fixed sampling and encoding fields shown above. A safe project path must resolve to
one complete upright 8-bit PNG or JPEG matching the extension and declared dimensions. The standard
image limits apply. Conflicting definitions of the same asset are invalid.

Two optional strings describe the image. `displayName` contains the original basename including extension
even after normalization, or the localized catalog name at import. It must contain non-whitespace text,
fit in 1024 UTF-8 bytes and exclude path separators, control characters and the names `.` and `..`.
`textureID` requires a display name and accepts 1…64 ASCII letters, digits, hyphens or underscores.
Known IDs select the current translation. Unknown IDs round-trip with the saved fallback. With neither
field, the inspector uses the project filename or a generic label for generated names. No migration
or catalog lookup is needed to recover pixels.

The editor imports both catalog and custom images as immutable project generations. The image reference
and labels change in one undoable edit after validation. Replacement preserves all other surface settings.
Duplicates initially share the reference. Replacing one creates a new generation and leaves the other
and undo history intact. Save, Save As and backup include even disabled references.

WSS stays at version 1. The previous strict layer allowlist rejects any `surface`, including disabled or
zero-intensity configurations. Readers that only know the original five fields may reject the optional
labels. Removing all surfaces removes this particular compatibility barrier.

### Music Notes relief

The optional layer key `relief` [raises the edges](../effects/MUSIC-NOTES.md#raised-notes) of all symbols
in every placement. Without it notes are flat and the scene keeps its bytes. All fields except `shadow`,
`outline` and `pattern` are required, and every field of a present object is. Unknown keys, nulls, invalid types and
values outside the bounds are rejected, also when disabled or hidden.

```json
{
  "relief": {
    "enabled": true, "profile": "round", "width": 0.11, "height": 0.9, "clef": "separated",
    "metallic": 1, "gloss": 0.82,
    "light": { "direction": 125, "intensity": 1, "reflection": 1 },
    "shadow": { "enabled": true, "distance": 0.03, "softness": 0.03, "opacity": 0.55 },
    "outline": { "enabled": true, "width": 0.01 },
    "pattern": {
      "enabled": true, "kind": "hammered", "form": "engraved",
      "strength": 0.7, "size": 0.05, "direction": 0
    }
  }
}
```

| Field | Bounds |
|---|---|
| `profile` | `round`, `bevel`, `rim` |
| `width` | 0.005…0.15 of the note height |
| `height` | 0…2, 1 is a half-round edge |
| `clef` | `separated`, `joined` |
| `metallic`, `gloss` | 0…1 |
| `light.direction` | 0…360°, counterclockwise from right |
| `light.intensity`, `light.reflection` | 0…2 |
| `shadow.distance` | 0…0.08 of the note height, away from the light |
| `shadow.softness` | 0.002…0.05 of the note height |
| `shadow.opacity` | 0…1 |
| `outline.width` | 0…0.03 of the note height, added on every side |
| `pattern.kind` | `grooves`, `weave`, `hammered`, `diamonds`, `image`, `custom` |
| `pattern.form` | `raised`, `engraved` |
| `pattern.strength` | 0…1.5 |
| `pattern.size` | 0.015…0.15 of the note height, one repetition |
| `pattern.direction` | −90…90°, counterclockwise, 0 is horizontal for grooves |

The kind `image` uses the brightness of the layer's [surface](#music-notes-surface) image. Without an
enabled surface the face stays smooth. The kind ignores `size` and `direction`, which are kept.

The kind `custom` uses the optional object `pattern.picture`, whose own values replace `form`, `strength`,
`size` and `direction` of the pattern. Without it the face stays smooth. It is kept and validated for
every kind.

```json
{
  "picture": {
    "image": {
      "asset": "assets/pattern.png", "encoding": "image", "width": 1024, "height": 1024,
      "uvScale": [1, 1], "filter": "linear", "edge": "clamp", "mipmapped": true
    },
    "displayName": "Pattern.png",
    "form": "raised", "strength": 0.7, "size": 0.4, "direction": 0
  }
}
```

| Field | Bounds |
|---|---|
| `image`, `displayName`, `textureID` | as for the [surface](#music-notes-surface); both labels are optional |
| `form`, `strength` | as for the pattern |
| `size` | 0.1…2, height of the upright image as a share of the note height |
| `direction` | −180…180°, counterclockwise |

The picture is the only asset of `relief` and belongs to the scene resources and the shared image budget
like a surface image. WSS stays at version 1. Wupsy 0.11.1 and earlier reject any scene with
`relief`, even a disabled one, and any note size above 512. Removing the key and keeping sizes up to 512
removes this barrier.

### Music Notes gradient

The optional layer key `gradient` replaces the note color of every placement by a [color
gradient](../effects/MUSIC-NOTES.md#color-gradient) over each note. Without it notes have their single color and the
scene keeps its bytes. All fields of a present object are required. Unknown keys, nulls, invalid types and values
outside the bounds are rejected, also when disabled or hidden. Text uses the same object.

```json
{
  "gradient": {
    "enabled": true, "kind": "linear", "angle": 270, "position": 0.5,
    "start": { "red": 1, "green": 0.78, "blue": 0.2 },
    "end": { "red": 0.85, "green": 0.1, "blue": 0.45 }
  }
}
```

| Field | Bounds |
|---|---|
| `kind` | `linear`, `radial`, `mirrored` |
| `start`, `end` | color channels 0…1 |
| `angle` | 0…360°, where `end` lies, counterclockwise from right; unused but kept for `radial` |
| `position` | 0…1, share of the way at which both colors mix in equal parts |

WSS stays at version 1. Wupsy 0.11.1 and earlier, and development builds before this key, reject any scene with it,
even a disabled one. Removing the key removes this barrier.

## Text

A layer with `type: "text"` ([contract](../effects/TEXT.md)). Format version 1 stays; Wupsy 0.11.1 and earlier
reject the type. Unknown fields, explicit null and values out of range are rejected. Keys without a default are
required; the optional ones are marked.

| Key | Content |
|---|---|
| `region` | Rectangle as for Music Notes. Still text stands in its middle |
| `rotation` | Optional, −180…180, default 0: degrees, counterclockwise, used by `block` only. 0 is not written |
| `text` | `string` (line feed separates lines), `font` (`postScriptName`, `family`, `style`), `size` 4…1024, `color`, `opacity`, `alignment` (`left`, `center`, `right`), `lineSpacing` 0.5…3, `tracking` -0.2…1, `ligatures` |
| `motion` | `arrangement` (`block`, `copies`, `characters`, `path`), `count` 0…128, `direction`, `speed`, `seed`, `position` 0…100, `letters` (`bent`, `rigid`), optional `hover`, `rocking` and `spin` with the ranges of Music Notes |
| `path`, `perspective` | Optional, as for Music Notes |
| `pathLink` | Optional, only with the arrangement `path`: see [Path groups](#path-groups) |
| `surface`, `surfaceArea` | Optional image as for Music Notes; `character` or `text` |
| `gradient`, `gradientArea` | Optional: `enabled`, `kind` (`linear`, `radial`, `mirrored`), `start`, `end`, `angle` 0…360, `position` 0…1; `character` or `text` |
| `relief` | Optional, as for Music Notes, with `patternArea` and an optional `width` 0.003…0.15 of the font size. Without `width` the edge follows the font |

Fonts whose name starts with a dot are rejected. The memory for text fields is no part of the format: a scene over the
budget loads and is drawn with coarser fields.

## Path groups

Music Notes, Slime, Particles and [text](#text) layers may carry the optional layer key
`pathLink`, a UUID string beside `type` and `name`. The editor and the user guides
call this a path link. Layers with the same UUID
form a path group that shares one path geometry. The UUID has meaning only
inside its scene; it is no general layer identifier and no path object of its
own: every member keeps its complete `path` and movement rectangle as before.
The key is written only for a member, so scenes without groups keep their
encoded bytes. WSS remains version 1.

A member needs path data: a Music Notes `path`, a Slime `path` with its
`region`, a Particles `source` of type `bezier`, or a text `path` with the
`motion.arrangement` `path`; in the other arrangements a text keeps its `path` but shares
none. Every member of a group must
store exactly the same anchors (positions and both grips, same count and order),
the same `closed` value and the same movement rectangle (`x`, `y`, `width`,
`height`; for Particles the `region` of the source). `direction`, `enabled`,
`perspective`, `depth`, single-symbol positions, the `position` and `letters` of text and all other settings stay
individual. A group with a Slime member stays open, as Slime paths are always
open. Hidden and inactive members (Linear Music Notes, Slime in a falling mode)
are checked the same way. One member alone is valid and has no effect; the
editor removes the key of a member left alone in the same change that leaves it
alone, but keeps a stored single member when loading.

Invalid, and never aligned or repaired on load: an explicit null, a value that
is not a UUID string, the key on any other layer type, a member without path
data, with another Particles source or another text arrangement, a closed path in a group with Slime,
and any difference in the shared geometry. The usual checks of each effect
apply to every member unchanged.

Wupsy versions up to 0.10.0 reject a scene that contains `pathLink` as a whole
under strict field validation, versions up to 0.11.1 any scene with a text layer; there is
no conversion for older versions.
Backups store the scene bytes unchanged and check groups on restore like on
load. The path clipboard never carries a group.

## Bubbles

Additive native `bubbles` layer with strict fields and a seed. Its only asset is the optional
scalar `mask` of the source `mask`; see the [Bubbles contract](../effects/BUBBLES.md). WSS remains version 1; older Wupsy versions reject a
file that contains one.

## Slime

See the [Slime contract](../effects/SLIME.md) for layer parameters,
strict validation, coordinates, budgets, and older-reader behavior.
The surface flow end behavior `flowEnd: "drain"` and its optional `drainIntake`
(1…8 slime widths, default 2, written only when it differs) are additive. WSS
remains version 1 and existing projects need no migration. Wupsy 0.9.1 and
earlier reject a project that uses `drain` as a whole, under strict field
validation. Drain is an end behavior of the existing Slime effect, not a new effect.
A painted `slimePuddle` may carry the additive keys `drainMask` and `drain` (the
mask based [puddle drain](../effects/SLIME.md#puddle-drain)); without a drain
mask nothing of it is written. WSS remains version 1, existing projects need no
migration, and Wupsy 0.9.1 and earlier reject such a layer under strict field
validation.

Drop sources can name a puddle as their target (the [target puddle](../effects/SLIME.md#target-puddle)):
a `slimePuddle` layer may carry an optional scene-unique UUID `puddleID`, and a
direct drop or hanging filament `slime` object the optional `targetPuddle` with
that UUID and `targetPerspective` (written only as `false`, only with a target).
This follows the `depthID` pattern: the link is the permanent ID, never a name or a
position, and a missing target takes no effect. Nothing of it is written when
unused. WSS remains version 1, existing projects need no migration, and Wupsy
versions before the 0.10.0 development version reject such layers under strict
field validation, so a wallpaper that uses them needs this version or later.
