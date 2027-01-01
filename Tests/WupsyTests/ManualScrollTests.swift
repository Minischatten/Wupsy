import AppKit
import Combine
import XCTest

@testable import Wupsy

/// H6c: the checks of the preview script's `expectscroll` step, run on the real manual window
/// inside the test process: a jump to a section scrolls the reading area there, also across
/// chapters, within a chapter and when going back and forth repeatedly.
@MainActor final class ManualScrollTests: XCTestCase {
    private func open() async throws -> (window: NSWindow, session: ManualSession) {
        _ = NSApplication.shared
        let name = testDomain("manual-scroll-tests")
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let frame = "ManualScrollTest" + UUID().uuidString
        addTeardownBlock {
            defaults.removePersistentDomain(forName: name)
            UserDefaults.standard.removeObject(forKey: "NSWindow Frame " + frame)
        }
        let preferences = ManualPreferences(defaults: defaults)
        preferences.language = .en
        let manual = ManualWindow(
            preferences: preferences, appearance: WupsyAppearance(defaults: defaults),
            frameName: frame, activates: false)
        manual.show()
        let window = try XCTUnwrap(manual.window)
        window.setContentSize(NSSize(width: 1100, height: 700))
        window.makeKeyAndOrderFront(nil)
        let session = try XCTUnwrap(manual.session)
        await session.settle()
        addTeardownBlock { @MainActor in manual.close() }
        return (window, session)
    }

