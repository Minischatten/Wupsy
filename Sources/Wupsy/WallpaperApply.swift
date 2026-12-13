import Foundation

/// Acceptance is a lifecycle handoff, not a first-frame or continuing-health guarantee.
enum WallpaperApplyOutcome {
    case accepted
    case failed(Error)
    /// Replaced by another request, explicitly stopped, cancelled by its caller
    /// or, for a change its owner repeats, by a temporary interruption.
    case superseded
}

@MainActor final class WallpaperApplyRequest {
    private var result: WallpaperApplyOutcome?
    private var waiters: [CheckedContinuation<WallpaperApplyOutcome, Never>] = []
    var cancel: (() -> Void)?
    /// A pause, a lost display or a changed display configuration ended this
    /// change. It was not replaced, stopped or found to be broken, so a playlist
    /// repeats it later.
    private(set) var interrupted = false
    /// A change that is not an explicit Apply waits for a display instead of failing.
    var waitsForDisplay = false
    /// Only a restored manual pause needs a first picture without playback.
    var restoresFrozenDesktop = false
    /// An explicit Apply stays pending through temporary interruptions. Other
    /// changes end as interrupted and are issued again by their owner.
    var keepsThroughInterruption = false

    func markInterrupted() { if result == nil { interrupted = true } }

    var outcome: WallpaperApplyOutcome {
        get async {
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    if let result {
                        continuation.resume(returning: result)
                    } else {
                        waiters.append(continuation)
                    }
                }
            } onCancel: {
                Task { @MainActor in self.cancel?() }
            }
        }
    }

    func finish(_ outcome: WallpaperApplyOutcome) {
        guard result == nil else { return }
        result = outcome
        cancel = nil
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume(returning: outcome) }
    }
}

/// Distinguishes user intent from automation and startup without changing acceptance.
enum WallpaperApplySource {
    case manual, playlistActivation, automatic, restoration

    var clearsManualPause: Bool { self == .manual || self == .playlistActivation }
}
enum WallpaperPlaybackCommand {
    case manualApply, stop, shutdown
    case remove(UUID)
}
