import AppKit
import Darwin
import ImageIO

/// The result line of a capture process: `WUPSYSHOT1 <job> <kind> <length>` and
/// then exactly `length` bytes. It travels through a pipe, never through a file.
enum WebSnapshotWire {
    static let magic = "WUPSYSHOT1"
    static let maximumPayload = 4 << 20
    static let maximumMessage = maximumPayload + 256

    static func encode(_ result: WebSnapshotResult, job: String) -> Data {
        let kind: String
        var payload = Data()
        switch result {
        case .picture(let data):
            kind = "picture"
            payload = data
        case .blank: kind = "blank"
        case .timedOut: kind = "timeout"
        case .failed, .cancelled: kind = "failed"
        }
        return Data("\(magic) \(job) \(kind) \(payload.count)\n".utf8) + payload
    }

    /// Anything incomplete, foreign or not a whole picture of the expected size
    /// counts as a failed capture.
    static func decode(_ message: Data, job: String, width: Int, height: Int) -> WebSnapshotResult {
        guard message.count <= maximumMessage, let end = message.prefix(256).firstIndex(of: 10),
            let line = String(data: message[message.startIndex..<end], encoding: .utf8)
        else { return .failed }
        let fields = line.split(separator: " ", omittingEmptySubsequences: false)
        let payload = Data(message[message.index(after: end)...])
        guard fields.count == 4, fields[0] == magic, fields[1] == job,
            Int(fields[3]) == payload.count
        else { return .failed }
        switch fields[2] {
        case "blank" where payload.isEmpty: return .blank
        case "timeout" where payload.isEmpty: return .timedOut
        case "picture" where isPicture(payload, width: width, height: height):
            return .picture(payload)
        default: return .failed
        }
    }

    private static func isPicture(_ data: Data, width: Int, height: Int) -> Bool {
        guard data.count > 4, data.count <= maximumPayload,
            data.prefix(2).elementsEqual([0xFF, 0xD8]),
            data.suffix(2).elementsEqual([0xFF, 0xD9]),
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
            CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
        else { return false }
        return image.width == width && image.height == height
    }
}

/// Takes one picture in a process of its own, a second mode of the Wupsy
/// executable. A page script that never ends keeps its WebKit content process
/// busy for as long as the owning process lives, so that owner is ended here.
struct WebSnapshotProcess: Sendable {
    static let argument = "--web-snapshot-helper"
    private static let terminationGrace = Duration.milliseconds(300)

    let executable: URL
    var settings = WebSnapshotSettings()
    /// Reports the started process, for tests.
    var started: @Sendable (pid_t) -> Void = { _ in }

    /// The running executable, if it is Wupsy. Nothing else is ever started.
    static var current: WebSnapshotProcess? {
        guard let url = Bundle.main.executableURL, url.lastPathComponent == "Wupsy" else {
            return nil
        }
        return WebSnapshotProcess(executable: url)
    }

    /// Returns only after the process has ended and was reaped.
    func capture(entry: URL, root: URL, rules: URL) async -> WebSnapshotResult {
        let cancellation = Cancellation()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                Thread.detachNewThread {
                    continuation.resume(
                        returning: supervise(
                            entry: entry, root: root, rules: rules, cancellation: cancellation))
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }

    private final class Cancellation: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isCancelled: Bool { lock.withLock { value } }
        func cancel() { lock.withLock { value = true } }
    }

    /// Blocks its own thread. The deadline includes the process start and does not
    /// depend on anything the capture process or WebKit does.
    private func supervise(
        entry: URL, root: URL, rules: URL, cancellation: Cancellation
    ) -> WebSnapshotResult {
        guard !cancellation.isCancelled else { return .cancelled }
        let job = UUID().uuidString
        let arguments = [
            executable.path, Self.argument, String(getpid()), job, entry.path, root.path,
            rules.path, String(Self.milliseconds(settings.timeout)),
            String(Self.milliseconds(settings.loadTimeout)),
            String(Self.milliseconds(settings.settle)),
        ]
        let clock = ContinuousClock()
        let deadline = clock.now + settings.timeout
        guard let child = Self.spawn(arguments) else { return .failed }
        started(child.pid)
        defer { close(child.output) }
        var message = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        var status: Int32?
        var open = true
        while status == nil || open {
            if cancellation.isCancelled {
                Self.end(child.pid, status)
                return .cancelled
            }
            if clock.now >= deadline {
                Self.end(child.pid, status)
                return .timedOut
            }
            if open {
                var descriptor = pollfd(fd: child.output, events: Int16(POLLIN), revents: 0)
                if poll(&descriptor, 1, 20) > 0 {
                    let count = read(child.output, &buffer, buffer.count)
                    if count > 0 {
                        message.append(contentsOf: buffer[0..<count])
                        if message.count > WebSnapshotWire.maximumMessage {
                            Self.end(child.pid, status)
                            return .failed
                        }
                    } else if count == 0 || errno != EINTR {
                        open = false
                    }
                }
            } else {
                usleep(5_000)
            }
            if status == nil { status = Self.reap(child.pid, options: WNOHANG) }
        }
        // Only a process that ended normally delivers a result.
        if status == WebSnapshotHelper.expiredStatus << 8 { return .timedOut }
        guard status == 0 else { return .failed }
        let size = Self.pictureSize(settings)
        return WebSnapshotWire.decode(message, job: job, width: size.width, height: size.height)
    }

