import AVFoundation
import AppKit
import Combine
import XCTest

@testable import Wupsy

/// The video that follows the shown playlist entry is prepared at once, and only
/// as a file. The displays are simulated; the export is real unless a test holds,
/// fails or never ends it.
@MainActor final class PlaylistLookAheadTests: XCTestCase {
    var store: LibraryBackupTests!
    var videos: PausedSettingsChangeTests.Fixture!
    var screen: SimulatedScreen!
    var screens: [NSScreen] = []
    var built: [Renderer] = []
    var libraries: [Library] = []
    var playlists: [WallpaperPlaylist] = []
    var clock: Scheduler!
    var exports: Exports!
    var maintenance: MaintenanceCoordinator!
    var shuffles = 0

    override func setUp() async throws {
        try XCTSkipIf(NSScreen.main == nil, "Desktop display required")
        store = LibraryBackupTests()
        videos = try PausedSettingsChangeTests.Fixture()
        try store.setUpWithError()
        store.defaults.set(false, forKey: "conserve")
        store.defaults.set(false, forKey: "pauseOnBattery")
        screen = SimulatedScreen()
        screens = [screen]
        built = []
        shuffles = 0
        clock = Scheduler()
        exports = Exports()
    }
    override func tearDown() async throws {
        exports?.releaseAll()
        for playlist in playlists { playlist.shutdown() }
        for library in libraries {
            library.stop()
            await library.finishVideoPreparations()
        }
        playlists = []
        libraries = []
        videos?.cleanUp()
        try? store.tearDownWithError()
    }

    // MARK: Timing and reuse

    func testTheNextVideoIsPreparedRightAfterAdoptionAndShownOnlyWhenDue() async throws {
        let (first, second) = (try await video("a"), try await video("b"))
        let (library, playlist, id) = try make([first, second], interval: 900)
        exports.mode = .hold
        playlist.activatePlaylist(id: id)
        try await wait("first export") { self.exports.count == 1 }
        try await settle()
        XCTAssertEqual(exports.count, 1, "nothing ahead before the entry is shown")
        XCTAssertNil(library.lookAheadWallpaperID)
        exports.release()
        try await wait("look-ahead") { self.exports.count == 2 }
        XCTAssertEqual(library.active?.id, first.id)
        XCTAssertEqual(library.lookAheadWallpaperID, second.id)
        XCTAssertEqual(clock.now, 0, "no part of the interval had to pass")
        exports.release()
        try await wait("copy") { library.lookAheadFile != nil }
        let copy = try XCTUnwrap(library.lookAheadFile)
        clock.advance(899)
        try await settle()
        XCTAssertEqual(library.active?.id, first.id, "no early change")
        XCTAssertEqual(built.count, 1, "no player ahead of time")
        clock.advance(1)
        try await shows(second, library, playlist)
        XCTAssertEqual(library.renderers.first?.mediaURL, copy)
        // Back to the first entry, whose copy exists: nothing is exported again.
        try await wait("hit") { library.lookAheadFile != nil }
        XCTAssertEqual(library.lookAheadWallpaperID, first.id)
        clock.advance(900)
        try await shows(first, library, playlist)
        try await wait("hit") { library.lookAheadFile != nil }
        XCTAssertEqual(exports.count, 2)
        XCTAssertEqual(exports.most, 1)
        XCTAssertEqual(built.count, 3)
        XCTAssertEqual(built.filter { !$0.stopped }.count, 1)
        XCTAssertEqual(folders(), [])
    }

