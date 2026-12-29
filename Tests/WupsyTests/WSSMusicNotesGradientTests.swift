import AppKit
import Metal
import SwiftUI
import XCTest

@testable import Wupsy

private typealias Gradient = WSSColorGradient

private let yellow = WSSFogConfiguration.Color(red: 1, green: 1, blue: 0)
private let blue = WSSFogConfiguration.Color(red: 0, green: 0, blue: 1)

private func gradient(
    _ kind: Gradient.Kind = .linear, angle: Double = 0, position: Double = 0.5
) -> Gradient {
    var gradient = Gradient()
    gradient.kind = kind
    gradient.start = yellow
    gradient.end = blue
    gradient.angle = angle
    gradient.position = position
    return gradient
}

// Freeze the reader before the gradient independently of the current layer keys.
private struct PreviousNotesKeys: Decodable {
    init(from decoder: Decoder) throws {
        try decoder.fields([
            "type", "name", "visible", "region", "musicNotes", "path", "staff", "placement",
            "freeSymbol", "anchoredSymbol", "freePosition", "anchorPosition", "alignToPath",
            "depth", "perspective", "pathLink", "surface", "relief",
        ])
    }
}

final class WSSMusicNotesGradientFormatTests: XCTestCase {
    private func document(_ layer: WSSMusicNotesLayer) throws -> WSSSceneDocumentV1 {
        var document = try WSSPathLinkFormatTests.unlinkedScene()
        document.layers = [.init(content: .musicNotes(layer))]
        return document
    }
    private let plain = WSSMusicNotesLayer(region: .init(x: 0, y: 0, width: 64, height: 64))

    func testScenesWithoutGradientKeepTheirBytesAndOlderReadersRejectIt() throws {
        let bytes = try document(plain).encoded()
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("gradient"))
        XCTAssertEqual(try WSSSceneDocumentV1.decode(data: bytes), try document(plain))
        func previous(_ layer: WSSMusicNotesLayer) throws {
            let bytes = try JSONEncoder().encode(document(layer).layers[0])
            _ = try JSONDecoder().decode(PreviousNotesKeys.self, from: bytes)
        }
        XCTAssertNoThrow(try previous(plain))
        for enabled in [true, false] {
            var layer = plain
            layer.gradient = gradient()
            layer.gradient?.enabled = enabled
            XCTAssertNotEqual(layer, plain)
            let text = String(decoding: try document(layer).encoded(), as: UTF8.self)
            XCTAssertTrue(text.contains("\"version\":1"))
            XCTAssertThrowsError(try previous(layer)) { error in
                guard case WSSDocumentError.unknownFields(["gradient"], _) = error else {
                    return XCTFail("\(error)")
                }
            }
        }
    }

    func testRoundTripsEveryKindAndPlacement() throws {
        for placement in WSSMusicNotesLayer.Placement.allCases {
            for kind in Gradient.Kind.allCases {
                for raised in [false, true] {
                    var layer = plain
                    layer.placement = placement
                    layer.gradient = gradient(kind, angle: 271.5, position: 0.123)
                    layer.gradient?.enabled = kind != .radial
                    layer.relief = raised ? .init() : nil
                    let document = try document(layer)
                    XCTAssertEqual(
                        try WSSSceneDocumentV1.decode(data: document.encoded()), document)
                }
            }
        }
    }

    func testRejectsInvalidValues() throws {
        for change: (inout Gradient) -> Void in [
            { $0.angle = 361 }, { $0.angle = .nan }, { $0.position = 1.1 },
            { $0.position = -0.1 }, { $0.end.red = 2 },
        ] {
            var layer = plain
            layer.gradient = gradient()
            change(&layer.gradient!)
            XCTAssertThrowsError(try layer.validate())
        }
        var layer = plain
        layer.gradient = gradient()
        let bytes = try document(layer).encoded()
        for (key, value) in [("angle", 400 as Any), ("kind", "conic"), ("middle", 1)] {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            var layers = try XCTUnwrap(object["layers"] as? [[String: Any]])
            var stored = try XCTUnwrap(layers[0]["gradient"] as? [String: Any])
            stored[key] = value
            layers[0]["gradient"] = stored
            object["layers"] = layers
            let changed = try JSONSerialization.data(withJSONObject: object)
            XCTAssertThrowsError(try WSSSceneDocumentV1.decode(data: changed), key)
        }
    }
}

