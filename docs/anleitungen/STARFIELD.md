# Starfield in Wupsy

[Deutsch](STERNENFELD.md)

Starfield adds a night sky of stars to your wallpaper. The stars can twinkle and drift slowly, shooting stars can streak across now and then, and an optional Milky Way adds a faint band of light. It is a layer of its own: it needs no image and works with any wallpaper.

## Add Starfield

1. Open your wallpaper in the editor. Click **+** next to **Layers / Effects** and choose **Starfield**. It needs no selection.
2. The new layer covers the whole scene with a rectangle of stars. Under **Layer name**, enter a name and confirm it with Return or **Rename**.
3. The Edit Canvas shows the stars and the Milky Way as a still picture, without twinkle, drift or shooting stars. Every change to their look appears there at once. **Live Preview** shows the motion.

## Place the sky

Select the layer to see its frame on the Edit Canvas. Drag the frame to move the starfield, or a corner to resize it. Hold **Shift** to change width and height independently. Rotation is not available. You can also enter **Region X**, **Region Y**, **Region width** and **Region height** in the inspector. The number of stars stays the same when you resize, and the size of each star does not depend on the size of the region, so a smaller region looks denser.

To keep stars out of the foreground, place the Starfield layer behind the images that should cover it, for example a landscape in front of a sky. Layers above the Starfield cover the stars.

## Shape the stars

| Setting | What it does |
| --- | --- |
| **Base color** | Opens the native color picker. Right-click the color field to copy and paste colors or HEX values ([details](EDITOR.md#copying-and-pasting-colors)). |
| **Star count** | How many stars the layer holds. |
| **Star size** | How large each star is. |
| **Brightness** | How bright the stars are. |
| **Color variation (0–1)** | How much the stars differ slightly from the base color. `0` makes all stars the same color. |
| **Seed** | Picks a different arrangement of stars. The same seed always gives the same sky. A new layer gets a random seed, and the dice button next to the field rolls a new one ([Seed and dice](EDITOR.md#seed-and-dice)). |
| **Horizontal drift (units/s)** and **Vertical drift (units/s)** | Let the whole sky drift slowly. Positive horizontal values move right, positive vertical values move up. A star that leaves the region on one side reappears on the opposite side, so the sky keeps its stars. Stars are shown only inside the region. |

### Twinkling

Turn on **Twinkling** to let the stars flicker. **Twinkle intensity** sets how strongly they flicker and **Twinkle speed (Hz)** how often.

## Add shooting stars

**Shooting stars** are off by default. When you turn them on, a shooting star streaks across the region from time to time.

- **Shooting stars per 10 minutes** sets the average rate, from `0` to `120`, fractions allowed. `1` means one every ten minutes on average, `10` one per minute, `0` none. The gaps between events vary.
- **Speed (units/s)**, **Tail length** and **Brightness** shape each streak.
- **Direction (°)** sets where they fly. Click one of the eight arrow buttons for a compass direction, or enter an exact angle. `0°` is right, `90°` up, `180°` left and `270°` down. The center arrow shows the actual angle. **Direction variation (±°)** lets each streak deviate to either side.

Shooting stars use the base color and move independently of the star drift. Two layers with the same seed have the same shooting stars at the same times, so choose different seeds for independent skies.

## Add a Milky Way

The **Milky Way** is off by default. Turn it on to add a faint band of light behind the stars.

- **Milky Way color** and **Milky Way seed** set its color and pattern. The Milky Way seed is independent of the star seed and has its own dice.
- **Position X (0–1)** and **Position Y (0–1)** place the band as fractions of the region. **Band width (0.03–1)** is a fraction of the region's shorter side.
- **Band angle (°)** turns the band counterclockwise: `0°` is horizontal, `90°` vertical.
- **Intensity**, **Structure** and **Dust lanes** shape only the Milky Way.

The Milky Way does not change the stars or shooting stars. It follows the star drift, and without drift or other animation it stays still.

## Try it: a still night with the odd shooting star

The values below are suggestions within the allowed ranges. Adjust them to your picture.

1. Add **Starfield**, drag its frame over the sky area of your picture, and set **Star count** to about `800`.
2. Turn on **Twinkling** and set **Twinkle intensity** to about `0.3`.
3. Turn on **Milky Way**, set **Band angle (°)** to about `30` and **Intensity** low.
4. Turn on **Shooting stars** and set **Shooting stars per 10 minutes** to `3`.

## Reset to defaults

**Reset to Defaults** at the end of the inspector resets stars, twinkling, shooting stars, the Milky Way and the area, including sections that are switched off. Both **Seeds** and the layer name are kept. One **⌘Z** undoes it ([details](EDITOR.md#reset-a-whole-effect)).

## Limits and good to know

- A wallpaper can have up to **8 Starfield layers** and **65,536 stars** in total, hidden layers included. If a change would exceed it, Wupsy refuses it and asks you to reduce the star count or delete a layer. See [Resource limits](EDITOR.md#resource-limits).
- A typed but unconfirmed name is not applied when you delete or duplicate with the mouse. Confirm the name with Return first.
- The macOS color panel can occasionally fail to pass a newly chosen color to the editor. If that happens, choose the color again.
- Without twinkling, drift or shooting stars, the layer is static.

## If something looks different from what you expected

- **I can't see any stars.** They appear only in Live Preview and on the desktop. Check **Star count** and **Brightness**, the layer's visibility, and whether an image above the layer covers them.
- **The stars look too sparse or too dense.** Change **Star count** or resize the region.
- **There are no shooting stars.** Check that **Shooting stars** is on and the rate is above `0`. They appear rarely at low rates.
- **I can't add another Starfield layer.** The limit is 8 layers or 65,536 stars together.

[Back to the English editor guide](EDITOR.md) · [Technical documentation for Starfield](../effects/STARFIELD.md)
