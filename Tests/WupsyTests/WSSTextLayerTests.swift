import CoreText
import ImageIO
import Metal
import XCTest
import simd

@testable import Wupsy

private let baseScene = Data(
    #"{"background":[0,0,0],"canvas":{"height":540,"width":960},"format":"wss-scene","layers":[{"musicNotes":{"color":{"blue":1,"green":1,"red":1},"count":1,"direction":0,"hover":false,"opacity":1,"rotation":false,"seed":1,"size":32,"speed":0,"symbols":["quarter"]},"region":{"height":64,"width":64,"x":0,"y":0},"type":"musicNotes"}],"title":"Text","version":1}"#
        .utf8)

private let helvetica = WSSTextLayer.Font(
    postScriptName: "Helvetica-Bold", family: "Helvetica", style: "Bold")
private let snell = WSSTextLayer.Font(
    postScriptName: "SnellRoundhand-Bold", family: "Snell Roundhand", style: "Bold")

private func layer(
    _ string: String, font: WSSTextLayer.Font = helvetica,
    _ arrangement: WSSTextLayer.Arrangement = .block
) -> WSSTextLayer {
    var result = WSSTextLayer(
        region: .init(x: 0, y: 0, width: 960, height: 540),
        text: .init(string: string, font: font, size: 120), relief: WSSTextRelief())
    result.motion.arrangement = arrangement
    if arrangement == .path { result.path = wave }
    return result
}

private var wave: WSSMusicNotesPath {
    .init(
        enabled: true, closed: false, direction: .forward,
        anchors: [
            .init(
                position: SIMD2(0.05, 0.3), incoming: SIMD2(0.05, 0.3),
                outgoing: SIMD2(0.35, 0.95)),
            .init(
                position: SIMD2(0.95, 0.5), incoming: SIMD2(0.65, 0.05),
                outgoing: SIMD2(0.95, 0.5)),
        ])
}

private func document(_ layers: [WSSTextLayer]) throws -> WSSSceneDocumentV1 {
    var model = try WSSSceneDocumentV1.decode(data: baseScene)
    model.layers = layers.map { .init(content: .text($0)) }
    return model
}

private struct NoAssets: WSSImageAssetSource {
    private var missing: Error { WSSSceneError.invalid("no asset") }
    func image(for id: WSSAssetID) throws -> WSSImageAsset { throw missing }
    func mask(for id: WSSAssetID) throws -> WSSMaskAsset { throw missing }
    func flowMap(for id: WSSAssetID) throws -> WSSFlowMapAsset { throw missing }
    func vectorField(for id: WSSAssetID) throws -> WSSVectorFieldAsset { throw missing }
    func flowRegion(for id: WSSAssetID) throws -> WSSFlowRegion { throw missing }
}

private func resources(_ model: WSSSceneDocumentV1) throws -> WSSStaticResources {
    try WSSStaticResources(
        scene: model.scene(), assets: NoAssets(),
        device: XCTUnwrap(MTLCreateSystemDefaultDevice()))
}

private func pixels(_ resources: WSSStaticResources, time: Double = 0) async throws -> [UInt8] {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .bgra8Unorm, width: 960, height: 540, mipmapped: false)
    descriptor.usage = [.renderTarget, .shaderRead]
    descriptor.storageMode = .shared
    let target = try XCTUnwrap(resources.device.makeTexture(descriptor: descriptor))
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = target
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    let command = try XCTUnwrap(resources.queue.makeCommandBuffer())
    try resources.encode(
        command: command, descriptor: pass, size: CGSize(width: 960, height: 540), time: time)
    command.commit()
    await command.completed()
    XCTAssertNil(command.error)
    var bytes = [UInt8](repeating: 0, count: 960 * 540 * 4)
    target.getBytes(
        &bytes, bytesPerRow: 960 * 4, from: MTLRegionMake2D(0, 0, 960, 540), mipmapLevel: 0)
    return bytes
}

private func lit(_ bytes: [UInt8]) -> Int {
    stride(from: 0, to: bytes.count, by: 4).count { bytes[$0 + 2] > 24 }
}

final class WSSTextLayerFormatTests: XCTestCase {
    func testRoundTripsEveryChoice() throws {
        var full = layer("Zeile eins\nZeile zwei & ÄÖÜß")
        full.text.alignment = .right
        full.text.lineSpacing = 1.4
        full.text.tracking = -0.05
        full.rotation = -33.25
        full.text.ligatures = false
        full.motion.hover = .init(strength: 20, frequency: 0.2)
        full.motion.rocking = .init(strength: 40, frequency: 0.3)
        full.motion.spin = .init(axis: .vertical, direction: .counterclockwise, period: 30)
        full.perspective = WSSPathPerspective()
        full.surfaceArea = .text
        full.relief?.width = 0.02
        full.relief?.shadow = .init()
        full.relief?.outline = .init()
        full.relief?.pattern = WSSReliefPattern(.hammered)
        full.relief?.patternArea = .text
        for arrangement in WSSTextLayer.Arrangement.allCases {
            for letters in WSSTextLayer.Motion.Letters.allCases {
                full.motion.arrangement = arrangement
                full.motion.letters = letters
                full.path = arrangement == .path ? wave : nil
                let model = try document([full])
                let bytes = try model.encoded()
                XCTAssertEqual(try WSSSceneDocumentV1.decode(data: bytes), model)
                XCTAssertEqual(try WSSSceneDocumentV1.decode(data: bytes).encoded(), bytes)
            }
        }
    }