    func testADueChangeTakesTheRunningPreparationOver() async throws {
        let (first, second) = (try await video("a"), try await video("b"))
        let (library, playlist, id) = try make([first, second], interval: 5)
        try await start(playlist, id, first, library, ahead: .hold)
        try await wait("look-ahead") { self.exports.count == 2 }
        let shown = try XCTUnwrap(library.renderers.first)
        clock.advance(5)
        try await wait("due") { library.preparing }
        try await settle()
        XCTAssertEqual(playlist.pendingWallpaperID, second.id)
        XCTAssertEqual(exports.count, 2, "no second preparation")
        XCTAssertFalse(shown.stopped)
        XCTAssertEqual(library.active?.id, first.id)
        XCTAssertEqual(clock.count, 0)
        clock.advance(100)
        exports.mode = .real
        exports.release()
        try await shows(second, library, playlist)
        XCTAssertEqual(clock.count, 1, "the interval starts with the adopted entry")
        try await wait("next") { library.lookAheadFile != nil }
        XCTAssertEqual(exports.count, 2)
        clock.advance(4)
        try await settle()
        XCTAssertEqual(library.active?.id, second.id, "nothing is caught up")
        XCTAssertEqual(exports.most, 1)
    }

    func testOnlyTheImmediatelyNextVideoThatNeedsACopyIsPrepared() async throws {
        let first = try await video("a")
        let later = try await video("later")
        let others = [try picture("p"), try gif("g"), try page("w")]
        for other in others {
            let (library, playlist, id) = try make([first, other, later], interval: 900)
            try await start(playlist, id, first, library)
            try await settle()
            XCTAssertNil(library.lookAheadWallpaperID, other.title)
            playlist.deactivatePlaylist(id: id)
            library.stop()
        }
        XCTAssertEqual(exports.count, 1, "only the first entry ever needed a copy")
        // The original is used as it is: nothing to prepare.
        let (library, playlist, id) = try make([first, later], interval: 900)
        library.profile = .original
        try await start(playlist, id, first, library)
        try await settle()
        XCTAssertNil(library.lookAheadWallpaperID)
        XCTAssertEqual(exports.count, 1)
    }

    func testInOrderAndShuffleNameTheEntryThatIsShownNext() async throws {
        let items = [try await video("a"), try await video("b"), try await video("c")]
        for mode in [PlaylistPlaybackMode.inOrder, .shuffle] {
            let (library, playlist, id) = try make(items, interval: 900)
            try playlist.setPlaybackMode(playlistID: id, mode: mode)
            shuffles = 0
            playlist.activatePlaylist(id: id)
            try await wait("first") { playlist.activePlaylistID == id && !library.preparing }
            var seen = [try XCTUnwrap(library.active?.id)]
            for step in 0..<6 {
                try await wait("ahead \(mode) \(step)") { library.lookAheadFile != nil }
                let reserved = try XCTUnwrap(library.lookAheadWallpaperID)
                let drawn = shuffles
                try playlist.setInterval(900, for: id)
                try await settle()
                XCTAssertEqual(library.lookAheadWallpaperID, reserved)
                XCTAssertEqual(shuffles, drawn, "a reserved entry is not drawn again")
                XCTAssertNotEqual(library.active?.id, reserved, "reserved is not shown")
                clock.advance(900)
                try await wait("shown \(step)") {
                    library.active?.id == reserved && !library.preparing
                        && playlist.state.playback?.currentWallpaperID == reserved
                }
                seen.append(reserved)
            }
            // The reversing shuffle and the order both visit all three per round.
            XCTAssertEqual(Set(seen.prefix(3)).count, 3, "\(mode)")
            XCTAssertEqual(Set(seen[3..<6]).count, 3, "\(mode)")
            if mode == .inOrder {
                XCTAssertEqual(seen, (0..<7).map { items[$0 % 3].id }, "last leads to first")
            }
            playlist.deactivatePlaylist(id: id)
            library.stop()
        }
        XCTAssertEqual(exports.most, 1)
    }

    // MARK: Changes of the list and the settings

