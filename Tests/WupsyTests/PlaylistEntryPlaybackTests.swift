import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

/// A double click on a playlist entry starts the playlist there or jumps to it.
/// Shares the simulated displays and the controllable export of the look-ahead tests.
extension PlaylistLookAheadTests {

    func testStartingAtAnyEntryContinuesInOrderFromThere() async throws {
        let items = [try picture("1"), try picture("2"), try picture("3")]
        for start in 0..<3 {
            let (library, playlist, id) = try make(items, interval: 60)
            playlist.play(items[start].id, in: id)
            XCTAssertEqual(playlist.pendingActivationID, id)
            XCTAssertTrue(playlist.isSwitchedOn(id))
            try await shows(items[start], library, playlist)
            XCTAssertEqual(playlist.activePlaylistID, id)
            for step in 1...3 {
                clock.advance(59)
                try await settle()
                XCTAssertEqual(library.active?.id, items[(start + step - 1) % 3].id)
                clock.advance(1)
                try await shows(items[(start + step) % 3], library, playlist)
            }
            playlist.deactivatePlaylist(id: id)
            library.stop()
        }
    }

    func testAJumpRestartsTheFullIntervalWhenTheEntryIsShown() async throws {
        let items = [
            try picture("1"), try picture("2"), try picture("3"), try await video("4"),
            try picture("5"),
        ]
        let (library, playlist, id) = try make(items, interval: 60)
        playlist.play(items[1].id, in: id)
        try await shows(items[1], library, playlist)
        clock.advance(45)
        let shown = try XCTUnwrap(library.renderers.first)
        exports.mode = .hold
        playlist.play(items[3].id, in: id)
        try await wait("preparing") { self.exports.running == 1 }
        clock.advance(10)
        try await settle()
        XCTAssertFalse(shown.stopped, "the shown wallpaper stays")
        XCTAssertEqual(library.active?.id, items[1].id)
        XCTAssertEqual(playlist.pendingWallpaperID, items[3].id)
        XCTAssertEqual(playlist.activePlaylistID, id)
        XCTAssertEqual(clock.count, 0, "no interval before the chosen entry is shown")
        // A second double click on the same entry changes nothing.
        playlist.play(items[3].id, in: id)
        try await settle()
        XCTAssertEqual(exports.count, 1)
        exports.mode = .real
        exports.release()
        try await shows(items[3], library, playlist)
        clock.advance(59)
        try await settle()
        XCTAssertEqual(library.active?.id, items[3].id, "nothing is left of the old interval")
        clock.advance(1)
        try await shows(items[4], library, playlist)
        for next in [0, 1, 2, 3] {
            clock.advance(60)
            try await shows(items[next], library, playlist)
        }
    }

    func testChoosingTheShownEntryOnlyRestartsItsInterval() async throws {
        let items = [try await video("a"), try await video("b"), try picture("c")]
        let (library, playlist, id) = try make(items, interval: 60)
        try await start(playlist, id, items[0], library, ahead: .hold)
        try await wait("look-ahead") { self.exports.count == 2 }
        let renderer = try XCTUnwrap(library.renderers.first)
        let player = try XCTUnwrap(renderer.player)
        clock.advance(45)
        playlist.play(items[0].id, in: id)
        try await settle()
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertTrue(renderer.player === player)
        XCTAssertEqual(built.count, 1)
        XCTAssertFalse(library.preparing)
        XCTAssertEqual(exports.count, 2, "the running look-ahead goes on")
        XCTAssertEqual(exports.running, 1)
        XCTAssertEqual(library.lookAheadWallpaperID, items[1].id)
        clock.advance(59)
        try await settle()
        XCTAssertNil(playlist.pendingWallpaperID)
        // A pending other change is dropped by choosing the shown entry again.
        clock.advance(1)
        try await wait("due") { library.preparing }
        playlist.play(items[0].id, in: id)
        try await wait("dropped") { !library.preparing && playlist.pendingWallpaperID == nil }
        exports.mode = .real
        try await wait("ahead again") { library.lookAheadFile != nil }
        XCTAssertTrue(library.renderers.first === renderer)
        XCTAssertEqual(library.active?.id, items[0].id)
        // Like every explicit request it ends a manual pause.
        library.manuallyPaused = true
        try await settle()
        playlist.play(items[0].id, in: id)
        try await wait("resumed") { !library.manuallyPaused && !playlist.suspended }
        XCTAssertEqual(built.count, 1)
        clock.advance(59)
        try await settle()
        XCTAssertEqual(library.active?.id, items[0].id)
        clock.advance(1)
        try await shows(items[1], library, playlist)
    }

