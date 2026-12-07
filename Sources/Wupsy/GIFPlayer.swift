import AppKit
import Combine

struct GIFTimeline {
    let ends: [TimeInterval]
    let duration: TimeInterval
    init(delays: [TimeInterval]) {
        var total: TimeInterval = 0
        ends = delays.map {
            total += max(0.02, $0)
            return total
        }
        duration = total
    }
    func index(at time: TimeInterval) -> Int {
        guard duration > 0 else { return 0 }
        let position = max(0, time).truncatingRemainder(dividingBy: duration)
        var low = 0
        var high = ends.count
        while low < high {
            let mid = (low + high) / 2
            if ends[mid] <= position { low = mid + 1 } else { high = mid }
        }
        return min(low, max(0, ends.count - 1))
    }
    /// The frame shown at `time` and the time at which its display period ends.
    func frame(at time: TimeInterval) -> (index: Int, end: TimeInterval) {
        // A time computed from earlier delays may fall short of a boundary.
        let tolerance = 0.000_001
        let index = index(at: time + tolerance)
        guard duration > 0 else { return (index, time) }
        let position = (time + tolerance).truncatingRemainder(dividingBy: duration) - tolerance
        return (index, time + ends[index] - position)
    }
}

/// The clock and the one-shot timer of a `GIFPlayer`. Tests replace it to run
/// the player's real timing logic on a clock they control.
@MainActor protocol GIFScheduling {
    /// Seconds on a monotonic clock.
    var now: TimeInterval { get }
    /// Runs `action` on the main actor after `seconds`. Cancelling the result, or
    /// releasing it, cancels the timer.
    func schedule(after seconds: TimeInterval, _ action: @escaping @MainActor () -> Void)
        -> AnyCancellable
}

/// The system clock and a run loop timer with a small tolerance.
@MainActor struct GIFSystemScheduler: GIFScheduling {
    nonisolated init() {}
    var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    func schedule(after seconds: TimeInterval, _ action: @escaping @MainActor () -> Void)
        -> AnyCancellable
    {
        let timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in
            MainActor.assumeIsolated { action() }
        }
        timer.tolerance = 0.003
        return AnyCancellable { timer.invalidate() }
    }
}

/// Plays one GIF. Opening, decoding, scaling and colour conversion run on the
/// decoder's queue; the main thread only keeps the clock and hands finished
/// pictures to the view. At most one job is running and at most one frame is
/// prepared ahead of the shown one.
///
/// The next frame is planned from the shown one: at the end of its display
/// period, and not before the frame rate cap of the quality profile allows. A
/// GIF faster than the cap therefore leaves frames out and keeps its tempo. If
/// decoding is late, the planned frame is shown when it is ready and the clock
/// continues from there, so the animation runs evenly slower and nothing is
/// left out to catch up.
@MainActor final class GIFPlayer {
    private enum State { case opening, open, failed, stopped }
    private enum Purpose { case picture, next }

    /// Delays up to this are timer jitter; the schedule is kept.
    static let lateTolerance: TimeInterval = 0.01

    let view: NSImageView
    private var decoder: GIFDecoder?
    private var state = State.opening
    private var timeline: GIFTimeline?
    private let colorSpace: (@MainActor () -> CGColorSpace?)?
    private(set) var maxPixel: Int
    private(set) var minimumInterval: Double
    private let scheduler: any GIFScheduling
    private var timer: AnyCancellable?
    private var playing = false
    /// Clock value of timeline position zero while playing with a shown frame.
    private var origin: TimeInterval?
    private(set) var position: TimeInterval = 0
    private(set) var frameEnd: TimeInterval = 0
    private(set) var lastFrame = -1
    private var shownAt: TimeInterval = 0
    private var shownInterval: Double = 0
    private var shownFormat: GIFFrameFormat?
    private var shownImage: CGImage?
    private var prepared: (index: Int, format: GIFFrameFormat, image: CGImage?)?
    private var decoding = false

    var onFailure: ((RuntimeDiagnostic) -> Void)?
    /// Called after a planned frame has been handed to the view.
    var onFrame: ((Int) -> Void)?

    var isDecoding: Bool { decoding }
    var hasPreparedFrame: Bool { prepared != nil }
    var frameCount: Int { timeline?.ends.count ?? 0 }

    init(
        url: URL, size: CGSize, maxPixel: Int, fps: Int32,
        colorSpace: (@MainActor () -> CGColorSpace?)? = nil,
        decodeProbe: GIFDecoder.DecodeProbe? = nil,
        scheduler: any GIFScheduling = GIFSystemScheduler()
    ) {
        self.scheduler = scheduler
        self.maxPixel = maxPixel
        self.colorSpace = colorSpace
        minimumInterval = 1 / Double(fps)
        view = NSImageView(frame: NSRect(origin: .zero, size: size))
        view.imageScaling = .scaleProportionallyUpOrDown
        let decoder = GIFDecoder(probe: decodeProbe)
        self.decoder = decoder
        decoder.open(url) { [weak self] result in self?.opened(result) }
    }

    private func opened(_ result: Result<[Double], RuntimeDiagnostic>) {
        guard state == .opening else { return }
        switch result {
        case .success(let delays):
            timeline = GIFTimeline(delays: delays)
            state = .open
            pump()
        case .failure(let diagnostic):
            state = .failed
            onFailure?(diagnostic)
        }
    }

    /// Keeps the frame, position and remaining display time. A new picture size
    /// decodes the shown frame again; the old picture stays until it is ready.
    /// While paused nothing is decoded.
    func configure(maxPixel: Int, fps: Int32) {
        minimumInterval = 1 / Double(fps)
        self.maxPixel = maxPixel
        refresh()
    }