    func testListAndModeAndIntervalChangesKeepOrReplaceThePreparation() async throws {
        let items = [try await video("a"), try await video("b"), try await video("c")]
        let spare = try await video("d")
        let (library, playlist, id) = try make(items + [spare], interval: 900, members: 3)
        try await start(playlist, id, items[0], library, ahead: .hold)
        try await wait("b") { self.exports.count == 2 }
        // The next entry stays the same: nothing starts anew.
        try playlist.add(spare.id, to: id)
        try playlist.setInterval(60, for: id)
        try playlist.move(spare.id, by: -1, in: id)
        try await settle()
        XCTAssertEqual(library.lookAheadWallpaperID, items[1].id)
        XCTAssertEqual(exports.count, 2)
        // Removed: the new next entry is prepared instead.
        try playlist.remove(items[1].id, from: id)
        try await wait("d") { self.exports.count == 3 }
        XCTAssertEqual(library.lookAheadWallpaperID, spare.id)
        // Reordered: again the new next one.
        try playlist.move(spare.id, by: 1, in: id)
        try await wait("c") { library.lookAheadWallpaperID == items[2].id }
        try playlist.setPlaybackMode(playlistID: id, mode: .shuffle)
        try await wait("shuffled") { library.lookAheadWallpaperID == spare.id }
        // Only the shown entry would remain after these: nothing is prepared.
        try playlist.remove(spare.id, from: id)
        try playlist.remove(items[2].id, from: id)
        try await wait("single") { library.lookAheadWallpaperID == nil }
        try await settle()
        XCTAssertEqual(exports.most, 1)
        XCTAssertEqual(exports.running, 0)
        XCTAssertEqual(folders(), [])
        XCTAssertEqual(library.active?.id, items[0].id)
    }

    func testRapidProfileChangesEndWithTheLatestProfileAndOtherSettingsKeepIt() async throws {
        let (first, second) = (try await video("a"), try await video("b"))
        let (library, playlist, id) = try make([first, second], interval: 900)
        try await start(playlist, id, first, library, ahead: .hold)
        try await wait("look-ahead") { self.exports.count == 2 }
        library.sceneFPS = 24
        library.sceneRenderResolution = .standard
        try await settle()
        XCTAssertEqual(exports.count, 2, "settings outside the cache key change nothing")
        exports.mode = .real
        for value: QualityProfile in [.balanced, .eco, .balanced, .eco, .balanced] {
            library.profile = value
            try await Task.sleep(for: .milliseconds(5))
        }
        try await wait("latest") { library.lookAheadFile != nil && !library.preparing }
        try await settle()
        XCTAssertEqual(library.lookAheadWallpaperID, second.id)
        XCTAssertEqual(exports.most, 1)
        XCTAssertEqual(folders(), [])
        let count = exports.count
        clock.advance(900)
        try await shows(second, library, playlist)
        XCTAssertEqual(library.renderers.first?.profile, .balanced)
        XCTAssertTrue(library.usingOptimizedVideo)
        try await wait("next") { library.lookAheadFile != nil }
        XCTAssertEqual(exports.count, count)
    }

    // MARK: Interruptions

    func testPausesSleepDisplayLossAndMemoryPressureEndAndResumeIt() async throws {
        let (first, second) = (try await video("a"), try await video("b"))
        let (library, playlist, id) = try make([first, second], interval: 900)
        try await start(playlist, id, first, library, ahead: .hold)
        try await wait("look-ahead") { self.exports.count == 2 }
        // A changed display does not touch a file preparation.
        screen.resize(800, 450, scale: 1)
        library.displaysChanged()
        try await settle()
        library.displaysChanged()
        try await settle()
        XCTAssertEqual(exports.count, 2)
        let pauses: [(String, () -> Void, () -> Void)] = [
            ("manual", { library.manuallyPaused = true }, { library.manuallyPaused = false }),
            (
                "display sleep", { library.screenSleep() },
                {
                    library.screenWake()
                    library.finishWakeTransition()
                }
            ),
            (
                "system sleep", { library.systemSleep() },
                {
                    library.systemWake()
                    library.finishWakeTransition()
                }
            ),
            (
                "display loss",
                { [unowned self] in
                    screens = []
                    library.displaysChanged()
                },
                { [unowned self] in
                    screens = [screen]
                    library.displaysChanged()
                }
            ),
        ]
        var count = 2
        for (label, begin, end) in pauses {
            begin()
            try await wait(label) {
                library.lookAheadWallpaperID == nil && self.exports.running == 0
            }
            try await settle()
            XCTAssertEqual(exports.count, count, label)
            XCTAssertEqual(folders(), [], label)
            end()
            count += 1
            try await wait("resumed " + label) { self.exports.count == count }
            XCTAssertEqual(library.lookAheadWallpaperID, second.id, label)
        }
        library.handleCriticalMemoryPressure()
        try await wait("pressure") { library.lookAheadWallpaperID == nil }
        XCTAssertEqual(playlist.activePlaylistID, id)
        XCTAssertEqual(exports.most, 1)
    }

