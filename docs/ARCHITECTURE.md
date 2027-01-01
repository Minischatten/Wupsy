# Native architecture and maintenance contracts

## Identity, data and isolation

ProductIdentity/ProductPaths centralize Wupsy's bundle/preference identity and Application Support/cache roots. `ProductVariant` knows exactly two identifiers: the regular app uses the folders `Wupsy`, a development build (`com.wirdschonsoftware.wupsydev`) uses `WupsyDev` below Application Support, Caches and the temporary folder, has no login item and never creates the update installation. Program code and backup format are the same; every other identifier is refused at a normal start. The app does not discover Ambient data. Tests inject synthetic roots and isolated preference domains; they must not mutate the user's library. Native scenes, media and local web content are supported; external engine parsers/profiles and derived-project conversions are absent.

The native path is typed WSSSceneDocumentV1 → validated WSSScene → independently owned resources → player. [Scene format](formats/WSS-SCENE-FORMAT.md) is the persistence contract. Unknown fields/types/versions and unsafe resources fail closed, including hidden nodes. Runtime resource and pass budgets apply before rendering; identity stages do not skip asset validation.

## Document and resource ownership

The editor separates saved and working models, revisions, stable session layer/effect identities and resource catalogs. Session identities, selection, brush state, navigation, history, transient pointer samples and preview players never become JSON fields. Immutable image/mask/vector/region generations support Undo and stale-result checks. Shared originals are copy-on-write; only the edited target reference changes.

Image Add/Replace normalizes accepted image inputs to eight-bit RGBA sRGB PNGs with explicit descriptors. Scalar masks preserve linear scalar data and sampling/UV contracts. PNG vector fields become native data on explicit edits, not opening. Existing field dimensions and unrelated shared references remain unchanged. Region membership and vector changes are atomic document mutations, with one Undo step.

