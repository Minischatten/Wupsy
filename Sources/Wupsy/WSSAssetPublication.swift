import Darwin
import Foundation

// Called synchronously under ManagedWallpaperStore's existing Save/Remove actor.
// Only session-owned generations may be installed. Existing files are never replaced.
enum WSSAssetPublication {
    static func install(
        _ generation: WSSImageGeneration, directory root: Int32,
        identity: WSSProjectDiskBasis.Identity,
        checkpoint: WSSManifestWriter.Checkpoint?, verifyTarget: () throws -> Void
    ) throws {
        let parts = generation.path.split(separator: "/").map(String.init)
        guard
            generation.isOriginal
                || (parts.count == 2 && parts[0] == "assets" && parts[1].hasPrefix("editor-")
                    && parts[1].hasSuffix("." + generation.kind.fileExtension))
        else { throw WSSImageImportError.storage }
        do {
            try WSSResourceCleanup.withFolder(of: generation.path, below: root, create: true) {
                try install(
                    generation, directory: root, folder: $0, name: $1, identity: identity,
                    checkpoint: checkpoint, verifyTarget: verifyTarget)
            }
        } catch is EditorDraftError { throw WSSImageImportError.storage }
        WSSRemovedResources.shared.forget(
            generation.path, project: URL(fileURLWithPath: identity.root))
    }
    private static func install(
        _ generation: WSSImageGeneration, directory root: Int32, folder: Int32, name: String,
        identity: WSSProjectDiskBasis.Identity,
        checkpoint: WSSManifestWriter.Checkpoint?, verifyTarget: () throws -> Void
    ) throws {
        var folderInfo = stat()
        guard fstat(folder, &folderInfo) == 0, folderInfo.st_uid == geteuid() else {
            throw WSSImageImportError.storage
        }
        // Retry may reuse ONLY an inode this exact generation published itself in
        // this project. Fingerprint equality alone never establishes ownership.
        let existing = openat(folder, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        if existing >= 0 {
            defer { Darwin.close(existing) }
            var info = stat()
            guard fstat(existing, &info) == 0, info.st_uid == geteuid(),
                generation.published(identity) == UInt64(info.st_ino),
                WSSContentFingerprint(
                    try WSSAssetIO.read(existing, limit: generation.fingerprint.byteCount))
                    == generation.fingerprint
            else { throw WSSImageImportError.storage }
            return
        }
        guard errno == ENOENT else { throw WSSImageImportError.storage }
        let temp = WSSTemporaryFile.assetName()
        let cloned = generation.isOriginal && clone(generation, to: temp, in: folder)
        var fd =
            cloned
            ? openat(folder, temp, O_RDONLY | O_NOFOLLOW)
            : openat(folder, temp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
        guard fd >= 0 else { throw WSSImageImportError.storage }
        var ownsTemp = true
        let mark = WSSTemporaryFile(temp, in: folder)
        defer { if fd >= 0 { Darwin.close(fd) } }
        do {
            try checkpoint?(.assetWrite)
            if cloned {
                guard
                    WSSContentFingerprint(
                        try WSSAssetIO.read(fd, limit: generation.fingerprint.byteCount))
                        == generation.fingerprint
                else { throw WSSStagingError.changed }
            } else {
                try WSSAssetIO.write(generation.read(), to: fd, checkpoint: checkpoint)
            }
            guard fchmod(fd, mode_t(0o444)) == 0, fsync(fd) == 0 else {
                throw WSSImageImportError.storage
            }
            var info = stat()
            guard fstat(fd, &info) == 0 else { throw WSSImageImportError.storage }
            try checkpoint?(.assetClose)
            let closed = Darwin.close(fd)
            fd = -1
            guard closed == 0 else { throw WSSImageImportError.storage }
            try checkpoint?(.assetPublish)
            try verifyTarget()
            // Ensure the pinned assets directory is still the authoritative one.
            var currentInfo = stat()
            let checked = try WSSResourceCleanup.withFolder(of: generation.path, below: root) {
                current, _ in fstat(current, &currentInfo)
            }
            guard checked == 0, currentInfo.st_ino == folderInfo.st_ino,
                currentInfo.st_dev == folderInfo.st_dev, currentInfo.st_uid == geteuid()
            else { throw WSSImageImportError.storage }
            // Exclusive link is the atomic publication; it cannot replace even a symlink.
            guard linkat(folder, temp, folder, name, 0) == 0 else {
                throw WSSImageImportError.storage
            }
            generation.recordPublication(identity, inode: UInt64(info.st_ino))
            guard unlinkat(folder, temp, 0) == 0 else { throw WSSImageImportError.cleanup }
            ownsTemp = false
            mark?.clear()
            guard fsync(folder) == 0, fsync(root) == 0 else { throw WSSImageImportError.storage }
            try checkpoint?(.afterAssetPublish)
        } catch {
            if ownsTemp, unlinkat(folder, temp, 0) != 0, errno != ENOENT {
                throw WSSImageImportError.cleanup
            }
            throw error
        }
    }
    /// A returning file shares its content with the session. False leads to a full write.
    private static func clone(_ generation: WSSImageGeneration, to name: String, in folder: Int32)
        -> Bool
    {
        guard let source = try? generation.openChecked() else { return false }
        defer { Darwin.close(source) }
        return fclonefileat(source, folder, name, 0) == 0
    }
}