    func testAPauseWhileADueChangeWaitsResumesItOnce() async throws {
        let (first, second) = (try await video("a"), try await video("b"))
        let (library, playlist, id) = try make([first, second], interval: 5)
        try await start(playlist, id, first, library, ahead: .hold)
        try await wait("look-ahead") { self.exports.count == 2 }
        clock.advance(5)
        try await wait("due") { library.preparing }
        library.manuallyPaused = true
        try await wait("paused") { self.exports.running == 0 && !library.preparing }
        try await settle()
        XCTAssertEqual(exports.count, 2)
        XCTAssertNil(library.lookAheadWallpaperID)
        exports.mode = .real
        library.manuallyPaused = false
        try await shows(second, library, playlist)
        try await wait("next") { library.lookAheadFile != nil }
        XCTAssertEqual(exports.count, 3, "one resumed preparation, not two")
        XCTAssertEqual(exports.most, 1)
    }

    // MARK: Ending

    func testEndingStoppingChoosingAndDeletingEndThePreparation() async throws {
        let (first, second) = (try await video("a"), try await video("b"))
        let (other, third) = (try await video("c"), try await video("d"))
        let still = try picture("p")
        for action in ["end", "stop", "manual", "delete"] {
            exports.mode = .real
            let (library, playlist, id) = try make(
                [first, second, other, third, still], interval: 900, members: 2,
                cache: "cache-" + action)
            try await start(playlist, id, first, library, ahead: .hold)
            try await wait(action) { self.exports.running == 1 }
            switch action {
            case "end": playlist.deactivatePlaylist(id: id)
            case "stop": library.stop()
            case "manual": _ = library.apply(still)
            default: library.remove(second)
            }
            try await wait(action + " ended") {
                library.lookAheadWallpaperID == nil && self.exports.running == 0
                    && !library.preparing
            }
            if action == "delete" {
                try await wait("deleted") { !library.items.contains { $0.id == second.id } }
            }
            try await settle()
            XCTAssertNil(library.lookAheadWallpaperID, action)
            XCTAssertEqual(folders("cache-" + action), [], action)
            XCTAssertEqual(copies("cache-" + action).count, 1, action + ": nothing published late")
            XCTAssertEqual(
                library.active?.id,
                action == "stop" ? nil : action == "manual" ? still.id : first.id, action)
            playlist.shutdown()
            library.stop()
            exports.releaseAll()
        }
    }

    func testChoosingTheVideoBeingPreparedUsesThatPreparation() async throws {
        let (first, second) = (try await video("a"), try await video("b"))
        let (library, playlist, id) = try make([first, second], interval: 900)
        try await start(playlist, id, first, library, ahead: .hold)
        try await wait("look-ahead") { self.exports.count == 2 }
        let request = library.apply(second)
        try await settle()
        XCTAssertEqual(exports.count, 2)
        exports.release()
        let outcome = await request.outcome
        guard case .accepted = outcome else { return XCTFail("\(outcome)") }
        XCTAssertNil(playlist.activePlaylistID)
        XCTAssertEqual(exports.count, 2)
    }

