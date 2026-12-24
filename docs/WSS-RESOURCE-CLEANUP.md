# Cleanup of unused resources and orphaned folders

Contract for removing files Wupsy no longer needs. Sections R2 (files of saved wallpapers) and R3
(interrupted imports, first saves and removals) are implemented and accepted; R4 and R5 follow. The
sections are mandatory before 0.11.1.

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
session instead (`WSSRemovedResources`).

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

## Remaining sections

| Section | Content |
| --- | --- |
| R4 | One working folder per process for all editor files, with an owner file and a lock held for the life of the process. Older folders without an owner file are left to macOS. |
| R5 | Integration, user guides in both languages, complete test suite once. The VM matrix and CI belong to the release preparation. |

## Observation: replaced library picture

If the first save of a new scene replaces a picture of the library, the folder of that picture stays under
`Wallpapers/Media` without a library entry. `testReplaceRetainsIdentityLatestOrderAndBothOriginalFiles`
expects this explicitly. It is unchanged by R2 and R3; a change needs its own decision.

## Tests

`WSSResourceCleanupTests` and `WSSResourceCleanupProcessTests`. `WUPSY_CLEANUP_TEST_ROOT` runs the first
class on another volume; the path must contain `cleanup-test`.

`WallpaperOperationRecoveryTests` (decisions) and `WallpaperOperationProcessTests` (processes ended with
SIGKILL at every step). `WUPSY_OPERATION_VOLUME` runs them on another volume, which also enables
`testFullVolume`. Use a small volume created for this purpose only, because the test fills it.
