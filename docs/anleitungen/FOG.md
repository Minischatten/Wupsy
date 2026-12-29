# Fog in Wupsy

[Deutsch](NEBEL.md)

Fog is a layer of drifting mist. Place it between two image layers and it veils the background while the foreground stays sharp: a morning haze over a valley, low clouds around a mountain, or smoke at the edge of a forest. You paint where the fog appears.

## Add Fog and paint it in

1. Open your wallpaper in the editor. Click **+** next to **Layers / Effects** and choose **Fog**. It needs no selection.
2. Fog starts with a black mask, so the scene looks unchanged at first. The active **Brush** and a frame around the whole scene are already there.
3. Paint to reveal fog. Hold **Option** while painting to erase coverage again. Erasing removes the paint completely, even at a low opacity. Hold **Space** to pan the view.
4. A blue overlay shows where the fog will appear. It follows the **Height** and **Softness** you set. Mask and frame keep their position in the scene.

Selecting fog that has no mask shows a full-coverage overlay without creating a mask. The first stroke starts from full coverage, and only a stroke that changes the coverage creates a mask. **Remove Mask** brings that view back.

The **Mask** menu offers importing, filling, clearing and removing the mask. **Reset to Defaults** restores all fog settings and keeps the mask. A single setting has its own small [reset button](EDITOR.md#reset-single-settings).

## Choose where fog lies in the layer order

The layer order decides which parts of your scene the fog covers. Fog above an image veils it; an image above the fog stays clear. To veil only the background, move the fog layer between the background and the foreground.

## Shape the fog

| Setting | What it does |
| --- | --- |
| **Density** | How opaque the fog is, even for dark colors. |
| **Softness** | How soft and even the fog is. Higher values flatten the structure and stretch the fade at the top. |
| **Structure Scale** | The size of the patterns in the fog. |
| **Height (Canvas Fraction)** | How high the fog rises from the bottom, as a fraction of the scene height. Values above `1` let the fade reach above the scene. |
| **Fog Color** | Opens the native macOS color picker. Right-click the color field to copy and paste colors or HEX values ([details](EDITOR.md#copying-and-pasting-colors)). |

### Drift

The fog drifts slowly. Choose a direction with the eight **Drift Direction** buttons, set the **Speed** with the slider or number field, or enter **Horizontal Drift** and **Vertical Drift** directly. Positive horizontal values move right, positive vertical values move down. At speed `0` the fog rests. Choosing an arrow from rest starts at a gentle speed, and raising the speed from zero without a known direction starts moving to the right.

While you drag the slider, the readout follows at once, and Live Preview may skip intermediate positions. Releasing the slider applies the final drift as one Undo step.

## Try it: valley fog behind the trees

The values below are suggestions within the allowed ranges. Adjust them to your picture.

1. Place the background image at the bottom of the layer list and the trees above it. Add **Fog** and drag it between them.
2. Paint along the valley floor with a large, soft brush.
3. Set **Height (Canvas Fraction)** to about `0.4` and **Density** to about `0.4`.
4. Set a slow drift, for example `4` to the right, and choose a pale, slightly bluish **Fog Color**.

## Limits and good to know

- Fog masks are as large as the canvas. The Fog masks of a wallpaper use up to **32 MiB** together, so deleting a Fog layer or its mask relieves this limit. See [Resource limits](EDITOR.md#resource-limits).
- Two kinds of limits can refuse a new Fog layer. The **32 MiB** limit for Fog masks is a limit on the content: deleting a Fog layer or its mask relieves it at once. The session budgets for temporary files and direction data count what Undo and Redo still hold; deleting does not relieve them. For these, save the wallpaper, wait until saving has finished successfully, then close the editor and open it again.
- The message about a refused Fog layer is not removed automatically. It stays until the next successful addition, even after the cause is gone.
- Fog is animated only in Live Preview and on the desktop. The Edit Canvas shows the layout and the mask tint.
- A hidden fog layer, a density of `0`, an all-black mask or a drift of `0` in both directions needs no animation.

## If something looks different from what you expected

- **I can't see any fog.** The new mask is black. Paint with the brush, or check **Density** and the layer's visibility.
- **Fog covers things that should stay clear.** Move the fog layer lower in the layer list, below the foreground.
- **The fog doesn't move.** Check **Speed** and the drift values. Live Preview shows motion.
- **The fog stops too low.** Raise **Height (Canvas Fraction)**.

[Back to the English editor guide](EDITOR.md) · [Technical documentation for Fog](../effects/FOG.md)
