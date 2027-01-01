# Built-in manual: data layer and build integration

Technical contract for the manual’s data layer and build integration.

## Decisions

- Native SwiftUI display on top of the public Foundation Markdown parser
  (`AttributedString(markdown:)`, syntax `full`). No WKWebView, no HTML, no external
  dependency, no private system library.
- The Markdown guides in [`docs/anleitungen/`](anleitungen/GUIDE.md#guides-for-every-topic)
  are the only content source. Nothing is copied or maintained twice.
- Manual language is independent of the app language: first start follows the app
  language, a later choice is stored permanently (H3).
- Links to technical documents are shown as plain text. Single text blocks are to become
  selectable and copyable; selection across blocks is not required.

## Source files

| File | Purpose |
| --- | --- |
| `ManualManifest.swift` | `manual.json`: strict decoding and validation, `ManualLanguage`, `ManualError` |
| `ManualModel.swift` | Spans, blocks, sections, documents, GitHub-compatible anchors |
| `ManualParser.swift` | Markdown to blocks; refuses unsupported elements; never a partial result |
| `ManualSourceScan.swift` | Line scan that finds hidden elements and verifies table rows and links survived |
| `ManualLinkResolver.swift` | Classifies link destinations without touching the file system |
| `ManualSectionPairing.swift` | Verified pairing of German and English sections for language switches |
| `ManualLibrary.swift` | `ManualSource` (restricted file access), `ManualLibrary` (lazy loading, `validate`) |

Nothing is initialized at app start. A library reads only the small manifest; guides are
parsed on request, `loadAll()` does it off the main thread. All functions are pure and
`Sendable`.

## Manifest

[`docs/anleitungen/manual.json`](anleitungen/manual.json): `format` 1, `groups` (stable id,
German and English title, ordered `chapters`), each chapter with a stable language-neutral
`id` and its `de` and `en` file. Chapter titles come from the first level-1 heading of the
guide, not from the manifest. Slime and Slime Puddle stay one chapter (`slime`).

`contexts` is prepared for later context help from the editor and empty for now. An entry
maps a language-neutral key to a chapter and one heading anchor per language
(`{"id": …, "chapter": …, "sections": {"de": …, "en": …}}`). `validate` checks that every
anchor exists. Nothing in the app uses it yet.

Adding a guide: two Markdown files, one chapter entry in `manual.json`, and the usual
overview table rows in the two general guides.

## Supported Markdown

Headings 1 to 4, paragraphs, bullet and numbered lists (also nested, several paragraphs per
item), block quotes with several paragraphs, tables with formatted cells and links, bold,
italic, inline code, soft and hard line breaks, links. Refused with an error that names
file and line: code blocks, thematic breaks, images, raw HTML, strikethrough, footnotes,
link reference definitions, task lists, headings inside lists or quotes, heading level 5 or
more. Inline code is excluded from the scan, so such text in code spans is fine. The parser
also fails when table rows or link destinations of the source are missing after parsing.
Ordered lists keep the start number of the source (the Foundation parser provides it).

## Links and anchors

`ManualLinkResolver.classify` returns one of: same document, another chapter (with
language), the other language version of the current chapter, technical document (path
inside the repository, outside `docs/anleitungen/`), external `http(s)`,
or invalid (empty, absolute path, other scheme, `..` after a name, unknown guide file,
traversal, control characters, backslash). Only manifest files become chapters, so a
relative path can never open another file. `ManualSource` also reads only manifest names,
refuses symbolic links and files above 4 MiB.

Anchors follow GitHub: lowercase, punctuation removed, spaces to hyphens, umlauts kept,
repeats get `-1`, `-2`. All internal links of the 24 guides resolve.

## Language pairing

Sections are paired by position and a pair counts as verified only when both sides agree
on heading level, block structure of their own blocks, the chapters and technical files they
link to, and the position of the sections their same-guide links lead to. An equal number of
headings alone is not accepted. Unverified sections are listed and not paired, a language
switch then falls back to the chapter start. The consistency test fails on any mismatch.

## Build integration

- `Sources/Wupsy/Manual` is a relative symbolic link to `../../docs/anleitungen`,
  `Package.swift` lists `.copy("Manual")`. SwiftPM resolves the link while copying, so the
  bundle `Wupsy_Wupsy.bundle` holds real files; `Bundle.module` finds them, no repository
  path is needed at run time. Changed and new guides are in the next regular build.
- `scripts/build-app.sh` calls `verify-app.py --require-manual`: the Manual folder must
  exist, contain only `manual.json` and the listed guides, no links, valid UTF-8, and be
  byte-identical to `docs/anleitungen/`. A stale or unlisted file stops the build. Without
  the flag (verification of older artifacts) the check runs only if the folder exists.
- VM synchronization: `scripts/sync-vm.py` accepts a tracked symbolic link whose target is
  relative and stays inside the source tree and recreates it as a link, verified by its
  target text. Refused: absolute or escaping targets, links through other links, links to
  themselves or their own folder, targets that are not tracked content. Folders reached
  through a link count as build directories, so unknown files there stop the run like in
  `Sources`. Covered by `scripts/test-sync-vm.py`.

## Tests

`ManualSessionTests` and `ManualWindowLifecycleTests` cover navigation, history, language,
links, contexts, layout rules, one window instance, shortcuts and the release of window, view,
session and chapter on close. `ManualRenderingTests` covers the layout values, table widths, accessibility texts and the
fixtures. `ManualDataTests` (targeted, no full suite): bundle equals sources, manifest completeness and
defects, all 24 guides parse without issues, every element kind, unsupported elements,
partial results, link classification and traversal attempts, anchors, language pairs for
all chapters, contexts, restricted file access.

## Renderer (H3)

`ManualDocumentView(document:scrollRequest:onTopBlock:onLink:)` draws a `ManualDocument` and never
interprets Markdown itself. It is independent of the later window. Files:

- `ManualRenderStyle`: all design values in points at 100 %, no SwiftUI (testable).
  Headings H1-H4, spacing by predecessor, centred reading column of at most 700 points.
- `ManualInlineText.make`: spans to `AttributedString` (bold, italic, code, links). This is
  also the extension point for highlighting search hits (H5).
- `ManualTableView` with `ManualTableSizing`: column widths from the measured text. Natural
  widths if the table fits, otherwise a share between the longest word and the full line;
  when even the minimums do not fit, only that table scrolls horizontally. Text is never
  scaled down.
- `ManualText`: accessibility labels per manual language (DE and EN in the string catalog).

Scaling: every size is `metrics.points(x)` from the `wupsyMetrics` environment, never a
native font role, so nothing is scaled twice. Colours and fonts come from `WupsyTheme`.
A scale change redraws the same document; it is not parsed again. Position is kept by
`scrollPosition(id:)` on the block ids; a `ManualScrollRequest` (block and serial) scrolls to a heading.

Links: links to sections, chapters and the other language and complete `https` addresses
(`ManualLinkTarget.browserURL`) are activated. They are given to `onLink` as
`ManualLinkTarget`; navigation is up to H4. `ManualSession.open` hands a web address to the
default browser and changes neither chapter, position nor history. VoiceOver reads "opens in
browser" after the link text. Technical and invalid links and every other scheme, also `http`,
are plain text. Text selection is per block; cross-block selection is not
provided.

Visual acceptance: isolated test app, built by `bash scripts/build-manual-preview.sh` to
`dist/ManualPreview.app` from the real renderer sources. It has its own preferences, never
opens the library and plays no wallpaper. Options for screenshots: `--chapter`,
`--language`, `--scale`, `--size`, `--section`, `--shot`. With `--manual-window` (last on the
command line) it shows the real `ManualWindow` and runs the steps of `--then`. Fixtures for elements that the
guides do not use are in `Tests/WupsyTests/Fixtures/ManualRendering`.

With options it has to be started like this, otherwise no window appears: macOS takes values such as
`de` for files to open, and macOS 27 shows no window when the executable is started directly. Use a
local folder for output and pictures; `open` failed with one on an external volume.

```bash
open -n dist/ManualPreview.app --stdout "$TMPDIR/preview.log" --args -NSTreatUnknownArgumentsAsOpen NO --manual-window --language de --shot "$TMPDIR/preview.png"
```

`IsolatedBenchmark` at the end of `scripts/manual-preview.swift` is a substitute for the preview only.
The real type needs most of the library. The app target compiles `Sources/Wupsy` and never sees it.

Acceptance of H3 (2026-12-07): text selection and copying, link activation with visible
output, scale change with an open document, wide tables at 150 % in a small window and the
Slime guide at all three scales were confirmed. Links inside table cells use the same
`onLink` path as running text (covered by a test over all guides). Chapter navigation is not
part of H3. Known limits: selection works per block only; VoiceOver acceptance is H6.

## Manual window and navigation (H4)

Manually accepted by the project maintainer on 2026-12-07, including the Help shortcut (H4b/H4c below). Entry points: "Manual …" in the menu bar menu and the
Help menu entry with ⌘?; both call `ManualWindow.shared.show()`. For later help buttons in the
editor, `show(chapter:anchor:)` and `show(context:)` (a context from `manual.json`) are the
single interface; no button exists yet.

- `ManualWindow`: one AppKit window with SwiftUI content (`NSHostingView`, no
  `NavigationSplitView`), not modal, resizable, `isReleasedWhenClosed = false`. A second `show`
  brings the open window to the front. Size and position use AppKit's frame autosave
  (`WupsyManualWindow`); the first time the window is 1180 x 760, reduced to fit the screen.
  Closing drops the view, the `ManualSession` and the parsed chapter; nothing of the manual
  exists at app start or while the window is closed. Shortcuts: ⌘[ or ⌘← back, ⌘] or ⌘→
  forward, ⌘W close. `ManualHistoryKey` recognizes back and forward from real key events: a bracket
  counts with exactly the modifiers the current layout needs to type it (⌘⌥5 on a German keyboard),
  and the marks `numericPad` and `function` of arrow keys are ignored. While the search field is
  edited, ⌘← and ⌘→ move its insertion point. `ManualShortcutTests` builds its events from the
  layouts of macOS. A new window never starts in the search field: without keyboard navigation
  (the macOS default) AppKit chooses it if the content is laid out before the window is shown,
  for example with a saved frame. `reveal` releases only that first choice
  (`ManualOpeningFocusTests`).
- `ManualSession`: chapter, language, parsed chapter, history, sidebar choices. It has no
  AppKit parts. The chapter is parsed off the main thread; only the chapter on screen and the
  chapter titles are kept.
- Layout: toolbar (left sidebar switch, back, forward, language DE | EN, right sidebar
  switch), left chapters grouped as in the manifest, centre `ManualDocumentView`, right "On
  this page" with H1 to H3 of the chapter. Both sidebars wrap long names and scroll alone.
  Sizes use `WupsyMetrics`, so the global interface size applies; the window's minimum size
  grows with it.
- Narrow windows: the reading area keeps at least 400 points (times the scale). The right
  sidebar leaves first, then the left one (`ManualWindowLayout`). This changes only what is
  shown; the stored choice stays, and a switch that has no room is dimmed with an explanation.
- History: chapter and section changes from the sidebars and links add an entry; scrolling,
  back and forward, language switch and a repeated click on the section at the top do not.
  Entries keep chapter, section and top block; an entry of the other language is translated
  with the verified section pairing when it is visited. The history holds 100 entries.
- Highlighting: the reading area reports its top block (`onTopBlock`); the session maps it to
  the outline entry. A jump ignores position reports for 0.6 s, so the position the jump itself
  produces cannot steer the navigation back. In addition `ManualDocumentView` reports nothing until
  the current jump has arrived: after a change of chapter the scroll view can still report the
  block of the old one, later than 0.6 s if the main thread is busy. There are no timers or polling.
- Language: first opening uses the app language and stores it; afterwards the stored manual
  language counts (`manualLanguage`). All window texts follow the manual language
  (`ManualText`); only the menu entries use the app language. A chapter link to a file of the
  other language switches the language, a language link keeps chapter and section.
- Preferences: manual language and both sidebar choices are stored (`manualLanguage`,
  `manualShowsChapters`, `manualShowsOutline`).
- Help shortcut (H4b/H4c): "⌘?" did not open the manual on a German keyboard (only the system
  sound). Real key events there (⌘⇧ß): `characters` "/", `charactersIgnoringModifiers` "?",
  flags ⌘⇧. Declaring "?" or "/" with SwiftUI's automatic key localization did not fire. The
  declaration "/" with ⌘ and ⇧ and `localization: .custom` (`ManualShortcut`) fired on the real
  key press. Real keyboard checks used a throwaway probe app (not part of the repository);
  automated tests cannot send real key presses and only pin the declaration. Manually accepted
  on a German keyboard in the main window and in the editor. Not verified on a US keyboard or
  any other layout; no cross-layout check is claimed.
- Not part of H4: search (the history entries and `navigate(chapter:anchor:)` are the targets for
  results), context help buttons, a VoiceOver acceptance.

Limits: a sidebar cannot be shown when the window is too narrow for it; a scroll position is
only kept within one language, otherwise the section start is used.

## Search (H5)

Done and manually accepted by the project maintainer on 2026-12-08 (12 checks on the host with the full
app: search terms, jump to chapter and section, marks in the reading area, ⌘F with text
selection, arrow keys, Return, Escape back to the chapter list, language change with active
search, hidden left sidebar, scale change with active search, "no results" message,
back/forward after several results). Files: `ManualSearch.swift` (core), `ManualSearchView.swift`
(field and results), search state in `ManualSession`, marks in `ManualInlineText`.

**Scope and logic.** The search runs on the parsed documents of the manual language that is
selected, never on the Markdown source and never in the other language. Searched are chapter
titles, headings, paragraphs, lists, quotes, table headers and cells, link texts and inline
code. Link destinations, heading ids and Markdown characters are not text and cannot match.
- The query is trimmed; terms are separated by spaces; text in quotation marks (`"…"`, `„…“`)
  is a phrase and must occur in one block in that order. No other syntax, no regular
  expressions, no fuzzy matching.
- Matching ignores case and diacritics, "ß" matches "ss", runs of white space count as one
  space, and a term matches inside words ("mandel" finds "Mandelbrot").
- A **section** is a hit if **every** term or phrase occurs somewhere in it (AND): the heading
  and its blocks up to the next heading of any level. One hit per section; the number of
  occurrences is shown as "n matches".
- Order: chapter titles, then headings, then content; inside one rank the order of the manual
  (stable). An empty query has no terms and lists nothing.
- The hit jumps to the first block with a match (to the heading if the heading matched). The
  snippet is cut at word borders around the first match; match ranges are Character offsets.

**Architecture.** `ManualSearchFolding` folds text per Character (cached) and remembers the
Character offset of every folded scalar, so matches map back to the original text without
string indices. `ManualSearchIndex` is built from the parsed documents of one language when
the search is first used (the chapter on screen is reused, the others are parsed once off the
main thread) and holds the folded text of every block. `ManualSearch.search` runs off the main
thread; every query has a generation number and only the answer to the newest one is used.
The index is released when the search ends, when the language changes (the new language is
indexed) and when the window closes; nothing is built at app start and nothing is stored.

**Operation.** The search field is in the toolbar. ⌘F (only in the manual window) focuses it
and selects its text; ↑/↓ select a result, Return opens it, Escape or the clear button ends
the search; Escape always leaves the field, even if it is empty. A click outside the field and
the results also ends typing but keeps text and results: SwiftUI would leave the focus in the
field, so `ManualNSWindow.sendEvent` takes it away, and `ManualSearchArea` marks what belongs to
the search. SwiftUI delivers ↑, ↓ and Escape during a view update, in which nothing may be
published. The field therefore only notes the key (`ManualSession.note`), and
`ManualNSWindow.sendEvent` carries it out right after the delivery, before the next event, as
for the sliders of the editor. Closing the window drops noted keys. Typing creates no history
entry; opening a result does one (none if the person is already at that block), through the
same navigation as links. The results stay open.

**Window integration.** While searching, the results replace the chapter list. If the chapter
sidebar is hidden or does not fit, the results float over the left of the reading area
(`ManualWindowLayout.resultsPlacement`) with a button to hide them; the person's sidebar
choice and the window size are not changed. The outline on the right stays usable. Matches in
the reading area get a background only (no font or size change), so lines and table widths do
not move; matches across differently formatted spans are marked. Ending the search removes the
marks and keeps the reading position. A language change keeps the text and searches the new
language again; a scale change keeps everything.

**Measured** (isolated preview app built from the real manual sources, ARM64, release build,
German, bundled manual with 12 chapters (before H6c), window open, one process, three runs of the same
script, no long-term measurement). "Live heap" is `malloc` memory in use by living objects;
"footprint" is the process footprint the system counts; "allocated" is what the allocator keeps
and does not return, which is not live data.
- First search including building the index: about 105 ms.
- A typical query after that: about 18 ms. Eight keystrokes without waiting: 16–18 ms; only
  the answer to the newest query is used.
- While searching: live heap about 1.8 MB and footprint about 3 MB above the start value.
- After ending the search: index released; live heap about 0.6 MB above the start value.
- After closing the window: session and view released (checked with weak references); live
  heap about 8 MB below the value with the window open. Allocated memory does not shrink.
The comprehensive resource and playback check remains part of H6.

**Checks.** Host: 189 targeted tests (Manual, Localization, ProductText) without failures,
among them the search tests on parsed fixtures and on all 12 bundled chapters in both languages,
session tests (typing without history entries, newest query wins, language change, opening
results, back/forward, keyboard selection, release on end and on close, results placement with
a hidden or too narrow sidebar). macOS 26.6.2 VM: build and 193 targeted tests without failures
(Manual, Localization, ProductText, About); 2 were skipped because they need optional
fixtures that are not set (`AMBIENT_9C_FIXTURES`: generated manual projects,
`AMBIENT_VIDEO_FIXTURE`: decoder recovery with a real video), unrelated to the manual. Format
check and `git diff --check` clean; ARM64 release app built. Visual check in the preview app in
German and English at 100, 125 and 150 %, large and small windows, visible and hidden sidebars,
many, few and no results, table hits, opening and ending the search.

**Fix during H5: jump into another chapter.** A link, result or context that led into another
chapter to a place far down arrived at the chapter start, because the new scroll view ignored
a position set before its first layout (`ManualDocumentView` now asks once more after the
layout; since 2026-12-27 also for the chapter start, see below). The session level (the scroll request carries the target block, also across chapters)
is tested; the view level was checked with the preview app (`ManualPreview --language en
--size 1100x700 --then "search:interface size,open:1,expectscroll:1000" --manual-window
--shot FILE` prints `EXPECT OK` or exits with status 1) and with screenshots before and after
the change. `expectscroll` itself was first run in H6c, see [Final integration](#final-integration-h6c).

**Chapter start after a section jump (2026-12-27).** A chapter opened from the list right after
a jump to a section started at the block number of that section, if it had that many blocks,
because the request was repeated only for `block > 0`. It is now repeated for every block.
`testAChapterOpenedAfterASectionJumpStartsAtItsBeginning` covers the sequence.

**Not part of H5 / limits.** Real key input was accepted by hand; VoiceOver is not accepted
yet (H6). No stemming (the part "datei" finds
"Dateien", but "Dateien" does not find "Datei"), no cross-language search, no persistent index.

## Accessibility and keyboard (H6a)

**Proven with the real tree** (`accessibilityChildren` with `AXEnhancedUserInterface`, tests in
`ManualAccessibilityTests`): before H6a the reading area was exposed as `AXTextArea` elements
with an empty value, because `textSelection(.enabled)` turns every selectable text into a text
area, with a second static text nested inside; headings were plain `AXGroup`s; the reading area
and the toolbar had no name; the language switch was named twice. For VoiceOver that means:
each paragraph has to be entered, Ctrl+Option+arrows can end at a text area, and there is no
heading navigation. This is the probable cause of the reported VoiceOver symptoms; it is not
confirmed without VoiceOver.

**Now** (the visual renderer is unchanged):
- `ManualRichText` keeps `textSelection` and `openURL` for the eye and the mouse, and gives
  VoiceOver a representation (`accessibilityRepresentation`) of plain `Text` (links: see
  [below](#operating-the-reading-area-2026-12-27)): no text areas, selection and copy stay. Headings carry `accessibilityHeading` (levels
  1 and 2), so the heading rotor (VO+Command+H) works.
- Regions with a name, in reading order: toolbar, chapter list (or search results), reading
  area, "On this page". No extra groups inside them.
- Tables: each row is an element ("Header row", "Row 2 of 13"); each body cell carries the
  heading of its column as a hint ("Column ..."); links in cells stay links.
- Search: the field and the clear button are labelled; the number of results is announced once
  after typing has paused (no announcement per keystroke); the results list is a named region
  of buttons whose label is chapter, section and snippet, the selected one is marked selected.
- Selection and automatic section marking in the outline do not move VoiceOver focus; nothing is
  posted for scrolling. Only a change of chapter moves it, see below.

**Keyboard without VoiceOver** is unchanged: ⌘? opens the manual, ⌘F the search, arrows and
Return move and open results, Escape ends the search. Tab reaches buttons only if "Full
Keyboard Access" is on in System Settings, as everywhere in macOS; links in the
text are tab stops of their own (see below), paragraphs are not in the tab order. No global event monitors, private API or permission requests.

**The start message "Wupsy Manual Preview wurde gestartet".** The name exists only in the
preview app (`scripts/build-manual-preview.sh`), not in the product app. It was not reproduced
in the product app. The most plausible explanation, not proven: the repeated starts of the
preview app while VoiceOver was running, because VoiceOver announces every newly started
application. No fix is claimed. No foreign process was ended.

**Tests and limits.** 14 tests read the real tree in German and English, at all three scales
and in a narrow window, with and without search results. Host 207 and macOS 26.6.2 VM 207
targeted tests (Manual, Localization, ProductText, About; 2 skipped as before), format check
and `git diff --check` clean, ARM64 release build. SwiftUI's own link and row elements cannot be
pressed from a test (a direct press raises an exception in the test process); activation is
covered by the session tests. Automated tests are no replacement for a VoiceOver check.

**Manual check (accepted by the project maintainer, 2026-12-08, within this scope).** Confirmed with VoiceOver:
navigation in the toolbar, moving between the window areas, entering and leaving the reading
area, reading the manual text, keyboard use of the search. It was found cumbersome, partly
because the VoiceOver key combinations were unfamiliar. Not confirmed and therefore not
claimed: rotor, link and table navigation. No professional accessibility audit and no claim of
full accessibility.

### Operating the reading area (2026-12-27)

Status: accepted by the project maintainer on 2026-12-27 after a personal check with keyboard and
VoiceOver, including the correction of order and markings (H3.1) and the limits: a paragraph with links
is a group that VoiceOver enters with VO+Shift+Down, and a wrapped link is marked in its first line only.

Causes found: a `LazyVStack` builds only what is near the visible part, so keyboard and VoiceOver
could not get further; links inside a SwiftUI `Text` are neither tab stops nor pressable from
outside; and SwiftUI orders elements by their lower edge.

- **Loading.** With VoiceOver or keyboard navigation the chapter is built completely (`VStack`),
  otherwise lazily as before. `ManualAssistance` watches both settings while the manual is open:
  VoiceOver by KVO, keyboard navigation once per second, because that property is not observable.
  A change keeps the reading position. Price: a chapter change takes 0.3 to 0.6 instead of about 0.1
  seconds, and the open manual needs roughly 60 to 100 MB more.
- **Links.** `ManualLinkElements` puts one invisible element per link above the text: focusable,
  Return, pressable `AXLink`; web links add "opens in the browser", links in tables carry their
  column. It never takes the mouse, so clicking and selecting work on the text below.
  `ManualLinkGeometry` computes the rectangles with TextKit from the same fonts and exactly the
  same width; a test compares them with the drawn pixels. Whoever changes fonts or line spacing in
  `ManualInlineText` or `ManualRichText` has to change them there too.
- **Order.** `manualReadingOrder` gives blocks and their parts explicit sort priorities. That is
  only the order of the tree. Two others go by the place on the page: Tab, and the order in which a
  scroll area hands its children to VoiceOver (`accessibilityChildrenInNavigationOrder`, sorted by
  the vertical middle). Therefore:
  - The element of a wrapped link is its first line only. A rectangle around all lines begins at
    the left edge and is sorted among other links. The highlight still covers all lines.
  - A paragraph with links is a group of its own, otherwise it comes between its own links.
  - Every table cell is a focus section.
- **Focus.** Chapter list, reading area and outline are focus sections. The focused link is
  highlighted and scrolled into view with some room; its block becomes the reading position, for
  the outline and for Back. `ManualLinkReveal` does the scrolling and exists only while a link is
  focused, because hidden SwiftUI views still enlarge the frame of the row around them.
- **Change of chapter.** After Return Tab goes on at the start of the new text. VoiceOver is moved
  there and hears the area and the chapter title. A jump within the same chapter does not move it.

Tests: `ManualLinkElementTests`, and in `ManualAccessibilityTests` completeness, tree order,
VoiceOver order and frames of every chapter in both languages. Tab does not work in the test
process; key presses, scrolling, external reading and pressing were measured in a
running probe app. The speech of VoiceOver itself cannot be tested automatically.

**Observation "list".** VoiceOver sometimes calls the reading area a list. In the tree the
area is `AXScrollArea` "Handbuchtext" (label present); its only child is SwiftUI's own
`AXOpaqueProviderGroup` with subrole `AXOpaqueProviderList`, which the lazy stack inside the
scroll view produces. This is a SwiftUI structure, not a functional defect, and is only
documented; the focus handling was not changed further.

**Open.** The start message of the preview app stays an unexplained observation. The preview
check `expectscroll` of H5 was handled in H6c (see below).

## Resources and playback (H6b)

**Method.** The complete app (ARM64 release, real desktop renderer) with a temporary,
uncommitted measurement driver that opens, uses and closes the real manual window. It ran
with its own bundle identifier and an isolated test library; no user wallpaper or document was
involved. Scene: the repository fixture `WSS-Slime-Refraction-Puddles-v1` (storm, slime,
puddles, refraction), Balanced, 30 target FPS, one display, 2560 × 1440 drawable, Apple M4 Max,
macOS 27.2.1, AC power. The driver and the measurement are identical in all states; the
playback numbers are the app's own frame window (confirmed presentations, GPU completions,
submissions, scene clock), CPU from `getrusage`, footprint from the process, live heap from
`malloc_zone_statistics`, object counts from `heap`, memory regions from `vmmap -summary`, main
thread delay from a 10 ms probe. Warm-up 8 s, windows 10 to 30 s; two complete runs (the
second one confirmed every number below within the stated spread), plus short runs for
closed-only start, open/closed alternation, scale changes and a diagnostic allocator test.
Measurement protocols stay outside the repository.

**Closed manual and app start.** Nothing of the manual exists before first use: no
`ManualWindow`, session, document, index or view (heap shows no manual object, the call graph
of a 3 s sample of the idle app shows no manual symbol; the manual component contains no timer
and no notification observer).

**Open manual, no interaction.** CPU and interrupt wakeups equal the closed state within the
variation of the scene itself (open/closed alternation, three pairs, 20 s each: CPU
10.8 / 9.4 / 11.5 % open against 11.1 / 6.9 / 11.3 % closed; wakeups 233 to 241 against 237 to
254 per second; the scene alone varies by several points between windows). No work runs while
the window is idle.

**Memory** (whole process, MiB; two runs, differences between the runs below 1 MiB):

| State | Footprint | Live heap | Remark |
| --- | ---: | ---: | --- |
| Closed, before first use | 322 | 26.7 | baseline |
| Open, first chapter | 341 to 343 | 38 to 40 | window, view tree, chapter |
| Open, after chapter changes | 354 | 37 to 39 | |
| Open, active search (many hits) | 358 to 360 | 40 to 43 | index live, about 160 blocks |
| Open, search ended | 357 | 36 to 38 | index released |
| Closed again | 358 | 33 to 35 | window, session, documents, index gone |
| After 20 open/close cycles | 363 | 32 to 35 | plateau from cycle 5 |

After closing, the footprint stays above the baseline although the heap shows no manual
object: windows, hosting views, `ManualSession`, documents and index are gone (weak
references released within 50 to 105 ms; hosting views and windows back at their start counts;
the only remaining "manual" heap entries are about 6 KB of Swift key-path metadata, constant
over all cycles). The remaining difference is of two kinds: about 4 to 9 MiB live memory of
frameworks that were used for the first time (symbol/vector image data, font and text caches),
and about 25 to 30 MiB of allocator pages that are partly used and not returned to the system
(`Malloc Small`; `malloc_zone_pressure_relief` gave back only 4 MiB in a diagnostic run).
These pages are reused: the 20 cycles added 1.2 to 1.6 MiB in the first four cycles and 0.3 to
1.4 MiB in the remaining sixteen; the live heap grew by about 0.3 MiB (700 blocks, among them 57 to 64
dictionary storages and a few run-loop objects) over 19 cycles. That residual growth is
reproducible and tiny; its owner is not identified. It is not a leak that grows with use, but
a limit was not proven either.

**Cycles.** 20 open/close cycles, each with chapter changes, section jumps, searches, a
language change and, in half of the cycles, closing at once while the index is being built or
a chapter is loading. After every close the session, window and hosting view were gone, late
results revived nothing; footprint 1 s after closing: from cycle 5 to cycle 20 it rose by 0.3 MiB (second run) and
1.3 MiB (first run).

**Desktop playback** (30 target FPS, presented frames per second from confirmed
presentations; GPU completions and submissions were identical in every window):

| State | Presented FPS | CPU % of one core | Longest main-thread delay |
| --- | ---: | ---: | ---: |
| Closed | 30.0 | 9 to 11 | 2 ms |
| Open, no interaction | 30.0 | 11 | 2 ms |
| Chapter and section changes every 250 ms | 26.6 to 26.9 | 24 | 55 to 59 ms |
| Search term changes every 150 ms | 26.4 to 27.4 | 25 to 28 | 38 to 51 ms |
| Language switches (six) | 29.6 | 13 to 14 | 28 to 29 ms |
| Scale changes (six) | 28.7 | 14 to 15 | 112 to 127 ms |
| 20 open/close cycles (43 s, extreme) | 22.3 to 22.5 | 32 to 33 | 65 to 84 ms |
| Closed again / after cycles | 30.0 | 8 to 11 | 2 ms |

Active use of the manual shares the main thread with the desktop renderer: a chapter change
costs one SwiftUI layout of the new text (up to about 55 ms, sampled in `NSHostingView.layout`), so
a rapid sequence lowers the presented rate by 10 to 12 %. Nothing lasts beyond the action; every
state after the action is back at 30.0 FPS and the scene clock never ran slower than the wall
clock (a paused wallpaper kept its clock). A scale change already takes 81 to 90 ms with the
manual closed (main window) and 112 to 114 ms with it open. No product change is made: the
effect is the framework's layout cost of a deliberate action and does not accumulate.

**Independence.** In all windows the renderer and the scene were the same objects, the scene
session did not change, the drawable size and target FPS stayed, and the status stayed
"playing". A wallpaper paused by hand stayed paused (scene clock standstill 0.00 s, status
"paused by you") while the manual was opened, searched and closed, and was resumed afterwards
as before; a stopped wallpaper stayed stopped (no renderer created). The manual component has no
reference to the library, the renderer, the playlist or the editor; its only effect on the
app is the activation of the app when the window opens. With an open editor
(`ManualIndependenceTests`: editor with an edit, window and live preview, three open, use and
close rounds of the manual including language and scale change) the editor document, undo and
redo state, preview revision and preview resources, the editor window and its content view
were unchanged, and undo still worked afterwards.

**Status.** Accepted 2026-12-08 after a manual check; the footprint level that remains after
first use and the short FPS dips during intensive use are accepted, no further memory work is
planned. The unattributed live-heap growth is documented above; no memory upper bound and no
absence of leaks is claimed.

**Not measured / open.** Only one scene (the heaviest representative one) was used; other
media types were not measured. The checks do not replace a long-term observation. The
`expectscroll` check of H5 was handled in H6c.

## Final integration (H6c)

Accepted 2026-12-08 together with H1 to H6, the whole manual development. The limits below stay.

**Keyboard shortcut chapter.** `TASTENKUERZEL.md` / `SHORTCUTS.md`, chapter id `shortcuts`, in
the group "Getting started" after the general guide (manifest order), with identical section
structure in both languages. Content from the source: SwiftUI `keyboardShortcut`s in
`App.swift` (manual, new, import, save, save as, zoom, apply, pause, quit in the menu bar menu),
`CloseWindowCommand`, the manual window's `performKeyEquivalent` (back, forward, search,
close), the search field (arrows, Return, Escape), the library grid (arrows, Return, delete,
Escape while dragging), the editor (⌘D, Undo/Redo, layer list: Return, ⌥↑/⌥↓, delete; Space to
pan; Escape for strokes and drags; Music Notes anchor delete; slider arrows) and the modifier
keys during mouse actions (⌥ erase, ⇧ resize, ⌘ suspends snapping). Not documented: the
`--slime-preview` prototype keys, ⌘, (no evidence), and macOS standard actions that Wupsy
does not implement; a closing paragraph says so. No key binding was changed. The ⌘? entry
explains the German keyboard in one short user-facing paragraph (⌘⇧ß, otherwise follow the Help menu). The technical background stays here: real events carry "/" with ⌘⇧ (see H4c); no other layout was verified.
Links: guide and editor guide (both languages) point to the chapter; the chapter links back
to the guide, editor guide, Slime and Music Notes. The guide's overview table has a new row.

**Data layer.** 13 chapters, 26 files; the manifest, pairs, section ids, anchors and links
validate (`ManualDataTests`, no check weakened; only the counts 12→13 and 24→26 and the
guide's table size changed in the tests). The search index test covers the new chapter and its
sections; `ManualScrollTests` finds it by title and by "⇧⌘P". The bundled resource copy is
compared byte for byte with the sources by the existing test.

**expectscroll.** The preview app (`scripts/manual-preview.swift`) was rebuilt and started
(also via `open`), but showed no window in this session: no output, no exit, and
`screencapture` reports "could not create image from display". The cause was not investigated
further and no workaround was built into the product. Instead `ManualScrollTests` runs the same
check on the real `ManualWindow` inside the test process (polling the largest `NSScrollView`):
a search result in another chapter scrolls to its section (offset at least 500 points), a jump
inside a chapter forward and back, three repeated round trips between guide FAQ and editor
section (offset at least 1000 each time, active section correct), a chapter without anchor
starts at the top, back returns to the FAQ at at least 1000, forward leads to the chapter. It
passed on the host. This also corrects the earlier H5 note that SwiftUI does not scroll in the
test process: with the real window ordered front it does. The script's `expectscroll` step
itself could not be run and the cause of the missing preview window was not investigated
further; the automated check on the real window was accepted as its replacement and the
regression point is closed. On 2026-12-27 the cause was found (see the start command under
[Renderer](#renderer-h3)) and the step ran on macOS 27.3.1 and 26.7.4: `EXPECT OK`.

**Window and integration.** Covered by existing automated tests (`ManualWindow*`, session,
navigation, search, accessibility, independence, 209 targeted tests on the host and in the macOS
26.6.2 VM) and by the already accepted H4/H5 manual checks; not repeated by hand. Release app:
`dist/H6c/`.

**Visual check.** Window images from the real manual window (offscreen, shortcut chapter,
table section), looked at one by one: English 100 and 125 %, German 100 and 150 % at 1100×700,
English 150 % and German 125 % at 700×560 (not all combinations of language, scale and size).
They showed readable
tables with wrapping context column, correct outline, chapter list and auto-hidden sidebars in
small windows. Observation, not changed: at 150 % in a 700 pt wide window the search field
placeholder is clipped ("Search manua"). Not checked here by image: horizontal scrolling of
wide tables in the new chapter (its tables are three columns and fit), the scale change with
open navigation state (covered by earlier tests) and VoiceOver (not re-run; limits as in H6a,
including the unexplained start message).

**Not tested.** Keyboard layouts other than German; macOS versions other than 27.2 (host) and
26.6.2 (VM). No full accessibility, no absolute leak freedom; the H6b resource results stand
unchanged and were not measured again.

## Requirement for the manual window (H3, H4, H6)

Binding: the manual supports the global interface size 100 %, 125 % and 150 % through the
existing `WupsyAppearanceScope`, without its own scaling and without an extra setting. It
covers sidebar, headings, text, lists, tables, quotes, code, links, search field and results,
language switch, controls, spacing and click targets. At 150 % nothing is cut off, nothing
overlaps and wide tables stay fully reachable. A change of the interface size with an open
manual is taken over like in the other Wupsy windows, current chapter and manual language
are kept. Implementation in H3 and H4, final check in H6 with all three sizes in German and
English and with small window sizes.