    /// The limit or the display colour space may have changed.
    func refresh() {
        guard state == .open else { return }
        if let prepared, !suits(prepared.image, prepared.format) { discardPrepared() }
        pump()
    }

    func play() {
        guard !playing, state != .stopped else { return }
        playing = true
        if lastFrame >= 0 { origin = scheduler.now - position }
        pump()
    }

    func pause() {
        guard state != .stopped else { return }
        if let origin {
            // A frame may be overdue. Keep the displayed frame until it can advance.
            position = min(scheduler.now - origin, frameEnd)
        }
        playing = false
        origin = nil
        discardPrepared()
        // A player without any picture still needs its first one.
        pump()
    }

    /// Ends playback at once. The returned task finishes when a decode that was
    /// still running has ended and the image source is released.
    @discardableResult func stop() -> Task<Void, Never> {
        state = .stopped
        playing = false
        origin = nil
        discardPrepared()
        position = 0
        frameEnd = 0
        lastFrame = -1
        shownFormat = nil
        shownImage = nil
        view.image = nil
        onFailure = nil
        onFrame = nil
        let closing = decoder?.close()
        decoder = nil
        return closing ?? Task {}
    }

    deinit {
        timer?.cancel()
        decoder?.close()
    }

    private var wantedFormat: GIFFrameFormat {
        GIFFrameFormat(
            maxPixel: maxPixel,
            colorSpace: colorSpace?() ?? view.window?.screen?.colorSpace?.cgColorSpace)
    }

    /// Whether decoding again for the current settings would give this picture.
    private func suits(_ image: CGImage?, _ format: GIFFrameFormat) -> Bool {
        let wanted = wantedFormat
        guard format.hasColorSpace(of: wanted) else { return false }
        guard let image else { return format.maxPixel == wanted.maxPixel }
        // The same rule as `ImageLoader.isSufficient`, for an undecorated image.
        if wanted.maxPixel == format.maxPixel { return true }
        let side = max(image.width, image.height)
        return side < format.maxPixel && wanted.maxPixel >= side
    }

    private var shownPictureSuits: Bool {
        guard let shownFormat else { return false }
        return suits(shownImage, shownFormat)
    }

    private var planned: (time: TimeInterval, index: Int, end: TimeInterval)? {
        guard let timeline, timeline.ends.count > 1, lastFrame >= 0 else { return nil }
        let time = max(frameEnd, shownAt + shownInterval)
        let frame = timeline.frame(at: time)
        return (time, frame.index, frame.end)
    }

    /// Submits the one job that is needed now, if any.
    private func pump() {
        guard state == .open else { return }
        if lastFrame < 0 {
            decode(0, for: .picture)
        } else if playing, !shownPictureSuits {
            discardPrepared()
            decode(lastFrame, for: .picture)
        } else if playing, let planned {
            if prepared == nil {
                if planned.index != lastFrame {
                    decode(planned.index, for: .next)
                    return
                }
                // A whole loop fits between two permitted frames.
                if let shownFormat { prepared = (lastFrame, shownFormat, nil) }
            }
            if timer == nil { deliver() }
        }
    }

    private func decode(_ index: Int, for purpose: Purpose) {
        guard !decoding, let decoder else { return }
        decoding = true
        let format = wantedFormat
        decoder.decode(index, format: format) { [weak self] image in
            self?.decoded(image, index: index, format: format, purpose: purpose)
        }
    }

    private func decoded(_ image: CGImage?, index: Int, format: GIFFrameFormat, purpose: Purpose) {
        decoding = false
        guard state == .open else { return }
        // A result for settings that are no longer current is dropped. A failed
        // decode is not repeated: the previous picture stays and playback goes on.
        guard image == nil || suits(image, format) else { return pump() }
        switch purpose {
        case .picture:
            if lastFrame < 0 {
                showFirst(image, format: format)
            } else if playing, index == lastFrame {
                shownFormat = format
                if let image { show(image) }
            }
        case .next:
            if playing, prepared == nil, planned?.index == index {
                prepared = (index, format, image)
            }
        }
        pump()
    }

    private func showFirst(_ image: CGImage?, format: GIFFrameFormat) {
        guard let timeline else { return }
        lastFrame = 0
        position = 0
        shownAt = 0
        frameEnd = timeline.ends[0]
        shownInterval = minimumInterval
        shownFormat = format
        if playing { origin = scheduler.now }
        if let image { show(image) }
        onFrame?(0)
    }

    /// Shows the prepared frame now or arms the timer for its planned time.
    private func deliver() {
        guard playing, let origin, let planned, let next = prepared, next.index == planned.index
        else { return }
        let wait = origin + planned.time - scheduler.now
        if wait > 0.0005 {
            timer = scheduler.schedule(after: wait) { [weak self] in
                self?.timer = nil
                self?.pump()
            }
            return
        }
        // Lost time is not made up: later frames keep their full duration.
        if -wait > Self.lateTolerance { self.origin = scheduler.now - planned.time }
        prepared = nil
        position = planned.time
        shownAt = planned.time
        frameEnd = planned.end
        shownInterval = minimumInterval
        lastFrame = planned.index
        shownFormat = next.format
        if let image = next.image { show(image) }
        onFrame?(planned.index)
        pump()
    }

    private func show(_ image: CGImage) {
        shownImage = image
        view.image = NSImage(cgImage: image, size: .zero)
    }

    private func discardPrepared() {
        timer?.cancel()
        timer = nil
        prepared = nil
    }
}
