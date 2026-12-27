import AppKit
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
}
