# Cleanup of unused resources and orphaned folders

Contract for removing files Wupsy no longer needs. Sections R2 (files of saved wallpapers), R3
(interrupted imports, first saves and removals), R4 (temporary working folders of the editor) and R5
(integration) are implemented, accepted and released with 0.11.1.

## Approved decisions

Approved on 2026-12-24 with the R1 analysis:

1. Older unused files with an exact Wupsy name go at the next successful save of their wallpaper.
   Files with any other name stay.
2. Older `.import-…` folders without an owner file go only if structure and user match **and** they are
   proven to be older than the last system start.
3. R3 also covers interrupted copies (`.wss-saveas-…`) and interrupted removals (`.remove-…`).
4. The working folders of the editor stay in the temporary directory of the user.
5. A file that cannot be secured for Undo stays until the editor closes. Secured files have a limit of
   their own, 512 MiB per editor session. Undo history is never shortened for a cleanup.

## Rules for every section

- Ownership is never inferred from a name, an age or a process number alone. In doubt the file stays.
- Unknown and foreign files stay. Links are never followed.
- No cleanup of the whole library, no scans while idle.
- A failed cleanup never turns a completed operation into a failed one.

## Files of saved wallpapers (R2)

Code: `WSSResourceCleanup`, `WSSProjectLock`, `ManagedWallpaperStore.commitWSSManifest`.

### Securing files for Undo

Files added in an editor session already exist as [staged generations](FLOW-RESOURCE-LIFETIME.md). A file
the wallpaper had when it was opened exists only in its folder, and Undo entries hold only its name. So
before a regular save, the editor secures every file the new scene no longer uses
(`WSSRetainedResources`):

- It clones the file into its temporary work area, removes inherited protection flags from the clone
  only, and checks size and SHA-256. Without clone support, on another volume or above the limit nothing
  is copied, and the original stays for now.
- The clone keeps the original path, also in subfolders. It lives until the editor closes and does not
  count toward the import, vector or draft limits.
- Undo followed by a save puts the file back under its old name.
- Never blocks or fails the save.

### After the commit

The commit is still the atomic replacement of `scene.wss.json`. Only then, under the same library mutation
as the save:

1. The project folder is flushed completely, so that the new manifest is on the drive first.
2. The exclusive project lock is requested without waiting. Without it, everything stays.
3. Library entry, folder identity and the manifest just written are checked again.
4. Candidates are the files the previous manifest named and the new one does not. Each must be a regular
   file of the same user with one hard link, with the recorded inode and content, and must not be the
   same file as any file in use. The comparison uses the file, not the spelling of its name.
5. In addition, `assets` is listed once for older files named exactly
   `editor-<lowercase UUID>.<png|jpg|wssvf|wssregion>`. User, link count and use are checked the same way,
   and the content must match the extension. Files the session may still need are left out.

What had to stay is tried again at the next save, and once after the editor has closed and Undo has
ended. That last attempt requires the manifest this editor saved last, and
leaves files the unsaved scene still uses, because its [draft](EDITOR-DRAFTS.md) can refer to them. After a crash the next successful save
removes files with a Wupsy name; others stay for good.

### Readers and other processes

`WSSProjectLock` is an advisory `flock` on the project folder. It writes nothing and ends with the
process. Playback preparation, thumbnails, size display, scene import and the backup analysis hold it shared from
reading the manifest to reading the last file. An open editor holds it for its whole session, so a second Wupsy
process never loses files. A reader waits at most two seconds for a running cleanup and then continues
without the lock.

Work inside the same process that captured a scene before the cleanup reads a removed file from the
session instead (`WSSRemovedResources`). Replacing the scene file changes the status
time of the old and of the new file while others read them; `WSSAssetIO.read` then reads the same
file again instead of reporting it as damaged.

### Limits

