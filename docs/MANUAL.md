# Built-in manual: data layer and build integration

Technical contract of the manual's data layer (order H2 of 0.10.0). The window, sidebar
and search are not part of it and follow in H3 to H5. The decision basis is the
[feasibility report](analysis/Handbuch-Machbarkeit-0.10.md).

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
inside the repository, outside `docs/anleitungen/`), external `http(s)` (never navigable),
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

Links: only links to sections, chapters and the other language are activated. They are
given to `onLink` as `ManualLinkTarget`; navigation is up to H4. Technical, external and
invalid links are plain text. Text selection is per block; cross-block selection is not
provided.

Visual acceptance: isolated test app, built by `bash scripts/build-manual-preview.sh` to
`dist/ManualPreview.app` from the real renderer sources. It has its own preferences, never
opens the library and plays no wallpaper. Options for screenshots: `--chapter`,
`--language`, `--scale`, `--size`, `--section`, `--shot`. With `--manual-window` (last on the
command line) it shows the real `ManualWindow` and runs the steps of `--then`. Fixtures for elements that the
guides do not use are in `Tests/WupsyTests/Fixtures/ManualRendering`.

Acceptance of H3 (2026-12-07): text selection and copying, link activation with visible
output, scale change with an open document, wide tables at 150 % in a small window and the
Slime guide at all three scales were confirmed. Links inside table cells use the same
`onLink` path as running text (covered by a test over all guides). Chapter navigation is not
part of H3. Known limits: selection works per block only; VoiceOver acceptance is H6.

## Manual window and navigation (H4)

Manually accepted by management on 2026-12-07, including the Help shortcut (H4b/H4c below). Entry points: "Manual …" in the menu bar menu and the
Help menu entry with ⌘?; both call `ManualWindow.shared.show()`. For later help buttons in the
editor, `show(chapter:anchor:)` and `show(context:)` (a context from `manual.json`) are the
single interface; no button exists yet.

- `ManualWindow`: one AppKit window with SwiftUI content (`NSHostingView`, no
  `NavigationSplitView`), not modal, resizable, `isReleasedWhenClosed = false`. A second `show`
  brings the open window to the front. Size and position use AppKit's frame autosave
  (`WupsyManualWindow`); the first time the window is 1180 x 760, reduced to fit the screen.
  Closing drops the view, the `ManualSession` and the parsed chapter; nothing of the manual
  exists at app start or while the window is closed. Shortcuts: ⌘[ or ⌘← back, ⌘] or ⌘→
  forward, ⌘W close.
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
  produces cannot steer the navigation back. There are no timers or polling.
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

## Requirement for the manual window (H3, H4, H6)

Binding: the manual supports the global interface size 100 %, 125 % and 150 % through the
existing `WupsyAppearanceScope`, without its own scaling and without an extra setting. It
covers sidebar, headings, text, lists, tables, quotes, code, links, search field and results,
language switch, controls, spacing and click targets. At 150 % nothing is cut off, nothing
overlaps and wide tables stay fully reachable. A change of the interface size with an open
manual is taken over like in the other Wupsy windows, current chapter and manual language
are kept. Implementation in H3 and H4, final check in H6 with all three sizes in German and
English and with small window sizes.
