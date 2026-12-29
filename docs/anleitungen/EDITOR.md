[English](EDITOR.md) | [Deutsch](EDITOR.de.md)

# Native editor

This guide covers the wallpaper editor: layers, effects, saving and what to do when a limit or a saving problem stops you. Installing, the library, playback and playlists are in the [Wupsy user guide](GUIDE.md). Every effect has a guide of its own; see [Effects at a glance](#effects-at-a-glance). The editor's keyboard shortcuts are in [Keyboard shortcuts](SHORTCUTS.md#wallpaper-editor).

## Create or open

Create a native wallpaper in Wupsy or import a project folder containing scene.wss.json. Open the native wallpaper in the editor. Images and masks are user content; Wupsy does not supply personal reference wallpapers or convert external engine projects. An invalid project is an error, not a request to reconstruct missing files.

Importing the WSS project folder or its `scene.wss.json` entry uses the
relative paths in that manifest. If the same selection includes referenced
files or directories containing them, Wupsy imports that project once.
An independently selected image outside those references can still be
imported as an image wallpaper. The same rules apply to file selection and
drag-and-drop. If only part of a batch succeeds, the result lists the
imported wallpapers and the failed sources. A component associated with a
failed project is reported as unimported.

If a native wallpaper cannot be opened, the library shows the reason. Use
**Details** to inspect or copy the diagnosis. Only a higher WSS version or an
unknown feature suggests that a newer Wupsy version may help.


## Windows and switching

Wupsy has no Dock icon, also while you edit, and it does not appear in the
Command-Tab application switcher. Its own menu bar is not shown; the menu bar
keeps showing the previously used app.

- To find a covered editor, use Mission Control or the Wupsy icon in the menu
  bar: **Open Editors** lists every open editor, including never saved
  wallpapers. Equal names are numbered. Choosing an entry brings that editor to
  the front and restores it if minimized.
- **Command-W** closes only the active Wupsy window (editor, enlarged preview,
  Library or Settings), like its red close button. An editor with unsaved changes
  asks first; Cancel keeps it. Wupsy and desktop playback keep running.

## Layers

The layer list controls painter order and shows the front layer at the top: upper rows appear in front of lower rows. The effect rows of an image layer stay below it, indented, in processing order. Next to the visibility button, only image layers show a picture symbol; every effect layer (Music Notes, Text, Particles, Bubbles, Starfield, Storm, Rain, Cursor Trail, Fog, Slime and Slime Puddle) shows the FX mark without indentation, and image effects show it indented. A hidden layer shows no symbol. New layers appear at the top, and the arrow buttons, **Option-Up/Down** and drag and drop move layers in the visible direction. A wallpaper opens with the top layer selected; after deleting a layer, the one below it is selected, otherwise the one above. Revert to Saved keeps the selected layer if it still exists and otherwise selects the top layer; the transform mode belongs to the selected layer. The scene file keeps painter order, back layer first. Add image, Rain or Cursor Trail layers, reorder them, toggle visibility or delete layers while retaining a valid scene. Image transforms use logical canvas coordinates; image Add/Replace stores suitable JPEG input unchanged and normalizes everything else to independently owned PNG data (see [Adding and replacing images](#adding-and-replacing-images)). Replacing an image preserves the layer's existing transform/effect semantics rather than automatically resampling its fields.

Select a layer and press Return, or double-click its name, to edit it in place.
The current name is selected. Return or moving focus away accepts a valid name,
and Escape cancels. Names can repeat and must fit on one line with 1 to 256
characters after trimming leading and trailing spaces. Invalid input leaves the
previous name in place. Each changed name is one Undo step. The inspector and
layer pickers show the new name, and Save stores it with the scene.

An image layer’s **Opacity** slider goes from 0% to 100% in 1% steps. The
inspector displays the current percentage, and the Live Preview updates as you
drag. A continuous drag is one Undo step. The setting affects both Live Preview
sizes and the saved desktop wallpaper.

## Image rotation (rotate image layers)

Use this image animation to keep a motif rotating around its center or let it swing gently back and forth.

1. Under **Layers / Effects**, select the image layer containing your subject.
2. In the Inspector, open **Animation** below the image layer’s numeric fields and turn on **Enable rotation**.
3. Watch the motion in **Live Preview**. The static Edit Canvas still shows the base pose you can edit. It does not show the animation’s start angle either.

### Rotation axis and motion

Choose how the image moves under **Rotation axis**.

- **X** tilts the image around its horizontal center line. The image gets shorter.
- **Y** turns the image around its vertical center line. The image gets narrower.
- **Z** spins the image around its center in the picture plane. The front stays facing you.

With X and Y, the image disappears when exactly edge-on (90° or 270°). Its back then appears mirrored. If the image layer serves as a depth target for particles or music notes, for example, only its visible, opaque areas hide the parts of the effect behind it. When edge-on, the layer reveals everything behind it.

| Setting | Effect |
| --- | --- |
| **Motion** | **Continuous** keeps turning the image in the same direction. **Pendulum** swings it alternately to either side. |
| **Cycle duration (s)** | 0.25 to 300 seconds for one full turn or a complete swing back and forth. Longer cycles mean slower motion. |
| **Direction** | On Z, **Positive (+)** turns counterclockwise and **Negative (−)** clockwise. For a pendulum, this sets the initial direction of travel. On X and Y both directions can look identical with a 0° start angle. |
| **Start angle (°)** | −180° to 180° relative to the base pose. Continuous rotation starts at this angle. For a pendulum it sets the midpoint. |
| **Pendulum half range (°)** | Only available with **Pendulum**. Sets how far the image swings to either side of the midpoint, from 1° to 180°. Switching to **Pendulum** sets it to 35°. |

Save the wallpaper to keep the rotation. Turning off **Enable rotation** removes the animation on the next save. Turning it back on resets the values to Y, **Continuous**, 8 seconds, **Positive (+)** and 0°. Use **⌘Z** to undo turning it off and recover the previous values. **Reset to Defaults** sets the same values and leaves the rotation on. Wupsy 0.9.1 and earlier cannot open wallpapers with saved rotation.

### Three image rotation examples

1. **Spin an image around its center.** Choose Z, **Continuous**, 12 seconds, **Positive (+)** and 0°. The image makes one counterclockwise turn every 12 seconds.
2. **Turn a heart slowly.** Select a cutout heart on its own image layer. Set Y, **Continuous**, 20 seconds, **Positive (+)** and 0°. The heart is edge-on after 5 seconds and shows its mirrored back after 10 seconds.
3. **Rock a motif gently.** Choose Z, **Pendulum**, 6 seconds, **Positive (+)** and 0°. Set **Pendulum half range (°)** to 4°. The motif swings between −4° and +4° and returns to the midpoint after 6 seconds.

## Effects at a glance

Wupsy has fourteen native effects. Three act on an image layer; the others are layers of their own. To add an image effect, select an image layer, click **+** next to **Layers / Effects** and choose **Ripple**, **Clouds** or **Flow**. The other effects are in the same menu and need no selection. Effect layers can be hidden, renamed, reordered, duplicated, undone and saved like any other layer. Live Preview shows the motion; the Edit Canvas shows only the arrangement. Each effect has its own guide:

| Effect | Kind | Guide |
| --- | --- | --- |
| **Flow** | image effect: moves the image along directions you paint | [Flow](FLOW.md) |
| **Ripple** | image effect: distorts the image with moving waves | [Ripple](RIPPLE.md) |
| **Clouds** | image effect: drifting cloud patterns | [Clouds](CLOUDS.md) |
| **Fog** | layer: drifting mist you paint in | [Fog](FOG.md) |
| **Rain** | layer: falling rain streaks | [Rain](RAIN.md) |
| **Storm** | layer: lightning and flashes of light | [Storm](STORM.md) |
| **Starfield** | layer: stars, shooting stars and a Milky Way | [Starfield](STARFIELD.md) |
| **Music Notes** | layer: notes and staff lines along paths | [Music Notes](MUSIC-NOTES.md) |
| **Text** | layer: your own text, still, moving or along a path | [Text](TEXT.md) |
| **Particles** | layer: luminous points and stars with an optional light band | [Particles](PARTICLES.md) |
| **Cursor Trail** | layer: a ribbon behind the pointer | [Cursor Trail](CURSOR-TRAIL.md) |
| **Slime** | layer: threads, drops and flows of slime | [Slime](SLIME.md) |
| **Slime Puddle** | layer: a pool that reacts to drops | [Slime](SLIME.md) |
| **Bubbles** | layer: air and soap bubbles | [Bubbles](BUBBLES.md) |

Ripple, Clouds and Flow are stacked on an image layer and work one after another in list order; see [shared stack ordering and validation](../effects/COMMON.md). Painting a mask for an effect writes independent file generations and never changes the original file. The selected mask overlay belongs to the editor state; it is not a saved layer. Where an effect has a mask, the **Mask** menu offers **Create Mask**, **Fill Mask**, **Clear Mask**, **Import Mask…** and **Remove Mask**. The central [overview of all guides](GUIDE.md#guides-for-every-topic) lists everything in one place.

## Particles

Choose **+ → Particles** to add a visible layer. Open the sections in its inspector
by clicking anywhere on their headers.

- **Source** offers the whole scene, rectangle, point, straight line, and open or
  closed Bézier path. Select the layer to drag the frame, point and radius, or
  line endpoints on the Edit Canvas. For a Bézier path, use the shared
  [drawing and transform tools](MUSIC-NOTES.md#draw-your-own-bézier-path).
  **Copy Path** and **Paste Path** fit the shape proportionally into the target
  Bézier frame. Shapes can travel between Particles, Music Notes and Slime surface
  flow. Slime requires an open path. Layer settings stay with their own layer. Use **Paste at Original Position** from the arrow beside **Paste Path** to copy the source frame position and size as well. **Paste with Settings…** lets you choose placement, perspective and depth changes separately.
- **Distribution** controls particle count, even or random spacing and spread.
  On a line or curve, **Particle Spread Width** controls the cross-path area.
  The seed is a whole number from 0 to 4,294,967,295. Adding a layer and pressing
  the dice generate seeds. The dice first commits a valid open input. Undo
  restores that input after a roll, and a duplicate keeps the stored seed.
- **Motion** offers the modes for the current source. Whole scene, rectangle and
  point can use directed motion or gentle drift. A line can move along the path
  or in a chosen direction; a Bézier path uses along-path motion. All sources can
  be stationary. Selecting an incompatible source resets the motion mode to
  Stationary and clears an unsupported crosswise-motion toggle. Crossing from a
  line or curve to a non-path source also clears the light band, perspective and depth settings. Undo
  restores those values with the old source.
- **Appearance**, **Color** and **Glow and Twinkle** control the shape, size,
  opacity, color or gradient, blend mode, halo and twinkle. Twinkle can animate
  even stationary particles. The Edit Canvas shows their time-zero pose while
  Live Preview follows its own playhead.
- **Light Band** is available for a line or curve. It stays visible with zero
  particles. Set band thickness, independent color, opacity and halo separately
  from particle spread. Enable structure to choose fine grain or irregular
  openings. Both profiles use the layer seed.

### Particle perspective and depth

On a line or an open Bézier path, expand **Perspective** and set the scale at each
geometric end. It tapers particles, spread, halo and the structured light band.
Reversing travel keeps the same taper. A closed path uses a neutral scale.

For **Depth changes**, select a target image using Normal composition. Choose
the starting side and add up to eight marks with an explicit side after each.
Position the marks in percent in the inspector, or drag their numbered ticks
along the path. The path context menu also adds or removes marks. At crossings
the nearby branches keep their separate path positions.

The transparent parts of the target reveal the particles behind them. In Live
Preview, that coverage follows the animated image, including a mirrored back
or an edge-on view. The Edit Canvas shows the base image pose and the time-zero
particles. The light band follows the same depth marks even with no particles.

## Magnetic snapping

While you move an image layer on the Edit Canvas, it snaps to the left, right,
top and bottom canvas edges and to both canvas middle lines, each axis on its
own. It catches within 7 screen points and lets go beyond 11, at every zoom.
Magenta lines show the active targets. Snapping applies only to moving image
layers, not to scaling, rotating, other layer types or numeric fields.

The magnet button beside the zoom menu switches snapping on or off. Hold **⌘**
while dragging to suspend it; pressing or releasing the key works also while the
mouse rests. The arrow beside the magnet chooses the bounds:

- **Visible content** (default): pixels with an alpha value of at least 8 of 255
  count, including soft shadows and half transparent areas from that value on.
  Transparent margins are ignored, and the middle lines align the middle of the
  visible content. A rotated image snaps with its outermost visible pixels. A
  thin dashed frame shows the bounds in use during the move. An image without
  any visible pixel uses its full bounds.
- **Full image bounds**: the whole image including transparent areas; a rotated
  image uses the upright box around its corners.

Layer opacity, effects and effect masks do not change the bounds, and image
files are never cropped or changed. The visible content is determined once per
image in the background. A move that starts before this has finished does not
snap; the next one does. Both settings apply to all editors and are not stored
in the wallpaper.

## Live Preview and performance diagnostics

Use the gauge in Live Preview to open optional performance diagnostics. The
preview measures frame timings independently of desktop diagnostics. Expanded
details show Wupsy CPU and memory figures. Closing diagnostics stops sampling.

## Adding and replacing images

You can add an image as a new layer or replace the image of a layer. Wupsy decides on its own how the image is stored in the wallpaper; there is nothing to choose.

- **PNG, HEIC and TIFF** images are stored as PNG images, as before. A PNG stays a PNG.
- **A suitable JPEG photo** stays a JPEG inside the wallpaper. Wupsy does not compress it again, so it loses no further quality, and the file is usually much smaller than a PNG of the same picture. This applies to complete JPEG files with ordinary colors (sRGB or no color profile) and no rotation setting.
- **Other JPEG files** are stored as a PNG, as before: files with a rotation setting (the rotation is applied to the picture), another color profile, grayscale or CMYK colors, extra pictures such as the brightness data of newer phone photos, and files Wupsy cannot classify with confidence. This keeps the picture looking the way you see it.
- **Personal and unneeded information** such as the camera, the time, the location and small preview pictures is removed when Wupsy stores a JPEG this way, and from files stored as PNG. This is not a guarantee that a picture holds no personal information: the picture itself is not changed, and it can show recognizable content.
- **Your original file is never changed.** Wallpapers that already exist are not rewritten, and Wupsy does not convert images that are already in a wallpaper.
- **A JPEG file that is incomplete or damaged** is refused with a message, and nothing is added. Wupsy checks the structure of the file; it cannot find every defect inside the picture data.
- **The inspector** shows the format that is actually stored for the selected image layer (JPEG or PNG).

To paste a copied image, press **Command-V** outside a text or number field, or choose **Paste** from the **+** menu above the layer list. Wupsy accepts a single PNG, TIFF, JPEG or HEIC image representation. It uses the first clipboard item with a supported representation and prefers PNG, then TIFF, JPEG and HEIC within that item. The image is added in front, centered, selected and fitted to the canvas if necessary. Fitting changes its placement size only. Undo and Redo work as with a file import, and saving includes the image in the wallpaper.

The image import keeps transparency and full pixel resolution, with orientation applied where needed. It normalizes most images to 8-bit sRGB PNG, which uses lossless compression. Wide-gamut and HDR sources may lose color range or precision. Suitable JPEG data is stored without recompression. Use the separate **Paste Path** control for path JSON.

Limits on the size of images are in [Resource limits](#resource-limits).

## Duplicate a layer

Use **Duplicate Layer** in a layer row's context menu, or press **Command-D**
with a layer selected and focus outside a text field. The copy appears
directly above the source row in the list, in front of it, and becomes selected.
The copy retains the source placement and settings. Changes to a shared
image, mask or field use the usual independent asset generations. Undo and
Redo restore the layer and selection together. The copy of a layer with a
[linked path](MUSIC-NOTES.md#link-paths) belongs to the same group; linking and
unlinking are in the layer row's context menu as well.

## Resource limits

Wupsy limits what a wallpaper may contain so that editing, preview and playback stay dependable. An action that would exceed a limit is not applied. The message names the effect, the limit and what to change. Sizes in MiB are mebibytes (1 MiB = 1,048,576 bytes).

**Limits on the content** apply to the wallpaper as it is. Hidden layers count. Deleting content relieves these limits at once.

| What | Limit |
| --- | --- |
| Layers | 128 per wallpaper |
| Image effects | 32 per image layer and 256 effect passes per wallpaper (one for each Ripple, Clouds or Flow effect) |
| An image you add | one PNG, JPEG, HEIC or TIFF image of up to 8192 pixels per side and about 33.5 million pixels, in a file of up to 128 MiB |
| Decoded images | the pictures of a wallpaper, including Flow and Rain data, share a decoded-image budget of 128 MiB |
| Masks | the masks of all Ripple, all Clouds, all Rain and all Fog layers each use up to 32 MiB per wallpaper; large image layers have large masks |
| Starfield | 8 layers and 65,536 stars together |
| Storm | 8 layers |
| Music Notes | 16 layers and 512 notes together |
| Text | 16 layers with 500 characters and 20 lines each, together 4,096 drawn characters and 128 MiB of graphics memory, separate from the decoded-image budget ([details](TEXT.md#limits-and-memory)) |
| Particles | 8 layers, up to 1,024 particles per layer and 4,096 per scene. Count, size and halo also share a coverage budget. |
| Cursor Trail | 4,096 particles alive together (lifetime × emission rate) |
| Rain | 8,192 raindrops together, including the margin outside the areas |
| Slime | 16 Slime layers, 8 Slime Puddles, 64 drops falling at once and 32 flow segments at once in the scene |
| Bubbles | 8 layers and 512 bubble slots together |
| Save As | a copy of up to 512 MiB |

**Two session budgets** apply to the work you do in one editor session:

- **Temporary working files: 512 MiB.** It counts the images, masks and direction fields of the current state **and** of earlier Undo and Redo steps.
- **Flow direction fields and regions: 128 MiB**, shared by all Flow effects of the wallpaper. It also counts the data that Undo and Redo steps still hold.

These budgets do **not** shrink when you delete a layer, an effect or a mask, and Undo does not free them either, because Wupsy keeps the data of earlier steps until the editor is closed. If a message says a session budget is reached, **save the wallpaper, wait until saving has finished successfully, then close the editor and open it again**. The new session starts with an empty budget and the saved state; changes you did not save are lost, so close only after a successful save. If saving fails, do not close the editor; see [Saving problems and temporary files](#saving-problems-and-temporary-files). For a wallpaper that was never saved, use **Save** first.

**What to do when something is refused**

1. Read the message. It says which limit was reached.
2. For a limit on the content, reduce the amount, shorten a lifetime or delete a layer, an effect or a mask of that kind.
3. For a session budget, save successfully, then close and reopen as described above. Deleting content alone does not help.
4. The entry of an effect in the **+** menu can be disabled. A caption below the heading of the layer list names the cause: the image layer already has 32 effects, the wallpaper uses all 256 effect passes, or no image layer is selected. It disappears when the cause is gone. After a refused addition of another layer type, the message under the list disappears as soon as the same addition would work.
5. The messages for adding Fog, Clouds or Flow stay until the next successful addition, because the session budgets above are not relieved by deleting.

A file that is invalid or already beyond a limit when it is opened is reported as invalid data.

## Seed and dice

A **Seed** is the starting number of a random pattern. The same settings with the same seed always look the same. **Ripple** (under **Advanced settings**), **Clouds**, **Rain**, **Music Notes**, **Text** (moving copies and single characters), **Particles**, **Starfield** (stars and Milky Way separately), **Storm**, **Slime**, **Slime Puddle**, **Bubbles** and a **Cursor Trail** from an older project with random colors have a seed. Fog has no adjustable seed. A field appears only where the seed has an effect.

- **Type a number:** the field takes any whole number from `0` to `4294967295`.
- **Roll the dice:** the dice button next to the field sets a new random seed. It changes nothing else, the preview updates at once, and one **⌘Z** restores the previous seed. A valid number you have typed but not confirmed is applied first, as an undo step of its own. While a rejected input is open, the dice does nothing.
- **Add something new:** every layer and every Ripple or Clouds effect you add with **+** gets a random seed. The exception is Cursor Trail, whose new color gradient uses no randomness. Redo (**⇧⌘Z**) brings back the same seed.
- **Existing seeds stay:** opening, duplicating, Save As, restoring a backup and switching a preset change no seed.

## Numeric fields and Undo

Numeric fields keep their displayed spelling when focused. Empty/incomplete text is permitted while typing. Return and successful focus loss commit valid, finite, in-range input. After Return the field keeps the focus with its value selected: type the next value right away, or continue with Tab or Shift-Tab. Until you leave the field, keys such as Delete act on its text and not on the layer. Invalid text keeps an error hint and does not change the document; Escape restores the latest model value. German decimal commas are accepted; direct input retains supported Float/Double precision.

Display rounding does not round persisted parameters. Focus without a text change preserves the original internal value even if the label is rounded. Slider/model updates refresh untouched fields; a modified draft remains editable while its cancellation baseline follows the newer model. Only real model changes enter document Undo/Redo. Save validates pending editing before publication.

## Reset single settings

In every effect inspector and in the image rotation, a small button with a circular arrow appears next to a setting that differs from its default. It resets only this setting. The button disappears as soon as the default is back; nothing else in the inspector moves. This works for numbers, colors, menus and switches.

- **What the default is:** the value a newly added effect starts with. Some defaults depend on another setting. The numbers of **Bubbles**, for example, go back to the values of the chosen material, and the size of a frame goes back to that of your scene.
- **Undo:** one **⌘Z** brings back the previous value.
- **Keyboard and VoiceOver:** Tab reaches the button like any other control. Its name says which setting it resets. Afterwards the focus moves to that setting.
- **Rejected input:** while a number field holds a rejected input, the button changes nothing. Correct the input first or press Escape.

Some settings have no button on purpose, because there is no single default or because something of yours would be lost:

- images, textures, masks, drawn curves, change points, linked paths and chosen target layers
- your text, layer names and the **Seed**
- choices that rebuild several settings at once: **Material Preset**, the type of **Bubbles**, the **Source** of Particles and the **Arrangement** of text
- switches that discard their settings when turned off: **Enable rotation**, **Hover**, **Rocking** and **Spin** of text and the color gradient of Particles

## Reset a whole effect

Every effect inspector ends with **Reset to Defaults**. The button resets all settings of this effect at once, including those that are switched off, currently hidden or belong to another mode. Other layers and other effects of the same image layer do not change. One **⌘Z** brings everything back.

Your content is kept: images, masks, drawn paths, change points, layer names and links to other layers. The **Seed** is kept as well; only Music Notes and Text reset it too.

| Effect | Also kept |
| --- | --- |
| **Ripple**, **Clouds** | the mask |
| **Flow** | the painted directions and their area |
| **Rain** | the mask |
| **Storm**, **Starfield**, **Cursor Trail** | nothing else |
| **Bubbles** | the type, the painted birth places and the image layer for refraction |
| **Particles** | the source type, the drawn curve with its frame and link, the depth target and the change points |
| **Slime** | the drawn path with its link, the target puddle, the depth target, the change points and the **Cycle Offset** |
| **Slime Puddle** | the painted shape and the painted drain; with a painted shape also position, size and rotation |
| **Fog** | the mask |
| **Music Notes** | the drawn curve with its frame |
| **Text** | your text, its place and the drawn path |
| **Image rotation** | the rotation stays switched on |

- **Stored but not visible:** After the reset the basic setting of the effect applies again, and it does not show all content. A drawn curve appears again as soon as you choose the path for **Music Notes** or **Text**, or **Surface Flow** for **Slime**. The painted birth places of **Bubbles** and the custom shape of the **Slime Puddle** return with the matching choice. Paths then run forward.
- **Question first:** Only **Text** with a linked path asks first, because the reset unlinks it.
- **Refusal:** If the reset would exceed a limit, for example with rain or bubbles, nothing changes and the inspector says why.

## Copying and pasting colors

Every color field of the inspector has a context menu (right-click or
Control-click) with **Copy Color**, **Paste Color**, **Copy HEX Value** and
**Paste HEX Value**. A left click opens the color picker as before. This covers
Fog, Slime and Slime Puddle (color and reflection color), Music Notes (notes,
single note, both gradient colors and staff), Text (text color and both gradient colors), Starfield and Milky Way, Storm (bolt and illumination)
and both Cursor Trail colors.

**Copy/Paste Color** transfers the stored value without the eyedropper or HEX,
also between editor windows and scenes. Depending on the effect, Wupsy stores
colors in sRGB or linear sRGB. Within one model the value stays unchanged at
equal storage precision; a double precision value (Starfield, Storm) is rounded
accordingly in single precision fields. Between the models the sRGB transfer
function applies, with differences within single precision at most.

**HEX values** are for exchange with other applications and always mean sRGB
with 8 bits per channel, so the more precise stored color is rounded. Pasting
accepts `#RRGGBB`, `RRGGBB` and `#RGB`. Values with alpha are rejected because
the color fields have no transparency.

Pasting changes only the color, never opacity, gloss, refraction or intensity,
and is one Undo step. Copying changes nothing. If the clipboard does not fit,
the paste items are disabled.

## Rejected input

A value in the valid range that a Slime setting cannot take because of another
setting is not a rejected input in this sense. After you confirm it (Return, Tab
or leaving the field), the field returns to its previous value at once and can be
left normally. Wupsy then either offers to adjust the emission interval together
with your value ([Slime](SLIME.md#emission-interval-and-dependent-settings)) or
shows the reason in a red line directly below the field that refused the value, without a dialog. Nothing
changes in the document and nothing lands in the Undo list. Typing errors and
values outside the range behave as described below. The bubble radius fields work the same way: if the smallest radius would exceed the largest (or the reverse), Wupsy offers to set both to the entered value ([Bubbles](BUBBLES.md)).

While a numeric field holds invalid input, the document does not change. You can
correct the input, edit text inside that field, or discard changes. Playback,
frame stepping, preview size, scrolling and window and interface size keep
working, as do brush diameter and opacity.

- Save and Save As show "Cannot Save" and write nothing.
- Closing (button, Cmd+W, quit, restore) warns with Cancel and Close Without
  Saving; Return and Escape cancel, and Cancel keeps draft, focus and changes.
- Revert to Saved discards the draft and restores the saved version as one
  undoable step, without confirmation.
- Other layer, effect, control, picker and resource actions are refused quietly
  and the hint stays. Image and mask actions show "Action Not Possible" before
  any file panel. Tab and clicking another input field sound the standard alert.
- With a valid value in a focused field, the trash button and layer context menu
  first commit the value, then delete or duplicate.

Known behavior, unchanged:

- Cmd+D in a text field sounds the alert; Cmd+D and delete commands stay with
  text editing.
- Numeric fields have no text undo; Cmd+Z is the document command.
- A never saved wallpaper has no saved version, so Revert to Saved and Save As
  stay unavailable.
- A typed but unconfirmed Starfield or Storm name is not applied by mouse delete
  or duplicate (concluded from the code, not verified in practice).

## Canvas and preview

Use frame stepping for a frame-by-frame review of the paused preview. **Previous frame** and **Next frame** move scene time by one interval of the preview’s target frame rate. At 30 target FPS, each step is 1/30 second. The buttons flank playback in both the normal and expanded Live Preview. When the expanded Live Preview is active and paused, you can also press ← to step back one frame or → to step forward one frame. At the start of the scene, only the forward step is available. Every rapid click counts even if the preview skips some intermediate images. The first step that changes the time clears all Cursor Trail traces. Trails build again from new pointer input after playback resumes at the selected time.

The static Edit Canvas shows image layout without image effects, Rain or Trail. Slime, Music Notes, Text, Particles, Bubbles and Starfield appear there as a still picture. Live Preview renders the working native scene, using the same runtime as desktop playback. Pointer movement and preview time are not document edits. Parameter/structure changes can replace preview resources and clear transient trail history; pause/sleep/session gates do not rewrite the project.

## Save, Save As and close

Editing updates the working model. Save validates encoded JSON, referenced assets and loaded fingerprints, installs immutable assets first and atomically replaces scene.wss.json last. Save never chooses another desktop wallpaper; an already active matching UUID refreshes to the committed snapshot without changing playlist state.

Save As creates an independently owned managed project, limited to 512 MiB, with a new title/identity. Successful publication switches the same editor to clean B with empty Undo/Redo, leaving A and desktop/playlist references unchanged. If Save As fails, Wupsy removes the unfinished copy at once or, if that is not possible, tries again at a later start. A and your changes in the editor are kept.

After a successful Save, Wupsy removes files from the wallpaper's project that the saved state no longer uses, for example a replaced image. It does so only if it can safely tell that a file is no longer needed. If that is not possible yet, for example because another Wupsy process has the wallpaper open, the file stays, and Wupsy tries again at a later save or after the editor closes. Undo and Redo keep working until you close the editor, and a further Save after Undo puts the files back. Your original files outside the library are never touched. Files whose origin Wupsy cannot prove stay permanently, including some left by earlier versions.

Closing resolves unsaved changes. A library backup captures the saved state, not the [automatic drafts](#automatic-drafts) or Undo history. Restore resolves all editors and drains runtime before irreversible publication, then requires quitting/reopening. See [architecture](../ARCHITECTURE.md), [backup](../formats/BACKUP-FORMAT.md) and [restore](../formats/RESTORE-TRANSACTION.md).

Managed static images can be opened with “Edit Wallpaper…” as independent WSS drafts. First Save offers an additional scene (default) or replacement of the original entry. Reopening the same source focuses its existing editor session. Only single-image inputs are accepted; multipage TIFFs are rejected. Normalization uses eight-bit sRGB PNG, so HDR/wide-gamut fidelity is not preserved. Source provenance remains session-only and is not encoded in scene JSON.

Image replacement keeps the source UUID and its current library position, so favorites and playlist references remain valid. It validates the opening receipt (record and source-byte fingerprint), publishes an independent project, then atomically replaces library.json. Source rename/removal/replacement/content changes are conflicts; the draft can still be saved additionally. Duplicate display names remain allowed. Neither external nor old managed image bytes are deleted. Replacing is supported during wallpaper and playlist playback. Inactive replacements do not switch the desktop; the playlist uses the scene on its next regular turn. Active replacements stage new renderer windows before exchanging only matching UUID slots, preserving pause, playlist timer and shuffle state. A newer action takes priority. A failed desktop update leaves the saved scene committed and reports a warning; the prior renderer is retained when synchronous startup fails. A pending Apply is retargeted without creating a second request. Display changes can defer automatic handoff; the next activation uses the saved scene. Startup is not a guarantee of a first visible GPU frame. Ordinary creation and Save As keep their existing naming flow.

## Automatic drafts

While you edit a wallpaper, Wupsy keeps a draft of your unsaved changes in the background. If Wupsy ends unexpectedly, for example through a crash or because macOS does not wait for your answer at logout, you can continue from it. There is nothing to switch on, and there is no setting for it.

The draft does not replace **Save**:

| | Draft | Save |
| --- | --- | --- |
| Who starts it? | Wupsy, automatically while you edit | You |
| What changes in the library? | Nothing. The saved wallpaper stays as it is. | The wallpaper takes on your state. |
| How long does the result exist? | Until you save, discard your changes or undo all changes | Permanently |

Wupsy renews the draft about two seconds after your last change. If you keep editing without a break, this happens at least every ten seconds. A new wallpaper gets a draft only after your first change. Every open editor has its own.

### Status in the editor

Below the layer list you see where your changes stand:

| Status | Meaning |
| --- | --- |
| **All changes saved** | There is nothing to protect, so there is no draft either. |
| **Not saved · no draft yet** | The first draft of your changes is created within a few seconds. |
| **Not saved · updating draft…** | There is a draft. Your latest changes are still missing from it. |
| **Not saved · draft up to date** | The draft contains all changes you have applied. |
| **Automatic draft failed** | The draft could not be written. The status names the reason, and the notice also appears in the window title. |

If a draft fails, the previous one is kept, provided there was one. If there is too little free **storage space**, free some up. Wupsy tries again by itself, at growing intervals of at most five minutes. If Wupsy reports that a limit is exceeded, it tries again only after your next change. In both cases, save the wallpaper yourself to be safe.

### Restoring drafts

If Wupsy finds drafts at the start, the **Unsaved Drafts** window appears once. After that you can open it at any time from the Wupsy menu in the menu bar with **Unsaved Drafts…**. A number there shows how many drafts are waiting for your decision. For each draft you choose:

- **Restore** opens the draft in the editor. Only **Save** brings it into the library.
- **Discard…** deletes the draft for good after a confirmation. The saved wallpaper stays as it is.
- **Later** closes the window and keeps all drafts. They do not expire.

What opens depends on the saved original:

| Original | What opens |
| --- | --- |
| Unchanged | The wallpaper with your unsaved changes. **Save** updates it as usual. |
| Changed or replaced since | Your draft as a new wallpaper. The current original also opens in a second editor if it can still be opened. Wupsy does not merge them and overwrites nothing. |
| No longer available | Your draft as a new wallpaper. |
| Never saved | Your draft as a new wallpaper. |

A restored editor shows **Restored draft** in its window title until the next save. The earlier Undo history is not part of the draft; Undo starts again.

If you open a wallpaper that has a draft, Wupsy asks whether you want to restore the draft or open the saved original. If you open the original, the draft is kept.

A damaged draft or one from a newer version of Wupsy cannot be restored. It is shown as such and stays until you discard it.

### What a draft cannot do

- If Wupsy ends suddenly, the changes of the **last seconds** may be missing. After a power failure or a crash of the Mac, more can be lost.
- What is not applied yet is not part of the draft: an unfinished pen path, a brush stroke in progress or a value you are still typing.
- Drafts are not part of a [library backup](GUIDE.md#backup-and-restore), and Time Machine does not back them up. They do not protect against a failing drive either.
- So save important work yourself regularly. Wupsy cannot promise that every draft can be restored in every case.

## Saving problems and temporary files

While you edit, the editor keeps imported or replaced images, painted masks and direction fields in temporary working files in the system's temporary folder. A wallpaper that was never saved also lives there until then. **Save** copies the files into the wallpaper's project. Closing the editor or quitting Wupsy regularly removes the working files. After a crash, the next start of Wupsy removes leftovers that it can clearly identify as its own. Others stay, including those of earlier versions. That does not affect your changes: you find them in the [automatic drafts](#automatic-drafts), which are stored separately and stay until you save or discard them.

If such a file is missing, was changed or replaced, or cannot be read, or if the system runs short of resources (open files, storage or memory), the action fails with a message instead of writing wrong data. Wupsy does not know why a file is gone and never claims a cause. What the message says about your work depends on the action:

| Action | State of your work | What you can try |
| --- | --- | --- |
| **Save** | The last saved version is unchanged. The newer changes were not saved. | **Undo** or **Redo** to a state whose files still exist, or remove the affected layer, effect or mask. This loses editing steps or content and does not work in every case. If you close without saving and open the wallpaper again, you return to the last saved version and lose the unsaved changes. |
| **Save As…** | No copy was created. The original is unchanged and your changes stay in the editor. | The same as for Save. |
| First **Save** of a never saved wallpaper | Nothing has been saved yet, so there is no saved version at all. | Undo, Redo or removal as above. If the working files of the wallpaper itself are gone, nothing can be saved: create it again. |
| Another action (a mask stroke, painting directions, adding an image) | Nothing was changed. | The same ways out as for Save. |
| System resources used up | Nothing was changed; a Save leaves the last saved version as it was. | Free resources (for example disk space or other open apps) and try again. |

Good to know:

- A saved wallpaper keeps its last successfully saved state. After an unexpected end, newer changes exist only in the [automatic draft](#automatic-drafts), if Wupsy was still able to write it.
- Undo, Redo or removing a layer, effect or mask can help in some cases and can cost editing steps or content. Closing and reopening an already saved wallpaper returns to the last saved state. Neither is a general remedy, so use them only when the message points to a missing or unusable working file.
- If a mask stroke or a direction stroke is refused for lack of resources, the previous mask or field stays as it was.
- Saving often keeps the loss small if a problem occurs later.

## Interface size

Choose **Settings…** in the menu of the Wupsy menu bar icon, or open Settings
from the Library's three-dot menu. Under **Appearance**, set **Interface Size**
to 100%, 125% or 150%. The change applies at once, also while the Library, an
editor or a Wupsy panel is open, without reopening documents. It is an app
setting, not part of the wallpaper or its Undo history.

Text, controls and spacing grow. The Library's columns reflow, the editor's
inspector and layer list stay scrollable, and Canvas handles get larger. Canvas
zoom, wallpaper resolution and the Library's image preview size are independent
of it. Native menus, file pickers and system tooltips keep the system size.