    func testChoosingAnEntryOfAnotherPlaylistAndCancellingIt() async throws {
        let items = [
            try picture("1"), try picture("2"), try picture("3"), try picture("4"),
            try await video("5"),
        ]
        let (library, playlist, id) = try make(items, interval: 60, members: 2)
        let other = try playlist.createPlaylist(name: "other")
        for item in items.suffix(3) { try playlist.add(item.id, to: other) }
        try playlist.setInterval(300, for: other)
        playlist.play(items[0].id, in: id)
        try await shows(items[0], library, playlist)
        clock.advance(20)
        exports.mode = .hold
        playlist.play(items[4].id, in: other)
        try await wait("preparing") { self.exports.running == 1 }
        XCTAssertEqual(playlist.pendingActivationID, other)
        XCTAssertEqual(playlist.activePlaylistID, id)
        // Withdrawn: the previous playlist keeps its remaining time.
        playlist.deactivatePlaylist(id: other)
        try await wait("withdrawn") { self.exports.running == 0 && !library.preparing }
        XCTAssertEqual(playlist.activePlaylistID, id)
        clock.advance(39)
        try await settle()
        XCTAssertEqual(library.active?.id, items[0].id)
        clock.advance(1)
        try await shows(items[1], library, playlist)
        // Another entry of the pending playlist replaces the pending choice.
        playlist.play(items[4].id, in: other)
        try await wait("preparing") { self.exports.running == 1 }
        playlist.play(items[3].id, in: other)
        try await shows(items[3], library, playlist)
        XCTAssertEqual(playlist.activePlaylistID, other)
        // The video follows the chosen entry, so it is prepared ahead.
        try await wait("ahead") { self.exports.running == 1 }
        XCTAssertEqual(library.lookAheadWallpaperID, items[4].id)
        clock.advance(299)
        try await settle()
        XCTAssertEqual(library.active?.id, items[3].id)
        exports.mode = .real
        exports.release()
        clock.advance(1)
        try await shows(items[4], library, playlist)
        // A jump in the active playlist cancels a pending activation of the other one.
        exports.mode = .hold
        playlist.deactivatePlaylist(id: other)
        playlist.play(items[0].id, in: id)
        try await shows(items[0], library, playlist)
        try await VideoOptimizer(directory: cache()).trim(to: 0)
        playlist.play(items[4].id, in: other)
        try await wait("preparing") { self.exports.running == 1 && library.preparing }
        playlist.play(items[1].id, in: id)
        try await shows(items[1], library, playlist)
        XCTAssertNil(playlist.pendingActivationID)
        XCTAssertEqual(playlist.activePlaylistID, id)
    }

    func testRapidChoicesAndAChoiceDuringADueChangeEndWithTheLastOne() async throws {
        let items = [
            try picture("1"), try await video("2"), try await video("3"), try picture("4"),
            try await video("5"),
        ]
        let (library, playlist, id) = try make(items, interval: 60)
        try await start(playlist, id, items[0], library, ahead: .hold)
        try await wait("look-ahead") { self.exports.count == 1 }
        clock.advance(60)
        try await wait("due") { library.preparing }
        // During the due change and then in quick succession, all of them videos.
        for index in [2, 4, 2, 1, 4] {
            playlist.play(items[index].id, in: id)
            try await Task.sleep(for: .milliseconds(15))
        }
        try await settle()
        XCTAssertEqual(playlist.pendingWallpaperID, items[4].id)
        XCTAssertEqual(library.active?.id, items[0].id)
        exports.mode = .real
        exports.release()
        try await shows(items[4], library, playlist)
        try await settle()
        XCTAssertEqual(built.map(\.wallpaper.id), [items[0].id, items[4].id])
        XCTAssertEqual(exports.most, 1)
        XCTAssertEqual(folders(), [])
        XCTAssertNil(playlist.presentedError)
    }

