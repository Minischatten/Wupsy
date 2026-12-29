# Slime in Wupsy

[Deutsch](SCHLEIM.md)

With Slime you can hang gooey filaments from a ceiling, let drops fall, send slime crawling along a surface and have it land in a puddle. Use the Edit Canvas to arrange your scene. In **Live Preview**, you can see the motion, the hits on puddles and how the layers overlap.

> **A note on compatibility.** Slime and Slime Puddle are available from Wupsy 0.9.0. Older versions can’t open scenes that contain these layers.

## The building blocks at a glance

| What you want to see | What to use |
| --- | --- |
| A filament grows, breaks off and pulls back | A **Slime** layer in **Hanging Thread** mode |
| Single drops let go without long filaments | A **Slime** layer in **Direct Drop** mode |
| Slime runs along an edge, a pipe or an arm | A **Slime** layer in **Surface Flow** mode |
| A pool on the floor that takes in drops | A **Slime Puddle** layer |

A Slime layer is one source in one of the three modes. For several spots or different modes, add several layers. The Slime Puddle is a layer of its own and works without any drops.

## Add Slime and put it in place

1. Open your wallpaper in the Wupsy editor. If you’re starting with an image from the library, choose **Edit Wallpaper…**.
2. Click **+** next to **Layers / Effects** and choose **Slime**. Select the layer in the list to see its settings in the inspector. A new Slime layer starts as a **Hanging Thread**, in the horizontal center and about three quarters of the way up.
3. On the **Edit Canvas**, drag the **anchor** to where the slime should come out. The anchor is the small blob of material where filaments or drops form. Use the round handle to line it up with a sloped surface, and the corner handles to resize it (hold Shift to change the two directions separately).
4. If you don’t see any handles, double-click the layer on the canvas.
5. Watch the motion in **Live Preview** and save the scene with **⌘S**.

For exact values, use **Anchor X (px)** and **Anchor Y (px)**. X increases to the right and Y upward. **Horizontal Size (px)** and **Vertical Size (px)** set the size of the anchor (4 to 128, default 64; layers added earlier keep their size). The vertical size also affects falling speed: a taller anchor makes drops fall faster.

Rotating the anchor doesn’t change where the drop falls. Use **Scene fall direction (°)** for that: `180` is down, `90` right and `270` left.

### Scene size and pixel values

All values in **px** are scene pixels, meaning pixels of your wallpaper rather than of your screen. The same drop size looks much smaller on a 5K image than on a Full HD image, so check sizes in the enlarged Live Preview. Filament width and drop size have fixed maximums. On very large images, slime therefore stays a fairly fine detail.

### Material, color and other layers

| Setting | What it does | Range and default |
| --- | --- | --- |
| **Material color** | Color of the slime body | Dark green by default |
| **Reflection color** | Color of the highlights | Very pale green by default |
| **Opacity (0–1)** | `0` is invisible, `1` is full opacity | Default `1` |
| **Gloss (Factor)** | Strength of the highlights. At `0`, the reflection color has no effect | `0` to `2`, default `1` |
| **Refraction** | Distorts what is behind the slime, like a transparent liquid | Off by default |
| **Strength (%)** | How strongly the picture behind bends. Only available while Refraction is on; the value is kept when you switch it off | `0` to `100`, default `50` |

