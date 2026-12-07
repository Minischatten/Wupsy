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

`ManualRenderingTests` covers the layout values, table widths, accessibility texts and the
fixtures. `ManualDataTests` (targeted, no full suite): bundle equals sources, manifest completeness and
defects, all 24 guides parse without issues, every element kind, unsupported elements,
partial results, link classification and traversal attempts, anchors, language pairs for
all chapters, contexts, restricted file access.

## Renderer (H3)

`ManualDocumentView(document:scrollToSection:onLink:)` draws a `ManualDocument` and never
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
`scrollPosition(id:)` on the block ids, and `scrollToSection` scrolls to a heading for H4.

Links: only links to sections, chapters and the other language are activated. They are
given to `onLink` as `ManualLinkTarget`; navigation is up to H4. Technical, external and
invalid links are plain text. Text selection is per block; cross-block selection is not
provided.

Visual acceptance: isolated test app, built by `bash scripts/build-manual-preview.sh` to
`dist/ManualPreview.app` from the real renderer sources. It has its own preferences, never
opens the library and plays no wallpaper. Options for screenshots: `--chapter`,
`--language`, `--scale`, `--size`, `--section`, `--shot`. Fixtures for elements that the
guides do not use are in `Tests/WupsyTests/Fixtures/ManualRendering`.

Acceptance of H3 (2026-12-07): text selection and copying, link activation with visible
output, scale change with an open document, wide tables at 150 % in a small window and the
Slime guide at all three scales were confirmed. Links inside table cells use the same
`onLink` path as running text (covered by a test over all guides). Chapter navigation is not
part of H3. Known limits: selection works per block only; VoiceOver acceptance is H6.

## Layout of the manual window (H4)

Binding for H4, not yet implemented:

- Left: chapter and effect navigation. Middle: the reading area. Right: overview of the
  sections of the current chapter.
- The right sidebar jumps directly to sections (`scrollToSection`), highlights the section
  that is visible while scrolling, and updates itself on chapter and language change.
- Both sidebars can be shown and hidden independently of each other.
- Full support of the interface scaling; the reading area keeps enough room in small
  windows at 150 %.

## Requirement for the manual window (H3, H4, H6)

Binding: the manual supports the global interface size 100 %, 125 % and 150 % through the
existing `WupsyAppearanceScope`, without its own scaling and without an extra setting. It
covers sidebar, headings, text, lists, tables, quotes, code, links, search field and results,
language switch, controls, spacing and click targets. At 150 % nothing is cut off, nothing
overlaps and wide tables stay fully reachable. A change of the interface size with an open
manual is taken over like in the other Wupsy windows, current chapter and manual language
are kept. Implementation in H3 and H4, final check in H6 with all three sizes in German and
English and with small window sizes.
