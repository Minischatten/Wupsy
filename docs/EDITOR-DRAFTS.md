# Automatic editor drafts

Safety copies of unsaved editor changes, to be offered after an unexpected end of Wupsy.
Not a second save: the original wallpaper is never changed.

**State:** complete, released with 0.11.1. The user guides describe it in
[English](anleitungen/EDITOR.md#automatic-drafts) and [German](anleitungen/EDITOR.de.md#automatische-entwürfe).
Not to be confused with `WSSDraftOwner`, the temporary workspace of a wallpaper that was never saved.

## Decisions

Approved on 2026-12-23.

| No. | Decision |
| --- | --- |
| D1 | A draft is complete and self-contained, including every resource. File clones first, full copies only where clones are impossible. |
| D2 | Back up 2 seconds after the last relevant change, during continuous editing at least every 10 seconds. |
| D3 | A new wallpaper is backed up only after its first actual change. |
| D4 | If the original was changed or replaced meanwhile, an explicit restore opens both states in separate editors: the current original, and the draft as an independent, unsaved, clearly marked wallpaper. No merging, no automatic overwriting. If the original is missing, only the draft opens. |
| D5 | The recovery window appears once by itself after a draft is found, afterwards through the Wupsy menu. |
| D6 | Always active, no setting. |
| D7 | No deletion because of age. |
| D8 | The drafts folder is excluded from Time Machine. |
| D9 | Running gestures, unfinished pen paths and other states that are not in the scene model yet are not backed up. |

## Storage

```text
<Application Support>/Wupsy/EditorDrafts/
  <draft UUID>/
    lock              empty, held with flock by the open editor
    draft.json        the only valid entry
    assets/<SHA-256>  one immutable file per content
    discarded         former draft.json of a deliberately discarded draft
    restoring         empty; a restore started and no editor has taken the draft over yet
    tmp-<UUID>        unfinished file, here or in assets
```

- The identifier belongs to the draft, not to the wallpaper or the editor session.
- Resource files are named by their content. The scene's own paths are data only and never
  become file names inside a draft.
- Folders are private to the user (0700). Links are never followed.
- Unknown files are never deleted; a folder that holds one stays. `.DS_Store` counts as known.

## Format version 1

One line of valid JSON with fixed field order:

```text
{"format":"wupsy-editor-draft","version":1,"sha256":"…","sceneBytes":N,"scene":{…},"info":{…}}
```

- The digest covers every byte after the `sha256` field. It is checked before anything is
  parsed and does not depend on re-encoding.
- `scene` is the canonical [scene format](formats/WSS-SCENE-FORMAT.md), at most 2 MiB.
- `info` holds the title, the base, the resource list, the time of the last change of content
  and the Wupsy version. Unknown fields are refused.
- The base is either a library wallpaper (identifier, fingerprint of its scene file, one digest
  over its resources) or a never saved wallpaper (its document identifier, optionally the
  library image it may replace). This is enough to tell an original that is unchanged, changed
  or replaced, or missing (D4), and to recognize a first save that had already completed.
- The resource list must match the scene exactly.
- **Size:** at most 128 MiB per file, for direction fields and flow regions the smaller limits of
  their formats. There is no limit for all files together, so that every wallpaper that can be edited
  can be backed up. The limits of import, regular save and Save As are separate and unchanged.
- **Frozen for all later versions:** the file name and the text up to the version number. A later
  version is reported as such and kept. Every later Wupsy version must read version 1.

## Backup

1. Same content as the stored draft: write nothing, not even a time. Otherwise check before the
   first write that every new source is available and that necessary copies fit (see below).
2. Clone or copy new resources to a temporary name, compare them with their known SHA-256,
   flush, rename. Files already present are only checked for identity, size and time.
3. Write `draft.json` to a temporary name, `F_BARRIERFSYNC`, atomic rename. This is the commit.
4. After another barrier, remove files the new state does not need.

Before step 3 completes, the previous draft stays valid with all its files. There is no history.
After a failure the next regular attempt waits 10, 20, 40 … at most 300 seconds.

**Free space:** clones are always preferred and need no reserve. Files that cannot be cloned are
copied only if all of them fit and 1 GiB (`EditorDraftSpace.reserve`) stays free. This is checked
before the first write and again before each copy. All editors of the process share the
announced amounts, so they do not count on the same space. Only space that is actually free
counts, not what macOS could still clear.

**After a failed backup** the writer removes the files it added in this attempt, except those the
valid draft needs. It never touches foreign files or other drafts. If `draft.json` is not
certainly the previous one, the files stay until the next successful backup. A lasting shortage
fails in the check, so repeated attempts write nothing. A source found with other content is not
copied again until it changes.

## Editor connection

`EditorDraftAutosave` belongs to one editor session of `WSSEditorCoordinator` and owns one writer,
so each open editor has its own draft. The first save of a new wallpaper changes the session
and wallpaper identifiers inside the same editor and keeps this owner.

- **Trigger:** the document's single publication point (`$snapshot`). Only a new scene revision,
  editing session or saved original counts. Selections, playback and running gestures do not.
- **Rhythm (D2):** one one-shot wake-up at a time, no repeating timer. Later changes do not move
  it; if it comes too early, it waits for the rest. Without a pending change there is no wake-up.
- **State:** taken on the main thread from the scene model when a backup is due. Files are read
  and written in the background. One backup at a time; changes made meanwhile follow with the next.
- **Files:** a backup holds the staged resources it reads, and only until it returns. Published
  resources are read from the project folder.
- **Nothing to protect:** when the scene equals its saved state again (Undo, Revert, save) or a
  new wallpaper is back at its first state, the draft is removed in the same rhythm.
- **Failures:** tried again after the writer's delay, also without a further change. A state that
  can never be stored (limit, invalid state) waits for the next change instead. The previous
  draft stays in both cases.
- The document is only observed: no lock, no publication, no Undo registration.

`EditorDraftAutosaveTests` covers this with a manual clock.

## Lifetime

Keeping a draft is the normal case. Closing or releasing a document is no reason to remove one.
Only these three are:

| Reason | Moment |
| --- | --- |
| Saved | The editor has adopted the saved state: after Save, a first save, or Save As once the window shows the copy. A finished write alone is not enough. |
| Discarded | "Don't Save" as a final answer: when closing an editor, quitting, or before a restore of the library. |
| Nothing to protect | The scene equals its saved state and no save is running. |

- **Saving:** a save starts a backup at once, so the state being saved is in the draft before the
  library changes. A failed or cancelled save leaves the draft alone. Changes made during a save
  get a draft based on the new original as soon as the save is adopted. While a save runs, a scene
  equal to the old original is still backed up, because that original is about to change.
- **Discarding:** a running backup is cancelled (copies stop at the next 1 MiB block), then the
  discard is recorded durably, and only then the window closes or the next question appears. A
  process that ends while another editor's question is open therefore offers only the undecided one.
- **Cancelled quit or restore:** every editor that stays open takes its discard back and is backed
  up at once. An editor whose own close is still being decided is left alone.
- **Outdated work:** all work of an editor runs in order, and nothing is written after its removal,
  except for later changes.
- **Closed without a decision:** the draft stays, and a last backup is started.

**Quitting** starts a backup of all editors first of all and does not wait for it: at a logout macOS
allows only a moment ([measured](#logout-restart-and-power-loss)), and a regular quit ends only after every
changed editor was saved or discarded.
If the process ends during this backup, the previous valid draft stays. The continuous backup is
the actual protection. Recording a discard is waited for at most 2 seconds per editor, the
removals before the end at most 2 seconds together (`EditorDraftClock.longestWait`). If a volume does
not answer in time, Wupsy quits anyway; a discarded draft could then be offered once more.

**Updates:** the answers given while an update is prepared are not final and record nothing; the
backups go on. The answers become final when Wupsy actually quits for the installation. If the
update is withdrawn or the installer is lost, the drafts stay or come back.

**Library backup and restore:** backups never contain drafts, and a restore does not touch the drafts
folder. Before a restore, answers are final as for a quit.

**Status:** `EditorDraftAutosave.status` feeds the [interface](#interface). `draft` is `none`, `outdated` or
`current` and is read from the files, not assumed. `error` holds the last failure until a backup
succeeds. `none` together with an error means unsaved changes have no protection, for example when
a discard on a full volume had to delete the draft and no new one fits.

`EditorDraftLifetimeTests` covers the transitions with the real coordinator, including the update
coordinator; `EditorDraftLifetimeProcessTests` ends real processes at each of them.

## Recovery

`EditorDraftRecovery` finds, judges and hands out drafts and never opens an editor.
`WSSEditorCoordinator.restoreDraft` opens them. `EditorDraftOffers` holds the states and actions for the [interface](#interface).

**Overview:** reads `draft.json` and the original's scene file, but no large resource: for those only
presence and size count. The one exception is a draft whose scene equals the saved one; it is compared
completely before it is hidden as already saved. An unreadable library is an error and never looks like
a missing original.

| Draft | In the overview |
| --- | --- |
| Never saved | ready, no original |
| Original unchanged, changed or replaced, missing | ready, with that state |
| Equal to the saved wallpaper | hidden, removed by the cleanup |
| Discarded or incomplete | hidden, removed by the cleanup |
| Damaged, later format | shown as such, kept, cannot be restored |
| Open in an editor or another process | in use; the interface hides those of its own editors |

**Restoring** needs an explicit request. The draft is locked, every byte is checked, and the original is
compared completely, so the final decision can differ from the overview.

- **Unchanged original:** its editor opens with the draft as unsaved changes. Undo starts empty; Revert
  leads to the original. If the original is open without changes, its editor is replaced; if it has
  changes, the restore is refused until they are decided.
- **Changed or replaced (D4):** the current original opens in one editor, the draft as an independent
  wallpaper in a second. If the original cannot be opened, only the draft opens and the result says why.
- **Missing or never saved:** the draft opens as an unsaved wallpaper.
- `WSSEditorDocument.restoration` marks a restored editor until its next save, also in `openEditors`.
- Resources are cloned, otherwise copied in blocks with the reserve above. Session resources get new
  names, because a save never accepts an existing file as its own.

**Lifetime:** the editor's writer takes over the same draft folder under the same lock, so there is no
second draft and no gap. Until the editor is open, every failure leaves draft, library and original as
they were. A restored wallpaper outside the library counts as unsaved even without a further change. From
then on the rules of [Lifetime](#lifetime) apply. `restoring` only tells the next start that an attempt
was cut off.

**First save above 512 MiB:** only for restored drafts, the state is put together in a temporary folder and
goes through the WSS import. The import accepts the files only if scene and all resources equal the
editor's state, and only then enters the library. All other limits are unchanged. This way only adds a
wallpaper: a draft of a library image above 512 MiB is not offered as its replacement.

**Known limits**

- After the first backup of an independent draft its former original is no longer recorded. After another
  crash only the draft opens, not the original beside it.
- A draft of Save As that is cut off between publication and removal is offered once more.
- An original that is in the library but whose scene file cannot be read counts as missing.
- A process that ends while copying leaves temporary folders (`.wupsy-draft-…`), which are never taken for a
  wallpaper and [go at the next start](WSS-RESOURCE-CLEANUP.md#temporary-working-folders-of-the-editor-r4).
  An unfinished import or first save is [taken back at the next start](WSS-RESOURCE-CLEANUP.md);
  the draft stays.

`EditorDraftRecoveryTests` covers this with the real coordinator; `EditorDraftRecoveryProcessTests` ends real
processes at every step of a restore and of the first save.

## Discarding and cleaning up

- Discarding renames `draft.json` to `discarded` in one step and flushes with `F_FULLFSYNC`. It
  can be taken back if a quit is cancelled; the current state is then backed up again at once.
- A completely full APFS volume refuses the rename (`ENOSPC`) but still deletes. Then `draft.json`
  is deleted instead, so that a discarded draft never reappears.
- Cleanup handles only folders whose lock is free. It deletes folders without a `draft.json`, and
  unused files of valid drafts. Damaged drafts and later formats stay until discarded.
- A new folder can be cleaned up by another process before it is locked. `create` then tries again
  with a new folder, at most eight times. macOS rarely reports `EINVAL` at that moment; it counts
  as removed only if the folder is proven to be gone, otherwise it stays a storage error.
- The lock ends with the process, however it ends, and also separates two running Wupsy processes.

## Guarantees and limits

- **Process end at any point:** the previous or the new state is complete. Tested by ending real
  processes at every writing step and at random times.
- **Power loss:** a hard power-off of a VM kept the previous or the new state complete at every point
  tested ([check](#logout-restart-and-power-loss)). A real power failure of a Mac is not tested.
  `F_BARRIERFSYNC` orders the writes but does not wait for permanent storage, so the latest backups may be
  missing. Do not promise more.
- Clones exist only within one APFS volume. Elsewhere, for example with a home folder on HFS+ or
  on another volume than the temporary folder, each affected resource is copied once.
- If space runs out during a copy despite the check, the previous draft stays and the new files go.
  A process that ends at that moment leaves them until the next cleanup.
- A clone keeps the storage of a deleted source occupied until the draft is removed.
- A draft above 512 MiB can be saved into its unchanged original and, once restored, for the first
  time as a new wallpaper, but not through Save As.
- If a resource no longer has its known content, the backup fails and the previous draft stays.

`EditorDraftTests` and `EditorDraftProcessTests` cover the contract.

## Logout, restart and power loss

Checked in E7 with isolated copies of the app in VMs, eight situations each.

- **Logout and restart:** macOS sends Wupsy an ordinary quit request, although it has no Dock icon, but only
  after it has committed to the logout, and does not wait for a delayed answer. An open question does not hold
  it up. The continuous backup is the protection. Before that, a small test app without a Dock icon under macOS
  26.7.4 was ended 1.7 seconds after the request. Wupsy stays an app without a Dock icon, so switching the
  activation policy is not an option ([windows and activation](ARCHITECTURE.md#windows-and-activation)).
- **No earlier signal worth using:** `NSWorkspace.willPowerOffNotification` arrives within milliseconds of the
  quit request. The distributed `com.apple.logoutInitiated` came 0.15 to 0.4 seconds earlier, but it is
  undocumented. The backup at the quit request was finished in time in the checks, so there is no additional
  trigger.
- **During an open question** macOS sends no second quit request. The drafts written before stay.
- **Hard power-off of a VM:** the guest loses its memory at once. A resource that had just been deleted was
  back afterwards, as expected without a flush, and the next cleanup removed it. This does not show what
  the drive cache of a physical Mac does.

## Interface

Drafts are on in every regular run and off in benchmark runs. There is no setting (D6). `App.swift` creates
the writer, the recovery and `EditorDraftPresentation`; `WupsyStartup` finishes an interrupted library
restore before that. No editor opens a wallpaper before `EditorDraftOffers.start` has finished.

**Overview** (`EditorDraftWindow`, "Unsaved Drafts"):

- It appears by itself once per draft and is then reached through the Wupsy menu. A draft counts as offered
  only when the window was really on the screen (`wasShown`). A restored draft that is interrupted again is
  offered again.
- By itself it uses `Arrival.visible`: in front, without activating Wupsy, without the keyboard, reported to
  accessibility as an ordinary window. Only the menu activates Wupsy.
- The result of an update installation, a running update and any dialog come first. The overview waits
  (`UpdateInstallPresentation.hasPriority`, `canOpenWindow`).
- The menu item is always there. Its number counts drafts that need a decision: restorable, damaged and from
  a newer version. A draft in use or not readable now neither counts nor opens the window.
- One row per draft, with its own buttons. Restore exists only for restorable drafts, Discard not for drafts
  in use or unreadable. Failures appear in the row, not in another window.
- Keyboard: arrows move between rows, Return restores, Delete asks, Escape means Later. Discarding is
  always confirmed, and Cancel is the default. The list is one scroll view: a `ViewThatFits` with two
  variants shares one focus between them and loses it.

**Opening a wallpaper** with a restorable draft asks: restore, open the saved original, cancel. The original
leaves the draft alone. An editor that is already open is only brought forward. A failed restore leads to the
overview.

**Editor:** the window subtitle, its accessibility title and the menu entry name a restored draft until the
next save. Below the layer list stands the draft status (`EditorDraftStatusContent`). A failure says what is
missing, why, and that Wupsy tries again; it also appears in the subtitle and is announced once, not at each
attempt. Without unsaved changes a failure is not shown. "Up to date" is only said for a current draft
without an error.

**Wording:** "save" always means the regular save. A draft is kept, updated or restored, never "saved".

`EditorDraftPresentationTests` covers this section. Check window order and VoiceOver on screen after changes.

## Open sections

The development sections E1 to E7 are done and accepted, as is the
[safe cleanup of unused resources](WSS-RESOURCE-CLEANUP.md).

macOS 14 has no practical check: there is no test system for it.
