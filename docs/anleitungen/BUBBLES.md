# Bubbles in Wupsy

[Deutsch](BLASEN.md)

Bubbles is a layer of air bubbles rising through water or soap bubbles drifting through a room. The bubbles move, shimmer and burst on their own. Every bubble is calculated from the settings, the **Seed** and the scene time, so the picture is the same for the same moment and nothing is stored.

## Add Bubbles

1. Open your wallpaper in the editor. Click **+** next to **Layers / Effects**, choose **Bubbles**. It needs no selection. A new layer starts as **Decorative Bubbles**.
2. The layer appears at the top and already shows bubbles in the Live Preview. Move it in the layer order to put bubbles behind or in front of other layers.
3. Choose the **Type** at the top of the inspector at any time: **Air Bubbles**, **Decorative Bubbles** or **Soap Bubbles**. A type changes only the look: appearance, iridescence and refraction strength. Source, motion, lifetime, bursting, size, number and **Seed** stay as they are. You can then change single values under **Appearance and material**; the type is saved with the wallpaper and stays as you chose it.
4. Set the **Number of bubbles** right below the type, with the field or the slider (1 to 512, shared by all bubble layers of the wallpaper). You usually see fewer bubbles than this number, often less than half: each bubble has a lifetime followed by a pause and can leave the picture. A shorter **Lifetime spread** or a lower speed shows more of them.

Soap bubbles use **Interference (F2)** iridescence. Air bubbles have a subtle dark rim, which you can set to `0` or raise.

## The inspector

The most used settings are at the top: **Type**, **Number of bubbles**, **Opacity**, **Seed** and **Start without bubbles**. The rest is in groups that you open when you need them:

| Group | What you find |
| --- | --- |
| **Origin and source** | Whole scene, region, line, point or mask; position and size of the source. Only the fields of the chosen source are shown. |
| **Motion** | Direction, speed, buoyancy, sway, direction changes, growth and their spread. |
| **Size, depth and deformation** | Smallest and largest radius, size distribution, depth effect, shape wobble, flattening by speed. The smallest radius must not be above the largest. If you enter a value that breaks this, Wupsy asks whether the other radius should be set to the same value; all bubbles then have the same size. **Apply Both Changes** applies both as one step for **Undo**, **Cancel** changes nothing. |
| **Appearance and material** | Body opacity, rim, glow, tint, spatial look, highlights, dark rim. |
| **Iridescence (thin film)** | Off, colour gradient (F1) or interference (F2), with strength, thickness, speed and thickness gradient. Hidden while it is off. |
| **Light refraction** | Off, **Background image** or **Scene underneath**, with strength and lens effect. |
| **Lifetime and bursting** | Lifetime, how evenly the bubbles are spread in time, how a bubble ends, and the burst settings of the chosen ending. |

A setting that does not matter for your choice is not shown, for example the region fields while the source is the whole scene, or the droplet count unless a bubble tears with droplets. Hidden values are kept and return when you choose the function again.

## Colour and bursting

Under **Appearance and material**, choose **Tint colour** and raise **Tint amount** to make the colour more visible. For shifting colours on the surface, open **Iridescence (thin film)**.

Under **Lifetime and bursting**, set **End of a bubble** to **Drift out of the picture**, **Fade out** or one of four bursts. **Widen** expands the bubble, **Ring** leaves a ring and **Tear** opens the skin. Only **Tear with droplets** offers **Droplets per bubble** (2–12).

**Burst duration (s)** controls how long the burst remains visible (0.05–1.5 s). Lower **Share of bursting bubbles** to let the others fade gently. This reveals **Fade share of the lifetime**, just as **Fade out** does. The larger the share, the earlier fading starts.

## Bubbles on the canvas

The large canvas shows the bubbles as a still picture: you see where they are born and what they look like. Every change of type, look, number, size, source or **Seed** shows at once; image layers above cover the bubbles as in the wallpaper.

- Each bubble rests at its birth place, also with **Start without bubbles**. Live Preview shows motion and bursting.
- While the animation runs, usually fewer bubbles are visible at the same time.
- With the source **Point** the canvas shows a small cloud of some of the bubbles.
- With the source **Mask** bubbles appear once something is painted, and are placed anew after each brush stroke.

## Set the birth region on the picture

Under **Origin and source** choose the source **Region**. A dashed frame appears around the region:

- Drag inside the frame to move the region.
- Drag a handle at a corner or edge to resize it.
- The numbers in the inspector change with it, and the frame follows the numbers you type.
- Each drag is one Undo step.

The frame only shows where bubbles are born. Then they also move out of it. It is not visible in the wallpaper itself. If you closed it with **Esc**, click the layer in the layer list.

## Set a line or point on the picture

With the source **Line** a blue line with two end points appears on the picture:

- Drag an end point to change length and angle. The other end stays where it is.
- Drag the line itself to move it as a whole.

With the source **Point** a blue cross with a dot appears, which you move with the mouse.

As with the region, the numbers in the inspector change with it, each drag is one Undo step, and **Esc** cancels a drag in progress.

## Start without bubbles

With **Start without bubbles** the picture is empty at the start and bubbles are born over time. If you switch the option on while editing, the layer starts again, empty, in Live Preview right away; everything else keeps running. Depending on number and lifetime it can take a few seconds until the first bubbles appear. Without the option bubbles are already on their way from the start.

## Paint your own birth places

Under **Origin and source** choose the source **Mask** and paint on the picture where bubbles should be born. The brush is active right away; set the brush **Size** and **Opacity** above the canvas, and hold Option to erase. Erasing removes the paint completely, even at a low opacity. The **Mask** menu creates a mask, imports a picture as a mask, clears, fills or removes it. Each brush stroke is one Undo step.

- Strongly painted places bring up more bubbles than faint ones. The total stays your **Number of bubbles**.
- The mask only sets where a bubble starts. Then it moves freely, also out of the painted area.
- Without paint no bubbles are born.
- After each brush stroke all bubbles are placed anew once.
- If you choose another source, the mask is kept.

## Seed and dice

A new Bubbles layer gets a random seed. The **Seed** field takes any whole number from `0` to `4294967295`. The dice button next to it rolls a new seed and changes nothing else; Live Preview updates at once and Undo restores the previous seed. Bubbles that differ only in their seed look different but behave alike.

## Light refraction

- **Background image** bends the picture of one image layer behind the bubbles. Choose the image layer in the list. It needs an image layer in the scene. If you delete that image layer, the bubbles stop refracting; Undo brings both back. Replacing the picture of that layer keeps the choice.
  When the source image rotates, the lens follows its projected pose. The refraction fades out and back in as the image turns through its edge.
- **Scene underneath** bends everything drawn below the bubble layer, including other effects. It needs additional graphics memory and processing time; use it where you want the effect.

## Reset to defaults

**Reset to Defaults** at the end of the inspector resets all settings of the bubbles layer. The numbers, the color film and the refraction return to the values of the chosen **Type**; the type itself stays. The **Seed**, painted birth places and the image layer for refraction stay stored, even if the basic setting does not show them. One **⌘Z** undoes it ([details](EDITOR.md#reset-a-whole-effect)).

## Limits and good to know

- A wallpaper holds up to **8** Bubbles layers and **512** bubble slots together. A message names the limit when a change would exceed it.
- Bubbles that leave the picture or burst make room for new ones, so the number you see is at most the number of slots.
- Older Wupsy versions cannot open a wallpaper with a Bubbles layer.