final class WSSMusicNotesGradientRenderingTests: XCTestCase {
    private let side = 256

    private func note(
        _ gradient: Gradient?, _ symbol: WSSMusicNoteSymbol = .quarter
    ) -> WSSMusicNotesLayer {
        var layer = WSSMusicNotesLayer(region: .init(x: 0, y: 0, width: 256, height: 256))
        layer.placement = .freeSingle
        layer.freeSymbol = .init()
        layer.freeSymbol?.size = 160
        layer.freeSymbol?.symbol = symbol
        layer.freeSymbol?.opacity = 1
        layer.gradient = gradient
        return layer
    }

    private func resources(_ layers: [WSSMusicNotesLayer]) throws -> WSSStaticResources {
        try WSSStaticResources(
            scene: WSSScene(width: 256, height: 256, layers: layers.map { .musicNotes($0) }),
            assets: WSSStaticTests.Assets(values: [:]), device: WSSStaticTests().device())
    }

    /// Blue, green, red and alpha of every pixel.
    private func frame(_ r: WSSStaticResources, _ time: Double = 0) throws -> [UInt8] {
        let target = try WSSRippleChainTests().target(r.device, width: side, height: side)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .store
        let command = try XCTUnwrap(r.queue.makeCommandBuffer())
        try r.encode(
            command: command, descriptor: pass, size: CGSize(width: side, height: side),
            time: time)
        command.commit()
        command.waitUntilCompleted()
        XCTAssertEqual(command.status, .completed)
        var data = [UInt8](repeating: 0, count: side * side * 4)
        target.getBytes(
            &data, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        return data
    }
    private func frame(_ layer: WSSMusicNotesLayer, _ time: Double = 0) throws -> [UInt8] {
        try frame(resources([layer]), time)
    }

    private struct Dot {
        var x, y: Double
        /// 0 is the first color, 1 the second.
        var share: Double
    }
    private func dots(_ image: [UInt8]) -> [Dot] {
        (0..<side * side).compactMap {
            guard image[$0 * 4 + 3] == 255 else { return nil }
            return Dot(
                x: Double($0 % side) + 0.5, y: Double($0 / side) + 0.5,
                share: Double(image[$0 * 4]) / 255)
        }
    }
    /// The gradient recomputed from the drawn shape itself.
    private func assertGradient(
        _ image: [UInt8], _ gradient: Gradient, _ note: String, line: UInt = #line
    ) throws {
        let all = dots(image)
        XCTAssertGreaterThan(all.count, 400, note, line: line)
        // The pixels of the edge are only partly covered, so the size is not exact.
        let left = try XCTUnwrap(all.map(\.x).min()) - 1
        let right = try XCTUnwrap(all.map(\.x).max()) + 1
        let top = try XCTUnwrap(all.map(\.y).min()) - 1
        let bottom = try XCTUnwrap(all.map(\.y).max()) + 1
        let angle = gradient.angle * .pi / 180
        var worst = 0.0
        for dot in all {
            let x = (dot.x - (left + right) / 2) / (right - left)
            let y = (dot.y - (top + bottom) / 2) / (bottom - top)
            let w = right - left
            let h = bottom - top
            let way =
                (x * w * cos(angle) - y * h * sin(angle))
                / (w * abs(cos(angle)) + h * abs(sin(angle)))
            let t: Double
            switch gradient.kind {
            case .linear: t = 0.5 + way
            case .radial: t = 2 * hypot(x, y)
            case .mirrored: t = 2 * abs(way)
            }
            let expected = pow(min(max(t, 0), 1), log(0.5) / log(gradient.position))
            worst = max(worst, abs(expected - dot.share))
        }
        XCTAssertLessThan(worst, 0.1, note, line: line)
    }

    func testEverySymbolShowsEveryKindOverItsOwnShape() throws {
        for symbol in WSSMusicNoteSymbol.allCases {
            for value in [
                gradient(), gradient(angle: 90), gradient(angle: 215, position: 0.3),
                gradient(.radial), gradient(.radial, position: 0.7),
                gradient(.mirrored, angle: 90), gradient(.mirrored, angle: 30, position: 0.6),
            ] {
                try assertGradient(frame(note(value, symbol)), value, "\(symbol) \(value)")
            }
        }
    }

    func testGradientBelongsToTheNoteNotToTheScreen() throws {
        let value = gradient(angle: 90)
        let home = try frame(note(value))
        // Moved by whole pixels it is the same picture.
        var moved = note(value)
        moved.freePosition = SIMD2(140, 121)
        let shifted = try frame(moved)
        for y in 10..<240 {
            for x in 0..<240 {
                for channel in 0..<4 {
                    let a = Int(home[(y * side + x) * 4 + channel])
                    let b = Int(shifted[((y + 7) * side + x + 12) * 4 + channel])
                    if abs(a - b) > 2 { return XCTFail("\(x), \(y): \(a) \(b)") }
                }
            }
        }
        // At half the size it spans the smaller shape.
        var small = note(value)
        small.freeSymbol?.size = 80
        try assertGradient(frame(small), value, "small")
        // A quarter turn turns the colors with the shape.
        var turning = note(value)
        turning.freeSymbol?.rotationMode = .continuous
        turning.freeSymbol?.spinPeriod = 8
        turning.freeSymbol?.spinAxis = .imagePlane
        let r = try resources([turning])
        let upright = try frame(r)
        for (time, clockwise) in [(2.0, 1), (6.0, 3)] {
            let turned = try frame(r, time)
            func difference(_ quarters: Int) -> Int {
                var count = 0
                for y in 0..<side {
                    for x in 0..<side {
                        var place = (x, y)
                        for _ in 0..<quarters { place = (side - 1 - place.1, place.0) }
                        let a = (y * side + x) * 4
                        let b = (place.1 * side + place.0) * 4
                        guard upright[a + 3] == 255, turned[b + 3] == 255 else { continue }
                        if abs(Int(upright[a]) - Int(turned[b])) > 4 { count += 1 }
                    }
                }
                return count
            }
            // The turning direction itself is not the subject here.
            XCTAssertLessThan(min(difference(clockwise), difference(4 - clockwise)), 20)
        }
        // Seen from behind left and right are exchanged.
        turning.gradient = gradient()
        turning.freeSymbol?.spinAxis = .vertical
        let sides = try resources([turning])
        let back = try frame(sides, 4)
        let front = try frame(sides)
        var compared = 0
        for y in 0..<side {
            for x in 0..<side {
                let a = (y * side + x) * 4
                let b = (y * side + side - 1 - x) * 4
                guard front[a + 3] == 255, back[b + 3] == 255 else { continue }
                compared += 1
                XCTAssertLessThan(abs(Int(front[a]) - Int(back[b])), 5)
            }
        }
        XCTAssertGreaterThan(compared, 400)
    }

    func testMovingNotesEachCarryTheWholeGradient() throws {
        for path in [false, true] {
            var layer = WSSMusicNotesLayer(region: .init(x: -64, y: -64, width: 384, height: 384))
            layer.notes.count = 1
            layer.notes.size = 90
            layer.notes.opacity = 1
            layer.notes.speed = 40
            layer.notes.symbols = [.eighth]
            layer.notes.hover = true
            layer.gradient = gradient(angle: 90)
            if path {
                layer.path = .editorDefault
                layer.perspective = .init()
                layer.perspective?.enabled = true
                layer.perspective?.start = 60
                layer.perspective?.end = 140
            }
            let r = try resources([layer])
            var seen = 0
            for time in stride(from: 0.0, to: 12, by: 0.5) {
                let all = dots(try frame(r, time))
                let rows = all.map(\.y)
                let columns = all.map(\.x)
                guard let top = rows.min(), let bottom = rows.max(), bottom - top > 30,
                    top > 4, bottom < 252, columns.min()! > 4, columns.max()! < 252
                else { continue }
                seen += 1
                let height = bottom - top
                func share(_ part: ClosedRange<Double>) -> Double {
                    let found = all.filter { part.contains(($0.y - top) / height) }
                    return found.reduce(0) { $0 + $1.share } / Double(max(found.count, 1))
                }
                XCTAssertGreaterThan(share(0...0.1), share(0.9...1) + 0.6, "\(path) \(time)")
            }
            XCTAssertGreaterThan(seen, 1, "path \(path)")
        }
    }

    /// Two equal colors are the plain color with every surface and in every arrangement.
    func testEqualColorsAreThePlainColorEverywhere() throws {
        var same = gradient()
        same.start = blue
        var layers: [(String, WSSMusicNotesLayer)] = []
        for profile in [nil] + WSSMusicNotesRelief.Profile.allCases.map(Optional.some) {
            for pattern in [nil, WSSReliefPattern.Kind.hammered, .weave] {
                for form in WSSReliefPattern.Form.allCases {
                    guard profile != nil || pattern == nil, pattern != nil || form == .raised
                    else { continue }
                    var layer = note(nil, .trebleClef)
                    if let profile {
                        layer.relief = .init()
                        layer.relief?.choose(profile)
                        layer.relief?.metallic = pattern == .weave ? 0 : 1
                        layer.relief?.shadow = .init()
                        layer.relief?.shadow?.enabled = true
                        layer.relief?.outline = .init()
                        layer.relief?.outline?.enabled = true
                    }
                    if let pattern {
                        layer.relief?.pattern = .init(pattern)
                        layer.relief?.pattern?.enabled = true
                        layer.relief?.pattern?.form = form
                    }
                    layers.append(
                        ("\(String(describing: profile)) \(String(describing: pattern))", layer))
                }
            }
        }
        var moving = WSSMusicNotesLayer(region: .init(x: 0, y: 0, width: 256, height: 256))
        moving.notes.count = 20
        moving.notes.rotation = true
        layers.append(("moving", moving))
        moving.path = .editorDefault
        layers.append(("path", moving))
        moving.placement = .anchoredSingle
        layers.append(("attached", moving))
        for (name, layer) in layers {
            var plain = layer
            plain.notes.color = blue
            plain.freeSymbol?.color = blue
            plain.anchoredSymbol = .init()
            plain.anchoredSymbol?.color = blue
            var colored = plain
            colored.notes.color = yellow
            colored.freeSymbol?.color = yellow
            colored.anchoredSymbol?.color = yellow
            colored.gradient = same
            let a = try frame(plain, 1.3)
            let b = try frame(colored, 1.3)
            XCTAssertGreaterThan(a.max() ?? 0, 50, name)
            let worst = zip(a, b).map { abs(Int($0) - Int($1)) }.max()
            XCTAssertLessThanOrEqual(worst ?? 255, 1, name)
        }
    }

    /// Light, shadow and outline stay; only the base color changes from place to place.
    func testRaisedNotesKeepLightShadowAndOutline() throws {
        var layer = note(gradient(angle: 90))
        layer.relief = .init()
        layer.relief?.metallic = 0
        layer.relief?.shadow = .init()
        layer.relief?.shadow?.enabled = true
        layer.relief?.shadow?.distance = 0.08
        layer.relief?.outline = .init()
        layer.relief?.outline?.enabled = true
        let colored = try frame(layer)
        layer.gradient = nil
        let plain = try frame(layer)
        for index in stride(from: 3, to: colored.count, by: 4) {
            XCTAssertEqual(colored[index], plain[index])
        }
        let shadow = stride(from: 0, to: colored.count, by: 4).filter {
            plain[$0 + 3] > 20 && plain[$0] == 0 && plain[$0 + 2] == 0
        }
        XCTAssertGreaterThan(shadow.count, 60)
        XCTAssertTrue(shadow.allSatisfy { colored[$0] == 0 && colored[$0 + 2] == 0 })
        let red = Set(stride(from: 2, to: colored.count, by: 4).map { colored[$0] })
        XCTAssertGreaterThan(red.count, 60)
    }

    func testChangesNeedNoNewFieldsAndTurnedOffIsThePlainNote() throws {
        func model(_ layers: [WSSMusicNotesLayer]) throws -> WSSSceneDocumentV1 {
            var model = try WSSPathLinkFormatTests.unlinkedScene()
            model.layers = layers.map { .init(content: .musicNotes($0)) }
            return model
        }
        for raised in [false, true] {
            var layer = note(nil)
            layer.relief = raised ? .init() : nil
            let plain = try resources([layer])
            let bytes = plain.textureBytes
            let count = WSSMusicNotesPreparedMotif.preparations
            var off = layer
            off.gradient = gradient()
            off.gradient?.enabled = false
            XCTAssertEqual(off.activeGradient, nil)
            XCTAssertEqual(
                try resources([off]).musicNotes?.reliefDemand, plain.musicNotes?.reliefDemand)
            XCTAssertEqual(try frame(off), try frame(plain))
            var old = layer
            layer.gradient = gradient()
            // The first gradient needs its shaders, but no new shapes and no textures.
            XCTAssertNil(try plain.updatingTransforms(from: model([old]), to: model([layer])))
            var r = try resources([layer])
            let first = r
            XCTAssertEqual(r.textureBytes, bytes)
            old = layer
            for kind in Gradient.Kind.allCases {
                for angle in [0.0, 90, 200] {
                    layer.gradient = gradient(kind, angle: angle, position: 0.4)
                    layer.gradient?.end.green = Float(angle / 400)
                    r = try XCTUnwrap(r.updatingTransforms(from: model([old]), to: model([layer])))
                    XCTAssertTrue(r.musicNotes === first.musicNotes)
                    XCTAssertEqual(try frame(r), try frame(layer))
                    old = layer
                }
            }
            layer.gradient?.enabled = false
            // Raised notes without it have their own shaders, like those without a pattern.
            let without = try r.updatingTransforms(from: model([old]), to: model([layer]))
            XCTAssertEqual(without == nil, raised)
            XCTAssertEqual(try frame(without ?? resources([layer])), try frame(plain))
            XCTAssertEqual(WSSMusicNotesPreparedMotif.preparations, count, "raised \(raised)")
        }
    }

    func testTheRestingCanvasShowsTheGradient() throws {
        var layer = note(gradient(.mirrored, angle: 90))
        layer.freeSymbol?.rotationMode = .continuous
        var model = try WSSPathLinkFormatTests.unlinkedScene()
        model.layers = [.init(content: .musicNotes(layer))]
        guard
            case .musicNotes(let still) = WSSStaticComposition.model(model).layers[0].content
        else { return XCTFail() }
        XCTAssertEqual(still.gradient, layer.gradient)
        try assertGradient(frame(still, 3), gradient(.mirrored, angle: 90), "canvas")
    }

    func testLayersSideBySideKeepTheirOwnColors() throws {
        var other = note(nil, .eighth)
        other.freePosition = SIMD2(10_000, 0)
        let alone = try frame(note(nil))
        XCTAssertEqual(alone, try frame(resources([withGradient(other), note(nil)])))
        let colored = try frame(note(gradient()))
        XCTAssertEqual(colored, try frame(resources([other, note(gradient())])))
        var second = withGradient(other)
        second.gradient = gradient(.radial, position: 0.2)
        XCTAssertEqual(colored, try frame(resources([second, note(gradient()), second])))
    }
    private func withGradient(_ layer: WSSMusicNotesLayer) -> WSSMusicNotesLayer {
        var layer = layer
        layer.gradient = gradient()
        return layer
    }
}

@MainActor final class WSSMusicNotesGradientEditorTests: XCTestCase {
    private var fixtures: WSSEditorLivePreviewTests!
    private var project: WSSLoadedEditorProject!
    private var doc: WSSEditorDocument!
    private var id: WSSLayerID!

