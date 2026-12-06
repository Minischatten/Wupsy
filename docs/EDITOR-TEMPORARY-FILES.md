# Temporary editor files

What the editor keeps in the user's temporary directory, what happens when such a
file disappears, and what is known about macOS removing it. Investigated for work
order 27 on base commit `49fd5bf` (macOS 27.2.1, 2026-12-05); no product code
changed.

## Decision

Wupsy 0.9.1 keeps the existing implementation. No follow-up order exists.

- The descriptor fix of 0.9.0 remains effective.
- Missing or manipulated work files are reliably detected.
- In the loss probes the last successfully saved scene stayed intact.
- No age-based loss during a running editor session has been observed.
- The cleanup rule that the smallest safeguard would rely on is not publicly
  guaranteed by macOS.

A user's habit of shutting the Mac down daily lowers their own risk, but Wupsy
does not require or assume it.

Reopen the investigation if users report lost temporary editor files.

## Lifecycle

| Resource | Location | Only temporary |
| --- | --- | --- |
| Imported or replaced images, painted masks (PNG) | one private `wupsy-editor-XXXXXX` directory per generation | until the first save copies it into the project |
| Vector fields and Flow regions | the same | until saved; states held only for Undo or Redo stay temporary |
| Draft of a new, never saved wallpaper | a `.wupsy-draft-UUID` directory with `scene.wss.json` and assets | until the first save |
| Resources of saved projects | managed library | no |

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
- After a crash the files stay. Wupsy neither searches for nor removes staging or
  draft directories of earlier runs.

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
| A file during Save, before it was copied | Save fails, the manifest is unchanged; an unreferenced asset can remain in the project | as above for the lost state |
| A file after copying, before the manifest is replaced | Save succeeds | not needed |
| Staging or draft files of a new wallpaper | the first save fails; with lost draft files cleanup fails too and the directory remains | none, the draft is lost |
| Files of one of two open editors | the other editor saves normally | not affected |

Existing tests also cover a missing or replaced staging directory, replaced or
modified files, symbolic links and a FIFO; cleanup does not follow links.

Messages: preview and brush explain that a temporary work file is missing or
changed. Save reports that the project could not be validated, with an English
technical detail. Save As and the first save of a draft name no cause or a
misleading one, and none of the messages names a way out. Improving them belongs
to work order 30.

## Cleanup by macOS

The statements below differ in their basis. **Documented** ones come from the
public macOS manual pages. **Read from the system** ones were taken from the
configuration and program code of one installed system (macOS 27.2.1), and some
are further **derived** from that code; neither is guaranteed macOS behavior, both
can change with any update and were not examined on macOS 14, 15 or 26.
**Measured** ones are observations on the same system.

- Documented (`man 3 confstr`): files in the user temporary directory may be
  removed if they have not been accessed for 3 days. See also
  [Apple Developer Forums, thread 71382](https://developer.apple.com/forums/thread/71382).
- Documented (`man 5 launchd.plist`): a missed calendar time is caught up after
  sleep. The page promises nothing for a Mac that was switched off.
- Read from the system: at machine start `launchd` runs `dirhelper -machineBoot`.
  This path empties the user temporary directory regardless of file age. The
  directory contents observed after one regular start agree with it.
- Read from the system: `dirhelper` also has a daily calendar time (03:35) with a
  limit of 3 days. In this age mode a regular file is removed only if both its
  creation and its access time are older; directories stay.
- Derived from the code and `launchd` behavior, not observed: the age mode runs
  only when `dirhelper` is newly started without a waiting request. A process
  still running at the calendar time performs no cleanup. How often the age mode
  actually runs is unknown.
- Measured: reading a file does not keep its access time current on APFS once the
  access time is newer than the modification time.

## Remaining risk

A session that holds new resources or an unpublished draft for more than three
days without a restart of the Mac can lose them if the age mode runs. Manual
deletion and third-party cleaning tools can remove the files at any time. In all
cases the loss is detected; the saved scene is not replaced silently.

## Descriptor regression results

On `49fd5bf`, unoptimized build, soft limit 256:

- `WSSEditorDescriptorTests`: 8 of 8 passed.
- Open descriptors over 563 mask generations: 11 before, during and after
  closing, peak 17.
- 600 held generations of all kinds: 7 descriptors before and after.

## Deferred hardening options

Not scheduled for any version.

| Option | Protects | Cost and new risk |
| --- | --- | --- |
| B1: own managed work area outside the system temporary directory (for example under Application Support) | staging and drafts against temporary-directory cleanup | large: own cleanup of orphaned sessions with proven ownership (never by name alone), an additional held lock descriptor, backup exclusion, interaction with library backup unchecked |
| C: fall back to reading the editor's own saved project copy, only if it is provably the same generation (identity and fingerprint) | already saved generations, whatever removed the staging file | small to medium: a second read path inside the integrity check; no help for unsaved states or drafts; never substitute another generation |
| D1: set the access time into the future once when creating staging and draft files | against the age mode as read above, up to about 33 days | small: relies on undocumented behavior; crash leftovers can live longer without a restart; no help against deletion by other means |

A cache directory is unsuitable, since apps must not rely on cache files. Keeping
descriptors permanently open or holding a full second copy of the editor data is
not proposed.

## Limits of verification

- The age mode was never observed running, and no editor session was left open
  over several days.
- Sleep, low disk space, missing permissions, replacement of the whole temporary
  directory and third-party cleaners were not tried.
- Memory use was not measured again; no complete test suite and no CI run.
- Start probe (2026-12-06): synthetic test files with differing creation and
  access times, including one with a future access time and an empty
  subdirectory, were placed in the temporary directory on 2026-12-05. After the
  next regular machine start the whole test directory was gone, and no entry of
  the temporary directory was older than that start. This agrees with the start
  path described above, which ignores file age. It says nothing about the age
  mode.