    func testAChosenVideoUsesOrReplacesTheLookAheadAndTheFollowingOneIsPrepared() async throws {
        let items = [
            try await video("1"), try await video("2"), try await video("3"),
            try await video("4"), try await video("5"),
        ]
        let (library, playlist, id) = try make(items, interval: 900)
        try await start(playlist, id, items[0], library, ahead: .hold)
        try await wait("2") { self.exports.count == 2 }
        // The entry that is next anyway: its running preparation is taken over.
        playlist.play(items[1].id, in: id)
        try await settle()
        XCTAssertEqual(exports.count, 2)
        exports.release()
        try await shows(items[1], library, playlist)
        try await wait("3") { self.exports.count == 3 }
        XCTAssertEqual(library.lookAheadWallpaperID, items[2].id)
        // Further ahead: the preparation of 3 is cancelled, then 4 is prepared and 5.
        playlist.play(items[3].id, in: id)
        try await wait("4") { self.exports.count == 4 && self.exports.running == 1 }
        XCTAssertNil(library.lookAheadWallpaperID)
        exports.release()
        try await shows(items[3], library, playlist)
        try await wait("5") { self.exports.count == 5 }
        XCTAssertEqual(library.lookAheadWallpaperID, items[4].id)
        XCTAssertEqual(exports.most, 1)
        XCTAssertEqual(copies().count, 3, "finished copies are kept")
    }

    func testAFailingChoiceKeepsWhatWasShown() async throws {
        let good = [try picture("1"), try picture("2"), try picture("3")]
        let url = try store.file("broken.mp4", bytes: Data("no video".utf8))
        let broken = Wallpaper(
            title: "broken", path: url.path, root: url.deletingLastPathComponent().path,
            kind: .video)
        let (library, playlist, id) = try make(good + [broken], interval: 60, members: 2)
        let other = try playlist.createPlaylist(name: "other")
        for item in [good[2], broken] { try playlist.add(item.id, to: other) }
        // Inactive: nothing starts.
        playlist.play(broken.id, in: other)
        try await wait("failed") { playlist.presentedError != nil }
        XCTAssertNil(playlist.activePlaylistID)
        XCTAssertNil(library.active)
        playlist.play(good[0].id, in: id)
        try await shows(good[0], library, playlist)
        let renderer = try XCTUnwrap(library.renderers.first)
        // Another playlist: the previous one is restored.
        playlist.play(broken.id, in: other)
        try await wait("restored") {
            playlist.pendingActivationID == nil && playlist.activePlaylistID == id
        }
        XCTAssertEqual(library.active?.id, good[0].id)
        // Within the playing playlist: it goes on with the time that was left.
        try playlist.add(broken.id, to: id)
        try await wait("shown") { playlist.pendingWallpaperID == nil && !library.preparing }
        try playlist.setInterval(60, for: id)
        clock.advance(20)
        let current = try XCTUnwrap(library.renderers.first)
        playlist.play(broken.id, in: id)
        try await wait("failed") { playlist.pendingWallpaperID == nil }
        XCTAssertEqual(playlist.activePlaylistID, id)
        XCTAssertTrue(library.renderers.first === current)
        XCTAssertFalse(current.stopped)
        XCTAssertEqual(
            playlist.presentedError, ProductText.playlistJumpFailed.format(broken.title))
        clock.advance(39)
        try await settle()
        XCTAssertEqual(library.active?.id, good[0].id)
        clock.advance(1)
        try await shows(good[1], library, playlist)
        _ = renderer
    }