    func testTextWithoutRotationIsStoredAsBefore() throws {
        var model = try document([layer("Text")])
        let bytes = try model.encoded()
        func object(_ data: Data) throws -> [String: Any] {
            let scene = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            return try XCTUnwrap((scene["layers"] as? [[String: Any]])?.first)
        }
        XCTAssertNil(try object(bytes)["rotation"])
        guard case .text(var text) = try WSSSceneDocumentV1.decode(data: bytes).layers[0].content
        else { return XCTFail() }
        XCTAssertEqual(text.rotation, 0)
        text.rotation = 45
        model.layers[0].content = .text(text)
        XCTAssertEqual(try object(model.encoded())["rotation"] as? Double, 45)
    }

    func testSceneHoldsTheNameOfTheFontButNoFontData() throws {
        var missing = layer("Text")
        missing.text.font = .init(
            postScriptName: "NotInstalled-Bold", family: "Not Installed", style: "Bold")
        let model = try document([missing])
        let prepared = try resources(model)
        XCTAssertEqual(prepared.texts[0]?.report.substitute, "HelveticaNeue-Bold")
        let bytes = try model.encoded()
        XCTAssertLessThan(bytes.count, 2000)
        XCTAssertTrue(String(decoding: bytes, as: UTF8.self).contains("NotInstalled-Bold"))
        XCTAssertTrue(model.referencedPaths.isEmpty)
    }

    func testRejectsUnknownAndOutOfRangeValues() throws {
        let cases: [(inout WSSTextLayer) -> Void] = [
            { $0.text.string = String(repeating: "a", count: 501) },
            { $0.text.string = String(repeating: "\n", count: 20) },
            { $0.text.string = "a\u{2028}b" },
            { $0.text.size = 2000 },
            { $0.text.lineSpacing = 0.1 },
            { $0.text.tracking = .nan },
            { $0.text.font.postScriptName = ".SFNS-Regular" },
            { $0.rotation = 181 },
            { $0.rotation = .nan },
            { $0.motion.count = 129 },
            { $0.motion.position = 101 },
            { $0.relief?.width = 0.5 },
        ]
        for change in cases {
            var changed = layer("Text")
            change(&changed)
            XCTAssertThrowsError(try changed.validate())
        }
        XCTAssertEqual(
            WSSTextLayer.Configuration.normalized("a\r\nb\u{2028}c\td\u{7}"), "a\nb\nc d")
    }

    func testSceneLimitsCountLayersAndDrawnCharacters() throws {
        let one = layer("ab")
        XCTAssertNoThrow(try document(Array(repeating: one, count: 16)).scene().validate())
        XCTAssertThrowsError(try document(Array(repeating: one, count: 17)).scene().validate())
        XCTAssertNotNil(
            try document(Array(repeating: one, count: 17)).exceededEditorLimit)
        var many = layer(String(repeating: "a", count: 40), .copies)
        many.motion.count = 128
        XCTAssertThrowsError(try document([many]).scene().validate())
        XCTAssertNotNil(try document([many]).exceededEditorLimit)
    }
}

final class WSSTextSettingTests: XCTestCase {
    private func set(
        _ string: String, _ name: WSSTextLayer.Font = helvetica, tracking: Double = 0,
        ligatures: Bool = true, spacing: Double = 1, _ alignment: WSSTextLayer.Alignment = .left,
        _ grouping: WSSTextSetting.Grouping = .touching
    ) -> WSSTextSetting {
        WSSTextSetting(
            string, font: WSSTextFont.resolve(name), tracking: tracking, ligatures: ligatures,
            lineSpacing: spacing, alignment: alignment, grouping: grouping)
    }

    func testTouchingLettersShareAFieldAndOthersKeepTheirOwn() {
        XCTAssertEqual(set("Musik").blocks.count, 5)
        XCTAssertLessThan(set("Musik", snell).blocks.count, 5)
        XCTAssertEqual(set("Musik", snell, .left, .glyphs).blocks.count, 5)
        XCTAssertEqual(set("Musik", .left, .everything).blocks.count, 1)
        // Equal letters have equal contours, whatever place they stand at.
        XCTAssertEqual(Set(set("Anna nannte").blocks.map(\.contourID)).count, 5)
        // Close letters start to touch.
        XCTAssertLessThan(set("Musik", tracking: -0.15).blocks.count, 5)
    }

    func testLigaturesUmlautsAndMissingCharacters() {
        let didot = WSSTextLayer.Font(postScriptName: "Didot", family: "Didot", style: "Regular")
        XCTAssertEqual(set("fi", didot, .left, .glyphs).blocks.count, 1)
        XCTAssertEqual(set("fi", didot, ligatures: false, .left, .glyphs).blocks.count, 2)
        XCTAssertTrue(set("ÄÖÜäöüß & é").report.isEmpty)
        let mixed = set("a你🎄", didot).report
        XCTAssertEqual(mixed.borrowed.values.joined(), "你")
        XCTAssertEqual(mixed.undrawn, "🎄")
        XCTAssertNil(mixed.substitute)
    }

