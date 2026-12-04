# Future ideas

Feature ideas that are not implemented. Priorities and implementation approval
are in the [release plan](../PROJECT.md#release-plan).

## Planned for 0.9.1

### Web wallpaper thumbnails

Planned. Imported HTML wallpapers have no regular Library preview. To examine:
static previews for single files and projects via public WebKit snapshot APIs, the
existing preview/cache architecture, bounded load times, no permanent extra
WebViews, existing security requirements, a fallback on failure and already
imported wallpapers.

### Static Music Notes display on the editor Canvas

Planned as an improvement of editor ease of use; requested by quality control on
2026-11-29. The notes of a Music Notes layer should be visible while editing, not
only in the rendered preview, to make positioning and arranging easier,
comparable to the static display of Slime on the Canvas: a representative
arrangement along the movement path, visible whether or not the layer is
selected. Playback and Live Preview stay unchanged.

This is not the placement of a single music note as an effect with slight motion
and 2.5D self-rotation, which is already implemented and accepted. No technical
examination or implementation of the Canvas display has started.

### Original image files inside WSS scenes

Open work item, recorded on 2026-12-03; analysis and implementation need separate
approval. Importing a JPEG currently turns it into an RGBA PNG inside the scene
(found in the 0.9.1 memory work). For photographic 4K wallpapers this makes WSS
files considerably larger without adding image information. Goal: store suitable
original image files as unchanged as possible and without recompression.

To cover:

- JPEG source files inside WSS scenes, and the check of further supported image
  formats.
- Transparency, color management, EXIF orientation and the current rendering
  quality must be preserved.
- Effects on file size, load time and memory use.
- Full backward compatibility when reading existing WSS scenes, the necessary
  scene format versioning and the behavior of older Wupsy versions.
- No automatic lossy conversion of existing scenes. Masks and other resources
  that technically require lossless storage are not affected.

## Later versions

Optional, without a scheduled version.

### Import a GIF as a video

Idea, recorded on 2026-12-04; no implementation approval and not a binding part of
0.9.1. Wupsy could optionally convert a GIF into a suitable video format and
import it as a video wallpaper. For GIFs beyond the
[supported limits](ARCHITECTURE.md#picture-resource-limits), the existing MP4 hint
could offer direct conversion and import; the function could optionally be offered
for smaller GIFs too. Output format and codecs are to be decided only in a later
analysis, which should cover:

- Reuse of the existing video processing.
- Hardware accelerated video encoding where suitable.
- Memory saving, step by step decoding and conversion.
- Safe resource limits of its own for the conversion.
- Preservation of the animation duration and of variable frame display times.
- Color reproduction and picture quality.
- Handling of transparent GIFs.
- Seamless looping.
- Progress display and cancellation.
- Reliable cleanup of temporary files.
- Unchanged original files.

The separate [GIF playback investigation](GIF-PLAYBACK.md) is independent of this
idea.

### Easier Bézier path editing

Quality control, 2026-11-29, not binding. Drawing nicely curved paths is rather
laborious for Music Notes and Slime. To examine later: smoothing a whole path,
coupled grips, freehand drawing with curve fitting, and parametric path generators
for spatial movement, such as an open spiral around an arm or another elongated
object (start and end, width at both, number and sense of turns, generated anchors
and depth changes), then editable with the existing tools, possibly shared by
Slime and Music Notes and within the anchor and depth change limits.

### Brightness control per wallpaper

A possible optional design setting for each wallpaper.

### Seed reroll button

For all native effects with a numeric seed, designed uniformly, with manual entry
retained.
