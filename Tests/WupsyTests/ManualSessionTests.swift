import SwiftUI
import XCTest

@testable import Wupsy

@MainActor final class ManualSessionTests: XCTestCase {
    private let sources: [String: String] = [
        "ALPHA-DE.md":
            "# Alpha\n\nText.\n\n## Eins\n\nAbsatz.\n\n### Eins A\n\nAbsatz.\n\n## Zwei\n\nAbsatz.\n",
        "ALPHA-EN.md":
            "# Alpha\n\nText.\n\n## One\n\nParagraph.\n\n### One A\n\nParagraph.\n\n## Two\n\nParagraph.\n",
        "BETA-DE.md": "# Beta\n\n## Erster\n\nText.\n\n## Zweiter\n\nText.\n",
        "BETA-EN.md": "# Beta\n\n## First\n\nText.\n\n## Second\n\nText.\n",
    ]

    private lazy var manifest = ManualManifest(
        groups: [
            .init(
                id: "all", titles: [.de: "Alle", .en: "All"],
                chapters: [
                    .init(id: "alpha", files: [.de: "ALPHA-DE.md", .en: "ALPHA-EN.md"]),
                    .init(id: "beta", files: [.de: "BETA-DE.md", .en: "BETA-EN.md"]),
                ])
        ],
        contexts: [.init(id: "alpha.two", chapterID: "alpha", sections: [.de: "zwei", .en: "two"])])

    private var clock = Date(timeIntervalSince1970: 1_000)
    private var loads = 0

