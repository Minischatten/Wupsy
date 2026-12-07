# Future ideas

Feature ideas that are not implemented. Nothing here is part of the current
release scope: priorities and implementation approval are in the
[release plan](../PROJECT.md#release-plan), where a feature freeze applies to 0.9.1.
Deferred does not mean fixed, discarded or forgotten.

## Later versions

Optional, without a scheduled version.

### Timer throttling and GIF playback (App Nap, background scheduling)

Recorded on 2026-12-07 after the CI analysis R5a. Investigation point only, not
a defect: with background scheduling (`taskpolicy -b`) timers of the test process
arrived about 60 ms late on the development Mac, and the GIF player, by design,
does not make up lost time. Wupsy runs as an agent app (`LSUIElement`) and does not
opt out of App Nap. Not shown: that a real Mac slows GIF wallpapers this way in
normal use (the accepted manual check showed correct tempo), and what the
timers of the GitHub runner do. Possible later work: measure GIF tempo on a
real Mac with the app in the background for a long time, and then decide
whether an activity token while a GIF plays is justified. No change in 0.9.1.

### Original image files inside WSS scenes

Recorded on 2026-12-03. Removed from the 0.9.1 scope on 2026-12-05 (feature
freeze); neither analysis nor implementation is approved. Candidate for 0.9.2 or
later, without a promise. Importing a JPEG currently turns it into an RGBA PNG inside the scene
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

The separate work on [GIF playback](GIF-PLAYBACK.md) is independent of this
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

### Built-in user manual

Management idea, 2026-12-06, not binding and no release commitment. A native manual
inside Wupsy that works offline. Basic idea:

- Opened from the Wupsy menu in the menu bar, in a window of its own with chapter
  navigation.
- German and English, following the app language.
- Searchable.
- It reuses the same Markdown sources as GitHub: the guides in
  [`docs/anleitungen/`](anleitungen/GUIDE.md#guides-for-every-topic) stay the one
  and only source. No second, separately maintained collection of guides.
- Optionally later, context help from the editor that jumps to the matching
  chapter, for example from an effect's inspector to its guide.

To prepare this, all user guides sit in one folder with paired file names and an
overview in each language. Anything the manual needs, such as chapter order and
titles, should be derived from those files. To examine later: how the Markdown is
bundled and rendered, how links between guides and anchors are resolved, and how
the technical documents stay out of the manual.

### Render timing independent of the display refresh rate

Idea from the 0.9.1 release check (2026-12-06), no commitment. `MTKView` delivers the
display refresh rate divided by a whole number, so the FPS setting 24 gives 20 FPS on
a 60 Hz display (measured, [release record](releases/0.9.1-RECORD.md)). The behavior is
older than 0.9.1. A later investigation could examine an own render clock that
decouples the scene time and the submitted frames from the display link, and whether
that is worth its cost in power use and complexity. Not examined so far.