    func testLinesFollowSpacingAndAlignment() throws {
        func starts(_ alignment: WSSTextLayer.Alignment) -> [Float] {
            // The wide first line and the letter below it.
            let blocks = set("MMMM\nM", alignment).blocks
            return [blocks[0].origin.x, blocks[4].origin.x]
        }
        XCTAssertEqual(starts(.left)[1], starts(.left)[0], accuracy: 0.001)
        XCTAssertEqual(starts(.right)[1], set("MMMM").blocks[3].origin.x, accuracy: 0.001)
        XCTAssertEqual(starts(.center)[1], starts(.right)[1] / 2, accuracy: 0.001)
        let single = try XCTUnwrap(set("M\nM").blocks.last).origin.y
        let double = try XCTUnwrap(set("M\nM", spacing: 2).blocks.last).origin.y
        XCTAssertGreaterThan(single, 0.9)
        XCTAssertEqual(double, 2 * single, accuracy: 0.001)
        // An empty line keeps its height, spaces at the end do not move a line.
        XCTAssertEqual(
            try XCTUnwrap(set("M\n\nM").blocks.last).origin.y, 2 * single, accuracy: 0.001)
        XCTAssertEqual(set("M   \nM", .right).blocks[0].origin.x, 0, accuracy: 0.001)
    }

    func testOneLineAlongAPathAndSingleCharacters() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        func prepared(_ layer: WSSTextLayer) throws -> WSSTextPrepared {
            try XCTUnwrap(
                WSSTextPrepared.prepare([layer], canvasHeight: 540, device: device).first)
        }
        let line = try prepared(layer("ab\ncd", .path))
        XCTAssertEqual(line.settings.count, 1)
        XCTAssertEqual(Set(line.settings[0].blocks.map(\.origin.y)), [0])
        let characters = try prepared(layer("ä b\nc", snell, .characters))
        XCTAssertEqual(characters.settings.map(\.blocks.count), [1, 1, 1])
    }
}

private func layer(_ string: String, _ arrangement: WSSTextLayer.Arrangement) -> WSSTextLayer {
    layer(string, font: helvetica, arrangement)
}
private func layer(
    _ string: String, _ font: WSSTextLayer.Font, _ arrangement: WSSTextLayer.Arrangement
) -> WSSTextLayer {
    layer(string, font: font, arrangement)
}
extension WSSTextSettingTests {
    private func set(
        _ string: String, _ alignment: WSSTextLayer.Alignment,
        _ grouping: WSSTextSetting.Grouping = .touching
    ) -> WSSTextSetting {
        set(string, helvetica, tracking: 0, ligatures: true, spacing: 1, alignment, grouping)
    }
}

final class WSSTextResourceTests: XCTestCase {
    func testEqualTextsShareTheirFieldsAndReleaseThem() throws {
        try autoreleasepool {
            var second = layer("Wupsy")
            second.text.color = .init(red: 1, green: 0, blue: 0)
            second.text.size = 100
            second.relief?.metallic = 0
            let one = try resources(document([layer("Wupsy")]))
            let two = try resources(document([layer("Wupsy"), second]))
            XCTAssertEqual(two.texts[0]?.uniqueFields.count, 5)
            for index in [0, 1] {
                XCTAssertEqual(
                    two.texts[index]?.uniqueFields.map(ObjectIdentifier.init),
                    one.texts[0]?.uniqueFields.map(ObjectIdentifier.init))
            }
            XCTAssertEqual(
                WSSStaticResources.textFieldBytes(two.texts.values),
                WSSStaticResources.textFieldBytes(one.texts.values))
            XCTAssertEqual(one.textureBytes, two.textureBytes)
        }
    }

    func testFieldsEndWithTheirLastUser() async throws {
        weak var field: WSSTextField?
        weak var renderer: WSSTextRenderer?
        try autoreleasepool {
            let made = try resources(document([layer("Qx§")]))
            field = made.texts[0]?.uniqueFields.first
            renderer = made.textRenderer
            XCTAssertNotNil(field)
        }
        XCTAssertNil(field)
        // All texts share the renderer, so an editor that an earlier test closed can be its last
        // user. Its views and a cancelled canvas task only go in later events of the main thread,
        // views at the latest when AppKit empties the row cache of the layer list after 2 s.
        // Nothing here waits longer than needed; the limit lies above those 2 s.
        let diagnosis = ReleaseDiagnosis()
        let clock = ContinuousClock()
        let limit = clock.now + .seconds(3)
        while renderer != nil, clock.now < limit {
            try await Task.sleep(for: .milliseconds(1))
        }
        XCTAssertNil(renderer, "the renderer is still in use")
        if let watched = ReleaseDiagnosis.Watched(renderer) { await diagnosis.report(watched) }
    }

    func testOrdinaryChangesReuseTheSceneAndComputeOnlyNewLetters() async throws {
        var model = try document([layer("Wupsy")])
        var current = try resources(model)
        let first = current
        // Appearance and movement need no preparation at all.
        for change: (inout WSSTextLayer) -> Void in [
            { $0.text.color = .init(red: 1, green: 0, blue: 0) },
            { $0.text.size = 125 },
            { $0.region = .init(x: 10, y: 0, width: 800, height: 540) },
            { $0.relief?.height = 1.2 },
            {
                $0.relief?.shadow = .init()
                $0.relief?.shadow?.enabled = true
            },
            { $0.relief?.width = 0.03 },
            { $0.motion.hover = .init(strength: 10, frequency: 0.2) },
            { $0.motion.arrangement = .copies },
        ] {
            guard case .text(var text) = model.layers[0].content else { return XCTFail() }
            change(&text)
            var next = model
            next.layers[0].content = .text(text)
            let before = WSSTextFields.computations
            current = try XCTUnwrap(current.updatingTransforms(from: model, to: next))
            XCTAssertEqual(WSSTextFields.computations, before)
            XCTAssertTrue(current.sharesPreparedResources(with: first))
            model = next
        }
        // New letters are prepared ahead. The scene itself stays.
        for (string, new) in [("Wupsya", 1), ("Wupsyas", 0), ("Wupsyase", 1), ("esa", 0)] {
            guard case .text(var text) = model.layers[0].content else { return XCTFail() }
            text.text.string = string
            var next = model
            next.layers[0].content = .text(text)
            XCTAssertNil(try current.updatingTransforms(from: model, to: next), string)
            let before = WSSTextFields.computations
            let made = try await WSSTextPreparation.ahead(next, device: current.device)
            let ahead = try XCTUnwrap(made)
            XCTAssertEqual(WSSTextFields.computations - before, new, string)
            current = try XCTUnwrap(current.updatingTransforms(from: model, to: next))
            XCTAssertTrue(current.sharesPreparedResources(with: first))
            withExtendedLifetime(ahead) {}
            model = next
        }
        let nothing = try await WSSTextPreparation.ahead(model, device: current.device)
        XCTAssertNil(nothing)
        // The result equals a scene prepared from the start.
        let changed = try await pixels(current)
        let fresh = try await pixels(resources(model))
        XCTAssertEqual(changed, fresh)
    }

