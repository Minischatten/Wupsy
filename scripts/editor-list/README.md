# Editor list selection regression

Use an unlocked Apple silicon Mac with Xcode, Python 3, Metal and a visible desktop area of at least 1997 × 900 points. Run from the repository root, with Wupsy closed. Leave the test windows alone until they close.

```sh
python3 scripts/editor-list/check.py
python3 scripts/editor-list/check.py --extended
```

The default run opens two synthetic scenes with independent and linked paths in German at 150%. The extended run adds a taller window, a prior inspector change, a second target, English at 150% and 100%, and German at 125%. Use `--source /path/to/checkout` for another compatible source tree.

The runner builds a temporary ad hoc signed Release bundle in the temporary folder of the user with the selected SDK. Its own fixed bundle ID `com.wirdschonsoftware.wupsy.listtest` and disposable homes separate it from normal settings and library data. Every start resets the settings of this ID. Because runs share them, a second run at the same time is refused. At the end, [check_data.py](../check_data.py) removes everything the run left. If the runner itself was killed, the next start names the record for `check_data.py finish`. The launch hook, initial scale and synthetic fixtures exist only in the copy. No input events are generated.

The initial frame is significant. The coordinator opens at 1997 × 666 points before the content size is set. The test visits overlapping viewports to measure intermediate rows. It selects a visible row through AppKit and observes changes without scrolling again. Inspect BEFORE, SYNC, AFTER, origins and heights in the output. Check stderr for NSTableView warnings. A successful process exits with zero. FAIL identifies a violated invariant. Setup, build and timeout failures also exit nonzero and do not establish a regression.