    func testCancellingAnotherActivationPreparesTheRunningListAgain() async throws {
        let items = [
            try await video("a"), try await video("b"), try await video("c"),
            try await video("d"),
        ]
        let (library, playlist, id) = try make(items, interval: 900, members: 2)
        let other = try playlist.createPlaylist(name: "other")
        for item in items.suffix(2) { try playlist.add(item.id, to: other) }
        try await start(playlist, id, items[0], library, ahead: .hold)
        try await wait("b") { self.exports.count == 2 }
        playlist.activatePlaylist(id: other)
        try await wait("c") { self.exports.count == 3 && library.preparing }
        XCTAssertNil(library.lookAheadWallpaperID)
        playlist.deactivatePlaylist(id: other)
        try await wait("b again") { self.exports.count == 4 }
        XCTAssertEqual(library.lookAheadWallpaperID, items[1].id)
        XCTAssertEqual(library.active?.id, items[0].id)
        XCTAssertEqual(exports.most, 1)
    }

    func testClearingTheCacheIsNotRefilledBeforeTheNextAdoption() async throws {
        let (first, second) = (try await video("a"), try await video("b"))
        let (library, playlist, id) = try make([first, second], interval: 900)
        try await start(playlist, id, first, library)
        try await wait("copy") { library.lookAheadFile != nil }
        let copy = try XCTUnwrap(library.lookAheadFile)
        // The finished copy is kept by trimming, and released with the playlist.
        try VideoOptimizer(directory: cache()).trim(to: 0, excluding: library.usedVideoURLs)
        XCTAssertTrue(FileManager.default.fileExists(atPath: copy.path))
        XCTAssertEqual(library.usedVideoURLs.count, 2)
        library.clearCache()
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
        library.manuallyPaused = true
        library.manuallyPaused = false
        try playlist.setInterval(5, for: id)
        try await settle()
        XCTAssertNil(library.lookAheadWallpaperID)
        XCTAssertEqual(exports.count, 2)
        clock.advance(5)
        try await shows(second, library, playlist)
        try await wait("resumed") { library.lookAheadWallpaperID == first.id }
        playlist.deactivatePlaylist(id: id)
        try await wait("released") { library.usedVideoURLs.count == 1 }
    }

    func testBackupRestoreAndQuitEndThePreparation() async throws {
        let (first, second) = (try await video("a"), try await video("b"))
        for action in ["backup", "restore", "quit"] {
            exports.mode = .real
            let (library, playlist, id) = try make(
                [first, second], interval: 900, cache: "cache-" + action)
            try await start(playlist, id, first, library, ahead: .hold)
            try await wait(action) { self.exports.running == 1 }
            switch action {
            case "backup":
                let lease = try maintenance.reserve(.backup)
                try await wait("ended") {
                    library.lookAheadWallpaperID == nil && self.exports.running == 0
                }
                XCTAssertEqual(folders("cache-" + action), [])
                lease.finish()
                try await wait("again") { self.exports.running == 1 }
                XCTAssertEqual(library.lookAheadWallpaperID, second.id)
            case "restore":
                await playlist.shutdownAndDrainForMaintenance()
                await library.stopAndDrainForMaintenance()
            default:
                library.prepareToQuit()
                let ended = await library.finishVideoPreparations()
                XCTAssertTrue(ended)
            }
            if action != "backup" {
                XCTAssertNil(library.lookAheadWallpaperID, action)
                XCTAssertEqual(exports.running, 0, action)
                XCTAssertEqual(folders("cache-" + action), [], action)
                XCTAssertEqual(copies("cache-" + action).count, 1, action)
            }
            playlist.shutdown()
            library.stop()
            await library.finishVideoPreparations()
            exports.releaseAll()
        }
    }

    // MARK: Failures

