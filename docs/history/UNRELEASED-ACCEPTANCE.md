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

## 0.10.0 editor changes

- K1/K1a seeds: the [shared contract](../effects/COMMON.md#seeds-in-the-editor) covers
  editable and random seeds. An adjustable Fog seed was declined because the
  design benefit did not justify changes to the model, scene format and renderer.
  It is reconsidered only on concrete need. See the [K1a analysis](../analysis/Nebel-Seed-Analyse-K1a.md).

- K2 inspector group headers: the ripple Advanced settings header and the seven
  bubble group headers were checked. None had nested groups or header controls.
  Full-width click targets were accepted, including Space operation and VoiceOver
  announcing, opening and closing groups. The ripple header's slight visual change
  was accepted. The rule for new groups is in the [project guide](../../PROJECT.md#development-rules).
- K3 product compiler warnings: four known warnings were fixed. The Swift 6.4.2
  production Release build was warning-free and passed its manual function check.
  The Swift 6.3.3 check is tracked in the [release plan](../../PROJECT.md#release-plan).
- P1–P2e.2 path tools: path aids, depth editing, pen and path extension,
  whole-path transforms and JSON clipboard exchange were manually accepted.
  See the [editor contract](../effects/MUSIC-NOTES.md#pen-drawing-and-path-extension),
  [path-format specification](../formats/WSS-PATH-CLIPBOARD.md) and [P2e report](../analysis/Pfadwerkzeuge-P2e.md).
- K4 Music Notes layer limit: 16 layers, manually accepted with ten layers in use.
  Wupsy 0.9.1 and earlier reject more than eight. See the [contract](../effects/MUSIC-NOTES.md#layer-limit)
  and [K4 report](../analysis/Musiknoten-Ebenengrenze-K4.md).
- K5/K5a staff extensions: manually accepted. Start and end follow travel direction.
  On a reversed path, the last anchor is the start. Wupsy 0.9.1 and earlier
  reject scenes using the extension keys. See the [staff extension contract](../effects/MUSIC-NOTES.md#staff-extension-to-the-canvas-edge).
- K6 image paste: fully accepted after direct use with multiple transparent PhotoCraft
  objects in a complex wallpaper. See the [complete report](EDITOR-IMAGE-PASTE-K6.md).
