# Image readiness test after the picture resource limits

> Record of work order 24, completed and technically accepted on 2026-12-05; no
> manual app acceptance, since no product code changed. It is not a current rule.
> The rule for image diagnostics is in
> [architecture](../ARCHITECTURE.md#picture-resource-limits).

## Finding

`RendererReadinessTests.testImageDecodeFailureAndCancellationAreTerminal`
(introduced with `f573882`) expected `.imageDecode` for a `.png` file holding the
text `invalid image`. It passes on `72dfe3a` and fails since `2acfff4` (work order
17a), which put the header check in front of the decoder: the text is refused as
`.media(.undecodable)` and never reaches the decoder.

The application behaves correctly: its message names a picture that cannot be
decoded, possibly damaged or of an unsupported format, in both languages. The
test expectation was outdated and, with that data, the decoder failure was no
longer covered. No product code changed.

## Successor tests

| Test | Covers |
| --- | --- |
| `testImageRefusedByHeaderCheckIsTerminal` | refusal by the header check, `.media(.undecodable)`, terminal, no picture |
| `testImageDecodeFailureIsTerminal` | file passing all checks, `.imageDecode`, terminal, no picture |
| `testCancelledImageInitializationIsTerminal` | cancellation before decoding, valid and undecodable file |
| `testImageResultArrivingAfterCancellationIsIgnored` | finished decoder result delivered after the cancellation is ignored |
| `testImageTransitionPreparationKeepsBothFailureReasons` | both reasons from the transition preparation |
| `MediaResourceLimitTests.testUndecodablePicturesKeepTheRunningWallpaper` | refused apply keeps the running wallpaper and the file, for both reasons |

The undecodable picture is a synthetic 32,768 × 1 HEIC
(`UndecodablePictureTestSupport.swift`). Each use first asserts that the header and
integrity checks accept it and that the decoder returns no picture.

## Results

Targeted local run on macOS 27.2: `RendererReadinessTests`,
`MediaResourceLimitTests`, `RuntimeDiagnosticLocalizationTests`,
`ImportFailurePresentationTests`, `WallpaperApplyTests`,
`WallpaperTransitionTests`, `GIFPlaybackTests`, `ThumbnailCacheTests`,
`RunningMediaSettingsTests` and `PausedSettingsChangeTests`: 129 tests, no
failures. The readiness tests passed five more times. Temporary instrumentation
confirmed that the decoder finishes before the cancellation in the late result
test; with the cancellation guard temporarily removed, both cancellation tests
failed. No full test suite, no VM check, no CI.

## Remaining limitations

- The undecodable picture relies on ImageIO returning no scaled picture for this
  extreme shape. It is not a damaged file; no damaged sample was found that
  passes the header check and fails in the decoder. If another macOS version
  decodes it, the precondition fails visibly. The behavior depends on the ImageIO
  version. macOS 26 is a noted check before the final 0.9.1 CI run
  ([open check](../releases/0.9.1-CHECKLIST.md)); older macOS versions remain an
  unverified limit.
- A decoder failure during a transition apply shows the general playback error
  message, not the image decode text (existing behavior).