    func testAFailedPreparationIsTriedExactlyOnceMoreWhenDue() async throws {
        let (first, second) = (try await video("a"), try await video("b"))
        let (library, playlist, id) = try make([first, second], interval: 900)
        try await start(playlist, id, first, library, ahead: .fail)
        try await wait("failed") { self.exports.count == 2 && library.lookAheadWallpaperID == nil }
        let shown = try XCTUnwrap(library.renderers.first)
        library.manuallyPaused = true
        library.manuallyPaused = false
        try playlist.setInterval(60, for: id)
        try await settle()
        XCTAssertEqual(exports.count, 2, "no retry ahead of time")
        XCTAssertNil(library.message)
        XCTAssertNil(playlist.presentedError)
        clock.advance(60)
        try await wait("error") { playlist.presentedError != nil }
        try await settle()
        XCTAssertEqual(exports.count, 3)
        XCTAssertEqual(library.active?.id, first.id)
        XCTAssertFalse(shown.stopped)
        XCTAssertNil(playlist.activePlaylistID)
        XCTAssertNil(library.lookAheadWallpaperID)
        XCTAssertEqual(folders(), [])
    }

    func testAPreparationThatFailsAfterItWasTakenOverIsTriedOnce() async throws {
        let (first, second) = (try await video("a"), try await video("b"))
        let (library, playlist, id) = try make([first, second], interval: 5)
        try await start(playlist, id, first, library, ahead: .holdThenFail)
        try await wait("look-ahead") { self.exports.count == 2 }
        clock.advance(5)
        try await wait("due") { library.preparing }
        exports.mode = .real
        exports.release()
        try await shows(second, library, playlist)
        try await wait("next") { library.lookAheadFile != nil }
        XCTAssertEqual(exports.count, 3)
        XCTAssertNil(playlist.presentedError)
    }

    /// Stands for an export that AVFoundation never finishes, not even after it
    /// was cancelled.
    func testAPreparationThatNeverEndsBlocksNothingForGood() async throws {
        let (first, second) = (try await video("a"), try await video("b"))
        let still = try picture("p")
        let (library, playlist, id) = try make(
            [first, second, still], interval: 5, members: 2, limit: .milliseconds(200))
        try await start(playlist, id, first, library, ahead: .never)
        try await wait("stuck") { self.exports.count == 2 }
        exports.mode = .real
        let shown = try XCTUnwrap(library.renderers.first)
        clock.advance(5)
        try await wait("due") { library.preparing }
        try await settle()
        // The due change waits with the shown wallpaper; no limit ends an export.
        XCTAssertFalse(shown.stopped)
        XCTAssertEqual(exports.count, 2)
        // A choice by hand is carried out although the export never ends.
        let request = library.apply(still)
        let outcome = await request.outcome
        guard case .accepted = outcome else { return XCTFail("\(outcome)") }
        XCTAssertNil(playlist.activePlaylistID)
        XCTAssertNil(library.lookAheadWallpaperID)
        // A later preparation of the same file works.
        let later = library.apply(second)
        let result = await later.outcome
        guard case .accepted = result else { return XCTFail("\(result)") }
        XCTAssertEqual(exports.count, 3)
        // The stuck one ends late: it publishes nothing.
        let before = copies()
        exports.releaseAll()
        try await wait("late file") { self.exports.lateFiles == 1 && self.folders().isEmpty }
        XCTAssertEqual(copies(), before)
        XCTAssertEqual(folders(), [])
    }

