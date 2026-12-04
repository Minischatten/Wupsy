[English](EDITOR.md) | [Deutsch](EDITOR.de.md)

# Native editor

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

The layer list controls painter order and shows the front layer at the top: upper rows appear in front of lower rows. The effect rows of an image layer stay below it, indented, in processing order. Next to the visibility button, only image layers show a picture symbol; every effect layer (Music Notes, Starfield, Storm, Rain, CursorTrail, Fog, Slime and Slime Puddle) shows the FX mark without indentation, and image effects show it indented. A hidden layer shows no symbol. New layers appear at the top, and the arrow buttons, **Option-Up/Down** and drag and drop move layers in the visible direction. A wallpaper opens with the top layer selected; after deleting a layer, the one below it is selected, otherwise the one above. Revert to Saved keeps the selected layer if it still exists and otherwise selects the top layer; the transform mode belongs to the selected layer. The scene file keeps painter order, back layer first. Add image, Rain or CursorTrail layers, reorder them, toggle visibility or delete layers while retaining a valid scene. Image transforms use logical canvas coordinates; image Add/Replace normalizes PNG/JPEG/HEIC/TIFF input to independently owned PNG data. Replacing an image preserves the layer's existing transform/effect semantics rather than automatically resampling its fields.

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

## Image effects

Add Ripple, Clouds or Flow to the selected image, then select an effect to edit its
controls. See [shared stack ordering and validation](effects/COMMON.md), including
the distinction between slider convenience ranges and valid stored values.

- [Ripple](effects/RIPPLE.md): displacement, movement and spatial structure controls.
- [Clouds](effects/CLOUDS.md): noise, coverage, tone and supported inspector controls;
  see that contract for the initial mask and retained optional fields.
- [Flow](effects/FLOW.md): transport controls, direction painting and region semantics;
  see that contract for neutral insertion state, painting/erasing and atomic Undo.

Select an effect to inspect/edit its mask where supported. Scalar mask painting writes
independent generations, never the original file. The selected overlay is editor state;
it is not a persisted visual layer.

## Music Notes

The [Music Notes user guide](anleitungen/MUSIC-NOTES.md) shows how to animate
notes, draw your own paths, and set up depth changes and perspective.

If a native wallpaper cannot be opened, the library shows the WSS failure
reason. Use Details to inspect or copy the diagnosis. Higher WSS versions
and unknown features can indicate that a newer Wupsy version may help.

## Live Preview and performance diagnostics

Use the gauge in Live Preview to open optional performance diagnostics. The
preview measures frame timings independently of desktop diagnostics. Expanded
details show Wupsy CPU and memory figures. Closing diagnostics stops sampling.

## Duplicate a layer

Use **Duplicate Layer** in a layer row's context menu, or press **Command-D**
with a layer selected and focus outside a text field. The copy appears
directly above the source row in the list, in front of it, and becomes selected.
The copy retains the source placement and settings. Changes to a shared
image, mask or field use the usual independent asset generations. Undo and
Redo restore the layer and selection together.

## Resource limits

Layers, stars, notes, CursorTrail particles, raindrops, image effect passes and
mask memory are limited per wallpaper. An action that would exceed such a limit
is not applied; the message names the effect, the limit and what to change.
Technical details follow where useful. A file that is invalid or already beyond a
limit is still reported as invalid data when it is opened.

## Slime

The [Slime user guide](anleitungen/SLIME.md) covers all modes, the Slime Puddle
and examples to try.

Choose **Slime** in the layer add menu. Select the layer and drag its resting
anchor in the Canvas. The transform handles resize and rotate the
attachment to match the surface. The fall direction stays relative to the scene.
Anchor X and Y in the inspector allow precise placement. X increases rightward,
Y upward. Use Live Preview to watch the full cycle while adjusting material
color, opacity, gloss, size, filament width and length, cycle speed, drop size,
fall direction and fall distance. Fall distance is measured from the anchor
center to the drop endpoint along the fall axis. Filament length, base width
and release diameter also use scene-image pixels and remain independent of
the attachment size. Slime layers can be named, hidden, reordered, undone,
and saved through the usual layer tools. See the [Slime contract](effects/SLIME.md).

