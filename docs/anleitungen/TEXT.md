# Text in Wupsy

[Deutsch](SCHRIFT.md)

With a text layer you put your own text on your wallpaper: as still lettering, as copies passing by, as single characters or along a path. The text can be flat with one color, carry a gradient, or look raised like gold, lacquer or engraved metal.

## Add a text layer

1. Open your wallpaper in the editor. For an image from the library, choose **Edit Wallpaper…**.
2. Click **+** next to **Layers / Effects** and choose **Text**. Lettering appears in the middle of the Edit Canvas.
3. Enter your own text under **Text** in the inspector. You see it on the **Edit Canvas** at once.

The text field takes exactly what you type. Automatic corrections and suggestions of macOS are off there. **Return** starts a new line, **Tab** moves to the next control, **Escape** leaves the field. What you type without a longer pause is taken back by one **⌘Z**. Pasted text loses its formatting.

## Font and style

Wupsy uses the fonts that are available and active on your Mac. These are the fonts of macOS and all fonts you installed yourself, for example with the **Font Book** app. Wupsy ships no font files and downloads none.

1. Click the button under **Font**. The list shows each font in its own lettering.
2. Type part of the name into **Search fonts**.
3. Click a font. It shows on the wallpaper at once, and the list stays open so you can compare. One **⌘Z** takes back everything you tried in one opened list.
4. Click **Done**. **Escape** or a click outside closes the list as well. Either way, the chosen font is already applied.
5. Under **Style**, choose a bold or italic style, for example.

A font you install while Wupsy is running appears the next time you open the list.

### When a font is missing