    func testInterruptionsKeepAChosenEntry() async throws {
        let items = [try picture("1"), try await video("2"), try picture("3")]
        let (library, playlist, id) = try make(items, interval: 60)
        library.profile = .original
        playlist.play(items[0].id, in: id)
        try await shows(items[0], library, playlist)
        library.profile = .eco
        exports.mode = .hold
        playlist.play(items[1].id, in: id)
        try await wait("preparing") { self.exports.running == 1 }
        library.screenSleep()
        try await wait("interrupted") { self.exports.running == 0 }
        try await settle()
        XCTAssertEqual(playlist.activePlaylistID, id)
        XCTAssertEqual(library.active?.id, items[0].id)
        exports.mode = .real
        library.screenWake()
        library.finishWakeTransition()
        try await shows(items[1], library, playlist)
        // Chosen during a manual pause: it resumes, as an activation does.
        library.manuallyPaused = true
        playlist.play(items[2].id, in: id)
        try await shows(items[2], library, playlist)
        XCTAssertFalse(library.manuallyPaused)
    }

    func testShuffleTakesTheChosenEntryAndContinuesItsRound() async throws {
        let items = try (1...5).map { try picture("\($0)") }
        let (library, playlist, id) = try make(items, interval: 60)
        try playlist.setPlaybackMode(playlistID: id, mode: .shuffle)
        func advance() async throws -> UUID {
            let before = library.active?.id
            clock.advance(60)
            try await wait("next") {
                library.active?.id != before && playlist.pendingWallpaperID == nil
                    && !library.preparing
            }
            return try XCTUnwrap(library.active?.id)
        }
        // Started at the third entry: the round holds all the others.
        playlist.play(items[2].id, in: id)
        try await shows(items[2], library, playlist)
        var round = [items[2].id]
        round.append(try await advance())
        let chosen = try XCTUnwrap(items.first { !round.contains($0.id) }).id
        playlist.play(chosen, in: id)
        try await wait("chosen") {
            library.active?.id == chosen && playlist.pendingWallpaperID == nil
        }
        XCTAssertEqual(playlist.definition(id)?.playbackMode, .shuffle)
        round.append(chosen)
        while round.count < 5 { round.append(try await advance()) }
        XCTAssertEqual(Set(round).count, 5, "the chosen entry does not come again in the round")
        let first = try await advance()
        XCTAssertNotEqual(first, round.last)
    }

    func testASingleEntryAndTheLibraryKeepTheirRules() async throws {
        let items = [try picture("1"), try picture("2"), try picture("3")]
        let (library, playlist, id) = try make(items, interval: 60, members: 1)
        playlist.play(items[0].id, in: id)
        try await settle()
        XCTAssertNil(playlist.activePlaylistID)
        XCTAssertNil(library.active)
        XCTAssertEqual(playlist.presentedError, ProductText.playlistMinimum.text)
        // An entry that is not a member does nothing.
        playlist.play(items[2].id, in: id)
        try playlist.add(items[1].id, to: id)
        playlist.play(items[2].id, in: id)
        XCTAssertNil(playlist.pendingActivationID)
        // Applying from the library still ends the playlist.
        playlist.play(items[1].id, in: id)
        try await shows(items[1], library, playlist)
        let outcome = await library.apply(items[2]).outcome
        guard case .accepted = outcome else { return XCTFail("\(outcome)") }
        XCTAssertNil(playlist.activePlaylistID)
        // The switch starts at the first entry as before.
        playlist.activatePlaylist(id: id)
        try await shows(items[0], library, playlist)
    }

    // MARK: Real clicks

