import AppKit
import CoreGraphics
import MetalKit
import XCTest
import os

@testable import Wupsy

// Window conditions and diagnosis for tests that require confirmed on-screen
// Metal presentation. macOS confirms no presentation for a fully covered window
// although the GPU completes its work, so a visible window is a precondition of
// these tests and a violated one is reported as such. Test use only.
// See docs/METAL-PRESENTATION.md.

/// What was observed for the frames of one check. `draws` is nil for callers
/// without an MTKView.
struct PresentationCounts: Equatable, Sendable {
    var draws: Int?
    var submitted = 0
    var completed = 0
    var confirmed = 0
    var presentedZero = 0
    /// Submitted frames without a presentation callback yet. They may still
    /// arrive and are not counted as lost.
    var pending: Int { max(0, submitted - confirmed - presentedZero) }

    var summary: String {
        "draws=\(draws.map(String.init) ?? "n/a") submitted=\(submitted) "
            + "gpuCompleted=\(completed) confirmed=\(confirmed) "
            + "presentedTime0=\(presentedZero) callbacksPendingAtEnd=\(pending)"
    }
}

struct PresentationWindowState: Equatable {
    var exists = true
    var isVisible = true
    var isMiniaturized = false
    var occlusionVisible = true
    var level = 0
    var isKey = false
    var appActive = false
    /// Share of the window under windows listed above it, geometry only. Nil
    /// when the window list has no entry for the window.
    var coveredPercent: Int?
    var coveredBy: [String] = []

    var summary: String {
        guard exists else { return "no window" }
        return "occlusionVisible=\(occlusionVisible) isVisible=\(isVisible) "
            + "miniaturized=\(isMiniaturized) level=\(level) key=\(isKey) appActive=\(appActive) "
            + "geometricCover=\(coveredPercent.map { "\($0)%" } ?? "unknown")"
            + (coveredBy.isEmpty ? "" : " by \(coveredBy.joined(separator: ", "))")
    }

    @MainActor static func of(_ window: NSWindow?) -> Self {
        guard let window else {
            return Self(exists: false, isVisible: false, occlusionVisible: false)
        }
        var state = Self(
            isVisible: window.isVisible, isMiniaturized: window.isMiniaturized,
            occlusionVisible: window.occlusionState.contains(.visible),
            level: window.level.rawValue, isKey: window.isKeyWindow, appActive: NSApp.isActive)
        (state.coveredPercent, state.coveredBy) = coverage(window)
        return state
    }

    // Public window list; owner names and bounds need no screen recording
    // permission. The Dock and Window Server keep transparent full screen windows.
    @MainActor private static func coverage(_ window: NSWindow) -> (Int?, [String]) {
        guard window.windowNumber > 0 else { return (nil, []) }
        let id = CGWindowID(window.windowNumber)
        func list(_ option: CGWindowListOption) -> [[String: Any]] {
            CGWindowListCopyWindowInfo(option, id) as? [[String: Any]] ?? []
        }
        func bounds(_ item: [String: Any]) -> CGRect? {
            (item[kCGWindowBounds as String] as? NSDictionary)
                .flatMap { CGRect(dictionaryRepresentation: $0) }
        }
        guard let own = list(.optionIncludingWindow).first.flatMap(bounds), !own.isEmpty else {
            return (nil, [])
        }
        let above: [(CGRect, String)] = list(.optionOnScreenAboveWindow).compactMap { item in
            let owner = item[kCGWindowOwnerName as String] as? String ?? "unknown"
            guard owner != "Dock", owner != "Window Server",
                item[kCGWindowAlpha as String] as? Double ?? 1 > 0, let rect = bounds(item)
            else { return nil }
            return (rect, "\(owner)(layer \(item[kCGWindowLayer as String] as? Int ?? 0))")
        }
        var hits = 0
        var owners = Set<String>()
        for x in 0..<20 {
            for y in 0..<20 {
                let point = CGPoint(
                    x: own.minX + (Double(x) + 0.5) * own.width / 20,
                    y: own.minY + (Double(y) + 0.5) * own.height / 20)
                if let cover = above.first(where: { $0.0.contains(point) }) {
                    hits += 1
                    owners.insert(cover.1)
                }
            }
        }
        return (hits / 4, owners.sorted())
    }
}

