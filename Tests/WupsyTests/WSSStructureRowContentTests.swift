import AppKit
import XCTest

@testable import Wupsy

@MainActor final class WSSStructureRowContentTests: XCTestCase {
    let workspace = WSSEditorWorkspaceTests()

    override func setUp() async throws {
        try await workspace.setUp()
    }

    override func tearDown() async throws {
        try await workspace.tearDown()
    }

    func testGeometryKeepsRowContentButIdentityTitleAndScaleMatter() throws {
        let doc = workspace.document()
        let other = workspace.document()
        defer {
            doc.close()
            other.close()
        }
        let rows = doc.structurePresentations(metrics: .init())
        XCTAssertEqual(rows.map(\.row), doc.displayedStructureRows)
        let layer = doc.identity.layers[0]
        let index = try XCTUnwrap(rows.firstIndex { $0.id == .layer(layer.id) })
        let first = rows[index]
        let effect = rows[index + 1]
        XCTAssertEqual(effect.id, .effect(layer.id, layer.effects[0]))
        XCTAssertEqual(effect.row.depth, 1)
        XCTAssertEqual(effect.row.symbol, "fx")
        XCTAssertNil(effect.row.visible)
        XCTAssertNil(effect.kindSymbol)
        XCTAssertNil(effect.transformHelp)
        XCTAssertNil(effect.group)
        let content = WSSStructureRowContent(item: first, document: doc)
        XCTAssertNotEqual(content, WSSStructureRowContent(item: first, document: other))
        XCTAssertNotEqual(content, WSSStructureRowContent(item: effect, document: doc))
        let original = doc.state.workingModel
        try doc.setImage(.centerX, value: 12, layer: layer.id)
        XCTAssertNotEqual(original, doc.state.workingModel)
        let moved = doc.structurePresentations(metrics: .init())
        XCTAssertEqual(rows, moved)
        XCTAssertEqual(content, WSSStructureRowContent(item: moved[index], document: doc))
        let scaled = doc.structurePresentations(metrics: .init(scale: .largest))
        XCTAssertNotEqual(scaled[index], first)
        try doc.renameLayer(layer.id, to: "Renamed")
        let renamed = doc.structurePresentations(metrics: .init())
        XCTAssertEqual(renamed[index].row.title, "Renamed")
        XCTAssertNotEqual(renamed[index], first)
        XCTAssertEqual(renamed[index + 1], effect)
        doc.undoManager.undo()
        XCTAssertEqual(doc.structurePresentations(metrics: .init()), rows)
    }

    func testVisibilityAndTransformUseTheSameSceneEvenDuringFallback() throws {
        let doc = workspace.document()
        defer { doc.close() }
        let id = doc.identity.layers[1].id
        func top() -> WSSStructureRowPresentation {
            doc.structurePresentations(metrics: .init())[0]
        }
        let original = doc.state.workingModel
        let shown = top()
        XCTAssertEqual(shown.id, .layer(id))
        XCTAssertEqual(shown.kindSymbol, "photo")
        XCTAssertEqual(shown.visibilityHelp, EditorText.hideLayer.text)
        XCTAssertEqual(shown.transformHelp, EditorText.transformHint.text)
        XCTAssertEqual(shown.transformLabel, EditorText.transformImage.text)
        doc.maintenanceInteractionLocked = true
        XCTAssertFalse(top().enabled)
        XCTAssertNil(top().kindSymbol)
        XCTAssertNil(top().transformHelp)
        doc.maintenanceInteractionLocked = false
        try doc.toggleVisibility(id)
        let hidden = top()
        XCTAssertNotEqual(shown, hidden)
        XCTAssertEqual(hidden.row.symbol, "eye.slash")
        XCTAssertEqual(hidden.visibilityHelp, EditorText.showLayer.text)
        XCTAssertNil(hidden.kindSymbol)
        XCTAssertNil(hidden.transformHelp)

        // Stay synchronous so the failed conversion and recovery precede preview work.
        var broken = doc.state.workingModel
        broken.background = []
        XCTAssertThrowsError(try broken.scene())
        doc.installMutation(broken, ids: nil, selected: nil)
        XCTAssertTrue(doc.workingScene.layers[1].visible)
        XCTAssertEqual(top(), shown)
        doc.installMutation(original, ids: nil, selected: nil)
    }

    func testUnchangedEyeRefreshesItsActionAndTracksLanguageAndScale() throws {
        let coordinator = WSSLayerVisibilityButton.Coordinator()
        let eye = NSButton(
            image: NSImage(), target: coordinator, action: #selector(coordinator.click))
        var clicks: [Int] = []
        let german = EditorText.hideLayer.localized(language: "de")
        let english = EditorText.hideLayer.localized(language: "en")
        XCTAssertNotEqual(german, english)
        for value in [1, 2] {
            coordinator.update(eye, symbol: "eye", help: german, enabled: true, metrics: .init()) {
                clicks.append(value)
            }
            eye.performClick(nil)
        }
        XCTAssertEqual(clicks, [1, 2])
        XCTAssertEqual(eye.accessibilityLabel(), german)
        XCTAssertEqual(eye.controlSize, .regular)
        coordinator.update(
            eye, symbol: "eye", help: english, enabled: false,
            metrics: .init(scale: .largest)
        ) { XCTFail("Disabled eye") }
        XCTAssertFalse(eye.isEnabled)
        XCTAssertEqual(eye.controlSize, .large)
        XCTAssertEqual(eye.toolTip, english)
        XCTAssertEqual(eye.accessibilityLabel(), english)
    }
}
