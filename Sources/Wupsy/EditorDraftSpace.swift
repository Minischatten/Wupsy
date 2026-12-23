import Darwin
import Foundation

/// The volume that holds the drafts, as found at one moment.
struct EditorDraftVolume {
    let device: dev_t
    let allowsClones: Bool
    let free: Int
}

/// Keeps full copies from filling the volume, which would prevent saving wallpapers.
/// Shared, so that several editors do not count on the same free space. Clones need no
/// space for their content and are not limited here.
final class EditorDraftSpace: @unchecked Sendable {
    static let shared = EditorDraftSpace()
    /// Stays free after all announced copies.
    static let reserve = 1024 * 1024 * 1024

    private let lock = NSLock()
    /// Bytes announced but not yet written, per volume.
    private var announced: [dev_t: Int] = [:]

    /// Announces all copies of one backup, or throws `ENOSPC` and announces nothing.
    func claim(_ copies: [String: Int], on volume: EditorDraftVolume) throws -> Claim {
        let claim = Claim(self, device: volume.device)
        // Backups that only clone never depend on the reserve.
        if !copies.isEmpty { try claim.announce(copies, on: volume) }
        return claim
    }

    /// The copies of one backup that are still to come. Ends with this object.
    final class Claim {
        private let space: EditorDraftSpace
        private let device: dev_t
        private var copies: [String: Int] = [:]
        fileprivate init(_ space: EditorDraftSpace, device: dev_t) {
            self.space = space
            self.device = device
        }
        deinit { space.add(-copies.values.reduce(0, +), on: device) }

        /// Checks directly before a copy that everything announced still fits.
        func require(_ name: String, bytes: Int, on volume: EditorDraftVolume) throws {
            // A clone that was refused against expectation is announced only now.
            try announce(copies[name] == nil ? [name: bytes] : [:], on: volume)
        }
        fileprivate func announce(_ new: [String: Int], on volume: EditorDraftVolume) throws {
            guard space.add(new.values.reduce(0, +), on: device, within: volume.free) else {
                throw EditorDraftError.storage(step: "free space", code: ENOSPC)
            }
            copies.merge(new) { $1 }
        }
        /// The file is on the volume and now part of its used space.
        func settle(_ name: String) {
            if let bytes = copies.removeValue(forKey: name) { space.add(-bytes, on: device) }
        }
    }

    @discardableResult
    private func add(_ bytes: Int, on device: dev_t, within free: Int? = nil) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let total = (announced[device] ?? 0) + bytes
        if let free, total > free - Self.reserve { return false }
        announced[device] = total == 0 ? nil : total
        return true
    }
}