/// Occlusion state samples taken before and during one check.
struct PresentationVisibilityHistory: Equatable {
    private(set) var wasVisible = false
    private(set) var lostVisibility = false

    mutating func record(_ visible: Bool) {
        if visible {
            wasVisible = true
        } else if wasVisible {
            lostVisibility = true
        }
    }
}

enum PresentationDiagnosis {
    static let precondition = "Presentation test precondition failed: "

    /// Nil when nothing speaks against the window conditions.
    static func violatedPrecondition(
        _ state: PresentationWindowState, _ history: PresentationVisibilityHistory
    ) -> String? {
        guard state.exists, state.isVisible, !state.isMiniaturized else {
            return precondition + "test window is not on screen"
        }
        if history.lostVisibility { return precondition + "test window is occluded" }
        if state.occlusionVisible || history.wasVisible { return nil }
        // A state that never became visible may only be missing or stale.
        if state.coveredPercent == 100 { return precondition + "test window is occluded" }
        return precondition + "macOS never reported the test window as visible "
            + "(occlusion state missing or stale, no covering window found)"
    }

    /// Why a required presentation did not happen under suitable window conditions.
    static func failure(_ counts: PresentationCounts) -> String {
        if counts.submitted == 0 {
            return counts.draws == 0
                ? "No GPU work: no draw callback" : "No GPU work: no submission"
        }
        if counts.completed == 0 { return "No GPU completion for the submitted work" }
        if counts.confirmed > 0 {
            return "Presentation confirmed, but the required state was not reached"
        }
        if counts.presentedZero > 0 {
            return "GPU work without confirmed presentation (presentedTime = 0) "
                + "although the window conditions were suitable"
        }
        return "No presentation confirmation although the window conditions were suitable"
    }

    static func message(
        _ step: String, counts: PresentationCounts, state: PresentationWindowState,
        history: PresentationVisibilityHistory
    ) -> String {
        let reason = violatedPrecondition(state, history) ?? failure(counts)
        return "\(reason) [\(step)] \(counts.summary); window: \(state.summary)"
    }
}

/// Counts draw callbacks, submissions, GPU completions and presentation callbacks
/// of one player until `detach`.
@MainActor final class PresentationObserver: NSObject, MTKViewDelegate {
    private(set) weak var player: WSSStaticPlayer?
    private weak var view: MTKView?
    private var previous: ((Double, MTLCommandBuffer, MTLTexture) -> Void)?
    private var draws = 0
    private let frames = OSAllocatedUnfairLock(initialState: PresentationCounts())

    var counts: PresentationCounts {
        var value = frames.withLock { $0 }
        value.draws = draws
        return value
    }

    init(_ player: WSSStaticPlayer) {
        self.player = player
        super.init()
        previous = player.onFrameEncoded
        let frames = frames
        let previous = previous
        player.onFrameEncoded = { [weak player] time, command, texture in
            previous?(time, command, texture)
            frames.withLock { $0.submitted += 1 }
            command.addCompletedHandler { buffer in
                if buffer.status == .completed { frames.withLock { $0.completed += 1 } }
            }
            // The same drawable the player presents after this callback.
            player?.view.currentDrawable?.addPresentedHandler { drawable in
                let presented = drawable.presentedTime > 0
                frames.withLock {
                    if presented { $0.confirmed += 1 } else { $0.presentedZero += 1 }
                }
            }
        }
        follow()
    }

    /// A paused window transfer replaces only the MetalKit view.
    func follow() {
        guard let player, player.view !== view, player.view.delegate === player else { return }
        view = player.view
        player.view.delegate = self
    }

    func detach() {
        if let player, view?.delegate === self { view?.delegate = player }
        view = nil
        player?.onFrameEncoded = previous
    }

    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    nonisolated func draw(in view: MTKView) {
        MainActor.assumeIsolated {
            draws += 1
            player?.draw(in: view)
        }
    }
}

/// The windows of one test. Raised above ordinary application windows until
/// `restore`; the raised level alone proves nothing, so visibility is checked.
@MainActor final class PresentationWindows {
    static var isRequired: Bool {
        ProcessInfo.processInfo.environment["WUPSY_REQUIRE_METAL_PRESENTATION"] == "1"
    }
    static let level = NSWindow.Level.floating
    private static var launched = false

    private var raised: [(window: NSWindow, level: NSWindow.Level)] = []

