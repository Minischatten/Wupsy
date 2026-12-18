# Wupsy path clipboard format, versions 1 and 2

A Bézier path shape as plain JSON text on the clipboard. In the Wupsy editor,
**Copy Path** writes it and **Paste Path** reads it. Any other tool can write it
too: put the text on the clipboard and paste. The version of this format has
nothing to do with the version of the [WSS scene format](../../WSS-SCENE-FORMAT.md).

**Copy Path** writes one pasteboard item with two representations. Plain text
remains version 1. The type `com.wirdschonsoftware.wupsy.path-v2` holds UTF-8
version 2 JSON. Wupsy also accepts either version as plain text from other tools.
A text-only round trip through another app may discard the second representation.
Version 1 transfers geometry only. Neither version carries style, seed or motion settings.

## Version 2 additions

Use the version 1 structure below with `version` set to 2. Replace `frame` with
`{"x": -12.5, "y": 45.25, "width": 600, "height": 300}` (example values).
All four numbers are required. The origin is the bottom left of the frame in
scene pixels from the bottom left of the scene. Both origin components must be
finite and within ±1,000,000. Frame values use the scene model's Float precision.
The optional top-level `canvas` object, for example
`{"width": 1920, "height": 1080}`, must contain precisely two positive integer
dimensions. Wupsy includes it to flag different scene resolutions. All other
fields, geometry checks and byte limits are shared. Unknown fields and nulls are rejected.

**Paste at Original Position** uses the dedicated representation when present,
otherwise v2 text. It replaces the frame and uses the fractions unchanged.
Missing origins and invalid data never trigger automatic fitting. Different known
canvas sizes or a partially or fully off-canvas curve prompt for confirmation.
The coordinates remain absolute even outside the destination. The check concerns
the curve itself, excluding symbol extent and glow. Free single notes cannot use
this action. The existing **Paste Path** action fits either text version into
the destination frame and ignores the original location.

### Optional version 2 settings

Two independent top-level objects are allowed. Older geometry-only v2 data remains valid.
Readers predating these fields may reject extended v2. The plain v1 representation stays unchanged.
The size limit applies to each entire representation. All fields below are required within
their object except `includesStaff`. Unknown fields and nulls are invalid, including in
unselected settings. Values use scene model precision.

- `perspective` example `{"enabled":true,"start":155,"end":48}`. Boolean `enabled` and
  finite numeric percentages `start` and `end` in 10…200 inclusive. The first and last
  anchors define the endpoints regardless of motion direction. Closed paths store
  the settings without applying them.
- `depth` example `{"enabled":false,"target":"877BBA29-5C5E-5DD5-B635-5CF281649B66","start":"behind","changes":[{"position":42.5,"side":"inFront"}],"includesStaff":true}`.
  Boolean `enabled`, image UUID string `target`, initial side `start` and array `changes`
  with zero to eight entries. Each entry contains a finite numeric `position` strictly
  between 0 and 100 and a `side`. Positions increase strictly in geometric arc length
  percent. Both side fields accept only `behind` or `inFront`.
- Music Notes writes the optional boolean `includesStaff` even when false. Its presence
  replaces the Music Notes destination's staff choice. Absence preserves that choice.
  Particles and Slime omit it on copy and discard it on transfer with a notice.

**Paste with Settings…** starts with proportional fit and neither group selected.
Original placement requires v2. The direct paste actions never apply either group.
Missing groups are unavailable. Disabled groups retain all values, including the image
binding. Animated Music Notes, Bézier Particles and Slime surface flow accept both groups.
Single symbols cannot import these groups. Free single symbols cannot use this dialog.
Geometry and selected groups, including any new image ID, pass full scene validation
together and form one undo operation. No automatic adjustment of other settings occurs.