    func testOnlyADoubleClickOnARowPlaysAlsoWhileEditingIsLocked() async throws {
        let items = [
            try picture("Alpha"), try picture("Beta"), try picture("Gamma"),
            try await video("Delta"),
        ]
        let (library, playlist, id) = try make(items, interval: 60, members: 3)
        let view = try await PlaylistViewProbe(id, library, playlist)
        defer { view.close() }
        try await view.click(1, count: 1)
        XCTAssertEqual(try view.marked(3), [1], "a single click marks the row")
        XCTAssertNil(playlist.pendingActivationID)
        XCTAssertNil(playlist.activePlaylistID)
        XCTAssertNil(library.active)
        XCTAssertNil(playlist.adoption)
        try await view.click(2, count: 1)
        XCTAssertEqual(try view.marked(3), [2], "only one row is marked")
        XCTAssertNil(library.active)
        try await view.click(1, count: 2)
        try await shows(items[1], library, playlist)
        XCTAssertEqual(playlist.activePlaylistID, id)
        try await settle()
        XCTAssertEqual(try view.marked(3), [1])
        // While another playlist is being activated, members are locked for editing.
        let other = try playlist.createPlaylist(name: "other")
        for item in [items[3], items[0]] { try playlist.add(item.id, to: other) }
        exports.mode = .hold
        playlist.activatePlaylist(id: other)
        try await wait("pending") { self.exports.running == 1 }
        XCTAssertFalse(playlist.canEditDefinition(id))
        try await settle()
        try await view.click(0, count: 1)
        XCTAssertEqual(try view.marked(3), [0])
        XCTAssertEqual(playlist.pendingActivationID, other, "a single click plays nothing")
        try await view.click(0, count: 2)
        try await shows(items[0], library, playlist)
        XCTAssertEqual(playlist.activePlaylistID, id)
        XCTAssertNil(playlist.pendingActivationID)
    }

    func testTheMarkFollowsEachShownEntryButNoPreparationOrClick() async throws {
        let items = [
            try picture("Alpha"), try picture("Beta"), try await video("Gamma"),
            try picture("Delta"),
        ]
        let (library, playlist, id) = try make(items, interval: 60)
        let view = try await PlaylistViewProbe(id, library, playlist)
        defer { view.close() }
        XCTAssertEqual(try view.marked(4), [], "opening an inactive playlist marks nothing")
        XCTAssertNil(library.active)
        // Started with the switch.
        playlist.activatePlaylist(id: id)
        try await shows(items[0], library, playlist)
        try await settle()
        XCTAssertEqual(try view.marked(4), [0])
        // A click elsewhere moves only the mark, and the interval goes on.
        clock.advance(40)
        try await view.click(3, count: 1)
        XCTAssertEqual(try view.marked(4), [3])
        XCTAssertEqual(library.active?.id, items[0].id)
        XCTAssertNil(playlist.pendingWallpaperID)
        clock.advance(19)
        try await settle()
        XCTAssertEqual(library.active?.id, items[0].id)
        exports.mode = .hold
        clock.advance(1)
        try await shows(items[1], library, playlist)
        try await wait("look-ahead") { self.exports.running == 1 }
        try await settle()
        XCTAssertEqual(try view.marked(4), [1], "preparing ahead does not move the mark")
        // A due change that is still preparing has not been shown yet.
        clock.advance(60)
        try await wait("due") { library.preparing }
        try await settle()
        XCTAssertEqual(try view.marked(4), [1])
        exports.mode = .real
        exports.release()
        try await shows(items[2], library, playlist)
        try await settle()
        XCTAssertEqual(try view.marked(4), [2])
        // A chosen video that still prepares is marked, the shown one stays current.
        playlist.deactivatePlaylist(id: id)
        library.stop()
        try await VideoOptimizer(directory: cache()).trim(to: 0)
        exports.mode = .hold
        try await view.click(1, count: 2)
        try await shows(items[1], library, playlist)
        try await view.click(2, count: 2)
        try await wait("preparing") { self.exports.running == 1 && library.preparing }
        try await settle()
        XCTAssertEqual(try view.marked(4), [2])
        XCTAssertEqual(library.active?.id, items[1].id)
        // Withdrawn: nothing else is shown, and the chosen mark may stay.
        try await view.click(1, count: 2)
        try await wait("withdrawn") {
            playlist.pendingWallpaperID == nil && !library.preparing
        }
        try await settle()
        XCTAssertEqual(try view.marked(4), [1])
        XCTAssertEqual(library.active?.id, items[1].id)
    }

