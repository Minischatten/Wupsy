# Cursor Trail in Wupsy

[Deutsch](MAUSTRAIL.md)

Cursor Trail draws a glowing ribbon behind your mouse pointer. It follows the pointer across the wallpaper in Live Preview and during playback, and it fades away when the pointer rests or leaves. It is a layer of its own and works with any wallpaper.

## Add Cursor Trail

1. Open your wallpaper in the editor. Click **+** next to **Layers / Effects** and choose **Cursor Trail**. It needs no selection.
2. The new layer appears at the top of the layer list. Select it to see its settings.
3. **Move the pointer over Live Preview** to see the trail. The Edit Canvas does not show it, because the trail depends on the pointer.

A new trail uses two colors, a cyan and an orange, that blend along its length.

## Shape the trail

| Setting | What it does |
| --- | --- |
| **Color 1** and **Color 2** | The two colors of the ribbon. They blend from one to the other as the trail ages. Right-click a color field to copy and paste colors or HEX values ([details](EDITOR.md#copying-and-pasting-colors)). |
| **Length** | How long the trail can get. Click **Set Length Limit** to limit it, or choose **Unlimited** to let only the lifetime decide. |
| **Lifetime** | How long a part of the trail stays visible, up to 10 seconds. Changing it also scales the fade-in and fade-out time. |
| **Width** | How thick the ribbon is. |
| **Curve amount** | How round the turns are. `0` keeps straight lines between points; higher values round the curves and can overshoot at sharp turns. The default is `0.15`. The small [reset button](EDITOR.md#reset-single-settings) returns to it. It does not change how the trail fades. |

If a trail comes from an older project with other colors, the inspector shows **Edit as Two-Color Gradient**. Until you click it, the existing palette and color mode stay as they are. Clicking it uses the first and last colors of the palette, and you can undo it.

If such an older trail picks a random color from its palette for each piece, the inspector also shows the **Seed** with its dice. It decides the order of the colors ([details](EDITOR.md#seed-and-dice)). A color gradient involves no randomness and therefore has no seed field.

## Try it: a soft, calm trail

The values below are suggestions within the allowed ranges. Adjust them to your picture.

1. Add **Cursor Trail** and move the pointer slowly over **Live Preview**.
2. Set **Lifetime** to about `0.8` and **Width** to about `10`.
3. Choose two related colors, for example a pale blue and a white, for **Color 1** and **Color 2**.
4. Raise **Curve amount** slightly if the trail looks angular when you move quickly.

## Reset to defaults

**Reset to Defaults** at the end of the inspector resets all settings of the trail. For trails from older wallpapers this includes several colors and an unlimited length. One **⌘Z** undoes it ([details](EDITOR.md#reset-a-whole-effect)).

## Limits and good to know

- All Cursor Trails of a wallpaper keep up to **4,096 particles** alive together (lifetime × emission rate). If a change would exceed it, Wupsy refuses it and asks you to shorten a lifetime or delete a trail. See [Resource limits](EDITOR.md#resource-limits).
- Cursor Trail follows the local pointer. It does not appear in the Edit Canvas, and moving the pointer does not change your wallpaper.
- Stepping through a paused preview frame by frame clears all trails. They build up again from new pointer movement once playback resumes.
- Changing a setting can restart the trail, so it may briefly disappear.
- Cursor Trail has no mask, no region and no blend modes. Layers higher in the list can cover it.

## If something looks different from what you expected

- **I can't see any trail.** Move the pointer over **Live Preview**. The Edit Canvas never shows the trail. Also check that the layer is visible and **Width** and **Lifetime** are not too small.
- **The trail is too short.** Raise **Lifetime** or the **Length** limit.
- **The trail looks angular.** Raise **Curve amount** slightly.
- **I want one color only.** Set both colors to the same color.

[Back to the English editor guide](EDITOR.md) · [Technical documentation for Cursor Trail](../effects/WSS-TRAIL.md)
