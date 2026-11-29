# Managed-image editing and replacement: acceptance record

> Historical record, moved from the editor guides. Current behavior is described
> in the [editor guide](../EDITOR.md#save-save-as-and-close) and in
> [architecture](../ARCHITECTURE.md#managed-image-draft-replacement).

## Acceptance on 2026-11-14

The maintainer reported final acceptance of managed-image editing and replacement on 2026-11-14:

| System | Tests | Failures | Skips | Practical GUI checks | Active playlist wallpaper replacement |
| --- | ---: | ---: | ---: | --- | --- |
| macOS 26 | 1,250 | 0 | 11 | Passed | Passed |
| macOS 27 | 1,250 | 0 | 11 | Passed | Passed |

These results cover the completed three-stage feature, including saving an additional scene, replacement with retained identity and order, and playback handoff during playlist rotation.
