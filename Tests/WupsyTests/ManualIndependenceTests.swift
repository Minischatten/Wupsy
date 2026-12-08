import AppKit
import XCTest

@testable import Wupsy

/// H6b: the manual and an open editor do not touch each other. The manual component has no
/// reference to the editor, the library or any renderer; this test shows it on real objects.
@MainActor final class ManualIndependenceTests: XCTestCase {
    private struct EditorState: Equatable {
        let dirty: Bool
        let canUndo: Bool
        let canRedo: Bool
        let revision: UInt64
        let previewRevision: UInt64
        let playing: Bool
        let expanded: Bool
    }

    private func state(_ document: WSSEditorDocument) -> EditorState {
        EditorState(
            dirty: document.isDirty, canUndo: document.undoManager.canUndo,
            canRedo: document.undoManager.canRedo,
            revision: UInt64(document.state.workingRevision),
            previewRevision: document.previewRevision, playing: document.playing,
            expanded: document.previewExpanded)
    }

    func testOpeningUsingAndClosingTheManualLeavesAnOpenEditorUntouched() async throws {
        let editing = WSSEditorEditingTests()
        let (helper, project) = try await editing.fixture(clouds: true)
        defer { try? helper.tearDownWithError() }
        let document = editing.editor(project)
        defer { document.close() }
        let location = editing.address
        let parameter = try XCTUnwrap(
            WSSEditorParameter.allCases.first {
                $0.value(in: document.state.workingModel, at: location) != nil
            })
        try document.setParameter(parameter, at: location, value: parameter.validRange.upperBound)
        let controller = WSSEditorWindowController(document: document, onClose: {})
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)

        // Let the preview preparation that the edit started finish before the reference state.
        try await Task.sleep(nanoseconds: 1_500_000_000)
        let window = controller.window
        let content = controller.window?.contentView
        let resources = document.previewResources
        let before = state(document)
        XCTAssertTrue(before.dirty)
        XCTAssertTrue(before.canUndo)

        _ = NSApplication.shared
        let name = "manual-independence-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let frame = "ManualIndependence" + UUID().uuidString
        addTeardownBlock {
            defaults.removePersistentDomain(forName: name)
            UserDefaults.standard.removeObject(forKey: "NSWindow Frame " + frame)
        }
        let appearance = WupsyAppearance(defaults: defaults)
        let manual = ManualWindow(
            preferences: ManualPreferences(defaults: defaults), appearance: appearance,
            frameName: frame, activates: false)

        for round in 0..<3 {
            manual.show()
            let session = try XCTUnwrap(manual.session)
            await session.settle()
            session.navigate(chapter: "editor")
            await session.settle()
            session.searchText = "farbe"
            await session.settleSearch()
            session.setLanguage(round % 2 == 0 ? .en : .de)
            await session.settle()
            appearance.scale = .largest
            appearance.scale = .standard
            session.clearSearch()
            XCTAssertEqual(state(document), before, "round \(round), manual open")
            manual.close()
            XCTAssertNil(manual.session)
            XCTAssertEqual(state(document), before, "round \(round), manual closed")
            XCTAssertTrue(controller.window === window)
            XCTAssertTrue(controller.window?.contentView === content)
            XCTAssertTrue(document.previewResources === resources)
        }

        // The editor keeps working afterwards, with its undo history intact.
        document.undoManager.undo()
        XCTAssertFalse(document.isDirty)
        XCTAssertTrue(document.undoManager.canRedo)
    }
}
