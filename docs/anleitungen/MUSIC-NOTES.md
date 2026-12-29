# Music Notes in Wupsy

[Deutsch](MUSIKNOTEN.md)

A Music Notes layer lets you float notes across your wallpaper, send them along a curve, or place a single treble clef. The Edit Canvas shows the notes and staff lines as a still picture along their route, even when the layer isn’t selected, so you can arrange your scene. In **Live Preview**, you can see how the notes move and how the layers overlap.

## Add Music Notes and choose your symbols

1. Open your wallpaper in the Wupsy editor. If you’re starting with an image from the library, choose **Edit Wallpaper…**.
2. Click **+** next to **Layers / Effects** and choose **Music Notes**. Select the new layer in the list to see its settings in the inspector.
3. Under **Placement**, choose **Animate along route**. Turn on the symbols you want to use. The choices are **Quarter note**, **Eighth note**, **Double eighth note**, and **Treble clef**. At least one symbol stays selected. The treble clef starts out unchecked on a new layer.
4. Set **Note count**, **Size**, **Color**, and **Opacity**. An opacity of `1` is fully visible, and `0` is fully transparent. Set the note count to `0` to show the staff lines on their own. The size ranges from `4` to `1024`.

A wallpaper can hold up to 16 Music Notes layers with 512 notes together; hidden layers count. Wupsy 0.9.1 and earlier open at most 8 and reject a wallpaper with more.

### Shuffle the notes