    func testAFailureKeepsTheMarkAndRemovingOrReorderingKeepsItValid() async throws {
        let url = try store.file("broken.mp4", bytes: Data("no video".utf8))
        let broken = Wallpaper(
            title: "broken", path: url.path, root: url.deletingLastPathComponent().path,
            kind: .video)
        let items = [try picture("Alpha"), try picture("Beta"), try picture("Gamma"), broken]
        let (library, playlist, id) = try make(items, interval: 60)
        let view = try await PlaylistViewProbe(id, library, playlist)
        defer { view.close() }
        try await view.click(0, count: 2)
        try await shows(items[0], library, playlist)
        try await view.click(3, count: 2)
        try await wait("failed") {
            playlist.presentedError != nil && playlist.pendingWallpaperID == nil
        }
        try await settle()
        XCTAssertEqual(try view.marked(4), [3], "the explicit choice stays marked")
        XCTAssertEqual(library.active?.id, items[0].id)
        clock.advance(60)
        try await shows(items[1], library, playlist)
        try await settle()
        XCTAssertEqual(try view.marked(4), [1])
        try await view.click(2, count: 1)
        try playlist.move(items[2].id, by: -1, in: id)
        try playlist.move(items[2].id, by: -1, in: id)
        try await settle()
        XCTAssertEqual(try view.marked(4), [0], "the mark moves with its entry")
        try playlist.remove(items[2].id, from: id)
        try await settle()
        XCTAssertEqual(try view.marked(3), [])
        XCTAssertEqual(library.active?.id, items[1].id)
    }

    func testOpeningTheRunningPlaylistMarksTheShownEntryAlsoFarDown() async throws {
        let items = try (1...30).map { try picture("\($0)") }
        let (library, playlist, id) = try make(items, interval: 60)
        try playlist.setPlaybackMode(playlistID: id, mode: .shuffle)
        let other = try playlist.createPlaylist(name: "other")
        for item in items.prefix(3) { try playlist.add(item.id, to: other) }
        playlist.play(items[24].id, in: id)
        try await shows(items[24], library, playlist)
        let view = try await PlaylistViewProbe(id, library, playlist)
        XCTAssertEqual(try view.marked().count, 1, "the shown entry is scrolled into view")
        let top = try view.centers()
        // Later changes move the mark but never the list.
        for _ in 0..<3 {
            let before = library.active?.id
            clock.advance(60)
            try await wait("next") {
                library.active?.id != before && playlist.pendingWallpaperID == nil
                    && !library.preparing
            }
        }
        try await settle()
        let after = try view.centers()
        XCTAssertEqual(after.count, top.count)
        for (now, before) in zip(after, top) { XCTAssertEqual(now, before, accuracy: 2) }
        XCTAssertEqual(playlist.adoption?.wallpaperID, library.active?.id)
        XCTAssertEqual(playlist.adoption?.number, 4)
        view.close()
        // Another playlist marks nothing and leaves the playback alone.
        let shown = library.active?.id
        let second = try await PlaylistViewProbe(other, library, playlist)
        XCTAssertEqual(try second.marked(3), [])
        try await second.click(2, count: 1)
        XCTAssertEqual(try second.marked(3), [2])
        clock.advance(60)
        try await wait("next") {
            library.active?.id != shown && playlist.pendingWallpaperID == nil && !library.preparing
        }
        try await settle()
        XCTAssertEqual(try second.marked(3), [2], "the other playlist keeps its own mark")
        XCTAssertEqual(playlist.activePlaylistID, id)
        second.close()
    }

    func testAShuffledPlaybackMovesTheMarkAndItStaysWhenRotationEnds() async throws {
        let items = try ["Alpha", "Beta", "Gamma", "Delta"].map { try picture($0) }
        let (library, playlist, id) = try make(items, interval: 60)
        try playlist.setPlaybackMode(playlistID: id, mode: .shuffle)
        let view = try await PlaylistViewProbe(id, library, playlist)
        defer { view.close() }
        playlist.activatePlaylist(id: id)
        try await wait("first") { library.active != nil && playlist.pendingActivationID == nil }
        for _ in 0..<5 {
            try await settle()
            let shown = try XCTUnwrap(library.active?.id)
            XCTAssertEqual(try view.marked(4), [items.firstIndex { $0.id == shown }!])
            clock.advance(60)
            try await wait("next") {
                library.active?.id != shown && playlist.pendingWallpaperID == nil
                    && !library.preparing
            }
        }
        try await settle()
        let last = try view.marked(4)
        playlist.deactivatePlaylist(id: id)
        try await settle()
        XCTAssertEqual(try view.marked(4), last)
    }
}

