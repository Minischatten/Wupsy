# Follow-up to the independent analysis of 0.8.0

> The [analysis report](Wupsy-Analysebericht-0.8.0.md) stays unchanged as the
> snapshot of `7943738`. This follow-up records what happened afterwards. Current
> technical rules are in [architecture](../ARCHITECTURE.md). `dist/` paths are
> local and unversioned. The labels A to D, including C1 to C4, belong to that
> analysis report only; the 2026-12-02 consolidation report used the same letters
> with other meanings. The current task plan uses work order numbers, see the
> [release plan](../../PROJECT.md#release-plan).

## Status of the findings

| Finding | Status |
|---|---|
| A1, occlusion observer removed | Corrected and accepted on 2026-11-28. User impact unconfirmed. |
| A2, single HTML import copied the parent folder | Corrected and accepted on 2026-11-28, with A2.1. |
| B1, web wallpaper scripts and network access | Known limitation, documented in [SECURITY.md](../../SECURITY.md). |
| B2, private WebView key | Secured and accepted on 2026-12-02; limitation in [widgets](../../WIDGETS.md). |
| B5, widget timer rate; B6, window update observers; section D | Optional, not implemented; deferred, not scheduled for 0.9.1. |
| B3, macOS 14/15 unverified | Open investigation. |
| B4, no automatic regression run | The CI strategy is decided: workflows stay manual, see [PROJECT.md](../../PROJECT.md#testing-and-github-ci). The report's recommendation of checks on every push was not adopted. |
| B7, GIF size limits | Protection limits for size, area and frames implemented and accepted on 2026-12-04 (work order 17a, [limits](../ARCHITECTURE.md#picture-resource-limits)). Remaining, as separate work orders in [PROJECT.md](../../PROJECT.md#release-plan): memory release of very large GIFs (28) and the synchronous file check (29). |
| C1, concurrent video cache export | Safeguarded and accepted on 2026-12-05: a complete copy published in the meantime is used ([video cache](../ARCHITECTURE.md#video-cache-exports)). No trigger inside one app instance known. |
| C2, GPU counter on a stalled command buffer | Investigation closed and accepted on 2026-12-05 without change: suspicion not sufficiently supported ([counter](../ARCHITECTURE.md#desktop-command-buffer-counter)). |
| C3, decode cost of very large images | Addressed by the size limits and the header check before decoding (work order 17a, accepted on 2026-12-04). No separate measurement of the decode cost is recorded. The synchronous file check on the main thread is work order 29. |
| C4, Starfield color picker | Known limitation, see [Starfield](../effects/STARFIELD.md#known-limitation-color-picker-delivery). |

## A2 and A2.1: web wallpaper import

Status: completed. The project maintainer accepted A2 and A2.1 manually on
2026-11-28: single HTML file import, complete web folder import, the size of the
native import panel, content-specific import messages and the distinction
between files and project folders.

Reproduction on `7943738` with synthetic data and an injected library: importing
one standalone HTML file copied all nine entries of its parent folder, including
a second page, its resources, an unrelated text file and a subfolder. An
unrelated symlink in a subfolder made the same single-file import fail as
unsafe. Cause: the importer treated every non-GIF web source as a project and
copied the entry's parent folder, whether a file or a folder had been selected.

Correction: only an explicitly selected folder copies a project tree. See
[web import boundaries](../ARCHITECTURE.md#web-import-boundaries). A
successful single-file HTML import shows a notice (also covering drag and drop),
and rejected folders get a message matching their content. Existing library
entries are unchanged. Version and build
remain 0.8.0 and 4.

Consequences:

- The existing requirement of a top-level `index.html` for web folders is kept
  deliberately (maintainer decision, 2026-11-28). Selectable start files are not
  part of this correction.
- A project whose start page has another name can be imported with its resources
  only after renaming that page to `index.html`. Before, selecting that file
  copied the surrounding folder.
- A `preview.jpg` next to a single HTML file is no longer copied, so such an
  entry has no thumbnail from it.

Local checks: `WebImportTests` and `WebImportRenderingTests` (file and folder
import, links, rollback, reload, notices, WebView rendering and blocked reads
outside the managed folder) together with the existing import, library,
localization, backup and restore suites.

Results on 2026-11-28 (physical Apple silicon Mac, macOS 27.2.1, Swift 6.4.2):
the selected suites, including WSS import grouping, ran 162 tests with zero
failures. Formatting and Git diff checks passed. The ARM64 Release app in
`dist/a2-html-import/Wupsy.app` passed the bundle, localization and ad-hoc
signature checks. The full test suite was not repeated.

For the next release, update README.md and README.de.md: a single HTML file is
imported alone, and web projects with local resources need folder import. The
release notes should mention that earlier single-file imports may contain
parent-folder copies.

### A2.1: import panel and hints

Manual acceptance confirmed the A2 behavior but found the import panel far too
wide. Cause: the long HTML hint in `NSOpenPanel.message`. A probe on macOS 27.2.1
measured 880 points without or with a short message and 1,535 points with the
long German one. The panel now says only to select files or project folders.
Folder rejections distinguish a likely web project without top-level
`index.html` from a folder without any supported project.

AppKit stores the expanded panel size in the app preferences
(`NSNavPanelExpandedSizeForOpenMode`). A machine that opened the wide A2 build
keeps that width until the panel is resized or the key is removed. The wide
build was never released, so the app does not migrate the value.

On 2026-11-28 the selected suites ran 166 tests with zero failures; formatting
and diff checks passed. The failure sheet was rendered offscreen and inspected
in German and English. The ARM64 Release app in
`dist/a2.1-import-hints/Wupsy.app` passed bundle, localization and ad-hoc
signature checks. The regression tests create their own synthetic data. This
build passed the manual acceptance recorded above.

Proposal, not implemented: before copying a web folder, measure it and ask for
confirmation above about 2,000 files or 1 GiB. Consider rejecting trees that a
library backup cannot hold: more than 100,000 files (a whole-backup limit) or
more than 29 path levels below the project root. The two confirmation values are
estimates and need checking against real projects.

## A1: desktop occlusion observer

Status: completed. The project maintainer accepted the correction manually, see
[manual acceptance](#a1-manual-acceptance).

Cause: the desktop window and the transition still each observed
`NSWindow.didChangeOcclusionStateNotification` with the renderer as observer.
Ending the transition observation removed both registrations, after the first
presented frame, on a transition error and on every resource release. A pending
frozen-desktop redraw was then no longer reconsidered after occlusion or Spaces
changes.

Correction: the renderer keeps one occlusion observer from creation until stop.
It reconsiders a pending recovery and draws a transition frame only while the
still view is installed. Occlusion changes still request no new frames. See
[native desktop pause](../ARCHITECTURE.md#native-desktop-pause).

The regression test in `WallpaperTransitionTests` covers a replacement with a
transition still and a release with reload. It failed in both passes before the
correction. It posts the occlusion notification itself, so it does not show
when macOS sends one. A user-visible effect was not reproduced, and no earlier
display problem is attributed to this defect.

A separate token for a temporary observer was considered. One permanent
observer needs no temporary registration, so there is nothing to remove or
duplicate. Further tests confirm one delivery per notification across
wallpaper changes and reloads, none after replacement or stop, and renderer
deallocation after stop.

Local checks on 2026-11-28 (physical Apple silicon Mac, strict Metal
presentation): the transition, readiness, apply, library playback, scene
playback, frame history, video cache, performance diagnosis, runtime
maintenance and render resolution suites ran 82
tests with zero failures and one skipped optional smoke test. Formatting passed.
The ARM64 Release app in `dist/a1-occlusion-observer/Wupsy.app` passed the
bundle, localization and ad-hoc signature checks; version and build remain
0.8.0 and 4. The full test suite was not repeated.

### A1 manual acceptance

The project maintainer accepted A1 on 2026-11-28. The checks covered normal wallpaper
playback, behavior after sleep, rapid switching between WSS wallpapers, and
paused GIF playback with a numbered test GIF, including the retained animation
position and correct resume. Transitions between WSS wallpapers felt
subjectively smoother. A causal link to the observer correction is not
established.

Limitations: the specific HDMI wake setup was not retested for this
acceptance. Wired multi-display setups and macOS 14/15 were not checked for A1.
