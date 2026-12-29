# Clouds in Wupsy

[Deutsch](WOLKEN.md)

Clouds lets soft cloud patterns drift over an image, for example across a sky, a mountain range or a night scene. Wupsy creates the clouds itself, so you need no extra picture. The effect brightens or shades the image where clouds appear. You decide where they appear by painting a mask.

## Add Clouds and paint where they appear

1. Open your wallpaper in the editor and select the **image layer** that should get clouds.
2. Click **+** next to **Layers / Effects** and choose **Clouds**. The effect appears indented below the image layer.
3. A new Clouds effect starts with a **black mask**, so no clouds are visible yet. Either click **Brush** and paint the area where clouds should appear, or open the **Mask** menu and choose **Fill Mask** to let clouds cover the whole image.
4. Watch **Live Preview**. The Edit Canvas shows only the arrangement of your layers; the drifting clouds appear in Live Preview and on the desktop.

Hold **Option** while painting to erase. Erasing removes the paint completely, even at a low opacity. Hold **Space** to pan the view.

## Shape the clouds

| Setting | What it does |
| --- | --- |
| **Horizontal speed (px/s)** | How fast the clouds drift sideways. Positive values move right, negative values left. |
| **Vertical speed (px/s)** | How fast they drift up or down. Positive values move down. |
| **Intensity** | How strongly the clouds show. At `0` they are invisible. |
| **Density** | How much of the painted area the clouds cover. Low values give a few scattered clouds, high values an almost closed cover. |
| **Brightness** | The tone of the clouds, from dark (`0`) to white (`1`) and a little brighter (up to `2`). It changes the tone, not the opacity. |
| **Primary scale** | The size of the cloud structures. Larger values give larger clouds. |
| **Seed** | Decides the shape and position of the clouds. The dice next to it gives a new pattern with otherwise unchanged settings ([details](EDITOR.md#seed-and-dice)). |

The sliders cover everyday values; you can type larger ones into the number fields. A slow drift of `5` to `20` px/s is a calm range to start with. If a Clouds effect in an existing scene already has a second cloud field, its speeds appear as **Secondary horizontal speed (px/s)** and **Secondary vertical speed (px/s)**.

## Control the mask

The **Mask** menu offers **Create Mask**, **Fill Mask**, **Clear Mask**, **Import Mask…** and **Remove Mask**. Use soft brush edges for gentle transitions, and a low brush **Opacity** for thin cloud banks. White mask areas receive the full effect, black areas none, gray areas part of it. An imported mask uses the red channel of a color image and ignores transparency.

## Try it: clouds over a mountain sky

The values below are suggestions within the allowed ranges. Adjust them to your picture.

1. Add **Clouds** to the mountain picture and click **Fill Mask**.
2. Click **Brush** and, holding **Option**, erase the clouds from the mountains themselves, so they only drift across the sky.
3. Set **Horizontal speed (px/s)** to `10` and **Vertical speed (px/s)** to `0`.
4. Set **Intensity** to about `0.4` and **Density** to about `0.5`, then adjust **Primary scale** until the clouds suit the picture. Check **Live Preview**.

## Reset to defaults

**Reset to Defaults** at the end of the inspector resets all values of this clouds effect. The mask and the **Seed** are kept, and so are the other effects of the image. A second cloud field from an older wallpaper is removed, because new clouds have none. One **⌘Z** undoes it ([details](EDITOR.md#reset-a-whole-effect)).

## Limits and good to know

- Clouds, Ripple and Flow share the effect limits: up to 32 effects per image layer and 256 effect passes per wallpaper. Hidden layers count.
- Each Clouds effect has a mask as large as its image layer. The Clouds masks of a wallpaper use up to **32 MiB** together. Removing a Clouds effect or its mask relieves this limit. See [Resource limits](EDITOR.md#resource-limits).
- Clouds adds light and shade to the image. It is not a physical cloud model, and it does not make the image transparent.

## If something looks different from what you expected

- **I can't see any clouds.** The new mask is black. Paint with **Brush** or choose **Fill Mask**. Also check that **Intensity** and **Density** are above `0`.
- **The clouds don't move.** Both speeds may be `0`. Motion appears only in Live Preview and on the desktop.
- **The clouds look too dark or too bright.** Change **Brightness**. White is the limit of what the display can show.
- **I can't add Clouds.** The **+** entry is grayed out when no image layer is selected or a limit is reached. A caption below the layer list names the cause.

[Back to the English editor guide](EDITOR.md) · [Technical documentation for Clouds](../effects/CLOUDS.md)
