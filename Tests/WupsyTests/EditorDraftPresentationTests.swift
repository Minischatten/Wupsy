import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

@MainActor final class EditorDraftPresentationTests: XCTestCase {
    typealias Text = EditorDraftText
    private var box: EditorDraftSandbox!
    private var manual: ManualDraftClock!
    private var library: DraftLibrary!
    private var defaults: UserDefaults!
    private var suite = ""
    private var presentation: EditorDraftPresentation!
    private var canOpen = true
    private var updateFirst = false
    private var questions: [NSAlert] = []
    private var openAnswer: () async -> EditorDraftPresentation.OpenChoice = { .cancel }
    private var discardAnswer = false
    private var notices: [String] = []
    private var revealed: [URL] = []
    private var window: EditorDraftWindow { presentation.window }
    private var offers: EditorDraftOffers { presentation.offers }

    override func setUp() async throws {
        _ = NSApplication.shared
        suite = "wupsy-draft-presentation-" + UUID().uuidString
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        box = try EditorDraftSandbox()
        manual = ManualDraftClock()
        library = DraftLibrary(box)
        try await library.fill()
        library.open(clock: manual.clock)
        present()
    }
    override func tearDown() async throws {
        presentation.window.close()
        presentation = nil
        library.windowError = nil
        library.coordinator.shutdown()
        await library.coordinator.finishTermination()
        library = nil
        box.delete()
        defaults.removePersistentDomain(forName: suite)
    }
    private func present() {
        presentation?.window.close()
        presentation = EditorDraftPresentation(
            offers: EditorDraftOffers(
                recovery: library.recovery, editors: library.coordinator, defaults: defaults),
            editors: library.coordinator,
            environment: .init(
                language: "en", canOpenWindow: { [unowned self] in canOpen },
                updateHasPriority: { [unowned self] in updateFirst },
                chooseOpening: { [unowned self] alert in
                    questions.append(alert)
                    return await openAnswer()
                },
                confirmDiscard: { [unowned self] alert, _ in
                    questions.append(alert)
                    return discardAnswer
                },
                notify: { [unowned self] in notices.append($0.messageText) },
                reveal: { [unowned self] in revealed.append($0) }, pause: .milliseconds(5)),
            window: EditorDraftWindow(
                appearance: WupsyAppearance(defaults: defaults), onScreen: false))
    }
    private func settle() async {
        await library.settle()
        await manual.advance(0, library.drafts)
        await library.settle()
    }
    /// Like a crash and a new launch.
    private func crash() async {
        await settle()
        await library.restart(clock: manual.clock)
        present()
    }
    /// Leaves one draft for each of the given wallpapers.
    private func interrupted(_ indices: [Int] = [0]) async throws -> [UUID] {
        for (window, index) in indices.enumerated() {
            try await library.coordinator.open(wallpaperID: library.items()[index].id)
            try library.change(0.5, window)
        }
        await manual.advance(2, library.drafts)
        await crash()
        return try box.store().draftIDs()
    }
    private func eventually(
        _ message: String = "", line: UInt = #line, _ condition: () throws -> Bool
    ) async throws {
        for _ in 0..<400 where try !condition() { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(try condition(), message, line: line)
    }

    // MARK: Appearing

    func testNoDraftsShowNoWindowButTheMenuDoes() async throws {
        await presentation.start().value
        XCTAssertFalse(window.isShown)
        XCTAssertEqual(offers.waiting, 0)
        presentation.show()
        XCTAssertTrue(window.isShown)
        XCTAssertEqual(window.lastArrival, .activate)
        XCTAssertEqual(presentation.content, .init())
        XCTAssertFalse(window.windowShouldClose(window.panel!))
        XCTAssertFalse(window.isShown)
    }

    func testAppearsOncePerDraftWithoutActivation() async throws {
        let policy = NSApp.activationPolicy()
        let id = try await interrupted()[0]
        await presentation.start().value
        XCTAssertTrue(window.isShown)
        XCTAssertEqual(window.lastArrival, .visible)
        XCTAssertEqual(window.panel?.hidesOnDeactivate, false)
        XCTAssertEqual(window.panel?.level, .normal)
        XCTAssertEqual(window.panel?.accessibilitySubrole(), .standardWindow)
        XCTAssertEqual(offers.entries.map(\.id), [id])
        let files = try box.contents()
        presentation.perform(.later)
        XCTAssertFalse(window.isShown)
        XCTAssertEqual(try box.contents(), files)

        await crash()
        await presentation.start().value
        XCTAssertFalse(window.isShown, "The same draft again.")
        XCTAssertEqual(offers.waiting, 1)
        presentation.show()
        XCTAssertNotEqual(window.panel?.accessibilitySubrole(), .standardWindow)

        // Restored and interrupted again: it is offered again.
        await presentation.restore(id)
        XCTAssertFalse(window.isShown, "Nothing is left.")
        await crash()
        await presentation.start().value
        XCTAssertTrue(window.isShown)
        XCTAssertEqual(NSApp.activationPolicy(), policy)
    }

    func testWaitsForTheUpdateResultAndForDialogs() async throws {
        _ = try await interrupted()
        var reviewed = false
        let review = Task {
            try? await Task.sleep(for: .milliseconds(40))
            reviewed = true
            updateFirst = true
        }
        let start = presentation.start(after: review)
        try await eventually { reviewed }
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertFalse(window.isShown, "The result of the installation comes first.")
        XCTAssertNil(defaults.object(forKey: "editorDraftsOffered"))
        canOpen = false
        updateFirst = false
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertFalse(window.isShown, "A dialog is open.")
        canOpen = true
        await start.value
        XCTAssertTrue(window.isShown)
        XCTAssertNotNil(defaults.object(forKey: "editorDraftsOffered"))
    }

    func testOpeningTheOverviewMeanwhileEndsTheWait() async throws {
        _ = try await interrupted()
        updateFirst = true
        let start = presentation.start()
        try await eventually { offers.needsAttention }
        presentation.show()
        presentation.perform(.later)
        updateFirst = false
        await start.value
        XCTAssertFalse(window.isShown)
    }

    func testUnavailableDraftsNeitherAppearNorCount() async throws {
        let id = try await interrupted()[0]
        let lock: EditorDraftFolder? = try box.store().open(id)
        await presentation.start().value
        XCTAssertFalse(window.isShown)
        XCTAssertEqual(offers.waiting, 0)
        presentation.show()
        XCTAssertEqual(offers.entries.map(\.state), [.inUse])
        XCTAssertEqual(offers.entries.map(\.canRestore), [false])
        XCTAssertEqual(offers.entries.map(\.canDiscard), [false])
        withExtendedLifetime(lock) {}
    }

    // MARK: Restoring and discarding

    func testSeveralDraftsAreHandledOneByOne() async throws {
        let ids = try await interrupted([0, 1])
        XCTAssertEqual(ids.count, 2)
        await presentation.start().value
        XCTAssertEqual(offers.waiting, 2)
        let first = offers.entries[0]
        let second = offers.entries[1]
        presentation.perform(.reveal(second.id))
        XCTAssertEqual(revealed, [second.folder])

        presentation.perform(.discard(first.id))
        try await eventually { self.questions.count == 1 }
        XCTAssertEqual(questions[0].buttons.map(\.title), ["Cancel", "Discard Draft"])
        XCTAssertTrue(questions[0].messageText.contains(first.title!))
        XCTAssertEqual(questions[0].informativeText, Text.discardDetail.text(language: "en"))
        XCTAssertEqual(offers.waiting, 2, "Not confirmed.")
        discardAnswer = true
        await presentation.discard(first.id)
        XCTAssertEqual(offers.entries.map(\.id), [second.id])
        XCTAssertTrue(window.isShown)
        await presentation.restore(second.id)
        XCTAssertFalse(window.isShown)
        XCTAssertEqual(library.windows.count, 1)
        XCTAssertNotNil(library.windows[0].document.restoration)
        XCTAssertEqual(notices, [])
        XCTAssertTrue(presentation.failures.isEmpty)
    }

    func testFailuresStayInTheRow() async throws {
        let id = try await interrupted()[0]
        await presentation.start().value
        var lock: EditorDraftFolder? = try box.store().open(id)
        XCTAssertNotNil(lock)
        await presentation.restore(id)
        XCTAssertEqual(presentation.content.failures, [id: .errorInUse])
        discardAnswer = true
        lock = nil
        // Found by the complete check only.
        let asset = box.folder(id).appendingPathComponent(
            "assets/" + (try box.ready(id)).info.resources[0].content.sha256)
        var bytes = try Data(contentsOf: asset)
        bytes[0] ^= 1
        try FileManager.default.removeItem(at: asset)
        try bytes.write(to: asset)
        await offers.refresh()
        await presentation.restore(id)
        XCTAssertEqual(presentation.content.failures, [id: .errorDamaged])
        XCTAssertTrue(window.isShown)
        XCTAssertTrue(library.windows.isEmpty)
        XCTAssertEqual(notices, [])
        await presentation.discard(id)
        XCTAssertFalse(window.isShown)
        XCTAssertEqual(try box.store().draftIDs(), [])
    }

    func testDraftNeverDisplacesOwnChangesOfTheOriginal() async throws {
        let item = try library.items()[0]
        let id = try await interrupted()[0]
        openAnswer = { .original }
        await presentation.start().value
        try await presentation.open(item)
        try library.change(0.8)
        await presentation.restore(id)
        XCTAssertEqual(presentation.content.failures, [id: .errorEdited])
        XCTAssertEqual(library.windows.count, 1)
        XCTAssertEqual(DraftLibrary.opacity(library.windows[0].document.state.workingModel), 0.8)
        XCTAssertTrue(try box.store().draftIDs().contains(id))
    }

    func testChangedOriginalGivesTwoDistinctEditors() async throws {
        let item = try library.items()[0]
        let id = try await interrupted()[0]
        try await library.coordinator.open(wallpaperID: item.id)
        try library.change(0.9)
        let saved = await library.windows[0].document.save()
        XCTAssertTrue(saved)
        await crash()
        await presentation.start().value
        XCTAssertEqual(offers.entries.map(\.state), [.ready(.changed)])
        await presentation.restore(id)
        XCTAssertEqual(library.windows.count, 2)
        let names = library.coordinator.openEditors.map(\.name)
        XCTAssertEqual(
            names.filter { $0.contains(Text.restoredName.format("").suffix(8)) }.count, 1)
        XCTAssertEqual(Set(names).count, 2)
        XCTAssertEqual(notices, [], "The row said so before.")
    }

    func testUnusableOriginalKeepsTheDraftRestorable() async throws {
        let item = try library.items()[0]
        let id = try await interrupted()[0]
        await presentation.start().value
        XCTAssertEqual(offers.entries.map(\.state), [.ready(.unchanged)])
        let project = try WSSExistingProjectResolver.resolve(item).root
        try Data("{".utf8).write(to: project.appendingPathComponent("scene.wss.json"))
        await presentation.restore(id)
        XCTAssertEqual(library.windows.count, 1)
        XCTAssertNotNil(library.windows[0].document.restoration)
        XCTAssertEqual(notices, [Text.originalFailedTitle.text(language: "en")])
    }

    // MARK: Opening a wallpaper

    func testOpeningAsksOnlyForAWallpaperWithADraft() async throws {
        let items = try library.items()
        let id = try await interrupted()[0]
        presentation.start()
        try await presentation.open(items[1])
        XCTAssertEqual(questions.count, 0)
        XCTAssertEqual(library.windows.count, 1)

        try await presentation.open(items[0])
        XCTAssertEqual(questions.count, 1)
        XCTAssertEqual(
            questions[0].buttons.map(\.title), ["Restore Draft", "Open Saved Original", "Cancel"])
        XCTAssertEqual(questions[0].buttons[2].keyEquivalent, "\u{1b}")
        XCTAssertEqual(library.windows.count, 1)

        let files = try box.contents()
        openAnswer = { .original }
        try await presentation.open(items[0])
        XCTAssertEqual(library.windows.count, 2)
        XCTAssertNil(library.windows[1].document.restoration)
        XCTAssertFalse(library.windows[1].document.isDirty)
        XCTAssertEqual(try box.contents(), files, "The draft stays.")
        // Its editor is only brought to the front.
        try await presentation.open(items[0])
        XCTAssertEqual(questions.count, 2)
        XCTAssertEqual(try box.store().draftIDs(), [id])
    }

    func testOpeningRestoresAndExplainsAFailure() async throws {
        let item = try library.items()[0]
        let id = try await interrupted()[0]
        await presentation.start().value
        presentation.perform(.later)
        var lock: EditorDraftFolder?
        openAnswer = { [unowned self] in
            lock = try? box.store().open(id)
            return .restore
        }
        try await presentation.open(item)
        XCTAssertNotNil(lock)
        lock = nil
        XCTAssertTrue(window.isShown)
        XCTAssertEqual(window.lastArrival, .activate)
        XCTAssertEqual(presentation.content.failures, [id: .errorInUse])
        openAnswer = { .restore }
        try await presentation.open(item)
        XCTAssertEqual(library.windows.count, 1)
        XCTAssertNotNil(library.windows[0].document.restoration)
    }

    func testASecondRequestDoesNotAskTwice() async throws {
        let item = try library.items()[0]
        _ = try await interrupted()
        var answer: CheckedContinuation<Void, Never>?
        openAnswer = {
            await withCheckedContinuation { answer = $0 }
            return .original
        }
        let first = Task { try await presentation.open(item) }
        try await eventually { answer != nil }
        try await presentation.open(item)
        XCTAssertEqual(questions.count, 1)
        XCTAssertTrue(library.windows.isEmpty)
        answer?.resume()
        try await first.value
        XCTAssertEqual(library.windows.count, 1)
    }

    // MARK: Editor

    func testEditorStatusFollowsTheBackupAndMarksARestoredDraft() async throws {
        let item = try library.items()[0]
        let id = try await interrupted()[0]
        await presentation.start().value
        await presentation.restore(id)
        await settle()
        let document = library.windows[0].document
        func subtitle() -> String {
            EditorDraftStatusModel.subtitle(
                restoration: document.restoration, status: document.draftStatus.status,
                isUnsaved: document.isDirty, language: "en")
        }
        XCTAssertEqual(document.draftStatus.status, .init(draft: .current))
        XCTAssertEqual(subtitle(), "Restored draft")
        try library.change(0.7)
        XCTAssertEqual(document.draftStatus.status?.draft, .outdated)
        XCTAssertEqual(subtitle(), "Restored draft")
        let saved = await document.save()
        XCTAssertTrue(saved)
        await settle()
        XCTAssertEqual(subtitle(), "")
        XCTAssertEqual(library.coordinator.openEditors.map(\.name), [item.title])
        XCTAssertEqual(document.draftStatus.status?.draft, EditorDraftStatus.Draft.none)
    }

    func testFullVolumeIsShownAndRecovers() async throws {
        var free = 0
        await library.restart(
            hooks: .init(allowsClones: false, freeSpace: { free }), clock: manual.clock)
        try await library.coordinator.open(wallpaperID: library.items()[0].id)
        try library.change(0.4)
        await manual.advance(3, library.drafts)
        let document = library.windows[0].document
        let status = try XCTUnwrap(document.draftStatus.status)
        XCTAssertEqual(status.draft, .none)
        let content = EditorDraftStatusContent(
            status, isUnsaved: document.isDirty, language: "en")
        XCTAssertTrue(content.isWarning)
        XCTAssertTrue(content.text.contains(Text.statusSpace.text(language: "en")), content.text)
        XCTAssertTrue(content.text.contains(Text.statusFailedNone.text(language: "en")))
        free = .max
        await manual.advance(600, library.drafts)
        XCTAssertEqual(document.draftStatus.status, .init(draft: .current))
    }

    func testStatusNeverClaimsMoreThanThereIs() {
        let error = EditorDraftError.storage(step: "write", code: ENOSPC)
        func text(
            _ draft: EditorDraftStatus.Draft, _ error: EditorDraftError? = nil,
            unsaved: Bool = true
        ) -> EditorDraftStatusContent {
            .init(.init(draft: draft, error: error), isUnsaved: unsaved, language: "en")
        }
        XCTAssertEqual(text(.current).text, Text.statusCurrent.text(language: "en"))
        XCTAssertEqual(text(.outdated).text, Text.statusOutdated.text(language: "en"))
        XCTAssertEqual(text(.none).text, Text.statusNone.text(language: "en"))
        for draft in [EditorDraftStatus.Draft.none, .outdated] {
            XCTAssertTrue(text(draft, error).isWarning)
            XCTAssertTrue(
                text(draft, .limit).text.contains(
                    Text.statusNoRetry.text(language: "en")))
        }
        XCTAssertTrue(
            text(.outdated, error).text.contains(Text.statusFailedOutdated.text(language: "en")))
        // Nothing unsaved: a failure does not matter to anybody.
        XCTAssertEqual(
            text(.none, error, unsaved: false).text, Text.statusSaved.text(language: "en"))
        XCTAssertFalse(text(.none, error, unsaved: false).isWarning)
        XCTAssertEqual(
            Text.reason(.storage(step: "open", code: EACCES)), .statusAccess)
        XCTAssertEqual(Text.failure(EditorDraftError.storage(step: "x", code: EROFS)), .errorAccess)
        XCTAssertNil(Text.failure(CancellationError()))
    }

    // MARK: Texts and layout

    func testTextsAndQuestionsInBothLanguages() {
        for text in EditorDraftText.allCases {
            let english = text.text(language: "en")
            let german = text.text(language: "de")
            XCTAssertNotEqual(english, "drafts." + text.rawValue)
            XCTAssertNotEqual(english, german, text.rawValue)
            for value in [english, german] {
                XCTAssertFalse(value.contains("errno"))
                // The draft is kept or updated; only the user saves.
                XCTAssertFalse(value.contains("Entwurf gesichert"), value)
                XCTAssertFalse(value.lowercased().contains("draft saved"), value)
            }
        }
        XCTAssertEqual(
            EditorDraftMenuItem.title(count: 0, language: "de"), "Nicht gesicherte Entwürfe …")
        XCTAssertEqual(
            EditorDraftMenuItem.title(count: 3, language: "de"),
            "Nicht gesicherte Entwürfe (3) …")
        XCTAssertEqual(EditorDraftMenuItem.title(count: 3, language: "en"), "Unsaved Drafts (3)…")
        for entry in Self.samples {
            let detail = EditorDraftPresentation.discardQuestion(entry, language: "de")
                .informativeText
            let expected: Text
            switch entry.state {
            case .ready(.none), .ready(.missing): expected = .discardNeverSaved
            case .ready: expected = .discardDetail
            default: expected = .discardUnusable
            }
            XCTAssertEqual(detail, expected.text(language: "de"))
        }
    }

    static let samples: [EditorDraftEntry] = {
        let long = String(repeating: "Ein sehr langer Name für ein Hintergrundbild ", count: 5)
        let states: [(EditorDraftEntry.State, String?)] = [
            (.ready(.unchanged), "Morgennebel"), (.ready(.changed), long),
            (.ready(.missing), String(repeating: "Unteilbar", count: 20)), (.ready(.none), "Neu"),
            (.damaged(.unreadable("header")), nil), (.newerFormat(version: 7), nil),
            (.inUse, nil), (.unreadable(.storage(step: "open", code: EACCES)), nil),
        ]
        return states.enumerated().map { index, state in
            EditorDraftEntry(
                id: UUID(), state: state.0, folder: URL(fileURLWithPath: "/drafts/\(index)"),
                title: state.1,
                savedAt: state.1 == nil ? nil : Date(timeIntervalSince1970: 1_798_000_000),
                original: nil, bytes: 48_300_000, wasInterrupted: index == 1)
        }
    }()

    /// A short list and one that scrolls take the keyboard in the same way.
    func testTheListIsOperatedWithTheKeyboard() async throws {
        let entry = Self.samples[0]
        for count in [1, 2, 30] {
            let entries = (0..<count).map { _ in
                EditorDraftEntry(
                    id: UUID(), state: entry.state, folder: entry.folder, title: entry.title,
                    savedAt: entry.savedAt, original: nil, bytes: 1, wasInterrupted: false)
            }
            var actions: [EditorDraftAction] = []
            let panel = UpdateWindow.Panel(
                contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            defer { panel.close() }
            panel.contentView = WupsyPanelHostingView(
                appearance: WupsyAppearance(defaults: defaults),
                root: EditorDraftListView(content: .init(entries: entries), language: "en") {
                    actions.append($0)
                }, maximumHeight: EditorDraftWindow.height)
            panel.makeKeyAndOrderFront(nil)
            func press(_ code: UInt16, _ characters: String) async throws {
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    panel.sendEvent(
                        try XCTUnwrap(
                            NSEvent.keyEvent(
                                with: type, location: .zero, modifierFlags: [], timestamp: 0,
                                windowNumber: panel.windowNumber, context: nil,
                                characters: characters, charactersIgnoringModifiers: characters,
                                isARepeat: false, keyCode: code)))
                }
                try await Task.sleep(for: .milliseconds(60))
            }
            try await Task.sleep(for: .milliseconds(150))
            try await press(36, "\r")
            XCTAssertEqual(actions, [.restore(entries[0].id)], "\(count)")
            try await press(125, "\u{f701}")
            try await press(51, "\u{7f}")
            XCTAssertEqual(actions.last, .discard(entries[min(1, count - 1)].id), "\(count)")
            try await press(53, "\u{1b}")
            XCTAssertEqual(actions.last, .later, "\(count)")
            XCTAssertEqual(actions.count, 3, "\(count)")
        }
    }

    func testEveryStateFitsInAllSizesAndAppearances() throws {
        let entries = Self.samples
        var full = EditorDraftListContent(entries: entries)
        full.busy = [entries[0].id]
        full.failures = [entries[1].id: .errorSpace, entries[2].id: .errorEdited]
        full.isIncomplete = true
        let many = EditorDraftListContent(
            entries: (0..<40).map { _ in
                var entry = entries[0]
                entry = EditorDraftEntry(
                    id: UUID(), state: entry.state, folder: entry.folder, title: entry.title,
                    savedAt: entry.savedAt, original: nil, bytes: 1, wasInterrupted: false)
                return entry
            })
        for language in ["de", "en"] {
            for scale in WupsyInterfaceScale.allCases {
                let appearance = WupsyAppearance(defaults: defaults)
                appearance.scale = scale
                for (content, limit) in [
                    (EditorDraftListContent(), 612.0), (.init(entries: [entries[0]]), 612),
                    (full, 612), (many, 612), (many, 900),
                ] {
                    let host = NSHostingController(
                        rootView: WupsyAppearanceScope(appearance) {
                            EditorDraftListView(content: content, language: language) { _ in }
                        })
                    let ideal = host.view.fittingSize
                    XCTAssertEqual(
                        ideal.width, EditorDraftListView.width * scale.factor, accuracy: 1)
                    XCTAssertGreaterThan(ideal.height, 90)
                    // On a small screen the list scrolls; the title and Later stay visible.
                    let small = host.sizeThatFits(in: .init(width: ideal.width, height: limit))
                    XCTAssertLessThanOrEqual(
                        small.height, limit, "\(language) \(scale) \(content.entries.count)")
                    if content == many { XCTAssertGreaterThan(ideal.height, limit) }
                }
            }
        }
    }
}