The wallpaper stores your text and the **name** of the font, not the font file. A [library backup](GUIDE.md#backup-and-restore) contains no fonts either. On another Mac, or after a font was removed, it can therefore be missing.

- **A font or style is missing:** Wupsy shows a substitute that is as similar as possible and names it in the inspector. Your choice stays stored. Install and activate the font again. If the substitute stays visible, reopen the wallpaper.
- **Single characters are missing:** macOS borrows them from another font. The inspector names the characters and the font.
- **Emoji** and other colored characters cannot be drawn. The inspector tells you so.

So keep special fonts yourself when you back up your library or move to another Mac.

## Size, lines and spacing

- **Font size:** from `4` to `1024`, measured in scene pixels.
- **Several lines:** Wupsy breaks the text only where you press **Return**.
- **Alignment:** **Left**, **Center** or **Right**. You see the difference when the lines have different lengths.
- **Line spacing:** `100`% is the spacing the font itself defines.
- **Character spacing:** Positive values spread the text, negative ones move the characters together.
- **Ligatures:** joins certain letter sequences such as “fi” into one shape if the font provides it.

**Alignment** and **Line spacing** are available for **Text at a fixed place** and **Moving copies**. For **Single characters**, **Character spacing** and **Ligatures** do not apply either.

## Arrangement and motion

Under **Arrangement** you choose how your text appears.

| Arrangement | Result |
| --- | --- |
| **Text at a fixed place** | The whole text stands at one place. |
| **Moving copies** | The whole text passes through the movement frame several times. |
| **Single characters** | Characters of your text move independently of each other. |
| **Along a path** | The text follows a curve in one line. |

The Edit Canvas shows the text as a still picture. **Live Preview** shows how it moves.

### Text at a fixed place and fixed rotation

On the Edit Canvas, drag the text to move it. A corner changes the font size, the round handle turns the text. Enter exact values under **Position X**, **Position Y** and **Rotation**. The position is the middle of the text, measured from the left and from the bottom.

Positive values of **Rotation** turn counterclockwise, from `-180` to `180`°. This rotation stands still. Floating, rocking and continuous rotation can be added to it. The light of raised text keeps its direction. In the other arrangements the value stays stored but has no effect.

### Moving copies and single characters

- **Number of copies** or **Number of characters** sets how many are under way at the same time, `128` at most. With `1`, a single one remains.
- **Movement direction** and **Speed** set where and how fast they move. `0`° points right, `90`° up.
- The frame on the Edit Canvas is the movement frame. Drag it to the place and size you want. The font size stays the same.
- The **Seed** sets the random distribution. The dice next to it shuffles again ([details](EDITOR.md#seed-and-dice)).

Many long copies cover each other. Start with a few.

### Floating, rocking and rotating

**Gentle float**, **Gentle rocking** and **Rotate continuously** are available in all arrangements except **Along a path**. You can combine them. For rotation, choose **Rotation axis**, **Duration of one turn** and **Rotation direction**. When text turns around the vertical axis, it briefly becomes a line when seen from the side, because it has no real thickness.

### Text along a path

1. Choose **Along a path**. The first time, a simple line is created.
2. Draw or edit the path with the same tools as for notes. They are described under [Draw your own Bézier path](MUSIC-NOTES.md#draw-your-own-bézier-path).
3. Move the text to its place with **Position on the path**. With a **Speed** above `0` it runs on from there.

Under **Characters on the path** you choose the shape of the characters:

- **Bent along the path:** The characters themselves follow the curve. This suits scripts with connected letters in particular.
- **Rigid:** Each character keeps its shape and is only turned. Characters that touch turn together.

On a path, line breaks become spaces; they are kept in the text. On an open path, **Perspective** lets you set different sizes for the start and the end.

In tight curves, characters can overlap or look distorted. Wupsy never changes your path by itself. A wider curve, a smaller font size, a little more **Character spacing** or smoothing the path anchors to reduce abrupt changes of direction helps. To do that, select the anchor in **Edit Path** and click **Smooth Anchor** ([Edit anchors and grips](MUSIC-NOTES.md#edit-anchors-and-grips)).

### Link the path with other layers

Text **Along a path** can share its path with other text layers, Music Notes, Particles with a Bézier path and Slime. This way, lettering and a row of notes can follow the same curve, for example. Link and unlink it from the context menu of the layer list. Shape changes then apply to every layer of the group. You still set the text, font, surface, **Characters on the path**, **Speed** and **Perspective** for each layer on its own.

- **Length of the path:** **Position on the path** is a share of the path length. When you stretch or extend the path, Wupsy converts the value so that the text stays at its place on the curve. Text that is longer than an open path runs straight on beyond its end.
- **Open and closed:** With Slime in the group, the path stays open. On a closed path, **Perspective** has no effect. Its values stay stored and apply again as soon as the path is open.
- **Changing the arrangement:** Linked text stays **Along a path**. If you choose another **Arrangement**, Wupsy first asks whether to remove the link. The path stays stored, and you find it again when you return to **Along a path**. Create the link again afterwards if you need it.
- **Resetting:** **Reset to Defaults** returns the text to a fixed place, so it asks first as well.

With **Cancel**, all settings and the link stay as they are. Everything else is in [Link paths](MUSIC-NOTES.md#link-paths).

## Color and gradient

**Text color** and **Opacity** set a single color. When you turn on **Gradient**, two colors take its place.

1. Choose the **First color** and the **Second color**. **Swap colors** reverses the gradient.
2. Choose the **Gradient type**.
3. With **Transition position**, set where both colors mix in equal parts. Higher values give the first color more room.

| Gradient type | Result |
| --- | --- |
| **Linear** | from one side to the other |
| **Radial** | from the middle outward |
| **Mirrored** | from the middle to both sides |

The **Gradient direction** says where the second color lies: `0`° right, `90`° up. A radial gradient does not have it.

### Each character or whole text

Under **Gradient applies to** you decide whether the gradient starts anew with **Each character** or runs over the **Whole text**. The same choice exists independently for the surface image (**Image applies to**) and the pattern (**Pattern applies to**). So a gradient can run over the whole text while a pattern repeats in every character. **Single characters** do not have this choice, because there each character carries its own picture.

Characters that touch count as one together. This mostly concerns connected scripts and a negative **Character spacing**.

## Surface and raised effect

Both sections work as for Music Notes. The full description is there, under [Give notes a texture](MUSIC-NOTES.md#give-notes-a-texture) and [Raised notes with light and material](MUSIC-NOTES.md#raised-notes-with-light-and-material).

- **Surface** puts an image on the text, such as marble or a photo of your own.
- **Raised Effect** gives it edges, light and material. This includes material presets, edge profiles, a shadow, a thicker outline and patterns that lie on the text (relief) or are cut into it (engraving).

For text, the following is different:

- **Automatic edge width** fits the edge to the stroke width of the font. Turn it off to set the **Edge width** yourself. Where a stroke is too thin, the edge becomes round.
- Gold, silver and copper also set the text color. A **Gradient** that is on keeps its colors and only gets the look of the material.
- All sizes refer to the font size. Very small text and very thin strokes hardly show edges and patterns. A bolder style, larger text or **Thicker Outline** helps.

## Reset values

- **One setting:** A small button appears next to every setting that differs from its default. It resets only that setting ([details](EDITOR.md#reset-single-settings)).
- **Reset Raised Effect** concerns only this section. Color, gradient, image and motion stay.
- **Reset to Defaults** concerns the whole layer. Your text, its place and a drawn path are kept; the path runs forward again. With a [linked path](#link-the-path-with-other-layers), Wupsy asks first.

You can undo every reset with **⌘Z**.

## Limits and memory

These limits apply to each wallpaper. Hidden layers count.

| What | Limit |
| --- | --- |
| Text layers | 16 |
| Text of one layer | 500 characters and 20 lines |
| Drawn characters | 4,096 in all text layers together, every copy counts |
| Graphics memory for text | 128 MiB for all text layers together, separate from the budget for images |

Wupsy computes a template for every different character shape. Equal shapes share one. So these need a lot of memory:

- many **different** characters, especially from several fonts
- large text and very thin styles
- connected scripts, because a joined word is one single large shape
- wide edges and thick outlines

If a change exceeds the limit, Wupsy does not apply it and gives the reason. Your previous text and all settings stay. Even a character that already occurs can be refused if it connects with another one or takes another form. Then use fewer different characters, a smaller font size or a bolder style.

If a **substitute font** needs more memory than the original one, Wupsy shows all text layers slightly coarser and tells you in the inspector. More is under [Resource limits](EDITOR.md#resource-limits).

## What is not possible yet

- Text along a path cannot run in front of an image in one section and behind it in another. Depth changes exist only for Music Notes and Particles.
- There is no automatic line break and no different formatting within one layer. For a word in another font or color, add a layer of its own.
- Raised text has no real thickness.
- Wupsy 0.11.1 and earlier cannot open a wallpaper with a text layer, even if the layer is hidden. The same goes for backups that contain such a wallpaper. Keep a copy beforehand if needed.

## Example: golden lettering on a curve

1. Add a text layer, enter a short word and choose a bold font.
2. Choose **Along a path** and, under **Path templates**, **Open arc**. Set **Position on the path** to about `50`% until the word sits in the middle.
3. Open **Raised Effect**, turn on **Use Raised Effect** and choose the **Gold** material preset.
4. Turn on **Shadow** so that the text stands out from the image.

## When something looks different than expected

- **No text is visible.** Check that a text is entered, the layer is visible and the **Opacity** is above `0`. Also check the order of the layers.
- **The text looks different from the chosen font.** Read the notice below the font. The font is probably missing on this Mac.
- **The text does not move.** Check **Live Preview** and the **Speed**. With **Text at a fixed place** and **Along a path**, the text stands still at first.
- **The gradient covers two letters at once.** They touch. Increase the **Character spacing** a little.
