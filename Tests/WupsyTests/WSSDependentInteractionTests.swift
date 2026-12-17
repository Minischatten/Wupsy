import XCTest

@testable import Wupsy

/// The adjustment features together on one scene with a Slime and a bubble layer.
@MainActor final class WSSDependentInteractionTests: XCTestCase {
    var fixture: WSSMaskManagementTests!
    var doc: WSSEditorDocument { fixture.doc }
    final class Box { var prompts: [WSSAdjustmentPrompt] = [] }

    override func setUp() async throws {
        fixture = WSSMaskManagementTests()
        try await fixture.setUp()
    }
    override func tearDown() async throws {
        doc.close()
        try await fixture.tearDown()
    }

    private func settle() async throws {
        for _ in 0..<200 where doc.adjustmentPending {
            try await Task.sleep(for: .milliseconds(10))
        }
        await doc.waitForPreview()
        try await Task.sleep(for: .milliseconds(30))
    }
    private func slime(_ id: WSSLayerID) -> WSSSlimeConfiguration {
        doc.slimeLayer(id)!.configuration
    }
    private func bubbles(_ id: WSSLayerID) -> WSSBubblesConfiguration {
        doc.bubblesLayer(id)!.bubbles
    }

    func testSeveralAdjustmentsUndoRedoSaveAndContextChange() async throws {
        let box = Box()
        doc.chooseDependentAdjustment = { prompt in
            box.prompts.append(prompt)
            return true
        }
        try doc.addSlime()
        let slimeID = try XCTUnwrap(doc.selection?.layer)
        try doc.changeSlime(slimeID, name: "setup") {
            $0.configuration.mode = .directDrop
            $0.configuration.timing = .fixedInterval
            $0.configuration.dropInterval = 1
        }
        try doc.addBubbles(.soap)
        let bubbleID = try XCTUnwrap(doc.selection?.layer)
        try doc.changeBubbles(bubbleID, name: "setup") {
            $0.sizeMin = 14
            $0.sizeMax = 70
        }
        let start = doc.state.workingModel
        doc.undoManager.removeAllActions()
        try await settle()

        // 1. Slime: mode with a longer interval.
        doc.select(.layer(slimeID))
        XCTAssertEqual(doc.requestSlimeMode(slimeID, to: .hangingThread), .handled)
        try await settle()
        let afterSlime = doc.state.workingModel
        XCTAssertEqual(slime(slimeID).mode, .hangingThread)
        XCTAssertEqual(slime(slimeID).dropInterval, 4.721, accuracy: 0.0005)

        // 2. Bubbles: the radius limits.
        doc.select(.layer(bubbleID))
        let title = WSSBubblesText.text("sizeMin")
        XCTAssertThrowsError(
            try doc.changeBubbles(bubbleID, name: title) { $0.sizeMin = 100 })
        XCTAssertTrue(
            doc.resolveBubblesSizeRefusal(
                layer: bubbleID, title: title, shown: 14, entry: "100", typed: 100,
                field: .minimum))
        try await settle()
        let afterBubbles = doc.state.workingModel
        XCTAssertEqual(bubbles(bubbleID).sizeMin, 100)
        XCTAssertEqual(bubbles(bubbleID).sizeMax, 100)
        XCTAssertEqual(box.prompts.count, 2)

        // 3. Slime again: no interval can help, so there is a notice and nothing changes.
        doc.select(.layer(slimeID))
        try doc.changeSlime(slimeID, name: "setup") {
            $0.configuration.timing = .automaticCycle
            $0.configuration.speed = 0.0013
            $0.configuration.dropInterval = 3600
        }
        try await settle()
        let beforeRefusal = doc.state.workingModel
        XCTAssertEqual(doc.requestSlimeTiming(slimeID, to: .fixedInterval), .handled)
        for _ in 0..<100 where doc.fieldNotice == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(doc.fieldNotice?.layer, slimeID)
        XCTAssertEqual(doc.state.workingModel, beforeRefusal)
        XCTAssertEqual(box.prompts.count, 2)

        // The notice belongs to the Slime layer; the bubble inspector never shows it, and a
        // successful change anywhere clears it.
        doc.select(.layer(bubbleID))
        XCTAssertNotEqual(doc.fieldNotice?.layer, bubbleID)
        // Returning to the Slime layer without any change shows the same notice again.
        doc.select(.layer(slimeID))
        XCTAssertEqual(doc.fieldNotice?.layer, slimeID)
        doc.select(.layer(bubbleID))
        try doc.changeBubbles(bubbleID, name: "other") { $0.sizeSkew = 1.5 }
        XCTAssertNil(doc.fieldNotice)

        // Undo and redo across the different adjustments, one step each.
        let end = doc.state.workingModel
        var steps = 0
        while doc.undoManager.canUndo, steps < 20 {
            doc.undoManager.undo()
            steps += 1
            try await settle()
            if doc.state.workingModel == afterBubbles { break }
        }
        XCTAssertEqual(doc.state.workingModel, afterBubbles, "back at the bubble adjustment")
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, afterSlime, "bubble sizes undone together")
        doc.undoManager.undo()
        XCTAssertEqual(doc.state.workingModel, start, "slime mode and interval undone together")
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, afterSlime)
        doc.undoManager.redo()
        XCTAssertEqual(doc.state.workingModel, afterBubbles)
        while doc.undoManager.canRedo { doc.undoManager.redo() }
        XCTAssertEqual(doc.state.workingModel, end)

        // Saving and reading the scene again keeps every value exactly.
        let saved = await doc.save()
        XCTAssertTrue(saved)
        XCTAssertFalse(doc.isDirty)
        let data = try JSONEncoder().encode(doc.state.workingModel)
        let reloaded = try JSONDecoder().decode(WSSSceneDocumentV1.self, from: data)
        XCTAssertEqual(reloaded, end)
        XCTAssertEqual(bubbles(bubbleID).sizeMin, 100)
        XCTAssertEqual(slime(slimeID).speed, 0.0013)
    }
}
