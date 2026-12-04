import CryptoKit
import Darwin
import Foundation
import SwiftUI

extension Notification.Name {
    /// The Library window is back; web previews abandoned on close can ask again.
    static let webThumbnailsResumed = Notification.Name("WupsyWebThumbnailsResumed")
}

extension Wallpaper {
    /// Web pages without a picture of their own get a generated one. A
    /// `preview.jpg` inside the project stays authoritative.
    var usesGeneratedWebThumbnail: Bool {
        guard kind == .web, !isGIF else { return false }
        let own = URL(fileURLWithPath: root).appendingPathComponent("preview.jpg")
        return !FileManager.default.fileExists(atPath: own.path)
    }
}

extension EnvironmentValues {
    /// Set at the root of the Library. Without it nothing is generated.
    @Entry var webThumbnails: WebThumbnailStore? = nil
}

/// Generated Library pictures of web wallpapers. They are derived data in the
/// cache folder, never part of a project or backup, and made one at a time.
@MainActor final class WebThumbnailStore {
    nonisolated static let maximumFiles = 200
    nonisolated static let maximumBytes = 64 << 20
    private static let maximumPictureBytes = 4 << 20

    typealias Capture = @MainActor (_ entry: URL, _ root: URL) async -> WebSnapshotResult

    private struct Job {
        let item: Wallpaper
        let name: String
        var waiters: [UUID: CheckedContinuation<URL?, Never>] = [:]
        /// Requested by an import: stays queued without a waiting view.
        var wanted = false
    }

    let directory: URL
    private let maintenance: MaintenanceCoordinator
    private let capture: Capture
    private let fileLimit: Int
    private let byteLimit: Int
    private var queue: [Job] = []
    private var running: Job?
    private var runningCapture: Task<WebSnapshotResult, Never>?
    private var worker: Task<Void, Never>?
    /// Failed pictures are not tried again while Wupsy runs.
    private var failed: Set<String> = []
    private var discarded: Set<UUID> = []
    private var rejected: Set<String> = []
    private(set) var suspended = false
    private var terminal = false

    init(
        directory: URL, maintenance: MaintenanceCoordinator? = nil,
        fileLimit: Int = WebThumbnailStore.maximumFiles,
        byteLimit: Int = WebThumbnailStore.maximumBytes, capture: Capture? = nil
    ) {
        self.directory = directory
        self.maintenance = maintenance ?? .shared
        self.fileLimit = fileLimit
        self.byteLimit = byteLimit
        let rules = directory.appendingPathComponent("Rules", isDirectory: true)
        self.capture =
            capture
            ?? { entry, root in
                guard let process = WebSnapshotProcess.current else { return .failed }
                return await process.capture(entry: entry, root: root, rules: rules)
            }
    }

    var pendingCount: Int { queue.count + (running == nil ? 0 : 1) }

