import Darwin
import Foundation

/// Removes the three historical, empty library folders once per regular app start.
///
/// The restore transaction keeps creating these folders as fixed slots and stays untouched.
/// This runs after startup recovery and before the runtime exists. It is strictly optional:
/// it never throws, never reads folder contents and never follows links.
enum LegacyFolderCleanup {
    /// The only names this cleanup may ever remove, directly below `Wallpapers`.
    static let names = ["NativeProjects", "Packages", "Loose"]

    enum Result: Equatable {
        case skipped
        case finished(removed: [String])
    }

    private enum Candidates { case none, unsafe, some }

    /// Read-only look without links followed and without creating anything: is there any real
    /// directory with one of the three names directly below `Wallpapers`?
    private static func candidates(_ root: URL) -> Candidates {
        guard let support = try? WSSAssetIO.directory(root) else { return .none }
        defer { close(support) }
        let wallpapers = openat(
            support, "Wallpapers", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard wallpapers >= 0 else { return errno == ENOENT ? .none : .unsafe }
        defer { close(wallpapers) }
        for name in names {
            var info = stat()
            if fstatat(wallpapers, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
                info.st_mode & S_IFMT == S_IFDIR
            {
                return .some
            }
        }
        return .none
    }

    /// `journalPresent` is checked while holding the restore transaction lock, so a restore in
    /// another process either holds the lock (cleanup is skipped) or has already finished.
    static func run(
        context: WupsyLaunchContext,
        journalPresent: (WupsyLaunchContext) throws -> Bool = WupsyStartup.needsRecovery
    ) -> Result {
        // Cheap pre-check only to avoid needless work (and creating `.restore`). It is never
        // the basis for a removal: that is decided below under the lock by the system call.
        switch candidates(context.supportRoot) {
        case .none: return .finished(removed: [])
        case .unsafe: return .skipped
        case .some: break
        }
        do {
            // Exclusive, non-blocking transaction lock; fails when a restore is active.
            let transaction = try RestoreTransactionIO(root: context.supportRoot)
            defer { withExtendedLifetime(transaction) {} }
            guard try !journalPresent(context) else { return .skipped }
            let wallpapers = openat(
                transaction.support, "Wallpapers", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard wallpapers >= 0 else { return .finished(removed: []) }
            defer { close(wallpapers) }
            var info = stat()
            guard fstat(wallpapers, &info) == 0, info.st_uid == getuid() else { return .skipped }
            var removed: [String] = []
            for name in names {
                // rmdir semantics: non-empty folders, links and files are refused by the system.
                if unlinkat(wallpapers, name, AT_REMOVEDIR) == 0 { removed.append(name) }
            }
            return .finished(removed: removed)
        } catch {
            return .skipped
        }
    }
}