    override func setUp() async throws {
        fixtures = WSSEditorLivePreviewTests()
        try await fixtures.setUp()
        let loaded = try await fixtures.project("WSS-Music-Notes-Paths")
        project = loaded
        let storage = fixtures.helper.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([loaded.handle.wallpaper]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        doc = WSSEditorDocument(
            project: loaded,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: loaded.handle)
                return try await store.commitWSSManifest(candidate)
            })
        id = doc.identity.layers[0].id
        doc.select(.layer(id))
    }

    override func tearDown() async throws {
        doc?.close()
        await doc?.waitForDraftCleanup()
        try await fixtures?.tearDown()
    }

    private func layer(_ line: UInt = #line) throws -> WSSMusicNotesLayer {
        try XCTUnwrap(doc.musicNotesLayer(id), line: line)
    }
    private func add() throws {
        try doc.changeMusicNotesPlacement(id, name: "Gradient") { $0.gradient = .init() }
    }

    func testSliderDragIsOneUndoStepAndBadValuesAreRefused() throws {
        // Without a gradient there is nothing to change.
        XCTAssertFalse(doc.beginMusicNotesGradient(.angle, layer: id))
        try doc.setMusicNotesGradient(.angle, value: 5, layer: id)
        XCTAssertNil(try layer().gradient)
        try add()
        let before = try layer()
        for parameter in Gradient.Parameter.allCases {
            let range = parameter.range
            XCTAssertTrue(doc.beginMusicNotesGradient(parameter, layer: id))
            for value in [range.upperBound, 12.5, range.lowerBound] {
                try doc.setMusicNotesGradient(parameter, value: value, layer: id)
                XCTAssertEqual(parameter.value(in: try layer().gradient), value)
            }
            doc.endMusicNotesGradient()
            XCTAssertEqual(doc.undoManager.undoActionName, parameter.title)
            doc.undoManager.undo()
            XCTAssertEqual(try layer(), before)
            doc.undoManager.redo()
            XCTAssertEqual(parameter.value(in: try layer().gradient), range.lowerBound)
            doc.undoManager.undo()
            for bad in [range.lowerBound - 0.1, range.upperBound + 0.1, .nan] {
                XCTAssertThrowsError(
                    try doc.setMusicNotesGradient(parameter, value: bad, layer: id))
            }
            XCTAssertEqual(try layer(), before)
        }
        // Undo during an open drag ends it, another change does too.
        XCTAssertTrue(doc.beginMusicNotesGradient(.angle, layer: id))
        try doc.setMusicNotesGradient(.angle, value: 10, layer: id)
        doc.undoManager.undo()
        XCTAssertNil(doc.musicNotesGradientDrag)
        XCTAssertEqual(try layer(), before)
        XCTAssertTrue(doc.beginMusicNotesGradient(.angle, layer: id))
        try doc.setMusicNotesGradient(.angle, value: 10, layer: id)
        try doc.changeMusicNotes(id, name: "Size") { $0.size = 77 }
        XCTAssertNil(doc.musicNotesGradientDrag)
        doc.undoManager.undo()
        XCTAssertEqual(try layer().gradient?.angle, 10)
        doc.undoManager.undo()
        XCTAssertEqual(try layer(), before)
    }

