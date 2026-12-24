import Darwin
import Foundation
import WupsyTestStart

@testable import Wupsy

/// Everything a test run stages temporarily, in a folder of its own inside the temporary folder
/// of the user: `wupsy-tests-<UUID>`. The process that created it removes it at its end. Test
/// processes started by a test use it too, so nothing of an intentionally killed one remains.
enum TestTemporaryFolder {
    static let prefix = "wupsy-tests-"
    private static let variable = "WUPSY_TEST_TEMPORARY_FOLDER"

    static let url: URL = {
        wupsy_test_start_is_linked()
        let user = FileManager.default.temporaryDirectoryOfUser.resolvingSymlinksInPath()
        if let path = ProcessInfo.processInfo.environment[variable] {
            let inherited = URL(fileURLWithPath: path, isDirectory: true)
            // Only ever a folder this file could have created.
            precondition(isOwn(inherited, below: user), "unexpected \(variable)")
            return inherited
        }
        let folder = user.appendingPathComponent(prefix + UUID().uuidString, isDirectory: true)
        precondition(mkdir(folder.path, 0o700) == 0, "no temporary folder for the tests")
        setenv(variable, folder.path, 1)
        creator = getpid()
        atexit { TestTemporaryFolder.remove() }
        return folder
    }()
    nonisolated(unsafe) private static var creator: pid_t = 0

    static func isOwn(_ folder: URL, below user: URL) -> Bool {
        let name = folder.lastPathComponent
        let id = String(name.dropFirst(prefix.count))
        var info = stat()
        return name.hasPrefix(prefix) && UUID(uuidString: id)?.uuidString == id
            && folder.path == user.appendingPathComponent(name).path
            && lstat(folder.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
            && info.st_uid == geteuid()
    }
    /// Only the folder created by this very process. Links inside are removed, not followed.
    private static func remove() {
        guard creator == getpid(),
            isOwn(
                url, below: FileManager.default.temporaryDirectoryOfUser.resolvingSymlinksInPath())
        else { return }
        EditorWorkArea.shared.release()
        do { try FileManager.default.removeItem(at: url) } catch {
            fputs("Test files remain at \(url.path): \(error)\n", stderr)
        }
    }
}

extension FileManager {
    fileprivate var temporaryDirectoryOfUser: URL { URL(fileURLWithPath: NSTemporaryDirectory()) }
    /// Takes precedence in this module: tests cannot reach the folder of the user by accident.
    @nonobjc var temporaryDirectory: URL { TestTemporaryFolder.url }
}

@_cdecl("wupsy_prepare_tests") public func wupsyPrepareTests() {
    ProductPaths.testTemporaryRoot = { TestTemporaryFolder.url }
}
