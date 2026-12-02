# Wupsy widget packages · v1

In Widgets → Build your own, edit HTML/CSS, set a height (80–600 points), then choose Apply code. The custom-widget toggle controls visibility. Import loads a draft without applying it; Export saves the current draft as JSON. One custom package can be active at a time.

```json
{
  "version": 1,
  "name": "My network",
  "height": 160,
  "html": "<section><h3>NETWORK</h3><p>↓ <b data-ambient=\"download\"></b></p><p>↑ <b data-ambient=\"upload\"></b></p></section>",
  "css": "section {margin:8px;padding:20px;border-radius:22px;background:#211534ee;color:#dbc5ff} h3 {margin:0;font-size:11px;letter-spacing:3px} p {margin:10px 0;font-variant-numeric:tabular-nums}"
}
```

Bindings are text replacements on elements carrying `data-ambient`:

| Value | Display |
| --- | --- |
| `time` | Local time, hours and minutes |
| `date` | Local full date |
| `cpu` | CPU percentage over the sample interval |
| `memory` | Estimated RAM in GiB (displayed as GB) |
| `download` | Combined Ethernet/Wi-Fi receive rate |
| `upload` | Combined Ethernet/Wi-Fi transmit rate |

CSS variables `--cpu` and `--memory` are percentages, suitable for bar widths. HTML/CSS is limited to 256 KB combined; imported JSON to 300 KB; names to 120 characters. The package must declare version 1. Unknown versions are rejected instead of silently misinterpreted.

Rendering uses an ephemeral WebKit view. Network requests, page JavaScript, frames, navigation and local-file access are not supported. Inline CSS and data-URL images/fonts are supported. Wupsy updates DOM text in an isolated script world; widget code receives no native command or filesystem bridge. A custom widget costs more memory than the native clock/system monitor. Applying code reloads the view; the 500 ms updates do not reload the HTML.

The transparent area around widget content relies on WebKit's undocumented
`drawsBackground` key, because macOS 14 offers no public replacement. It is set
through a small Objective-C wrapper that catches the exception and reads the value
back. If a future macOS no longer accepts it, the widget stays usable on an opaque
dark rectangle instead of crashing. A key that is still accepted and reads back
correctly but no longer has any visible effect cannot be detected.

This is a local exchange format, not a hosted registry or a compatibility promise for arbitrary Rainmeter/Wallpaper Engine widgets. data-ambient is the retained binding attribute name, not a dependency on an Ambient installation. Imported HTML/CSS and embedded assets remain subject to their owners' rights.