    func testMaterialsAndResetsKeepWhatIsNotTheirs() throws {
        try add()
        try doc.setMusicNotesReliefEnabled(true, layer: id)
        try doc.applyMusicNotesMaterial(.copper, layer: id)
        XCTAssertEqual(try layer().gradient, .init())
        try doc.resetMusicNotesRelief(id)
        XCTAssertEqual(try layer().gradient, .init())
        try doc.changeMusicNotesPlacement(id, name: "Single") {
            $0.placement = .freeSingle
            $0.freeSymbol = .init()
        }
        XCTAssertEqual(try layer().gradient, .init())
        let before = try layer()
        try doc.resetMusicNotes(id)
        XCTAssertNil(try layer().gradient)
        doc.undoManager.undo()
        XCTAssertEqual(try layer(), before)
        doc.undoManager.redo()
        XCTAssertNil(try layer().gradient)
    }

    func testDuplicateSaveAndReopen() async throws {
        try add()
        try doc.setMusicNotesGradient(.position, value: 33.3, layer: id)
        let ids = Set(doc.identity.layers.map(\.id))
        try await doc.duplicateLayer(id)
        let copy = try XCTUnwrap(doc.identity.layers.first { !ids.contains($0.id) }).id
        XCTAssertEqual(doc.musicNotesLayer(copy)?.gradient, try layer().gradient)
        try doc.setMusicNotesGradient(.angle, value: 12, layer: copy)
        try doc.changeMusicNotesPlacement(copy, name: "Off") { $0.gradient?.enabled = false }
        XCTAssertEqual(try layer().gradient?.angle, 270)
        let expected = doc.state.workingModel
        let saved = await doc.save()
        XCTAssertTrue(saved)
        let reopened = try await WSSEditorProjectLoader().load(project.handle.wallpaper)
        XCTAssertEqual(reopened.document, expected)
        XCTAssertTrue(
            reopened.document.layers.contains { layer in
                guard case .musicNotes(let notes) = layer.content else { return false }
                return notes.gradient?.position == 33.3 / 100 && notes.gradient?.enabled == true
            })
    }

