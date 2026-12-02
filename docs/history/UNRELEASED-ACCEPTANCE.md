# Acceptance records after 0.8.0

Historical record of acceptances that are not documented elsewhere. Current rules
are in the technical contracts; open work is in the
[project guide](../../PROJECT.md#release-plan).

- Correction of the file descriptor exhaustion in editor generations: found while
  painting a real wallpaper on the candidate `1848738`, where no further mask
  stroke was applied. Manual acceptance of the corrected release app on
  2026-12-02 after longer work on that wallpaper with painting, erasing, Undo and
  Redo; the error did not recur and `lsof` showed no temporary editor files held
  open. Cause, affected asset kinds, measurements, regression results and the
  remaining limitation are in the
  [release record](../releases/0.9.0-RECORD.md#correction-file-descriptors-of-editor-generations).
- Release preparation for 0.9.0 (version and build number, release text and
  record, README files, Slime guides): manual acceptance of the release app and
  approval of both README files on 2026-12-02.
- Diagnosis label `sceneShader`, custom widget WebView safeguard (analysis finding
  B2), VM source synchronization, plain Starfield help texts and the format
  corrections in the Slime refraction files: manual acceptance of app and texts on
  2026-12-02. The synchronization was verified against the real VM copy
  (macOS 26.6.2): all 736 files matched by checksum and no leftovers were found.
  Nothing was built or tested in the VM. A key that WebKit accepts but ignores
  remains undetectable ([widgets](../../WIDGETS.md)).
- Window activation (no Dock icon while editing, Open Editors, Command-W): manual
  acceptance on 2026-12-01. Spaces, Mission Control and App Exposé: manual
  acceptance on 2026-12-02; a one-time return to the previous Space was not
  reproducible and stays unexplained.
- Editor magnetic snapping: manual acceptance on 2026-12-02, including
  thresholds and guide design.
- Editor layer list order, including the Option-arrow correction: accepted.
  Native alert dialogs keep their leading-aligned titles (decided).
- Editor resource limit messages: accepted.
- Slime: steps up to 5.5 and the final measurement 4.6 accepted; phase 6 accepted
  on 2026-12-01. German and English user guides editorially accepted.
- Compiler warning cleanup: accepted on 2026-12-01, confirmed with Swift 6.4.2
  and 6.3.3.
- DMG layout tools (ds-store 1.3.4, mac-alias 2.2.4): local DMG build, technical
  verification and manual visual check passed on 2026-12-01.