    /// Identifies the stored project: a replaced or changed start page or folder
    /// gives another name. Other files changed in place are not detected; Wupsy
    /// never edits an imported web project.
    static func name(for item: Wallpaper) -> String? {
        var entry = stat()
        var root = stat()
        guard lstat(item.path, &entry) == 0, lstat(item.root, &root) == 0,
            entry.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG)
        else { return nil }
        let identity =
            "v1|\(item.path)|\(entry.st_ino)|\(entry.st_size)|\(entry.st_mtimespec.tv_sec).\(entry.st_mtimespec.tv_nsec)|\(root.st_ino)"
        let hash = SHA256.hash(data: Data(identity.utf8)).prefix(12)
            .map { String(format: "%02x", $0) }.joined()
        return "\(item.id.uuidString)-\(hash)"
    }

    private func picture(_ name: String) -> URL {
        directory.appendingPathComponent(name + ".jpg")
    }
    /// A page that never answered is remembered across starts and not tried again.
    private func timeoutMarker(_ name: String) -> URL {
        directory.appendingPathComponent(name + ".timeout")
    }

    private func stored(_ name: String) -> URL? {
        let url = picture(name)
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            return nil
        }
        guard size > 0, size <= Self.maximumPictureBytes, Self.isCompleteJPEG(url) else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        // The modification date orders the cleanup by last use.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return url
    }

    private static func isCompleteJPEG(_ url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count > 4 else {
            return false
        }
        return data.prefix(2).elementsEqual([0xFF, 0xD8])
            && data.suffix(2).elementsEqual([0xFF, 0xD9])
    }

    private func mayGenerate(_ name: String, for item: Wallpaper) -> Bool {
        !terminal && !suspended && !discarded.contains(item.id) && !failed.contains(name)
            && !FileManager.default.fileExists(atPath: timeoutMarker(name).path)
    }

    /// The stored picture, generating it first where it is missing. Nil means the
    /// placeholder stays. A cancelled request leaves no queued work behind.
    func thumbnail(for item: Wallpaper) async -> URL? {
        guard !terminal, !discarded.contains(item.id), item.usesGeneratedWebThumbnail,
            let name = Self.name(for: item)
        else { return nil }
        if let url = stored(name) { return url }
        guard !Task.isCancelled, mayGenerate(name, for: item) else { return nil }
        let waiter = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else { return continuation.resume(returning: nil) }
                enqueue(item, name: name) { $0.waiters[waiter] = continuation }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.abandon(waiter) }
        }
    }

    /// Makes the picture of a new import without delaying the import.
    func prepare(_ item: Wallpaper) {
        guard item.usesGeneratedWebThumbnail, let name = Self.name(for: item), stored(name) == nil,
            mayGenerate(name, for: item)
        else { return }
        enqueue(item, name: name) { $0.wanted = true }
    }

    /// A stored picture that cannot be decoded is removed and made once more.
    func reject(_ url: URL) {
        let name = url.deletingPathExtension().lastPathComponent
        try? FileManager.default.removeItem(at: url)
        if !rejected.insert(name).inserted { failed.insert(name) }
    }

    private func enqueue(_ item: Wallpaper, name: String, change: (inout Job) -> Void) {
        if running?.name == name {
            change(&running!)
        } else if let index = queue.firstIndex(where: { $0.name == name }) {
            change(&queue[index])
        } else {
            var job = Job(item: item, name: name)
            change(&job)
            queue.append(job)
        }
        startWorker()
    }

    private func abandon(_ waiter: UUID) {
        running?.waiters.removeValue(forKey: waiter)?.resume(returning: nil)
        for index in queue.indices {
            queue[index].waiters.removeValue(forKey: waiter)?.resume(returning: nil)
        }
        // A running capture is bounded and finishes; a queued one nobody waits for goes.
        queue.removeAll { $0.waiters.isEmpty && !$0.wanted }
    }

    private func startWorker() {
        guard worker == nil, !queue.isEmpty, !terminal, !suspended else { return }
        worker = Task { [self] in
            defer {
                worker = nil
                startWorker()
            }
            while !queue.isEmpty, !terminal, !suspended {
                running = queue.removeFirst()
                let result = await generate(running!)
                for waiter in running?.waiters.values.map({ $0 }) ?? [] {
                    waiter.resume(returning: result)
                }
                running = nil
            }
        }
    }

    private func generate(_ job: Job) async -> URL? {
        guard mayGenerate(job.name, for: job.item), Self.name(for: job.item) == job.name else {
            return nil
        }
        if let url = stored(job.name) { return url }
        // Backup and restore wait for a running capture and refuse new ones.
        guard let admission = try? maintenance.beginMutation(kind: .runtime) else { return nil }
        defer { admission.finish() }
        let entry = job.item.url
        let root = URL(fileURLWithPath: job.item.root, isDirectory: true)
        guard (try? ManagedWallpaperStore.checkPath(entry)) != nil else { return nil }
        let task = Task { await capture(entry, root) }
        runningCapture = task
        let result = await task.value
        runningCapture = nil
        // A result for a removed, replaced or abandoned wallpaper is dropped.
        guard !task.isCancelled, !terminal, !suspended, !discarded.contains(job.item.id),
            Self.name(for: job.item) == job.name
        else { return nil }
        switch result {
        case .picture(let data):
            do {
                try FileManager.default.createDirectory(
                    at: directory, withIntermediateDirectories: true)
                removeFiles(of: job.item.id)
                try data.write(to: picture(job.name), options: .atomic)
            } catch {
                failed.insert(job.name)
                return nil
            }
            trim(keeping: job.name)
            return stored(job.name)
        case .timedOut:
            failed.insert(job.name)
            try? FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            removeFiles(of: job.item.id)
            try? Data().write(to: timeoutMarker(job.name))
            trim(keeping: job.name)
            return nil
        case .blank, .failed:
            failed.insert(job.name)
            return nil
        case .cancelled:
            return nil
        }
    }

    /// Only files this store names itself are ever removed.
    private func entries() -> [URL] {
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
        return files.filter {
            ["jpg", "timeout"].contains($0.pathExtension)
                && UUID(uuidString: String($0.lastPathComponent.prefix(36))) != nil
        }
    }

    private func removeFiles(of id: UUID) {
        for file in entries() where file.lastPathComponent.hasPrefix(id.uuidString + "-") {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// An atomic write cut off by the end of Wupsy can leave its temporary file.
    private func removeInterruptedWrites() {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for file in files where file.hasPrefix(".dat.nosync") {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(file))
        }
    }

    private func trim(keeping name: String) {
        removeInterruptedWrites()
        let files = entries().map { url in
            let values = try? url.resourceValues(forKeys: [
                .fileSizeKey, .contentModificationDateKey,
            ])
            return (
                url: url, size: values?.fileSize ?? 0,
                date: values?.contentModificationDate ?? .distantPast
            )
        }.sorted { $0.date < $1.date }
        var count = files.count
        var bytes = files.reduce(0) { $0 + $1.size }
        for file in files where count > fileLimit || bytes > byteLimit {
            guard file.url.deletingPathExtension().lastPathComponent != name else { continue }
            try? FileManager.default.removeItem(at: file.url)
            count -= 1
            bytes -= file.size
        }
    }

    /// The wallpaper was removed: its work and files go, late results are dropped.
    func discard(_ id: UUID) {
        discarded.insert(id)
        for job in queue where job.item.id == id {
            for waiter in job.waiters.values { waiter.resume(returning: nil) }
        }
        queue.removeAll { $0.item.id == id }
        if running?.item.id == id { runningCapture?.cancel() }
        removeFiles(of: id)
    }

    /// While the Library window is closed no web page is loaded.
    func setSuspended(_ value: Bool) {
        guard !terminal, suspended != value else { return }
        suspended = value
        if value {
            cancelAll()
        } else {
            NotificationCenter.default.post(name: .webThumbnailsResumed, object: self)
            startWorker()
        }
    }

    private func cancelAll() {
        for job in queue + [running].compactMap({ $0 }) {
            for waiter in job.waiters.values { waiter.resume(returning: nil) }
        }
        queue.removeAll()
        // A request arriving while the abandoned capture ends is queued anew.
        running = nil
        runningCapture?.cancel()
    }

    func waitUntilIdle() async {
        while let worker { await worker.value }
    }

    func shutdownAndDrain() async {
        terminal = true
        cancelAll()
        await waitUntilIdle()
    }
}