    func testPausedPreviewShowsChangesWithoutNewPreparation() async throws {
        await doc.waitForPreview()
        let plain = try XCTUnwrap(doc.previewResources)
        XCTAssertEqual(plain.musicNotes?.reliefDemand.hasGradients, false)
        try add()
        await doc.waitForPreview()
        let resources = try XCTUnwrap(doc.previewResources)
        XCTAssertEqual(resources.musicNotes?.reliefDemand.hasGradients, true)
        let surface = WSSPreviewSurface(document: doc)
        defer { surface.shutdown() }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 300), styleMask: .titled,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = surface
        window.orderFrontRegardless()
        defer { window.close() }
        surface.update(resources: resources, playing: false)
        surface.layoutSubtreeIfNeeded()
        let shown = try XCTUnwrap(surface.player).elapsed
        try doc.setMusicNotesGradient(.angle, value: 12, layer: id)
        await doc.waitForPreview()
        let next = try XCTUnwrap(doc.previewResources)
        XCTAssertTrue(next.musicNotes === resources.musicNotes)
        XCTAssertFalse(next === resources)
        surface.update(resources: next, playing: false)
        XCTAssertEqual(try XCTUnwrap(surface.player).elapsed, shown, accuracy: 1e-6)
    }

    // MARK: Inspector

    private struct Inspector: View {
        @ObservedObject var document: WSSEditorDocument
        let layer: WSSLayerID
        var body: some View {
            WSSMusicNotesParameterControls(document: document, layer: layer)
                .padding(12).frame(width: 330, height: 3200, alignment: .top)
        }
    }

    private func nodes(_ any: Any, _ depth: Int = 0) -> [NSObject] {
        guard depth < 60, let object = any as? NSObject else { return [] }
        let selector = #selector(NSAccessibilityProtocol.accessibilityChildren)
        let children =
            object.responds(to: selector)
            ? object.value(forKey: "accessibilityChildren") as? [Any] ?? [] : []
        return [object] + children.flatMap { nodes($0, depth + 1) }
    }
    private func text(_ node: NSObject, _ key: String) -> String {
        guard node.responds(to: NSSelectorFromString(key)), let value = node.value(forKey: key)
        else { return "" }
        return "\(value)"
    }

    private func press(_ element: NSObject) {
        _ = element.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
    }

    func testInspectorShowsWhatTheKindNeeds() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
        let host = NSHostingView(rootView: Inspector(document: doc, layer: id))
        let window = NSWindow(
            contentRect: NSRect(x: 40, y: 40, width: 330, height: 3200), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        func settle() async throws {
            for _ in 0..<4 {
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(50))
            }
        }
        func element(_ name: String) -> NSObject? {
            nodes(host).first {
                text($0, "accessibilityIdentifier") == "wss.musicNotes." + name
            }
        }
        func shown() -> Set<String> {
            Set(
                nodes(host).map { text($0, "accessibilityIdentifier") }
                    .filter { $0.contains("radient") }
                    .map { String($0.dropFirst("wss.musicNotes.".count)) })
        }
        func wells(_ view: NSView) -> [NSColorWell] {
            ((view as? NSColorWell).map { [$0] } ?? []) + view.subviews.flatMap(wells)
        }
        func titles() -> Set<String> { Set(wells(host).compactMap { $0.accessibilityLabel() }) }
        let single = WSSMusicNotesText.text("color")
        let ends = Set(["gradientStart", "gradientEnd"].map { WSSTextStrings.text($0) })

        for placement in [WSSMusicNotesLayer.Placement.animatedPath, .freeSingle] {
            let color = WSSFogConfiguration.Color(red: 0.1, green: 0.2, blue: 0.3)
            try doc.changeMusicNotesPlacement(id, name: "Placement") {
                $0.placement = placement
                if placement == .freeSingle { $0.freeSymbol = .init() }
                $0.shownColor = color
                $0.gradient = nil
            }
            try await settle()
            XCTAssertEqual(shown(), ["gradient"], "\(placement)")
            XCTAssertTrue(titles().contains(single))
            XCTAssertTrue(titles().isDisjoint(with: ends))
            // The switch starts with the color it replaces, in one Undo step.
            let before = try layer()
            let toggle = try XCTUnwrap(element("gradient"))
            press(toggle)
            try await settle()
            var expected = Gradient()
            expected.start = color
            XCTAssertEqual(try layer().gradient, expected)
            doc.undoManager.undo()
            XCTAssertEqual(try layer(), before)
            doc.undoManager.redo()
            try await settle()
            XCTAssertFalse(titles().contains(single))
            XCTAssertTrue(titles().isSuperset(of: ends))
            let standard: Set = [
                "gradient", "gradientSwap", "gradientKind", "slider.gradientAngle",
                "slider.gradientPosition",
                // A new layer has no gradient.
                "reset.gradient",
            ]
            XCTAssertEqual(shown(), standard)
            try doc.changeMusicNotesPlacement(id, name: "Kind") { $0.gradient?.kind = .radial }
            try await settle()
            XCTAssertEqual(
                shown(),
                standard.subtracting(["slider.gradientAngle"]).union(["reset.gradientKind"]))
            try doc.changeMusicNotesPlacement(id, name: "Kind") { $0.gradient?.kind = .mirrored }
            try doc.setMusicNotesGradient(.angle, value: 45, layer: id)
            try await settle()
            XCTAssertEqual(shown(), standard.union(["reset.gradientAngle", "reset.gradientKind"]))
            // VoiceOver reads the number in its unit.
            let slider = try XCTUnwrap(element("slider.gradientAngle"))
            let spoken = text(slider, "accessibilityValueDescription")
            XCTAssertTrue(spoken.hasPrefix("45"), spoken)
            XCTAssertGreaterThan(spoken.count, 2, spoken)
            let reset = try XCTUnwrap(element("reset.gradientAngle"))
            press(reset)
            try await settle()
            XCTAssertEqual(try layer().gradient?.angle, 270)
            XCTAssertFalse(shown().contains("reset.gradientAngle"))
            let swap = try XCTUnwrap(element("gradientSwap"))
            let ordered = try XCTUnwrap(layer().gradient)
            press(swap)
            try await settle()
            XCTAssertEqual(try layer().gradient?.start, ordered.end)
            XCTAssertEqual(try layer().gradient?.end, ordered.start)
            // Turned off and on again it keeps its settings.
            let kept = try layer()
            for enabled in [false, true] {
                let toggle = try XCTUnwrap(element("gradient"))
                press(toggle)
                try await settle()
                XCTAssertEqual(try layer().gradient?.enabled, enabled)
            }
            XCTAssertEqual(try layer(), kept)
        }
    }

    func testTextsExistInBothLanguages() throws {
        for language in ["de", "en"] {
            let path = try XCTUnwrap(
                Localization.bundle.path(forResource: language, ofType: "lproj"))
            let bundle = try XCTUnwrap(Bundle(path: path))
            func shown(_ key: String) -> String {
                bundle.localizedString(forKey: key, value: key, table: nil)
            }
            let help = shown("editor.musicNotes.gradientHelp")
            XCTAssertNotEqual(help, "editor.musicNotes.gradientHelp", language)
            XCTAssertNotEqual(help, shown("editor.text.gradientHelp"), language)
        }
        XCTAssertNotEqual(
            WSSMaterialSubject.notes.gradient("gradientHelp"),
            WSSMaterialSubject.letters.gradient("gradientHelp"))
    }
}