- Versions before 0.11.1 take no lock and must not run at the same time.
- On volumes without locks nothing is removed.
- Empty subfolders stay.
- A secured file is a temporary file. If macOS removes it while an editor stays open for days, Undo to
  it fails like for other [staged files](EDITOR-TEMPORARY-FILES.md#remaining-risk).

## Interrupted imports, first saves and removals (R3)

Code: `WallpaperOperation` (record), `WallpaperOperationRecovery` (start), `ManagedWallpaperStore`,
`WSSSaveAsStaging`, `WSSTemporaryFile`.

### Record

Every import, first save, Save As and removal of a managed wallpaper starts with a hidden folder:
`Wallpapers/.import-<UUID>`, `Wallpapers/.remove-<UUID>` or `Wallpapers/WSS/.wss-saveas-<UUID>`.

| Entry | Content |
| --- | --- |
| `operation.lock` | Empty. Its `flock` belongs to the running operation and ends with the process. |
| `operation.json` | Format, version, kind, own identifier and folder identity, wallpaper identifier, target such as `Media/Name`, and the identity of the content as soon as it is known. |
| `payload` | The unfinished copy, or the wallpaper that is being removed. |
| `discard` | A former `payload` or published folder that is decided to be deleted. |

An identity is inode and creation date; both must also be on one volume. The device number is not
recorded, because it changes between mounts. The record is replaced atomically and ordered before
everything that follows it.

- **Copy** (import, first save, Save As, replaced picture): record, copy into `payload`, flush, record target
  and content (folder identity and a digest of names, inodes, sizes and dates of all files), move to the target,
  library entry, flush library, remove record.
- **Removal:** record with the identity of the folder, move it to `payload`, library change, flush library,
  rename to `discard`, delete, remove record.

After a normal failure the running process cleans up itself. A published folder whose entry could not be
written is taken back, for Save As too. If anything stays uncertain, the record stays for the next start.
After the library entry, a failed cleanup never fails the operation.

### At the start

A committed library restore restarts Wupsy, and every other result of a restore ends it. So the start is
also the moment after a restore. There is no timer and no run while idle.

1. **Before the library is loaded** (`restoreRemovals`): only `.remove-…` folders. A wallpaper that is still
   listed returns to its place.
2. **In the background** (`cleanUp`), once: everything else.

Without a leftover, step 1 lists one folder and step 2 two, plus the folders of the listed scenes for
temporary files. With a leftover, both hold the library mutation and the lock of the restore
transaction, and do nothing while a restore journal is open. The library is read after the lock of the
record was obtained, so that its operation can no longer change it.

| Found | Library | Result |
| --- | --- | --- |
| Lock taken | any | Stays, the operation is running. |
| Lock only, or nothing copied yet | not needed, or without the wallpaper | Record goes. |
| Copy or published folder | wallpaper listed at the target | Wallpaper stays, record goes. |
| Copy or published folder | not listed | Copy goes. The published folder goes if identity and digest match. |
| Removal | listed, place free | Folder returns. Never replaces anything. |
| Removal | listed, place occupied | Stays. |
| Removal | not listed | Library is flushed, deletion is finished. |
| Unreadable or missing library, contradictory entries, damaged, copied or later record, foreign entries, changed content | any | Stays unchanged. |

Repeated and interrupted runs are safe: `discard` is only ever created by one rename, and only after the
decision. `.DS_Store` counts as no change. Deleting never follows a link and never enters another volume.

### Leftovers of earlier versions

- `.import-<UUID>` with nothing but `payload`, of the same user, with mode 0700 and created at least one hour
  before the last system start: goes. An empty record folder is treated the same way.
- `.remove-<UUID>` with the wallpaper itself in it: returns if exactly one entry misses its folder and exactly
  one such folder contains the entry file, for scenes also every referenced file. Otherwise it stays.
- `.wss-saveas-<UUID>` without a record and complete folders without an entry: stay.

### Temporary files of a regular save

`.wss-asset-<UUID>` and `.wss-save-<UUID>.tmp` get an extended attribute with their own name and inode,
and a lock until they are published. The start removes them only if both match, the lock is free and the
project is listed. Publication under the final name makes the mark invalid; it is then removed. Files
without a mark stay.

### Limits

- Versions before 0.11.1 leave no record and must not run at the same time.
- A process that ends between creating a record folder and its lock, or right before removing the folder,
  leaves an empty folder until the start after the next system restart.
- While `payload` is still being filled, everything in it counts as part of the copy.
- Wallpapers moved to another Mac or volume have new identities. Their leftovers stay.
- On a full volume everything waits for the first start with free space. Until then a wallpaper whose
  removal was interrupted can appear as missing. Its entry, its playlists and its files are kept.
- If a removed wallpaper contains files protected in Finder, their deletion fails and is tried again at every
  start.

## Temporary working folders of the editor (R4)

Code: `EditorWorkArea` (folder of the process), `EditorWorkAreaRecovery` (start). What the files are and
what happens if one is lost is in [temporary editor files](EDITOR-TEMPORARY-FILES.md).

### One folder per process

All editors of a process stage in `wupsy-work-<UUID>` in the user temporary directory, mode 0700. It is
created with the first staged file, so a start without an editor creates nothing.

| Entry | Content |
| --- | --- |
| `owner.json` | First line: format `wupsy-editor-work`, version 1, the UUID of the folder name, inode and creation date of the folder. Its `flock` is taken when it is created and held until the process ends. |
| `wupsy-editor-XXXXXX` | One resource generation, one file named `asset.<png\|jpg\|wssvf\|wssregion>`. |
| `.wupsy-draft-<UUID>` | The project of a wallpaper that was never saved. |

File names in such a project are not fixed. So each one is appended to `owner.json` as a line of its own
before the file is created. The files themselves carry no mark, because saving clones some of them into the library.

The process number, the name and the age are never used. If something removes or replaces the folder or its
proof while Wupsy runs, the next staged file goes into a new folder. The process keeps the lock of the old one.

A regular quit removes the folder, if nothing in it is in use any more. A cancelled quit changes nothing.

### At the start

Once, in the background, after the cleanup of the library. Only names of exactly this form are considered.

| Found | Result |
| --- | --- |
| Lock taken | Stays, its process runs. This includes the own folder. |
| Proof missing, damaged, of a later version, linked, or written for another folder | Stays unchanged. |
| Link in the place of the folder, other owner, writable for others, other volume | Stays unchanged. |
| Valid proof, lock free | Known files go, then their folders, then the proof, then the folder. |
| Foreign file, link, or a file with a second hard link in it | Stays with its folders and the proof; everything else goes. Tried again at every start. |
| Missing rights, errors | The rest stays with the proof. Tried again at every start. |

The lock is held for the whole cleanup, so two starts never work on the same folder. The proof goes last, so
an interrupted cleanup continues at the next start.

### Limits

- Folders of earlier versions (`wupsy-editor-…` and `.wupsy-draft-…` directly in the temporary directory)
  have no proof and stay. macOS was observed to remove them at a restart, which is no guarantee.
- A process that ends within the moment of creating the folder leaves it without a complete proof, and one
  that ends between removing the proof and the folder leaves it empty. Both stay for macOS.
- If macOS removes `owner.json` of a running process by age, the rest of that folder stays after its end.
- A file that someone put in the exact place of a file of Wupsy, as a regular file of the same user, cannot
  be told apart.

### Tests

Test processes never stage in the temporary directory of the user, see
[contributing](../CONTRIBUTING.md#temporary-files-of-tests).

## The sections together

- A start first finishes a restore and returns interrupted removals, then loads the library. The two other
  cleanups follow in the background. None of them reads or changes the folder of the
  [automatic drafts](EDITOR-DRAFTS.md), so a draft can be restored after any combination of them.
- A save that ends after its commit is complete. If its draft is then restored as a new wallpaper, the unused
  files of the original stay until its own next save.
- While a wallpaper is open in another process, a save leaves its unused files in place.
- The locks protect files between processes, not the library list. As before, two processes that change
  `library.json` at the same time can lose an entry of the other one. Its folder then stays without an entry
  ([open idea](FUTURE-IDEAS.md#library-changes-by-several-wupsy-processes)).

The VM matrix and CI belong to the release preparation.

## Observation: replaced library picture

If the first save of a new scene replaces a picture of the library, the folder of that picture stays under
`Wallpapers/Media` without a library entry. `testReplaceRetainsIdentityLatestOrderAndBothOriginalFiles`
expects this explicitly. It is unchanged by R2 to R4; a change needs its own decision.

## Tests

`WSSResourceCleanupTests` and `WSSResourceCleanupProcessTests`. `WUPSY_CLEANUP_TEST_ROOT` runs the first
class on another volume; the path must contain `cleanup-test`.

`WallpaperOperationRecoveryTests` (decisions) and `WallpaperOperationProcessTests` (processes ended with
SIGKILL at every step). `WUPSY_OPERATION_VOLUME` runs them on another volume, which also enables
`testFullVolume`. The test fills that volume, so the
[rule for tests that fill a volume](../CONTRIBUTING.md#tests-that-fill-a-volume) is binding.

`EditorWorkAreaTests` (decisions) and `EditorWorkAreaProcessTests` (several real processes, SIGKILL while
creating, using and removing a folder).

`ResourceCleanupIntegrationTests` (all sections together: editing, aborts, restored drafts, several processes,
backup, restore, playback).
