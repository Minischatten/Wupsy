import AppKit
import Foundation

@testable import Wupsy

/// Explains why an object outlives the wait of a release test. Test use only.
///
/// It reports after the test has failed and changes neither the wait nor the result. Nothing
/// here holds the object: it is known by a weak reference and by its address.
final class ReleaseDiagnosis: @unchecked Sendable {
    private struct State {
        var busySince: ContinuousClock.Instant?
        var longest = Duration.zero
        var rounds = 0
    }
    private static let clock = ContinuousClock()
    private let start = clock.now
    private let lock = NSLock()
    private var state = State(busySince: clock.now)
    private var observer: CFRunLoopObserver?

    /// Watches from now on how long events keep the main thread busy, without waking it.
    init() {
        let activities = CFRunLoopActivity([.afterWaiting, .beforeWaiting]).rawValue
        observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, 0) {
            [weak self] _, activity in
            self?.record(activity)
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
    deinit {
        if let observer { CFRunLoopObserverInvalidate(observer) }
    }

    private func record(_ activity: CFRunLoopActivity) {
        lock.withLock {
            if activity == .afterWaiting {
                state.busySince = Self.clock.now
                state.rounds += 1
            } else if let since = state.busySince {
                state.longest = max(state.longest, Self.clock.now - since)
                state.busySince = nil
            }
        }
    }

    private func print(_ text: String) {
        Swift.print("RELEASE \(Self.clock.now - start) \(text)")
    }

    /// The object by its address. A caller that passed the object itself to an asynchronous
    /// function would hold it until that function ends.
    struct Watched {
        fileprivate let name: String
        fileprivate let address: String
        private weak var object: AnyObject?
        fileprivate var isAlive: Bool { object != nil }

        init?(_ object: AnyObject?) {
            guard let object else { return nil }
            name = "\(type(of: object))"
            // Without leading zeros, as the tools write it.
            let bits = UInt(bitPattern: Unmanaged.passUnretained(object).toOpaque())
            address = "0x" + String(bits, radix: 16)
            self.object = object
        }
    }

    /// Prints what keeps the object, then whether it is released within 20 more seconds.
    func report(_ watched: Watched) async {
        let (name, address) = (watched.name, watched.address)
        let state = lock.withLock { self.state }
        let busy = state.busySince.map { Self.clock.now - $0 }
        print(
            "\(name) \(address) is alive; main thread: \(state.rounds) rounds, longest work "
                + "\(state.longest), busy for \(busy.map { "\($0)" } ?? "0 s, idle")")
        let asked = Self.clock.now
        let windows = await Self.windows()
        print("main thread answered after \(Self.clock.now - asked)")
        print("living text fields: \(WSSTextFields.living)")
        for window in windows { print("window: \(window)") }
        let process = "\(getpid())"
        let classes =
            "WSS(EditorDocument|EditorWindowController|StaticCanvasSurface"
            + "|StaticResources|StaticPlayer|TextRenderer|TextPrepared|TextPreparation"
            + "|TextEntryView|EditorPreviewPreparation|StaticCanvasPreparation)"
            + "|NSWindow |NSHostingView"
        await run("/usr/bin/heap", [process]) { lines in
            // Key paths and the storage of generic types only repeat the names.
            lines.filter {
                $0.range(of: classes, options: .regularExpression) != nil
                    && $0.range(of: "KeyPath|Storage<|Subject<|VTable", options: .regularExpression)
                        == nil
            }
        }
        await run("/usr/bin/leaks", ["-traceTree=\(address)", process]) { lines in
            // The tree of references follows a header about the process.
            Array(lines.drop { !$0.contains(address) }.prefix(400))
        }
        let limit = Self.clock.now + .seconds(20)
        while watched.isAlive, Self.clock.now < limit {
            try? await Task.sleep(for: .milliseconds(5))
        }
        print("\(name) \(watched.isAlive ? "is still alive" : "was released late")")
    }

    @MainActor private static func windows() -> [String] {
        (NSApp?.windows ?? []).map { window in
            "\(type(of: window)) \(window.windowNumber) visible=\(window.isVisible) "
                + "content=\(window.contentView.map { "\(type(of: $0))" } ?? "none")"
        }.map { String($0.prefix(300)) }
    }

    /// The tools of macOS read this process from outside.
    private func run(_ path: String, _ arguments: [String], _ choose: ([String]) -> [String]) async
    {
        let name = (path as NSString).lastPathComponent
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("wupsy-release-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            try Data().write(to: file)
            let output = try FileHandle(forWritingTo: file)
            defer { try? output.close() }
            let tool = Process()
            tool.executableURL = URL(fileURLWithPath: path)
            tool.arguments = arguments
            tool.standardInput = FileHandle.nullDevice
            tool.standardOutput = output
            tool.standardError = output
            try tool.run()
            let limit = Self.clock.now + .seconds(60)
            while tool.isRunning, Self.clock.now < limit {
                try? await Task.sleep(for: .milliseconds(20))
            }
            if tool.isRunning {
                tool.terminate()
                print("\(name) stopped after 60 s")
            } else {
                print("\(name) ended with \(tool.terminationStatus)")
            }
            let lines = String(decoding: try Data(contentsOf: file), as: UTF8.self)
                .split(separator: "\n").map(String.init)
            let chosen = choose(lines)
            for line in chosen.isEmpty ? Array(lines.suffix(5)) : chosen {
                print("\(name): \(line.prefix(300))")
            }
        } catch {
            print("\(name) failed: \(error)")
        }
    }
}