Neither version carries a [path group](../../WSS-SCENE-FORMAT.md#path-groups): a path copied
from a linked layer is an ordinary path, and pasting never creates, extends or removes a
group. Pasting into a linked layer writes the geometry to every member of its group and
validates them together; the selected groups and the pasted direction stay with the
target layer. A refusal changes no member.

The UUID is a hint, never proof of origin. Only the copying editor can automatically
resolve it, with the same wallpaper, pasteboard generation and data, editor layer ID,
unchanged image asset and unique matching visible source-over image. Text, duplicates,
other editors and lost identity require explicit selection of an eligible image,
even for disabled depth. The destination uses its own image UUID, allocating one if needed.
A changed clipboard, selection or working revision invalidates the open dialog.

## Version 1

## Structure

```text
{
  "type": "wupsy.path",
  "version": 1,
  "frame": { "width": <number>, "height": <number> },
  "closed": <true | false>,
  "direction": "forward" | "reverse",
  "anchors": [
    { "position": [x, y], "incoming": [x, y], "outgoing": [x, y] },
    ...
  ]
}
```

All fields are required. There are no optional fields, `null` is not allowed, and
unknown fields are rejected.

| Field | Type | Meaning |
|---|---|---|
| `type` | string | Always `wupsy.path`. |
| `version` | integer | Always `1`. |
| `frame.width`, `frame.height` | number | Size of the movement rectangle in scene pixels. It gives the coordinates their proportions. |
| `closed` | boolean | `true`: the curve runs from the last anchor back to the first. |
| `direction` | string | `forward` moves from the first anchor to the last, `reverse` the other way round. |
| `anchors` | array | The anchors in curve order. |
| `anchors[].position` | `[x, y]` | The anchor point. The curve passes through it. |
| `anchors[].incoming` | `[x, y]` | Bézier control point of the segment that ends here. |
| `anchors[].outgoing` | `[x, y]` | Bézier control point of the segment that starts here. |

## Coordinates

- Every point is a pair of **fractions of the frame**, each from `0` to `1`.
- The origin is the **bottom left** corner. `x` grows to the right, `y` grows
  **upwards**.
- A point `[x, y]` lies `x × frame.width` pixels right of and `y × frame.height`
  pixels above the origin. To convert from pixel coordinates with the origin at
  the top left, use `x = px / width` and `y = 1 - py / height`.
- Grips are absolute points like anchors, not offsets from their anchor.

## Segments, corners and smooth points

The segment from anchor A to the next anchor B is the cubic Bézier curve with the
control points `A.position`, `A.outgoing`, `B.incoming`, `B.position`.

- A grip equal to its anchor position is retracted. With both retracted the point
  is a corner, and a segment with two retracted grips is a straight line.
- For a smooth point, place `incoming`, `position` and `outgoing` on one line,
  with the anchor between the grips.
- In an open path, the `incoming` of the first anchor and the `outgoing` of the
  last one do not affect the curve. Set them to the anchor position. In a closed
  path they shape the closing segment from the last anchor to the first.
- A closed path does not repeat the first anchor at the end.

## Limits and validation

Pasted text is untrusted. It is rejected as a whole, and the wallpaper stays
unchanged, if any rule fails.

| Rule | Limit |
|---|---|
| Size of the text | at most 65,536 bytes (UTF-8) |
| JSON | valid JSON object, with no text around it |
| `type`, `version` | exactly `wupsy.path` and `1` |
| `frame.width`, `frame.height` | each 1 to 8192, product at most 33,554,432 |
| Number of anchors | 2 to 16 |
| Every coordinate | finite, 0 to 1 inclusive |
| Neighboring anchors | at least 0.01 pixels apart, also across the closure of a closed path |
| Curve complexity | very long curves with sharp turns or reversals can exceed the sampling accuracy of the path table (finest table: 4097 entries for open paths) and are rejected; a movement rectangle outside the limits is reported as such |

The geometry is checked twice: in the frame of the text and again in the movement
rectangle of the target layer. The usual checks of the scene apply as well.

## Placement with Paste Path

The path is pasted into the **movement rectangle of the selected layer**. That
rectangle keeps its position and size, exactly as when a path template is chosen.

- The frame of the text is scaled **evenly** to the largest size that fits into
  the rectangle, and centered. The shape is never distorted.
- If both have the same proportions, the frame fills the rectangle and the stored
  fractions are taken unchanged.
- Otherwise a margin remains at two sides. Move, scale or rotate the result with
  the usual path tools.

So only the proportions of `frame` matter for the shape; its absolute size does
not change the size of the pasted path. It does matter for the limits above.

## What the target layer keeps

Proportional pasting replaces the curve, `closed` and `direction`. Everything else of the layer
stays: movement rectangle, colors, note size, speed, Slime settings, particle and band settings, perspective,
depth target, depth sides and the position of a single anchored symbol.

Depth change points and the symbol position are percentages of the path length
and keep their numbers, so on a differently shaped path they lie at other places.
A depth target is never carried over from another wallpaper.

A Music Notes layer in linear motion switches to path motion when a path is
pasted.

## Music Notes, Slime and Particles

| | Music Notes | Slime surface flow | Particles with a Bézier source |
|---|---|---|---|
| Open paths | yes | yes | yes |
| Closed paths | yes | rejected | yes |
| `direction` | used for moving notes | used for the flow | used for along-path motion |
| Extra check | – | a longer path can require a longer emission interval, in which case pasting reports the limit | – |

No setting is changed automatically to make a path fit.

## Examples

Each block can be copied as it is and pasted in Wupsy. The automated tests paste
every one of them.

### A straight line

```json
{
  "type": "wupsy.path",
  "version": 1,
  "frame": {"width": 600, "height": 200},
  "closed": false,
  "direction": "forward",
  "anchors": [
    {"position": [0.1, 0.5], "incoming": [0.1, 0.5], "outgoing": [0.1, 0.5]},
    {"position": [0.9, 0.5], "incoming": [0.9, 0.5], "outgoing": [0.9, 0.5]}
  ]
}
```

### A curved open path

A wave through three smooth anchors.

```json
{
  "type": "wupsy.path",
  "version": 1,
  "frame": {"width": 640, "height": 360},
  "closed": false,
  "direction": "forward",
  "anchors": [
    {"position": [0.05, 0.5], "incoming": [0.05, 0.5], "outgoing": [0.2, 0.9]},
    {"position": [0.5, 0.5], "incoming": [0.35, 0.8], "outgoing": [0.65, 0.2]},
    {"position": [0.95, 0.5], "incoming": [0.8, 0.1], "outgoing": [0.95, 0.5]}
  ]
}
```

### Sharp corners

A zigzag of straight segments: all grips are retracted.

```json
{
  "type": "wupsy.path",
  "version": 1,
  "frame": {"width": 600, "height": 300},
  "closed": false,
  "direction": "forward",
  "anchors": [
    {"position": [0.05, 0.2], "incoming": [0.05, 0.2], "outgoing": [0.05, 0.2]},
    {"position": [0.3, 0.8], "incoming": [0.3, 0.8], "outgoing": [0.3, 0.8]},
    {"position": [0.55, 0.2], "incoming": [0.55, 0.2], "outgoing": [0.55, 0.2]},
    {"position": [0.8, 0.8], "incoming": [0.8, 0.8], "outgoing": [0.8, 0.8]},
    {"position": [0.95, 0.4], "incoming": [0.95, 0.4], "outgoing": [0.95, 0.4]}
  ]
}
```

### A closed path

A circle of four anchors in a square frame. Music Notes and Bézier Particles.

```json
{
  "type": "wupsy.path",
  "version": 1,
  "frame": {"width": 400, "height": 400},
  "closed": true,
  "direction": "forward",
  "anchors": [
    {"position": [0.9, 0.5], "incoming": [0.9, 0.279086], "outgoing": [0.9, 0.720914]},
    {"position": [0.5, 0.9], "incoming": [0.720914, 0.9], "outgoing": [0.279086, 0.9]},
    {"position": [0.1, 0.5], "incoming": [0.1, 0.720914], "outgoing": [0.1, 0.279086]},
    {"position": [0.5, 0.1], "incoming": [0.279086, 0.1], "outgoing": [0.720914, 0.1]}
  ]
}
```

### A frame that is far from square

A flat arc, six times as wide as high, running from right to left.

```json
{
  "type": "wupsy.path",
  "version": 1,
  "frame": {"width": 900, "height": 150},
  "closed": false,
  "direction": "reverse",
  "anchors": [
    {"position": [0.03, 0.1], "incoming": [0.03, 0.1], "outgoing": [0.2, 0.9]},
    {"position": [0.5, 0.9], "incoming": [0.35, 0.9], "outgoing": [0.65, 0.9]},
    {"position": [0.97, 0.1], "incoming": [0.8, 0.9], "outgoing": [0.97, 0.1]}
  ]
}
```
