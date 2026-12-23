# Automatic editor drafts

Safety copies of unsaved editor changes, to be offered after an unexpected end of Wupsy.
Not a second save: the original wallpaper is never changed.

**State:** format, storage and writer (E2) and the connection to the editor (E3) exist. The app
does not switch them on: `WSSEditorCoordinator` backs up only with a `makeDraftWriter`, which
`App.swift` does not pass. Wupsy therefore creates no drafts and restores none. Not to be confused with
`WSSDraftOwner`, the temporary workspace of a wallpaper that was never saved.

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
- `scene` is the canonical [scene format](../WSS-SCENE-FORMAT.md), at most 2 MiB.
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

## Discarding and cleaning up

- Discarding renames `draft.json` to `discarded` in one step and flushes with `F_FULLFSYNC`. It
  can be taken back if a quit is cancelled; the current state is then backed up again at once.
- A completely full APFS volume refuses the rename (`ENOSPC`) but still deletes. Then `draft.json`
  is deleted instead, so that a discarded draft never reappears.
- Cleanup handles only folders whose lock is free. It deletes folders without a `draft.json`, and
  unused files of valid drafts. Damaged drafts and later formats stay until discarded.
- The lock ends with the process, however it ends, and also separates two running Wupsy processes.

## Guarantees and limits

- **Process end at any point:** the previous or the new state is complete. Tested by ending real
  processes at every writing step and at random times.
- **Power loss:** not tested. The order of writing is designed for it, but `F_BARRIERFSYNC` does not
  wait for permanent storage, so the latest backups may be missing. No further promise is made
  before the practical check in E7.
- Clones exist only within one APFS volume. Elsewhere, for example with a home folder on HFS+ or
  on another volume than the temporary folder, each affected resource is copied once.
- If space runs out during a copy despite the check, the previous draft stays and the new files go.
  A process that ends at that moment leaves them until the next cleanup.
- A clone keeps the storage of a deleted source occupied until the draft is removed.
- A draft above 512 MiB can be saved into its unchanged original, but not through Save As or a
  first save. The requirements for E5 below cover this.
- If a resource no longer has its known content, the backup fails and the previous draft stays.

`EditorDraftTests` and `EditorDraftProcessTests` cover the contract.

## Requirements for E5

For a restored draft above 512 MiB whose original was changed, replaced or is missing, the
existing WSS import is the intended way to save it for the first time:

- Restoring alone never adds anything to the library. Publication needs an explicit save.
- The general project size limits stay as they are.
- The original is neither changed nor overwritten.
- Resources are cloned where possible, otherwise copied in blocks. Large files are not held in
  memory together.
- The draft is removed only after the publication succeeded and the editor took it over.

## Open sections

| Section | Content |
| --- | --- |
| E4 | Lifetime: save, Save As, discard, quit, maintenance, update. The last backup before quitting may have to copy large files on volumes without clones: account for its duration. Back up again at once after a cancelled quit, in particular when discarding on a completely full volume had to delete the draft. |
| E5 | Recovery, including the two editors of D4 and the [requirements above](#requirements-for-e5). Run the cleanup of files left behind when Wupsy starts. |
| E6 | Window, menu entry, marking in the editor, texts in German and English |
| E7 | Real logout and restart, practical check of the consequences of a hard power-off of a VM, visual check of the live preview during backups in the visible app, update, macOS 26 and 15, user guides |

Each section needs its own approval. Drafts must not ship before E7.
