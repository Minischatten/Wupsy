# Rain in Wupsy

[Deutsch](REGEN.md)

Rain lets white rain streaks fall across your wallpaper. It is a layer of its own, so you can place it behind a foreground, such as a window frame or a person, or in front of everything. By default it rains over the whole picture, and you can paint a mask to limit it to a part of the scene.

## Add Rain

1. Open your wallpaper in the editor. Click **+** next to **Layers / Effects** and choose **Rain**. It needs no selection.
2. The new layer appears at the top of the layer list and covers the whole scene. Watch **Live Preview**; the Edit Canvas shows only the arrangement of your layers, not the falling rain.
3. Select the layer to see its settings in the inspector.

## Set the look of the rain

| Setting | What it does |
| --- | --- |
| **Amount** | How many drops fall. The new layer starts at `150`. At `0` it does not rain. |
| **Speed** | How fast the drops fall. The new layer starts at `900`. |
| **Slant (°)** | How much the rain leans. `0` falls straight down; positive values lean to the right, negative values to the left. |
| **Drop 1–3: Length** and **Drop 1–3: Width** | Rain uses three drop shapes, mixed together. Set the length and the thickness of each shape. |
| **Seed** | Decides where the single drops fall, how near and how transparent they are and which shape they have. The dice next to it rearranges the rain ([details](EDITOR.md#seed-and-dice)). |

The sliders cover everyday values. You can type larger values into the number fields, for example more than `300` for **Amount** up to `2000`. Rain has no color setting: the streaks are white and more or less transparent.

## Put rain in front of or behind other layers

The layer order decides what the rain covers. Layers higher in the list can cover the rain. To let rain fall only in the background and pass behind a window frame or a person, drag the rain layer below that image in the layer list. To let it fall in front of everything, keep it at the top.

## Rain only where you want it

By default the rain covers the whole scene (**Full Area**). To limit it, select the rain layer and click **Brush**. The brush paints where rain appears. If the layer has no mask yet, the first stroke creates a new, black mask, so you paint the area where it should rain. Hold **Option** to erase. To erase from a full mask, first create a mask and fill it with **Fill Mask**.

The **Mask** menu offers **Create Mask**, **Fill Mask**, **Clear Mask**, **Import Mask…** and **Remove Mask**. **Full Area** removes the mask and lets it rain everywhere again. White mask areas receive the full rain, black none, gray a part of it. An imported mask uses the red channel of a color image and ignores transparency.

## Try it: rain outside the window

The values below are suggestions within the allowed ranges. Adjust them to your picture.

1. Place your room picture with the window frame at the top of the layer list, and the outdoor picture below it.
2. Add **Rain**. Drag it between the outdoor picture and the window frame.
3. Set **Slant (°)** to about `10`, so the rain leans a little to the right.
4. Raise **Amount** until it looks like steady rain, and check **Live Preview**.

## Reset to defaults

**Reset to Defaults** at the end of the inspector resets all rain values. The mask and the **Seed** are kept. One **⌘Z** undoes it ([details](EDITOR.md#reset-a-whole-effect)).

## Limits and good to know

- A wallpaper can hold up to **8,192 raindrops** in total. All rain layers count, including hidden ones and the margin just outside their areas. If a change would exceed it, Wupsy refuses it and asks you to reduce the amount, the drop size or the number of rain layers.
- Very small canvases cannot show visible rain within the supported amount range. A message tells you so.
- The masks of all Rain layers of a wallpaper use up to **32 MiB** together. Deleting a Rain layer or its mask relieves this limit. See [Resource limits](EDITOR.md#resource-limits).
- Rain is a visual effect only. Drops do not splash, collide or bend the picture.

## If something looks different from what you expected

- **I can't see any rain.** Check that **Amount** and **Speed** are above `0`, that the layer is visible, and that no opaque image lies above the rain layer in the list. If you painted a mask, check that it covers the area you expect.
- **The rain is cut off.** An image above the rain layer covers it. Move the rain layer higher in the list.
- **A change was refused.** You may have reached the limit of 8,192 drops. Reduce **Amount** or the drop sizes, or delete another rain layer.
- **I want the rain to fall at an angle.** Set **Slant (°)**.

[Back to the English editor guide](EDITOR.md) · [Technical documentation for Rain](../effects/RAIN.md)
