# Particles in Wupsy

[Deutsch](PARTIKEL.md)

Choose **+** next to **Layers / Effects**, then **Particles**. Individual points of light make a starry sky. For a luminous trail, draw a continuous light band beneath them or use the band alone. The Edit Canvas shows time zero. Watch motion and twinkling in **Live Preview**.

## Source

Choose the **Source Type** and drag the handles on the canvas. Positions are in scene pixels from the bottom left.

| Source | Placement | Motion besides **Stationary** |
| --- | --- | --- |
| Whole Scene | Across the image | Directed, Gentle Drift |
| Rectangle | Move the frame or resize it by its edges | Directed, Gentle Drift |
| Point | Center and Source Radius (0–200 px). At zero all particles start together in one spot | Directed, Gentle Drift |
| Straight Line | Drag the two endpoints | Along the Path, Directed |
| Open Bézier Path | Curve with two ends | Along the Path |
| Closed Bézier Path | Continuous loop | Along the Path |

Use the [shared path tools](MUSIC-NOTES.md#draw-your-own-bézier-path) to draw, extend and transfer curves. Only Bézier sources exchange paths. Switching sources resets incompatible motion to **Stationary**. Leaving a line or curve for a non-path source clears light band, perspective and depth settings. **⌘Z** restores them.

### Link the path with other layers

A Particles layer with **Open Bézier Path** or **Closed Bézier Path** can share its path with Music Notes, text along a path, Slime or other Particles layers. Link and unlink it from the context menu of the layer list. Shape changes then apply to every layer of the group; count, colors, light band, perspective and depth changes stay with each layer. Switching between an open and a closed Bézier path changes the whole group; a group with Slime stays open. A **Source Type** without a path first asks whether to unlink. Everything else is in [Link paths](MUSIC-NOTES.md#link-paths).

## Distribution

**Particle Count** (0–1,024) controls density. **Even** allows slight irregularities while reducing gaps. **Random** can produce clusters. At zero source radius the choice appears only with a two-color gradient and no directed motion. **Particle Spread Width** (0–200 px) spreads points across a line or curve. At zero their centers lie on the path.

The same **Seed** and settings reproduce the same pattern at the same time. The [dice button](EDITOR.md#seed-and-dice) reshuffles particles and band structure. With no visible particles the field appears only for an effective band structure.

## Motion

- **Stationary** holds the base position. For a still image also turn off **Crosswise Motion** and set **Twinkle Strength** to zero.
- **Along the Path** moves points along the track. On an open track they fade out and back in around the restart. On a loop they travel continuously. Use **Reverse Path Direction** on a straight line or choose **Forward** or **Reverse** on a Bézier path.
- **Directed** makes particles appear and fade independently. They can leave the source. **Direction** sets the flight angle (0° right, 90° up) and **Angular Spread** the deviation to either side (0–90°).
- For both types, **Speed** (0–300 px/s) sets the pace. **Speed Variation** (0–75%) lets particles travel at different speeds.
- **Gentle Drift** lets points float around their positions. **Drift Radius** (0–96 px) limits their reach, **Drift Frequency** (0–1 Hz) sets the pace and **Drift Variation** breaks up the shared rhythm.
- With positive spread width and stationary or path motion, **Crosswise Motion** adds a sideways swing. Amplitude (0–70 px) and frequency (0–1 Hz) set its extent and pace. One hertz means one cycle per second.

## Appearance

Choose **Soft Dots** for diffuse lights, **Sharp Dots** for crisp edges or **Stars** for rays. Only **Mixed** offers **Star Fraction** to control how often stars appear among the dots.

**Particle Size** (0.5–32 px) and **Opacity** set the base values. **Size Variation** and **Opacity Variation** vary them per particle by up to 90%. Zero opacity hides the opacity variation control. In **Normal** blend mode particles cover the background according to their opacity. **Additive** adds light. Overlaps brighten and can lose detail on light backgrounds.

## Color

Choose the **Base Color**. **Two-Color Gradient** blends toward the **End Color** by position. On a loop the gradient reaches the end color halfway around and returns to the base color. With a directed point source each particle changes color as it ages. **Color Variation** changes individual hues. Set it to zero for a pure gradient.

## Glow and Twinkle

Raise **Glow Intensity** to adjust **Halo Radius** (up to 48 extra pixels). **Twinkle Strength** sets the brightness fluctuation. Above zero it reveals **Twinkle Rate** (0–4 Hz). At zero hertz brightness stays constant over time.

## Light Band

On a line or curve toggle **Show Light Band**. The band sits behind the particles, has round caps at open ends and wraps around closed paths. **Band Thickness** (0.5–32 px), **Band Color** and **Opacity** are independent of the particles. Raise **Glow Intensity** and set **Halo Radius** up to 32 px. For the band alone set particle count to zero.

### Band structure

Select **Enable Structure**. Under **Structure Profile**, **Fine Grain** adds small brightness differences. **Irregular Openings** lets more background show through. **Structure Size** (2–36 px) sets the scale of the pattern. Raise **Structure Strength** for clearer gaps or **Transition Softness** for softer edges. Zero strength leaves a smooth band.

Structure varies the opacity of both core and halo while keeping the band color. Adjust it with glow off first, then raise the glow while keeping gaps visible. The pattern stays still.

## Perspective

On a line or open Bézier path set each end to 10–200%. Scale changes evenly with distance along the track. Particles, spread, crosswise motion, halos and the textured band scale together. Reversing travel keeps the values at their respective ends. Closing a path suspends perspective until you reopen it.

## Depth changes

Enable **Depth changes**. For a line or curve choose a visible image layer in Normal blend mode and decide whether the track starts in front of or behind it. Use the path context menu to add up to eight marks. Drag each mark to a crossing with your subject and choose the side from that point onward. A loop returns to the initial side at its seam.

Each particle’s center determines the side for the whole particle and halo. The band switches at the mark itself. The rear section remains visible through transparent areas. Without an eligible target, layer order applies.

## Reset to defaults

**Reset to Defaults** at the end of the inspector resets all settings of the particles layer and removes the color gradient, the light band and the perspective. The **Source Type** and the **Seed** stay. A rectangle, line or point returns to its starting place. A drawn curve keeps its frame and link and runs forward again. The depth change keeps its target image and change points. One **⌘Z** undoes it ([details](EDITOR.md#reset-a-whole-effect)).

## Limits and tips

A scene allows eight particle layers and 4,096 particles, including hidden layers. Wupsy conservatively estimates the total drawing area of all particles. The limit is 24 million square scene pixels. Overlaps count repeatedly. Large stars, size variation, halos and enlarging perspective take up more area. If an edit is rejected, reduce halo radius, size or count first.

At tight turns or retraced sections parts of the band can merge or the pattern can jump. Round the bend or reduce thickness and halo. A band alone stays still. Without other animation the scene also stays still when no visible particles travel, oscillate or twinkle. Wupsy 0.9.1 and earlier cannot open particle layers.

## Four examples

1. **Starry sky.** Choose **Whole Scene**, **Stationary** and **Mixed**. Start at zero twinkle strength and raise it in Live Preview for a faint shimmer.
2. **Golden trail.** Draw an open Bézier arc. Choose **Along the Path**, a narrow spread, a golden base color and a small halo.
3. **Orbit.** Place a closed Bézier path around a cutout subject. Choose path motion and the subject as depth target. Start in front and add one mark to go behind and another to come forward.
4. **Broken band.** Enable a light band on a line, set particle count to zero and choose **Irregular Openings** for the structure. Raise structure strength and soften the edges with **Transition Softness**.