    /// A changed shared path moves the letters. It computes none of them again, and a linked
    /// layer looks like an unlinked one with the same path.
    func testLinkedTextFollowsThePathWithoutNewFields() async throws {
        let group = UUID()
        var rigid = layer("Ein sehr langer Schriftzug am Pfad", .path)
        rigid.motion.letters = .rigid
        rigid.text.color = .init(red: 1, green: 0, blue: 0)
        var model = try document([layer("Wupsy", .path), rigid])
        for index in [0, 1] { model.layers[index].pathLink = group }
        var current = try resources(model)
        let first = current
        var last = try await pixels(current)
        for step in 1...3 {
            let old = try XCTUnwrap(model.layers[0].content.linkableGeometry)
            let region = WSSSceneDocumentV1.Region(
                x: old.region.x, y: old.region.y, width: old.region.width - 20,
                height: old.region.height)
            var anchors = old.anchors
            anchors[0].outgoing.y -= 0.1 * Double(step)
            if step == 3 {
                anchors =
                    WSSMusicNotesPath.EditorTemplate.ellipsePath.makePath(direction: .forward)
                    .anchors
            }
            let geometry = WSSPathLink.Geometry(
                region: region, closed: step == 3, anchors: anchors)
            let next = try model.replacingPathGeometry(at: step % 2, with: geometry)
            let before = WSSTextFields.computations
            current = try XCTUnwrap(current.updatingTransforms(from: model, to: next))
            XCTAssertEqual(WSSTextFields.computations, before)
            XCTAssertTrue(current.sharesPreparedResources(with: first))
            XCTAssertEqual(
                WSSStaticResources.textFieldBytes(current.texts.values),
                WSSStaticResources.textFieldBytes(first.texts.values))
            let shown = try await pixels(current)
            XCTAssertNotEqual(shown, last)
            XCTAssertGreaterThan(lit(shown), 3000)
            var unlinked = next
            for index in [0, 1] { unlinked.layers[index].pathLink = nil }
            let alone = try await pixels(resources(unlinked))
            XCTAssertEqual(shown, alone)
            last = shown
            model = next
        }
    }

    func testTooManyFieldsAreAllDrawnCoarserAndFitTheBudget() async throws {
        let zapfino = WSSTextLayer.Font(
            postScriptName: "Zapfino", family: "Zapfino", style: "Regular")
        let lines = ["ABCDEFGHIJKLM", "NOPQRSTUVWXYZ", "abcdefghijklm", "nopqrstuvwxyz"]
        var large = layer(
            lines.map { $0.map { "\($0) " }.joined() }.joined(separator: "\n"), font: zapfino)
        large.relief?.profile = .rim
        large.text.size = 24
        var small = layer("a")
        small.text.size = 60
        let model = try document([large, small])
        let made = try resources(model)
        let texts = try [0, 1].map { try XCTUnwrap(made.texts[$0]) }

        // Too much at the full resolution, so all are coarser.
        XCTAssertGreaterThan(
            try WSSTextDemand(model, device: made.device).bytes, WSSTextDemand.budget)
        XCTAssertTrue(texts.allSatisfy(\.isReduced))
        XCTAssertLessThan(texts[0].texels, 512)
        XCTAssertLessThanOrEqual(texts[1].texels, 256)
        // The plan and the memory really taken are two values. Both stay within the budget.
        XCTAssertLessThanOrEqual(planned(texts, made.device), WSSTextDemand.budget)
        let bytes = WSSStaticResources.textFieldBytes(texts)
        XCTAssertLessThanOrEqual(bytes, WSSTextDemand.budget)
        XCTAssertGreaterThan(bytes, WSSTextDemand.budget / 3)

        for text in texts {
            // Every contour has the field of its own shape.
            XCTAssertEqual(text.settings.map(\.blocks.count), text.fields.map(\.count))
            let pairs = zip(text.settings, text.fields).flatMap { zip($0.blocks, $1) }
            for (block, field) in pairs {
                let box = block.box
                XCTAssertEqual(
                    field.box,
                    SIMD4(
                        Float(box.minX), Float(box.minY), Float(box.width), Float(box.height)))
                XCTAssertEqual(field.texels, text.texels)
                XCTAssertEqual(
                    field.texture.width * field.texture.height,
                    WSSTextField.area(block, texels: text.texels))
            }
            XCTAssertEqual(text.uniqueFields.count, Set(pairs.map(\.0.contourID)).count)
        }
        // Every contour is in the picture, one layer at a time.
        for index in [0, 1] {
            var one = [large, small]
            one[1 - index].visible = false
            let shown = try resources(document(one))
            let text = try XCTUnwrap(shown.texts[index])
            XCTAssertTrue(text === texts[index])
            let shares = try self.shares(
                of: text, size: CGFloat(one[index].text.size), in: await pixels(shown))
            XCTAssertEqual(shares.count, index == 0 ? 51 : 1)
            XCTAssertTrue(shares.allSatisfy { $0 > 0.5 }, "\(shares)")
        }

        // The need is known before anything is computed, and never too small.
        large.text.string = "ABC"
        large.text.size = 120
        let fitting = try document([large, small])
        let few = try WSSTextPrepared.prepare(
            fitting.textLayers, canvasHeight: 540, device: made.device)
        XCTAssertFalse(few.contains { $0.isReduced })
        XCTAssertEqual(few[0].texels, 512)
        let demand = try WSSTextDemand(fitting, device: made.device).bytes
        XCTAssertEqual(demand, planned(few, made.device))
        XCTAssertGreaterThanOrEqual(demand, WSSStaticResources.textFieldBytes(few))
    }

