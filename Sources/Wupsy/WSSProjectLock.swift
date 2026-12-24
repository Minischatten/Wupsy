import Darwin
import Foundation

/// An advisory lock on a wallpaper folder, shared with other Wupsy processes.
///
/// Whoever reads a manifest and then its files holds it shared, an open editor for its whole
/// session. Only the removal of unused files takes it exclusively. The lock belongs to an
/// open descriptor: it writes nothing and ends with the process.
final class WSSProjectLock: @unchecked Sendable {
    /// A removal takes milliseconds. A reader never fails because of a lock.
    static let patience: TimeInterval = 2

    private let mutex = NSLock()
    private var descriptor: Int32

    /// Nil if the volume has no locks or a removal does not end in time.
    static func reading(_ root: URL, patience: TimeInterval = patience) -> WSSProjectLock? {
        guard let descriptor = try? WSSAssetIO.directory(root) else { return nil }
        // A started program must not keep the lock.
        guard fcntl(descriptor, F_SETFD, FD_CLOEXEC) == 0 else {
            Darwin.close(descriptor)
            return nil
        }
        let end = ProcessInfo.processInfo.systemUptime + patience
        while flock(descriptor, LOCK_SH | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK || errno == EINTR,
                ProcessInfo.processInfo.systemUptime < end
            else {
                Darwin.close(descriptor)
                return nil
            }
            usleep(2000)
        }
        return WSSProjectLock(descriptor)
    }
    private init(_ descriptor: Int32) { self.descriptor = descriptor }
    deinit { release() }

    func release() {
        mutex.lock()
        defer { mutex.unlock() }
        guard descriptor >= 0 else { return }
        Darwin.close(descriptor)
        descriptor = -1
    }
    /// Runs `body` with the open folder while nobody else reads it. Nil, without waiting and
    /// with the shared lock still held, if there is another reader.
    func exclusively<T>(_ body: (Int32) throws -> T) rethrows -> T? {
        mutex.lock()
        defer { mutex.unlock() }
        guard descriptor >= 0, flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { return nil }
        defer { _ = flock(descriptor, LOCK_SH | LOCK_NB) }
        return try body(descriptor)
    }
}