/// The playlist page in a real window, driven by real mouse events. SwiftUI exposes
/// no usable elements for its rows here, so rows and marks are read from the drawing.
@MainActor private final class PlaylistViewProbe {
    private let host: NSHostingView<AnyView>
    private let window: NSWindow
    private var pumping: Task<Void, Never>?

    init(_ id: UUID, _ library: Library, _ playlist: WallpaperPlaylist) async throws {
        _ = NSApplication.shared
        playlist.select(id)
        let root = AnyView(
            WallpaperPlaylistView(playlistID: id).environmentObject(library)
                .environmentObject(playlist).frame(width: 900, height: 700))
        host = NSHostingView(rootView: root)
        window = NSWindow(
            contentRect: NSRect(x: 40, y: 40, width: 900, height: 700), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        // Posted events are only handled while the application pumps them.
        pumping = Task { @MainActor in
            while !Task.isCancelled {
                while let event = NSApp.nextEvent(
                    matching: .any, until: Date(), inMode: .default, dequeue: true)
                {
                    NSApp.sendEvent(event)
                }
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        try await Task.sleep(for: .milliseconds(600))
        host.layoutSubtreeIfNeeded()
    }

    func close() {
        pumping?.cancel()
        window.close()
    }

    private func drawing() throws -> NSBitmapImageRep {
        let picture = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        return picture
    }

    private func color(_ picture: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat) -> [CGFloat] {
        let scale = CGFloat(picture.pixelsWide) / host.bounds.width
        let color = picture.colorAt(x: Int(x * scale), y: Int(y * scale))?
            .usingColorSpace(.deviceRGB)
        return [color?.redComponent ?? 0, color?.greenComponent ?? 0, color?.blueComponent ?? 0]
    }

    /// The vertical centers of the rows, found by their bright thumbnails or marks.
    func centers() throws -> [CGFloat] {
        let picture = try drawing()
        var centers: [CGFloat] = []
        var first: CGFloat?
        for y in stride(from: CGFloat(0), to: host.bounds.height, by: 0.5) {
            if color(picture, 110, y).max()! > 0.4 {
                first = first ?? y
            } else if let start = first {
                if y - start > 20 { centers.append((start + y) / 2) }
                first = nil
            }
        }
        return centers
    }

    /// The rows drawn with a selection background, right of their titles.
    func marked(_ count: Int? = nil) throws -> [Int] {
        let picture = try drawing()
        let centers = try centers()
        if let count { XCTAssertEqual(centers.count, count, "rows with a thumbnail") }
        // Between the rows nothing is ever marked.
        return centers.indices.filter { index in
            let row = color(picture, 300, centers[index])
            let gap = color(picture, 300, centers[index] + 25)
            return zip(row, gap).contains { abs($0 - $1) > 0.06 }
        }
    }

    func click(_ row: Int, count: Int) async throws {
        let centers = try centers()
        let top = try XCTUnwrap(centers.indices.contains(row) ? centers[row] : nil)
        let location = NSPoint(x: 170, y: host.bounds.height - top)
        // Two separate clicks must not count as a double click.
        try await Task.sleep(for: .seconds(NSEvent.doubleClickInterval + 0.2))
        for number in 1...count {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(
                    NSEvent.mouseEvent(
                        with: type, location: location, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                        clickCount: number, pressure: type == .leftMouseDown ? 1 : 0))
                NSApp.postEvent(event, atStart: false)
            }
            try await Task.sleep(for: .milliseconds(60))
        }
        try await Task.sleep(for: .milliseconds(300))
    }
}
