# Rendering fixture

[Deutsch](FIXTURE-DE.md)

This page exists only for visual checks and tests of the manual renderer. It contains the Markdown elements that the data layer supports but the real guides do not use yet. A paragraph with **bold**, *italic*, ***both***, `inline code`, a soft line break
inside the paragraph and a hard line break\
right here. Links: [same page](#lists), [other chapter](FIXTURE-DE.md#listen), [technical document](../../WSS-EFFECTS.md), [web address](https://example.invalid/page), [broken](NOPE.md).

## Lists

- First bullet with a **bold** word
- Second bullet that is long enough to wrap across several lines when the window is narrow, so the hanging indent of the marker can be checked at every size
  - Nested bullet
  - Another nested bullet
    - Third level
- Item with two paragraphs

  The second paragraph belongs to the same item and must stay indented.
- Last bullet

5. Numbered list that starts at five
6. Second number
7. Third number

9. Nine
10. Ten with two digits
11. Eleven

1. Step one

   Further text of step one.

   - Nested bullet inside a step
2. Step two

## Quotes

> **A note on compatibility.** The first paragraph of a quote with `code` inside.
>
> The second paragraph of the same quote, which is also long enough to wrap onto a second line in narrow windows.
>
> - A list inside a quote
> - With two items

### Third-level heading

Text under a third-level heading.

#### Fourth-level heading

Text under a fourth-level heading.

## Tables

| Setting | Description | Range |
| --- | --- | ---: |
| **Speed** | How fast the effect moves; a long cell with `inline code`, a [link](#lists) and enough words to wrap over many lines at narrow widths. | 0–100 |
| Color | Short. | RGB |
| A very long unbreakable value | `monospaced_identifier_that_is_quite_long_without_spaces` | 1 |

| Name | Type | During a pause | On resume | Notes | Limit |
| :--- | :---: | --- | --- | --- | ---: |
| Scene | Native | The last picture stays on the desktop. | Animation continues from the held position. | Applies to every layer of the scene. | 24 |
| Web page | Web | The page is unloaded. | The page is loaded again and starts over; changes it had made are lost. | Needs `index.html` at the top level. | – |
| Video | MP4, MOV | The last frame stays. | Playback continues. | Needs a codec that macOS can play. | 150 |
| Image | PNG, JPEG | Nothing changes. | Nothing changes. | Up to 150,000,000 pixels. | 32,768 |
