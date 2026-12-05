import Foundation

/// One preparation of the video file a wallpaper needs. The look-ahead of a
/// playlist starts it before its entry is due; the due change then takes the same
/// job over, so one file is never prepared twice side by side.
@MainActor final class VideoCopyJob {
    let item: Wallpaper
    let profile: QualityProfile
    /// Ends with the file or an error, after the temporary folder is removed.
    let task: Task<URL, Error>
    /// The finished file of a look-ahead, which the cache keeps until it is used.
    var url: URL?
    /// How long anyone waits for a cancelled export to end. One that never ends
    /// is left behind; a preparation a day later removes its temporary folder.
    private let limit: Duration
    private let release: () -> Void

    init(
        item: Wallpaper, profile: QualityProfile, limit: Duration,
        release: @escaping () -> Void, task: Task<URL, Error>
    ) {
        self.item = item
        self.profile = profile
        self.limit = limit
        self.release = release
        self.task = task
    }

    /// Whether this job delivers the file for `item` in `profile`.
    func matches(_ item: Wallpaper, _ profile: QualityProfile) -> Bool {
        self.item.id == item.id && self.item.path == item.path && self.profile == profile
            && !task.isCancelled
    }

    func cancel() {
        guard !task.isCancelled else { return }
        task.cancel()
        Task {
            await ended()
            release()
        }
    }

    /// Returns when the job has ended, at the latest after the limit. The wait is
    /// not shortened by a cancellation of the caller.
    func ended() async {
        let (stream, sink) = AsyncStream<Void>.makeStream()
        let task = task
        let limit = limit
        Task {
            _ = await task.result
            sink.finish()
        }
        let timeout = Task {
            do { try await Task.sleep(for: limit) } catch { return }
            sink.finish()
        }
        await Task { for await _ in stream {} }.value
        timeout.cancel()
    }

    /// The file for a change that waits for it. Cancelling the caller cancels the
    /// job and returns once it has ended or the limit has passed.
    func value() async throws -> URL {
        let (stream, sink) = AsyncStream<Result<URL, Error>>.makeStream()
        let task = task
        Task {
            sink.yield(await task.result)
            sink.finish()
        }
        for await result in stream {
            try Task.checkCancellation()
            return try result.get()
        }
        cancel()
        await ended()
        throw CancellationError()
    }
}