    private func defaults() -> UserDefaults {
        let name = testDomain("manual-session-tests")
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func session(
        defaults: UserDefaults? = nil, appLanguage: ManualLanguage = .en,
        openInBrowser: @escaping (URL) -> Void = { _ in }
    ) async -> ManualSession {
        let manifest = self.manifest
        let sources = self.sources
        let session = ManualSession(
            manifest: manifest,
            loader: { chapter, language in
                guard let file = manifest.chapter(id: chapter)?.files[language],
                    let text = sources[file]
                else { throw ManualError.manifest("missing") }
                return try ManualParser(manifest: manifest).parse(markdown: text, file: file)
            },
            preferences: ManualPreferences(defaults: defaults ?? self.defaults()),
            appLanguage: appLanguage, now: { self.clock }, openInBrowser: openInBrowser)
        await session.settle()
        return session
    }

    private func settled(_ session: ManualSession, _ action: () -> Void) async {
        action()
        await session.settle()
    }

    // MARK: Start

    func testStartsAtTheFirstChapterInTheAppLanguageAndStoresIt() async throws {
        let defaults = defaults()
        let first = await session(defaults: defaults, appLanguage: .de)
        XCTAssertEqual(first.chapterID, "alpha")
        XCTAssertEqual(first.language, .de)
        XCTAssertEqual(first.document?.title, "Alpha")
        XCTAssertEqual(first.title(of: "beta"), "Beta")
        XCTAssertFalse(first.canGoBack)
        XCTAssertEqual(first.scrollRequest?.block, 0)
        // The stored choice wins over a later app language.
        let second = await session(defaults: defaults, appLanguage: .en)
        XCTAssertEqual(second.language, .de)
    }

    func testManualLanguageIsIndependentOfTheAppLanguageOnceChosen() async throws {
        let defaults = defaults()
        let session = await session(defaults: defaults, appLanguage: .de)
        await settled(session) { session.setLanguage(.en) }
        XCTAssertEqual(ManualPreferences(defaults: defaults).language, .en)
        let reopened = await self.session(defaults: defaults, appLanguage: .de)
        XCTAssertEqual(reopened.language, .en)
        XCTAssertEqual(reopened.document?.language, .en)
    }

    // MARK: Chapters, sections, history

    func testChapterNavigationAndHistory() async throws {
        let session = await session()
        await settled(session) { session.navigate(chapter: "beta") }
        XCTAssertEqual(session.chapterID, "beta")
        XCTAssertEqual(session.document?.chapterID, "beta")
        XCTAssertEqual(session.scrollRequest?.block, 0)
        XCTAssertEqual(session.history.count, 2)
        XCTAssertTrue(session.canGoBack)
        XCTAssertFalse(session.canGoForward)

        await settled(session) { session.goBack() }
        XCTAssertEqual(session.chapterID, "alpha")
        XCTAssertTrue(session.canGoForward)
        XCTAssertEqual(session.history.count, 2, "going back adds no entry")
        await settled(session) { session.goForward() }
        XCTAssertEqual(session.chapterID, "beta")
        XCTAssertEqual(session.history.count, 2, "going forward adds no entry")

        // A new step after going back drops the forward entries.
        await settled(session) { session.goBack() }
        await settled(session) { session.navigate(chapter: "alpha", anchor: "zwei") }
        XCTAssertFalse(session.canGoForward)
        XCTAssertEqual(session.history.count, 2)
    }

    func testUnknownChaptersAreIgnoredAndSameChapterAddsNoEntry() async throws {
        let session = await session()
        await settled(session) { session.navigate(chapter: "nope") }
        XCTAssertEqual(session.chapterID, "alpha")
        let serial = session.scrollRequest?.serial
        await settled(session) { session.navigate(chapter: "alpha") }
        XCTAssertEqual(session.history.count, 1)
        XCTAssertNotEqual(session.scrollRequest?.serial, serial, "it still scrolls to the start")
    }

    func testSectionNavigationScrollsToTheHeadingAndKeepsPositionInHistory() async throws {
        let session = await session()
        await settled(session) { session.navigate(section: "one-a") }
        XCTAssertEqual(session.scrollRequest?.block, 4)
        XCTAssertEqual(session.activeSection, "one-a")
        XCTAssertEqual(session.history.count, 2)

        // The same section again scrolls again, but adds no entry.
        let serial = session.scrollRequest?.serial
        await settled(session) { session.navigate(section: "one-a") }
        XCTAssertEqual(session.history.count, 2)
        XCTAssertNotEqual(session.scrollRequest?.serial, serial)

        await settled(session) { session.goBack() }
        XCTAssertEqual(session.scrollRequest?.block, 0)
        await settled(session) { session.goForward() }
        XCTAssertEqual(session.scrollRequest?.block, 4)
        XCTAssertEqual(session.activeSection, "one-a")
    }

    func testHistoryRemembersTheScrollPositionOfTheEntryThatWasLeft() async throws {
        let session = await session()
        clock = clock.addingTimeInterval(10)
        session.topBlockChanged(5)
        await settled(session) { session.navigate(chapter: "beta") }
        await settled(session) { session.goBack() }
        XCTAssertEqual(session.scrollRequest?.block, 5)
        XCTAssertEqual(session.activeSection, "one-a")
    }

    // MARK: Scrolling feedback

    func testScrollingUpdatesTheHighlightButNeverTheHistory() async throws {
        let session = await session()
        clock = clock.addingTimeInterval(10)
        for block in [1, 3, 5, 7] { session.topBlockChanged(block) }
        XCTAssertEqual(session.activeSection, "two")
        XCTAssertEqual(session.history.count, 1)
        XCTAssertEqual(session.history[0].block, 7)
        XCTAssertEqual(session.history[0].anchor, "two")
        XCTAssertFalse(session.canGoBack)
    }

    func testPositionReportsRightAfterAJumpAreIgnored() async throws {
        let session = await session()
        await settled(session) { session.navigate(section: "two") }
        // The jump itself reports the position it lands on; that must not steer back.
        session.topBlockChanged(4)
        XCTAssertEqual(session.activeSection, "two")
        clock = clock.addingTimeInterval(ManualSession.jumpSettleTime + 0.1)
        session.topBlockChanged(4)
        XCTAssertEqual(session.activeSection, "one-a")
        session.topBlockChanged(-3)
        session.topBlockChanged(500)
        XCTAssertEqual(session.activeSection, "one-a")
    }

    // MARK: Links

    func testLinksNavigateAndNonNavigableLinksDoNothing() async throws {
        let session = await session()
        await settled(session) { session.open(.sameDocument(anchor: "two")) }
        XCTAssertEqual(session.scrollRequest?.block, 6)
        await settled(session) {
            session.open(.chapter(id: "beta", language: .en, anchor: "second"))
        }
        XCTAssertEqual(session.chapterID, "beta")
        XCTAssertEqual(session.scrollRequest?.block, 3)
        let before = session.history.count
        for target: ManualLinkTarget in [
            .technical(path: "docs/X.md"), .external(url: "https://example.com"),
            .invalid(.empty),
        ] {
            await settled(session) { session.open(target) }
        }
        XCTAssertEqual(session.history.count, before)
        XCTAssertEqual(session.chapterID, "beta")
    }

    func testWebLinksOpenInTheBrowserAndLeaveTheManualWhereItIs() async throws {
        var opened: [String] = []
        let session = await session(openInBrowser: { opened.append($0.absoluteString) })
        await settled(session) { session.navigate(section: "two") }
        clock += 1
        session.topBlockChanged(7)
        let history = session.history
        let request = session.scrollRequest
        await settled(session) { session.open(.external(url: "https://example.com/a?b=c#d")) }
        XCTAssertEqual(opened, ["https://example.com/a?b=c#d"])
        // Only complete https addresses leave the manual.
        for address in [
            "http://example.com", "https:", "https:///x", "file:///etc/hosts", "mailto:a@b.c",
            "javascript:alert(1)", "wupsy-manual://link/0",
        ] {
            await settled(session) { session.open(.external(url: address)) }
        }
        XCTAssertEqual(opened.count, 1)
        XCTAssertEqual(session.history, history)
        XCTAssertEqual(session.historyIndex, history.count - 1)
        XCTAssertEqual(session.scrollRequest, request)
        XCTAssertEqual(session.chapterID, "alpha")
        XCTAssertEqual(session.language, .en)
        // The manual works on as before.
        await settled(session) { session.navigate(chapter: "beta") }
        await settled(session) { session.goBack() }
        XCTAssertEqual(session.chapterID, "alpha")
        XCTAssertEqual(session.scrollRequest?.block, 7)
    }

    func testLanguageLinksUseTheLanguageSwitchWithoutAnEntry() async throws {
        let session = await session()
        await settled(session) { session.navigate(section: "one-a") }
        let entries = session.history.count
        await settled(session) { session.open(.otherLanguage(language: .de, anchor: nil)) }
        XCTAssertEqual(session.language, .de)
        XCTAssertEqual(session.history.count, entries)
        XCTAssertEqual(session.activeSection, "eins-a")
    }

    func testAChapterLinkInAnotherLanguageSwitchesTheLanguage() async throws {
        let session = await session()
        await settled(session) {
            session.open(.chapter(id: "beta", language: .de, anchor: "zweiter"))
        }
        XCTAssertEqual(session.language, .de)
        XCTAssertEqual(session.chapterID, "beta")
        XCTAssertEqual(session.document?.language, .de)
        XCTAssertEqual(session.activeSection, "zweiter")
    }

    func testHelpContextsOpenTheirSectionInTheManualLanguage() async throws {
        let session = await session()
        await settled(session) { session.navigate(chapter: "beta") }
        await settled(session) { XCTAssertTrue(session.open(context: "alpha.two")) }
        XCTAssertEqual(session.chapterID, "alpha")
        XCTAssertEqual(session.activeSection, "two")
        XCTAssertFalse(session.open(context: "unknown"))
    }

    // MARK: Language

    func testLanguageSwitchKeepsChapterAndSectionWithoutAHistoryEntry() async throws {
        let session = await session()
        await settled(session) { session.navigate(section: "one-a") }
        let count = session.history.count
        await settled(session) { session.setLanguage(.de) }
        XCTAssertEqual(session.language, .de)
        XCTAssertEqual(session.document?.language, .de)
        XCTAssertEqual(session.chapterID, "alpha")
        XCTAssertEqual(session.activeSection, "eins-a")
        XCTAssertEqual(session.scrollRequest?.block, 4)
        XCTAssertEqual(session.history.count, count)
        XCTAssertEqual(session.history[session.historyIndex].language, .de)
        XCTAssertEqual(session.title(of: "beta"), "Beta")
        await settled(session) { session.setLanguage(.en) }
        XCTAssertEqual(session.activeSection, "one-a")
    }

    func testHistoryEntriesOfAnotherLanguageAreTranslatedWhenVisited() async throws {
        let session = await session()
        await settled(session) { session.navigate(section: "two") }
        await settled(session) { session.navigate(chapter: "beta") }
        await settled(session) { session.setLanguage(.de) }
        await settled(session) { session.goBack() }
        XCTAssertEqual(session.document?.language, .de)
        XCTAssertEqual(session.activeSection, "zwei")
        XCTAssertEqual(session.scrollRequest?.block, 6)
        await settled(session) { session.goForward() }
        XCTAssertEqual(session.chapterID, "beta")
        XCTAssertEqual(session.document?.language, .de)
    }

    func testLanguageSwitchesAreCheapForTheSameChapter() async throws {
        let session = await session()
        let titles = session.titles[.en]
        await settled(session) { session.setLanguage(.de) }
        XCTAssertEqual(session.titles[.en], titles)
        XCTAssertNotNil(session.titles[.de])
    }

    // MARK: Errors and release

    func testAChapterThatCannotBeLoadedIsReportedNotShownHalfway() async throws {
        let manifest = self.manifest
        let session = ManualSession(
            manifest: manifest, loader: { _, _ in throw ManualError.manifest("broken") },
            preferences: ManualPreferences(defaults: defaults()), appLanguage: .en)
        await session.settle()
        XCTAssertTrue(session.loadFailed)
        XCTAssertNil(session.document)
    }

    func testCancelReleasesTheDocument() async throws {
        let session = await session()
        XCTAssertNotNil(session.document)
        session.cancel()
        XCTAssertNil(session.document)
    }

    // MARK: Sidebars

    func testSidebarsAreIndependentAndRemembered() async throws {
        let defaults = defaults()
        let session = await session(defaults: defaults)
        XCTAssertTrue(session.showsChapters && session.showsOutline)
        session.showsChapters = false
        XCTAssertFalse(session.showsChapters)
        XCTAssertTrue(session.showsOutline)
        session.showsOutline = false
        session.showsChapters = true
        let reopened = await self.session(defaults: defaults)
        XCTAssertTrue(reopened.showsChapters)
        XCTAssertFalse(reopened.showsOutline)
    }

    // MARK: Layout and outline

    func testOutlineListsHeadingsOneToThree() async throws {
        let session = await session()
        let items = ManualOutline.items(of: try XCTUnwrap(session.document))
        XCTAssertEqual(items.map(\.id), ["alpha", "one", "one-a", "two"])
        XCTAssertEqual(items.map(\.level), [1, 2, 3, 2])
        XCTAssertEqual(items.map(\.block), [0, 2, 4, 6])
        let document = try XCTUnwrap(session.document)
        XCTAssertEqual(ManualOutline.activeItem(in: document, block: 3), "one")
        XCTAssertEqual(ManualOutline.activeItem(in: document, block: 99), "two")
    }

    func testSidebarsGiveWayToTheReadingAreaWithoutChangingTheChoice() {
        let wide = ManualWindowLayout.resolve(
            width: 1200, scale: 1, wantsChapters: true, wantsOutline: true)
        XCTAssertTrue(wide.showsChapters && wide.showsOutline)
        // The outline leaves first, then the chapter list.
        let medium = ManualWindowLayout.resolve(
            width: 720, scale: 1, wantsChapters: true, wantsOutline: true)
        XCTAssertTrue(medium.showsChapters)
        XCTAssertFalse(medium.showsOutline)
        let narrow = ManualWindowLayout.resolve(
            width: 560, scale: 1, wantsChapters: true, wantsOutline: true)
        XCTAssertFalse(narrow.showsChapters || narrow.showsOutline)
        // The larger the interface size, the earlier they leave.
        let large = ManualWindowLayout.resolve(
            width: 1200, scale: 1.5, wantsChapters: true, wantsOutline: true)
        XCTAssertFalse(large.showsOutline)
        // A sidebar that is not wanted stays away, a hidden one can be told it does not fit.
        let off = ManualWindowLayout.resolve(
            width: 1200, scale: 1, wantsChapters: false, wantsOutline: true)
        XCTAssertFalse(off.showsChapters)
        XCTAssertTrue(off.showsOutline)
        XCTAssertFalse(narrow.canShowChapters)
        XCTAssertTrue(wide.canShowChapters)
    }

    func testEveryWindowTextExistsInBothLanguages() {
        for language in ManualLanguage.allCases {
            for text in ManualText.allCases {
                let value = text.text(language: language)
                XCTAssertFalse(value.isEmpty)
                XCTAssertNotEqual(value, text.rawValue)
            }
        }
        XCTAssertEqual(ManualText.windowTitle.text(language: .de), "Wupsy-Handbuch")
        XCTAssertEqual(ManualText.windowTitle.text(language: .en), "Wupsy Manual")
        XCTAssertEqual(ProductText.manualMenu.localized(language: "de"), "Handbuch …")
    }
}

@MainActor final class ManualWindowLifecycleTests: XCTestCase {
    private var libraryRequests = 0