    func testStopDeletionRestoreAndQuitDoNotWaitForeverForAStuckPreparation() async throws {
        let (first, second) = (try await video("a"), try await video("b"))
        for (index, action) in ["stop", "delete", "restore", "quit"].enumerated() {
            exports.mode = .real
            let (library, playlist, id) = try make(
                [first, second], interval: 900, limit: .milliseconds(200), cache: "cache-" + action)
            try await start(playlist, id, first, library, ahead: .never)
            try await wait(action) {
                library.lookAheadWallpaperID != nil && self.exports.running > 0
            }
            let began = ContinuousClock.now
            switch action {
            case "stop":
                library.stop()
                await library.finishVideoPreparations()
            case "delete":
                library.remove(second)
                try await wait("deleted") { !library.items.contains { $0.id == second.id } }
            case "restore":
                await playlist.shutdownAndDrainForMaintenance()
                await library.stopAndDrainForMaintenance()
            default:
                library.prepareToQuit()
                await library.finishVideoPreparations()
            }
            XCTAssertLessThan(ContinuousClock.now - began, .seconds(5), action)
            XCTAssertNil(library.lookAheadWallpaperID, action)
            XCTAssertEqual(copies("cache-" + action).count, 1, action)
            playlist.shutdown()
            library.stop()
            exports.releaseAll()
            // The released export really finishes late (one more per case), and only then
            // its own temporary folder is removed.
            try await wait("late file " + action) {
                self.exports.lateFiles == index + 1 && self.folders("cache-" + action).isEmpty
            }
            XCTAssertEqual(copies("cache-" + action).count, 1, action)
            XCTAssertEqual(folders("cache-" + action), [], action)
        }
    }

    // MARK: Support

    @MainActor final class Scheduler: PlaylistScheduling {
        var now: TimeInterval = 0
        private var alarms: [UUID: (TimeInterval, @MainActor () -> Void)] = [:]
        var count: Int { alarms.count }
        func schedule(after seconds: TimeInterval, _ action: @escaping @MainActor () -> Void)
            -> AnyCancellable
        {
            let id = UUID()
            alarms[id] = (now + seconds, action)
            return AnyCancellable { [weak self] in self?.alarms.removeValue(forKey: id) }
        }
        func advance(_ seconds: TimeInterval) {
            now += seconds
            for (id, alarm) in alarms where alarm.0 <= now {
                alarms.removeValue(forKey: id)
                alarm.1()
            }
        }
    }

    /// Stands between the optimizer and AVFoundation.
    @MainActor final class Exports {
        enum Mode { case real, hold, fail, holdThenFail, never }
        var mode = Mode.real
        /// Modes of the next calls, before `mode` applies.
        var script: [Mode] = []
        private(set) var count = 0
        private(set) var running = 0
        private(set) var most = 0
        private var permits = 0
        private(set) var lateFiles = 0
        private var stuck: [CheckedContinuation<Void, Never>] = []

        func release() { permits += 1 }
        func releaseAll() {
            mode = .real
            permits = 0
            let waiting = stuck
            stuck = []
            running -= waiting.count
            for continuation in waiting { continuation.resume() }
        }
        func run(_ session: AVAssetExportSession) async {
            count += 1
            running += 1
            most = max(most, running)
            let mode = script.isEmpty ? self.mode : script.removeFirst()
            if mode == .never {
                // It stays counted until released, and ignores the cancellation.
                await withCheckedContinuation { stuck.append($0) }
                // A late success: the file is really written after the cancellation.
                // The cancelled session itself must not be started again.
                guard
                    let late = AVAssetExportSession(
                        asset: session.asset, presetName: AVAssetExportPresetHEVCHighestQuality)
                else { return }
                late.videoComposition = session.videoComposition
                late.outputURL = session.outputURL
                late.outputFileType = .mp4
                await late.export()
                if late.status == .completed { lateFiles += 1 }
                return
            }
            defer { running -= 1 }
            if mode == .hold || mode == .holdThenFail {
                while permits == 0 {
                    if Task.isCancelled { return }
                    try? await Task.sleep(for: .milliseconds(5))
                }
                // Releasing never starts a session that was cancelled meanwhile.
                if Task.isCancelled { return }
                permits -= 1
            }
            if mode == .fail || mode == .holdThenFail { return }
            await session.export()
        }
    }