The **Seed** near the bottom of the inspector decides which note shows which symbol and how the notes’ floating and rocking are offset from each other. In **Linear** mode it also decides where each note flies; on a path the spacing stays even. The dice next to it shuffles them again ([details](EDITOR.md#seed-and-dice)). For a single symbol the field appears only while floating or rocking is on, because there the seed only shifts where that motion starts. **Reset to Defaults** resets the seed too.

## Color notes with a gradient

**Color** sets a single color. When you turn on **Gradient** below it, two colors take its place. Every note carries the whole gradient from one of its edges to the other. The gradient travels, turns, and grows with the note. It works the same for moving notes and for a single symbol. Staff lines keep their own color.

1. Choose the **First color** and the **Second color**. The first time, the gradient starts with the current note color. **Swap colors** reverses the gradient.
2. Choose the **Gradient type**.
3. With **Transition position**, set where both colors mix in equal parts. Higher values give the first color more room.

| Gradient type | Result |
| --- | --- |
| **Linear** | from one side to the other |
| **Radial** | from the middle outward |
| **Mirrored** | from the middle to both sides |

The **Gradient direction** says where the second color lies: `0`° right, `90`° up. A radial gradient does not have it.

The gradient takes the place of the note color everywhere. A surface image, a pattern, light, and material act on it just as they do on a single color. When you turn it off, the single color returns and your gradient settings are kept.

## Give notes a texture

1. To customize the Music Notes surface, select the Music Notes layer and open **Surface** → **Choose Texture …** in the inspector.
2. Compare the thumbnails and choose **Color Waves**, **Brushed Metal**, **Woven Fabric**, **Grid**, **Marble**, or **Transparency Gradient**. Use **Choose Custom Image / Texture …** to open a single PNG, JPEG, HEIC, or TIFF image.
3. Check the preview, name, and pixel dimensions in the inspector. The texture moves with each symbol on the layer. Staff lines stay unchanged.

Choose how the image affects the notes under **Mode**.

| Mode | Effect |
| --- | --- |
| **Darken** | Dark areas darken the note color. White leaves it unchanged. |
| **Brightness Modulation** | Mid-gray preserves the color. Darker and lighter areas reduce or boost its brightness. |
| **Light and Shadow** | Shifts the color toward black or white according to brightness. |
| **Image Colors** | Uses the colors of the image. |
| **Alpha Mask** | Transparent areas hide the note. A fully opaque image has no effect. |
| **Luminance Mask** | Dark or transparent areas make the note more transparent. |

Adjust **Intensity (%)** from 0 to 100%. Under **Mapping**, **Center Fill** preserves proportions and crops the edges as needed. **Stretch** fits the entire image to the symbol rectangle and can distort it.

**Image Size** (25 to 400%) and **Image Rotation** (−180 to 180°) change only the image on the note, not the note itself. Below 100% the image repeats mirrored.

Turn **Use Surface** off and on to compare. **Replace Texture …** keeps the enabled state, mode, intensity, and mapping. Duplicating the layer copies all settings. You can then replace each texture independently. **Remove Surface** clears the texture. **Reset to Defaults** also clears it and resets the note settings.

The wallpaper stores its own image copy. Custom images keep their original filename on display. Large images can exceed the scene memory limit. Older versions without surface support reject these scenes even when the surface is turned off. Keep a copy without surfaces if needed.

## Raised notes with light and material

**Raised Effect** gives the notes raised edges, light, and a material. Everything applies to the whole layer, so several Music Notes layers can look different, even with light from different directions.

1. Select the Music Notes layer, open **Raised Effect** in the inspector, and turn on **Use Raised Effect**. The first time, the notes turn gold.
2. Choose a **Material Preset**: **Gold**, **Silver**, **Copper**, **Lacquer**, or **Matte**.
3. Adjust the material, edge, and light. You can see the result on the Edit Canvas and in **Live Preview**.

Your settings are kept while the effect is off.

### Material and color

A preset is only a starting point. It sets **Metallic Effect** and **Gloss**; gold, silver, and copper also set the note color. You can then change everything freely, and the menu shows **Individual**. The **Color** is still set further down with the notes. A [**Gradient**](#color-notes-with-a-gradient) that is on keeps its colors and only gets the look of the material.

- **Metallic Effect:** At 0% the notes look like plastic or lacquer, at 100% like metal.
- **Gloss:** Low values give soft, broad highlights, high values sharp ones.

### Edge, light, shadow, and outline

| Edge Profile | Look |
| --- | --- |
| **Round** | Softly curved notes |
| **Bevelled** | A flat face with a sloped edge |
| **Raised Rim** | A flat face with a raised border |

- **Edge Width** and **Edge Height** set how wide the edge is and how strongly it rises. Where a line is too thin, the edge becomes round.
- **Treble Clef Lines** appears when a treble clef is selected. With **Separated**, the lines pass visibly over and under each other. With **Merged**, they form one body.
- **Light Direction** sets where the light comes from: `0°` from the right, `90°` from above. The light stays in place when notes turn. **Light Intensity** and **Reflection** control the brightness and the mirrored surroundings.
- **Shadow** shows a soft shadow that falls away from the light.
- **Thicker Outline** makes all lines thicker. This helps small notes most.

### Surface patterns: relief and engraving

Turn on **Use Surface Pattern** and choose a **Pattern**: **Grooves**, **Weave**, **Hammered**, **Diamonds**, **Texture Brightness**, or **Custom Image**. Under **Appearance**, choose whether the pattern lies on the note (**Raised (Relief)**) or is cut into it (**Engraved**).

**Pattern Strength** controls the height or depth. **Pattern Size** and **Pattern Direction** are available for all patterns except **Texture Brightness**.

Very small notes become smooth by themselves so nothing flickers. With the built-in patterns, lines narrower than one repetition stay smooth too. If you can hardly see a pattern, enlarge the notes or the pattern.

**Texture Brightness** uses the image under **Surface**. That image must be chosen and turned on. You set its size and rotation there. At an **Intensity** of 0%, only the structure stays visible, without the colors of the image.

### Use your own image as a pattern

1. Under **Pattern**, choose **Custom Image**. If no pattern image is stored yet, the image choice opens right away.
2. Choose one of the six included textures, or use **Choose Custom Image / Texture …** to open a PNG, JPEG, HEIC, or TIFF file. If you cancel, the previous pattern stays.
3. Adjust **Appearance**, **Pattern Strength**, **Pattern Size**, and **Pattern Direction**.

The brightness of the image sets the height: bright areas are high, dark and transparent ones low. Colors don’t matter.

- **Good choices** are grayscale height maps and images with clear shapes and strong differences in brightness, such as ornaments, lettering, or fabric structures. With photos, only the brightness counts, not the actual depth.
- **Less suitable** are very soft or nearly even images. Wupsy doesn’t interpret normal maps, the usually bluish images from 3D programs, as such.
- **Repetition:** A small image repeats mirrored, so no hard breaks appear at its borders. Lettering is therefore reversed in every other repetition. If an image runs from bright to dark across its whole width, you can see a crease in the light where it turns.
- **Single motif:** From a **Pattern Size** of about 100%, the image shows only once. Its center lies on the center of the whole note. On quarter and eighth notes there is nothing there beside the stem, so only part of the motif is visible.

The pattern image and the image under **Surface** are independent. You can use one image for the color and another for the structure, each with its own size and rotation. If you switch to another pattern and back, the pattern image and its values are still there. **Replace Pattern Image …** keeps the values, **Remove Pattern Image** deletes the image.

Both images count toward the scene memory limit. If an image is too large, Wupsy tells you and changes nothing. In that case, make the image smaller before importing it.

### Reset values

- **One setting:** A small button appears next to every setting that differs from its default. It resets only that setting ([details](EDITOR.md#reset-single-settings)).
- **Reset Raised Effect** restores all values of this section and removes the pattern and its image. Color, gradient, surface, and motion stay.
- **Reset to Defaults** resets the whole Music Notes layer, including settings that are turned off or belong to another placement, and removes the gradient, the surface, and the raised effect.

You can undo every reset with **⌘Z**.

### Older Wupsy versions

Wupsy 0.11.1 and earlier can’t open a wallpaper if a Music Notes layer contains a gradient, the raised effect, a changed **Image Size** or **Image Rotation**, or a **Size** above `512`. This applies even if the gradient or the raised effect is off or the layer is hidden. Backups with such wallpapers can’t be restored there either. Keep a copy beforehand if needed. Your existing wallpapers look the same as before.

## Move in a straight direction, along a line, or around a loop

| How you want the notes to move | What to set in the inspector |
| --- | --- |
| Freely across the rectangular movement area | Choose **Linear**. Use the arrow buttons or **Direction (°)** to set the direction. The right arrow is `0°`. When the notes reach an edge, they reappear on the opposite side. |
| Along a fixed straight line | Choose **Path**. Turning it on for the first time creates a horizontal line. Use **Path templates** → **Straight line** to reapply that template. |
| Around an oval | Choose **Path**, then **Path templates** → **Ellipse**. This template is **Closed**. The notes continue from the end back to the start without fading. |

On an open path, moving notes fade out at the end and fade in again at the other end. Use **Forward** or **Reverse** to change the travel direction. Set **Speed** with the slider or the number field. At `0`, notes stay in place and can still float or rock.

**Path templates** replace the current curve. To hide a custom curve for a while, switch to **Linear**. Switching back to **Path** brings it back. **Delete Path** removes the saved curve.

## Draw your own Bézier path

### Draw a path with the pen

The quickest way to a new shape is to draw it on the **Edit Canvas**.

1. Choose **Path** and click **Draw New Path**. A bar above the canvas shows that the pen is on.
2. **Click** for a corner. **Click and drag** for a smooth point: the grips follow the mouse. You can mix both. A dashed line shows where the next section will go.
3. Finish with **Return**, a **double-click** or **Finish**. To close the path into a loop, click its first point again (at least three points).

**⌫**, **⌘Z** or **Remove Last Point** takes back the last point. **Escape** or **Cancel** leaves everything as it was. Your old path is replaced only when you finish, and one **⌘Z** brings it back. A path has at most 16 points; if you draw beyond the movement frame, the frame grows to fit.

### Extend a path

An open path can be continued at either end. Click **Extend Path**, then click one of the two highlighted ends (or use **Extend at Start** or **Extend at End** in the bar). Clicking the end only chooses it. For a smooth transition, then drag once more on that end: a yellow grip appears and bends the new section. Then place new points as above. The part you already had keeps its shape, and your depth change points stay where they are, so their percentages change. With **Perspective**, the start and end sizes apply to the new ends. A closed path can't be extended.

### Copy and paste a path

**Copy Path** puts the shape of the path on the clipboard as text. **Paste Path** applies it to another Music Notes, Slime surface-flow or Particles Bézier layer or to [text](TEXT.md) along a path, also in another wallpaper.

- **Paste Path** centers and fits the shape proportionally inside the existing target frame.
- Use the arrow beside it and choose **Paste at Original Position** to align notes and a light band. The frame uses scene pixels from the bottom left. Wupsy asks before placing a curve outside the canvas or across different known scene sizes. Confirming preserves even a fully off-canvas path.
- Both actions copy anchors, grips, direction and path type. Effects stay independent. Hover and particle spread may create visible offsets. Color, speed, perspective and depth target stay with the destination.
- Original placement requires frame information on the clipboard. Copy the path directly in Wupsy. Pixel values stay unchanged at a different resolution.
- Choose **Paste with Settings…** to fit the path or place it at its original position. Select perspective and depth changes independently. Both boxes start off. Disabled settings keep their saved values. A closed path stores perspective without applying it. Single symbols cannot take these settings.
- For depth changes, check the target image. When Wupsy cannot verify it, select a visible source-over image even for a disabled route, clear the depth box or cancel. This also applies to a copy of the wallpaper. Only transfers between Music Notes layers copy the staff option.
- Depth change points keep their percentages, so on a different shape they lie at other places.
- One paste is one step for **Undo** (⌘Z).
- A closed path cannot be pasted into a Slime layer.

Use **⇧⌘Z** to redo an undone change. If paste is rejected, check the path type and the limit shown. [Particles](PARTICLES.md) require a Bézier source and [Slime](SLIME.md) surface flow requires an open path.

### Transform the whole path

Leave **Edit Path** so that the movement frame shows on the canvas.

- **Move:** drag inside the frame.
- **Resize:** drag a side or a corner. Hold **Shift** on a corner to keep the proportions.
- **Rotate:** drag the round handle above the frame.

For exact values, open **Transform Whole Path** below the path buttons. There you can enter an angle, turn by 90°, mirror horizontally or vertically, scale proportionally or width and height separately, and move by pixels.

Each action is one step for **Undo** (⌘Z); **Escape** cancels a drag in progress. Depth change points stay at their places on the curve, also when you stretch it, so their percentages may change. Perspective sizes, note size and speed stay as they are; the symbols themselves are not mirrored. Turning at a steep angle can draw the notes larger if the old frame was so flat that it limited their size.

### Edit anchors and grips

An **anchor** is a point the curve passes through. The **grips** on the selected anchor shape how the curve approaches and leaves that point.

1. Choose **Path**, then **Edit Path**. The curve and its anchors appear on the **Edit Canvas**. As soon as the layer is selected, the canvas labels **Start** (square) and **End** (orange dot) of an open path, and arrows show the direction of travel. A closed path has only **Start**.
2. Double-click the curve to add an anchor at that spot. The curve keeps its shape until you move something. Try dragging the new anchor upward to turn a straight line into a bend.
3. Select an anchor and drag its grips to smooth the curve into the next segment. Drag the anchor itself to move the whole point. Anchors and grips stay within the movement frame.
4. Select an anchor you no longer need and press **⌫** or **⌦**. Keep at least two anchors. Press **Escape** to cancel a drag in progress.
5. Click **Finish Path Editing** to return to the movement frame. Drag inside the frame to move it. Drag a side to resize one dimension or a corner to resize both. This lets you reposition or resize the entire curve in the image.

If you release an anchor or grip at a position Wupsy cannot use, the path keeps its last valid shape. A message above the canvas explains why and suggests what to try.

If the curve has a kink, select that anchor in **Edit Path** and click
**Smooth Anchor**. Wupsy lines up the active grips and shortens any that are
too long. The anchor stays in place. Smoothing is optional and you can undo
it. Bulges caused by grips at neighboring anchors may remain.

## Link paths

Path linking lets several layers follow the same curve, for example notes, a Particles light band and a Slime flow. When you change the shape on one layer, it changes the same way on every linked layer. The effects themselves keep their own settings.

You can link Music Notes, [Particles](PARTICLES.md#link-the-path-with-other-layers) with **Open Bézier Path** or **Closed Bézier Path**, [Slime](SLIME.md#link-the-path-with-other-layers) with a path and [text](TEXT.md#link-the-path-with-other-layers) in the arrangement **Along a path**. The layer needs a stored path. Hidden layers, Music Notes set to **Linear** and Slime in a dripping mode that kept its path can be linked too.

### Create a link

1. In the layer list, right-click (or Control-click) the layer that should take on another shape.
2. Choose **Link with Another Path**. Above the list it says “*Name* takes the path shape and frame of:”.
3. Choose the layer whose path should apply.

The clicked layer takes the anchors, grips, open or closed state and movement frame of the chosen layer. The chosen layer stays unchanged. It does not matter which layer is selected.

Add more layers the same way: choose a layer that is already linked as the source. The submenu shows it as “*Name* (group *n*, *m* layers)”. If a name appears more than once, the menu also gives the list position. A layer that already belongs to a group does not offer **Link with Another Path**. Unlink it first if it should move to another group. Two groups are never merged.

### Edit together, set up individually

These changes apply to every layer of a group:
- dragging, adding, removing and smoothing anchors and grips
- **Path templates** and the **Path type** **Open** or **Closed**
- **Draw New Path** and **Extend Path**
- **Transform Whole Path** and moving, resizing and turning the movement frame on the canvas
- **Paste Path**
- for Particles, switching between an open and a closed Bézier path

Each of these changes is one shared step for **Undo** (⌘Z) and **Redo** (⇧⌘Z).

Every layer keeps its own settings: direction, **Linear** or **Path**, color, count, speed, perspective, depth changes and visibility. For text this also covers the text, font, surface and the shape of the **Characters on the path**. Depth change points, a symbol attached to the path and a text stay at their place on the curve when you stretch or extend it, as with a single layer. A freely placed symbol does not move with the frame.

A copied path is always a plain path without a link. Pasting never creates or removes a link. The settings from **Paste with Settings…** apply to the target layer only.

### Recognize groups

Linked layers show a colored chain symbol with a group number in the layer list. At the top of the inspector's path settings, “Linked path (group *n*)” shows how many other layers there are and their names. The context menu shows the group as text, for example “group 2, 3 layers”.

Numbers and colors only help you keep track in the editor and are not saved. After reopening, a group can have a different number. Colors repeat after eight groups; numbers stay unique.

### Unlink a path

Right-click the layer and choose **Unlink Path (Group *n*)**. The layer keeps its path, frame and settings and can then be edited on its own again. If only one layer is left in the group, its link is removed too.

- **Duplicate Layer:** the copy belongs to the same group.
- **Delete Layer:** the other layers stay linked. If only one is left, it is on its own again.
- **Delete Path** on a linked Music Notes layer first asks “Unlink and Delete Path?”.
- For Particles, a **Source Type** without a path first asks “Unlink and Change Source Type?”.
- For text, an **Arrangement** other than **Along a path** first asks “Unlink and Change Arrangement?”, and **Reset to Defaults** asks “Unlink and Reset to Defaults?”.

In all of these questions **Cancel** is preselected; everything then stays as it is. **Unlink and Delete**, **Unlink and Change** or **Unlink and Reset** unlinks the layer and changes it in one step for **Undo**. The paths of the other layers are kept.

### Slime and closed paths

Slime follows only open paths, so a group with Slime stays open. It does not offer the **Closed** path type or closed templates. In a Slime layer's submenu, a closed path carries the note “closed path, not possible here” and cannot be chosen. A closed Particles layer can, however, take the open path of a Slime group.

### When a change does not fit

Wupsy checks every shared change for all layers of the group. If the new shape does not fit one layer, no layer changes. This happens, for example, when a longer Slime path needs a longer emission interval, or when the layers together exceed a scene limit. The message names the affected layer or the shared limit. While dragging, the last valid shape stays, and a note above the canvas explains why.

Every layer stores its complete path, and playback does not synchronize anything. Scenes with linked paths, and backups that contain such scenes, cannot be opened by older Wupsy versions (up to 0.10.0).

## Staff lines, floating, and rotation

### Style the five staff lines

Under **Staff**, turn on **Show staff lines**. In **Path** mode, the middle line follows your curve. In **Linear** mode, it runs through the center of the movement frame in the chosen direction.

- **Line spacing** controls how far apart the five lines are. **Line thickness** must be smaller than the spacing.
- **Line color** and **Line opacity** are independent of the notes’ color and opacity. Right-click a color field to copy and paste colors or HEX values ([details](EDITOR.md#copying-and-pasting-colors)).
- The lines can overlap on tight bends. Make the bend wider or reduce the line spacing.

### Extend the lines to the image edge

When a path reaches the image edge at a slant, some of the five lines stop inside the picture. For an **open** path, two switches fix this, and you can turn on either one or both:

- **Extend lines to the image edge at path start**
- **Extend lines to the image edge at path end**

The lines carry straight on in the direction in which the path ends, up to the edge of the wallpaper image, even beyond the movement frame. This also applies when the path ends in the middle of the picture. Spacing, thickness, color, and depth changes match that end of the path. Only the lines get longer: the notes keep moving exactly along your path. “Start” and “end” follow the direction of travel, like the **Start** and **End** markers on the Edit Canvas: the start is where the notes set off. If you reverse the direction, the switches stay as they are and the extension moves to the other end of the curve.

If a path end is already outside the picture and points back into it, nothing is extended there. With strong **Perspective** on a short path, the outer lines can show a slight bend where the extension begins.

Wupsy 0.9.1 and earlier cannot open a wallpaper with either switch turned on.

### Make the notes float and rock gently

Under **Gentle motion**, **Gentle float** makes the symbols drift slightly from side to side across their direction of travel. Set how far they drift with **Hover strength** and how often the motion repeats with **Hover frequency**.

**Gentle rocking** tilts a symbol back and forth. **Rocking strength** sets how far it tilts, and **Rocking frequency** sets how often it rocks. You can use floating and rocking together.

### Place or rotate a single symbol

- **Place freely** shows one **Symbol**. Drag it into place on the Edit Canvas or enter **X (canvas)** and **Y (canvas)**.
- **Attach to path** holds the symbol at the chosen **Path position (%)**. Turn on **Align with path tangent** to point it along the curve at that spot. With no active path, it stays at the center of the movement frame.

For a single symbol, choose **No rotation**, **Gentle rocking**, or **Rotate continuously** under **Rotation mode**. For continuous rotation, set **Rotation direction** and **Seconds per revolution**. A longer time means a slower spin. **Image plane (2D)** spins the symbol like a clock hand on the image. **Vertical axis (2.5D)** makes it narrow like a card turning edge-on, then shows its mirrored back. The two directions can look the same in this mode. Floating works with any rotation mode.

## Put notes in front of or behind an image layer

For notes that always pass behind an image, use the layer order. An image layer in front of the notes, that is above the Music Notes layer in the layer list, covers them wherever it is opaque. To switch sides along the route, use **Depth changes**.

1. Choose **Animate along route** and turn on **Path**.
2. Under **Depth changes**, select the image you want in **Foreground layer**. The choices follow the order of the layer list, front layer first. If several image layers share a name, each shows its position, for example “Photo (1 of 2 from top)”. Make sure **Enable depth changes** is on. To pass behind a person, use a separate foreground layer with the person cut out against a transparent background, such as a PNG. A flat photo covers the notes wherever it is opaque. A foreground layer added with **Add Image…** works as a target.
3. Under **At path start (0%)**, choose **In front of image layer** or **Behind image layer**.
4. Click **Add change point**. Enter a **Path position (%)** between the start and end, then choose the side under **After this point**. You can add up to eight change points. Give each point a different value greater than `0` and less than `100`.
5. To hide the five visible staff lines behind the image as well, choose **Notes and staff lines** under **Apply depth changes to**. With **Notes only**, the lines keep their usual position in the layer order.

On the Edit Canvas, numbered ticks mark the change points, with the same numbers as **Change 1**, **Change 2** and so on in the inspector. A **solid** line runs in front of the image layer, a **dashed** line behind it. The dashes show the side you set, so a dashed part stays visible wherever the image is transparent. To find a tick, click its change heading or its **Path position (%)** field: the tick grows and its number gets a ring. The inspector also spells out every section, for example “Section 20–40%: Behind image layer”. `0%` is the first anchor, even with **Reverse** direction, where the movement ends there.

You can also set the change points right on the Edit Canvas, with the layer selected:

- **Move:** drag a tick or its number along the path. The percentage, the line styles and the picture follow at once. A point stops just before its neighbors and the ends of the path, so the order stays. Press **Esc** while dragging to go back. Where the path crosses itself, the tick stays on the stretch it came from.
- **Add:** right-click (or Control-click) the path and choose **Add change point here**. The new point switches to the other side. At a crossing, the menu offers both places with their percentages.
- **Remove:** right-click a tick and choose **Remove change point**.

Each of these is one step for **Undo** (⌘Z). Depth changes must be enabled first; the shape of the path never changes. This works with and without **Edit path**; where a tick lies on an anchor or handle, the anchor or handle wins.

Notes remain visible through transparent parts of the image. Partially transparent areas or lower image-layer opacity cover the notes only partially. A change point in the middle of an opaque area can make notes disappear or reappear suddenly. For a natural transition, put the point just outside the silhouette where possible.

## Use perspective to go from large to small or small to large

**Perspective** makes the notes look as though they are moving away from you or coming closer. It works with **Animate along route** on an active open path. It changes how large the notes look along the route while keeping their speed steady. If the staff lines are on, their spacing and thickness change along the path as well.

1. Choose **Path** and **Open**. Turn on **Perspective**.
2. To go from **large to small**, set **Size at path start (%)** to `100` and **Size at path end (%)** to `30`. These are also the defaults.
3. To go from **small to large**, click **Swap start and end**. The route now starts at `30` and ends at `100`. Both fields accept values from `10` to `200`.

The start and end refer to the curve as drawn. In **Reverse**, the notes travel through the size change in the opposite direction. **Swap start and end** changes only how the size varies along the path. On a closed path, Wupsy suspends perspective so the size stays continuous at the join. The saved values take effect again when you return to an open path with moving notes.

## Three examples to try

### 1. Float notes from left to right

1. Add a Music Notes layer. Choose **Animate along route** and **Linear**.
2. Click the right arrow under **Direction (°)**. Start with **Note count** at `8`, **Size** at `48`, and **Speed** at `24`.
3. Turn on **Gentle float** and leave **Gentle rocking** off for now. Watch **Live Preview** to see whether the pace suits the image.

### 2. Make notes disappear behind a person

1. Start with a background image. Use **Add Image…** to add a cutout of a person with a transparent background.
2. Add **Music Notes**. Choose **Path** → **Path templates** → **Straight line**, then **Edit Path**. Double-click the line near the middle of the image to add an anchor and drag it up a little. Use its grips to shape a soft bend that crosses the person at shoulder height.
3. Select the image of the person under **Foreground layer**. Turn on **Enable depth changes** and set **At path start (0%)** to **In front of image layer**.
4. Add two change points. Try `35` and `65` as starting values. Choose **Behind image layer** after the first point and **In front of image layer** after the second. Adjust both percentages to suit where the curve crosses the person. To hide the staff lines as well, turn them on and choose **Notes and staff lines**.

### 3. Make notes grow as they come toward you

1. Choose **Animate along route**, **Path**, **Straight line**, **Open**, and **Forward**. If needed, use **Edit Path** and drag the end anchor down a little. The route now leads from higher up in the image toward the foreground.
2. Turn on **Perspective** and, starting with the default values, click **Swap start and end**. Check that **Size at path start (%)** is `30` and **Size at path end (%)** is `100`.
3. Let **Live Preview** play. The notes start small and gradually grow as they approach the end. If they get smaller in the preview, check **Forward** and both percentage values.

## If something looks different from what you expected

- **I can’t see any notes.** Check that the Music Notes layer is visible, **Note count** is above `0`, and **Opacity** is high enough. Also check for an opaque layer in front, that is above it in the list.
- **The notes aren’t moving.** Check **Live Preview**, **Speed**, and **Placement**. A freely placed or attached symbol stays in place. The Edit Canvas is always a still picture: no travel, hover or rocking, and a single symbol in its neutral pose.
- **Large notes barely get any bigger.** A small movement frame limits the visible size of moving notes and symbols attached to the path. Make the frame larger or try a smaller base size to make the perspective change easier to see.
- **The restart at the end of the path looks abrupt.** On a short path at high speed, the fade can be hard to see. Reduce **Speed** or lengthen the path. **Closed** paths have no end fade. Different depths at the start and end can still cause a visible change at the join.
- **The depth-change target is missing.** Choose an eligible, visible image layer. If the selected target is hidden or missing, the usual layer order applies. Single symbols have no **Depth changes** or **Perspective** controls.
- **A note briefly disappears while turning.** With **Vertical Axis (2.5D)**, even a raised note has no real thickness. Seen from the side, it becomes a line.
- **I want to start over.** **Reset to Defaults** restores the default settings and switches to **Linear**. It keeps the curve you drew and the movement frame; the curve runs forward again. Use **Save** to keep your finished scene.

[Back to the English editor guide](EDITOR.md) · [Technical documentation for Music Notes](../effects/MUSIC-NOTES.md)
