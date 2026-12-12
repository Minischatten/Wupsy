# Wupsy path clipboard format, version 1

A Bézier path shape as plain JSON text on the clipboard. In the Wupsy editor,
**Copy Path** writes it and **Paste Path** reads it. Any other tool can write it
too: put the text on the clipboard and paste. The version of this format has
nothing to do with the version of the [WSS scene format](../../WSS-SCENE-FORMAT.md).

It carries the **shape only**: anchors, curve grips, open or closed, direction and
the proportions of the movement rectangle. It carries no position on the
wallpaper and no effect setting.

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
| Curve complexity | very long curves with sharp turns or reversals can exceed the sampling budget of the renderer and are rejected |

The geometry is checked twice: in the frame of the text and again in the movement
rectangle of the target layer. The usual checks of the scene apply as well.

## Placement when pasting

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

Pasting replaces the curve, `closed` and `direction`. Everything else of the layer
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

A circle of four anchors in a square frame. Music Notes only.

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
