# Future ideas

Feature ideas and noted tasks that are not implemented. Except for the sections for 0.12.0 below, nothing here
is part of the current release scope: the ordered next work and the approval rules are in the
[open work](../PROJECT.md#open-work). Deferred does not mean fixed, discarded or forgotten.

## First development section of 0.12.0

### External links and navigation in the manual

Binding decision of 2026-12-25: this is the first development section of 0.12.0 and comes
before the extension of the Music Notes surfaces. Version 0.11.1 shows external links as
plain text.

- Implemented and accepted on 2026-12-27: external HTTPS links open in the default browser, and a
  chapter opened after a jump to a section starts at its beginning. The latter was the open navigation
  finding of the 0.11.1 manual check.
- Implemented and accepted on 2026-12-27: operating the reading area with the keyboard and VoiceOver
  (see "Operating the reading area" in the manual documentation).

The current contract is in the [manual documentation](MANUAL.md).

## Also noted for 0.12.0, without priority

Recorded on 2026-12-25 after the VM checks for 0.11.1. They come after the manual improvements above and
the extended Music Notes surfaces and need their own order. The first two change tests only, for different reasons:
one is a timing problem on HFS+ and APFS, the other concerns volumes without clone support.

### Interrupt a running copy without timing

`testKilledInTheMiddleOfACopy` in `WallpaperOperationProcessTests` watches the copy from outside and can miss it when
the copy finishes first. In the macOS 26 VM this happened in all six runs on HFS+ and occasionally on the regular APFS
volume. Planned solution: a deterministic interruption point.

- Stop a real, running copy at a chosen file, for example through a `FileManager` delegate in the child
  process, and end the process there with SIGKILL. All current assertions stay.
- Check first whether such a delegate works reliably: the import uses `FileManager.default`.

### Cleanup checks with and without clone support

Nine tests in `WSSResourceCleanupTests` expect unused files to go at the next save. Without clone support, as on
HFS+, the [contract](WSS-RESOURCE-CLEANUP.md#securing-files-for-undo) keeps them until the editor closes.

- Find out whether cloning from the test volume into the temporary work area works with an attempt that is
  independent of the product code.
- With clones, all assertions stay as they are. Without them, exactly the expected files stay unchanged, and they
  are gone after the editor has closed, except files that are protected on purpose.

### Number of wallpapers in the playlist overview

Convenience idea of 2026-12-26, not decided: show the total number of wallpapers in the playlist overview.

## Later versions

Optional, without a scheduled version.

### Clearer message for a missing update feed

Recorded on 2026-12-26 during the acceptance of 0.11.1, without priority. If the latest release contains no
`appcast.xml`, GitHub answers with 404, and Wupsy reports that the update service cannot be reached. That sounds like
a connection problem. A later version could name the missing update information instead, in German and English.
The update installation itself is not affected.

### Library changes by several Wupsy processes

Known problem, recorded on 2026-12-24 during the integration check of the resource
cleanup; older than that cleanup and not caused by it. No implementation approval.
Each process reads `library.json`, changes its copy and writes the whole list back
atomically. If two processes do this at the same time, the later write replaces the
earlier one, and an entry the other process just added or changed can be lost. No
wallpaper file is deleted: the folder stays, but without a library entry. The locks of
the [cleanup contract](WSS-RESOURCE-CLEANUP.md#the-sections-together) protect files, not
this list. To examine later: a lock from reading to writing the list, or a check before
writing whether the file has changed since it was read, and how a running process takes
over changes of another one.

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
soap bubbles ([open work](../PROJECT.md#open-work)); the other points stay
open.

### Extended slime drain

Painted puddles support a [drain mask](effects/SLIME.md#puddle-drain). More costly
variants of the drain geometry remain deferred.

### Brightness control per wallpaper

A possible optional design setting for each wallpaper.

### Seed reroll button

For all native effects with a numeric seed, designed uniformly, with manual entry
retained.

### Text and letter layers

Implemented and accepted for 0.12.0, including the editor and the path link ([contract](effects/TEXT.md)). Noted on 2026-12-28 as later extensions, each needing its own order:

- Depth changes along the path, as for Music Notes.
- The color gradient for further effects. Its calculation does not depend on the motif; text and Music Notes use it.

### Universal liquid surfaces

Idea recorded and refined on 2026-12-28; no implementation approval and not part of the text layer work.
A liquid effect of its own that can be linked with other layers, instead of a separate extension of every
motif type. The architecture should depend on the motif as little as possible.

- Use on text, letters, music notes, image masks and further suitable, mask based motifs.
- The liquid areas are painted by hand with the existing mask tools. Adjustable distortion, expansion,
  irregularity and edge softness change the painted mask without destroying it.
- Adjustable thickness of the liquid film.
- Freely adjustable material and flow, from thin water to viscous slime: color, transparency, gloss, optional
  glow, adhesion, flow behavior and drop formation.
- Resting liquid surfaces without mandatory movement or drops.
- To examine: whether the liquid can take over movements and transforms of the linked motif layer.
- Detached drops move on their own.
- To examine: developing the existing slime puddle into a universal liquid puddle. The liquid can be linked
  with existing or generalized puddles.
- Reuse of the existing mask, slime, drop and puddle technique as far as possible.
- Existing slime wallpapers keep their appearance and function unchanged.

A later feasibility study examines the architecture, the resource needs and the compatibility of existing
wallpapers.

### Universal fire and candle light effects

Idea recorded on 2026-12-28; no implementation approval. Fire and candle light that, like the liquid surfaces above,
can be linked with other layers and motifs instead of being built for a single motif type.

### Common technical basis for linkable surface effects

Idea recorded on 2026-12-28; no implementation approval. Liquid surfaces, fire and candle light should share one basis
for linking a surface effect with a motif layer, instead of an own implementation for each effect. To examine before
the first of these effects is built.

### Spatially rotating motifs

Long-term idea, recorded on 2026-12-28; no implementation approval. To examine: motifs that are truly
three-dimensional or consist of several views. Example motif: a skull rotating in space.

### Reset buttons for single settings in all effect inspectors

Noted on 2026-12-27, to follow after the extension of the Music Notes, which was accepted on 2026-12-28. The
raised effect of the Music Notes has a reset button beside every number that differs from its default. All
suitable settings of all effect inspectors should get one in the same way (`WSSResettableNumber`).

At the same time, check that the global "Reset to Defaults" covers every setting of each effect, including
those added by later extensions. Single and global reset should share one definition of the defaults.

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
