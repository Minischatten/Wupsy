# Flow in Wupsy

[Deutsch](STROEMUNG.md)

Flow moves an image along directions you paint. Water can drift down a hillside, smoke can rise, or a flag can sway: wherever you paint, the picture flows that way, and everywhere else it stays put. Flow works on an image layer. It is not a physical simulation: it repeats a short stretch of movement and blends it smoothly, so fine details can look softened or doubled while they travel.

## Add Flow and paint the first direction

1. Open your wallpaper in the editor and select the **image layer** that should move.
2. Click **+** next to **Layers / Effects** and choose **Flow**. The effect appears indented below the image layer.
3. A new Flow effect has no movement yet. Select the Flow effect in the list. The brush is active on the Edit Canvas at once, and a **Brush** row appears above the canvas with **Size** (in pixels) and **Movement strength** (0 to 100 %). The Edit Canvas shows your image with the painted directions on top.
4. Drag across the image in the direction the picture should move. The direction of your stroke is the movement direction. Set the brush **Size**, and lower **Movement strength** to make the painted movement weaker.
5. Watch **Live Preview**. Select another layer when you are done.

Hold **Space** to pan the view while painting. Each stroke is one Undo step.

## Fix mistakes

- Hold **Option** when you start a stroke (the brush row shows **⌥ Erase**) to delete the painted area and its movement under the brush.
- **Undo** and **Redo** work stroke by stroke.

## Set speed, strength and calm edges

These controls apply to the whole Flow effect:

| Setting | What it does |
| --- | --- |
| **Speed** | How fast the image moves along the painted directions. At `0` nothing moves. |
| **Strength** | How far the image travels before it starts over. At `0` nothing moves. |
| **Edge protection (px)** | Keeps the picture still near its borders, so the image does not tear at the sides. `0` turns it off. |

The sliders cover everyday values, and you can type larger values into the number fields. The painted directions matter too: a lower **Movement strength** while painting moves the picture less there. Lower the speed and strength first if the motion looks restless.

## Combine Flow with other effects

Flow can sit in the same stack as **Ripple** and **Clouds** on one image layer. Each effect works on the result of the one above it in processing order, so try both orders and compare. Flow never needs a separate layer of its own for this.

## Try it: drifting water in a pond

The values below are suggestions within the allowed ranges. Adjust them to your picture.

1. Select the pond picture and add **Flow**.
2. Select the Flow effect. Drag a few long, gentle strokes across the water in the direction it should drift. Paint only inside the water and keep the brush away from the shore.
3. Try **Speed** at about `30` and **Strength** at about `10`, and check **Live Preview**.
4. Raise **Edge protection (px)** if the outer borders of the picture move. It protects only the borders of the picture. A shore inside the picture stays calm because you did not paint it. If the shore still moves, erase the strokes near it with **Option**.

## Reset to defaults

**Reset to Defaults** at the end of the inspector resets speed, strength and edge protection. The painted directions are kept. One **⌘Z** undoes it ([details](EDITOR.md#reset-a-whole-effect)).

## Limits and good to know

- The painted directions are stored with your wallpaper and are shared with a duplicated layer until you change them.
- All Flow effects of a wallpaper share one resource budget of **128 MiB** for direction fields and regions, and the data held by Undo and Redo counts too. Deleting a Flow effect does not free that data at once. If a message points to the reached budget, **save the wallpaper, wait until saving has finished successfully, then close the editor and open it again**. Close it only after a successful save, or you lose unsaved changes. See [Resource limits](EDITOR.md#resource-limits).
- A single image layer can hold up to 32 effects. A wallpaper can hold up to 256 effect passes in total. Hidden layers count.
- Replacing the image of a layer does not resample the painted directions. Check the result after replacing a picture with a different size.
- If a stroke is refused, the previous directions stay as they were. A message explains whether the stroke was too long, a limit was reached, or a temporary file could not be written.

## If something looks different from what you expected

- **Nothing moves.** Check that **Speed** and **Strength** are above `0`, that you painted on the image with the Flow effect selected, and that the image layer is visible. Motion appears only in Live Preview and on the desktop.
- **The picture looks smeared.** Flow blends repeated movement. Lower **Strength**, or paint shorter, calmer strokes.
- **The borders move.** Raise **Edge protection (px)**.
- **I can't add Flow.** The **+** entry is grayed out when no image layer is selected, the layer already has 32 effects, or the wallpaper uses all 256 effect passes. A caption below the layer list names the cause.
- **A stroke is refused.** If the message mentions a budget, save first, wait for a successful save, then close and reopen the editor.

[Back to the English editor guide](EDITOR.md) · [Technical documentation for Flow](../effects/FLOW.md)
