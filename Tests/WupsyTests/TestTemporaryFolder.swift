import Darwin
import Foundation
import WupsyTestStart

@testable import Wupsy

/// Everything a test run stages temporarily, in a folder of its own inside the temporary folder
/// of the user: `wupsy-tests-<UUID>`. The process that created it removes it at its end, and a
/// watcher does so after a crash or a kill. Test processes started by a test use it too, so
/// nothing of an intentionally killed one remains.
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
        startWatcher(folder)
        return folder
    }()
    nonisolated(unsafe) private static var creator: pid_t = 0

    /// `scripts/check_data.py watch` waits for the end of its input. Only this process holds the
    /// other end of the pipe, so that comes with its end, however it ends.
    private static func startWatcher(_ folder: URL) {
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../scripts/check_data.py").standardizedFileURL.path
        var info = stat()
        var ends: [Int32] = [0, 0]
        precondition(lstat(folder.path, &info) == 0 && pipe(&ends) == 0, "no watcher")
        // Never handed on to a process that a test starts.
        for end in ends { precondition(fcntl(end, F_SETFD, FD_CLOEXEC) == 0) }
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, ends[0], 0)
        // Foundation leaves out the /private in front of /var, the script wants the real path.
        let resolved = realpath(folder.path, nil)
        defer { free(resolved) }
        let path = resolved.map { String(cString: $0) } ?? folder.path
        let arguments = [
            "/usr/bin/python3", "-B", script, "watch", path, String(info.st_dev),
            String(info.st_ino),
        ]
        var pointers = arguments.map { strdup($0) } + [nil]
        defer { for pointer in pointers { free(pointer) } }
        var process: pid_t = 0
        var status: Int32 = 0
        // The watcher detaches at once. This waits for its checks only.
        guard posix_spawn(&process, arguments[0], &actions, nil, &pointers, environ) == 0,
            waitpid(process, &status, 0) == process, status == 0
        else {
            fputs("No watcher: a killed test run leaves \(folder.path)\n", stderr)
            return
        }
        close(ends[0])
    }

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

/// The preference domain of a test. A complete path keeps its file inside the test folder: a plain
/// name leaves an empty file in the preferences folder of the user, whatever the test removes.
func testDomain(_ name: String) -> String {
    let folder = TestTemporaryFolder.url.appendingPathComponent("Preferences")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder.appendingPathComponent(name + "-" + UUID().uuidString).path
}

extension FileManager {
    fileprivate var temporaryDirectoryOfUser: URL { URL(fileURLWithPath: NSTemporaryDirectory()) }
    /// Takes precedence in this module: tests cannot reach the folder of the user by accident.
    @nonobjc var temporaryDirectory: URL { TestTemporaryFolder.url }
}

@_cdecl("wupsy_prepare_tests") public func wupsyPrepareTests() {
    ProductPaths.testTemporaryRoot = { TestTemporaryFolder.url }
}