    private func makeWindow(frame: String) -> ManualWindow {
        _ = NSApplication.shared
        let name = testDomain("manual-window-tests")
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock {
            defaults.removePersistentDomain(forName: name)
            UserDefaults.standard.removeObject(forKey: "NSWindow Frame " + frame)
        }
        return ManualWindow(
            library: {
                self.libraryRequests += 1
                return try ManualLibrary(source: XCTUnwrap(ManualSource.bundled))
            }, preferences: ManualPreferences(defaults: defaults),
            appearance: WupsyAppearance(defaults: defaults), frameName: frame, activates: false)
    }

    func testNothingIsLoadedUntilTheManualIsOpened() {
        let manual = makeWindow(frame: "ManualTestNothing")
        XCTAssertFalse(manual.isOpen)
        XCTAssertNil(manual.session)
        XCTAssertEqual(libraryRequests, 0)
        XCTAssertFalse(ManualWindow.shared.isOpen)
    }

    func testOnlyOneWindowExistsAndOpeningAgainReusesIt() async throws {
        let manual = makeWindow(frame: "ManualTestSingle")
        manual.show()
        let first = try XCTUnwrap(manual.window)
        let session = try XCTUnwrap(manual.session)
        manual.show()
        manual.show(chapter: "editor")
        XCTAssertTrue(manual.window === first)
        XCTAssertTrue(manual.session === session)
        XCTAssertEqual(libraryRequests, 1)
        XCTAssertEqual(session.chapterID, "editor")
        XCTAssertEqual(
            NSApp.windows.filter {
                $0.isVisible && $0.title == ManualText.windowTitle.text(language: session.language)
            }
            .count, 1)
        manual.close()
    }

