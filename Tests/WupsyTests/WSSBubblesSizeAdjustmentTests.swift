import XCTest

@testable import Wupsy

/// The dependent bubble size limits. Synthetic documents; the dialog is replaced by a
/// stub that records the prompt and answers.
@MainActor final class WSSBubblesSizeAdjustmentTests: XCTestCase {
    var fixture: WSSMaskManagementTests!
    var doc: WSSEditorDocument { fixture.doc }
    var layerID: WSSLayerID!
    final class Box { var prompts: [WSSAdjustmentPrompt] = [] }

    override func setUp() async throws {
        fixture = WSSMaskManagementTests()
        try await fixture.setUp()
    }
    override func tearDown() async throws {
        doc.close()
        try await fixture.tearDown()
    }

    private func start(_ preset: WSSBubblesConfiguration.MaterialPreset) async throws {
        try doc.addBubbles(preset)
        layerID = try XCTUnwrap(doc.selection?.layer)
        try doc.changeBubbles(layerID, name: "setup") {
            $0.sizeMin = 14
            $0.sizeMax = 70
        }
        doc.undoManager.removeAllActions()
    }
    private func stub(answer: Bool, during: (() -> Void)? = nil) -> Box {
        let box = Box()
        doc.chooseDependentAdjustment = { prompt in
            box.prompts.append(prompt)
            during?()
            return answer
        }
        return box
    }
    private var configuration: WSSBubblesConfiguration { doc.bubblesLayer(layerID)!.bubbles }
    private func waitIdle() async throws {
        for _ in 0..<200 where doc.adjustmentPending {
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .milliseconds(30))
    }

    /// What the typed field does: commit, and on a refusal hand it to the resolver.
    @discardableResult
    private func enter(_ field: WSSBubblesSizeField, _ text: String) -> Bool {
        let value = Double(text.replacingOccurrences(of: ",", with: "."))!
        let title = WSSBubblesText.text(field == .minimum ? "sizeMin" : "sizeMax")
        do {
            try doc.changeBubbles(layerID, name: title) {
                if field == .minimum { $0.sizeMin = value } else { $0.sizeMax = value }
            }
            return true
        } catch {
            let shown = field == .minimum ? configuration.sizeMin : configuration.sizeMax
            XCTAssertTrue(
                doc.resolveBubblesSizeRefusal(
                    layer: layerID, title: title, shown: shown, entry: text, typed: value,
                    field: field))
            return false
        }
    }

    func testValidSizesAreAppliedWithoutDialogForEveryMaterial() async throws {
        for preset in WSSBubblesConfiguration.MaterialPreset.allCases {
            try await start(preset)
            let box = stub(answer: true)
            XCTAssertTrue(enter(.minimum, "20"))
            XCTAssertTrue(enter(.maximum, "90"))
            XCTAssertTrue(enter(.minimum, "90"), "identical limits are valid")
            XCTAssertTrue(enter(.maximum, "90"))
            XCTAssertTrue(box.prompts.isEmpty, "\(preset)")
            XCTAssertEqual(configuration.sizeMin, 90)
            XCTAssertEqual(configuration.sizeMax, 90)
        }
    }

