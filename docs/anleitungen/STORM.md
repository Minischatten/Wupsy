# Storm in Wupsy

[Deutsch](GEWITTER.md)

Storm adds lightning to your wallpaper. A branching bolt flashes at regular intervals, and optionally the whole wallpaper lights up for a moment, as if the sky had flashed. It is a layer of its own: it needs no image and works with any wallpaper.

## Add Storm

1. Open your wallpaper in the editor. Click **+** next to **Layers / Effects** and choose **Storm**. It needs no selection.
2. The new layer appears at the top of the layer list, and a frame shows where the bolt will strike. Lightning appears only in **Live Preview** and on the desktop. The Edit Canvas shows the frame, not the flashes.
3. Under **Layer name**, enter a name and confirm it with Return or **Rename**.

## Place the bolt

Select the Storm layer to see its frame on the Edit Canvas:

- Drag the frame to move the lightning.
- Drag a corner to scale the length and spread. Hold **Shift** to scale each direction on its own.
- Drag the round handle to rotate the frame.

Branches and glow can reach beyond the frame. For exact placement use **Position X** and **Position Y** and **Direction (°)** in the inspector. `0°` points straight down and `90°` points right.

## Shape the bolt

| Setting | What it does |
| --- | --- |
| **Visible lightning** | Switches the bolt on or off. |
| **Lightning color** | Opens the native macOS color picker. Right-click the color field to copy and paste colors or HEX values ([details](EDITOR.md#copying-and-pasting-colors)). |
| **Length** | How long the main bolt is. |
| **Spread** | How far the branches fan out sideways. |
| **Bolt Thickness** | The thickness of the bright core. |
| **Glow width** | How far the glow reaches around the bolt. |
| **Brightness** | How bright the bolt is. |
| **Branch depth (0–3)** | How many levels of branches the bolt has. `0` draws only the main line. |
| **Seed** | Picks one of many bolt shapes. The same seed always draws the same bolt. A new layer gets a random seed, and the dice button next to the field rolls a new one ([Seed and dice](EDITOR.md#seed-and-dice)). |

## Set the rhythm

| Setting | What it does |
| --- | --- |
| **Event interval (s)** | The time between two lightning events. |
| **Pulse duration (s)** | How long each flash pulse lasts. |
| **Flashes (1–3)** | How many pulses make up one event. |
| **Pulse gap (s)** | The pause between pulses within an event. |

Each pulse is shown for at least 0.05 seconds, and one complete event must fit within 75 % of the event interval. If your settings do not fit, shorten the pulses or the gaps, or raise the interval. The first flash of each interval comes a little after its start.

## Light up the whole wallpaper

**Storm illumination** is a separate switch. It is off for new layers. Turn it on to brighten the complete wallpaper, including layers in front of the Storm layer, with each flash. It uses the same event timing as the bolt, even when **Visible lightning** is off, so you can have flashes of light without a visible bolt.

| Setting | What it does |
| --- | --- |
| **Light color** | The color of the light. Right-click to copy and paste colors or HEX values. |
| **Light intensity (EV)** | How strongly the wallpaper lights up. |
| **Shadow lift** | How much dark areas brighten. |

## Try it: a distant thunderstorm

The values below are suggestions within the allowed ranges. Adjust them to your picture.

1. Add **Storm**. Drag its frame to the sky area and scale it until the bolt reaches down toward the horizon.
2. Set **Event interval (s)** to `6`, **Flashes (1–3)** to `2` and **Pulse duration (s)** to `0.12`.
3. Turn on **Storm illumination**, keep a pale blue **Light color**, and raise **Light intensity (EV)** slowly until the flash feels natural.
4. Add **Rain** and **Clouds** for atmosphere.

## A note on flashing light

Repeated flashes and strong illumination of the whole wallpaper can be uncomfortable, especially for people who are sensitive to flashing light. Use a long **Event interval (s)**, a low **Light intensity (EV)**, and few **Flashes (1–3)**, or turn **Storm illumination** off. Wupsy does not test the effect for photosensitivity.

## Reset to defaults

**Reset to Defaults** at the end of the inspector resets the bolt with its position, the rhythm and the storm lighting, even if they are switched off. The **Seed** and the layer name are kept. One **⌘Z** undoes it ([details](EDITOR.md#reset-a-whole-effect)).

## Limits and good to know

- A wallpaper can have up to **8 Storm layers**, hidden ones included.
- Lightning is deterministic: the same settings and the same seed give the same bolts at the same times. Paused playback keeps the current moment.
- Storm lightning is clamped to the display's brightness and is not HDR.
- Layers in front of the Storm layer cover the bolt. Illumination lights the whole wallpaper, including those layers.
- If several displays are connected, each display runs its own clock, so flashes can differ between them.

## If something looks different from what you expected

- **I can't see any lightning.** It appears only in Live Preview and on the desktop. Check that **Visible lightning** is on, that the layer is visible, and that no opaque layer covers the frame.
- **The flashes are too rare or too frequent.** Change **Event interval (s)**.
- **My settings are refused.** Check that the whole event fits within 75 % of the interval.
- **I can't add another Storm layer.** The limit is 8 layers. Delete one first.

[Back to the English editor guide](EDITOR.md) · [Technical documentation for Storm](../effects/STORM.md)
