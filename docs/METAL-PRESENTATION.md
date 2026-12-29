# Metal presentation and presentation tests

## System behavior

A presentation is confirmed when the presented handler of a drawable reports
`presentedTime > 0`. A successful command buffer is not a presentation.

Verified on a physical Mac (Apple M4 Max, macOS 27.2):

- A fully covered window gets presentation callbacks with `presentedTime = 0`
  although draw callbacks, submissions and GPU completions continue. This holds
  for covering windows of the same and of another process, including a second
  wallpaper window on the same desktop level.
- A partly covered window and a visible window of an inactive application are
  confirmed normally.
- After uncovering, confirmations resume without further action.

Playback does not stop for a covered window, so the scene clock keeps running.
A paused editor frame is retried at most three times and then again when an
occlusion notification reports the window visible. The desktop transition still,
the readiness report and the covered preview view wait for a confirmation.

A WSS desktop restored in manual pause draws at scene time zero through the
existing frozen desktop recovery task. It makes up to three submissions and
stops on positive presentation. If still unconfirmed, a visibility notification
for a visible window permits one more attempt. Resume and Stop cancel the
request. The playback clock stays frozen throughout the attempts.

## Tests that require presentation

`WUPSY_REQUIRE_METAL_PRESENTATION=1` makes them strict. Run them on a physical
Mac with an unlocked, awake display. A visible test window is a precondition; a
violated one fails the test and never skips it.

Shared setup in `Tests/WupsyTests/PresentationTestSupport.swift`:

- `PresentationWindows` raises the test windows to the floating window level, the
  lowest level above ordinary application windows, and restores the level
  afterwards. It does not cover menus or system dialogs. Higher windows of other
  applications, full screen spaces, screen lock and display sleep still hide a
  test window, so the level alone proves nothing.
- XCTest runs no AppKit event loop. Without processing the pending events the
  occlusion state stays stale (it reported every window as not visible) and no
  occlusion notification arrives. The helper processes them while it checks.
- `establish` waits at most one second until the occlusion state stays visible for
  about 100 ms. A single read can still be stale.
- `require` keeps the criterion and time budget of the test, checks the occlusion
  state while it waits and follows a window transfer. Raise the enlarged preview
  with `raise` right after `expand()`, before its first draw.
- `PresentationObserver` counts for one check only and then restores the view
  delegate and `onFrameEncoded`.
- `MetalPresentationProbe` raises its own window and adds the same diagnosis.
  Without the strict setting a display that never confirms still ends as
  `notConfirmed`, and only a geometrically covered window is reported as a
  violated precondition.

`PresentationPreconditionTests` holds the counter-checks.

## Reading a failure

The message starts with the reason:

| Reason | Meaning |
|---|---|
| `Presentation test precondition failed: test window is occluded` | macOS reported the loss of visibility, or the state never became visible and windows above cover the whole area |
| `… precondition failed: macOS never reported the test window as visible` | occlusion state missing or stale; covering is not proven |
| `… precondition failed: test window is not on screen` | ordered out or miniaturized |
| `No GPU work` | no draw callback, or draw callbacks without a submission |
| `No GPU completion` | submitted work did not complete |
| `GPU work without confirmed presentation (presentedTime = 0)` | suitable window conditions; investigate as a possible renderer or system fault |
| `No presentation confirmation` | suitable conditions, callbacks still outstanding |
| `Presentation confirmed, but the required state was not reached` | the failure lies after the presentation |

Counts follow: draw callbacks, submissions, GPU completions, confirmed
presentations, callbacks with `presentedTime = 0` and callbacks pending at the
end. Pending callbacks may still arrive and are not counted as lost. Draw
callbacks are counted at the view delegate (`n/a` for the probe). The window part
names occlusion state, level, activation and the share of the window geometrically
under other windows. That share ignores the Dock and Window Server and cannot
tell transparent windows from opaque ones, so it supports the occlusion state and
does not replace it.

## Physical and virtual graphics

Virtual machines and the GitHub runner use a paravirtual GPU that confirms no
on-screen presentation. Presentation requirements stay limited to the strict
setting as before.

- Window visibility: the shared setup is verified on the physical Mac and in the
  macOS 26 VM, where its raised windows are reported visible. A covered screen was
  tried on the physical Mac only.
- Confirmed Metal presentation: physical Mac only.
- CI: the shared setup is not yet verified under CI conditions.

Tests whose result depends on window visibility, such as a preview restarting
after a window transfer, establish their windows also without the strict setting.

## Paused editor frame and visibility

A paused editor preview makes three attempts to present a requested frame. A
visibility notification that arrived while the third attempt was still
outstanding was ignored, and the preview kept its old picture until the next
event (reproduced only in a forced order, 3 of 3; corrected on 2026-12-05). It now
grants one further attempt, at most once per frame request. Notifications before
the last attempt add nothing, a notification after the attempts ended starts a
new request as before, and reports of a stopped player or a replaced request are
ignored. Scene time stays frozen, no render loop starts, and desktop playback is
unaffected. After the correction the forced order recovered 3 of 3 with a really
covered test window; real system notifications recovered 6 of 6, as before.
Accepted manually on 2026-12-05.

Tests that count the draws of a paused frame therefore have to follow the visibility of
their window, because windows of other test processes can cover and reveal it.
`PausedFrameBudget` in `WSSPreviewFrameStepTests` allows three draws, and more only when macOS
reports the window visible after they were used up without a confirmed presentation:

- One more, once per request, while the last draw still waits for its report.
- A fresh request with three at most, when the attempts had already ended.

Silence is still required after the last request. Two tests cover the window really and
reveal it at both moments. They need no confirmed presentation; with the strict setting a
visible window must also confirm its picture.

Known limit: a missing drawable uses up an attempt without a draw. Together with a reveal
the budget could then be too strict. This has not been observed.

## Benchmarks

A run without confirmed presentation stays invalid. The app's `--benchmark` report
records neither window state nor presentation callbacks, so the script names the
GPU work and calls the window state unknown. The animated sections of the
`editor` and `stability` harness blocks require confirmed presentations too. The
harness records the window state of a section with submissions but no
confirmation, after the measured interval. Rules for validity, raw data and
resume: [short benchmarks](BENCHMARKS.md). Occlusion values recorded by earlier
harness runs were read without processing events and may be stale.

## Limits and open findings

- Not examined: Spaces changes, full screen applications, display sleep, screen
  lock, several displays, and the started app instead of a test process.
- Covering is the proven cause of the controlled test failures. That all earlier
  sporadic failures had this cause is likely but cannot be proven afterwards.
- The time jump of a pause under cover found here was corrected afterwards, see
  [native desktop pause](ARCHITECTURE.md#native-desktop-pause).
- Seldom orders of visibility notifications and outstanding attempts are covered
  partly by forced test orders only; accepted on 2026-12-05.