    func testMinimumAboveMaximumOffersBothAndUndoRedoTogether() async throws {
        for preset in WSSBubblesConfiguration.MaterialPreset.allCases {
            try await start(preset)
            let box = stub(answer: true)
            let before = doc.state.workingModel
            XCTAssertFalse(enter(.minimum, "100"))
            try await waitIdle()
            XCTAssertEqual(box.prompts.count, 1, "\(preset)")
            let prompt = try XCTUnwrap(box.prompts.first)
            XCTAssertEqual(prompt.rows[0].name, WSSBubblesText.text("sizeMin"))
            XCTAssertEqual(prompt.rows[0].old, "14")
            XCTAssertEqual(prompt.rows[0].new, "100")
            XCTAssertEqual(prompt.rows[1].name, WSSBubblesText.text("sizeMax"))
            XCTAssertEqual(prompt.rows[1].old, "70")
            XCTAssertEqual(prompt.rows[1].new, "100")
            XCTAssertEqual(configuration.sizeMin, 100)
            XCTAssertEqual(configuration.sizeMax, 100)
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, before, "one step undoes both")
            XCTAssertFalse(doc.undoManager.canUndo)
            doc.undoManager.redo()
            XCTAssertEqual(configuration.sizeMin, 100)
            XCTAssertEqual(configuration.sizeMax, 100)
        }
    }

    func testMaximumBelowMinimumOffersBoth() async throws {
        for preset in WSSBubblesConfiguration.MaterialPreset.allCases {
            try await start(preset)
            let box = stub(answer: true)
            XCTAssertFalse(enter(.maximum, "10"))
            try await waitIdle()
            let prompt = try XCTUnwrap(box.prompts.first)
            XCTAssertEqual(prompt.rows[0].name, WSSBubblesText.text("sizeMax"))
            XCTAssertEqual(prompt.rows[0].old, "70")
            XCTAssertEqual(prompt.rows[1].name, WSSBubblesText.text("sizeMin"))
            XCTAssertEqual(prompt.rows[1].old, "14")
            XCTAssertEqual(prompt.rows[1].new, "10")
            XCTAssertEqual(configuration.sizeMin, 10)
            XCTAssertEqual(configuration.sizeMax, 10)
        }
    }

    func testCancelLeavesTheModelUnchanged() async throws {
        try await start(.decorative)
        let box = stub(answer: false)
        let before = doc.state.workingModel
        let dirty = doc.isDirty
        let revision = doc.state.workingRevision
        XCTAssertFalse(enter(.minimum, "100"))
        try await waitIdle()
        XCTAssertEqual(box.prompts.count, 1)
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertEqual(doc.isDirty, dirty)
        XCTAssertEqual(doc.state.workingRevision, revision)
        XCTAssertFalse(doc.undoManager.canUndo)
        XCTAssertNil(doc.fieldNotice)
    }

    func testStaleProposalIsNotApplied() async throws {
        try await start(.soap)
        let id = try XCTUnwrap(layerID)
        let box = stub(answer: true) {
            try? self.doc.changeBubbles(id, name: "other") { $0.sizeSkew = 2 }
        }
        XCTAssertFalse(enter(.minimum, "100"))
        try await waitIdle()
        XCTAssertEqual(box.prompts.count, 1)
        XCTAssertEqual(configuration.sizeMin, 14)
        XCTAssertEqual(configuration.sizeMax, 70)
        XCTAssertEqual(doc.fieldNotice?.text, Localization.string(key: "editor.dependent.stale"))
        XCTAssertEqual(doc.fieldNotice?.field, WSSBubblesText.text("sizeMin"))
    }

    func testNoSecondDialogWhileOneIsOpen() async throws {
        try await start(.airBubble)
        var release: CheckedContinuation<Bool, Never>?
        var prompts = 0
        doc.chooseDependentAdjustment = { _ in
            prompts += 1
            return await withCheckedContinuation { release = $0 }
        }
        XCTAssertFalse(enter(.minimum, "100"))
        for _ in 0..<100 where release == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(enter(.maximum, "5"))
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(prompts, 1)
        release?.resume(returning: false)
        try await waitIdle()
    }

    func testSolverRefusesWhatCannotBeSolvedAndLeavesOtherRefusalsAlone() async throws {
        try await start(.decorative)
        let model = doc.state.workingModel
        let index = try XCTUnwrap(doc.identity.layers.firstIndex { $0.id == layerID })
        // Valid on its own: no proposal.
        XCTAssertNil(
            WSSBubblesSizeSolver.proposal(
                baseline: model, layer: index, field: .minimum, wanted: 20))
        // Outside the allowed range: stays an ordinary range refusal.
        XCTAssertNil(
            WSSBubblesSizeSolver.proposal(
                baseline: model, layer: index, field: .minimum, wanted: 301))
        XCTAssertNil(
            WSSBubblesSizeSolver.proposal(
                baseline: model, layer: index, field: .maximum, wanted: 2))
        XCTAssertFalse(
            doc.resolveBubblesSizeRefusal(
                layer: layerID, title: "x", shown: 14, entry: "20", typed: 20, field: .minimum),
            "no order conflict: the field keeps its regular handling")
        // The largest allowed minimum still has a partner.
        let proposal = try XCTUnwrap(
            WSSBubblesSizeSolver.proposal(
                baseline: model, layer: index, field: .minimum, wanted: 300))
        XCTAssertEqual(proposal.adjustments.map(\.new), [300])
    }

    func testBubbleTextsExistInGermanAndEnglish() {
        for key in [
            "editor.bubbles.explanationSizeMin", "editor.bubbles.explanationSizeMax",
            "editor.bubbles.sizeOrder", "editor.slime.budgetDrops", "editor.slime.budgetFlow",
        ] {
            let german = Localization.string(key: key, language: "de")
            let english = Localization.string(key: key, language: "en")
            XCTAssertNotEqual(german, key)
            XCTAssertNotEqual(english, key)
            XCTAssertNotEqual(german, english)
            XCTAssertEqual(
                german.components(separatedBy: "%").count,
                english.components(separatedBy: "%").count, key)
        }
    }
}