    /// XCTest runs no AppKit event loop. Without this the occlusion state of a
    /// window stays stale and no occlusion notification arrives.
    static func processEvents() {
        let app = NSApplication.shared
        if !launched {
            launched = true
            app.finishLaunching()
        }
        while let event = app.nextEvent(
            matching: .any, until: .distantPast, inMode: .default, dequeue: true)
        {
            app.sendEvent(event)
        }
    }

    /// Call right after a window appears, also the enlarged preview after a transfer.
    func raise(_ window: NSWindow?) {
        guard let window, !raised.contains(where: { $0.window === window }) else { return }
        raised.append((window, window.level))
        window.level = Self.level
        window.orderFrontRegardless()
    }

    func restore() {
        for entry in raised { entry.window.level = entry.level }
        raised.removeAll()
    }

    /// Raises the window and waits at most one second until macOS keeps reporting it visible.
    @discardableResult
    func establish(
        _ window: NSWindow?, _ step: String, file: StaticString = #filePath, line: UInt = #line
    ) async -> Bool {
        let message = await establishmentFailure(window, step)
        if let message { XCTFail(message, file: file, line: line) }
        return message == nil
    }

    func establishmentFailure(_ window: NSWindow?, _ step: String) async -> String? {
        raise(window)
        var history = PresentationVisibilityHistory()
        var stable = 0
        for _ in 0..<50 {
            Self.processEvents()
            let visible = window?.occlusionState.contains(.visible) == true
            history.record(visible)
            // A state read before a pending occlusion notification is stale, so
            // it has to stay visible for about 100 ms.
            stable = visible ? stable + 1 : 0
            if stable == 5 { return nil }
            try? await Task.sleep(for: .milliseconds(20))
        }
        let state = PresentationWindowState.of(window)
        // An earlier change does not count against a window that is visible again.
        let final = state.occlusionVisible ? PresentationVisibilityHistory() : history
        guard let reason = PresentationDiagnosis.violatedPrecondition(state, final) else {
            return nil
        }
        return "\(reason) [\(step)] window: \(state.summary)"
    }

    /// Waits for `condition`, which must itself rest on confirmed presentation.
    /// The caller keeps its own criterion and time budget.
    func require(
        _ step: String, observer: PresentationObserver, attempts: Int, interval: Duration,
        file: StaticString = #filePath, line: UInt = #line, until condition: () -> Bool
    ) async {
        if let message = await failure(
            step, observer: observer, attempts: attempts, interval: interval, until: condition)
        {
            XCTFail(message, file: file, line: line)
        }
    }

    func failure(
        _ step: String, observer: PresentationObserver, attempts: Int, interval: Duration,
        until condition: () -> Bool
    ) async -> String? {
        defer { observer.detach() }
        var history = PresentationVisibilityHistory()
        var window: NSWindow? { observer.player?.view.window }
        for attempt in 0...attempts {
            raise(window)
            observer.follow()
            Self.processEvents()
            history.record(window?.occlusionState.contains(.visible) == true)
            if condition() { return nil }
            if attempt < attempts { try? await Task.sleep(for: interval) }
        }
        return PresentationDiagnosis.message(
            step, counts: observer.counts, state: .of(window), history: history)
    }
}

// Sample only the test process's synthetic wallpaper, as in WSSPreviewResumeImageTests.
@MainActor func restoredWindowColor(_ window: NSWindow) async throws -> SIMD3<Int> {
    let windows = PresentationWindows()
    defer { windows.restore() }
    windows.raise(window)
    PresentationWindows.processEvents()
    try await Task.sleep(for: .milliseconds(200))
    PresentationWindows.processEvents()
    XCTAssertTrue(window.occlusionState.contains(.visible))
    typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    let symbol = try XCTUnwrap(
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"))
    let image = try XCTUnwrap(
        unsafeBitCast(symbol, to: Capture.self)(.null, 1 << 3, UInt32(window.windowNumber), 1)?
            .takeRetainedValue())
    let pixel = try XCTUnwrap(
        NSBitmapImageRep(cgImage: image).colorAt(x: image.width / 2, y: image.height / 2)?
            .usingColorSpace(.deviceRGB))
    print("Frozen desktop RGB", pixel.redComponent, pixel.greenComponent, pixel.blueComponent)
    return SIMD3(
        Int(pixel.redComponent * 255), Int(pixel.greenComponent * 255),
        Int(pixel.blueComponent * 255))
}
