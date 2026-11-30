# Metal presentation and presentation tests

Current rules. The investigation of the missing confirmations is closed and
accepted (2026-11-30). Measurements and history:
[analysis (German)](analysis/Metal-Praesentationsanalyse.md).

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
setting as before. The shared setup was verified on the physical Mac only, not in
the VM or in CI.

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
- Pausing a fully covered desktop moves the scene time back to the last confirmed
  frame (reproduced: 27.20 s to 23.98 s). Decided as unwanted; the target is in
  [native desktop pause](ARCHITECTURE.md#native-desktop-pause), not yet
  implemented.
- Code reading, not reproduced: a visibility notification that arrives while the
  third attempt of a paused frame is still outstanding would be ignored. No
  precautionary change.
