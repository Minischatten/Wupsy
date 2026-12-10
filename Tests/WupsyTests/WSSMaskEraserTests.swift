import AppKit
import XCTest
import simd

@testable import Wupsy

/// The common eraser removes the mask completely, whatever the brush opacity is, on every
/// mask target. Synthetic projects in isolated folders only.
@MainActor final class WSSMaskEraserTests: XCTestCase {
    private var lab: WSSEditorProjectTests!
    override func setUp() async throws {
        lab = WSSEditorProjectTests()
        try lab.setUpWithError()
    }
    override func tearDown() async throws {
        try lab.tearDownWithError()
        lab = nil
    }

    private func open(_ width: Int = 64, _ height: Int = 64) async throws -> WSSEditorDocument {
        let item = try lab.native()
        let layer: [String: Any] = [
            "image": "assets/base.png",
            "transform": [
                "center": [width / 2, height / 2], "size": [width, height],
            ],
            "composition": "replace",
        ]
        let json: [String: Any] = [
            "format": "wss-scene", "version": 1, "title": "Synthetic",
            "canvas": ["width": width, "height": height], "layers": [layer],
        ]
        try JSONSerialization.data(withJSONObject: json).write(to: item.url)
        let storage = lab.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([item]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        let project = try await WSSEditorProjectLoader().load(item)
        return WSSEditorDocument(
            project: project,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: project.handle)
                return try await store.commitWSSManifest(candidate)
            })
    }

    private func painted(_ doc: WSSEditorDocument) async throws -> WSSMaskBitmap {
        let target = try XCTUnwrap(doc.selectedMaskTarget)
        return try await WSSMaskPreparation().read(
            doc.resolveMaskTarget(target), model: doc.state.workingModel,
            handle: doc.project.handle, generations: doc.state.sessionAssets,
            basis: doc.state.diskBasis)
    }

    private func prepare(_ slot: WSSMaskSlot, _ doc: WSSEditorDocument) async throws {
        switch slot {
        case .ripple: try doc.addEffect(.ripple)
        case .clouds: try doc.addEffect(.clouds)
        case .rain: try doc.addRain()
        case .fog: try doc.addFog()
        case .puddle, .puddleDrain:
            try doc.addSlimePuddle()
            let id = try XCTUnwrap(doc.selection?.layer)
            try await doc.setSlimePuddleShape(id, .custom)
            if slot == .puddleDrain {
                await doc.maskCanvas.waitForLoad()
                doc.setDrainEditing(id, true)
            }
        case .bubbleSource:
            try doc.addBubbles()
            try doc.changeBubbles(try XCTUnwrap(doc.selection?.layer), name: "source") {
                $0.source = .mask
            }
        }
    }

    func testEraserRemovesCompletelyOnEveryMaskTarget() async throws {
        let slots: [WSSMaskSlot] = [
            .ripple, .clouds, .rain, .fog, .puddle, .puddleDrain, .bubbleSource,
        ]
        for slot in slots {
            let doc = try await open(256, 256)
            defer { doc.close() }
            try await prepare(slot, doc)
            let session = doc.maskCanvas
            await session.waitForLoad()
            XCTAssertEqual(doc.maskManagementTarget?.slot, slot)
            if doc.selectedMaskTarget == nil { try await doc.manageMask(.create) }
            await session.waitForLoad()
            if slot == .puddleDrain {
                // The drain has no Fill; a wide stroke paints its middle.
                if !session.brushEnabled { session.setBrush(true) }
                session.setDiameter(96)
                let middle = try doc.snapshot.maskContext(
                    try XCTUnwrap(doc.selectedMaskTarget)
                ).transform.center
                XCTAssertTrue(session.begin(middle, erase: false))
                session.finish(middle)
                await session.waitForFinish()
            } else {
                try await doc.manageMask(.fill)
            }
            await session.waitForLoad()
            if !session.brushEnabled { session.setBrush(true) }
            let target = try XCTUnwrap(doc.selectedMaskTarget, "\(slot)")
            let center = try doc.snapshot.maskContext(target).transform.center
            let full = try await painted(doc)
            let middle = full.height / 2 * full.width + full.width / 2
            XCTAssertEqual(full.pixels[middle], 255, "\(slot)")
            session.setDiameter(24)
            for opacity in [1, 0.5, 0.01, 0] {
                session.setOpacity(opacity)
                let before = doc.state.workingModel
                XCTAssertTrue(session.begin(center, erase: true), "\(slot) \(opacity)")
                session.finish(center)
                await session.waitForFinish()
                await session.waitForLoad()
                let erased = try await painted(doc)
                XCTAssertEqual(erased.pixels[middle], 0, "\(slot) \(opacity)")
                XCTAssertEqual(erased.pixels[0], full.pixels[0], "untouched \(slot)")
                XCTAssertEqual(full.pixels[0], slot == .puddleDrain ? 0 : 255, "\(slot)")
                XCTAssertEqual(session.opacity, opacity, "\(slot)")
                let after = doc.state.workingModel
                doc.undoManager.undo()
                XCTAssertEqual(doc.state.workingModel, before, "\(slot)")
                await session.waitForLoad()
                let restored = try await painted(doc)
                XCTAssertEqual(restored, full, "\(slot)")
                doc.undoManager.redo()
                XCTAssertEqual(doc.state.workingModel, after, "\(slot)")
                await session.waitForLoad()
                // Painting afterwards uses the opacity as before; shapes have none.
                session.setOpacity(0.5)
                XCTAssertTrue(session.begin(center, erase: false), "\(slot)")
                session.finish(center)
                await session.waitForFinish()
                await session.waitForLoad()
                let repainted = try await painted(doc)
                XCTAssertEqual(
                    repainted.pixels[middle], slot.isPuddleShape ? 255 : 128, "\(slot)")
                doc.undoManager.undo()
                await session.waitForLoad()
                doc.undoManager.undo()
                await session.waitForLoad()
                XCTAssertEqual(doc.state.workingModel, before, "\(slot)")
            }
        }
    }
}