    func cache(_ name: String = "Video cache") -> URL {
        store.root.appendingPathComponent(name)
    }
    func entries(_ name: String) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: cache(name).path)) ?? []
    }
    func folders(_ name: String = "Video cache") -> [String] {
        entries(name).filter { $0.hasSuffix(".exporting") }
    }
    func copies(_ name: String = "Video cache") -> [String] {
        entries(name).filter { $0.hasSuffix(".mp4") }.sorted()
    }

    /// The first `members` items form the playlist.
    func make(
        _ items: [Wallpaper], interval: Int, members: Int? = nil,
        limit: Duration = .seconds(3), cache name: String = "Video cache"
    ) throws -> (Library, WallpaperPlaylist, UUID) {
        try store.save(items)
        maintenance = MaintenanceCoordinator()
        let directory = cache(name)
        let exports = exports!
        let library = Library(
            maintenance: maintenance, storage: store.storage, defaults: store.defaults,
            restoreOnLaunch: false, targetScreens: { [unowned self] in screens },
            rendererStart: { [unowned self] renderer, _ in
                built.append(renderer)
                renderer.setPaused(false)
            },
            makeVideoOptimizer: {
                VideoOptimizer(directory: directory, runExport: { await exports.run($0) })
            },
            copyEndLimit: limit)
        library.profile = .eco
        libraries.append(library)
        let playlist = WallpaperPlaylist(
            library: library,
            storage: store.root.appendingPathComponent(UUID().uuidString + ".json"),
            defaults: store.defaults, scheduler: clock, restoreOnLaunch: false,
            shuffle: { [unowned self] ids in
                shuffles += 1
                return ids.reversed()
            })
        playlists.append(playlist)
        let id = try playlist.createPlaylist(name: "list")
        for item in items.prefix(members ?? items.count) { try playlist.add(item.id, to: id) }
        try playlist.setInterval(interval, for: id)
        return (library, playlist, id)
    }
    func start(
        _ playlist: WallpaperPlaylist, _ id: UUID, _ first: Wallpaper, _ library: Library,
        ahead: Exports.Mode? = nil
    ) async throws {
        // The look-ahead starts together with the adoption, so its mode is set before.
        if let ahead {
            exports.script = [.real]
            exports.mode = ahead
        }
        playlist.activatePlaylist(id: id)
        try await shows(first, library, playlist)
    }
    func shows(
        _ item: Wallpaper, _ library: Library, _ playlist: WallpaperPlaylist,
        file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        try await wait("shows " + item.title, file: file, line: line) {
            library.active?.id == item.id && !library.preparing
                && playlist.state.playback?.currentWallpaperID == item.id
                && playlist.pendingWallpaperID == nil && playlist.pendingActivationID == nil
        }
    }
    func video(_ tag: String) async throws -> Wallpaper {
        // 48 FPS needs an own copy in Eco and Balanced.
        let source = try await videos.video(frames: 96, fps: 48)
        var item = try WallpaperImporter.resolve(
            store.file(tag + ".mp4", bytes: Data(contentsOf: source.url)))
        item.title = tag
        return item
    }
    func picture(_ tag: String) throws -> Wallpaper {
        try WallpaperImporter.resolve(
            store.file(
                tag + ".png",
                bytes: PausedSettingsChangeTests.Fixture.picture(width: 64, height: 36)
            ))
    }
    func gif(_ tag: String) throws -> Wallpaper {
        let source = try videos.gif()
        return try WallpaperImporter.resolve(
            store.file(tag + ".gif", bytes: Data(contentsOf: source.url)))
    }
    func page(_ tag: String) throws -> Wallpaper {
        let url = try store.file(tag + "/index.html", bytes: Data("<html>x</html>".utf8))
        return Wallpaper(
            title: tag, path: url.path, root: url.deletingLastPathComponent().path, kind: .web)
    }
    func settle() async throws { try await Task.sleep(for: .milliseconds(300)) }
    func wait(
        _ label: String, file: StaticString = #filePath, line: UInt = #line,
        until condition: () -> Bool
    ) async throws {
        for _ in 0..<1000 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        if !condition() {
            XCTFail(label, file: file, line: line)
            throw ImportFailure.message(label)
        }
    }
}