    static func pictureSize(_ settings: WebSnapshotSettings) -> (width: Int, height: Int) {
        let width = settings.outputWidth
        let height = (CGFloat(width) * settings.viewport.height / settings.viewport.width).rounded()
        return (width, max(1, Int(height)))
    }

    private static func milliseconds(_ duration: Duration) -> Int {
        let parts = duration.components
        return Int(parts.seconds * 1000 + parts.attoseconds / 1_000_000_000_000_000)
    }

    private static func spawn(_ arguments: [String]) -> (pid: pid_t, output: Int32)? {
        var ends: [Int32] = [-1, -1]
        guard pipe(&ends) == 0 else { return nil }
        _ = fcntl(ends[0], F_SETFD, FD_CLOEXEC)
        _ = fcntl(ends[1], F_SETFD, FD_CLOEXEC)
        defer { close(ends[1]) }
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attributes)
        }
        posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, ends[1], STDOUT_FILENO)
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
        // The capture process inherits no other descriptor of Wupsy.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))
        let pointers: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
        defer { for pointer in pointers { free(pointer) } }
        let environment: [UnsafeMutablePointer<CChar>?] =
            ProcessInfo.processInfo.environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { for pointer in environment { free(pointer) } }
        var pid = pid_t()
        guard
            posix_spawn(&pid, arguments[0], &actions, &attributes, pointers, environment) == 0
        else {
            close(ends[0])
            return nil
        }
        return (pid, ends[0])
    }

    /// The wait status once the child has ended; nil while it runs.
    private static func reap(_ pid: pid_t, options: Int32) -> Int32? {
        var status: Int32 = 0
        while true {
            let result = waitpid(pid, &status, options)
            if result == pid { return status }
            if result == 0 { return nil }
            if errno != EINTR { return -1 }
        }
    }

    /// Ends exactly the own child. Until it is reaped its process number cannot
    /// belong to anything else. WebKit's processes are never signalled.
    private static func end(_ pid: pid_t, _ status: Int32?) {
        guard status == nil else { return }
        kill(pid, SIGTERM)
        let clock = ContinuousClock()
        let limit = clock.now + terminationGrace
        while clock.now < limit {
            if reap(pid, options: WNOHANG) != nil { return }
            usleep(5_000)
        }
        kill(pid, SIGKILL)
        _ = reap(pid, options: 0)
    }
}

/// The capture mode of the executable. It runs before any Library, preferences,
/// recovery, windows or menu bar item of Wupsy exist, shows no Dock icon and
/// ends after one picture.
enum WebSnapshotHelper {
    static let expiredStatus: Int32 = 75
    static let orphanedStatus: Int32 = 76

    @MainActor static func run(arguments: [String]) -> Never {
        guard arguments.count == 10, let parent = Int32(arguments[2]), parent > 1,
            parent == getppid(), UUID(uuidString: arguments[3]) != nil,
            let limit = Int(arguments[7]), (500...60_000).contains(limit),
            let load = Int(arguments[8]), (0...limit).contains(load),
            let settle = Int(arguments[9]), (0...limit).contains(settle)
        else { exit(1) }
        watch(parent: parent, limit: .milliseconds(limit))
        // Only the result goes to the pipe, whatever a framework might print.
        let output = dup(STDOUT_FILENO)
        let null = open("/dev/null", O_WRONLY)
        guard output >= 0, null >= 0, dup2(null, STDOUT_FILENO) >= 0 else { exit(1) }
        signal(SIGPIPE, SIG_IGN)
        var settings = WebSnapshotSettings()
        // A little earlier than the hard limit, so that a timeout is still reported.
        settings.timeout = .milliseconds(max(250, limit - min(1000, limit / 4)))
        settings.loadTimeout = .milliseconds(load)
        settings.settle = .milliseconds(settle)
        let job = arguments[3]
        let entry = URL(fileURLWithPath: arguments[4])
        let root = URL(fileURLWithPath: arguments[5], isDirectory: true)
        let rules = URL(fileURLWithPath: arguments[6], isDirectory: true)
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Web wallpaper preview")
        let capture = settings
        Task { @MainActor in
            let result = await WebSnapshotSession(settings: capture)
                .capture(entry: entry, root: root, rules: rules)
            send(WebSnapshotWire.encode(result, job: job), to: output)
            // Ending this process also ends the WebKit processes that serve it.
            _exit(0)
        }
        withExtendedLifetime(activity) { app.run() }
        exit(1)
    }

    /// A thread of its own: neither a busy main thread nor a WebKit call that never
    /// returns can keep this process alive, and it does not outlive Wupsy.
    private static func watch(parent: pid_t, limit: Duration) {
        Thread.detachNewThread {
            let clock = ContinuousClock()
            let deadline = clock.now + limit
            while true {
                if getppid() != parent { _exit(orphanedStatus) }
                if clock.now >= deadline { _exit(expiredStatus) }
                usleep(50_000)
            }
        }
    }

    private static func send(_ data: Data, to descriptor: Int32) {
        data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let count = write(descriptor, bytes.baseAddress! + offset, bytes.count - offset)
                if count > 0 {
                    offset += count
                } else if errno != EINTR {
                    _exit(1)
                }
            }
        }
    }
}
