# Future ideas

Feature ideas and noted tasks that are not implemented. Nothing here is part of the current release scope
without its own order: the ordered next work and the approval rules are in the
[open work](../PROJECT.md#open-work). Deferred does not mean fixed, discarded or forgotten.

## After 0.12.0, before the next larger feature extension

Two separate technical projects, recorded on 2027-01-02. Neither is started; each needs its own order.

### Independent release path for security updates

A security correction must not have to wait for features in progress.

- It builds on the last published version, not on the current development state, and stays independent of running
  feature work.
- A binding test strategy based on risk defines which checks a security update needs.
- The origin of the artifact and its signing stay traceable.
- Every security correction is carried back into the regular development branch.

### Systematic quality review of the automated tests

The goal is a robust, reproducible and meaningful test suite. Normal background activity of the operating system must
not look like a product error because a test synchronizes poorly.

The first step only takes stock of the existing tests and classifies them by:

- assumptions about time, and fixed waits
- asynchronous state changes
- whether something is really displayed and ready for input
- dependencies between tests
- release of resources
- dependence on the system time and on the total duration of the test run
- behavior under normal and raised background load
- differences between operating systems and environments
- unnecessary duration and redundant checks
- significance, and reliable detection of real product errors
- whether assertions check the intended result and not merely a state that is consistent in itself
- keyboard events that are not handled or reach the wrong receiver
- whether passing tests unintentionally tolerate input errors

The project maintainer repeatedly heard macOS alert sounds while the manual tests ran. Their cause and the tests they
belong to are not known. The review assigns each sound to a test and an input, and separates expected from unexpected
sounds. The sounds are not suppressed.

Rules for the later revision:

- Prefer synchronization on a state to arbitrary assumptions about time.
- Secure each change with targeted counter-checks, controlled orders of events and errors built in on purpose.
- No general increase of time limits, no weaker assertions and no automatic repetition of failed tests to get a green
  result.

## Next development phase

Recorded on 2026-12-25 after the VM checks for 0.11.1 and moved from 0.12.0 on 2026-12-29. Not implemented; each needs
its own order, and until then the existing tests stay part of the regression. Both change tests only, for
different reasons: one is a timing problem on HFS+ and APFS, the other concerns volumes without clone support.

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

## Later versions

Optional, without a scheduled version.

### Number of wallpapers in the playlist overview

Convenience idea of 2026-12-26, not decided: show the total number of wallpapers in the playlist overview.

### Clearer message for a failed update download

Recorded on 2026-12-29 during U4, without priority. If the download of an offered update fails, Wupsy always advises
checking the internet connection, even if the server answered with an error such as 404. A later version could name the
cause as [the update check does](ARCHITECTURE.md#causes-of-a-failed-search), in German and English. The update
installation itself is not affected.

### Light appearance for the whole app

Idea recorded on 2027-01-02 after the artifact check of 0.12.0, without commitment; no implementation approval and not
examined. Today only the editor follows the light or dark appearance of the system; the main window and the manual
always stay dark. The project maintainer accepts that behavior; it is not a defect. To consider later:

- A light appearance for the main window and the manual as well.
- One common control of the appearance for all of Wupsy.
- Following the system appearance, or an own setting.
- The present dark design stays available as an option.

### Observer calls skipped by fast Undo

Known issue, recorded on 2026-12-31 during the release checks of 0.12.0; no implementation approval. When Undo steps
follow each other faster than the window draws, SwiftUI skips calls of the observer of the document revision in the
editor. The skipped calls are proven. As a possible effect, the message of a refused layer could stay until the next
change; that was not observed, and an occurrence in normal use is possible but not proven. To examine later: deriving
that message from the current document state instead of an observer, the origin of the `Double` message, and a
test of Undo above the frame rate, which is no longer covered.
[Details](releases/DISTRIBUTION.md#skipped-observer-calls-a15).

### SwiftUI runtime messages and the focus ring

Findings of the release checks of 0.12.0, deferred by decision of the project maintainer on 2026-12-31; no
implementation approval. The messages stay visible in the test logs, nothing hides or filters them. To examine later:

- `Publishing changes from within view updates` on macOS 15, logged by passing tests of
  `WSSEditorKeyboardNavigationTests`: 4,812 lines in the runs of V7.9. Cause and actual effect are unknown. The slider
  tests must stay free of this message.
  Recorded on 2027-01-02, the project maintainer accepts it for 0.12.0: the message also appeared in the regular app
  on macOS 15, during the personal check of the release artifact. It came 437 times, in eight bursts of 54 or 55. The
  time fits the optional check of keyboard navigation; that connection is an unconfirmed assumption. Cause and possible
  effects are unknown. No product defect was observed, no crash and no data loss. To examine in the next development
  phase.
- `AttributeGraph: cycle detected` in three passing keyboard tests on macOS 26 and 15. Cause and effect are unknown.
- `onChange(of: Double) action tried to update multiple times per frame`: its origin, see
  [above](#observer-calls-skipped-by-fast-undo).
- `onChange(of: Optional<Int>) action tried to update multiple times per frame`, once in each complete regression of
  0.12.0 on macOS 27, by time in a passing test of the manual window. Cause and effect are unknown.
- `Invalid view geometry: width is negative` and `Context leak detected, CoreAnalytics returned false` in passing tests
  on macOS 27. Causes and effects are unknown.
- The focus ring of a slider that stays at the old position after Undo or Redo on macOS 27.

[Details](releases/DISTRIBUTION.md#deferred-findings-of-v7).

### Small findings in the manual window

Deferred by decision of the project maintainer on 2027-01-01; no implementation approval. To examine later: the
`onChange(of: Optional<Int>)` message above after fast jumps in the text, the text editor object of macOS that stays in
memory per opening with a search, and ⌘F less than a millisecond after Escape, which leaves the search field without the
focus. [Details](releases/DISTRIBUTION.md#deferred-findings-of-v8).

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
Slime and Music Notes and within the anchor and depth change limits. All points await a
decision ([open work](../PROJECT.md#open-work)).

### Extended slime drain

Painted puddles support a [drain mask](effects/SLIME.md#puddle-drain). More costly
variants of the drain geometry remain deferred.

### Brightness control per wallpaper

A possible optional design setting for each wallpaper.

### Text and letter layers

Later extensions of the [text layers](effects/TEXT.md), noted on 2026-12-28, each needing its own order:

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
