# Future ideas

Feature ideas that are not implemented. Except for the mandatory section for 0.11.1
below, nothing here is part of the current release scope: the ordered next work and the approval rules are in the
[release plan](../PROJECT.md#release-plan). Deferred does not mean fixed,
discarded or forgotten.

## Mandatory before 0.11.1

### Safe cleanup of unused resources and orphaned folders

Recorded on 2026-12-23. Binding development section after E7 of the
[automatic editor drafts](EDITOR-DRAFTS.md#open-sections) and before the release of
0.11.1. Neither analysis nor implementation has started; both need a separate order.

Existing defect, observed in regular use: after replacing a background picture and
saving successfully, the original picture file that is no longer used stays in the
wallpaper folder. This matches the finding from E3 that a regular save removes no old
resources. E5 also showed that an import cut off by the end of the process leaves an
unfinished `.import-…` folder in the library.

To examine in particular:

- Pictures, masks, direction fields and other resources that are no longer referenced.
- Protection of the Undo and Redo history.
- Protection of running previews and active access to resources.
- Cleanup only after a successful save.
- Leftovers that already exist in the library.
- Unfinished import folders after a process end, as found in E5.
- Effects on backup, export and the automatic editor drafts.
- Protection of unknown and foreign files.

Added on 2026-12-24 after E7: orphaned temporary working folders of the editor
(`wupsy-editor-…` and `.wupsy-draft-…`) in the user's temporary directory. They
[stay after a crash](EDITOR-TEMPORARY-FILES.md). The E7 checks, with many deliberate process
ends, left 1,063 folders of about 4.9 GB, mostly from tests. To examine and then clean up safely:

- Distinguish reliably between folders that are really orphaned and folders still used by
  a running Wupsy process, including a second instance.
- Never delete a folder because of its name or age alone.
- If it is not certain that a folder is orphaned, it stays.

## Later versions

Optional, without a scheduled version.

### Automatic recovery copy of unsaved editor changes

Recorded on 2026-12-22, approved on 2026-12-23 and implemented, planned for Wupsy
0.11.1. Decisions, format and limits are in [automatic editor drafts](EDITOR-DRAFTS.md).

Reason: at logout macOS asks apps without a Dock icon to quit only after it has
committed to the logout, and does not wait for a delayed answer. A small test app
under macOS 26.7.4 was ended 1.7 seconds after the request. The editor's question
about unsaved changes therefore cannot hold up a logout, and unsaved changes would be
lost. The [check with Wupsy itself](EDITOR-DRAFTS.md#logout-restart-and-power-loss)
confirmed this for logout and restart. Wupsy stays an app without a Dock icon, so
switching the activation policy is not an option
([windows and activation](ARCHITECTURE.md#windows-and-activation)).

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

Idea of 2026-11-29, not binding. Drawing nicely curved paths is rather
laborious for Music Notes and Slime. To examine later: smoothing a whole path,
coupled grips, freehand drawing with curve fitting, and parametric path generators
for spatial movement, such as an open spiral around an arm or another elongated
object (start and end, width at both, number and sense of turns, generated anchors
and depth changes), then editable with the existing tools, possibly shared by
Slime and Music Notes and within the anchor and depth change limits. The parametric
spiral generator for spatial Bézier paths is the planned order after the air and
soap bubbles ([release plan](../PROJECT.md#release-plan)); the other points stay
open.

### Extended slime drain

Painted puddles support a [drain mask](effects/SLIME.md#puddle-drain). More costly
variants of the drain geometry remain deferred.

### Brightness control per wallpaper

A possible optional design setting for each wallpaper.

### Seed reroll button

For all native effects with a numeric seed, designed uniformly, with manual entry
retained.

### Context help from the editor

The built-in manual is finished ([manual contract](MANUAL.md)). Only context help
from the editor, jumping from an inspector to the matching guide section, is still
an idea without an order; the manual's manifest prepares it.

### Render timing independent of the display refresh rate

Idea from the 0.9.1 release check (2026-12-06), no commitment. `MTKView` delivers the
display refresh rate divided by a whole number, so the FPS setting 24 gives 20 FPS on
a 60 Hz display. A later investigation could examine an own render clock that
decouples the scene time and the submitted frames from the display link, and whether
that is worth its cost in power use and complexity. Not examined so far.
