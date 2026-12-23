# Automatic editor drafts

Safety copies of unsaved editor changes, to be offered after an unexpected end of Wupsy.
Not a second save: the original wallpaper is never changed.

**State:** format, storage and writer exist (section E2). Nothing in the app uses them
yet, so Wupsy creates no drafts and restores none. Not to be confused with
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
- The resource list must match the scene exactly. All resources together are limited to 512 MiB,
  like a project copy.
- **Frozen for all later versions:** the file name and the text up to the version number. A later
  version is reported as such and kept. Every later Wupsy version must read version 1.

## Backup

1. Same content as the stored draft: write nothing, not even a time.
2. Clone or copy new resources to a temporary name, compare them with their known SHA-256,
   flush, rename. Files already present are only checked for identity, size and time.
3. Write `draft.json` to a temporary name, `F_BARRIERFSYNC`, atomic rename. This is the commit.
4. After another barrier, remove files the new state does not need.

Before step 3 completes, the previous draft stays valid with all its files. There is no history.
After a failure the next regular attempt waits 10, 20, 40 … at most 300 seconds.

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
- Clones exist only within one APFS volume. Elsewhere each resource is copied once.
- A clone keeps the storage of a deleted source occupied until the draft is removed.
- If a resource no longer has its known content, the backup fails and the previous draft stays.

`EditorDraftTests` and `EditorDraftProcessTests` cover the contract.

## Open sections

| Section | Content |
| --- | --- |
| E3 | Editor connection with the rhythm of D2. Check whether a project can grow beyond the 512 MiB limit of a draft through normal saving. Measure the actual write load during continuous editing, a longer idle period, frame pacing and memory. |
| E4 | Lifetime: save, Save As, discard, quit, maintenance, update. Back up again at once after a cancelled quit, in particular when discarding on a completely full volume had to delete the draft. |
| E5 | Recovery, including the two editors of D4 |
| E6 | Window, menu entry, marking in the editor, texts in German and English |
| E7 | Real logout and restart, practical check of the consequences of a hard power-off of a VM, update, macOS 26 and 15, user guides |

Each section needs its own approval. Drafts must not ship before E7.
