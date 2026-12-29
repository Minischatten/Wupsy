# Text layers

State: implemented and accepted for 0.12.0 including the editor, not yet released. User guide: [English](../anleitungen/TEXT.md),
[Deutsch](../anleitungen/SCHRIFT.md). Written text is drawn with the fonts of this Mac by the surface code of [raised
Music Notes](MUSIC-NOTES.md#raised-notes): motif fields, edges, light, shadow, outline, surface images and patterns.

## Fonts

- Only fonts that macOS offers and that are active, by PostScript name. Wupsy ships, downloads, installs and
  embeds no fonts. Scenes and backups hold the text and the font name, never font files, contours or fields.
- A missing font is drawn with the nearest style of the same family, otherwise of Helvetica Neue: weight, slant and
  width are read from its stored names. Missing characters come from the font macOS suggests. Both are reported, the
  stored name stays as chosen.
- Fonts activated or removed while Wupsy runs are noticed. New requests use them; a picture already drawn stays until
  the next change or reload.
- Color fonts and emoji are not drawn and are reported.

## Typesetting and arrangements

Core Text sets the lines with kerning and optional ligatures. Touching characters share one field, so connected
scripts keep one contour. The same applies to characters that touch by chance or through a negative character
spacing: images, patterns and gradients per character treat them as one. Lines break only at line feeds.

| `arrangement` | Drawn |
|---|---|
| `block` | The complete text once, up to 20 lines, at a fixed angle. It can hover, rock and turn as a whole |
| `copies` | The complete text several times, each copy moving as a whole, also with several lines |
| `characters` | Single characters moving independently, like notes |
| `path` | One line along the path, `bent` (default) or `rigid`. Line feeds become spaces. Tight curves are not corrected |

The fixed angle (`rotation`, −180…180°, counterclockwise) turns the block around the middle that its position names
and is added to rocking and turning; light keeps its direction on the canvas. The other arrangements keep the value
without using it.

Order: single characters are drawn one after another like notes. Complete text draws all shadows first, then the
faces, copy by copy. Translucent text with a shadow or outline is drawn as a group with one opacity. Within a
group the shadow of a copy does not fall on earlier copies.

## Edges and areas

Without `relief.width` the edge follows the measured stroke width of the font: 60 % for round, 18 % for bevel and
rim. Images and patterns belong to each character or continue over the whole text, chosen separately. Edges only a
few pixels wide are lit at four places per pixel.

## Color gradient

`WSSColorGradient` knows nothing about text; [Music Notes](MUSIC-NOTES.md#color-gradient) use it too. An optional
gradient replaces the text color as the base color, below material, light, image and pattern:

- Two colors, `linear`, `radial` (ellipse that touches the sides) or `mirrored` (from the middle to both sides).
- Angle 0…360° (0° right, 90° up; not for radial) and the position of the middle tone, 0…100 %. The ends stay pure.
- For each character or over the whole text, independent of the areas of image and pattern.
- Single copies and characters carry their gradient along. Changes only set shader values, no field is computed.
- A material preset sets metal and gloss and the stored text color, not the gradient.

## Editor

- New layers: "Text" in Helvetica Neue Bold, one fifth of the canvas height, still, in the middle. The first change to
  copies sets 3 copies, to single characters 12; both can go down to 1.
- Typing shows at once. A pause of 1.5 seconds ends an Undo step. Return makes a line, Tab leaves the field.
- The field takes text as typed. Suggestions, completion and corrections of macOS are off; automatic capital letters and a
  period for two spaces are turned down, since they would be a second change after the key.
- The font list shows each family in its own font and stays open while trying fonts, one Undo step per opening. Family
  changes keep the nearest style. "Done", Escape and a click outside close it; after the first two the focus returns to
  the font button.
- SwiftUI reports a chosen font while it updates the list. `chooseTextFontLater` applies it to its layer after that
  update; saving, Undo, another selection or closing the editor finish it first.
- On the canvas still text is moved, scaled by its corners (font size) and turned by the round handle of images. The
  frame turns with it. Copies and characters show their movement
  rectangle, path text the shared path tools without depth.
- Single settings follow the [shared reset rules](COMMON.md#reset-to-defaults). "Reset to Defaults" keeps text, place
  and path; the path direction returns to forward.
- Relief, surface and pattern use the inspector controls of Music Notes through `WSSMaterialLayer`.

## Path link

Text along a path is a member of [path groups](../formats/WSS-SCENE-FORMAT.md#path-groups) like Music Notes, Bézier
Particles and Slime, as source and target, with the shared
[group tools and lifecycle](MUSIC-NOTES.md). There is no own mechanism for text.

- Shared are anchors, open or closed and the movement rectangle. Text, font, size, surface, letter form, direction, speed
  and perspective stay with each layer. `position` is a share of the path and moves with the depth points of the others.
- Only the arrangement `path` has a path to share. Another arrangement and "Reset to Defaults" ask first and then unlink
  and change in one Undo step (`requestTextArrangement`, `requestTextReset`). Without the confirmation the document
  throws `WSSPathLinkRefusal` and changes nothing. The path stays stored for a return.
- Perspective has no effect on a closed path and stays stored. Text longer than an open path runs straight on beyond its
  end, as without a link.
- A changed path is only a new placement. No field is computed and the memory need stays the same.

## Fields and memory

- Fields have 256 or 512 texels per font size, depending on stroke width, drawn size and edge.
- Identical fields are shared by all layers, displays and previews of the process and released with their last user.
- Changed texts are prepared in the background while the old picture stays. Only new shapes are computed.
- At most 2 Mi texels are computed at the same time. The working memory is about 60 bytes per texel. macOS keeps
  it with the process for the next computation.
- All fields of a scene may use 128 MiB, separate from the 128 MiB for images. There is no limit per layer. The need is
  known before anything is computed.
- The editor refuses a change that would exceed it, keeps all settings and the picture, and says why with the warning
  notice of refused choices (`WSSWarningNotice`). It never lowers the quality while editing.
- A stored scene can exceed it when a substitute font needs larger fields. Then all fields get fewer texels until they
  fit, and the inspector says so. Changes that do not need more memory stay possible.

Limits: 16 layers, 500 characters and 20 lines per layer, 4,096 drawn characters per scene.

Not included, noted as [later extensions](../FUTURE-IDEAS.md#text-and-letter-layers): depth changes along a path.
