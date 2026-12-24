# Temporary editor files

The editor stages draft files and resource generations in one folder per process,
`wupsy-work-UUID` in the user temporary directory
([ownership and cleanup](WSS-RESOURCE-CLEANUP.md#temporary-working-folders-of-the-editor-r4)). It detects missing or altered resources and preserves the saved scene. The separate
[automatic editor drafts](EDITOR-DRAFTS.md) keep their own copies elsewhere. They
do not use, search for or clean up the files described here.

## Lifecycle

| Resource | Location | Only temporary |
| --- | --- | --- |
| Imported or replaced images, painted masks (PNG) | one private `wupsy-editor-XXXXXX` directory per generation | until the first save copies it into the project |
| Vector fields and Flow regions | the same | until saved; states held only for Undo or Redo stay temporary |
| Draft of a new, never saved wallpaper | a `.wupsy-draft-UUID` directory with `scene.wss.json` and assets | until the first save |
| Resources of saved projects | managed library | no |
| Files a save removed from a project, [kept for Undo](WSS-RESOURCE-CLEANUP.md#securing-files-for-undo) | the same as generations | until the editor closes or a save after Undo puts them back |

- Staged generations are immutable, hold no open descriptor and are checked by
  identity and fingerprint on every read
  ([staging files](FLOW-RESOURCE-LIFETIME.md#staging-files-and-descriptors)). A
  draft owner keeps two directory descriptors open while the draft exists.
- The document, Undo and Redo actions and running operations own the generations
  they need ([owners and release](FLOW-RESOURCE-LIFETIME.md#owners-and-release)).
  Image and mask generations stay until the editor closes.
- Save copies new generations into the project first and replaces the manifest
  last. The staging file stays the preferred read source afterwards.
- Save As and the first save of a draft write their own project copy, reading
  from staging.
- Closing the editor and regular Quit remove the owned files and discard
  unpublished drafts. Separate editors share no staging.
- Quit then removes the folder of the process. After a crash the next start removes
  it, only with proof of ownership and never while its process runs. Directories of
  versions before 0.11.1 have no such proof and stay.

## Consequences of a lost file

All losses were provoked artificially in an isolated copy of the sources with
synthetic data. They show the consequences, not that macOS causes them.

| Lost | Result | Way out within the session |
| --- | --- | --- |
| Current, unsaved mask | Save, Save As, the next stroke and preview fail | undo to before it, or delete the affected effect, then save |
| State held only by Undo | the current state saves; undoing into the lost state fails | redo returns to a usable state |
| State held only by Redo | the current state saves; redoing into the lost state fails | undo returns to a usable state |
| All generations of several strokes | only the original state can be saved | none for the later changes |
| Staging of an already saved mask | later changes cannot be saved although the project copy is intact | none; reopening discards the later changes |
| A file during Save, before it was copied | Save fails, the manifest is unchanged; an unreferenced asset can remain in the project until the next successful save | as above for the lost state |
| A file after copying, before the manifest is replaced | Save succeeds | not needed |
| Staging or draft files of a new wallpaper | the first save fails; with lost draft files cleanup fails too and the directory remains until the next start | none, the draft is lost |
| Files of one of two open editors | the other editor saves normally | not affected |

Existing tests also cover a missing or replaced staging directory, replaced or
modified files, symbolic links and a FIFO; cleanup does not follow links.

Messages: preview and brush explain that a temporary work file is missing or
changed. Save reports that the project could not be validated, with an English
technical detail. Save As and the first save of a draft name no cause or a
misleading one, and none of the messages names a way out. Improving them belongs
to work order 30.

## Messages for lost and unusable files

Work order 30 changed only the presentation. Detection, limits, save order and
the lifetime of the files are as before; nothing is replaced or restored.

The staging errors `missing` and `changed` and the resource exhaustion error map to
one typed fault. It reaches Save, Save As and the first save as its own error
case, so a lost work file is no longer reported as a failed validation, an invalid
copy or an external change. Real destination errors keep their former messages.

| Operation | Statement about the saved state | Way out |
| --- | --- | --- |
| Save | the last saved version is unchanged; newer changes were not saved | Undo or Redo to a state whose files exist, or remove the affected layer, effect or mask (loses steps or content, not guaranteed); reopening returns to the last saved version |
| Save As | no copy was created, the original is unchanged, the changes stay in the editor | same; no advice to choose another folder |
| First save | not saved yet, no saved version exists | same; no reference to a last saved version or to reopening |
| Draft files lost | nothing saved, files cannot be restored | create the wallpaper again |
| Other editor operations | nothing was changed | same as Save |

The text names a missing file separately from a changed, replaced or unreadable
one and claims no cause for the loss. Mask strokes, Flow direction commits and
Undo-dependent operations use the same wording. The wording says "image, mask or
vector data" because the fault carries no resource name.

Budget texts: the 512 MiB staging budget names what it counts (images, masks and
direction fields of the current state and of Undo/Redo steps) and says that
removing a layer or mask does not free it; the way out is saving, closing and
reopening. The 128 MiB budget names Flow direction fields and regions and the data
held by editing steps. Both are session budgets; they are not Rain mask limits,
which keep their own message (32 MiB).

Disabled add-effect entries: a visible caption below the effect header and an
accessibility hint name the real cause (layer limit of 32, scene limit of 256
passes, selection is no image layer). The tooltip of a disabled control is not
relied on. The caption disappears with the cause.

Refused additions (order 30c/30d): the message under the layer list belongs to the one
refused attempt of the "+" menu (Cursor Trail, Starfield, Music Notes, Slime, Slime Puddle,
Storm, Rain). It is removed once the same attempt would be accepted: after each change of
the document the same candidate and validation as the add command run, without installing
anything, creating a resource or touching Undo. A change that does not relieve the cause
leaves it, another message is never removed, and Undo or Redo never revives a removed one.
The Rain sliders do the same for a refused change. Not covered on purpose: Fog and the
image effects Clouds and Flow create staged resources and are refused by the session budgets
(128/512 MiB), which Undo history keeps occupied, so their message stays. Ripple cannot be
refused after the add menu is enabled; its limits show as the disabled-entry caption.

Order 30e: a layer named "Lightning" in a test scene was a stored layer name in
synthetic test data. A stored name is shown as given; only unnamed layers show the
catalog name. All eleven effect names match in menu and list in both languages. No
product change, no migration. Order 30b (mask session) was a wrong attribution and was
reverted in full.

Known limits of the wording: the Save As and first-save validation texts of
destination problems still speak of the original wallpaper for a first save.
The messages of Fog, Clouds and Flow stay until the next successful addition; the
budgets of 128 and 512 MiB still count what Undo and Redo hold; nothing is restored
automatically. The tests cover model and logic only, with no automated GUI check. The add menu and its
explanation of disabled entries were checked manually with VoiceOver for 0.9.1; the missing
automatic announcement of the reason on each disabled entry is an accepted
VoiceOver limitation. `EditorResourceMessagesTests` checks the message and model
behavior separately.

## Cleanup by macOS

macOS may clean the user temporary directory. Cleanup behavior and timing can
vary by version. Editor sessions must treat loss of a draft or staging resource
as recoverable through the normal error handling, without overwriting the last
saved scene.

## Remaining risk

A session that holds new resources or an unpublished draft for more than three
days without a restart of the Mac can lose them if the age mode runs. Manual
deletion and third-party cleaning tools can remove the files at any time. In all
cases the loss is detected; the saved scene is not replaced silently.

## Deferred hardening options

Not scheduled for any version.

| Option | Protects | Cost and new risk |
| --- | --- | --- |
| B1: move the work area out of the system temporary directory (for example to Application Support) | staging and drafts against temporary-directory cleanup | medium: ownership, lock and cleanup exist since R4; backup exclusion and interaction with library backup unchecked |
| C: fall back to reading the editor's own saved project copy, only if it is provably the same generation (identity and fingerprint) | already saved generations, whatever removed the staging file | small to medium: a second read path inside the integrity check; no help for unsaved states or drafts; never substitute another generation |
| D1: set the access time into the future once when creating staging and draft files | against the age mode as read above, up to about 33 days | small: relies on undocumented behavior; crash leftovers can live longer without a restart; no help against deletion by other means |

A cache directory is unsuitable, since apps must not rely on cache files. Keeping
descriptors permanently open or holding a full second copy of the editor data is
not proposed.
