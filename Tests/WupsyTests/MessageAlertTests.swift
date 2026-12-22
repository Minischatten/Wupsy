import AppKit
import XCTest

@testable import Wupsy

/// A quit decided while a message alert is open. AppKit's modal loop is replaced by a
/// nested run loop, which blocks the calling task in the same way.
@MainActor final class MessageAlertTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "WupsyMessageAlert-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws {
        MessageAlert.run = { $0.runModal() }
        try FileManager.default.removeItem(at: root)
    }

    /// Spins like an open alert until the decision made in a task arrives.
    private func answered(
        within limit: TimeInterval = 3, _ decide: @escaping @MainActor () async -> Bool
    ) -> Bool? {
        var answer: Bool?
        Task { answer = await decide() }
        let end = Date(timeIntervalSinceNow: limit)
        while answer == nil, Date() < end {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
        }
        return answer
    }
    private func coordinator(_ maintenance: MaintenanceCoordinator) -> WSSEditorCoordinator {
        WSSEditorCoordinator(
            maintenance: maintenance, lookup: { _ in throw WSSEditorOpenError.unavailable },
            publishDraft: { _ in throw WSSSaveAsError.storage },
            makeWindow: { _, _ in throw WSSSaveAsError.invalid }, keyWindow: { nil })
    }

    /// The reason for the helper; also proves that the simulated alert detects the hang.
    func testAlertRunDirectlyInATaskBlocksTheDecision() async {
        XCTAssertNil(answered(within: 0.3) { true })
    }
    func testAlertFromATaskLetsTheDecisionThrough() async {
        let shown = expectation(description: "alert")
        var answer: Bool?
        let alert = NSAlert()
        MessageAlert.run = { [self] in
            XCTAssertTrue($0 === alert)
            answer = answered { true }
            shown.fulfill()
        }
        MessageAlert.show(alert)
        XCTAssertNil(answer, "The alert must not open before the task returned.")
        await fulfillment(of: [shown], timeout: 5)
        XCTAssertEqual(answer, true)
    }
    func testQuitIsDecidedWhileTheCreationErrorIsOpen() async throws {
        let maintenance = MaintenanceCoordinator()
        let editors = coordinator(maintenance)
        let broken = root.appendingPathComponent("broken.png")
        try Data("no image".utf8).write(to: broken)
        editors.chooseNewImage = { broken }
        let shown = expectation(description: "alert")
        var answer: Bool?
        var title: String?
        MessageAlert.run = { [self] in
            title = $0.messageText
            answer = answered {
                await WupsyDelegate.resolveTermination(
                    editors: editors, restore: nil, updates: nil, maintenance: maintenance)
            }
            shown.fulfill()
        }
        await editors.newWallpaper()
        await fulfillment(of: [shown], timeout: 5)
        XCTAssertEqual(title, EditorText.createError.text)
        XCTAssertEqual(answer, true)
    }
}
