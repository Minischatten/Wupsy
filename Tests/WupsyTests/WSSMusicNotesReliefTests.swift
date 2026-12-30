import Metal
import XCTest

@testable import Wupsy

private typealias Relief = WSSMusicNotesRelief

private func shaded() -> Relief {
    var relief = Relief()
    relief.shadow = .init()
    relief.shadow?.enabled = true
    relief.outline = .init()
    relief.outline?.enabled = true
    return relief
}

// Freeze the previous reader's allowlist independently of the current layer keys.
private struct PreviousNotesKeys: Decodable {
    init(from decoder: Decoder) throws {
        try decoder.fields([
            "type", "name", "visible", "region", "musicNotes", "path", "staff", "placement",
            "freeSymbol", "anchoredSymbol", "freePosition", "anchorPosition", "alignToPath",
            "depth", "perspective", "pathLink", "surface",
        ])
    }
}

private let legacyScene = Data(
    #"{"background":[0,0,0],"canvas":{"height":64,"width":64},"format":"wss-scene","layers":[{"musicNotes":{"color":{"blue":1,"green":1,"red":1},"count":1,"direction":0,"hover":false,"opacity":1,"rotation":false,"seed":1,"size":32,"speed":0,"symbols":["quarter"]},"region":{"height":64,"width":64,"x":0,"y":0},"type":"musicNotes"}],"title":"Notes","version":1}"#
        .utf8)

final class WSSMusicNotesReliefFormatTests: XCTestCase {
    private let original = legacyScene

    func testScenesWithoutReliefKeepTheirBytesAndOlderReadersRejectIt() throws {
        var model = try WSSSceneDocumentV1.decode(data: original)
        XCTAssertEqual(try model.encoded(), original)
        guard case .musicNotes(var layer) = model.layers[0].content else { return XCTFail() }
        XCTAssertNil(layer.relief)
        func previous() throws {
            let bytes = try JSONEncoder().encode(model.layers[0])
            _ = try JSONDecoder().decode(PreviousNotesKeys.self, from: bytes)
        }
        try previous()
        layer.relief = Relief()
        layer.relief?.enabled = false
        XCTAssertNotEqual(model.layers[0].content, .musicNotes(layer))
        model.layers[0].content = .musicNotes(layer)
        XCTAssertThrowsError(try previous()) { error in
            guard case WSSDocumentError.unknownFields(["relief"], _) = error else {
                return XCTFail("\(error)")
            }
        }
        layer.relief = nil
        model.layers[0].content = .musicNotes(layer)
        XCTAssertEqual(try model.encoded(), original)
    }

    func testRoundTripsAllChoicesAndPlacements() throws {
        var model = try WSSSceneDocumentV1.decode(data: original)
        guard case .musicNotes(var layer) = model.layers[0].content else { return XCTFail() }
        for placement in WSSMusicNotesLayer.Placement.allCases {
            layer.placement = placement
            for profile in Relief.Profile.allCases {
                for clef in Relief.Clef.allCases {
                    for var relief in [Relief(), shaded()] {
                        relief.profile = profile
                        relief.width = profile.defaultWidth
                        relief.clef = clef
                        relief.light.direction = 271.5
                        layer.relief = relief
                        model.layers[0].content = .musicNotes(layer)
                        XCTAssertEqual(
                            try WSSSceneDocumentV1.decode(data: model.encoded()), model)
                    }
                }
            }
        }
        XCTAssertTrue(model.referencedPaths.isEmpty)
    }

    func testShadowAndOutlineAreOffByDefault() {
        let relief = Relief()
        XCTAssertEqual(relief.clef, .separated)
        XCTAssertNil(relief.activeShadow)
        XCTAssertEqual(relief.outlineWidth, 0)
        XCTAssertFalse(Relief.Shadow().enabled)
        XCTAssertFalse(Relief.Outline().enabled)
    }

