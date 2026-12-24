# Cleanup of unused resources and orphaned folders

Contract for removing files Wupsy no longer needs. Section R2 (files of saved wallpapers) is
implemented; R3 to R5 each need a separate order. The sections are mandatory before 0.11.1.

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
- Empty subfolders stay. So do `.wss-asset-…` and `.wss-save-…` files of a process that ended during a
  save; they belong to R3.
- A secured file is a temporary file. If macOS removes it while an editor stays open for days, Undo to
  it fails like for other [staged files](EDITOR-TEMPORARY-FILES.md#remaining-risk).

## Remaining sections

| Section | Content |
| --- | --- |
| R3 | Orphaned import folders, copies and removals. A `.remove-…` folder can hold the only copy of a wallpaper that is still listed. It must be moved back and never simply deleted. |
| R4 | One working folder per process for all editor files, with an owner file and a lock held for the life of the process. Older folders without an owner file are left to macOS. |
| R5 | Integration, user guides in both languages, complete test suite once. The VM matrix and CI belong to the release preparation. |

## Observation: replaced library picture

If the first save of a new scene replaces a picture of the library, the folder of that picture stays under
`Wallpapers/Media` without a library entry. `testReplaceRetainsIdentityLatestOrderAndBothOriginalFiles`
expects this explicitly. It is unchanged by R2; a change needs its own decision.

## Tests

`WSSResourceCleanupTests` and `WSSResourceCleanupProcessTests`. `WUPSY_CLEANUP_TEST_ROOT` runs the first
class on another volume; the path must contain `cleanup-test`.