Even at opacity `1`, the background shows through very slightly. The highlights are part of the material. They don’t mirror your background image. Pick a reflection color that suits the lighting in your picture. Right-click a color field to copy and paste colors or HEX values, also between scenes ([details](EDITOR.md#copying-and-pasting-colors)).

#### Refraction

With **Refraction** on, the slime bends whatever lies behind it, following its own surface: a drop works like a small lens, a puddle bends the picture more where its surface is curved, and waves of a puddle make the picture ripple. The bending fades out towards the contour, so there is no visible edge, and nothing outside the slime changes. The picture itself is never altered.

- It works for all modes and for the Slime Puddle, but not for splashes, which stay undistorted.
- It only bends what lies **behind** the slime in the layer list. Layers above it stay sharp. With depth changes, a part of a flow behind an image bends what is behind that image, a part in front also bends the image.
- The effect is most visible with see-through slime in front of a structured background, such as lines, patterns or text. On a plain single-colour area there is nothing to bend.
- Color, opacity and gloss still apply: the material color tints the bent picture, opacity decides how much of it shows through, and the highlights sit on top.
- It needs a see-through material. At opacity `1` the body is nearly opaque, so very little shows; try an opacity of `0.4` to `0.7`.
- `100 %` bends by up to 30 scene pixels, `50 %` by half of that. A thin thread bends proportionally less, so it never shows a distant part of the picture. The distortion looks the same at every render resolution and preview size.
- With Refraction off, or at `0 %`, Wupsy renders exactly as before and needs no extra memory or time.
- Active Refraction needs extra graphics memory for intermediate buffers. Further refracting layers add graphics work but share the same buffers, so memory use does not grow with the number of layers. Especially on large screens, switch it on only for the layers that need it.

The layer list decides what is in front: **upper layers appear in front of lower layers.** Higher up the list means further to the front. Drag layers in the list to reorder them, or select a row and press **⌥↑** or **⌥↓**. To make slime come out from behind a beam, you need the beam as a separate image layer with a transparent surrounding (**Add Image…**), placed above the Slime layer in the list.

## Hanging Thread

One cycle goes like this: a filament with a drop at its tip grows from the anchor. It gets longer and thinner, the drop breaks off and falls, and the rest of the filament pulls back into the anchor. This suits ceilings, mouths, pipe ends or branches where something thick should dangle.

| Setting | What it does | Range and default |
| --- | --- | --- |
| **Filament Width (px)** | Thickness of the filament at the anchor | `9` to `36`, default `18` |
| **Maximum Filament Length (px)** | The longest the filament gets before it breaks | `24` to `300`, default `97` |
| **Drop Size (px)** | Width of the drop when it breaks off | `9.5` to `38`, default `19` |
| **Fall Distance from Anchor (px)** | Distance from the center of the anchor to where the drop has completely faded | From `24`, default `258` |
| **Scene fall direction (°)** | Direction of the filament and the fall | `0` to `360`, default `180` |
| **Cycle Speed (Factor)** | Pace of growing and pulling back. At `0`, the anchor rests | `0` to `3`, default `1` |

The drop fades softly just before the end of the fall distance. If you don’t want to see it fade, set the distance so that it ends behind an object, in a puddle or outside the picture. If the fall distance is too short for the filament, Wupsy shortens the filament. How far you can raise the distance depends on the image size and fall direction. At least `450` is always possible.

### Show or hide the anchor

**Show Anchor** (on by default) controls whether the blob of material at the origin is drawn. Turn it off when the slime should come out of an unseen ceiling, out of a structure in the image or from behind an object. The switch is only available for Hanging Thread.

- The filament still starts at the same spot and ends in a rounded top, about half a filament width above the anchor. To keep that rounding out of sight, place the anchor a little beyond the edge, for example just above the top of the image or behind an image layer in front.
- Between cycles there is then nothing to see, not even on the Edit Canvas. The selection frame and handles still work.
- The anchor’s position and size stay in effect, as do timing and hits on puddles.

## Direct Drop

A drop swells at the anchor, lets go and falls. No long filament forms and nothing pulls back. This suits wet surfaces, leaks and anywhere that should drip more often and more lightly.

**Drop Size**, **Fall Distance**, fall direction and **Cycle Speed** work as for Hanging Thread. **Filament Width**, **Maximum Filament Length** and **Show Anchor** are hidden. Their values are kept for when you switch back. A Direct Drop can fall at shorter intervals than a Hanging Thread.

## Timing and variation

### When a new filament or drop starts

Under **Timing**, choose:

- **Automatic Cycle** (default): one run follows the next. At cycle speed `1`, a run lasts at least 7 seconds for Hanging Thread and 2.4 seconds for Direct Drop. Long fall distances extend it. **Extra Wait, max. (s)** (`0` to `3600`) adds a changing pause after each cycle, from zero up to that value.
- **Emission Interval**: **Interval (s)** (`0.1` to `3600`, default `7`) sets how often something new starts. Earlier drops may still be falling. **Interval Variation (±%)** (`0` to `50`) makes the gaps irregular.

With Emission Interval, the inspector shows the shortest interval possible with your current settings. It depends on things such as the mode, cycle speed, fall distance and number of drip sources. While variation is on, it also shows the actual spacing. Right after the scene starts, nothing may be falling yet with Emission Interval.

With Automatic Cycle, cycle speed changes everything, including the fall. With Emission Interval, it changes only growing and pulling back; the fall keeps its pace.

#### Emission interval and dependent settings

Some values only work together with a longer interval, for example a lower cycle speed, a larger interval variation, a longer fall distance, more drip sources or, for Surface Flow, a lower flow speed. If you confirm such a value in a number field, Wupsy opens a dialog. It shows your value and the interval it would need, each with the old and the new value. **Apply Both Changes** applies both as one step for **Undo**, **Cancel** (also **Return** and **Escape**) changes nothing. Wupsy raises the interval only as far as needed and never changes anything else.

Wupsy shows no dialog when no single interval fits: when you enter a too short interval yourself, when other Slime layers already use the drop limits, or when the interval would have to exceed 3600 s. The field then returns to its previous value, and a red line directly below the field that refused your entry names the value you typed and the reason, and says that the previous value was restored. If the shared drop or flow budget of the scene is the reason, the line names the layer you edited and the budget, and tells you to increase an interval or lower the drip sources on this or another layer; it never blames one other layer alone. It stays until your next successful change; the inspector scrolls just far enough to show it. The grey line **Currently allowed minimum interval** stays below the interval field. Nothing changes. The same applies to the **Mode** and **Timing** menus: if the chosen option only works with a longer interval, Wupsy shows the dialog with the old and the new choice; if no interval helps, the previous choice stays and a red line directly below the menu names the reason. Other menus, such as the drip source region, and dragging on the canvas do not offer this dialog yet; they refuse as before.

### Size, offset and random pattern

- **Drop Size Variation (±%)** (`0` to `50`) gives each drop its own size around Drop Size. The inspector shows the actual range. Timing stays practically the same.
- **Cycle Offset** (`0` to `99 %`) shifts one layer’s run against the others. At `50 %` it is half a cycle ahead. New Slime layers get different values automatically.
- **Seed** is the starting number for the random pattern (`0` to `4294967295`). A new Slime layer gets a random seed. The same settings with the same seed always give the same sequence. For a different pattern, click the dice next to the field or enter another number ([Seed and dice](EDITOR.md#seed-and-dice)). The field only appears when something varies or the spawn region is a rectangle.

## Drip sources: point or rectangle

For Hanging Thread and Direct Drop, **Spawn Region** offers:

- **Point** (default): everything starts at the anchor.
- **Rectangle**: each filament or drop starts at a different spot inside the area, with its own anchor that fades in and out. Good for a damp ceiling, a ledge or a mouth.

For a rectangle, set **Region Width (px)** and **Region Height (px)** (`4` to `8192`, default `120 × 24`). The canvas shows the region as a dashed outline: drag it to move it, use the corner handles for width and height and the round handle to rotate it. The size of each anchor is then set only in the inspector. The fall distance counts from each starting spot.

### Number of Drip Sources

**Number of Drip Sources** (`1` to `4`, default `1`) runs several independent sequences inside one rectangle. Each drip source uses the configured timing with its own random values and its own offset. The emission interval therefore applies **to each drip source**: four sources produce something roughly four times as often.

The number limits how many filaments or drops can be forming or pulling back at once. Drops already falling don’t count, and not all sources have to be visible at any given moment. Filaments from different sources neither avoid each other nor merge. At cycle speed `0` and on the Edit Canvas, you see only one source.

More drip sources can require a longer emission interval. Wupsy tells you and only applies the change once it fits. Lower the number or increase the interval.

## Surface Flow

In **Surface Flow**, a segment of slime travels along a curve, the **path**. It wells up at the start, moves along the path at a steady pace and collects at the end. You draw the path so that it follows a surface in your picture. Wupsy doesn’t detect surfaces on its own.

### Create and place the path

1. Under **Mode**, choose **Surface Flow**. The first switch creates a horizontal line across the whole image.
2. Under **Path templates**, choose **Straight line** or **Open arc**, which is three quarters of a circle. A template replaces your current curve.
3. Outside path editing, adjust the **movement rectangle**: drag it to move it, and use its corners and edges to resize it. The curve moves and scales with it. The rectangle can’t be rotated; move the anchors instead.

Slime paths are always open. You can’t close or delete them.

### Draw or extend a path with the pen

- **Draw New Path:** **click** on the canvas for a corner, **click and drag** for a smooth point. Finish with **Return**, a **double-click** or **Finish**.
- **Extend Path:** click one of the two highlighted ends, then place new points. For a smooth transition, first drag once more on the chosen end. Your old sections keep their shape and depth change points stay in place. With perspective, the start and end sizes apply to the new ends.
- **⌫** takes back the last point, **Escape** cancels. Finishing is one step for **Undo** (⌘Z). A path has at most 16 points.

Slime paths stay open. A longer path may need a longer emission interval; the bar then says which, and your drawing is kept while you change it.

### Copy and paste a path

**Copy Path** and **Paste Path** carry a path shape between Slime surface flow, Music Notes and Particles Bézier layers, also between wallpapers. The path is fitted into your movement rectangle without distortion; all Slime settings stay. Slime does not support closed paths, and a much longer path may need a longer emission interval. Wupsy then pastes nothing and says why. More in the [Music Notes guide](MUSIC-NOTES.md#copy-and-paste-a-path). Use **Paste at Original Position** from the arrow beside **Paste Path** to copy the source frame position and size as well. **Paste with Settings…** lets you choose placement, perspective and depth changes separately.

### Link the path with other layers

A surface-flow path can be linked with Music Notes, text along a path and Particles Bézier layers or with other Slime layers. Link and unlink it from the context menu of the layer list. Shape changes then apply to every layer of the group, and all Slime settings stay with each layer. A group with Slime always stays open. If the layer switches to a dripping mode, its path stays stored and linked; the inspector then shows the group above the drip settings. If the shared path needs a longer emission interval, Wupsy changes no layer and says why. Everything else is in [Link paths](MUSIC-NOTES.md#link-paths).

### Transform the whole path

While the movement frame shows, drag inside it to move the path, drag a side or corner to resize it (**Shift** on a corner keeps the proportions) and drag the round handle to rotate it. **Transform Whole Path** in the inspector offers exact angles, 90° turns, mirroring, scaling and moving. Depth change points stay at their places on the curve. A much longer path may need a longer emission interval; Wupsy then refuses the change and says why.

### Edit anchors and grips

An **anchor** is a point the curve passes through. The **grips** on the selected anchor shape how the curve approaches and leaves that point.

1. Click **Edit Path**.
2. Double-click the curve to add an anchor. The shape stays the same at first.
3. Drag the anchor where you want it. Drag its grips until the bend matches the surface.
4. To delete an anchor, select it and press **⌫** or **⌦**. At least two anchors remain. **Escape** cancels a drag in progress.
5. To fix an awkward kink, select that anchor and click **Smooth Anchor**.
6. Click **Finish Path Editing**.

Use as few anchors as you can. A bend with two or three anchors and long grips usually flows more smoothly than many short pieces. **Path direction** (**Forward** or **Reverse**) decides at which end the material forms.

### Speed and shape

| Setting | What it does | Range and default |
| --- | --- | --- |
| **Flow Speed (px/s)** | Pace along the path. At `0`, one segment rests in the middle of the path | `0` or `1` to `600`, default `60` |
| **Flow Width (px)** | Thickness of the slime | `6` to `96`, default `24` |
| **Width Variation (±%)** | Gives each segment its own width | `0` to `50`, default `0` |
| **Segment Length (px)** | Length of one segment | `24` to `2000`, default `220` |
| **Head Bulge (%)** | How thick the tip is compared with the width | `100` to `200`, default `135` |
| **Tail Taper (%)** | How much the back end narrows. At `100`, it ends in a point | `0` to `100`, default `60` |
| **Irregularity (%)** | How uneven and organic the segment looks | `0` to `100`, default `25` |

**Material color**, **Reflection color**, **Opacity**, **Gloss** and **Cycle Offset** work as described above. Settings of the falling modes that don’t apply here are hidden and kept.

### Several segments at once

- **Automatic Cycle** shows one segment at a time, optionally with **Extra Wait, max. (s)**.
- **Emission Interval** starts a new segment after every interval. If the interval is shorter than the travel time, several segments are on their way. **Interval Variation** makes the rhythm irregular.

Where segments of **the same layer** meet, they merge visually into one surface. This is only how they are drawn: each segment keeps its own pace and lifetime, and the amount of material doesn’t add up. Different layers don’t merge; they simply overlap. Small kinks in the outline can occasionally show where segments join.

The shortest possible interval depends on path length, speed, segment length and perspective. If you can’t select **Emission Interval**, the interval field appears anyway. Increase the value and select it again.

### What happens at the end of the path

Under **End Behavior**, choose:

- **Shrink** (default): the collected material contracts and vanishes.
- **Drip**: the material forms a drop that lets go and falls. **Drop Size (px)**, **Scene fall direction (°)** and **Fall Distance from Path End (px)** appear.
- **Drain**: over the last stretch of the path the slime gets steadily thinner and ends in a fine point, as if it flowed into a drain. No bulge and no drop remain. **Intake Length (slime widths)** appears.

The fall direction doesn’t depend on how the path ends, and flow speed doesn’t change the fall. With **Width Variation**, the drop grows or shrinks together with its segment.

**Setting up Drain.** Put the last anchor of the path exactly in the middle of the drain, such as a gully, a strainer or an opening. That is where the slime runs out. Then choose **Drain** under **End Behavior**.

- **Intake Length (slime widths)** decides over how long a stretch before the path end the slime gets thinner. It counts in widths of the slime, not in pixels: at `2` the taper begins two slime widths before the end, and wider slime needs correspondingly more room. The default is `2`; `1` to `8` is possible.
- A **short** intake length gives a compact transition that only becomes pointed just before the drain. A **long** intake length gives an extended, soft transition. Try `6`, for example, if the slime should run slowly and broadly into the drain.
- With **Perspective**, the intake length shrinks or grows together with the slime. A small, distant drain therefore gets a short transition automatically.
- With **Depth Changes**, the slime can disappear behind a separate image layer shortly before the end, such as a grate or a rim in which only the opening is transparent. The taper then continues beneath the grate.
- The intake length is only shown with **Drain**. Your value is kept if you switch to **Shrink** or **Drip** for a moment. Nothing changes for those two behaviors.
- Slime puddles don’t take anything in when slime drains, and the transparency of the slime doesn’t change.

A wallpaper that uses **Drain** only opens in Wupsy versions that know this feature. Wupsy 0.9.1 rejects it with an error message.

## Perspective: nearer and farther

**Perspective** makes the slime look as though it is moving into the distance or toward you.

1. Turn on **Perspective** below the path settings.
2. **Size at path start (%)** and **Size at path end (%)** accept `10` to `200`. The defaults are `100` and `30`, so the slime gets smaller.
3. **Swap start and end** reverses the change.

Start and end mean the first and last anchor of the curve as drawn. In **Reverse**, the material therefore starts at the size set for the end.

- **Width, segment length and flow speed** change together. Your values apply at `100 %`. Where it is small, slime moves more slowly across the picture, so the trip takes longer and the minimum interval can rise.
- The **drop** at the end of the path takes the size of the path end where it lets go. Fall distance and falling speed don’t change.
- **Attenuate Material by Size** (on by default) makes small, distant parts more transparent and less glossy. Turn it off if distant slime should stay as strong as at `100 %`.

With perspective on, the Edit Canvas shows resting example segments at the start, middle and end. Short paths show fewer.

## Depth changes: in front of and behind an image

With **Depth changes**, slime passes behind an object for part of the way and then in front of it again, for example around an arm or a pipe. You need a **target layer**: a separate image layer in which only the object is opaque and the rest is transparent, such as a PNG.

1. Add the cutout object with **Add Image…** and line it up with your background.
2. Select the Slime layer in Surface Flow mode. Under **Depth changes**, choose this image as the **Foreground layer**. Make sure **Enable depth changes** is on.
3. Under **At path start (0%)**, choose **In front of image layer** or **Behind image layer**.
4. Click **Add change point**. Enter where the switch happens under **Path position (%)** and the side it continues on under **After this point**. **Remove change point** deletes it again.

To find the right positions:

- `0 %` is the first anchor and `100 %` the last, even in **Reverse**. The percentages measure the length of the curve as drawn.
- With the layer selected, numbered ticks on the Edit Canvas mark the change points, with the same numbers as **Change 1**, **Change 2** and so on in the inspector. Drag a tick or its number along the path to move it; **Esc** while dragging goes back. Clicking a change heading or its position field highlights its tick.
- Right-click (or Control-click) the path and choose **Add change point here** to set a new point, or right-click a tick to remove it. Each action is one step for **Undo** (⌘Z). The shape of the path never changes.
- The path is drawn **solid** where it runs in front of the image layer and **dashed** where it runs behind it. **Start**, **End** and arrows show which way the slime flows.
- Where possible, put a switch **just outside** the object. In the middle of an opaque area, it shows as a straight cut.
- You can have up to eight change points, each with its own value between `0` and `100`, in ascending order.

**Limits of the depth effect.** There is in front of and behind one image layer, not true wrapping. The impression comes from the shape of the path, the depth changes and, if you like, perspective. Layers between the slime and its target can cover it differently from what you might expect. Parts on different sides don’t merge, and where they overlap the slime looks denser. A drop at the end of the path stays on the side where it let go. If the target layer is hidden or removed, the normal layer order applies again.

## Slime Puddle

Click **+** and choose **Slime Puddle**. It appears in the lower part of the image and rests until something drips into it. If it should take in drops, mind the order in the list: the puddle has to be **below** the Slime source (see [Catching drops](#catching-drops)).

### Position, size and rotation

Drag the puddle on the canvas. Corners and edges resize it (corners keep the proportions; hold Shift to resize freely), and the round handle rotates it. Under **Shape and placement** in the inspector you’ll find:

- **Position X (px)** and **Position Y (px)**: the center, with Y counted from the bottom of the image.
- **Width (px)** and **Height (px)**: `16` to `4096`.
- **Rotation** in degrees.

A flat shape, much wider than tall, reads as a puddle on the floor seen at an angle. If the rotation handle ends up outside the image, move the puddle for a moment or type in the angle.

### Generated Shape

**Generated Shape** is the default under **Shape**. Wupsy creates an irregular outline.

- **Contour irregularity** (`0` to `40 %`, default `22 %`): from almost oval to deeply lobed.
- **Seed**: another number gives another shape. It also affects the waviness of the surface. A new puddle gets a random seed, and the dice next to the field rolls a new one.

### Paint a Custom Shape

Choose **Custom Shape**. The first time you switch, the area is empty and the brush is already on.

1. Move and resize the still empty area into place first, using its frame or handles. Once material is painted, end painting before you move the puddle.
2. Paint with the **Brush** above the canvas. **Size** sets the diameter in scene pixels.
3. To remove material, turn on the **Eraser** or hold **Option** as you start a stroke.
4. The **Mask** menu offers **Clear Mask**, **Fill Mask** and **Import Mask…**.
5. Finish painting by pressing **Escape** or clicking **Brush** again.

While you paint, you see a tint over the area. The finished material appears after the stroke, with a short delay for large areas.

**Importing a mask.** Use a PNG or JPEG file with no more than 2048 pixels per side. Light areas become slime and dark areas stay empty. For color images the red channel counts, and transparency is ignored. The mask is stretched to the puddle’s rectangle. A white shape on black with the same proportions as the puddle works most reliably.

**Extending the paint area.** If you need room beside what you painted, enter the amount in scene pixels and choose a side under **Extend Paint Area**: **Left**, **Right**, **Top** or **Bottom**. The sides turn with the puddle. Your painting keeps its size and place. The limit is 4096 scene pixels and 2048 mask pixels per side.

Resizing the puddle with its handles, on the other hand, stretches the painting without adding detail. Very thin strokes can disappear and very narrow gaps can close up.

Both shapes are kept. You can switch between **Generated Shape** and **Custom Shape** without losing what you painted.

### Drain of a custom shape

On a custom shape you can paint a **drain opening**: say the slot of a grate or a hole in the floor. The material ends there, and the slime sinks in a funnel towards the opening and flows to it. The generated shape applies no drain, but the painted opening stays saved.

1. Select the puddle with **Custom Shape**. Above the tools is **Draw: Slime Area | Drain**.
2. Choose **Drain**. The first time, an empty drain mask is created. Paint the opening with **Brush** and **Eraser** as you do the slime area. It shows orange and striped over the slime.
3. Switch back to **Slime Area** to keep editing the material. Both masks have their own strokes and their own undo steps.
4. **Remove Drain** (while Drain is chosen) deletes the opening together with its settings. The slime area stays as it is.

Only an opening that touches the slime has an effect. If it lies beside it, the puddle stays as it is without a drain and rests. Several openings are possible, round and elongated mixed.

As soon as a drain mask exists, the inspector shows the **Drain** settings:

| Setting | What it does | Range and default |
| --- | --- | --- |
| **Motion** | **None**: only the lowering towards the opening, no movement. **Waves**: fronts run to the opening. **Waves with Surface Detail**: a moving structure on top | Default: Waves with Surface Detail |
| **Flow** | **Direct Flow**: shortest way to the opening. **Smooth Flow**: more even inflow, also around obstacles | Default: Smooth Flow |
| **Lowering** | Depth of the funnel towards the opening | `0` to `150 %`, default `100 %` |
| **Flow speed** | Pace of waves and structure (not for None) | `0` to `200` px/s, default `60` |
| **Surface detail strength** | Only for Waves with Surface Detail | `0` to `200 %`, default `100 %` |

The settings are kept while you switch the motion. With **None** the puddle rests on the canvas and on the desktop; with motion it runs in the Live Preview and on the desktop. Pause freezes it.

**Grate.** Wupsy has no grate of its own. Put an image layer with transparent gaps (the bars of the grate) above the puddle: the slime then visibly flows into the opening beneath the bars.

**Note:** A drop falling over the opening is not taken there (the opening is no material); it only sinks into material further along its path. If you extend the paint area, the drain mask grows with it. If you import a slime mask of another resolution, the opening is stretched over the same rectangle; very thin openings can disappear. The drain mask has no import of its own.

### Surface and material

| Setting | What it does | Range and default |
| --- | --- | --- |
| **Surface doming** | `0 %` is a flat middle with a rounded rim, `100 %` is domed all over | Default `0 %` |
| **Rim width (px)** | Width of the rounded rim | `4` to `80`, default `22` |
| **Surface undulation** | Gentle bumps that don’t move | `0` to `200 %`, default `100 %` |
| **Material color**, **Reflection color** | As for Slime | Same defaults |
| **Opacity (0–1)**, **Gloss (Factor)** | As for Slime | `0` to `1` and `0` to `2`, default `1` |
| **Refraction**, **Strength (%)** | As for Slime, see [Refraction](#refraction). Dents and waves bend the picture along with the surface | Off, `50` |

To make drops and puddle belong together, give both the same material and reflection colors.

### Catching drops

Puddles take in suitable drops on their own; you only link a source to a puddle if you want to aim its drops, see [Choose a target puddle](#choose-a-target-puddle). This works for Hanging Thread, Direct Drop and the drops at the end of a Surface Flow, provided that:

- **Order:** the puddle is **below** the Slime layer in the layer list, so it is drawn behind it. New layers are added at the top, so the easiest way is to add the puddle first, or drag it downward.
- **Path:** the drop’s path meets puddle material, and the **fall distance** reaches far enough into it.
- **Visibility:** both layers are visible with opacity above `0`, and the source is moving.
- The drop doesn’t already start over the same patch of material it is supposed to hit.

If the Surface Flow uses **Depth changes**, depth decides for its drops instead: a drop that lets go behind the image can only be taken by a puddle below the target layer in the list. A drop that lets go in front can only be taken by one above it.

Each drop lands in at most one puddle. It sinks in near the middle of the area it hits and disappears. The puddle doesn’t grow. Drops that miss behave as if there were no puddle. If another layer between puddle and source covers the landing spot, it hides the drop just before it sinks in.

### Choose a target puddle

Wupsy 0.9.1 and earlier cannot open wallpapers with a target puddle link or a drain mask.

By default a drop lands wherever its fall happens to meet puddle material. For **Hanging Thread** and **Direct Drop** you can instead send the drops into one puddle. In the source’s inspector, **Target Puddle** lists **None** and every puddle of the scene by its layer name.

1. Paint or add the puddle (and, if you like, its drain openings), then add the source above it in the list.
2. Select the source and choose the puddle under **Target Puddle**.

Now the drops land spread over the **whole** painted area of the puddle, never in a drain opening, and the **Fall Distance** is automatic (the field is replaced by a note with the distance in use). **Perspective** (on by default) makes drops that land farther back smaller; turn it off to keep every drop the same size. If a very short **Interval (s)** or many sources would exceed the drop limits (8 per source, 64 per scene), the interval is lengthened and the inspector tells you the value in use. Your own value stays stored.

The link follows the puddle itself, not its name or position, so you can rename or reorder it freely and puddles with the same name stay distinguishable (“… (1 of 2 from top)”). Duplicating the source keeps the link; a duplicated puddle is a new puddle. If the puddle is deleted or hidden, if the source lies **below** the puddle in the list, or if the puddle can’t be reached from the source, the drops fall without hitting any puddle and the inspector says why. Nothing is changed for you: move the source above the puddle, show the puddle again or choose **None**. With **None** the drops behave as before. Surface Flow has no target puddle.

### React to Drops

Under **Impact reactions**, **React to Drops** is on. Hits create a dent, a wave and a brief bulge at the rim. When it is off, drops are still taken in, just without this reaction.

- **Reaction**: **Soft** (default) for ordinary slime, **Heavy** for very thick material, **Ringing** for thinner, almost watery material.
- **Reaction strength** (`25` to `200 %`, default `100 %`): large and fast drops also react more strongly.
- **Wave perspective** (`25` to `100 %`, default `100 %`): `100 %` gives circular waves, as seen from above. Lower values squash them into ellipses across the puddle’s height. For a floor puddle seen at a low angle, `40` to `60 %` often works well.

Waves end after about two seconds. With very frequent drops, not every hit starts its own wave.

### Splashes

Turn on **Generate Splashes** (off by default). The switch is only available while **React to Drops** is on.

| Setting | What it does |
| --- | --- |
| **Splash Style** → **Subtle** | A few small droplets, low and close (default) |
| **Splash Style** → **Strong** | Larger droplets that fly higher and farther |
| **Splash Style** → **Elongated** | Droplets that start out stretched, like short strands |
| **Splash Strength (%)** | `25` to `200`, default `100`. Height, reach and, to a lesser degree, size |
| **Adapt to Reaction Style** | On by default. **Heavy** splashes lower and slower, **Ringing** higher and finer. Off: only the splash style counts |

Splashes are purely decorative: they cause no further hits or waves. They may fly past the edge of the puddle. With frequent drops, not every hit splashes. Waves and splashes are hard to see on very dark or very transparent material. Reactions are weak in very narrow parts of a shape, and waves run straight past holes and bays.

## Reset to defaults

**Reset to Defaults** at the end of the inspector exists for slime and for the slime puddle.

- **Slime:** All settings of all modes go back, including position, size and perspective, and the layer shows the mode of a new layer again. **Seed**, **Cycle Offset**, target puddle, depth target and change points are kept. The drawn path stays stored with its link but is only visible again when you choose **Surface Flow**; it then runs forward.
- **Slime puddle:** Material, splashes and drain values go back, and the puddle shows the **Generated Shape** again. The **Seed** is kept, and slime layers still hit the puddle. A painted shape and a painted drain stay stored and return with **Custom Shape**. If you painted a shape, position, size and rotation are kept as well, because another frame would distort the painting.

One **⌘Z** undoes it ([details](EDITOR.md#reset-a-whole-effect)).

## Duplicate, inspect and undo

- **Duplicate:** choose **Duplicate Layer** from the layer’s context menu, or press **⌘D** outside a text field. The copy appears directly above the original in the list and is selected. It has its own settings, but it also takes over **Seed** and **Cycle Offset**, so at first it runs in exact step with the original. Change the cycle offset, the seed (when something varies) or the position. For a puddle, a new seed gives a new shape. A painted mask changes in the copy independently of the original.
- **Pause:** use **Pause live preview** and **Play live preview** to stop and start the motion.
- **Single frames:** while the preview is paused, **Previous frame** and **Next frame** take you precisely through a break-off, a hit or a depth change.
- **Enlarge:** **Enlarge Live Preview** shows details such as highlights and splashes. **Return Live Preview to Editor** restores the normal view.
- **Undo:** **⌘Z** undoes a change and **⇧⌘Z** redoes it. Each brush stroke is a step of its own.

The Edit Canvas shows resting states: the anchor, a resting flow segment and the puddle without waves. Motion appears in Live Preview and on the desktop. For number fields, rejected input and saving, see the [editor guide](EDITOR.md).

## Five examples to try

These values are starting points for an image of about 1920 × 1080 pixels, not settings that are right for every wallpaper. Adjust sizes, distances and colors to suit yours. Leave settings that aren’t mentioned at their defaults.

### 1. Slime dripping from the ceiling

1. Add **Slime**. The mode is **Hanging Thread** and the **Spawn Region** is **Point**.
2. Drag the anchor to the top edge. Set **Anchor Y (px)** to the image height plus `10`, here `1090`.
3. Turn off **Show Anchor**.
4. Set **Filament Width** to `20`, **Maximum Filament Length** to `140`, **Drop Size** to `20` and **Fall Distance from Anchor** to `600`.
5. Keep **Automatic Cycle** and set **Extra Wait, max. (s)** to `4`.

The filament now seems to come from above the picture. To make it start at a beam in your image, place the anchor just behind the beam’s lower edge and put a cutout of the beam in front as an image layer.

### 2. A surface that drips irregularly

1. Add **Slime** and choose **Direct Drop**. Drag the anchor to the underside of the surface that should drip.
2. Choose **Spawn Region** → **Rectangle**, with **Region Width** `600` and **Region Height** `20`.
3. Choose **Timing** → **Emission Interval**, then set **Interval (s)** to `3` and **Interval Variation** to `30`.
4. Set **Fall Distance from Anchor** to `500`, **Drop Size** to `18` and **Drop Size Variation** to `30`.
5. Set **Number of Drip Sources** to `3`.
6. If you don’t like the pattern, click the dice next to **Seed**.

If Wupsy reports that the interval is too short, for example after you lengthen the fall, increase **Interval (s)** or lower the number of sources.

### 3. Slime running along a surface

1. Add **Slime** and choose **Surface Flow**.
2. Drag the movement rectangle over the area the slime should cross.
3. Click **Edit Path**. Put the left anchor where the surface begins and the right one where it ends, a little lower. Double-click near the middle to add an anchor and shape the bend with its grips. Click **Finish Path Editing**.
4. Set **Flow Speed** to `40`, **Flow Width** to `28` and **Segment Length** to `200`.
5. Turn on **Perspective**, with **Size at path start** `100` and **Size at path end** `60`.
6. Optionally choose **End Behavior** → **Drip**, with **Drop Size** `18`, fall direction `180` and **Fall Distance from Path End** `250`.
7. Keep **Automatic Cycle** and set **Extra Wait** to `3`.

If the slime runs the wrong way, set **Path direction** to **Reverse** and, if needed, use **Swap start and end** for the perspective.

### 4. Drops landing in a puddle

1. Add a **Slime Puddle** **first**. On a 1920 × 1080 image it sits at **Position X** `960` and **Position Y** `270`, sized `480 × 240`.
2. Then add **Slime** and choose **Direct Drop**. This puts the puddle below the source in the list.
3. Set **Anchor X** to `960`, **Anchor Y** to `620`, the fall direction to `180`, **Fall Distance from Anchor** to `400` and **Drop Size** to `24`.
4. Keep **Automatic Cycle** and set **Extra Wait** to `1`.
5. Select the puddle. Leave **Reaction** at **Soft** and set **Wave perspective** to `50 %`.
6. Turn on **Generate Splashes** with **Splash Style** **Subtle**.
7. Check in **Live Preview** that the drop sinks in around the middle of the puddle. If not, move the anchor or puddle or change the fall distance. Or select the source and choose the puddle under **Target Puddle**: the drops then land over the whole puddle, whatever the fall distance.

### 5. Transparent slime puddle with refraction

1. Set up a background image with clear structure, such as text, stripes or a pattern. On a plain single-colour area the effect would not be visible.
2. Add a **Slime Puddle**. On a 1920 × 1080 image use **Position X** `960`, **Position Y** `540`, sized `640 × 320`.
3. Set the **Material color** to a light green and **Opacity (0–1)** to `0.5`. At `1` very little would show.
4. Turn on **Refraction**. The picture behind the puddle now bends with its surface, most where it is curved.
5. Compare the strength: set **Strength (%)** to `20`, then `50`, then `100`, checking the enlarged **Live Preview** each time. At `0` the effect is off.
6. Optional: then add **Slime** with **Direct Drop** (**Anchor X** `960`, **Anchor Y** `890`, fall direction `180`, **Fall Distance from Anchor** `400`; the drop then hits the puddle around its middle). This puts the puddle below the source. Watch how the waves make the picture behind ripple after each hit.

For everyday use, middle values usually work best. Switch Refraction on only for the layers where you can see it.

## Use effects in measure and know the limits

A few well-placed sources often look more natural than many. How demanding a scene is depends on your Mac, your screen resolution and the whole scene. Check complex scenes with the performance diagnostics (the gauge in Live Preview).

The main things that add work are:

- many Slime layers, drip sources and short emission intervals,
- long fall distances with many drops in the air at once,
- many flow segments at the same time, especially with merging and depth changes,
- large or numerous puddles with reactions and splashes,
- Refraction switched on, especially with several refracting layers on large screens.

A resting puddle with no hits and a source at speed `0` don’t move.

Fixed limits per wallpaper:

| What | Limit |
| --- | --- |
| Slime layers | 16, including hidden ones |
| Slime Puddles | 8 |
| Drops falling at once | 8 per Slime layer, 64 in the scene |
| Flow segments at once | 8 per layer, 32 in the scene |
| Drip sources per rectangle | 4 |

Wupsy plans ahead for everything that could be present at once, including hidden layers. A setting that would exceed a limit is refused with an explanation. This also applies to adding and duplicating layers: the message names the limit that is reached, and the wallpaper stays unchanged. Visible slime is never silently left out.

## If something looks different from what you expected

- **I can’t see any slime.** Check **Visible**, **Opacity** and whether an opaque layer further up the list is in front. With the anchor hidden, there is nothing to see between cycles. Right after the scene starts, rectangle sources, Emission Interval and Surface Flow can still be empty, also in the Library thumbnail.
- **Nothing moves.** Check that Live Preview is playing and that **Cycle Speed** or **Flow Speed** is above `0`. The Edit Canvas only ever shows resting states.
- **I can’t move the layer.** Double-click it on the canvas. End path editing or the brush first.
- **How do I move a very flat spawn region?** Select the layer and drag close to its center: at every zoom, an invisible area of at least 24 × 24 screen points moves it. The handles keep priority. If the region is also very narrow on screen, drag just above or below its middle, zoom in, or enter **Anchor X (px)** and **Anchor Y (px)**.
- **Rotating the anchor doesn’t change the fall direction.** Set **Scene fall direction (°)**.
- **The filament is shorter than I set it.** Increase the **fall distance**.
- **Drops fall straight past the puddle or show behind it.** The puddle has to be below the source in the list. Also check the path, fall distance, visibility and, with depth changes, the side.
- **There are no waves or splashes.** Check **React to Drops** and **Generate Splashes**, and look in Live Preview. Try a lighter material or reflection color.
- **A custom puddle is invisible.** Its mask is still empty. Paint some material or choose **Fill Mask**.
- **Wupsy refuses a setting.** Read the message: usually a longer interval, a shorter fall distance, fewer drip sources or, for Surface Flow, a higher speed helps.
- **Depth changes have no effect.** Choose a visible image as the **Foreground layer** and check **Enable depth changes** and the change points.
- **Two copies run exactly alike.** Change **Cycle Offset** or **Seed**.

[Back to the English editor guide](EDITOR.md) · [Technical documentation for Slime](../effects/SLIME.md)
