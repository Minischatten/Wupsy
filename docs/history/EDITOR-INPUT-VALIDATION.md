# Editor input validation: development history

> Historical record, moved from PROJECT.md. The current behavior is described in
> the [editor guide](../anleitungen/EDITOR.md#rejected-input), the implementation rules in
> [architecture](../ARCHITECTURE.md#numeric-editing).

General editor fix after Phase 3.4.1, based on ecb07d8. It is not part of the
Slime phase, and Phase 4 is unchanged. Complete: on 2026-11-29 the project maintainer
had manually tested every version, including mouse delete and duplicate,
accepted the whole fix and released it for the development branch.

## Test history

Test history (targeted local runs, in order of the versions):

| Version | Result |
|---|---|
| Closing and reverting | 506 tests, no failure |
| Alert sound and saving | 687 tests, 1 widget timeout |
| Consistent handling | 930 tests, 925 passed, 4 skipped, 1 widget timeout |
| Complete lock | 901 tests, 6 skipped, no failure |
| Mouse delete and duplicate | 129 tests, no failure |

## Cause, corrections and rework

Cause. Every numeric editor field is a `WSSParameterTextField`. Its
`textShouldEndEditing` refuses to resign while the draft is invalid, so
`makeFirstResponder(nil)` and therefore `WSSEditorDocument.finishEditing()`
return false. Window close and Revert to Saved used that result as a hard
precondition and did nothing. Quit and the restore-from-backup editor close
shared the same precondition. A draft over an unchanged model also left Revert
disabled, because only the model counted as a change.

Correction, in the shared path. Validation rules, the red hint and the refusal
to save are unchanged.

- Closing with a rejected draft (close button, Cmd+W, quit, restore) shows one
  warning with Cancel and Close Without Saving. Return and Escape cancel.
  Cancel keeps the draft, the hint, the focus and all other changes. The dialog
  for valid unsaved changes is unchanged.
- Revert to Saved discards the focused draft and then restores the saved
  version as one undoable step. It had no confirmation and none was added. It is
  now also enabled while only a draft exists.
- A rejected document is not interaction locked while its warning is open,
  because disabling the field would end the draft.
- The restore-from-backup close now commits valid drafts before it locks the
  editors. Previously a lock could swallow such a commit.

Rework after the first manual acceptance. Closing and Revert to Saved worked,
but still sounded the macOS alert, and Save As wrote a copy.

- Alert sound, cause: `NSTextField.textShouldEndEditing` calls `NSBeep` whenever
  the delegate refuses. The first correction still asked the rejected field to
  resign (close, revert) or removed it with its draft (Close Without Saving).
  Saving and discarding now validate with `finishInputInteractions()`, which
  commits through the field's coordinator and never asks a rejected field to
  resign. A draft is dropped before its window or document closes.
- Save As, cause: the Slime, fog and music notes inspectors are disabled while a
  save or a sheet is active. Disabling ended the field editor without validation,
  so the later check passed and the copy held the last valid values. Both save
  actions now check before the name request and before any lock or write, and a
  field with an active draft is no longer disabled. The same loss could drop a
  valid unconfirmed value from the copy.
- Save and Save As stay enabled and show "Cannot Save" with an OK button for a
  rejected draft. Save is now also enabled while only a draft exists.

Tests: `WSSEditorInvalidInputTests` uses the real editor window, field editor,
alert sheets and close paths, with fields of the image, ripple, Starfield, fog,
Slime, music notes and rain inspectors. It checks that no file or library entry
changes, and counts refused resignations, which are what AppKit makes audible.
The sound itself is not covered by an automated test. A one-off run under lldb
with a breakpoint on `NSBeep` recorded no call for close, Cancel, Close Without
Saving, Revert, Save and Save As; the previous code hit it for each close and
revert path. Audible acceptance is manual. Editor, draft, Save As, maintenance,
localization and authoring suites ran with the change.

Analysis of the remaining actions (before the third change). Every alert came
from the same refusal to resign. Most actions were blocked and kept the draft.
Defects found:

- Collapsing the ripple "Advanced settings" removed the field, dropped the
  rejected draft and lifted the refusal to save.
- A refused click on another layer or effect moved the list highlight while the
  inspector kept the old one.
- Adding or replacing an image opened the file panel and then failed with a
  message about a changed target layer.

The seven alerts found in 200 tests of 20 candidate suites were expected:
`WSSEditorInputFocusTests` (three, deliberate focus refusals) and
`LibraryCollectionResponderTests` (four, keys without a receiver). Other test
suites were not examined for sounds. That examination is closed.

Decisions of the project maintainer: implement all four recommendations. Keep the
standard alert for Tab and for clicking another input field. Keep playback,
frame stepping, preview size, scrolling and window and interface size working.
Report unclear cases instead of defining new behaviour.

Correction:

- `finishEditing()` validates first and never asks a rejected field to resign, so
  every blocked document action is quiet and keeps the focus. A refusal
  publishes, which brings list, picker and toggle displays back to the model.
- The editor window checks the input on mouse down over the layer list and the
  canvas, which would otherwise take the focus before any validation.
- `WSSInputDisclosureGroup` stays open while one of its fields holds a rejected
  draft. Use it for every collapsible section with numeric fields.
- The Slime mode, timing and spawn region pickers remove fields and are now
  refused as well. Other choices that remove fields were already guarded.
- Image and mask actions check before any file panel or resource operation and
  show "Action Not Possible".

Tests: `WSSEditorInvalidInputTests` additionally covers the blocked actions, the
list highlight, the disclosure section through accessibility, the Slime pickers,
image and mask actions and ordinary text editing. A run of the new tests under
lldb recorded a single `NSBeep` call, the one a test provokes on purpose. Mouse
clicks on the disclosure triangle and audible behaviour are manual checks.

Complete lock, decision of the project maintainer: the controls that still changed the
document (sliders, color wells and pickers, switches, further menus and brush
activation) are refused as well.

- One check, `permitsDocumentChange()`, guards the three places that write the
  model (`mutate`, parameter changes, fog drift) before an undo step is
  registered, and the activation of the mask and direction brushes. A refusal is
  quiet, shows the hint of an unconfirmed draft, keeps the focus and publishes so
  that controls show the model again.
- The check commits nothing, so the correction itself passes. A value that is in
  range but refused by the model stays rejected until it is edited.
- Brush diameter and opacity are tool settings and stay adjustable.

Tests: a sweep operates every slider, switch, menu, radio button, button and
color well of every inspector through accessibility with a rejected draft, and
checks model, selection, undo, displayed values, focus and the refusal to save.
A second test repeats a change after the correction. The directly affected
editor and authoring suites ran: 901 tests, 6 opt-in skips, no failure. Dragging
sliders with the mouse and the native color panel are manual checks.

`WidgetWindowLifecycleTests.testSessionResignDiscardsRestorationAndMaintenanceShutdownStaysWriteFree`
timed out waiting for a window miniaturize notification in two larger runs
during this fix. Its suite passed all eight tests when repeated alone both
times. It was not investigated.

Open cases (not changed):

- Cmd+D in a text field sounds the alert with valid and invalid input alike.
  Cmd+D and document delete commands stay inactive during text editing.
- Numeric fields have no text undo; Cmd+Z is the document command.
- A never saved wallpaper has no saved version, so Revert to Saved and Save As
  stay unavailable.

Mouse delete and duplicate. The trash button and the layer context menu were disabled while any text field had
the focus, also with valid input. Both are explicit mouse actions and now use
`performFromControl`: a valid value is committed first (its own undo step), then
the action runs, so a duplicate carries the new value. An invalid value refuses
the action quietly as before. Keyboard commands are unchanged: Cmd+D and the
delete keys stay with text editing, as does Edit > Delete. Tests use the real
trash button, the real context menu, undo and redo, an effect deletion and the
keyboard commands. Editor groups for editing, effects, structure, duplication,
focus, presentation and invalid input ran: 129 tests, no failure.

Known limitation: a name typed into the Starfield or Storm name field and not yet
confirmed is not applied by these actions; it takes effect only through its own
confirmation. This was concluded from the code and has not been verified in
practice.