    func testClosingReleasesWindowViewSessionAndDocument() async throws {
        let manual = makeWindow(frame: "ManualTestRelease")
        weak var weakWindow: NSWindow?
        weak var weakSession: ManualSession?
        weak var weakView: NSView?
        do {
            manual.show()
            let session = try XCTUnwrap(manual.session)
            await session.settle()
            XCTAssertNotNil(session.document)
            weakWindow = manual.window
            weakSession = session
            weakView = manual.window?.contentView
            XCTAssertNotNil(weakView)
        }
        manual.close()
        XCTAssertFalse(manual.isOpen)
        XCTAssertNil(manual.window)
        XCTAssertNil(manual.session)
        for _ in 0..<40 where weakSession != nil || weakView != nil {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertNil(weakSession, "the session and its chapter are released")
        XCTAssertNil(weakView, "the SwiftUI view is released")
        // AppKit may keep the closed, empty window object for a moment; it must hold no content.
        XCTAssertNil(weakWindow?.contentView, "the closed window holds no content")
    }

    func testReopeningAfterCloseBuildsANewWindowWithTheRememberedLanguage() async throws {
        let manual = makeWindow(frame: "ManualTestReopen")
        manual.show()
        let first = try XCTUnwrap(manual.window)
        manual.session?.setLanguage(.de)
        manual.close()
        manual.show()
        XCTAssertFalse(manual.window === first)
        XCTAssertEqual(manual.session?.language, .de)
        XCTAssertEqual(manual.window?.title, "Wupsy-Handbuch")
        XCTAssertEqual(libraryRequests, 2)
        manual.close()
    }

    func testContextEntryPointOpensTheWindowAndReportsUnknownContexts() throws {
        let manual = makeWindow(frame: "ManualTestContext")
        manual.show(context: "does.not.exist")
        XCTAssertTrue(manual.isOpen)
        XCTAssertEqual(manual.session?.chapterID, "general")
        manual.close()
    }

    private func keyEvent(_ characters: String) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: 0, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0))
    }

    func testBackForwardAndCloseShortcuts() async throws {
        let manual = makeWindow(frame: "ManualTestKeys")
        manual.show()
        let window = try XCTUnwrap(manual.window as? ManualNSWindow)
        let session = try XCTUnwrap(manual.session)
        await session.settle()
        session.navigate(chapter: "editor")
        await session.settle()
        XCTAssertTrue(window.performKeyEquivalent(with: try keyEvent("[")))
        await session.settle()
        XCTAssertEqual(session.chapterID, "general")
        XCTAssertTrue(
            window.performKeyEquivalent(
                with: try keyEvent(String(UnicodeScalar(NSRightArrowFunctionKey)!))))
        await session.settle()
        XCTAssertEqual(session.chapterID, "editor")
        XCTAssertTrue(
            window.performKeyEquivalent(with: try keyEvent("]")), "nothing to go forward to")
        XCTAssertEqual(session.chapterID, "editor")
        let focusRequests = session.searchFocusRequest
        XCTAssertTrue(window.performKeyEquivalent(with: try keyEvent("f")), "⌘F focuses the search")
        XCTAssertEqual(session.searchFocusRequest, focusRequests + 1)
        XCTAssertTrue(window.performKeyEquivalent(with: try keyEvent("w")))
        XCTAssertFalse(manual.isOpen)
    }

    func testClosingWithAnActiveSearchReleasesTheSearchData() async throws {
        let manual = makeWindow(frame: "ManualTestSearchRelease")
        weak var weakSession: ManualSession?
        do {
            manual.show()
            let session = try XCTUnwrap(manual.session)
            await session.settle()
            session.searchText = "e"
            await session.settleSearch()
            XCTAssertTrue(session.holdsSearchData)
            weakSession = session
        }
        manual.close()
        for _ in 0..<40 where weakSession != nil {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertNil(weakSession, "session, search index and results are released")
    }

    /// The real events of a German keyboard: ⌘ß is characters "ß"; ⌘⇧ß (⌘?) is characters
    /// "/" with charactersIgnoringModifiers "?", flags ⌘⇧. Only the declaration of "/" with
    /// ⌘⇧ and no automatic localization fired for it on the real keyboard.
    func testHelpShortcutIsDeclaredLikeTheObservedRealEvent() {
        XCTAssertEqual(ManualShortcut.key, KeyEquivalent("/"))
        XCTAssertEqual(ManualShortcut.modifiers, [.command, .shift])
    }
}
