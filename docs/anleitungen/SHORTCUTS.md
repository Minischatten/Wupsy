# Keyboard shortcuts

[Deutsch](TASTENKUERZEL.md)

This chapter lists the keyboard shortcuts that Wupsy itself provides, grouped by where they work. Most of them apply only in a certain window or state, so the last column says when. The menu bar of macOS is not used: Wupsy lives in the menu bar and has no menu bar of its own, so shortcuts work while a Wupsy window is active. Basics are in the [user guide](GUIDE.md#the-basics), the editor in the [editor guide](EDITOR.md).

Contents: [Symbols](#symbols) · [Everywhere in Wupsy](#everywhere-in-wupsy) · [Library and playback](#library-and-playback) · [Wallpaper editor](#wallpaper-editor) · [Manual and search](#manual-and-search) · [The manual shortcut on other keyboard layouts](#the-manual-shortcut-on-other-keyboard-layouts)

## Symbols

| Symbol | Key |
| --- | --- |
| ⌘ | Command |
| ⌥ | Option |
| ⌃ | Control |
| ⇧ | Shift |
| ↑ ↓ ← → | Arrow keys |
| ↵ | Return |
| ⌫ / ⌦ | Delete (backspace) / forward delete |
| Esc | Escape |

A combination such as ⇧⌘P means: hold Shift and Command, then press P.

## Everywhere in Wupsy

| Keys | Function | Context |
| --- | --- | --- |
| ⌘? | Opens the manual, or brings it to the front if it is already open | Any Wupsy window is active; see [the manual shortcut on other keyboard layouts](#the-manual-shortcut-on-other-keyboard-layouts) |
| ⌘W | Closes the active Wupsy window | An editor with unsaved changes asks first |
| ⌘Q | Quits Wupsy | Only while the menu bar menu is open |
| ↵ / Esc | Confirm / cancel a dialog | A dialog or sheet is open; in warnings, the harmless button is the one that keeps your work |
| Esc | Closes the enlarged preview | The enlarged preview is open |

## Library and playback

| Keys | Function | Context |
| --- | --- | --- |
| ⌘↵ | Applies the selected wallpaper | Main window; not in an editor |
| ⇧⌘P | Pauses or resumes wallpapers | Main window; needs an active wallpaper; not in an editor |
| ⌘O | Imports wallpapers | Not in an editor, and not while the library is being restored |
| ⌘N | Creates a new wallpaper in the editor | Main window |
| ← → ↑ ↓ | Moves the selection between wallpaper cards; the preview follows | The wallpaper grid has focus |
| ↵ | Renames the selected wallpaper | The wallpaper grid has focus |
| ⌫ or ⌦ | Removes the selected wallpaper from the library, like **Remove Wallpaper from Library** in its context menu | The wallpaper grid has focus; your original files stay |
| ⌫ or ⌦ | Opens the confirmation to delete the selected playlist | The selected playlist in the sidebar has focus; its wallpapers stay in the library |
| ⌫ or ⌦ | Removes the marked wallpaper from the playlist | The marked entry has focus in the playlist order; the wallpaper stays in the library and other playlists |
| Esc | Cancels a card that is being dragged to a new position | During the drag |

There are no shortcuts for **Stop** and for **Revert to Saved**; use the buttons and menus. See [Organize](GUIDE.md#organize) and [Apply, pause, stop](GUIDE.md#apply-pause-stop).

## Wallpaper editor

The editor has its own window. Some shortcuts depend on which part of it has focus.

| Keys | Function | Context |
| --- | --- | --- |
| ⌘S | Saves | Active editor |
| ⇧⌘S | Saves under a new name (**Save As**) | Active editor |
| ⌘Z / ⇧⌘Z | Undo / redo | Active editor; in a text field, the field's own undo comes first |
| ⌘V | Pastes an image as a new layer | Outside text and number fields |
| ↵ / Esc | Finishes or cancels drawing | With the pen active, ⌫ or ⌘Z removes the last point |
| ↵ / Tab / Esc | Starts a new line / moves to the next control / leaves the field | While typing in the text field of a [text layer](TEXT.md#add-a-text-layer) |
| ⌘D | Duplicates the selected layer | Not while typing in a text field |
| Tab / ⇧Tab | Moves to the next or previous control: layer list, eye symbol of the selected layer, buttons below the list, canvas and its tools, inspector, preview | With keyboard navigation turned off in the macOS keyboard settings, Tab stops only at the list, the canvas and the number fields |
| ↵ | Renames the selected layer | The layer list has focus; ↵ or leaving the field accepts, Esc cancels |
| ⌥↑ / ⌥↓ | Moves the selected layer forward or backward | The layer list has focus |
| ⌫ or ⌦ | Deletes the selected layer | The layer list has focus |
| ⌘+ / ⌘- | Zooms the canvas in or out | The canvas has focus, or via the menu |
| ⌘0 | Fits the whole canvas into the window | As for ⌘+ and ⌘- |
| ⌘1 | Shows the canvas at actual size | As for ⌘+ and ⌘- |
| Space + drag | Pans the canvas | The canvas has focus; Space typed into a text field is not affected |
| Esc | Cancels a running brush stroke, move, resize or rotation | During the drag |
| ⌫ or ⌦ | Removes the selected anchor of a Bézier path if enough points remain | An anchor of the path is selected; Esc cancels a drag of it |
| ← → ↑ ↓ | Changes the value by one step (← ↓ lower, → ↑ higher) | A slider has focus |
| ← → | Steps back or forward one frame | The expanded Live Preview is active and paused. At the start you can only step forward. |

### Keys held during a mouse action

| Keys | Function | Context |
| --- | --- | --- |
| ⌥ held | Erases instead of painting | When starting a brush stroke of a Slime layer |
| ⇧ held | Resizes freely instead of keeping the proportions | While dragging a corner handle of a Slime Puddle |
| ⌘ held | Suspends magnetic snapping while you drag | While dragging; also when you press or release ⌘ with the mouse resting |

Details are in [Slime](SLIME.md), [Music Notes](MUSIC-NOTES.md) and, for snapping, in the [editor guide](EDITOR.md#magnetic-snapping).

## Manual and search

| Keys | Function | Context |
| --- | --- | --- |
| ⌘[ or ⌘← | Back in the navigation history | Manual window |
| ⌘] or ⌘→ | Forward in the navigation history | Manual window |
| ⌘F | Moves focus to the search field | Manual window |
| ↓ / ↑ | Selects the next or previous result | The search field has focus and there are results |
| ↵ | Opens the selected result, or the first one if none is selected | The search field has focus |
| Esc | Ends the search and leaves the search field | The search field has focus |
| ⌘W | Closes the manual | Manual window |

The manual has two sidebars, one for chapters and one for the headings of the open chapter. Both can be hidden; the search works either way.

Type the square brackets as in a text while you hold ⌘; on a German Mac keyboard that is ⌘⌥5 and ⌘⌥6. In the search field, ⌘← and ⌘→ move the insertion point. A click outside the search field and the results leaves the field and keeps the search.

## The manual shortcut on other keyboard layouts

On a German keyboard, press ⌘⇧ß (⌘?) to open the manual. For other keyboard layouts, refer to the shortcut displayed in the Help menu.

macOS also provides its own standard shortcuts, such as ⌘C and ⌘V in text fields, ⌘H or ⌘M for windows, and the Full Keyboard Access functions. They are not listed here, because they belong to macOS and not to Wupsy.