    /// What Metal names in advance for textures like the finished ones, in whole pages.
    private func planned(_ texts: [WSSTextPrepared], _ device: MTLDevice) -> Int {
        var seen = Set<ObjectIdentifier>()
        return texts.flatMap(\.uniqueFields).filter {
            seen.insert(ObjectIdentifier($0)).inserted
        }.reduce(0) { sum, field in
            let texture = field.texture
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: texture.pixelFormat, width: texture.width, height: texture.height,
                mipmapped: false)
            descriptor.mipmapLevelCount = texture.mipmapLevelCount
            descriptor.usage = texture.usage
            descriptor.storageMode = texture.storageMode
            let size = device.heapTextureSizeAndAlign(descriptor: descriptor).size
            return sum + (size + 16383) / 16384 * 16384
        }
    }

    /// For each contour the lit share of its inside, which Core Graphics draws at the same place.
    private func shares(of text: WSSTextPrepared, size: CGFloat, in image: [UInt8]) throws
        -> [Double]
    {
        let blocks = text.settings.flatMap(\.blocks)
        let area = blocks.reduce(CGRect.null) {
            $0.union($1.box.offsetBy(dx: CGFloat($1.origin.x), dy: CGFloat($1.origin.y)))
        }
        let lit = (0..<960 * 540).filter { image[$0 * 4 + 2] > 24 }
        let rows = lit.map { $0 / 960 }
        let columns = lit.map { $0 % 960 }
        let left = CGFloat(try XCTUnwrap(columns.min()) + XCTUnwrap(columns.max()) + 1) / 2
        let top = CGFloat(try XCTUnwrap(rows.min()) + XCTUnwrap(rows.max()) + 1) / 2
        return try blocks.map { block in
            var mask = [UInt8](repeating: 0, count: 960 * 540)
            try mask.withUnsafeMutableBytes {
                let context = try XCTUnwrap(
                    CGContext(
                        data: $0.baseAddress, width: 960, height: 540, bitsPerComponent: 8,
                        bytesPerRow: 960, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
                context.setFillColor(gray: 1, alpha: 1)
                context.translateBy(x: left, y: 540 - top)
                context.scaleBy(x: size, y: -size)
                context.translateBy(
                    x: CGFloat(block.origin.x) - area.midX, y: CGFloat(block.origin.y) - area.midY)
                context.addPath(block.contour)
                context.fillPath(using: .winding)
            }
            let inside = mask.indices.filter { mask[$0] > 127 }
            XCTAssertFalse(inside.isEmpty)
            return Double(inside.count { image[$0 * 4 + 2] > 24 }) / Double(max(1, inside.count))
        }
    }

    func testAMissingFontIsReplacedByTheNearestStyle() throws {
        func font(_ name: String, _ family: String, _ style: String) -> WSSTextLayer.Font {
            .init(postScriptName: name, family: family, style: style)
        }
        for (missing, expected) in [
            (font("Gone-Regular", "Gone", "Regular"), "HelveticaNeue"),
            (font("Gone-LightItalic", "Gone", "Light Italic"), "HelveticaNeue-LightItalic"),
            (font("Gone-UltraLight", "Gone", "UltraLight"), "HelveticaNeue-UltraLight"),
            (font("Gone-Halbfett", "Gone", "Halbfett Kursiv"), "HelveticaNeue-BoldItalic"),
            (font("Gone-CondensedBold", "Gone", "Condensed Bold"), "HelveticaNeue-CondensedBold"),
            // The family is there, only this style is not.
            (font("Georgia-Black", "Georgia", "Black"), "Georgia-Bold"),
            (font("SnellRoundhand-Heavy", "Snell Roundhand", "Heavy"), "SnellRoundhand-Black"),
        ] {
            let resolved = WSSTextFont.resolve(missing)
            XCTAssertEqual(resolved.substitute, expected, missing.postScriptName)
            XCTAssertEqual(WSSTextFont.name(resolved.font), expected)
        }
        XCTAssertNil(WSSTextFont.resolve(helvetica).substitute)
    }

    func testFineStrokesAndSharpEdgesGetTheFineField() {
        var text = layer("a")
        XCTAssertEqual(WSSTextPrepared.texels(text, canvasHeight: 2160, thin: 0.08), 256)
        XCTAssertEqual(WSSTextPrepared.texels(text, canvasHeight: 2160, thin: 0.01), 512)
        text.text.size = 600
        XCTAssertEqual(WSSTextPrepared.texels(text, canvasHeight: 2160, thin: 0.08), 512)
        text.text.size = 200
        text.relief?.profile = .rim
        XCTAssertEqual(WSSTextPrepared.texels(text, canvasHeight: 2160, thin: 0.08), 512)
    }
}

final class WSSTextRenderingTests: XCTestCase {
    func testEveryArrangementDrawsAndMoves() async throws {
        for arrangement in WSSTextLayer.Arrangement.allCases {
            var text = layer("Wupsy", arrangement)
            let still = try await pixels(resources(document([text])))
            XCTAssertGreaterThan(lit(still), 3000, "\(arrangement)")
            XCTAssertFalse(text.isAnimated)
            text.motion.speed = 80
            if arrangement == .block { text.motion.spin = .init(period: 20) }
            XCTAssertTrue(text.isAnimated)
            let made = try resources(document([text]))
            XCTAssertTrue(made.isAnimated)
            let first = try await pixels(made, time: 0)
            let later = try await pixels(made, time: 1.5)
            XCTAssertNotEqual(first, later, "\(arrangement)")
            let again = try await pixels(made, time: 0)
            XCTAssertEqual(first, again, "\(arrangement)")
        }
    }

    func testMultilineBlockStaysTogetherWhenItTurns() async throws {
        var text = layer("II\nII")
        text.text.size = 80
        text.motion.spin = .init(axis: .imagePlane, direction: .clockwise, period: 8)
        let made = try resources(document([text]))
        let start = try await pixels(made)
        // Half a turn around the middle of a point symmetric text.
        let half = try await pixels(made, time: 4)
        var different = 0
        for index in stride(from: 2, to: start.count, by: 4)
        where (start[index] > 100) != (half[index] > 100) { different += 1 }
        XCTAssertLessThan(different, lit(start) / 3)
        XCTAssertGreaterThan(lit(start), 1000)
    }

    /// A fixed angle looks like the moment at which a turning text has this angle, with
    /// everything on its surface, and adds to the motions.
    func testFixedAngleMatchesTurningAndAddsToIt() async throws {
        func worst(_ a: [UInt8], _ b: [UInt8]) -> Int {
            zip(a, b).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }
        }
        for string in ["Wupsy", "gjp\nII und\nEnde"] {
            var text = layer(string)
            text.text.size = 80
            text.text.alignment = .left
            text.gradient = .init()
            text.relief?.shadow = .init()
            text.relief?.outline = .init()
            text.relief?.outline?.enabled = true
            text.relief?.pattern = WSSReliefPattern(.hammered)
            text.relief?.pattern?.enabled = true
            text.relief?.patternArea = .text
            for opacity: Float in [1, 0.6] {
                text.text.opacity = opacity
                text.rotation = 0
                text.motion.spin = nil
                let plain = try await pixels(resources(document([text])))
                text.motion.spin = .init(axis: .imagePlane, direction: .clockwise, period: 8)
                let eighth = try await pixels(resources(document([text])), time: 1)
                text.motion.spin = nil
                text.rotation = -45
                XCTAssertFalse(text.isAnimated)
                let still = try resources(document([text]))
                let turned = try await pixels(still)
                XCTAssertLessThanOrEqual(worst(eighth, turned), 2)
                XCTAssertGreaterThan(worst(plain, turned), 100)
                let later = try await pixels(still, time: 9)
                XCTAssertEqual(turned, later)

                // 45° against the clock and a turn of 45° with it cancel each other.
                text.rotation = 45
                text.motion.spin = .init(axis: .imagePlane, direction: .clockwise, period: 8)
                let both = try await pixels(resources(document([text])), time: 1)
                XCTAssertLessThanOrEqual(worst(both, plain), 4)
            }
            text.motion.spin = nil
            text.motion.rocking = .init(strength: 100, frequency: 0.25)
            let rocking = try resources(document([text]))
            let first = try await pixels(rocking)
            let second = try await pixels(rocking, time: 1)
            XCTAssertNotEqual(first, second)
            // A turn around the vertical axis of the turned text.
            text.motion.rocking = nil
            text.motion.spin = .init(axis: .vertical, direction: .clockwise, period: 8)
            let edge = try await pixels(resources(document([text])), time: 2)
            XCTAssertLessThan(lit(edge), lit(first) / 4)
        }
    }

    /// Surface images, picture patterns and gradients keep their place on the turned text, for
    /// each character and over the whole text.
    func testSurfaceImagesTurnWithTheText() async throws {
        func image(_ name: String) throws -> WSSNativeImageDefinition {
            try JSONDecoder().decode(
                WSSNativeImageDefinition.self,
                from: Data(
                    #"{"asset":"assets/\#(name).png","encoding":"image","width":64,"height":64,"uvScale":[1,1],"filter":"linear","edge":"clamp","mipmapped":true}"#
                        .utf8))
        }
        // Smooth, and different in every direction, so that a wrong side or place shows.
        func asset(_ shift: Int) throws -> WSSImageAsset {
            var bytes = Data()
            for y in 0..<64 {
                for x in 0..<64 {
                    bytes.append(contentsOf: [
                        UInt8(x * 4), UInt8(y * 4), UInt8(255 - (x + shift) % 64 * 2), 255,
                    ])
                }
            }
            let picture = try XCTUnwrap(
                CGImage(
                    width: 64, height: 64, bitsPerComponent: 8, bitsPerPixel: 32,
                    bytesPerRow: 256, space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                    bitmapInfo: .init(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                    provider: XCTUnwrap(CGDataProvider(data: bytes as CFData)), decode: nil,
                    shouldInterpolate: true, intent: .defaultIntent))
            let file = NSMutableData()
            let writer = try XCTUnwrap(
                CGImageDestinationCreateWithData(file, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(writer, picture, nil)
            XCTAssertTrue(CGImageDestinationFinalize(writer))
            var result = WSSImageAsset(width: 64, height: 64, payload: .encoded(file as Data))
            result.mipmapped = true
            return result
        }
        let assets = WSSStaticTests.Assets(values: [
            .init(value: "assets/surface.png"): try asset(0),
            .init(value: "assets/pattern.png"): try asset(20),
        ])
        func draw(_ text: WSSTextLayer, time: Double = 0) async throws -> [UInt8] {
            try await pixels(
                WSSStaticResources(
                    scene: document([text]).scene(), assets: assets,
                    device: XCTUnwrap(MTLCreateSystemDefaultDevice())), time: time)
        }
        func worst(_ a: [UInt8], _ b: [UInt8]) -> Int {
            zip(a, b).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }
        }
        for mode in WSSMusicNotesSurface.Mode.allCases {
            for area in WSSTextLayer.Area.allCases {
                var text = layer("Rgj\nLk")
                text.text.size = 110
                text.gradient = .init()
                text.gradientArea = area == .text ? .character : .text
                text.surface = .init(image: try image("surface"), mode: mode)
                text.surface?.scale = 0.6
                text.surface?.rotation = 20
                text.surfaceArea = area

                // Flat, a quarter turn moves every pixel to its place around the middle.
                text.relief = nil
                let upright = try await draw(text)
                text.rotation = 90
                let quarter = try await draw(text)
                var far = 0
                for y in 10..<530 {
                    for x in 220..<740 {
                        // Counterclockwise around the middle at 480, 270.
                        let to = ((270 - (x - 480) - 1) * 960 + 480 + (y - 270)) * 4
                        let from = (y * 960 + x) * 4
                        for channel in 0..<3
                        where abs(Int(quarter[to + channel]) - Int(upright[from + channel])) > 3 {
                            far += 1
                        }
                    }
                }
                XCTAssertLessThan(far, 20, "\(mode) \(area)")
                XCTAssertGreaterThan(worst(upright, quarter), 60, "\(mode) \(area)")

                // Raised with a picture pattern it looks like a turning text at this angle.
                text.relief = .init()
                text.relief?.shadow = .init()
                text.relief?.pattern = WSSReliefPattern(.custom)
                text.relief?.pattern?.enabled = true
                text.relief?.pattern?.picture = .init(image: try image("pattern"))
                text.relief?.patternArea = area
                text.rotation = -45
                let still = try await draw(text)
                text.rotation = 0
                text.motion.spin = .init(axis: .imagePlane, direction: .clockwise, period: 8)
                let turning = try await draw(text, time: 1)
                XCTAssertLessThanOrEqual(worst(still, turning), 2, "\(mode) \(area)")
            }
        }
    }

    func testOnlyTheBlockUsesTheFixedAngle() async throws {
        for arrangement in WSSTextLayer.Arrangement.allCases {
            var text = layer("Wupsy", arrangement)
            let plain = try await pixels(resources(document([text])))
            text.rotation = 70
            let turned = try await pixels(resources(document([text])))
            XCTAssertEqual(plain == turned, arrangement != .block, "\(arrangement)")
        }
    }

    /// The frame of the selection holds exactly the drawn text at every angle.
    func testTheFrameTurnsWithTheText() async throws {
        for string in ["Text", "gjp\nII und\nEnde"] {
            for rotation in [0.0, 30, 90, -145, 180] {
                var text = layer(string)
                text.relief = nil
                text.text.size = 90
                text.region = .init(x: 60, y: -20, width: 900, height: 600)
                text.rotation = rotation
                let bytes = try await pixels(resources(document([text])))
                let frame = try text.canvasTransform.native()
                var low = SIMD2<Float>(repeating: 9)
                var high = -low
                for y in 0..<540 {
                    for x in 0..<960 where bytes[(y * 960 + x) * 4 + 2] > 128 {
                        let point = SIMD2(Float(x) + 0.5, 540 - Float(y) - 0.5) - frame.center
                        let place = SIMD2(
                            simd_dot(point, frame.axisX) / simd_length_squared(frame.axisX),
                            simd_dot(point, frame.axisY) / simd_length_squared(frame.axisY))
                        low = simd_min(low, place)
                        high = simd_max(high, place)
                    }
                }
                for value in [low.x, low.y, -high.x, -high.y] {
                    XCTAssertEqual(value, -0.5, accuracy: 0.03, "\(string) \(rotation)")
                }
            }
        }
    }

    /// Where outlines of neighbors overlap, half opacity shows one layer, not two.
    func testTransparentTextIsOneSurface() async throws {
        var text = layer("nn")
        text.text.size = 200
        text.text.tracking = -0.02
        text.relief?.metallic = 0
        text.relief?.light.intensity = 0
        text.relief?.light.reflection = 0
        text.relief?.outline = .init()
        text.relief?.outline?.enabled = true
        text.relief?.outline?.width = 0.03
        let opaque = try await pixels(resources(document([text])))
        text.text.opacity = 0.5
        XCTAssertEqual(WSSTextRenderer.order(text), .group)
        let half = try await pixels(resources(document([text])))
        var worst = 0
        for index in half.indices where index % 4 != 3 {
            worst = max(worst, Int(half[index]) - (Int(opaque[index]) + 1) / 2)
        }
        XCTAssertLessThanOrEqual(worst, 2)
        text.motion.arrangement = .characters
        XCTAssertEqual(WSSTextRenderer.order(text), .notes)
        text.motion.arrangement = .block
        text.relief?.outline = nil
        XCTAssertEqual(WSSTextRenderer.order(text), .shadowsFirst)
    }

    func testPatternsFollowTheirArea() async throws {
        var text = layer("nnn")
        text.relief?.pattern = WSSReliefPattern(.hammered)
        text.relief?.pattern?.enabled = true
        text.relief?.pattern?.size = 0.12
        let single = try await pixels(resources(document([text])))
        text.relief?.patternArea = .text
        let whole = try await pixels(resources(document([text])))
        XCTAssertNotEqual(single, whole)
        XCTAssertEqual(Double(lit(single)), Double(lit(whole)), accuracy: 800)
    }

    func testGradientsColorTheTextAndNeedNoNewFields() async throws {
        let yellow = WSSFogConfiguration.Color(red: 1, green: 1, blue: 0)
        let blue = WSSFogConfiguration.Color(red: 0, green: 0, blue: 1)
        // Flat, so that no light changes the colors.
        var text = layer("HHH")
        text.relief = nil
        text.gradient = .init()
        text.gradient?.start = yellow
        text.gradient?.end = blue
        text.gradient?.angle = 0
        var model = try document([text])
        var current = try resources(model)
        let first = current
        /// Average blue in the left, middle and right third of what is drawn.
        func thirds(_ image: [UInt8]) -> [Double] {
            var columns: [Int: (sum: Int, count: Int)] = [:]
            for index in stride(from: 0, to: image.count, by: 4)
            where Int(image[index]) + Int(image[index + 2]) > 200 {
                columns[index / 4 % 960, default: (0, 0)].sum += Int(image[index])
                columns[index / 4 % 960, default: (0, 0)].count += 1
            }
            let left = columns.keys.min() ?? 0
            let width = max(1, (columns.keys.max() ?? 0) - left + 1)
            return (0..<3).map { third in
                let part = columns.filter { ($0.key - left) * 3 / width == third }.values
                return Double(part.reduce(0) { $0 + $1.sum })
                    / Double(max(1, part.reduce(0) { $0 + $1.count }))
            }
        }
        func shown(_ change: (inout WSSTextLayer) -> Void) async throws -> [UInt8] {
            change(&text)
            var next = model
            next.layers[0].content = .text(text)
            let before = WSSTextFields.computations
            current = try XCTUnwrap(current.updatingTransforms(from: model, to: next))
            XCTAssertEqual(WSSTextFields.computations, before)
            XCTAssertTrue(current.sharesPreparedResources(with: first))
            model = next
            return try await pixels(current)
        }
        let linear = thirds(try await pixels(current))
        XCTAssertLessThan(linear[0], 80)
        XCTAssertEqual(linear[1], 127, accuracy: 15)
        XCTAssertGreaterThan(linear[2], 175)
        let turned = thirds(try await shown { $0.gradient?.angle = 180 })
        XCTAssertEqual(turned[0], linear[2], accuracy: 3)
        XCTAssertEqual(turned[2], linear[0], accuracy: 3)
        let early = thirds(
            try await shown {
                $0.gradient?.angle = 0
                $0.gradient?.position = 0.2
            })
        XCTAssertGreaterThan(early[1], linear[1] + 30)
        let mirrored = thirds(
            try await shown {
                $0.gradient?.kind = .mirrored
                $0.gradient?.position = 0.5
            })
        XCTAssertEqual(mirrored[0], mirrored[2], accuracy: 3)
        XCTAssertLessThan(mirrored[1], mirrored[0] - 60)
        let radial = thirds(try await shown { $0.gradient?.kind = .radial })
        XCTAssertEqual(radial[0], radial[2], accuracy: 3)
        XCTAssertLessThan(radial[1], radial[0] - 40)
        // Per letter every third looks the same.
        let letters = thirds(
            try await shown {
                $0.gradient?.kind = .linear
                $0.gradientArea = .character
            })
        XCTAssertEqual(letters[0], letters[2], accuracy: 6)
        XCTAssertEqual(letters[0], letters[1], accuracy: 6)
        // Two equal colors are the plain color, also raised and with a pattern.
        for raised in [false, true] {
            text.relief = raised ? .init() : nil
            text.relief?.pattern = .init(.hammered)
            text.relief?.pattern?.enabled = true
            text.gradient = .init()
            text.gradient?.start = blue
            text.gradient?.end = blue
            let same = try await pixels(resources(document([text])))
            text.gradient = nil
            text.text.color = blue
            let plain = try await pixels(resources(document([text])))
            let worst = zip(same, plain).map { abs(Int($0) - Int($1)) }.max()
            XCTAssertLessThanOrEqual(worst ?? 255, 1, "raised \(raised)")
        }
    }

    func testRestingCanvasAndHiddenLayers() async throws {
        var text = layer("Wupsy", .copies)
        text.motion.speed = 80
        text.motion.hover = .init(strength: 10, frequency: 0.2)
        let rest = WSSStaticComposition.model(try document([text]))
        XCTAssertFalse(try resources(rest).isAnimated)
        text.visible = false
        let hidden = try await pixels(resources(document([text])))
        XCTAssertEqual(lit(hidden), 0)
        let empty = try await pixels(resources(document([layer("  ")])))
        XCTAssertEqual(lit(empty), 0)
    }
}