**Refraction** and **Strength (%)** in the material settings of a Slime or Slime
Puddle layer distort the scene content behind the material along its surface
shape (off by default, strength 0–100 %, default 50 %). The strength is greyed
out while Refraction is off and keeps its value. Only what lies behind the layer
in the layer list is distorted. See [Light refraction](effects/SLIME.md#light-refraction).

Surface Flow, the third mode, lets one material segment run along a path. The
first switch creates a straight path over the whole image. Outside path
editing, drag the movement rectangle to move it, and drag a corner or edge to
resize it. Choose Edit Path to drag anchors and grips, double-click the curve
to add an anchor, press ⌫ or ⌦ to remove one, or use Smooth Anchor. Path
Direction sets at which end the material starts. Only open paths are possible.
Path Templates offers a straight line and an open arc, three quarters of a
circle. Flow Speed, Flow Width, Segment Length, Head Bulge, Tail Taper and
Irregularity shape the segment. At speed 0 it rests in the middle of the path.
The editing Canvas shows that resting segment; use Live Preview to watch it
flow.

Perspective, below the path controls, changes the size from the start to the end
of the path. Width, segment length and flow speed shrink or grow together, and
so does the drop. Attenuate Material by Size lets small parts become more
transparent and less glossy; switch it off to keep them as at 100%. The editing
Canvas shows example segments along the path.

Depth Changes works as for Music Notes: choose a foreground image layer, the side
at the path start and up to eight change points, and the flow passes behind and in
front of the image. On the editing Canvas, numbered ticks mark the change points
of the selected layer.

End Behavior sets what happens at the end of the path. Shrink lets the material
contract and vanish. Drip forms a falling drop from it, set by Drop Size, fall
direction and Fall Distance from Path End. With Width Variation the drop varies
with its segment.

Timing works as for the falling modes. Automatic Cycle shows one segment at a
time, with an optional extra wait. With Emission Interval timing a new segment
starts after every interval, so several run along the path; the inspector shows
the minimum for the current path and speed. Interval Variation, Width Variation
and the Seed make the rhythm and widths less regular.

For a less regular rhythm, set Interval Variation (±%) with Emission Interval,
or Extra Wait, max. (s) with Automatic Cycle. The inspector shows the required
minimum and the actual spacing. A Seed field appears while the timing varies.
Equal settings with equal seeds, including duplicated layers, run identically;
change the seed for a different pattern.

Drop Size Variation (±%) gives each drop its own diameter around Drop Size in
both modes and timings. The inspector shows the actual range and the same Seed
field. Filament width and drop times are unaffected.

In both modes, Spawn Region selects Point or Rectangle. In a rectangle each
filament or drop starts at its own seeded position with its own pad, which
fades in and out; a hanging filament retracts before its pad fades. The Canvas shows the region as a dashed outline: drag it to move it, use
the corner handles for width and height and the rotation handle to turn region
and pad. Pad size is then set only in the inspector.

## Fog

Choose Fog from the layer add menu. Fog starts with a black mask, an active
brush and a frame around the full scene. Paint to reveal it or hold Option
while painting to erase coverage. Selecting unmasked fog shows a full-coverage mask overlay without creating a mask.
The first stroke starts from full coverage. Removing a mask restores this view. The blue overlay follows the current height
and soft fade while the mask and frame stay fixed to the scene. The mask
menu supports importing, filling, clearing and removing the mask. Reset to
Defaults restores the fog settings and preserves the mask.
Reorder the fog layer to control foreground occlusion. Set density, softness, structure scale and height
in the inspector. Use the native macOS color picker to choose the fog color.
Set drift with the eight direction buttons, the speed slider or the numeric X/Y
fields. The speed readout follows the slider as you drag. Live Preview may skip
intermediate positions. Releasing the slider applies the final drift as one Undo
step. See the [Fog contract](effects/FOG.md).

## Rain and Cursor Trail

[Rain](effects/RAIN.md) is a separate rectangular scene layer. Adjust its region
and rain controls, and place it between images for foreground occlusion. The Rain
contract defines profile actions, insertion defaults and density/count semantics.

[CursorTrail](../WSS-TRAIL.md) is a procedural layer controlled by the local pointer
in live preview/playback. Its contract defines controls, defaults, explicit palette
conversion and proportional lifetime/fade edits.

## Numeric fields and Undo

Numeric fields keep their displayed spelling when focused. Empty/incomplete text is permitted while typing. Return and successful focus loss commit valid, finite, in-range input. Invalid text keeps an error hint and does not change the document; Escape restores the latest model value. German decimal commas are accepted; direct input retains supported Float/Double precision.

Display rounding does not round persisted parameters. Focus without a text change preserves the original internal value even if the label is rounded. Slider/model updates refresh untouched fields; a modified draft remains editable while its cancellation baseline follows the newer model. Only real model changes enter document Undo/Redo. Save validates pending editing before publication.

## Copying and pasting colors

Every color field of the inspector has a context menu (right-click or
Control-click) with **Copy Color**, **Paste Color**, **Copy HEX Value** and
**Paste HEX Value**. A left click opens the color picker as before. This covers
Fog, Slime and Slime Puddle (color and reflection color), Music Notes (notes,
single note and staff), Starfield and Milky Way, Storm (bolt and illumination)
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

While paused, **Previous frame** and **Next frame** move scene time by one interval of the preview’s target frame rate. At 30 target FPS, each step is 1/30 second. The buttons flank playback in both the normal and expanded Live Preview. At the start of the scene, only the forward step is available. Every rapid click counts even if the preview skips some intermediate images. The first step that changes the time clears all CursorTrail traces. Trails build again from new pointer input after playback resumes at the selected time.

The static Edit Canvas shows image layout without effects, Rain or Trail. Live Preview renders the working native scene, using the same runtime as desktop playback. Pointer movement and preview time are not document edits. Parameter/structure changes can replace preview resources and clear transient trail history; pause/sleep/session gates do not rewrite the project.

## Save, Save As and close

Editing updates the working model. Save validates encoded JSON, referenced assets and loaded fingerprints, installs immutable assets first and atomically replaces scene.wss.json last. Save never chooses another desktop wallpaper; an already active matching UUID refreshes to the committed snapshot without changing playlist state.

Save As creates an independently owned managed project, limited to 512 MiB, with a new title/identity. Successful publication switches the same editor to clean B with empty Undo/Redo, leaving A and desktop/playlist references unchanged. Failed library publication may leave a complete unreferenced project; no automatic garbage collection is performed.

Closing resolves unsaved changes. Native backup captures saved state, not dirty editor drafts or Undo history. Restore resolves all editors and drains runtime before irreversible publication, then requires quitting/reopening. See [architecture](ARCHITECTURE.md), [backup](../BACKUP-FORMAT.md) and [restore](../RESTORE-TRANSACTION.md).

Managed static images can be opened with “Edit Wallpaper…” as independent WSS drafts. First Save offers an additional scene (default) or replacement of the original entry. Reopening the same source focuses its existing editor session. Only single-image inputs are accepted; multipage TIFFs are rejected. Normalization uses eight-bit sRGB PNG, so HDR/wide-gamut fidelity is not preserved. Source provenance remains session-only and is not encoded in scene JSON.

Image replacement keeps the source UUID and its current library position, so favorites and playlist references remain valid. It validates the opening receipt (record and source-byte fingerprint), publishes an independent project, then atomically replaces library.json. Source rename/removal/replacement/content changes are conflicts; the draft can still be saved additionally. Duplicate display names remain allowed. Neither external nor old managed image bytes are deleted. Replacing is supported during wallpaper and playlist playback. Inactive replacements do not switch the desktop; the playlist uses the scene on its next regular turn. Active replacements stage new renderer windows before exchanging only matching UUID slots, preserving pause, playlist timer and shuffle state. A newer action takes priority. A failed desktop update leaves the saved scene committed and reports a warning; the prior renderer is retained when synchronous startup fails. A pending Apply is retargeted without creating a second request. Display changes can defer automatic handoff; the next activation uses the saved scene. Startup is not a guarantee of a first visible GPU frame. Ordinary creation and Save As keep their existing naming flow.

## Storm

Choose **Storm** in the layer add menu for lightning. Enter a name under
**Layer name** and apply it with Return or **Rename**. **Visible lightning**
switches the bolt, and **Lightning color** opens the native macOS color picker.
Numeric fields set **Position X** and **Position Y**, **Direction (°)** (0° points
down, 90° right), **Length**, **Spread**, **Bolt Thickness**, **Glow width**,
**Brightness**, **Branch depth (0–3)**, **Event interval (s)**,
**Pulse duration (s)**, **Flashes (1–3)**, **Pulse gap (s)** and **Seed**. Pulses
are displayed for at least 0.05 s, and a complete event must fit within 75% of
its interval. Accepted edits use document Undo/Redo.

**Storm illumination** is an independent switch, off for new layers and old
projects, with its own **Light color**, **Light intensity (EV)** and
**Shadow lift**. It follows the same event timing as the bolt, also while
**Visible lightning** is off, and brightens the complete wallpaper including
foreground layers.

Selecting Storm shows a frame on the static Edit Canvas: drag it to move it, use
the corners to scale length and spread (Shift: independent axes), or the round
handle to rotate. Lightning appears only in Live Preview and desktop playback;
branches and glow may reach beyond the frame. See [Storm](effects/STORM.md) for
bounds, timing and compatibility.

## Starfield

Choose **Starfield** in the layer add menu. It adds a seeded rectangular sky
that first covers the whole canvas. Enter a name under **Layer name** and apply
it with Return or **Rename**. **Base color** opens the native color picker, and
**Twinkling** switches the flicker set by **Twinkle intensity** and
**Twinkle speed (Hz)**. Numeric fields set **Region X**, **Region Y**,
**Region width**, **Region height**, **Star count**, **Star size**,
**Brightness**, **Color variation (0–1)**, **Seed**,
**Horizontal drift (units/s)** and **Vertical drift (units/s)**.

Select the layer to move or resize its frame on the Edit Canvas (Shift:
independent axes); rotation is unavailable. The stars appear in Live Preview and
desktop playback, while the editing canvas shows only images and the frame.

The **Milky Way** section is off by default and has its own **Milky Way color**
and **Milky Way seed**. **Position X (0–1)** and **Position Y (0–1)** are
fractions of the region, **Band width (0.03–1)** is a fraction of its shorter
side, and **Band angle (°)** is counterclockwise (0° horizontal, 90° vertical).
**Intensity**, **Structure** and **Dust lanes** affect only the Milky Way. It
leaves the star and shooting star distributions unchanged and follows the star
drift periodically; with no other animation it remains static.

**Shooting stars** are off by default. **Shooting stars per 10 minutes** takes
0…120, fractions allowed: 1 means one event per ten minutes on average, 10 one
per minute and 0 none. The scene file keeps rates per minute. Further fields are
**Speed (units/s)**, **Tail length**, **Brightness**, **Direction (°)** and
**Direction variation (±°)**, applied to both sides. Eight arrow buttons select
compass directions, while the degree field and the center arrow show
intermediate angles exactly: 0° right, 90° up, 180° left, 270° down. Shooting
stars use the base color and move independently of the star drift. See the
[Starfield contract](effects/STARFIELD.md).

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