    func testStrictFields() throws {
        let raw = try JSONEncoder().encode(shaded())
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        func rejected(_ value: [String: Any], _ note: String, line: UInt = #line) throws {
            let data = try JSONSerialization.data(withJSONObject: value)
            XCTAssertThrowsError(
                try JSONDecoder().decode(Relief.self, from: data), note, line: line)
        }
        for key in object.keys {
            var value = object
            value[key] = NSNull()
            try rejected(value, key)
            value[key] = nil
            if key == "shadow" || key == "outline" {
                let data = try JSONSerialization.data(withJSONObject: value)
                XCTAssertNoThrow(try JSONDecoder().decode(Relief.self, from: data))
            } else {
                try rejected(value, key)
            }
        }
        for (key, bad) in [
            ("profile", "square" as Any), ("clef", "both"), ("width", 0.004), ("width", 0.151),
            ("height", -0.1), ("height", 2.1), ("metallic", 1.1), ("gloss", -0.1),
            ("enabled", 1), ("pattern", 0),
        ] {
            var value = object
            value[key] = bad
            try rejected(value, key)
        }
        for (part, key, bad) in [
            ("light", "direction", 361 as Any), ("light", "intensity", 2.1),
            ("light", "reflection", -1), ("light", "color", 1), ("shadow", "distance", 0.09),
            ("shadow", "softness", 0), ("shadow", "opacity", 2), ("shadow", "color", 1),
            ("outline", "width", 0.031), ("outline", "enabled", NSNull()),
        ] {
            var value = object
            var inner = try XCTUnwrap(object[part] as? [String: Any])
            inner[key] = bad
            value[part] = inner
            try rejected(value, "\(part).\(key)")
            inner = try XCTUnwrap(object[part] as? [String: Any])
            inner[key] = nil
            guard inner.count < (object[part] as? [String: Any])?.count ?? 0 else { continue }
            value[part] = inner
            try rejected(value, "missing \(part).\(key)")
        }
        for invalid in [Double.nan, .infinity] {
            var value = Relief()
            value.light.direction = invalid
            XCTAssertThrowsError(try value.validate())
        }
    }

    func testSizesUpTo1024AndRegionLimits() throws {
        var notes = WSSMusicNotesLayer.Configuration()
        notes.size = 1024
        XCTAssertNoThrow(try notes.validate())
        notes.size = 1024.5
        XCTAssertThrowsError(try notes.validate())
        var layer = WSSMusicNotesLayer(region: .init(x: 0, y: 0, width: 200, height: 100))
        layer.placement = .anchoredSingle
        layer.anchoredSymbol = .init()
        layer.anchoredSymbol?.size = 1024
        try layer.validate()
        XCTAssertEqual(layer.drawnSingleSize, 48)
        layer.placement = .freeSingle
        layer.freeSymbol = layer.anchoredSymbol
        XCTAssertEqual(layer.drawnSingleSize, 1024)
    }
}

final class WSSMusicNotesReliefRenderingTests: XCTestCase {
    private let pixels = stride(from: 0, to: 128 * 128 * 4, by: 4)

    private func note(_ relief: Relief? = Relief()) -> WSSMusicNotesLayer {
        var layer = WSSMusicNotesLayer(region: .init(x: 0, y: 0, width: 128, height: 128))
        layer.placement = .freeSingle
        layer.freeSymbol = .init()
        layer.freeSymbol?.size = 100
        layer.freeSymbol?.symbol = .quarter
        layer.freeSymbol?.opacity = 1
        layer.relief = relief
        return layer
    }

    private func resources(_ layers: [WSSMusicNotesLayer]) throws -> WSSStaticResources {
        try WSSStaticResources(
            scene: WSSScene(width: 128, height: 128, layers: layers.map { .musicNotes($0) }),
            assets: WSSStaticTests.Assets(values: [:]), device: WSSStaticTests().device())
    }