Generations keep no file descriptor open between accesses ([staging files](FLOW-RESOURCE-LIFETIME.md#staging-files-and-descriptors)). A failed mask operation leaves the document unchanged and logs its technical cause (subsystem of the bundle identifier, category `editor-mask`) with type, case and error numbers only, never paths or content. Generation ownership, fingerprint checks, bounded staging and resource preparation precede adoption. Asynchronous results must still match their captured revision/target identity. Cancellation, budget/preflight failure or stale work may not publish half a mutation. The editor's working asset catalog overlays staged generations on validated project assets without writing sources.

## Save commit points

Save encodes the typed model, validates those exact candidate bytes through native preparation, checks loaded manifest/referenced-asset fingerprints, installs exclusively named immutable generations and atomically replaces scene.wss.json last. The manifest replacement is the save commit. Failure before it leaves the prior saved document authoritative; complete unused generations may remain until the next successful save. No in-place overwrite of original image/mask/field/region bytes is permitted. After the commit, files the new manifest no longer uses are removed under the [cleanup contract](WSS-RESOURCE-CLEANUP.md); the editor secures them for Undo first.

A save result must be reconciled with current editor revisions; later edits must not be marked clean accidentally. Normal Save retains document history. Matching active-wallpaper UUID refreshes to the committed snapshot; Save does not activate another wallpaper or alter playlist definitions.

Save As validates a self-contained independently owned project and exclusively publishes it before atomically persisting the new Library entry. The Library write is that workflow's commit point. It is limited to 512 MiB and copies referenced bytes, including session generations; old A is untouched. Successful takeover switches the same editor to B, clears Undo/Redo and marks B clean. After a failed Library publication B is taken back; what an ended process leaves is finished or reverted at the next start by its [operation record](WSS-RESOURCE-CLEANUP.md). Source paths/identities and desktop/playlist references do not silently follow B.

## Playback, apply and preview

Preparation and renderer ownership are separate from immutable document values. A superseded/cancelled apply must not commit stale selection or replace a newer player; retain tasks/resources until actual completion. Player stop releases its runtime ownership; immutable prepared resources may be shared within their documented lifetime. GPU commands retain in-flight resources until completion, including scratch-target leases. Never reuse an output as its own sampled input.

Image effect array order and layer painter order are independent; the
[shared stack contract](effects/COMMON.md#ordered-stacks) defines stage planning,
explicit input/bindings, intermediate budgets and final composition.
Optional Storm illumination wraps completed native composition in one bounded
per-player scene target and a final tone pass during active impulses only. The
original direct path remains authoritative for disabled/neutral/fallback frames.
Its separate two-slot leases follow GPU completion, and diagnostics include their
allocated bytes; see [Storm illumination](effects/STORM.md#optional-global-illumination-stage-2).

Preview and desktop share native rendering; the static editing canvas deliberately
omits effects/Rain/Trail. Pause/resume uses an explicit elapsed playback clock;
transient Trail simulation belongs to the player, not the saved document.

The managed WSS detail preview in the Library is live; Library tiles,
playlist rows and compact artwork previews use a bounded thumbnail rendered
at time zero. During a desktop transition, the still image provides coverage
until a Metal drawable actually presents. The presentation callback retires
the still and reports readiness. WSS animation starts its normal draw loop
and elapsed clock independently of that callback, including on an occluded
desktop where GPU frames can complete without a presentation acknowledgment.

### Native desktop pause

A covered desktop is not paused: playback, the scene clock and Trail sampling go
on although macOS confirms no presentation. A pause therefore freezes the last
submitted frame, whether the desktop is visible, partly or fully covered. Scene
time and the Trail state of every Trail layer are recorded together with that
frame and restored together, including samples taken under cover. Presentation
confirmations do not select the frozen state; they only serve readiness and
transition coverage. A submission is still not a confirmed presentation.

Manual WSS pause keeps the ordered desktop window, player, prepared resources
and Metal view. The draw gate closes before drawable acquisition. Submitted GPU
work drains asynchronously, and a 200 ms deadline discards outstanding
presentation metadata without waiting on the main thread. A pause before the
first submitted frame falls back to the scene clock. The frame state belongs to
one player and is dropped when the player stops, so a new player or scene starts
without an earlier one. Uncovering a paused desktop needs no GPU work: the window
still holds the last submitted frame. Stop and system resource relief retain the
teardown path.

If a visible desktop drops a single frame at the pause, the frozen time lies one
frame ahead of the image. This is accepted.

Resume uses the same view and encodes the first new frame at the frozen time.
The Trail anchor is rebased to the current pointer while history, emission epoch
and sequence survive. Pause drops late callbacks by discarding their frame IDs
when the drain ends. The collector suppresses unfinished windows during the
drain and resets on stabilization. A settled paused player keeps its session
and target FPS and collects no frame samples. The CLI benchmark records equal
two-second playing, paused and resumed windows. Full Stop is measured
separately for resource release.

An explicit Apply clears manual pause, including when reapplying the same
wallpaper. Native transitions can keep the old scene frozen until the
replacement is ready. System pause reasons still apply. Automatic requests
preserve manual pause and wait while the desktop is frozen. Stop discards
pending requests and clears manual pause after teardown. Explicit playlist
activation also clears manual pause through Apply, while keeping the
playlist's ownership of the request. Rotation, restoration and recovery
continue to respect manual pause.
Editor and Library previews keep their own playback behavior.

The desktop combines global reasons with display-local reasons. Manual pause,
display and system sleep, and an inactive session can overlap and keep the
native scene retained. Battery, Low Power Mode, thermal and memory policy may
release it even when a higher-priority reason is shown. Returning to an active
surface resumes only when all effective reasons clear.

Native topology reconciliation matches slots by display number, with screen
object identity as a fallback. Retained slots keep the window, player,
resources and Trail state. Removed slots stop. New slots reuse prepared
resources where available, inherit the scene time and start with empty Trail
history. After a full disconnect, resources are prepared again and the saved
time is used. Work from obsolete preparation is ignored.

A drawable size change, a newly frozen slot or a return from display sleep,
system sleep or an inactive session can request one paused recovery draw.
Geometry requests coalesce over 35 ms. The explicit draw uses frozen time and
does not advance Trail. If a drawable is unavailable, the request waits for
a later relevant event. A still-ordered window can attempt recovery even
while covered. An ordinary occlusion or Spaces change only reconsiders an
already pending request. Resume and Stop discard pending
recovery.

The renderer keeps exactly one desktop-window occlusion observer from creation
until stop. Ending a temporary transition observation must not remove it. It
also draws a transition frame only while the still view is installed.

Automatic fullscreen pause is deferred until a sufficiently reliable fullscreen
signal is available.

There is no retained screenshot or continuous paused loop. A surface
loss without a relevant event is outside this detection path. Recovery frames
count in diagnostics, including when a presentation confirmation is absent.
A complete wired multi-display topology check remains open.

Each native player owns its Cursor Trail history. A pointer outside its
display disconnects the sampling anchor. Existing samples continue to age
on advancing frames, and reentry starts a separate segment without filling
missed emission slots. Frozen recovery frames leave the history and its
scene time intact. Resuming outside the display disconnects the anchor
and lets the remaining samples expire normally.

#### Desktop command buffer counter

The counter that a pause drains counts desktop command buffers in flight; it is
not a detector for a hung GPU. Simulated stalls of 1 s and 12 s were handled:
Metal ended the blocking command buffer with a timeout error and the counter
drained. A shader that really hangs for good was not examined. The earlier
suspicion of a pause that never finishes is not sufficiently supported, so nothing
was changed (work order 23, closed and accepted on 2026-12-05). This is no
guarantee against every GPU fault.

### Settings changes during a pause

Quality profile, scene frame rate and scene resolution follow one rule for
native WSS scenes, images, videos and GIFs: while desktop playback is paused,
the last picture stays, the preference and the interface change at once, and the
technical change waits for resume. A rebuild would close the paused windows and
could not start new players before resume, leaving the macOS wallpaper visible.
Each renderer therefore keeps its window, view and player and only remembers the
latest combination; returning to the active values clears it. The pause itself
causes no render submission, decode, export, resize or new texture. During
playback the same formats also keep their renderers
([scenes](#settings-changes-while-a-scene-plays),
[images, GIFs and videos](#profile-changes-while-images-gifs-and-videos-play)).

A renderer applies its remembered settings when all of its own pause reasons have
cleared, directly before playback continues.

- WSS: only drawable size limit, resolution and frame rate change. Clock and
  Trail history stay, intermediate textures of the old size are dropped, and the
  first resumed frame is encoded at the frozen time in the new size.
- Image: if the new limit gives another picture, the file is decoded again after
  resume. The old picture stays in the same view until the new one replaces it. A
  decode that was running when the pause began is dropped and repeated on resume.
- GIF: if the new limit gives another picture, the shown frame is decoded again.
  Frame index, position and remaining display time stay.
- Video: resume continues the current file at once. Only then the copy for the
  new profile is prepared, which can take as long as an export. If it resolves
  to the same file, the player stays. Otherwise a second player is loaded on a
  layer behind the shown one. When that layer is ready for display, the old
  player holds its frame, the new one seeks to exactly this position, and after a
  short settling delay the old layer and player are removed. The position is
  kept; motion stops for that moment. A pause, Stop or another change cancels the
  handoff, and the next resume starts it again. If the copy cannot be prepared or
  started, the current file keeps playing and the failure is reported.

No still copy is kept; the second video player exists only during the handoff.
For WSS the same Metal layer is relied on to show the old frame until the new one
replaces it. Tests confirm the presentation of the new WSS frame, and video
layer readiness, which is not a confirmed presentation. The picture during these
handovers remains a visual check.

A running slot beside a paused one takes the change without a new renderer. A
slot released under resource relief has no picture to keep; it takes the new
values at once and loads with them at its saved position. A video then loads its
previous file and changes after resume. A WSS, image or GIF display added during
the pause starts with the current choice; an added video display uses the file
of the other slots and follows after resume. Stop, Apply, wallpaper changes and
Quit retire the renderer together with its remembered values.

A pending first startup keeps the rebuild path and its request. A running
transition follows
[settings changes during a transition](#settings-changes-during-a-transition).
HTML web wallpapers are not covered: they unload during pause.

### Media transitions

Binding rules since work order 25f (2026-12-05):

- On a normal change, by hand, by activating a playlist or by rotation, the shown
  wallpaper stays visible until the new one is ready. This applies to images, WSS
  scenes, videos, GIFs and web wallpapers in every combination.
- A temporary interruption discards neither a manually chosen wallpaper nor a
  pending playlist change.
- Ending the active playlist and stopping playback are different actions. Ending
  keeps the last adopted wallpaper and discards a pending change. Stop removes all
  wallpapers, discards pending changes, ends the playlist and shows the macOS
  background.

There is one transition path. A video file is first completed through the cache
([video cache](#video-cache-exports)); no second player or window exists during
that time and the shown wallpaper plays normally. Then one renderer per target
display is prepared without being visible. Readiness means:

| Format | Ready when |
| --- | --- |
| Image | the picture is decoded within the profile limit |
| WSS scene | the still frame is rendered |
| Video | the item is ready to play and the video layer reports a picture; the player stays at rate 0 at the start |
| GIF | the first frame is decoded in the background and set in the view; the animation does not advance |
| Web | the navigation has finished and the web process produced a snapshot; the snapshot content is not judged |

Video and web renderers are then ordered above the shown window while fully
transparent. A web page gets up to 1 s for two animation frame callbacks, a video
50 ms. Then all displays are adopted together: settings are applied, the new
window becomes opaque, playback starts and the old renderers are released.

Video, GIF and web preparation is limited to 20 s per renderer; after that the
change fails with "The wallpaper was not ready to be shown in time." A failure of
any candidate keeps the previous wallpaper and selection on all displays, is
reported and is not retried.

Limits: readiness is what the frameworks report, not a confirmed picture on glass.
WebKit offers no confirmation of a presented first frame. A page that paints later
through timers or loads content afterwards may be adopted before that content
appears, and plain, black or transparent pages are accepted on purpose. On a
covered desktop a page delivers no animation frames, so adoption waits the full
1 s. A page whose navigation never finishes now fails instead of replacing the
shown wallpaper. Security settings of web wallpapers are unchanged.

A pause, display or system sleep, display loss or real display change ends the
running preparation and releases its candidates. An explicit Apply stays pending
and is prepared again, with the settings current then, once all pause reasons have
cleared and a display is available. A playlist change ends as interrupted and its
playlist issues it again. Nothing is adopted during a pause. The old wallpaper
follows the normal pause rules, so a web wallpaper unloads and reloads. A new
Apply, Stop, deleting the requested wallpaper or Quit discards the pending choice.
Critical memory pressure releases the candidates and is handled like a pause.
Deleting the shown wallpaper removes it and keeps a different pending change.
Without an accepted wallpaper, for example at launch or after Stop, there is
nothing to keep and the desktop stays empty until preparation ends.

### Playlist video look-ahead

Binding rules since work order 25g (variant B of investigation 25e, accepted
2026-12-05). As soon as a playlist entry is shown, the following entry is
determined; if it is a video that needs a copy for the current quality profile,
the copy is prepared at once in the background. Only the file is produced: no
player, renderer, window or surface. It does not depend on the interval, an
estimate or a lead time, and a finished copy waits in the cache without any early
change. Only the immediately following entry counts; after an image, WSS, GIF or
web entry nothing further is searched. Nothing happens with the Original profile,
with a usable original or with an existing copy. At most one look-ahead exists.

The next entry is the one the next rotation takes. In order that is the following
member, after the last the first. In shuffle mode the entry is reserved in the
round when it is determined and counts as played only when it is shown; the
random and repeat rules are unchanged. Because the next entry is determined at
once, a membership or order change draws a new round right away instead of at the
next change.

Look-ahead and change share one job per wallpaper file and profile
(`VideoCopyJob`, built on the unchanged cache of
[video cache exports](#video-cache-exports)). A due change, or a manual Apply of
the same video, takes a running or finished job over; no second export starts.
The interval starts when the entry is shown; nothing is caught up or skipped. A
different export that is needed now cancels the look-ahead first, and a cache hit
leaves it running.

| Event | Look-ahead |
| --- | --- |
| members, order or mode changed | determine again; keep the job if the next entry stays the same |
| interval, frame rate, scene resolution, display change | keeps running |
| quality profile | cancel and prepare in the latest profile |
| manual or automatic pause, display or system sleep, no display, critical memory pressure, backup | cancel a running job, keep a finished copy; start again afterwards |
| manual Apply of something else, ending or switching the playlist, Stop, restore, Quit | cancel and release |
| its wallpaper deleted | cancel, wait, then remove the file |
| video cache cleared | cancel and clear; resume after the next entry has been shown |
| cancelled activation of another playlist | determine the next entry of the running one again |

A job that already serves a due change follows the rules of
[media transitions](#media-transitions) for interruptions and cancellation.

Failures: a failed look-ahead is only logged (error domain and code, no path) and
not repeated ahead of time. When the entry is due, there is exactly one regular
attempt, also if the failing job had already been taken over; if that fails, the
playlist ends with its usual message and the shown wallpaper stays.

An export that never ends: no time limit was added to exports. A due change that
waits for such a job waits like any preparation, with the old wallpaper running,
until the user chooses something else, switches the playlist off or stops. Every
wait for a cancelled job ends after 3 s at the latest, so choosing, Stop,
deleting, restore, Quit and a later preparation proceed. The abandoned temporary
folder is then removed by a preparation at least 24 hours later. A result that
arrives after cancellation is never published. This is verified with a simulated
export that ignores cancellation; the once observed preparation without a result
was not reproduced, and its cause stays unknown.

Cache: the 1 GB limit is unchanged. At most one additional copy, the one of the
following entry, is protected from trimming, only until it is used or the
look-ahead is released; two very large protected copies can exceed the limit until
then, as the shown and the incoming copy already could. Valid copies are not
deleted because the list changed.

### Delays when changing media

No general guarantee of delay-free media changes exists. The old wallpaper always
stays until the new one is ready; what differs is how long that takes:

- **First activation with a video not yet prepared:** waits for the whole
  preparation; no look-ahead can exist yet.
- **Automatic rotation, look-ahead finished in time:** no extra wait for the file;
  renderer preparation remains (readiness rules in
  [media transitions](#media-transitions)).
- **Automatic rotation, look-ahead still running:** the due change takes the
  running job over and waits for it.
- **Manual jump or double click:** a job for the chosen video is taken over if one
  exists; otherwise preparation starts then, with the same wait as the first
  activation. Only the immediately following entry is prepared ahead.
- **Existing cache copy, original usable, Original profile:** no preparation.
  Images, scenes, GIFs and web pages need no export, only their readiness.

### Settings changes during a transition

A change of quality profile, scene frame rate or scene resolution neither cancels
nor restarts a running transition, with one exception: a new quality profile
during the preparation of a video drops that preparation with its temporary files
and prepares the same request again with the latest profile, one export at a time.
In both cases the request, from a playlist or an explicit Apply, stays pending and
resolves once. The shown renderers take the change at once under the rules above
and below. Prepared renderers receive the latest combination when they are
adopted, before a scene player is created; a picture prepared for another limit is
shown and then decoded again. Intermediate choices of rapid changes have no
effect. A scene transition still keeps the raster size it was captured with until
the first live frame. A pause or display change during the same transition acts as
described under [media transitions](#media-transitions). Real preparation errors
are unaffected.

### Settings changes while a scene plays

Rebuilding for a new frame rate or quality profile retired the renderers before
the replacement scene had been prepared. The desktop window was gone for that
time and the macOS wallpaper appeared. A native WSS scene needs no new renderer
for these settings, so it takes them in its existing one:

- Frame rate: only `preferredFramesPerSecond` of the running Metal view changes.
- Quality profile: frame rate and drawable size limit change. If the size
  differs, intermediate textures of the old size are replaced, and the same Metal
  layer is relied on to show the previous frame until the next one is presented.
  A static scene redraws only if its size changes.
- Scene resolution resized in place before and still does.

Window, view, player, prepared scene textures, clock and Trail history stay, and
no second renderer or picture copy exists. Tests confirm presented frames after a
change in the same window; the absence of a visible flash remains a visual check.

A scene whose renderer reported a failure is rebuilt as before, and so is a
change made while an Apply or the first preparation is running.

### Profile changes while images, GIFs and videos play

A rebuild created a new window, view, player and decoded content, and a video
started again from its beginning. These formats now use the same path as a change
applied on resume:

- Image: window and view stay. The old picture is shown until the new decode is
  ready. Only the latest limit is decoded; returning to the shown one drops the
  running decode. A source smaller than both limits is not decoded again.
- GIF: window, view, player, frame source, frame index, position and remaining
  display time stay. Only the shown frame is decoded again, in the background,
  and only if its size would differ; the old picture stays until then. The new
  frame rate cap applies from the next planned frame.
- Video: window and view stay, and the current file keeps playing while the copy
  is prepared. The handoff to a second player is the one described above, with
  its short hold of the picture. A newer choice cancels the export or handoff in
  progress. A profile that resolves to the shown file keeps the player.

If a new image cannot be decoded or a video copy cannot be prepared or started,
the previous content keeps playing and the failure is reported. Pause, Stop,
Apply, automatic wallpaper changes and Quit cancel the preparation. The playback
status stays "playing" during a video export.

A renderer that reported a failure is rebuilt as before, and so is a change made
while an Apply or the first preparation is running. HTML web wallpapers still
rebuild.

### Video cache exports

Each export writes into its own temporary `.exporting` folder, because a
cancelled AVFoundation export can create its file after cancellation has
returned.

Removal of that folder is part of the job and is finished when the job ends,
also when its task is already cancelled. A first attempt runs at once. After a
failure, up to five further attempts follow outside the main thread after 10, 50,
100, 250 and 500 ms. Only the job's own folder is touched. A removal that never
succeeds is logged with error domain and code, without paths; folders abandoned
for 24 hours are still removed by a later export. A published copy whose job is
still removing its folder is protected from cache trimming.

Proven fault, corrected on 2026-12-05: under CPU load, removing the folder right
after a cancellation failed with `EPERM` and left it behind; this very probably
also explains a single failure of
`testRapidVideoChangesApplyOnlyTheLastChoice` recorded on 2026-12-04. Why macOS
refuses the removal is not conclusively explained. The export session is now
released before the removal; an additional benefit of that is likely but not
separately proven. Reproduction with synthetic video on the
development Mac, same probe, rounds under CPU load: 12 leftovers in 48 rounds on
`e02f462`, none in 66 rounds afterwards. A further run of 196 rounds (98 loaded,
1,076 export jobs) left nothing; one job needed a second attempt and took 11 ms
for its removal, the median removal took 0.1 ms.

Publication: if moving the finished export fails because the target exists, the
job uses the existing file only if it is a regular file within the cache budget,
playable, and matches the expected picture size and duration. Otherwise the
original error stands and the file stays untouched; other move failures are never
a cache hit, and a cancelled job takes nothing over. This failure was reproduced
only with two optimizers running concurrently; no way to trigger it inside one
app instance is known. There is no coordination between processes.

Regular Quit: the Library accepts no new playback or preparation, cancels running
video preparations and waits until they and their folder removals have ended. The
selection and the restore state stay as before. The wait ends after 3 s at the
latest; Wupsy then quits anyway, logs this, and a remaining folder falls to the
24 hour cleanup. Measured through the delegate's decision in a test process,
30 quits each, median and maximum: without export 11 ms and 17 ms (under CPU load
45 ms and 189 ms), during an export 11 ms and 38 ms (under load 21 ms and
108 ms). Not measured in the started app; forced termination, crashes and power
loss are not covered by the regular Quit.

Work orders 23 and 23b were accepted manually and technically on 2026-12-05,
including the reproduction under CPU load. Accepted limits: the points above
(cause of `EPERM`, benefit of the earlier session release, Quit measured in a
test process, uncovered kinds of termination), the check of an existing cache
file does not decode every video frame, and some seldom event orders are covered
only by forced tests.

### Image, video and GIF desktop pause

Static images retain their window and image view. A first decode already in
flight may finish while paused if its view still belongs to the renderer; a
decode that would replace a shown picture is dropped and repeated on resume. Video
retains its AVQueuePlayer, AVPlayerLooper and AVPlayerLayer. Pause sets the
playback rate to zero and stops the periodic health check. Resume starts
the same queue and health check without seeking. AVFoundation manages the
display surface and any queued decoder work.
A profile changed during the pause is applied afterwards
([settings changes during a pause](#settings-changes-during-a-pause)).

GIF keeps the displayed image and freezes its playback clock. Pause
invalidates the frame timer and drops the prepared frame; a running decode
ends without being shown. Resume schedules the remaining display time before
drawing another frame. An overdue frame keeps its deadline at the next frame
boundary, so pause time cannot advance the timeline
([GIF playback](GIF-PLAYBACK.md)).

Images, videos and GIFs use the same display-slot reconciliation and pause
reasons as native scenes. New paused video and GIF slots start with their
own initial frame. Aligning a new video to another slot would require a
seek across independent looping queues, and GIF frames are tied to the
local timer. Retained slots keep their positions. Resource relief may
discard the visible surface and GIF position. If all displays disconnect,
new media slots have no preceding player to restore. Video may use the
original source after a full disconnect.

During a sleep and wake transition, missing slots for retained formats are
parked while their playback remains paused. Their windows are ordered out.
The existing display matcher can reattach the same renderer to a returning
display ID once the surface is available. WSS uses its existing frozen
recovery draw. GIF timing, video position and still-image resources stay
with their respective players. Unmatched targets wait until stabilization
completes, which also prevents allocating a renderer for a transient display.

One cancellable task finishes the transition after five seconds without a
display configuration notification, bounded by fifteen seconds after wake
when the session and surfaces are available. These limits allow for display
topology changes that continue for several seconds after wake. During prolonged surface unavailability, parked slots
are released after 30 seconds of awake time. At completion, still-missing slots are released
and genuinely new targets follow regular startup. Stop, explicit Apply
and internal playback replacement discard parked slots. Resource relief
policies release parked slots immediately. Media playback that was running
before sleep resumes after stabilization once all pause reasons clear.
HTML playback and the library window lifecycle are unchanged.

### Display changes and display loss

A display message alone is no change. The Library compares All Displays and, for
every display in system order, its identity, frame, scale factor and color
profile with the configuration its renderers were last built or adjusted for. A
repeated message rebuilds no web wallpaper and neither cancels nor restarts a
running transition or preparation. It still restarts the wake quiet interval and
reconciles kept renderers of retained formats. A real change follows the rules
above; web wallpapers are rebuilt and a running preparation is ended. A pending
change survives that rebuild and is prepared for the new configuration
([media transitions](#media-transitions)).

An accepted wallpaper that finds no display to prepare for waits: selection and
`activeWallpaper` stay, no error is shown and no renderer exists. It is prepared
when a display returns and no pause reason applies. This covers web wallpapers
after a full disconnect or a wake without a display; retained formats keep their
slot reconciliation. Stop ends the wait. An explicit Apply without a display
still fails, and so does restoration at launch without one. Web wallpapers do not
take part in the wake stabilization. A requested change that loses all displays
while it is prepared waits in the same way.

A changed pixel size of a display, from resolution or scale factor, recomputes
the decode size of pictures and GIFs within the quality profile, upwards and
downwards. The same renderer and window stay and keep the old picture until the
new one is decoded; an unchanged required size decodes nothing. During a pause
the frozen picture stays while the window follows the display, and only the
latest size is decoded on resume; a GIF keeps frame, position and remaining
display time. Video files and their cache copies depend on the quality profile,
not on the display, and WSS scenes and web pages size themselves.

All display behavior is tested with simulated displays. Wired setups with several
physical displays beyond the tested HDMI trace remain unverified. Two code
observations have no correction: a wake deadline that expires during a long
inactive session ends the stabilization at once, and an editor save during
stabilization may leave a parked renderer with the previous scene (not
reproduced). A library window that was once not visible after wake is
unexplained, not proven fixed, and is investigated only if it recurs.

### HTML wallpaper pause analysis

The HTML renderer loads local content in a nonpersistent WKWebView and
requires user action for media playback. It currently unloads on pause.
WebKit's public media suspension API can stop audio and video playback,
but its contract does not freeze JavaScript timers, Web Animations, Canvas
or WebGL. WebKit may throttle hidden pages, which neither preserves a
visible paused desktop nor guarantees that all work has stopped.

An opt-in protocol for authored wallpaper pages could stop their own timers,
animation callbacks, CSS/Web Animations, Web Audio and Canvas/WebGL updates
while retaining the loaded page and its current image. This requires page
cooperation and representative WebContent and GPU measurements. Keep the
existing unload behavior for arbitrary pages until a reliable pause
contract can be verified.

### Apply outcomes

Library.apply starts an external WallpaperApplyRequest, whose outcome resolves exactly once. accepted means preparation and synchronous renderer startup completed for every current target display and ownership was handed to runtime; it does not promise a first visible frame or continued media health. failed covers preparation/validation/no-display/startup errors and stops partial renderer sets. superseded covers a newer apply, Stop, shutdown, caller cancellation or a temporary interruption; obsolete callbacks cannot affect successors. A request is marked interrupted when a pause reason or a real display change cancels its transition, or when its failed transition was overtaken by a display change. A request that is not an explicit Apply, and was not issued without a display, waits for a display instead of failing ([display loss](#display-changes-and-display-loss)).

Without an accepted wallpaper, an apply started under effective pause normally waits for resume. One exception is launch restoration with manual pause as the only reason and a display available. Native WSS, images, GIFs and video prepare their initial picture in an already paused desktop slot. No playback position is persisted across launches. HTML stays unloaded until resume. A restored playlist waits for resume before counting its interval. For ordinary startup, pausing cancels the preparation generation while keeping the request pending. Display/quality rebuilds retain a pending startup request and never revise a completed outcome. `activeWallpaper` stores the last accepted UUID. Pending or failed attempts preserve it, while Stop clears it. The in-memory active target may still be preparing and is not acceptance evidence.

With an accepted wallpaper every change is a [media transition](#media-transitions): the previous renderers stay until the candidates are ready, and failed preparation leaves the previous selection and renderers in place. An explicit Apply stays unresolved across temporary interruptions; other sources end superseded and interrupted. While a transition is pending, runtime errors from outgoing renderers do not interrupt it or replace the candidate's result. Runtime errors from the accepted renderer follow playback policy and leave the completed outcome intact.

### Save integrity and failure receipts

The loaded basis hashes exact manifest and referenced asset bytes, including hidden references, and verifies root/managed UUID ownership. mtime-only changes and unrelated files are not conflicts. This is local conflict detection, not a general multiprocess compare-and-swap. No-op Save verifies the basis without normalizing on-disk JSON. One immutable N snapshot may finish while Working N+1 remains dirty; closed sessions ignore receipts.

The Store actor serializes save with removal and verifies current Library ownership; a retained folder alone cannot authorize saving a removed entry. Manifest publication uses an exclusive same-directory temporary, preserves security metadata, flushes/closes, rechecks the basis and atomically renames. Precommit failure preserves the old manifest; postcommit failure produces a committed receipt/warning, never rollback. Cleanup only touches its owned temporary. No journal or hardware power-loss immunity is implied by manifest saves.

Generation installation writes/flushed/closes an exclusive temp, publishes with exclusive atomic link and syncs the directory. Even identical unknown bytes or symlink destinations are collisions. Retry may reuse only the exact live generation's recorded inode in that project, with a matching fingerprint. Prepare the actually published resources and recheck ownership/basis/all references before manifest replacement. N never publishes N+1 generations.

Save As freezes a snapshot and blocks concurrent edit/Undo/Save/close resolution until completion; it does not implicitly save A. Naming requires nonempty single-line ≤256 characters and ≤1024 UTF-8 bytes, without truncation; duplicate visible names are allowed. All copies are bounded, fingerprint checked, physically independent, and validated before exclusive directory publication and again at the final location. The Library replacement rechecks its old identity/content; that operation bounds Library JSON I/O to 512 MiB. Postcommit takeover/preview failures retain B and the committed receipt rather than deleting it or creating another copy on retry. Successful takeover centrally replaces the old session/bindings in one NSWindow, carries preview time/pause/zoom/presentation, and resets pan, transform mode and local Trail history.

### Workspace, gestures and close

Session layer/effect IDs survive reorder/delete/Undo. Parameter controls resolve them to current indices; stale selections cannot edit a new occupant. Layer deletion requires an explicit current layer selection and more than one remaining layer; effect/empty selections cannot delete the parent. Undo restores the deleted layer/selection and Redo restores the resulting neighbor selection. Revert to Saved is an undoable restoration of the session's saved model, not a reload from disk. Autosave and reload-from-disk are absent.

The static canvas draws on demand, without a player/display link, capped at 2560 pixels on its longest edge. Canvas coordinates are independent of that cap and backing scale. Numeric zoom is 0.05…4; Fit is computed, and pan/zoom never dirty the document. Double-click a visible image to enter explicit transform mode; ordinary image selection has no transform handles. Visible Storm selection activates the same handles through a session-only position/direction/length/spread adapter; no transform object is persisted for Storm. Corner drag scales proportionally about the opposite corner, Shift at mouse-down chooses independent scaling, rotation is counterclockwise radians without snapping. Escape cancels an active gesture before leaving the mode. Focus loss/mouse-up ends one Undo transaction; field editors retain their own Escape semantics.

Image transform and opacity updates can reuse prepared textures when the rest of the model matches. Fog and Storm parameter updates at unchanged layer slots can reuse immutable prepared resources. A fog mask descriptor change requires fresh preparation. Storm cache keys invalidate changed geometry. Edits incompatible with prepared resources require full preparation. Compatible updates keep player/clock/context ownership. Preview uses a separate coalescing worker with session/revision stale-result checks and keeps the last valid preview until replacement. Full resource replacement preserves elapsed time and pause/visibility but resets pointer/Trail history. Direction-field input unlocks after validated model/Undo adoption, without waiting for preview; authoring feedback also remains independent of preview currency. Active preview jobs pin only their referenced generation handles and coalesce pending revisions. Save does not wait for preview. Enlarging preview transfers the same surface. Presentation is session-only.

[Image rotation](formats/WSS-SCENE-FORMAT.md#image-rotation) evaluates a projected
basis from scene time and can share prepared image and effect resources across
parameter edits. Rotation adds no prepared textures, render passes or permanent
GPU buffers. A visible rotating layer with positive opacity can change a still
scene to continuous drawing, which uses the regular drawable and frame pipeline.
Removing the last effective animation returns the scene to on-demand drawing.
Image-based bubble refraction can use the pose of a hidden or zero-opacity
source while the visible effect keeps the scene ticking.

Fog speed dragging keeps the thumb and readout in local SwiftUI state. The native
preview draws the latest transient drift with the prepared renderer and texture
when the preview revision is current. Paused and on-demand views coalesce redraws.
Releasing the slider commits the final X/Y drift as one document revision and one
Undo step. If preparation is already pending, the preview worker reconciles the
committed values with the other edits.

For selected animated layers, the editor renews the player when leaving
on-demand drawing or resuming after pausing continuous playback. Renewal reuses prepared resources and carries the playhead.

An actual editor window transfer during continuous playback keeps the player,
clock, prepared resources and render contexts. The destination gets a fresh
MetalKit view after visibility is confirmed and the window event has returned.
The old view loses its delegate and releases its drawables. Eligibility follows
the playback mode for all effects. A static scene in playback renews its view the
same way and then draws on demand, retrying a frame that was not presented; a
reparented on-demand view can complete GPU work without ever presenting. If
playback stops before that renewal, the view is renewed at once. A transfer
within one window keeps the current view. A deliberately paused transfer uses
the same on-demand renewal immediately, so the destination can present a still
frame and support frame stepping.

Paused frame stepping moves the scene clock by one interval of the editor's
target frame rate. Every step counts although rendering may skip targets, and
the first effective step clears the editor's transient CursorTrail history.
Only the expanded preview's key window handles unclaimed plain Left and Right
arrows at the end of the view responder chain. They use the frame buttons'
actions and check live availability even while button updates are pending.

A new Metal view has nothing to show until its first frame is presented. When a
player is renewed within one window, the stopped view therefore stays in place
below the new one, still showing the last presented frame. It is removed and its
drawables released once the new player reports a presentation
(`presentedTime > 0`; GPU completion alone is not enough). It has no delegate and
submits nothing. At most one such view exists: further renewals before a
presentation keep the older image. Window transfers and shutdown remove it at
once.

Close routes share Save/Don't Save/Cancel, await in-flight Save and recheck later dirty work. Deferred AppKit termination resolves all sessions before desktop cleanup. Cancellation or save failure keeps sessions intact. Save/Save As/Revert/Close must not race an active/finalizing stroke; finish/cancel it first. Undo/Redo operates on immutable generations after the transaction ends.

### Layer list order

Model, identity map, manifest and renderer use painter order, back layer first.
The editor's structure list shows the front layer at the top.
`WSSLayerListOrder` is the only translation: it reverses the layer groups (a layer
with its effect rows, which stay in processing order) and the step direction of
the layer arrows. List drag boundaries are resolved against the stable IDs of the
rendered snapshot. Option-Up/Down are handled in the editor window's `sendEvent`
while the list is first responder, because the native list treats an
Option-arrow left to it as a jump to its first or last row. Model operations such as move, duplicate and delete take model
indices. The depth target picker follows the list order.

Marks have one source, `Layer.Content.listSymbol`: image layers carry a picture
symbol, every other layer type the FX mark of the effect rows, so a new effect
type needs no list code. Revert keeps a surviving selection and otherwise selects
the front layer, as opening does.

### Layer list updates

Each `ForEach` element must keep a single stable row root. Switch between the title
and the rename field inside that container. A conditional `Group` at the root can
invalidate measured row heights and move the visible list during selection.
Keep the live rename draft and focus callbacks outside the equality check.

For ordinary rows, `WSSStructureRowContent` compares document identity and the
typed `WSSStructureRowPresentation`. Include every value that affects the row,
including scale, enabled state, help and accessibility text. Geometry edits that
leave these values unchanged can reuse the content. Actions resolve the stable
layer ID against the current document. The native visibility button must refresh
its action even when its appearance needs no update.

Run the [app integration test](../scripts/editor-list/README.md) when changing
row structure or selection. It checks native selection, visibility and transient
scroll changes after traversing the list in overlapping steps.

### Editor resource limits

Scene validation and resource preparation report an excess as invalid data, which
stays the behavior for files. When an editor action is rejected,
`exceededEditorLimit` inspects the candidate and replaces the error with the
typed limit. It only explains a rejection and never decides acceptance. Slime
and Slime Puddle limits have their own typed errors. A new regular budget in
validation needs its explanation there.

The raindrop limit message was also checked manually.

Not separately confirmed: the Rain mask limit message is neither reproduced nor
tested. The aggregate vector field budget (128 MiB) still reports the general
error; it was not reproduced. At the effect count and pass limits the add menu
entry is disabled without an explanation. The Storm segment budget cannot be
reached with the layer limits.

Editor messages use native `NSAlert` dialogs with their system layout. Titles
stay leading-aligned: `NSAlert` offers no alignment, and its views are not
manipulated.

### Layer duplication

Duplication is one document transaction. The copy follows its source in painter
order, so the list shows it directly above. It assigns new editor layer and
image-effect IDs, and a fresh persistent ID to a copied image depth target. A
copied Music Notes layer keeps its existing target and path. The candidate must
pass manifest and native resource validation. Copies share immutable assets
until edited. Undo and Redo restore model, editor identities, selection and
referenced generations. CursorTrail layers stay duplicable within the scene
budget.

### Scalar mask transactions

Supported target slots are Ripple, Clouds, Rain and Fog. Session/layer/effect identities locate a slot; paths are resources, not editable-target identities. Mask management and direct paint are distinct from parameter-only updates. Masks are scalar R8 with preserved UV scale; grayscale PNG encoding is decoded back to verify identical bytes, without color normalization. Image-oriented mask coordinates use the inverse layer transform; Rain uses its region geometry and Fog uses the full logical scene. Its Canvas tint applies the same vertical
envelope as playback using height and softness, with no animated noise. A first
direct stroke on unmasked fog reads a temporary white bitmap and publishes
its first generation only when the stroke changes coverage. Undo restores the
absent reference. The Canvas displays absent fog masks with a reusable 1×1
white sample, without allocating a bitmap or asset on selection. A fully black fog mask is validated and classified during
preparation without texture upload. The prepared classification suppresses its
draw, animation demand and effective-effect contribution.

A CPU stroke freezes target revision/resource and settings. Per-texel maximum coverage makes one stroke independent of event count. With old value m0 and coverage c, paint is m0+(opacity−m0)×c (absolute target), erase is m0×(1−c) and ignores the brush opacity: a fully covered texel becomes 0. Both compute from the value before the stroke; repeated strokes move a soft edge further towards the paint target or towards 0. Painted puddle shapes use a hard brush at full opacity. Quantization clamps and rounds 255×value to nearest, ties away from zero. Falloff is 1−smoothstep(0.5r,r,d); tiny brushes use deterministic 4×4 footprint integration. Stamps use diameter/8 spacing with residual carry, include the final point and break outside segments rather than bridge them.

Cancel restores exact pre-stroke bytes; no-op finish creates no generation/history. Changed results encode/stage/validate asynchronously, then recheck session/revision/resource before one catalog/model/Undo adoption. Shared originals and other slot references are unchanged. Undo retains generations rather than replaying pointer events. CPU full pre/result R8 plus Float coverage storage can approach 192 MiB at the scalar pixel limit, excluding codec/renderer allocations; this is separate from the vector-paint 128-MiB work ceiling. Pending preparation pointer input is bounded; no per-pointer-event project file writes or encoded PNG publication occur.

## Editor magnetic snapping

Snapping is an editor aid in the canvas move path only: `WSSCanvasScrollView`
corrects the center that `WSSCanvasGesture` computed before
`updateCanvasTransform`, so a move stays one transaction. Document, WSS format
and renderer know nothing about it. `WSSCanvasSnapping` is pure geometry: used
bounds relative to the layer center, per-axis targets, thresholds in view points
and hysteresis. The bounds are computed once when a move starts.

Visible-content bounds come from the image textures the static canvas has
already prepared (`WSSAlphaBounds`). Textures in private storage stem from
sources without alpha and count as opaque. Shared textures are read at level 0
in strips with one buffer of at most 8 MiB, off the main thread, one analysis at
a time in the process. Only the convex hull of the visible texel edges is kept,
per editor session and keyed by content fingerprint, texture size and `uvScale`;
a late result therefore never describes a replaced image. The analysis task holds
the texture until it ends and is cancelled when the document closes. No analysis
is started during a move, and a move without a ready result does not snap.

`WSSSnappingSettings` holds the two preferences shared by all editors. Tests
inject isolated defaults. Guides and content frame are a click-through overlay
(`WSSCanvasSnapOverlay`).

## Web import boundaries

What the user selects decides what is copied; page content never does.

- A selected HTML or HTM file is copied alone into its own `Wallpapers/Web/<name>/`
  folder under its original file name. Its parent folder is neither inspected nor
  copied, so unrelated links or special files there do not affect the import.
- A selected folder must contain `index.html` at its top level. There is no choice
  of another start file; such a project needs its start page renamed to
  `index.html` to be imported with its resources. The whole tree is
  inspected before and after copying, within the
  [web project limits](#web-project-limits), and published as one web project.
- Wupsy does not parse HTML, CSS or JavaScript for dependencies. A single file
  that references other local files therefore renders without them. The
  post-import notice and the format overview point to folder import.
- A rejected folder is explained by what it contains. An HTML page at its top
  level, or `index.html` one folder below, gets the missing-`index.html` message;
  other folders get a neutral "no supported project" message. This inspection
  only selects the text and never a start file.
- The native open panel carries only a short general message. AppKit widens the
  panel to fit its message on one line, so longer guidance does not belong there.
- A selected link, or a link or special file anywhere in a selected web project
  folder, is rejected. A staged single file must still be a regular file before
  publication.
- The desktop WebView grants file read access to the managed folder of that
  wallpaper only. Network access of web wallpapers is not restricted by this rule.
- Wallpapers imported by earlier versions keep their stored files, including any
  parent-folder content copied at that time. Wupsy does not clean them up.

### Web project limits

`WebProjectImport` checks new web project folder imports from metadata only; no
file content is read for it. The `index.html` at the top level is required first,
then one walk stops at the first violated rule:

- At most 50,000 entries, files and folders together.
- At most 29 path levels below the project folder.
- Names and paths must satisfy the library backup rules, applied to the whole
  backup path `payloads/<UUID>/source/…` by the same function
  (`LibraryBackupLimits.path`): composed Unicode up to 1024 bytes in total and
  255 per name, no colon, backslash or control character, no names that differ
  only in case or Unicode form. Finder aliases are refused.
- No limit for the total size or a single file size.

From 2,000 files or 1 GiB total size on, a confirmation shows folder name, file
count and size. It is a confirmation only, not stored, and bypasses no check.
Declining imports nothing; in a batch the other items continue and the report
names the declined folder. The folder is measured again after a confirmation, and
the staged copy is checked again with the same rules. A copy that grew
considerably (more than 10 % and more than 100 files or 100 MiB beyond the
confirmed values, or beyond a confirmation threshold when none was asked) is
refused.

Before copying, free space on the library volume must cover 1 GiB reserve plus
the bytes that cannot be cloned (files on another volume, or a destination without
file cloning) and, where files can be cloned, 4 KiB per entry. The check is an
estimate: a clone may still need real space, other processes may use space during
the copy, and an unknown capacity does not block. A failing copy is reported and
its staging removed.

These limits apply to new imports only. Stored projects are not checked, changed
or migrated, and backup restore is unchanged. The 50,000 entry limit per project
does not guarantee that a whole library stays within the backup budget of 100,000
files; there is no global library limit. A running copy cannot be cancelled and
shows no progress. The [next start](WSS-RESOURCE-CLEANUP.md) removes what an ended
process left behind.

### Native scene import

A scene import stores `scene.wss.json` and the files it refers to
(`referencedPaths`, the same set a library backup stores), each once and with
their relative folders. Referenced sources are opened without following links and
cloned where the volume allows it. Unreferenced files and folders stay in the
source; they are neither searched nor copied and do not affect whether a scene is
accepted, even if they are links or special files. Checked are the source folder
and the manifest, every referenced file with each folder on its path, and the
staged copy as a whole. A link, a special file or an escaping path there rejects
the import. Scenes imported earlier keep their stored files.

AppKit stores the expanded open-panel size in the app preferences
(`NSNavPanelExpandedSizeForOpenMode`), so a width once forced by a long message
persists. The app does not migrate that value.

## Web wallpaper thumbnails

A web wallpaper (not a GIF) without its own `preview.jpg` in its folder gets a
generated static Library picture. A project `preview.jpg` stays authoritative.
`WebThumbnailStore` owns requests and files. Each picture is taken in a separate
short-lived process (`WebSnapshotProcess`, with `WebSnapshotSession` inside it).
The desktop renderer, the live preview and their web views are not used or
touched.

**When.** Once after a new import, without delaying it, and on demand when a
preview of an entry without a picture appears. Nothing is walked or generated for
the whole library at launch. One capture runs at a time. A queued request is
dropped when no view waits for it any more; a running one ends within its limit.
Closing the main window cancels all captures and starts none until it is back.
Removing a wallpaper cancels its capture and deletes its picture. Captures count
as runtime maintenance work and end before shutdown, backup and restore.

**Capture process.** The installed Wupsy executable is started once per picture
with `--web-snapshot-helper`. `WupsyEntry` branches into this mode before restore
recovery, Library, preferences, single instance checks, windows or the menu bar
item exist; the process has no Dock or menu bar presence and is not a service or
login item. It receives only the parent process ID, a job ID, the managed entry,
its folder, the rule list folder and the time limits. It inherits no descriptors
besides the result pipe, and writes no files except WebKit's compiled rule list
and caches.

**Page.** A temporary `WKWebView` of 1920 × 1080 points loads the managed
entry with the same non-persistent data store, media rule and local read access as
the desktop. It sits in a fully transparent, click-through, borderless window,
because WebKit runs animation frames only in a visible window. The load event is
awaited for at most 6 s, then 1.5 s settle time pass before the public snapshot
call. A plain white or black picture counts as nothing drawn and is taken once
more after another 1.5 s. The result is scaled to 1280 × 720 on white
(transparent content looks as on the desktop) and stored as JPEG; views decode it
through the shared thumbnail cache.

**Lifecycle and time limits.** The parent allows 12 s from process start and does
not depend on the process or WebKit answering. After a result the process exits by
itself. On the deadline, on cancellation (removed wallpaper, closed main window,
shutdown, backup, restore) the parent sends `SIGTERM` to its own child, `SIGKILL`
300 ms later if needed, and reaps it before the next capture can start. WebKit
processes are never signalled; those serving the capture process end with it. A
thread of the capture process, independent of its main thread and of WebKit, ends
it after the same limit and as soon as its parent is gone, which covers a crashed
or force-quit Wupsy. The page itself gets 11 s, so that a timeout is still
reported.

**Result.** One message on a pipe: protocol tag, job ID, kind and byte length,
then the JPEG, at most 4 MiB. It is accepted only after a normal exit, with the
matching job ID, the exact length and a completely decodable JPEG of the expected
size. The capture process never writes into the cache; the parent writes it
atomically.

**Correction.** An earlier version of this section, for the capture inside the
main process, stated that view and window were released after success, failure,
timeout and cancellation. That was wrong after a timeout: the pending snapshot
call kept the view, its window and its data store alive. Even once released, a
page with an endless script kept its WebKit content process busy until the owning
process ended. The session now waits for the snapshot without holding the view,
and the end of the capture process is what reliably ends the page.

**No network.** Loading a page runs its scripts. The temporary view therefore
blocks `http`, `https`, `ws`, `wss` and `ftp` with a WebKit content rule list,
refuses other navigation schemes, removes peer connections and speech synthesis
and denies media capture. Without a compiled rule list nothing is loaded. The
desktop wallpaper keeps its unchanged network access.

**Storage.** `~/Library/Caches/Wupsy/WebPreviews`, derived data outside projects,
WSS files and backups; at most 200 files and 64 MiB, least recently used first.
The file name holds the wallpaper ID and a fingerprint of the managed path, the
start page (file number, size, modification time) and the folder. A replaced or
changed start page gets a new picture. Other project files changed in place are
not detected; Wupsy never edits imported web projects. Damaged files are removed
and made again, results for removed or changed entries are dropped.

**Failures** keep the placeholder and are not retried until Wupsy restarts. A
page that never answers leaves a marker, so it is not loaded again unless its
start page changes or the cache is deleted.

Limits:

- Content from the network is missing in the picture. A page that is empty or
  plain white or black without it keeps the placeholder.
- The picture is one early state. Content appearing later than about 1.5 s after
  loading can be missing; media that needs a user action is not played.
- Animation frames need a visible Space; over a full screen app or on a locked
  screen an animated page can end without a picture until the next start.
- A page with a script that never ends costs one capture of at most 12 s with a
  busy WebKit process. The marker keeps this to one occurrence per wallpaper.
- Each capture starts a process: about 0.3 s more than a capture inside the main
  process (measured once on one Apple Silicon Mac, macOS 27.2), and its WebKit
  processes (together roughly 280 MiB for a simple page) are not shared.
- Name lookups by resource hints: with the rule list, a page with `dns-prefetch`,
  `preconnect`, `prefetch`, `preload` and link hints caused no lookup by any
  process of the capture, while the same page without the rule list caused several
  (checked once in the system resolver log, macOS 27.2). This is not a complete
  network security analysis.

Tests: `WebThumbnailTests` runs the built executable in capture mode. It reads
the WebKit processes (web content, graphics, networking) from the capture
process's own `launchd` domain and checks that they and the capture process no
longer exist: after success, after endless scripts in the main document and in
frames, after cancellation, removal and shutdown, after a crash of the capture
process, after a regular or forced end of a stand-in parent process and after the
process's own time limit. Manual acceptance with an endless script on 2026-12-04
showed the expected processor load and its release after about 12 s.

## Picture resource limits

Decisions on protection against oversized resources, approved on 2026-12-04
and completed with work order 17:

| No. | Decision | State |
| --- | --- | --- |
| E1 | Normal images: at most 150,000,000 pixels and 32,768 per side; no file size limit | accepted |
| E2 | GIF: canvas at most 16,777,216 pixels and 8192 per side, at most 20,000 frames, checked at import too; no file size or summed frame pixel limit | accepted |
| E3 | Web project folders: hard limits of 50,000 entries and depth 29, names compatible with library backups ([web](#web-project-limits)) | accepted |
| E4 | Web project folders: confirmation from 2,000 files or 1 GiB on | accepted |
| E5 | WSS import copies only referenced files ([scenes](#native-scene-import)) | accepted |
| E6 | Reject cut or incomplete images and GIFs on new imports, where detection is reliable | accepted |

All limits are inclusive. `MediaResourceCheck` reads the header only: PNG and GIF
sizes at their fixed positions, otherwise ImageIO properties, and for GIFs the
frame count before any frame is described. Import, the central `ImageLoader`
decoder (thumbnails, desktop, transitions), `GIFPlayer` and Apply use it. Files
are never changed or scaled down to fit a limit. Image resources inside WSS
scenes and in the editor keep their [own limits](#editor-resource-limits).

Diagnostics follow the stage that refuses a picture. A refusal by the header
check reports its media reason; a file that passes it but gets no picture from
the decoder reports the general image decode diagnostic. A cancelled load reports
cancellation only, even if a decoder result arrives afterwards.

Stored library entries beyond a limit stay unchanged. Their preview shows a
warning symbol with the reason, and Apply reports it before the running wallpaper
is touched. Backup restore is unchanged.

`MediaFileIntegrity` detects cut files from their own structure, without
decoding and without ImageIO status values. It runs for new imports only, so
stored entries within the limits stay usable. Data behind the end of a file is
accepted.

| Format | Detected | Not detected |
| --- | --- | --- |
| PNG | every chunk up to `IEND` | |
| JPEG | segments and image data up to the end marker | |
| GIF | a cut inside a block | a missing trailer or a cut exactly between blocks, since some writers omit the trailer |
| TIFF | every image directory with its values, strips and tiles | damage only in trailing metadata sub-directories such as Exif; BigTIFF is not judged |
| HEIC | essential top-level boxes | damage that leaves all box lengths satisfied |

Other formats are not judged. macOS itself provides no size and no picture for
some large GIFs with implausibly little data, for example a single color
5120 × 2880 file of about 10 KB; Wupsy reports these as not decodable. Playback
speed of large GIFs remains limited ([GIF playback](GIF-PLAYBACK.md)).

### Static scene resources

Static desktop scenes draw on demand. Resume uses one explicit draw, with AppKit
invalidation as a fallback if a drawable is unavailable. Image conversion and
readback use separately owned buffers. Stopping releases the player and its
drawables. Closing the library window releases the live library preview.

## Windows and activation

Wupsy is an accessory app (`LSUIElement`) for its whole run. Opening or closing
editors never changes the activation policy: switching it while the app was
active made macOS activate the previous app. Consequences: no Dock icon, no
Command-Tab entry and no visible Wupsy menu bar; menu key equivalents still work.
`WSSEditorCoordinator` shows an editor through `focus()` (restore, order front,
activate). Its `openEditors` list feeds the menu bar extra: opening order, the
in-memory Library title or the document title for drafts, numbered when equal.
It reads no files, since menus update on every document change. Command-W is
`CloseWindowCommand` (`performClose` on the key window), because the custom save
command group replaces the standard Close item.

When an editor window closes, `WSSEditorWindowController` removes its content
(`windowWillClose`). Keep this: on macOS 26 under heavy load AppKit can keep a closed
window forever, because its internal window animation never ends. Only the empty window
then stays in memory, never the document or a renderer. `WSSEditorWindowReleaseTests`
checks it, also with an open pattern popover.

Only the separate alert-only processes for startup recovery errors and restore
restart set `.regular`, so their dialog is reachable without a running app.

Spaces, Mission Control and App Exposé were checked manually. Once, choosing an
editor on another Space under **Open Editors** switched there and immediately
back; repeated trials did not reproduce it, and the cause is unexplained.
Investigate again only if it recurs. In successful switches from an inactive
Wupsy, AppKit can briefly make the previously key window key before the chosen
editor, so that sequence alone does not indicate the fault.

## App settings, errors and interface size

Settings opens from the menu bar extra or the Library's three-dot menu.
Appearance holds interface sizing; Playback holds All Displays, Pause on Battery
and Power Saving; Library opens backup and restore; General holds Launch at
Login and automatic update checks. The menu bar extra shows playback status and
offers Open Wupsy, pause or resume, desktop widget editing, Settings, a manual
update check, About and Quit. Picture quality, scene resolution, frame rate and
Stop stay in the Library window. Interface sizing (100%, 125%, 150%) is one
live, UserDefaults-backed setting; canvas coordinates, zoom and wallpaper
rendering keep their units, see [interface size](anleitungen/EDITOR.md#interface-size).
The setting is the integer `interfaceScale` in the app's preferences; missing or
invalid values use 100%. SwiftUI reads the shared metrics from its environment,
also at the roots of separately hosted AppKit windows, and native input fields,
validation hints and app-owned Canvas controls consume the same metrics. Window
limits and saved positions and sizes stay in AppKit points. Canvas fit, zoom,
panning and Retina pixel conversion are unaffected, and larger handles and hit
areas keep the original geometry centers, including Bézier anchors and grips.
Library arrow keys follow the visible grid and change selection and preview
without applying.

Import, playback preparation and editor opening share localized WSS failure
messages with copyable technical details. Only a higher declared WSS version or
an unknown field, effect or layer type may suggest a newer Wupsy version;
invalid data, resource failures and storage errors keep separate guidance.

## Library order and metadata publication

library.json and Library.items retain the same internal order; the canonical visible
order is its reverse. Imports and native First Save/Save As append internally.
Library.move expresses placement before/after a target UUID in visible order. The
Store reloads the current array, rejects missing/self/duplicate identities and
atomically writes only an actual permutation; wallpaper values stay unchanged.
No order preferences or backup format changes are needed.

LibraryEditQueue serializes import (one entry at a time), removal, rename, native
publication and moves through their MainActor model publication. This deliberately
includes each source preparation, avoiding a new split-commit API across import and
native publication. Batch entries release the queue individually; native thumbnail
preparation runs after release. A long single import can delay a move, but cannot
publish an old append after a move snapshot. Maintenance admissions cover queued
work; cancellation is checked on acquisition, while committed results always publish.
The existing Store mutation barrier still protects backup snapshots. Direct Store
calls are low-level/offline operations, not a second live Library writer.

An import batch identifies explicitly selected native manifests before running
individual imports. Duplicate representations of the same WSS entry share one
operation. Safe relative references from the decoded document identify selected
resource files and ancestor directories within that project. Separately selected
unreferenced files remain independent. The committed manifest confirms which
components were covered. Failed projects report identified components as
unimported. A manifest that cannot be decoded supplies no resource associations.
The planner neither copies resources nor changes Store validation, staging,
atomic publication or rollback.

The Library grid and playlist's available-wallpaper picker use LibraryOrder.visible;
there is no sort mode. Missing/invalid saved selection falls back to the last
internal item. Thumbnail drags carry an ephemeral context UUID and wallpaper UUID
using a separate library-entry UTType. Search, filters, page, visible membership
and maintenance changes invalidate that context. Card halves select before/after;
the trailing drop surface means after the last visible UUID, including filtered
views. Only Library.move receives the UUID command; no filtered array is persisted.
A controller rejects concurrent drops and invalidates accepted capabilities before
awaiting persistence. Native SwiftUI dragging handles click/drag thresholds; real
button/double-click/context-menu interaction remains a macOS GUI acceptance check.
A noninteractive AppKit bridge scrolls the existing clip view near its edges during
a hovered library drag, using common/event-tracking run-loop modes.
See [library reorder regression checks](LIBRARY-REORDER-QA.md).

## Named playlists

playlists.json stores named v1 collection definitions and playback metadata. Only one playlist rotates; activation requires two distinct available library items. Double-clicking an active playlist does not restart it. Sequential and shuffle modes preserve the current wallpaper and remaining interval when switched. Shuffle consumes each entry once per round and avoids immediate boundary repeats; changing active membership/order starts a new round with Current consumed. Shuffle bags are not persisted.

Binding rule: temporary interruptions and changes of playback quality or frame rate never end an active playlist permanently. Quality profile, scene frame rate and scene resolution do not cancel a running change ([settings during a transition](#settings-changes-during-a-transition)) and do not change the remaining interval. Pause and missing displays freeze rotation; Resume continues the remaining interval without catching up. A temporary interruption never ends a playlist: manual pause, system pause reasons, display or system sleep, display loss and display changes may cancel a running change, but the playlist stays active and the same entry stays pending. It is prepared again once, after all pause reasons have cleared and a display is available; the cancelled preparation has no effect. Manual Apply/Stop disables rotation without deleting definitions, and a pending entry never undoes it, an explicit deactivation, another activation or Quit. While a rotation change is pending, its playlist cannot be deleted and its playback mode cannot be changed; name, membership, order and interval stay editable, and switching the playlist off ends it and unlocks everything. While an activation is pending, membership, order, interval, mode and deletion are locked for the involved playlists ([cancelling an activation](#cancelling-a-pending-activation)). These locks predate work order 25b, which lets them last longer because pending changes now stay pending through a pause. Real preparation or playback errors and replacement by another request still stop rotation rather than retrying. Failed activation of another playlist can attempt one restoration of the previous activation/remaining interval; newer activation, Apply, Stop or Quit prevents stale restoration. Accepted activation is restored on launch with a fresh full interval, not a persisted shuffle bag. Definitions may be empty; deleting them never deletes wallpaper data. The former singular playlist.json is ignored, not migrated or deleted.

### Cancelling a pending activation

A pending playlist activation can always be cancelled with its playlist switch,
also during a pause, a missing display or a settings change. The switch shows on
for the activating playlist and stays usable; the other playlists' switches are
usable too, and switching one on replaces the pending activation. The cancelled
preparation, including a video export and its temporary folder, is dropped and a
late result has no effect. Pause reasons are not changed.

- Nothing of the requested activation has been saved, so cancelling only
  withdraws it. A playlist that was active before stays active and continues
  with its remaining time. Switching that previous playlist off instead ends
  rotation altogether.
- Cancelling the activation restored at launch, or the reactivation of the
  active playlist, ends rotation like switching an active playlist off.
- The shown wallpaper stays during preparation of every format
  ([media transitions](#media-transitions)), so cancelling leaves it running. If
  nothing was shown, for example after Stop or at launch, nothing appears.

Switching off an active playlist whose rotation change is pending discards that
change; the last adopted wallpaper stays visible and no later adoption or resume
of the playlist follows. A due rotation that is not ready yet leaves the running
wallpaper in place; the entry counts as played only on adoption and the interval
starts then, without catching up or skipping. The video of the following entry is
prepared ahead of time ([look-ahead](#playlist-video-look-ahead)).

### Choosing an entry

Since work order 26, manually accepted on 2026-12-05. A double click on a row of a
playlist, or its accessibility action "Play from here", plays the playlist from
that entry. A single click on a row only [marks it](#marked-entry). The wallpaper cards
of the library keep their meaning: applying there ends rotation. The switch and
the double click on a playlist in the sidebar are unchanged.

There is no second playback management; the choice uses the existing activation,
rotation and [media transitions](#media-transitions). Like an activation it ends a
manual pause, stays pending through temporary interruptions and begins the full
interval only when the entry is shown.

| Situation | Effect |
| --- | --- |
| playlist not active, or another one active | the existing activation with the chosen entry as start; withdrawing or a failure follows [cancelling](#cancelling-a-pending-activation) and the restore rule |
| another entry of the active playlist | a jump: a pending change is dropped, rotation continues from the chosen entry |
| the shown entry of the active playlist | only the interval starts anew; renderer, player and look-ahead stay; a pending change is dropped |
| the entry that is already pending | nothing happens |
| the chosen entry cannot be played within the active playlist | the shown wallpaper stays, the playlist stays active with the time that was left, and a message is shown |

Rows can be chosen while their playlist is locked for editing. A playlist with
fewer than two entries cannot be activated this way either. In shuffle mode the
mode stays; the current round survives a jump, and the chosen entry leaves the
round once it is shown. Starting a playlist begins a new round with the chosen
entry consumed.

The [look-ahead](#playlist-video-look-ahead) job of the chosen video is taken over,
running or finished. A job that is no longer needed is cancelled, finished copies
stay, and after the adoption the following entry is determined and prepared.

### Marked entry

Since work order 26b, manually accepted on 2026-12-05. The playlist page highlights at
most one row. The mark is view state of that page: it is not saved, and setting it
requests no playback and changes no timer. It is distinct from the "Current" label,
which keeps naming the entry on the desktop.

| Event | Mark |
| --- | --- |
| single click, double click or "Play from here" | that entry |
| the page's playlist successfully shows an entry (switch, rotation in order or shuffled, jump, restoration at launch) | follows that entry |
| look-ahead, a pending change, a failure, a cancellation, restoring the previous playlist | unchanged |
| the page is opened while its playlist is shown | the shown entry, scrolled to the middle |
| the page is opened otherwise | none |
| the marked entry is removed | none |
| rotation ends, or the entry is reordered | stays with the entry |

`WallpaperPlaylist.adoption` announces each shown entry; restoring after a failure
is not announced. The list scrolls only when the page opens. Later changes move the
mark and never the list, so editing, dragging and manual scrolling are not
disturbed. This behavior is accepted; automatic scroll following is not required.
It would need to know whether the user is scrolling, for which macOS 14 offers no
API.

The highlight uses the system selection colors: accented in an active window, gray
in an inactive one. The main window is always dark.

## Maintenance and filesystem boundaries

High-level maintenance admission and the filesystem mutation barrier solve different problems. Whole-job backup/restore leases exclude competing maintenance. `LibraryBackupCoordinator.run(library:)` returns one `LibraryBackupResult` after the lease has ended, without a final message; the settings use the same job through `start(library:)`. Complete and incomplete results mean that the verified backup was published. Snapshot cleanup ignores cancellation, so a cancelled backup is not reported as a failure. Counted library mutations drain before a snapshot or terminal restore. Do not hold the final filesystem barrier while waiting for editor saves, dialogs or native publication. Deferred tasks need a live admission; cancelled tasks remain owned until completion. Terminal shutdown flags are one-way and require process restart, not reconstructed live controllers.

Paths are descriptor-relative/no-follow where required. Reject symlink traversal, special files, ambiguous Unicode/case names and destinations not owned by the operation. Cleanup is limited to proven ownership/token/inode scope; a plausible UUID or directory name is insufficient. Atomic rename is not a substitute for durable journaling when multiple roots/preferences must change.

[Backup format](formats/BACKUP-FORMAT.md) defines saved-state snapshots, inventories, resource closure, size limits and no private-data redaction guarantee. [Restore transaction](formats/RESTORE-TRANSACTION.md) defines fixed slots, intent journals, sync ordering, preference projections, rollback, postcommit cleanup and startup recovery. Recovery runs before normal controllers. Restore must not activate backed-up wallpaper/playlist state or write back old runtime state after publication.

## Update installation

`UpdateInstallCoordinator` runs one update against the abstract `UpdateEngine`; `UpdateInstallPresentation` shows it. `SparkleUpdateEngine` is the only file that imports Sparkle and uses its public interfaces only. The production key and feed address come only from `scripts/update-settings.json`. While its key is empty, builds carry neither: Sparkle refuses to start, a manual search reports that checking is not possible and an automatic search stays silent. [Signed updates](releases/DISTRIBUTION.md#signed-updates) describes the publishing side.

- All decisions (editors, backup, consent to an incomplete backup) come before the download. A prepared update is approved or withdrawn in the same call and never waits for the user: from that point any end of the process installs it.
- Only `approved` may lead to an installation. Every other orderly quit withdraws the update first. A withdrawal counts only once the engine is idle; if that cannot be confirmed, Wupsy refuses to quit until the user allows it.
- `WSSEditorApproval` binds a decision about unsaved changes to the document revisions. Later edits, input drafts or new unsaved editors invalidate it.
- The maintenance job `update` excludes backup and restore from the download on, but keeps the state `normal`, so wallpapers and editors continue.
- If the installer is lost while the quit question is open, Wupsy stays open. `UpdateInstallAttempt` is written before the download and before the approval, and assessed once at the next launch.
- Cancelling the calling task does not end a backup; the coordinator uses `LibraryBackupCoordinator.cancel()`.
- One nonmodal `UpdateWindow` accompanies the whole operation. It hides while the editor question or the backup is in front and returns at the same place. It stays visible while Wupsy is inactive (`hidesOnDeactivate` is off); other apps can cover it. The activation policy never changes; only a manual request activates Wupsy.
- An automatic search stays invisible until it has an offer, and its failures stay silent. `UpdateReminder` blocks a version the user declined for seven days, for automatic offers only.
- "Wupsy was not changed" appears only after a confirmed withdrawal that came before the approval. `UpdateInstallCoordinator.reached` tells how far a failed operation got.
- The automatic GitHub search (`UpdateCheckCoordinator`) is only a hint that starts the engine's search. Every offer comes from the signed feed and needs a higher version and a higher build. A manual search uses the engine directly.
- The feed address comes from the delegate and wins over user defaults. The engine refuses every Sparkle check it did not start itself, so Sparkle's own automatic settings have no effect.
- Sparkle answers replies later. The engine remembers a withdrawal and carries it out at the next callback that allows it. After the approval it ends the session and cancels the waiting installer in a second session. It is idle only without a Sparkle session and without a running helper from this app's Sparkle framework (`UpdateHelperProcess`).
- An installer left over from an earlier operation is never offered; it is cancelled, then the search runs again once.
- Unit tests use a fake updater, except `SparkleFeedErrorTests`, which searches with the real Sparkle on a local server and installs nothing. Check changes to the engine with real updates between two test builds, including a withdrawal followed by an ordinary quit.
- `UpdateReleaseNotes` holds separate German and English plain texts from the engine, read from the feed elements `wupsy:releaseNotesGerman` and `wupsy:releaseNotesEnglish`. The feed must declare the prefix `wupsy` literally. Sparkle loads no other notes. The resolved app language selects one; the other one appears only, with a hint, if the needed one is missing.

### Causes of a failed search

Only while it is searching, `SparkleUpdateEngine` translates Sparkle's error with `searchFailure(for:)` into an
`UpdateSearchFailure`. From the offer on, `failure(for:)` applies as before, so a failed download, check or
installation never gets one of these messages. The first matching row wins:

| Evidence in the error chain | Message (`updates.install.…`) |
| --- | --- |
| Sparkle 3001 or 3002 (signature), also inside a feed error | `notAuthenticDetail`, unchanged |
| Sparkle 1003, 1005 or 4012 (location) | location messages, unchanged |
| `NSURLErrorDomain` -1009 | `searchOffline`, the only one that speaks of a missing connection |
| `NSURLErrorDomain` -1003, -1004, -1006 | `searchUnreachable` |
| `NSURLErrorDomain` -1001 | `searchTimedOut` |
| HTTP 404, 410 | `searchMissing` |
| HTTP 500 to 599 | `searchServerError` |
| Sparkle 1000 (feed cannot be parsed or belongs to another app) | `searchUnreadable` |
| anything else | `searchFailedDetail`, says that the cause is not known |

- **Nesting.** A feed that cannot be loaded arrives as Sparkle 2001 > 2001 > 2001 > `NSURLErrorDomain` >
  `kCFErrorDomainCFNetwork`, a refused request as 2001 > 2001 > 2001. The engine follows `NSUnderlyingErrorKey`;
  Sparkle does not use the key for several underlying errors here.
- **HTTP status.** Sparkle 2.11.2 does not pass on the response or a structured status. The number exists only at the
  end of a fixed, untranslated text of `SPUDownloader`. `httpStatus(_:)` accepts exactly this form, only from the
  innermost Sparkle error 2001; anything else leads to the neutral message. `SparkleFeedErrorTests` runs the
  embedded Sparkle against a local server and fails if a new version changes the form.
- **Not distinguishable.** An unreachable server and a fault of the own connection or name resolution look the same,
  so that message names both. Lost connections, TLS errors and other HTTP codes such as 403 and 429 stay neutral. A
  page that replaces the feed, for example a login page of a public network, has no valid signature and therefore
  gets the security message.
- **No extra requests.** The cause comes only from the error Sparkle already has. Sparkle logs its texts; Wupsy adds the
  result and all domains and codes to the category `updates` of its own subsystem, also for automatic searches,
  whose failures otherwise stay silent. These entries contain no personal data.

### Update limitations

- **Administrator prompt.** Regular updates need no administrator rights. If the app or its folder stops being
  replaceable after the offer, Sparkle asks for an administrator password with a synchronous call on the main
  thread, and it has no public way to refuse. The coordinator therefore repeats the location check at every
  download progress event and cancels the download. This reduces the risk and does not remove it: a cancel no
  longer stops the installer once the download has ended, so rights lost at the very end still lead to the
  prompt. Wupsy does not react until it is answered, and only its own Cancel button ends it. Accepted by the
  project maintainer. The user guides advise to cancel the prompt and to install the new version by hand.
- **Rights of the installer.** Right before the approval the coordinator repeats the location check and the engine
  reads the running installer anew (`installerHasOwnRights`). Approved is only a single `Autoupdate` from the
  framework of this app that did not exist before the download, is the one seen while unpacking, and whose
  effective, real and saved user are the user of Wupsy. Number and start time together identify the process. Anything
  else, also anything unreadable, withdraws the update. This does not prevent the start of an installer with
  administrator rights: such an installer exists until it is withdrawn, could be attacked in that time, and would
  install the update if Wupsy crashed. The withdrawal of a real one is unchecked with Sparkle 2.11.2.
- **Wupsy as root.** `UpdateInstallLocation` refuses every update, before the search and so before any installer, if the
  real or effective user is root. An automatic search only writes this to the log category `updates`.
- **Late withdrawal.** A cancel at the very end of the download can come too late: Sparkle 2.11.2 then still
  launches the installer although the session has ended, and that installer would install the update when Wupsy
  quits. The engine relies on observed behavior that Sparkle does not document:
  - Sparkle's cancel closure owns the driver that still reports the prepared update. The engine keeps the used
    closure until the withdrawal has ended and answers the late `ready` with a refusal.
  - `updater(_:didExtractUpdate:)` arrives after a successful launch and before the end of the session. From then
    on, a withdrawal counts only after the helper has been seen and has ended. No waiting time replaces this.
    Without a launch the engine waits three seconds.
  - Sparkle can keep the used-up download and offer it in the next session. The engine discards it once and
    searches again, so an intact archive is loaded again too. A second such offer in the same search is reported
    as a failure. Discarding stores Sparkle's skipped version until the next search from Wupsy, which clears it
    before it has any effect. The [recheck rule](../CONTRIBUTING.md#recheck-after-every-sparkle-update) applies.
- **Accepted limits of the late withdrawal.** If the helper is never seen, Wupsy reports the withdrawal as
  unconfirmed after 85 seconds. A password entry that takes longer can cause the same warning although the
  withdrawal succeeds. Sparkle starts two helpers; if one starts about eight seconds or more after the other
  (only produced artificially, not checked with administrator rights), the first gives up and the withdrawal is
  confirmed before the second one starts. In those checks the late helper ended by itself and installed nothing.
  A forced end of Wupsy during a withdrawal stays outside of what Wupsy can control.
- **Declined authorization.** Only Sparkle's error 4007 counts as an explicit refusal and gets its own message.
  Sparkle reports other authorization failures as a general launch error, which keeps the general message.
- **External drives.** macOS can ask for access to files on a removable volume after the approval, when Wupsy has
  already quit (seen once on macOS 27.3.1). Until it is answered, the update is not installed and Wupsy stays
  closed. After a refusal the app is unchanged. Accepted. The user guides carry this note:
  - Deutsch: „Liegt Wupsy auf einem externen Laufwerk, kann macOS beim Aktualisieren nach dem Zugriff auf
    Wechselmedien fragen. Beantworte die Frage, damit das Update weitergeht. Am einfachsten aktualisierst du
    Wupsy im Ordner „Programme“ auf dem internen Laufwerk.“
  - English: “If Wupsy is on an external drive, macOS may ask for access to removable volumes during an update.
    Answer the question so the update can continue. Updating is easiest when Wupsy is in the Applications folder
    on the internal drive.”

### Update window order

Binding rule, accepted by the project maintainer after manual checks with and without VoiceOver. Do not
change it without a new decision.

- Update windows do not come to the front unasked. In particular, the success message after an update stays
  behind the active app. A manual request activates Wupsy and brings the window forward.
- Exception 1: an automatically found update comes in front of other apps (`Arrival.inFront`). Without a
  Dock icon, a covered offer would only be noticed by chance.
- Exception 2: failure notices after an update restart (not completed, damaged) come in front of other apps
  (`Arrival.visible`). The warning about an unconfirmed withdrawal uses the same arrival.
- In both exceptions Wupsy is not activated: the other app stays active and keeps the keyboard, and the
  window keeps the normal level.
- These windows report themselves to accessibility as ordinary windows (`Panel.isUnrequested`), not as
  dialogs. VoiceOver raises new dialogs itself, which sorts the window of an inactive app behind the active
  one. VoiceOver announces the window briefly and stays with the user's work.
- `UpdateInstallPresentationTests` covers the arrivals and the accessibility role. Check the actual order
  and VoiceOver on screen after changes.
- The overview of [editor drafts](EDITOR-DRAFTS.md#interface) uses the same panel and `Arrival.visible`. It
  waits until no update window is shown and no update is running.

## Numeric editing

Shared numeric controls keep a text draft separate from Float/Double bindings. Begin-edit must never overwrite the first deletion or expose a new unrounded spelling. Commit parses valid finite in-range data at Return/focus loss. Return keeps the field focused and selects its text; Escape gives the focus to the window. Updates with the same text leave the selection alone, otherwise the next entry would be appended to the number. Editing does not end at Return, so the field posts `didConfirm` for the draft state of the window. Unchanged text preserves original bits. Slider/Undo updates preserve modified drafts while advancing the restoration baseline. Escape restores the latest model; invalid drafts show an error without a model mutation. Only actual accepted changes register Undo. Locale formatting is presentation, not a storage conversion.

Binding rule: while the editor holds at least one invalid input, the document
does not change. The only exceptions are correcting that input, ordinary text
editing inside its field, and discarding changes through the confirmed close and
Revert to Saved actions. Playback, frame stepping, preview size, scrolling,
window and interface size, and brush diameter and opacity stay usable. User
behavior is described in the [editor guide](anleitungen/EDITOR.md#rejected-input).

Implementation requirements for editor changes:

- Write the model only through paths that call `permitsDocumentChange()` (it
  guards `mutate`, parameter changes and fog drift before an undo step is
  registered). Mask and direction brush activation call it too. A refusal is
  quiet, shows the hint, keeps the focus and publishes so controls show the model
  again. The check commits nothing.
- Never ask a rejected field to resign: `NSTextField.textShouldEndEditing` sounds
  the alert, and removing or disabling the field drops the draft silently.
  `finishEditing()` and `finishInputInteractions()` validate first. Do not disable
  a field with an active draft during saves or sheets, and drop a draft before
  closing its window or document.
- Wrap every collapsible section with numeric fields in `WSSInputDisclosureGroup`.
- A field may handle a model refusal of an in-range value through `onRefusal` (only the
  Slime fields do). Handled means the field returns to the model value and can be left,
  so no rejected draft exists and the document stays unlocked. The owner then offers a
  `WSSDependentProposal` dialog (at most one, `adjustmentPending`) or publishes a
  non-modal notice (`fieldNotice`). Confirming applies the validated candidate through
  `mutate` after checking revision, layer and selection. Typing errors, range violations
  and every other field keep the rejected-draft rule above. The Slime mode and timing
  pickers use the same solver and dialog through `requestSlimeMode` and
  `requestSlimeTiming` (`WSSChoiceOutcome`); a picker refusal leaves the previous choice and
  shows the notice below the picker. The bubble radius fields use the same dialog through
  `WSSBubblesSizeSolver` (`proposal` moves the other limit to the entry; `WSSDependentProposal`
  `Parameter` has `bubblesSizeMin/Max`). A refused scene budget of Slime layers names the edited
  layer and the shared budget in the notice, never another layer alone.
- Controls that remove fields (such as the Slime mode, timing and spawn region
  pickers) are refused while a draft is rejected.
- The editor window checks input on mouse down over the layer list and canvas.
- Image and mask actions check before any file panel or resource operation.
- Explicit mouse actions (trash button, layer context menu) use
  `performFromControl`: a valid value is committed first as its own undo step.
  Keyboard commands stay with text editing.
- The restore-from-backup close commits valid drafts before it locks editors.

`WSSEditorInvalidInputTests` covers these paths, including a sweep over every
inspector control that checks after each single action. Audible alerts, mouse
slider dragging, disclosure triangle clicks and the native color panel are
manual checks.

## Editor keyboard navigation

Tab follows the key view loop of AppKit through the layer list, the canvas with its tools, the inspector and
the preview. These gaps are closed in `WSSEditorNativeWindow` and `WSSLayerVisibilityControl`:

- From a list, Tab enters the controls of the selected row. SwiftUI does not link that row with the window, so
  the eye symbol had no successor and Tab started again at the top. The control now names the list as its
  predecessor and the successor of the list as its own.
- In a scrolled inspector SwiftUI picks the next control at outdated positions. Tab from a SwiftUI control
  therefore uses `selectNextKeyView` and `selectPreviousKeyView`. Lists and text input keep their own handling.
- Nothing scrolls to the control that Tab reaches. The window does it after the focus change; scrolling during
  the change mixes up the order. Clicks and programmatic focus changes do not scroll.
- Before macOS 26 checkboxes and disclosure triangles have the focus through a view of SwiftUI beside the scrolled
  content (`KeyViewProxy`), or through the whole inspector after a reset. One such view serves several controls, and
  its position is outdated. AppKit sorts the key view loop by position again after every change, so Tab jumped after
  Space. From these views SwiftUI moves the focus itself. Behind the last control it would start again at the first
  one; there the window goes on along the loop of AppKit. For scrolling the window takes the view with the focus ring
  (`designatedFocusRingView`, not public). If macOS does not answer it, the inspector does not scroll to these controls,
  and Tab does not leave it behind such a control at its end.

With macOS keyboard navigation off, the stops stay the list, the canvas and the text fields. With it on, the
canvas has two stops: the SwiftUI wrapper and the native view.

A reset button disappears with its focus, so the focus moves to the number field, color, picker or switch it belongs
to. This happens when the button had the keyboard focus or VoiceOver runs, not after an ordinary mouse click.
`WSSEditorKeyboardNavigationTests` send real Tab events. They run inside `NSApp.run` and replace the answers
about the active app, the key window and the keyboard navigation setting. Before macOS 26 they identify a control
with such a focus view by accessibility, not by its position.

## Editor resets

`WSSReset.swift` holds the button of single settings: `wssReset` after pickers and switches, `wssFieldReset` before
number fields and colors. It keeps its place while hidden. Pressing it commits or rejects the open draft first, stores
the default in one mutation and lets the inspector show its messages. `WSSResettableNumber` uses it for its numbers.

Every button compares with the definition that also creates a new layer, for example
`WSSRainEffect.standard(canvas:)`, `WSSBubblesConfiguration.standard(_:)` or `WSSAddableEffect.standard(_:)`. Do not
write a default into an inspector. A new setting needs a button or an entry in the
[list of exceptions](effects/COMMON.md#reset-to-defaults), and the global reset of its effect must cover it.

`WSSLayerReset.swift` holds the reset of whole effects. A `restored` function per effect starts with the same definition
and takes over only the [content to keep](effects/COMMON.md#whole-effect); it never runs the single buttons.
`resetEffect(_:)`, `resetImageEffect(_:of:)` and `resetImageRotation(_:)` install the result in one mutation.
Fog, Music Notes and Text keep their own functions. A new stored setting is covered without further work; new content
of the user has to be taken over in `restored`.

`WSSInspectorResetTests` opens every inspector, presses every button and compares the stored layer value by value. A
stored value that no button restores fails unless the test names it.

## Editor sliders

`Slider(value:in:step:)` lays out one tick mark per step. The two logarithmic
speed sliders (Music Notes and Fog, 0 to 1 in steps of 0.001) had about 1000
marks, and every inspector update spent about 0.2 s laying them out: one text
change in a numeric field of the same inspector blocked the main thread for 0.37
to 0.4 s, also in 0.9.0 (macOS 27.2).

Rule for new sliders: do not give a SwiftUI slider a step that divides its range
into very many steps when that creates tick marks and expensive layout. Use a
continuous slider with controlled rounding, as long as keyboard operation,
accessibility and the required precision are kept. This does not call for
reworking existing sliders; measure before changing one.

`WSSFineSlider` does this for the two speed sliders. It rounds only values the
slider writes to 0.001 and never rounds on reading, so showing or loading a value
does not change it. A continuous slider would step by 10 percent for
accessibility actions and 5 percent for arrow keys. Arrow keys therefore use the
single step through the keyboard handler.

SwiftUI calls that handler during a view update, where the model must not publish.
The handler only notes the step in `WSSFineSliderKeySteps`, and the editor window
carries it out in `sendEvent`, right after the event and before the next one. It
lays out the window first, so a step never starts at a value that is no longer
shown. Under macOS 15 a changed model alone does not request that layout, so the
views around the focus request it explicitly. Nothing stays pending for a later focus, layer or document. A window that
shows this slider outside the editor needs the same call.

The object in which the slider remembers its last shown state must never hold the view or a
function of it. The view owns that object, so the cycle would keep the document of
every closed editor in memory. AppKit can keep a closed window as well, see
[windows](#windows-and-activation).

Arrow keys and accessibility steps write the position without `onEditingChanged`.
A view that uses this slider must therefore tell a drag from a single step: a whole
drag is one Undo step, and every single step is one of its own.

Accessibility actions: the accessibility element of `WSSFineSlider` is a separate,
undrawn slider with `step: 0.001` (`accessibilityRepresentation`), labelled like the
control and with the same binding. Under macOS 26, `accessibilityAdjustableAction` on
the visible `Slider` is ignored (the native cell steps by 5 percent; macOS 27 calls
it), shown with a minimal view in the 0.9.1 release record. The representation gives
the step 0.001 and role AXSlider under both versions. It creates no step marks
because it is not laid out: the measured inspector update stays at about 30 ms.

Sliders that round what they write, for example to whole degrees or bubbles, use
`WSSFineSliderPosition.value(after:steppedTo:in:rounded:)` for single steps
(`WSSResettableNumber` for text, relief and surface; the counts of Bubbles). A
step can be smaller than the rounding. Without a drag it therefore goes on to the
next value in its direction; otherwise arrow keys and VoiceOver would leave the
value unchanged. The Particles count needs none of this: its step of 1.024 always
reaches another number. `WSSCountSliderTests` steps through every number of both
effects in both directions with the accessibility actions.

Measured longest main-thread block, medians, optimized test build, before and
after: inspector update about 210–220 ms and 30 ms; first text change in the note
count or fog density field about 390 ms and 20–35 ms, further changes about
385 ms and 10–16 ms; committing a value about 210–240 ms and 20–40 ms. The
remaining inspector update cost has not been investigated.

Number fields: `WSSParameterTextField` shows a value through `WSSParameterNumberPresentation`, in the notation
of the locale and rounded to the decimals of the field, three unless it states another number. Every entry
accepts comma and point and is stored with all its digits. A field left unchanged never writes its rounded
text back. `WSSImageNumberFieldTests` checks this for image layers in the editor window. Brush sizes, brush
opacity, the added room of the Slime Puddle and the height of the custom widget are no scene values, but use
the same field; `WSSPlainNumberFieldTests` types in all five in their windows. An `NSViewRepresentable` takes
all the height it is offered, so in a toolbar the field needs `fixedSize` for its height.
A click on a button or menu leaves the focus in the field: an action that uses its number finishes the entry
first, with `finishEditing()` in the editor or a `WSSInputScope` elsewhere.

Spoken value: every editor slider, and the size slider of the Widgets page, states its value with
`wssSliderValue(_:unit:digits:)`. Without it macOS announces the position, usually as a percentage. The text
is the number of the field beside the slider, with the same precision and locale, and the unit as a word
(`WSSValueUnit`), because screen readers do not read "px" and the like reliably. The unit comes from the title
where the inspector shows it there. Values beyond the slider range are announced as they are.
`WSSSliderValueTests` compares every slider of the editor with its field, `WidgetSliderValueTests` the size
sliders with the percentage beside them; what VoiceOver finally says is a manual check.

`WSSFineSliderTests` covers rounding, limits, the logarithmic mapping,
accessibility adjustments, Undo and Redo and unchanged stored values. Its arrow
key test sends real key events and replaces the answers about the active app, the
key window and the keyboard navigation setting, so it needs neither. Further tests send
keys without a pause and check every step, both limits, Undo, focus changes and closing,
and that SwiftUI logs no publishing warning; mouse dragging,
a physical keyboard and VoiceOver itself are manual checks.

Limits of the verification, accepted on 2026-12-04:

- The measurements are programmatic main-thread blocking times, not the complete
  visible input latency.
- Accessibility operation was checked through the corresponding objects in the
  test process. The manual check with VoiceOver actually enabled was done for both
  speed sliders (Music Notes and Fog) under macOS 26 and 27 and accepted for 0.9.1. The manual check is repeated after relevant changes or concrete regression hints, not
  merely for a new version number.
- Behavior on older macOS versions has not been measured.

## Editor color clipboard

`WSSColorClipboard.swift` serves every editor color field. New fields use
`WSSNativeSDRColorWell` or the `wssColorClipboard` modifier, which passes the
stored components with their space (sRGB or linear sRGB). An AppKit view above
the field takes only context clicks. The pasteboard type
`com.wirdschonsoftware.wupsy.color` holds a versioned JSON value, independent of
the scene format; HEX text is always sRGB. A paste deactivates a color well
bound to the color panel, so the panel cannot report a converted value back.
User behavior: [editor](anleitungen/EDITOR.md#copying-and-pasting-colors).

## Verification

Changes to these boundaries need focused failure, cancellation, stale-work and filesystem tests alongside successful roundtrips. Decoder/encoder tests must check unsupported data is rejected rather than dropped. Backup/restore tests use independent low-level recovery objects and injected domains, including interrupted publication/rollback/cleanup. Synthetic renderer cases provide repeatability; visual GUI acceptance remains separate. See [contributing](../CONTRIBUTING.md).

See [Flow resource lifetime](FLOW-RESOURCE-LIFETIME.md) for current/saved, history and async ownership, content reuse, the 100-step directional history policy, and transactional budget cuts.

## Editor image clipboard

The native Paste action and the editor's visible Paste menu item share the image
import command. Text responders retain the standard Paste action. The dedicated
[path clipboard](formats/WSS-PATH-CLIPBOARD.md) continues to read JSON text.
The editor reads the first pasteboard item with PNG, TIFF, JPEG or HEIC image
data at invocation, in that preference order within the item. Missing or invalid
data produces a localized refusal. It does not probe unrelated representations
after a failed import.

The image data goes through the file importer's single-image validation, color
normalization and resource budgets. Suitable JPEGs keep the
[native JPEG representation](WSS-JPEG-RESOURCES.md). The same image install
transaction creates a centered foreground layer, fits its transform to the
canvas if needed, selects it and registers Undo. The asset generation follows
the usual editor ownership, save and backup paths independently of the pasteboard.

## Managed-image draft replacement

First publication of a library-image draft may append (default) or replace an explicitly captured image receipt. The receipt contains the original Wallpaper record and raw source-byte fingerprint, but no array index. It is session-only. Renames/content changes/deletion/replacement conflict; moves are accepted. The Store rechecks the receipt at preparation, publication and immediately before the library rename, validates the final independent project, and replaces the current array index with a scene retaining the original UUID. The project directory uses the independent draft UUID. Old external and managed image files are retained. Duplicate titles remain legal.

Library JSON publication remains authoritative. The editor retains the committed receipt before takeover and the coordinator rekeys the same session to the published identity; close callbacks resolve the document rather than capturing the former draft ID. Successful adoption clears source provenance, so subsequent Save is an ordinary scene save. Replacement does not reserve or stop playback. After metadata publication, an inactive entry leaves all current renderers and playlist timing untouched. An active matching image is refreshed using the committed project's validated resources and the existing renderer path. Candidate windows stay hidden until every affected slot has started successfully and action generation, active record and display topology still match. Only renderer slots with the replaced UUID are exchanged; other slots and their callback lifetimes remain valid. Retired renderer lifetimes suppress already queued diagnostics as well as later events. No manual Apply command, playlist write or timer reset is emitted by this handoff. The app currently has one global wallpaper selection across its target screens, not independent per-display assignments.

Pending preparations are retargeted to the committed record while retaining the same external Apply request. Old preparation generations cannot finish into newer state. Paused requests remain pending until Resume. A stale image argument resolves to the current scene entry before a new Apply; preparation also rechecks the current record before starting renderers. A newer manual/playlist action, Stop, shutdown or topology change prevents an older handoff. Normal scene Save uses the same refresh path, including recovery after a prior image-to-scene handoff failure.

Library publication is not rolled back for desktop/thumbnail errors. Synchronous refresh failures retain all old affected renderers and return a committed warning. A changed display topology abandons candidates and warns; the next activation or normal display rebuild uses current metadata. Pending applies which had not yet displayed the image follow normal Apply failure semantics (the earlier desktop may already have been retired by the original Apply). Resource preparation/startup does not guarantee a first visible GPU frame or rollback after later runtime failure. Existing display/quality/pause/health policies remain authoritative.

Optional Starfield Milky Way rendering is a lazy immutable pipeline shared within
prepared resource families. It draws a bounded procedural region quad before
stars/meteors, with no texture target or simulation state. Parameter edits share
star populations and meteor pipelines; independent color transactions use the same
editor finish/Undo contracts. See [Milky Way](effects/STARFIELD.md#optional-procedural-milky-way-stage-3).

## WSS performance measurement

Performance collection is opt-in per WSS player. The desktop renderer and
each preview player have independent session IDs. Reconfiguring a player
keeps its ID and replacing it creates a new one. An activation starts a fresh
collector. Deactivation and player stop detach it and reject late completions.
A desktop renderer or preview surface can carry opt-in across player replacements. Collection adds
no diagnostic callbacks, clocks, timers or memory queries to ordinary playback.
The existing completion and first-presentation handlers remain in charge of
resource lifetimes, errors and transition readiness.

A session snapshot contains the current player state, configured drawable size
in pixels and the actual texture size of the most recently submitted frame
in the current measurement generation, when available. The paused state describes the playback
gate. On-demand means playback is enabled for a static scene. Running means
continuous playback is requested. Failed records a reported render failure.
Preparing and system pause reasons remain with the existing playback owners.
None of these states confirms presentation.

Completion totals count successful Metal command buffers. A GPU sample
requires finite timestamps with a positive start and a later end. Its duration
covers the command buffer. GPU averages divide by the number of valid GPU
samples. These cumulative totals retain the stage 1 benchmark semantics.

### Frame measurement windows

An explicit performance snapshot closes the current measurement window and
starts the next one. Its elapsed time comes from the monotonic host clock
(`CACurrentMediaTime`). The caller can take a snapshot about once per second.
The player does not schedule sampling.

- **Target FPS** is the Metal view's configured preference.
- **CPU encoding duration** is elapsed host time around a successful
  `WSSStaticResources.encode` call. Drawable acquisition, playback-clock and
  pointer lookup, submission and failed or skipped encodes are outside the
  timing sample.
- **GPU completions per second** counts successful completion callbacks
  received during the window. **GPU time** averages only successful buffers
  with valid start and end timestamps. A late successful completion in the
  same generation counts in the receiving window.
- **Confirmed presented FPS** counts positive, finite Metal drawable
  presentation timestamps inside the window, divided by its elapsed time.
  A callback for a frame submitted earlier can count if its presentation
  occurred inside the current window. A timestamp older than the open
  window is discarded. Closed snapshots are final.

If any frames were submitted during the window or could still be pending at
its start, zero confirmations means presentation FPS is unavailable. A window
with no such activity can report measured zero. CPU and GPU duration averages
are unavailable without valid samples. These metrics describe different stages
of the pipeline, so their samples and rates can differ.

Each player has its own measurement session. Pause, resume, replacement of
prepared scene resources, and render-target or preview policy changes open a
new measurement generation. Stop or deactivation retires the sampler. Late
callbacks from an earlier generation cannot populate current frame windows.
Existing cumulative completion totals stay scoped to the activation for
benchmark compatibility. Frame windows hold fixed-size counters, with no
per-frame history, readbacks or GPU waits. CPU aggregation stays on the
main actor. Metal callbacks aggregate directly without scheduling a task.

Process footprint is the current process's Darwin `TASK_VM_INFO.phys_footprint`.
Failed or truncated queries yield an unavailable value. Metal allocation is
`MTLDevice.currentAllocatedSize` in bytes, associated with the device registry
ID. A device value can be shared across sessions and can overlap process
footprint on unified memory. Sample it once per device when reporting several
sessions. The reported device allocation and the existing WSS texture
subtotals describe different scopes.

### Diagnosis views

The Library’s three-dot menu opens one nonactivating AppKit panel. It starts
closed on every launch and remains visible when another app becomes active.
Only this panel has floating level
and the public AppKit `canJoinAllSpaces` and `canJoinAllApplications`
behaviors. It stays nonactivating and requests no Space switch. AppKit can
include eligible overlays in another app's full-screen Space. Visibility
still depends on the compositor and the other app's window mode and
layer. Exclusive display capture and higher-level surfaces, including some
games and protected content, can cover the panel. Its frame origin and disclosure are
local preferences. Restoring the panel clamps it to the retained display’s
visible frame or centers it on the fallback display. The selected display is
independent of panel placement. While open, display identity retains the
selection across a renderer replacement. Removing the selected display selects
the first remaining renderer, if available. Non-WSS desktop renderers show
the playback status with WSS frame measurements unavailable. Physical multi-monitor
configurations, including moving the panel between displays and disconnecting a
display, remain unverified in practice.

The Editor’s live preview has its own gauge button and a separately saved
disclosure. Enlarging and returning the preview moves the same diagnosis view
with its preview surface. If presentation recreates the preview player, the
diagnosis switches to that player. Closing the editor or turning the diagnosis
off releases its session. Closing the desktop panel detaches its selected
renderer and cancels its sampler. Regular quit closes the panel with the
existing playback cleanup.

Both views consume the existing snapshots about once per second. Play, pause,
replacement and other generation resets invalidate the displayed frame data
immediately. Expanded details count visible entries in the rendered scene and
effective prepared image stages and effect layers. A layer can count once as
a layer and once as an effect. Neutral stages, hidden entries and zero-opacity
image effects do not count as effective. Temporary weather and pointer activity
do not change the meaning of this count. The pixel dimensions of the submitted
drawable and the configured render target appear separately. The disclosure
label and icon share one keyboard- and accessibility-operable button.
Process memory (physical footprint), Metal memory (device allocations), and
process CPU usage appear below session values. On unified memory the two
memory readings can overlap and must not be added.

Process CPU uses successive public `getrusage(RUSAGE_SELF)` readings and
monotonic elapsed time. The numerator is user plus kernel CPU seconds.
One logical CPU fully used during the interval represents 100%. Concurrent
work can exceed 100%. The value describes Wupsy as a process, with no
attribution to a preview, display, or helper process. The first reading and
intervals without a valid pair are unavailable. In a VM it measures guest
process accounting.

Open, expanded diagnosis views share one on-demand resource sample per
second. The process CPU and footprint queries run once per interval, and
Metal allocations are cached once per device in that interval. Closing the
last expanded view clears the CPU baseline and cache. No resource query
runs with both details sections closed. Frame measurement continues for an
open diagnosis whose details are collapsed.

#### Utilization metrics and scope decisions

| Scope | Public interface and meaning | Reliability, compatibility and cost |
| --- | --- | --- |
| Wupsy CPU | Darwin `getrusage(RUSAGE_SELF)`, CPU-time delta over host elapsed time. | Available throughout Wupsy's macOS support range. Reliable process accounting, averaged over the actual interval. One shared syscall per sample. |
| System CPU | Public Mach `host_statistics` with `HOST_CPU_LOAD_INFO`; delta of user, system and nice ticks divided by the delta of all ticks including idle. | Available throughout the supported macOS range. Coarse aggregate across logical CPUs, 0–100%, with guest-wide figures inside a VM. One additional Mach call per sample and wrap-aware tick differences. Deliberately omitted because the diagnosis focuses on Wupsy. |
| Wupsy GPU | Metal command-buffer timestamps and optional device counter sample buffers. | Timestamps measure buffer duration. Hardware counters are device- and stage-dependent and do not provide a process-wide percentage. Counter sampling and resolving add GPU commands and collection overhead. No suitable public low-overhead process utilization interface was identified. |
| System GPU | Activity Monitor and Instruments expose diagnostics as tools. Public Metal counters instrument submitted work. | No suitable public API was identified for periodically reading total GPU utilization across apps and engines. Metal counter support varies by device and VM. The overhead of a compliant system-wide sampler therefore cannot be quantified from these APIs. |

Wupsy process CPU usage remains in the expanded diagnosis. The diagnosis
omits process and system GPU utilization because no suitable public APIs
were identified. System CPU and both GPU utilization scopes have no
placeholder rows. The existing GPU render duration keeps its original
meaning.

### Diagnosis overhead and shutdown

Closing a view cancels the diagnosis sampling task, removes the desktop
screen-change observation or editor player callback, and detaches the
collector. In the off render path the optional collector stays absent, so no
diagnostic clock reads, presentation handlers, GPU timestamp aggregation or
resource queries are scheduled. Active diagnosis adds sampling work and should be
kept consistent between benchmark conditions.

### CLI benchmark output

`--benchmark … --report …` explicitly enables collection on the first
desktop WSS session before warmup. The report retains `sceneFrames` and
`sceneMeasuredFPS` for compatibility. Their meaning is now successful GPU
completions and successful GPU completions per elapsed second, respectively.
They describe GPU throughput even when no presentation is acknowledged. A
sample spanning replacement of the measured session is unavailable. The GPU
average uses valid samples only and the new `sceneGPUValidSamples` reports the
denominator. Missing values use JSON `null`. An uninterrupted sample with no
completions reports a frame count and rate of zero.

`sceneShader` is a diagnostic label only; it selects no renderer and no tool
evaluates it. The first match wins: prepared storm, flow, rain, ripple or fog
resources name `WSS storm v1` to `WSS fog v1`. Otherwise visible clouds report
`WSS clouds v1`; a scene whose visible effect layers are only Slime and Slime
Puddle reports `WSS slime v1` (also while a puddle rests); other animated scenes
report `WSS effects v1`, and everything else `WSS static images`. Older reports
may name any other animated scene `WSS clouds v1`.

`sceneDrawableWidth` and `sceneDrawableHeight` retain the configured target
size. The new `sceneSubmittedDrawableWidth` and
`sceneSubmittedDrawableHeight` report the most recently submitted drawable
observed in the current measurement generation. `sceneMetalAllocatedBytes` reports device
allocation separately from process footprint and WSS texture subtotals.
Footprint summaries use successful samples only and report `null` when
unavailable.

The report also includes `sceneTargetFPS`, `sceneFrameWindowSeconds`,
`sceneCPUEncodingAverageMilliseconds`, `sceneCPUEncodingValidSamples`,
`scenePresentedFPS` and `sceneConfirmedPresentations`. The stage 2 window starts
after warmup and may be shortened by a measurement generation reset. The
existing GPU throughput and sample fields continue to use their original
benchmark interval. A missing presentation rate is JSON `null` even when
GPU completions are available.

After writing the report, the benchmark schedules `NSApp.terminate(nil)`
for the next main-run-loop pass in default mode and returns. A direct call from
the SwiftUI benchmark task would enter AppKit's modal termination loop while the
delegate's main-actor task is still waiting to run. Scheduling the request
outside that task lets the delegate complete its normal cleanup and reply to
AppKit. The scheduling applies only to the benchmark.

Virtualized GPU timings, allocations and dimensions describe the guest
environment, and a virtual GPU may confirm no presentation. This measurement path
uses data availability and applies the same checks on all OS versions.
