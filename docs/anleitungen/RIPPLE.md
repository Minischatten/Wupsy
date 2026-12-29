# Ripple in Wupsy

[Deutsch](WELLEN.md)

Ripple makes an image look as if moving waves pass through it: a lake surface, heat shimmer, or the wobble of a distant view. It shifts the pixels of an image layer a little, in a pattern of waves that keep traveling. It is a distortion, not a water simulation: there is no shoreline, foam or wetness, and objects inside the effect can bend too.

## Add Ripple

1. Open your wallpaper in the editor and select the **image layer** you want to distort.
2. Click **+** next to **Layers / Effects** and choose **Ripple**. The effect appears indented below the image layer.
3. Open **Live Preview** and move the sliders. The Edit Canvas shows only the arrangement of your layers; the waves appear in Live Preview and on the desktop.

By default Ripple acts on the whole image. You can limit it with a mask (see below).

## Shape the waves

| Setting | What it does |
| --- | --- |
| **Amplitude** | How far the pixels are pushed. At `0` the image is not distorted. |
| **Wavelength** | The distance between waves. Larger values give broad, slow swells; smaller values give fine ripples. |
| **Travel speed** | How fast the waves travel. At `0` the pattern stands still. |
| **Movement direction (°)** | The direction the waves travel in the image. |
| **Stretch** | Stretches the pattern. `1` is even; other values make the waves longer in one direction. |

Start with small values: a gentle **Amplitude** between `2` and `8` is a calm range to start with. The defaults are a good starting point: **Amplitude** `6`, **Wavelength** `120`, **Travel speed** `20`, **Movement direction (°)** `180` and **Stretch** `1`.

### Advanced settings

Open **Advanced settings** for finer control:

- **Evolution** changes how quickly the individual waves change over time, apart from traveling. At `0` together with **Travel speed** `0`, the pattern is completely still.
- **Structure rotation (°)** turns the pattern itself without changing the direction of travel.
- **Lateral detail** changes how fine the sideways part of the distortion is. Higher values give finer structure, not necessarily less movement.
- **Seed** picks one of many different wave patterns. Equal settings with an equal seed always look the same. A new Ripple effect gets a random seed, and the dice button next to the field rolls a new one ([Seed and dice](EDITOR.md#seed-and-dice)).

The sliders cover everyday values. You can type larger values into the number fields, for example a **Wavelength** above the slider's end.

## Limit the effect with a mask

A mask says where Ripple acts: white areas receive the full effect, black areas none, and gray areas part of it. To paint one, select the effect, click **Brush** and paint over the image. If the effect has no mask yet, the first stroke creates a new, black mask, so you paint where the waves should appear. Hold **Option** to erase.

The **Mask** menu offers **Create Mask**, **Fill Mask**, **Clear Mask**, **Import Mask…** and **Remove Mask**. An imported mask uses the red channel of a color image and ignores transparency. Use soft brush edges so the waves fade in gently. Objects inside a soft transition can look distorted, because Ripple has no shoreline detection.

## Try it: gentle water under a bridge

The values below are suggestions within the allowed ranges. Adjust them to your picture.

1. Add **Ripple** to the photo. Set **Amplitude** to `4` and **Wavelength** to `90`.
2. Set **Travel speed** to `15` and **Movement direction (°)** to `180`, so the waves drift sideways.
3. Click **Brush** and paint the water only. Keep the brush soft near the bridge pillars.
4. In **Live Preview**, raise **Amplitude** slowly until the water looks alive but the pillars stay calm.

## Reset to defaults

**Reset to Defaults** at the end of the inspector resets all values of this ripple effect, including the advanced ones. The mask and the **Seed** are kept, and so are the other effects of the image. One **⌘Z** undoes it ([details](EDITOR.md#reset-a-whole-effect)).

## Limits and good to know

- Ripple, Clouds and Flow share the effect limits: up to 32 effects per image layer and 256 effect passes per wallpaper. Hidden layers count.
- The masks of all Ripple effects of a wallpaper use up to **32 MiB** together. Large image layers have large masks. Removing a Ripple effect or its mask relieves this limit. See [Resource limits](EDITOR.md#resource-limits).
- Several effects on one image layer work one after another, in the order of the list. Try both orders if the result surprises you.
- **Direction** moves the waves across the picture. It does not create the impression of waves coming toward you. For directed movement in a painted area, use [Flow](FLOW.md).

## If something looks different from what you expected

- **Nothing happens.** Check that **Amplitude** is above `0`, that **Travel speed** or **Evolution** is above `0`, and that the effect and the image layer are visible. Motion appears only in Live Preview and on the desktop.
- **The picture looks too wobbly.** Lower **Amplitude**, or raise **Wavelength**.
- **The waves appear in the wrong place.** Check the mask. An empty, black mask hides the effect everywhere.
- **I can't add Ripple.** The **+** entry is grayed out when no image layer is selected or a limit is reached. A caption below the layer list names the cause.

[Back to the English editor guide](EDITOR.md) · [Technical documentation for Ripple](../effects/RIPPLE.md)