    private func frame(
        _ r: WSSStaticResources, _ time: Double = 0, side: Int = 128
    ) throws -> [UInt8] {
        let target = try WSSRippleChainTests().target(r.device, width: side, height: side)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .store
        let command = try XCTUnwrap(r.queue.makeCommandBuffer())
        try r.encode(
            command: command, descriptor: pass, size: CGSize(width: side, height: side), time: time)
        command.commit()
        command.waitUntilCompleted()
        XCTAssertEqual(command.status, .completed)
        var data = [UInt8](repeating: 0, count: side * side * 4)
        target.getBytes(
            &data, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        return data
    }

    /// Root mean square difference to the same note drawn four times finer and averaged, over
    /// places that are fully covered.
    private func roughness(_ layer: WSSMusicNotesLayer, side: Int) throws -> Double {
        let r = try resources([layer])
        let plain = try frame(r, side: side)
        let fine = try frame(r, side: side * 4)
        var sum = 0.0
        var count = 0.0
        for y in 0..<side {
            for x in 0..<side where plain[(y * side + x) * 4 + 3] == 255 {
                var mean = 0.0
                for dy in 0..<4 {
                    for dx in 0..<4 {
                        mean += Double(fine[((y * 4 + dy) * side * 4 + x * 4 + dx) * 4]) / 16
                    }
                }
                let d = Double(plain[(y * side + x) * 4]) - mean
                sum += d * d
                count += 1
            }
        }
        XCTAssertGreaterThan(count, 1000)
        return (sum / count).squareRoot()
    }

    func testDisabledReliefDrawsAndPreparesTheFlatNote() throws {
        let flat = try resources([note(nil)])
        var off = Relief()
        off.enabled = false
        let disabled = try resources([note(off)])
        XCTAssertEqual(try frame(flat), try frame(disabled))
        XCTAssertEqual(flat.textureBytes, disabled.textureBytes)
        XCTAssertEqual(disabled.musicNotes?.reliefDemand, .init())
        // A flat layer keeps its exact pixels beside a raised one.
        var hidden = note()
        hidden.freeSymbol?.opacity = 0.5
        hidden.freePosition = SIMD2(10_000, 0)
        XCTAssertEqual(try frame(flat), try frame(resources([hidden, note(nil)])))
    }

    func testRaisedNoteKeepsShapeAndShowsLight() throws {
        let flat = try frame(resources([note(nil)]))
        let raised = try frame(resources([note()]))
        // Beyond two pixels around the contour both cover the same places.
        var inner = 0
        for y in 2..<126 {
            for x in 2..<126 {
                let around = (-2...2).flatMap { dy in
                    (-2...2).map { flat[((y + dy) * 128 + x + $0) * 4 + 3] }
                }
                let alpha = raised[(y * 128 + x) * 4 + 3]
                if around.allSatisfy({ $0 == 0 }) { XCTAssertEqual(alpha, 0, "\(x), \(y)") }
                if around.allSatisfy({ $0 == 255 }) {
                    XCTAssertEqual(alpha, 255, "\(x), \(y)")
                    inner += 1
                }
            }
        }
        XCTAssertGreaterThan(inner, 200)
        let values = Set(pixels.filter { raised[$0 + 3] == 255 }.map { raised[$0] })
        XCTAssertGreaterThan(values.count, 40)
        XCTAssertTrue(pixels.allSatisfy { raised[$0] <= raised[$0 + 3] })
    }

    /// Slanted bevels and rims are drawn evenly, without dashes from differences between pixels.
    func testSlantedBevelsAndRimsAreSteady() throws {
        // With one look per pixel the values were 11.6, 12.5, 11.6, 8.9 and 6.0.
        for (profile, width, limit) in [
            (Relief.Profile.rim, 0.01, 8.0), (.rim, 0.02, 8), (.rim, 0.03, 7.5), (.rim, 0.045, 7),
            (.bevel, 0.03, 4),
        ] {
            var layer = note()
            layer.freeSymbol?.symbol = .double
            layer.relief?.profile = profile
            layer.relief?.width = width
            XCTAssertLessThan(try roughness(layer, side: 512), limit, "\(profile) \(width)")
        }
        // The clef with separated strokes: 21.6 with one look, now 13.2.
        var clef = note()
        clef.freeSymbol?.symbol = .trebleClef
        clef.relief?.profile = .rim
        clef.relief?.width = 0.015
        XCTAssertLessThan(try roughness(clef, side: 512), 16)
    }

    /// Bevels and rims run evenly along the strokes of the clef with joined strokes. Their light
    /// must not break up into waves and dots at any width.
    func testJoinedClefKeepsEvenEdges() throws {
        // With distance and stroke width from the mask the largest value was 20.1, now it is
        // 6.4. At the default widths of 4.5 and 3 percent they were 9.4 and 4.3.
        let contour = try XCTUnwrap(WSSMusicNotesContour.load()[.trebleClef])
        let stroke = try XCTUnwrap((contour.strokes ?? []).compactMap(WSSReliefStroke.init).first)
        // Away from crossings: the thin upright stroke and the wide outer turn.
        let stretches = [(0.61, 0.70, 0.28, 0.33), (0.50, 0.68, 0.05, 0.10)].map { area in
            stroke.points.filter {
                (area.0...area.1).contains(Double($0.y)) && (area.2...area.3).contains(Double($0.x))
            }
        }
        for profile in [Relief.Profile.rim, .bevel] {
            for width in [0.01, 0.015, 0.02, 0.03, 0.035, 0.045] {
                var layer = note()
                layer.freeSymbol?.symbol = .trebleClef
                layer.relief?.clef = .joined
                layer.relief?.profile = profile
                layer.relief?.width = width
                let image = try frame(resources([layer]), side: 2048)
                for (name, stretch) in zip(["thin", "wide"], stretches) {
                    let worst = unevenness(image, along: stretch)
                    XCTAssertLessThan(worst, width == 0.045 ? 4 : 8, "\(profile) \(width) \(name)")
                }
            }
        }
    }

    /// The largest deviation from a short mean along lines beside the middle of a stroke, in a
    /// picture of 2048 pixels.
    private func unevenness(_ image: [UInt8], along points: [SIMD4<Float>]) -> Double {
        func light(_ x: Double, _ y: Double) -> Double {
            // Between the pixels around a place in motif units.
            let px = (x - 0.25) * 1600 + 1023.5
            let py = (y - 0.5) * 1600 + 1023.5
            let (x0, y0) = (Int(px), Int(py))
            let (fx, fy) = (px - Double(x0), py - Double(y0))
            func at(_ x: Int, _ y: Int) -> Double { Double(image[(y * 2048 + x) * 4]) }
            return (at(x0, y0) * (1 - fx) + at(x0 + 1, y0) * fx) * (1 - fy)
                + (at(x0, y0 + 1) * (1 - fx) + at(x0 + 1, y0 + 1) * fx) * fy
        }
        var worst = 0.0
        // From the middle to three quarters of the half width on both sides.
        for offset in stride(from: -0.75, through: 0.75, by: 0.075) {
            var line: [Double] = []
            for (a, b) in zip(points, points.dropFirst()) {
                let e = SIMD2(Double(b.x - a.x), Double(b.y - a.y))
                let length = (e.x * e.x + e.y * e.y).squareRoot()
                let steps = max(Int((length / 0.00135).rounded()), 1)
                for i in 0..<steps {
                    let t = Double(i) / Double(steps)
                    let side = offset * (Double(a.z) + Double(b.z - a.z) * t) / length
                    line.append(
                        light(
                            Double(a.x) + e.x * t - e.y * side, Double(a.y) + e.y * t + e.x * side))
                }
            }
            XCTAssertGreaterThan(line.count, 50)
            var sum = 0.0
            for i in 4..<(line.count - 4) {
                let d = line[i] - line[(i - 4)...(i + 4)].reduce(0, +) / 9
                sum += d * d
            }
            worst = max(worst, (sum / Double(line.count - 8)).squareRoot())
        }
        return worst
    }

    /// The exact values follow the strokes: half the width on their center line, the distance to
    /// the common contour, and no contour where strokes meet.
    func testJoinedClefEdgesFollowTheStrokes() throws {
        let contour = try XCTUnwrap(WSSMusicNotesContour.load()[.trebleClef])
        let lines = (contour.strokes ?? []).compactMap(WSSReliefStroke.init)
        let dot = try XCTUnwrap(contour.ellipses?.first)
        let center = SIMD2(Float(dot.x), Float(dot.y))
        let edges = WSSReliefEdges(lines: lines, dots: [SIMD3(center, Float(dot.a))])
        // A stroke away from others, its side and the ground beside it.
        let across = SIMD2<Float>(0.971, -0.24)
        for (offset, distance) in [(Float(0), Float(-0.016)), (0.008, -0.008), (0.026, 0.01)] {
            let value = edges.values(SIMD2(0.303, 0.6585) + across * offset)
            XCTAssertEqual(value.x, distance, accuracy: 0.001)
            // The wider strokes nearby count a little.
            XCTAssertEqual(value.y, 0.016, accuracy: 0.002)
        }
        let middle = edges.values(center)
        XCTAssertEqual(middle.x, -Float(dot.a), accuracy: 0.002)
        XCTAssertEqual(middle.y, Float(dot.a), accuracy: 0.004)
        // Where the strokes cross, the contour is farther away than half of either width.
        XCTAssertLessThan(edges.values(SIMD2(0.252, 0.331)).x, -0.02)
    }

    /// The bright side stays towards the light when the note turns.
    func testLightStaysFixedOnScreen() throws {
        var layer = note()
        layer.freeSymbol?.rotationMode = .continuous
        layer.freeSymbol?.spinPeriod = 8
        layer.relief?.light.direction = 90
        layer.relief?.metallic = 0
        layer.relief?.gloss = 0
        let r = try resources([layer])
        for time in [0.0, 2, 4, 6] {
            let data = try frame(r, time)
            // Compares both ends of every column through the note.
            var upper = 0
            var lower = 0
            for x in 0..<128 {
                let column = (0..<128).filter { data[($0 * 128 + x) * 4 + 3] == 255 }
                guard let top = column.first, let bottom = column.last, bottom - top > 8
                else { continue }
                upper += Int(data[((top + 2) * 128 + x) * 4])
                lower += Int(data[((bottom - 2) * 128 + x) * 4])
            }
            XCTAssertGreaterThan(upper, lower, "\(time)")
        }
    }

    func testShadowFallsAwayFromTheLightAndFadesWithTheRegion() throws {
        var relief = Relief()
        relief.shadow = .init()
        relief.shadow?.enabled = true
        relief.shadow?.distance = 0.08
        relief.light.direction = 180
        let plain = try frame(resources([note()]))
        let shadowed = try frame(resources([note(relief)]))
        let extra = pixels.filter { plain[$0 + 3] == 0 && shadowed[$0 + 3] > 40 }
        XCTAssertGreaterThan(extra.count, 60)
        XCTAssertTrue(extra.allSatisfy { shadowed[$0] == 0 })
        // Every shadow pixel lies to the right of some part of the note in its row.
        for i in extra {
            let row = i / 4 / 128 * 128
            XCTAssertTrue((row..<(i / 4)).contains { plain[$0 * 4 + 3] > 0 })
        }
        // Moving notes never leave their rectangle, with shadow and outline.
        var moving = WSSMusicNotesLayer(region: .init(x: 24, y: 24, width: 80, height: 80))
        moving.notes.count = 24
        moving.notes.size = 38
        moving.notes.symbols = [.quarter]
        moving.notes.opacity = 1
        moving.relief = shaded()
        moving.relief?.shadow?.distance = 0.08
        let r = try resources([moving])
        for time in [0.0, 1.3, 5.1] {
            let data = try frame(r, time)
            XCTAssertTrue(pixels.contains { data[$0 + 3] > 200 })
            for i in pixels {
                let x = i / 4 % 128
                let y = i / 4 / 128
                if min(x, y) < 24 || max(x, y) >= 104 { XCTAssertEqual(data[i + 3], 0) }
                if [x, y].contains(24) || [x, y].contains(103) {
                    // The fade leaves about 1 % of each note here, and 24 notes overlap.
                    XCTAssertLessThan(data[i + 3], 26)
                }
            }
        }
        moving.notes.opacity = 0
        XCTAssertEqual(try resources([moving]).musicNotes?.reliefDemand, .init())
    }

    func testVerticalTurnHidesNoteAndShadowEdgeOn() throws {
        var layer = note(shaded())
        layer.freeSymbol?.rotationMode = .continuous
        layer.freeSymbol?.spinPeriod = 8
        layer.freeSymbol?.spinAxis = .vertical
        let r = try resources([layer])
        XCTAssertEqual(try frame(r, 2).max(), 0)
        XCTAssertGreaterThan(try frame(r, 1).max() ?? 0, 200)
        XCTAssertGreaterThan(try frame(r, 4).max() ?? 0, 200)
    }

    func testMotifsAreSharedAndOnlyNeededOnesPrepared() throws {
        let first = try resources([note(), note(nil)])
        let count = WSSMusicNotesPreparedMotif.preparations
        let second = try resources([note(shaded())])
        XCTAssertEqual(WSSMusicNotesPreparedMotif.preparations, count)
        XCTAssertEqual(first.musicNotes?.motifs.count, 1)
        XCTAssertTrue(
            first.musicNotes?.motifs[.quarter] === second.musicNotes?.motifs[.quarter])
        let motif = try XCTUnwrap(first.musicNotes?.motifs[.quarter])
        XCTAssertGreaterThan(first.textureBytes, motif.textureBytes)
        XCTAssertLessThan(motif.textureBytes, 3 * 1024 * 1024)
        XCTAssertNil(motif.crossings)
    }

    func testFastUpdateNeedsPreparedMotifs() throws {
        func model(_ layer: WSSMusicNotesLayer) throws -> WSSSceneDocumentV1 {
            var model = try WSSSceneDocumentV1.decode(data: legacyScene)
            model.layers[0].content = .musicNotes(layer)
            return model
        }
        func update(
            _ r: WSSStaticResources, _ old: WSSMusicNotesLayer, _ new: WSSMusicNotesLayer
        ) throws -> WSSStaticResources? {
            try r.updatingTransforms(from: model(old), to: model(new))
        }
        let flat = note(nil)
        var raised = note()
        XCTAssertNil(try update(resources([flat]), flat, raised))
        let r = try resources([raised])
        let before = raised
        raised.relief = shaded()
        raised.relief?.profile = .rim
        raised.relief?.gloss = 0.3
        let updated = try XCTUnwrap(update(r, before, raised))
        XCTAssertTrue(updated.musicNotes === r.musicNotes)
        XCTAssertEqual(try frame(updated), try frame(resources([raised])))
        // Off and on again within one preparation needs nothing new.
        XCTAssertNotNil(try update(r, before, flat))
        var other = before
        other.freeSymbol?.symbol = .eighth
        XCTAssertNil(try update(r, before, other))
    }

    func testPerspectiveKeepsTheEarlierLimitForEarlierSizes() throws {
        func layer(_ size: Float, _ factor: Float) -> WSSMusicNotesLayer {
            var layer = WSSMusicNotesLayer(
                region: .init(x: -1500, y: -1500, width: 3000, height: 3000))
            layer.notes.count = 1
            layer.notes.speed = 0
            layer.notes.opacity = 1
            layer.notes.size = size
            layer.notes.symbols = [.quarter]
            layer.path = .editorDefault
            layer.perspective = .init()
            layer.perspective?.enabled = true
            layer.perspective?.start = factor
            layer.perspective?.end = factor
            return layer
        }
        func image(_ size: Float, _ factor: Float) throws -> [UInt8] {
            var scene = WSSScene(
                width: 1600, height: 1600, layers: [.musicNotes(layer(size, factor))])
            scene.background = SIMD3(0, 0, 0)
            let r = try WSSStaticResources(
                scene: scene, assets: WSSStaticTests.Assets(values: [:]),
                device: WSSStaticTests().device())
            return try frame(r)
        }
        // 400 at 200 % stops at 512, as before the larger sizes.
        XCTAssertEqual(try image(400, 200), try image(512, 100))
        XCTAssertNotEqual(try image(512, 100), try image(700, 100))
        XCTAssertEqual(try image(700, 200), try image(700, 100))
    }

    func testSeparatedClefDiffersOnlyAtItsLines() throws {
        var separated = note()
        separated.freeSymbol?.symbol = .trebleClef
        separated.freeSymbol?.size = 120
        var joined = separated
        joined.relief?.clef = .joined
        let a = try resources([separated])
        let b = try resources([joined])
        XCTAssertNotNil(a.musicNotes?.motifs[.separatedTrebleClef]?.crossings)
        XCTAssertNil(b.musicNotes?.motifs[.trebleClef]?.crossings)
        XCTAssertNotEqual(try frame(a), try frame(b))
        // Both in one scene keep their own form.
        let both = try resources([separated, joined])
        XCTAssertEqual(both.musicNotes?.motifs.count, 2)
    }
}