    private func reading(_ window: NSWindow) -> NSScrollView? {
        func scrollViews(_ view: NSView) -> [NSScrollView] {
            (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews)
        }
        return window.contentView.flatMap(scrollViews)?.max {
            ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0)
        }
    }

    /// Waits until the reading area is scrolled at least `points` (like `expectscroll:POINTS`).
    private func expectScroll(
        _ window: NSWindow, atLeast points: CGFloat, _ message: String,
        file: StaticString = #filePath, line: UInt = #line
    ) async throws -> CGFloat {
        var offset: CGFloat = 0
        for _ in 0..<60 {
            window.contentView?.layoutSubtreeIfNeeded()
            offset = reading(window)?.contentView.bounds.origin.y ?? 0
            if offset >= points { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertGreaterThanOrEqual(offset, points, message, file: file, line: line)
        return offset
    }

    private func settleScroll() async throws { try await Task.sleep(nanoseconds: 600_000_000) }

    func testJumpsScrollTheReadingAreaAcrossAndWithinChapters() async throws {
        let (window, session) = try await open()

        // From a search result in another chapter than the open one.
        session.navigate(chapter: "shortcuts")
        await session.settle()
        session.searchText = "interface size"
        await session.settleSearch()
        let hit = try XCTUnwrap(session.searchHits.first)
        XCTAssertNotEqual(hit.chapterID, "shortcuts")
        session.open(hit: hit)
        await session.settle()
        XCTAssertEqual(session.chapterID, hit.chapterID)
        _ = try await expectScroll(window, atLeast: 500, "result in another chapter")
        session.clearSearch()

        // The new chapter is found by its title and by a key combination.
        session.searchText = "keyboard shortcuts"
        await session.settleSearch()
        XCTAssertEqual(session.searchHits.first?.chapterID, "shortcuts")
        session.searchText = "⇧⌘P"
        await session.settleSearch()
        XCTAssertTrue(session.searchHits.contains { $0.chapterID == "shortcuts" })
        session.clearSearch()

        // Within the same chapter, to a later and then to an earlier section.
        session.navigate(chapter: "general")
        await session.settle()
        session.navigate(section: "frequently-asked-questions")
        let faq = try await expectScroll(window, atLeast: 1000, "later section, same chapter")
        XCTAssertEqual(session.activeSection, "frequently-asked-questions")
        session.navigate(section: "install-and-update")
        try await settleScroll()
        XCTAssertLessThan(reading(window)?.contentView.bounds.origin.y ?? faq, faq)
        XCTAssertEqual(session.activeSection, "install-and-update")

        // Repeated jumps between chapters, each to a concrete section.
        for _ in 0..<3 {
            session.navigate(chapter: "editor", anchor: "rejected-input")
            await session.settle()
            _ = try await expectScroll(window, atLeast: 1000, "editor, rejected input")
            session.navigate(chapter: "general", anchor: "frequently-asked-questions")
            await session.settle()
            _ = try await expectScroll(window, atLeast: 1000, "guide, FAQ")
            XCTAssertEqual(session.activeSection, "frequently-asked-questions")
        }

        // A chapter without anchor starts at the top again, and back returns to the section.
        session.navigate(chapter: "shortcuts")
        await session.settle()
        try await settleScroll()
        XCTAssertEqual(reading(window)?.contentView.bounds.origin.y ?? -1, 0, accuracy: 1)
        session.goBack()
        await session.settle()
        _ = try await expectScroll(window, atLeast: 1000, "back to the FAQ")
        XCTAssertEqual(session.chapterID, "general")
        session.goForward()
        await session.settle()
        XCTAssertEqual(session.chapterID, "shortcuts")
    }

    /// A chapter opened from the list right after a jump to a section used to start at the block
    /// number of that section instead of its beginning, if it had that many blocks.
    func testAChapterOpenedAfterASectionJumpStartsAtItsBeginning() async throws {
        let (window, session) = try await open()
        for (first, second) in [("particles", "general"), ("general", "editor"), ("rain", "slime")]
        {
            session.navigate(chapter: first)
            await session.settle()
            let document = try XCTUnwrap(session.document)
            let section = try XCTUnwrap(
                ManualOutline.items(of: document).last { $0.level == 2 }, first)
            session.navigate(section: section.id)
            _ = try await expectScroll(window, atLeast: 500, "section in \(first)")
            try await settleScroll()
            let block = try XCTUnwrap(session.scrollRequest?.block)

            session.navigate(chapter: second)
            await session.settle()
            try await settleScroll()
            XCTAssertGreaterThan(
                try XCTUnwrap(session.document).blocks.count, block,
                "\(second) needs the block, or the test proves nothing")
            XCTAssertEqual(
                reading(window)?.contentView.bounds.origin.y ?? -1, 0, accuracy: 1,
                "\(first) to \(second)")
        }
    }

    // MARK: Position reports of the chapter before

    /// Keeps the main thread busy once, right after the next jump has chosen its section, and
    /// collects every section that was active from then on.
    private func record(
        _ session: ManualSession, busy milliseconds: UInt32, _ jump: () async throws -> Void
    ) async throws -> [String?] {
        var seen: [String?] = []
        let watch = session.$activeSection.dropFirst().sink { section in
            if seen.isEmpty { usleep(milliseconds * 1000) }
            seen.append(section)
        }
        defer { watch.cancel() }
        try await jump()
        await session.settle()
        try await Task.sleep(for: .milliseconds(1000))
        return seen
    }

    /// The new chapter first reports the block at which the old one was. On a busy Mac that
    /// came after the time in which the session ignores reports, and marked a wrong section.
    func testALateReportOfTheOldChapterMarksNoSection() async throws {
        let (window, session) = try await open()
        session.navigate(chapter: "editor", anchor: "rejected-input")
        await session.settle()
        _ = try await expectScroll(window, atLeast: 1000, "editor")
        try await settleScroll()
        for delay: UInt32 in [0, 300, 550, 700, 1000] {
            for (chapter, anchor) in [
                ("general", "frequently-asked-questions"), ("editor", "rejected-input"),
            ] {
                let seen = try await record(session, busy: delay) {
                    session.navigate(chapter: chapter, anchor: anchor)
                }
                XCTAssertEqual(seen, [anchor], "\(delay) ms")
                XCTAssertEqual(session.history.last?.anchor, anchor, "\(delay) ms")
                _ = try await expectScroll(window, atLeast: 1000, "\(chapter), \(delay) ms")
            }
            // Back and forward, and the other language, are jumps as well.
            let back = try await record(session, busy: delay) { session.goBack() }
            XCTAssertEqual(back, ["frequently-asked-questions"], "back, \(delay) ms")
            let forward = try await record(session, busy: delay) { session.goForward() }
            XCTAssertEqual(forward, ["rejected-input"], "forward, \(delay) ms")
            for language in [ManualLanguage.de, .en] {
                let seen = try await record(session, busy: delay) { session.setLanguage(language) }
                let document = try XCTUnwrap(session.document)
                let block = try XCTUnwrap(session.scrollRequest?.block)
                XCTAssertEqual(document.language, language)
                XCTAssertEqual(
                    seen, [ManualOutline.activeItem(in: document, block: block)],
                    "\(language), \(delay) ms")
            }
        }
    }

    /// Turns the mouse wheel over the reading area, as a person does.
    private func scrollUp(_ view: NSScrollView) throws {
        let wheel = try XCTUnwrap(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 400, wheel2: 0,
                wheel3: 0))
        view.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: wheel)))
    }

    /// Jumps that interrupt each other, with a main thread that keeps stalling: only the last
    /// one counts. Scrolling afterwards is reported again.
    func testJumpsInARowEndAtTheLastOneAndScrollingIsReportedAgain() async throws {
        let (window, session) = try await open()
        for pause in [0, 20, 100, 160, 200] {
            let stalls = Task { @MainActor in
                while !Task.isCancelled {
                    usleep(120_000)
                    try? await Task.sleep(for: .milliseconds(5))
                }
            }
            for _ in 0..<2 {
                session.navigate(chapter: "editor", anchor: "rejected-input")
                try await Task.sleep(for: .milliseconds(pause))
                session.navigate(chapter: "general", anchor: "frequently-asked-questions")
                try await Task.sleep(for: .milliseconds(pause))
            }
            await session.settle()
            _ = try await expectScroll(window, atLeast: 1000, "pause \(pause)")
            try await Task.sleep(for: .milliseconds(1000))
            stalls.cancel()
            await stalls.value
            XCTAssertEqual(session.chapterID, "general")
            XCTAssertEqual(session.activeSection, "frequently-asked-questions", "pause \(pause)")
            XCTAssertEqual(session.history.last?.anchor, "frequently-asked-questions")

            // Jump once more and start to scroll up as soon as it has arrived.
            session.navigate(chapter: "editor", anchor: "rejected-input")
            await session.settle()
            session.navigate(chapter: "general", anchor: "frequently-asked-questions")
            await session.settle()
            _ = try await expectScroll(window, atLeast: 1000, "pause \(pause)")
            try await Task.sleep(for: .milliseconds(300))
            let count = session.history.count
            let scroll = try XCTUnwrap(reading(window))
            for _ in 0..<200 where scroll.contentView.bounds.origin.y > 0 {
                try scrollUp(scroll)
                try await Task.sleep(for: .milliseconds(20))
            }
            try await Task.sleep(for: .milliseconds(200))
            let document = try XCTUnwrap(session.document)
            let block = try XCTUnwrap(session.history.last?.block)
            XCTAssertLessThan(block, 5, "pause \(pause)")
            XCTAssertEqual(
                session.activeSection, ManualOutline.activeItem(in: document, block: block))
            XCTAssertEqual(session.history.count, count)
        }
    }
}
