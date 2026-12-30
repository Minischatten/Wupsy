import Metal
import XCTest

@testable import Wupsy

private typealias Pattern = WSSReliefPattern

private func active(_ kind: Pattern.Kind) -> Pattern {
    var pattern = Pattern(kind)
    pattern.enabled = true
    return pattern
}

private func picture(_ width: Int, _ height: Int, _ asset: String = "assets/p.png")
    -> Pattern.Picture
{
    .init(
        image: .init(
            asset: asset, encoding: "image", width: width, height: height, uvScale: [1, 1],
            filter: "linear", edge: "clamp", mipmapped: true))
}

final class WSSReliefPatternFormatTests: XCTestCase {
    func testStrictFieldsAndBounds() throws {
        XCTAssertNil(WSSMusicNotesRelief().pattern)
        XCTAssertFalse(Pattern().enabled)
        for kind in Pattern.Kind.allCases {
            for form in Pattern.Form.allCases {
                var pattern = active(kind)
                pattern.form = form
                XCTAssertNoThrow(try pattern.validate())
                var relief = WSSMusicNotesRelief()
                relief.pattern = pattern
                XCTAssertEqual(
                    try JSONDecoder().decode(
                        WSSMusicNotesRelief.self, from: JSONEncoder().encode(relief)), relief)
            }
        }
        let raw = try JSONEncoder().encode(active(.weave))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        XCTAssertEqual(object.count, 6)  // without a picture
        func rejected(_ value: [String: Any], _ note: String) throws {
            let data = try JSONSerialization.data(withJSONObject: value)
            XCTAssertThrowsError(try JSONDecoder().decode(Pattern.self, from: data), note)
        }
        for key in object.keys {
            var value = object
            value[key] = nil
            try rejected(value, key)
            value[key] = NSNull()
            try rejected(value, key)
        }
        for (key, bad) in [
            ("kind", "none" as Any), ("form", "flat"), ("strength", 1.51), ("strength", -0.1),
            ("size", 0.014), ("size", 0.151), ("direction", 90.1), ("direction", -90.1),
            ("color", 1),
        ] {
            var value = object
            value[key] = bad
            try rejected(value, key)
        }
        var invalid = Pattern()
        invalid.size = .nan
        XCTAssertThrowsError(try invalid.validate())
    }

    func testSurfaceScaleAndRotationAreOptional() throws {
        var surface = WSSMusicNotesSurface(
            image: .init(
                asset: "assets/a.png", encoding: "image", width: 1, height: 1, uvScale: [1, 1],
                filter: "linear", edge: "clamp", mipmapped: true))
        func object() throws -> [String: Any] {
            try XCTUnwrap(
                JSONSerialization.jsonObject(with: JSONEncoder().encode(surface))
                    as? [String: Any])
        }
        XCTAssertEqual(
            Set(try object().keys), ["image", "enabled", "mode", "intensity", "mapping"])
        surface.scale = 0.25
        surface.rotation = -180
        let value = try object()
        XCTAssertEqual(
            try JSONDecoder().decode(
                WSSMusicNotesSurface.self, from: JSONEncoder().encode(surface)), surface)
        for (key, bad) in [
            ("scale", 0.24 as Any), ("scale", 4.1), ("scale", NSNull()), ("rotation", 181),
            ("rotation", -181), ("rotation", NSNull()),
        ] {
            var changed = value
            changed[key] = bad
            let data = try JSONSerialization.data(withJSONObject: changed)
            XCTAssertThrowsError(try JSONDecoder().decode(WSSMusicNotesSurface.self, from: data))
        }
    }

    func testPictureIsStrictAndStaysWithEveryKind() throws {
        var pattern = active(.custom)
        XCTAssertEqual(pattern.effectiveStrength, 0)
        pattern.picture = picture(4, 2)
        XCTAssertEqual(pattern.effectiveStrength, 0.7)
        pattern.picture?.form = .engraved
        XCTAssertEqual(pattern.effectiveStrength, -0.7)
        for kind in Pattern.Kind.allCases {
            pattern.kind = kind
            XCTAssertEqual(
                try JSONDecoder().decode(Pattern.self, from: JSONEncoder().encode(pattern)),
                pattern)
        }
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(pattern)) as? [String: Any])
        let inner = try XCTUnwrap(object["picture"] as? [String: Any])
        XCTAssertEqual(Set(inner.keys), ["image", "form", "strength", "size", "direction"])
        func rejected(_ key: String, _ value: Any?) throws {
            var changed = inner
            changed[key] = value
            var whole = object
            whole["picture"] = changed
            let data = try JSONSerialization.data(withJSONObject: whole)
            XCTAssertThrowsError(try JSONDecoder().decode(Pattern.self, from: data), key)
        }
        for key in inner.keys {
            try rejected(key, nil)
            try rejected(key, NSNull())
        }
        for (key, bad) in [
            ("form", "flat" as Any), ("strength", 1.6), ("size", 0.09), ("size", 2.1),
            ("direction", 181), ("direction", -181), ("displayName", "a/b"), ("textureID", "x"),
            ("color", 1),
        ] { try rejected(key, bad) }
        var null = object
        null["picture"] = NSNull()
        let data = try JSONSerialization.data(withJSONObject: null)
        XCTAssertThrowsError(try JSONDecoder().decode(Pattern.self, from: data))
    }

    private func tile(_ width: Int, _ height: Int, _ value: (Int, Int) -> UInt8) throws
        -> WSSPictureTile
    {
        let pixels = (0..<(width * height)).flatMap { i -> [UInt8] in
            let v = value(i % width, i / width)
            return [v, v, v, 255]
        }
        let png = try WSSNativeSceneTests().png(pixels, width: width, height: height)
        return try XCTUnwrap(WSSPictureTile(png))
    }

    func testPictureTilesEvenOutContrastAndIgnoreNoise() throws {
        func steepest(_ tile: WSSPictureTile) -> Int {
            tile.texels.map { max(abs(Int($0.y)), abs(Int($0.z))) }.max() ?? 0
        }
        let strong = try tile(64, 32) { x, _ in x / 8 % 2 == 0 ? 0 : 255 }
        XCTAssertEqual(strong.width, 512)
        XCTAssertEqual(strong.height, 256)
        let soft = try tile(64, 32) { x, _ in x / 8 % 2 == 0 ? 110 : 145 }
        XCTAssertGreaterThan(steepest(strong), 15_000)
        XCTAssertGreaterThan(Double(steepest(soft)), 0.8 * Double(steepest(strong)))
        // An even picture stays smooth, its noise low.
        XCTAssertEqual(steepest(try tile(32, 32) { _, _ in 128 }), 0)
        XCTAssertLessThan(
            steepest(try tile(256, 256) { x, y in UInt8(128 + (x * 7 + y * 13) % 2) }), 6_000)
        // A small drawing on an even ground is not steeper than one that fills the picture.
        let small = try tile(256, 256) { x, y in
            (120..<136).contains(x) && (120..<136).contains(y) ? 255 : 0
        }
        XCTAssertGreaterThan(steepest(small), 15_000)
        XCTAssertEqual(small.texels[256 * 512 + 256].x, 32767)
        XCTAssertLessThanOrEqual(steepest(small), 32_767)
        XCTAssertNil(WSSPictureTile(Data("broken".utf8)))
        let line = try tile(2000, 1) { x, _ in UInt8(x % 256) }
        XCTAssertEqual(line.width, 512)
        XCTAssertEqual(line.height, 8)
    }

    func testHammeredTileRepeatsWithoutSeam() {
        let side = WSSHammeredTile.cells * WSSHammeredTile.texelsPerCell
        let texels = WSSHammeredTile.texels()
        XCTAssertEqual(texels, WSSHammeredTile.texels())
        // Neighbors across the border differ no more than neighbors inside.
        func step(_ a: Int, _ b: Int) -> Int { abs(Int(texels[a].x) - Int(texels[b].x)) }
        var inside = 0
        var border = 0
        for i in 0..<side {
            for j in 0..<(side - 1) { inside = max(inside, step(i * side + j, i * side + j + 1)) }
            border = max(border, step(i * side, i * side + side - 1))
            border = max(border, step(i, (side - 1) * side + i))
        }
        XCTAssertLessThanOrEqual(border, inside)
        XCTAssertGreaterThan(texels.map(\.x).max() ?? 0, 30_000)
        XCTAssertLessThan(texels.map(\.x).min() ?? 0, 20_000)
        // No slope reaches the limit of the stored range.
        XCTAssertLessThan(texels.map { max(abs(Int($0.y)), abs(Int($0.z))) }.max() ?? 0, 32_767)
    }
}

final class WSSReliefPatternRenderingTests: XCTestCase {
    private typealias Layer = WSSMusicNotesLayer
    private let side = 256

    private func note(
        _ pattern: Pattern? = nil, size: Float = 230, image: Int? = nil,
        symbol: WSSMusicNoteSymbol = .double
    ) -> Layer {
        var layer = Layer(region: .init(x: 0, y: 0, width: 256, height: 256))
        layer.placement = .freeSingle
        layer.freeSymbol = .init()
        layer.freeSymbol?.size = size
        layer.freeSymbol?.symbol = symbol
        layer.freeSymbol?.opacity = 1
        layer.relief = .init()
        layer.relief?.choose(.bevel)
        layer.relief?.pattern = pattern
        if let image {
            layer.surface = .init(
                image: .init(
                    asset: "assets/a.png", encoding: "image", width: image, height: image,
                    uvScale: [1, 1], filter: "linear", edge: "clamp", mipmapped: true),
                mode: .imageColor)
        }
        return layer
    }

    /// Stripes along the diagonal: bright and dark in turn.
    private func stripes(_ width: Int) -> [UInt8] {
        (0..<(width * width)).flatMap { i -> [UInt8] in
            let v: UInt8 = (i % width + i / width) / 4 % 2 == 0 ? 230 : 40
            return [v, v, v, 255]
        }
    }

    /// Dark with a bright block in the upper left quarter.
    private func drawing(_ width: Int, _ height: Int) -> [UInt8] {
        (0..<(width * height)).flatMap { i -> [UInt8] in
            let x = Double(i % width) / Double(width)
            let y = Double(i / width) / Double(height)
            let inside = (0.1..<0.4).contains(x) && (0.1..<0.4).contains(y)
            return inside ? [255, 255, 255, 255] : [0, 0, 0, 255]
        }
    }

    private func custom(
        _ width: Int = 64, _ height: Int = 64, size: Double = 0.2, direction: Double = 0,
        form: Pattern.Form = .raised
    ) -> Pattern {
        var pattern = active(.custom)
        pattern.picture = picture(width, height)
        pattern.picture?.size = size
        pattern.picture?.direction = direction
        pattern.picture?.form = form
        return pattern
    }

    private func resources(_ layers: [Layer], _ pixels: [UInt8]? = nil) throws
        -> WSSStaticResources
    {
        var assets = WSSNativeAssets(root: FileManager.default.temporaryDirectory)
        var files: [String: Data] = [:]
        for layer in layers {
            if let image = layer.relief?.pattern?.picture?.image {
                assets.imageDefinitions[.init(value: image.asset)] = image
                files[image.asset] = try WSSNativeSceneTests().png(
                    drawing(image.width, image.height), width: image.width, height: image.height)
            }
            guard let image = layer.surface?.image else { continue }
            assets.imageDefinitions[.init(value: image.asset)] = image
            files[image.asset] = try WSSNativeSceneTests().png(
                pixels ?? stripes(image.width), width: image.width, height: image.height)
        }
        assets.fileBytes = files
        return try WSSStaticResources(
            scene: WSSScene(
                width: side, height: side, layers: layers.map { .musicNotes($0) }),
            assets: assets, device: WSSStaticTests().device())
    }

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

    /// Mean difference of the green channel over the note.
    private func difference(_ a: [UInt8], _ b: [UInt8]) -> Double {
        var sum = 0
        var count = 0
        for i in stride(from: 0, to: a.count, by: 4) where a[i + 3] == 255 {
            sum += abs(Int(a[i + 1]) - Int(b[i + 1]))
            count += 1
        }
        return Double(sum) / Double(max(count, 1))
    }
    private func alpha(_ data: [UInt8]) -> [UInt8] {
        stride(from: 3, to: data.count, by: 4).map { data[$0] }
    }

    func testEveryPatternChangesOnlyTheLightAndEngravedDiffersFromRaised() throws {
        for symbol in [WSSMusicNoteSymbol.double, .trebleClef] {
            for image in [nil, 64] {
                let smooth = try frame(resources([note(image: image, symbol: symbol)]))
                for kind in Pattern.Kind.allCases
                where kind != .custom && (kind != .image || image != nil) {
                    var pattern = active(kind)
                    pattern.form = .raised
                    let raised = try frame(resources([note(pattern, image: image, symbol: symbol)]))
                    pattern.form = .engraved
                    let engraved = try frame(
                        resources([note(pattern, image: image, symbol: symbol)]))
                    XCTAssertGreaterThan(difference(smooth, raised), 4, "\(symbol) \(kind)")
                    XCTAssertGreaterThan(difference(smooth, engraved), 4, "\(symbol) \(kind)")
                    XCTAssertGreaterThan(difference(raised, engraved), 4, "\(symbol) \(kind)")
                    XCTAssertEqual(alpha(raised), alpha(smooth), "\(symbol) \(kind)")
                    XCTAssertEqual(alpha(engraved), alpha(smooth), "\(symbol) \(kind)")
                }
            }
        }
    }

    func testInactivePatternsDrawTheSmoothNote() throws {
        let smooth = try resources([note()])
        let expected = try frame(smooth)
        var strengthless = active(.weave)
        strengthless.strength = 0
        var flat = custom()
        flat.picture?.strength = 0
        var turnedOff = custom()
        turnedOff.enabled = false
        for pattern in [
            Pattern(.hammered), strengthless, active(.image), active(.custom), flat, turnedOff,
        ] {
            let r = try resources([note(pattern)])
            XCTAssertEqual(try frame(r), expected)
            XCTAssertEqual(r.textureBytes, smooth.textureBytes)
        }
        // An image that is off gives no height either.
        var off = note(active(.image), image: 64)
        off.surface?.enabled = false
        XCTAssertEqual(try frame(resources([off])), expected)
        // The rim itself stays smooth: its bright line is the same with a pattern.
        var layer = note(active(.grooves))
        layer.relief?.choose(.rim)
        XCTAssertGreaterThan(difference(try frame(resources([layer])), expected), 1)
    }

    /// The brightness gives height although the image adds no color.
    func testImageHeightWithoutImageColor() throws {
        var layer = note(active(.image), image: 64)
        layer.surface?.intensity = 0
        let r = try resources([layer])
        XCTAssertNotNil(layer.activeSurface)
        let smooth = try frame(resources([note()]))
        let relief = try frame(r)
        XCTAssertGreaterThan(difference(smooth, relief), 4)
        XCTAssertEqual(alpha(relief), alpha(smooth))
        // Turning moves the light on the stripes, a mask still shapes the note.
        layer.surface?.rotation = 90
        XCTAssertGreaterThan(difference(try frame(resources([layer])), relief), 4)
        layer.relief?.pattern = nil
        XCTAssertNil(layer.activeSurface)
    }

    /// Patterns appear evenly while a note grows, without jumps, and small notes are smooth.
    func testCalmingIsContinuous() throws {
        for kind in [Pattern.Kind.grooves, .hammered, .image, .custom] {
            let image = kind == .image ? 64 : nil
            var previous = 0.0
            var largest = 0.0
            for size in [24, 40] + stride(from: Float(56), through: 100, by: 2) + [160] {
                var with = note(
                    kind == .custom ? custom(size: 0.4) : active(kind), size: size, image: image)
                var without = note(size: size, image: image)
                with.surface?.intensity = 0
                without.surface = nil
                with.relief?.pattern?.size = 0.05
                let value = difference(
                    try frame(resources([without])), try frame(resources([with])))
                if size <= 56 { XCTAssertLessThan(value, 0.2, "\(kind) \(size)") }
                if size <= 100 {
                    XCTAssertLessThan(abs(value - previous), 6, "\(kind) \(size)")
                }
                previous = value
                largest = max(largest, value)
            }
            XCTAssertGreaterThan(largest, 5, "\(kind)")
        }
    }

    func testParameterChangesReusePreparedPatterns() throws {
        func model(_ layer: Layer) throws -> WSSSceneDocumentV1 {
            var model = try WSSSceneDocumentV1.decode(
                data: Data(
                    #"{"canvas":{"height":256,"width":256},"format":"wss-scene","layers":[{"musicNotes":{"color":{"blue":1,"green":1,"red":1},"count":1,"direction":0,"hover":false,"opacity":1,"rotation":false,"seed":1,"size":32,"speed":0,"symbols":["quarter"]},"region":{"height":64,"width":64,"x":0,"y":0},"type":"musicNotes"}],"title":"Notes","version":1}"#
                        .utf8))
            model.layers = [.init(content: .musicNotes(layer))]
            return model
        }
        var layer = note(active(.hammered))
        let first = try model(layer)
        let r = try WSSStaticResources(
            scene: first.scene(), assets: WSSStaticTests.Assets(values: [:]),
            device: WSSStaticTests().device())
        let tile = try XCTUnwrap(r.musicNotes?.hammered)
        XCTAssertTrue(try WSSReliefTile.hammered(device: r.device) === tile)
        let count = WSSMusicNotesPreparedMotif.preparations
        for kind in [Pattern.Kind.grooves, .weave, .diamonds, .hammered] {
            layer.relief?.pattern?.choose(kind)
            layer.relief?.pattern?.size = 0.1
            layer.relief?.pattern?.strength = 1.2
            layer.relief?.pattern?.direction = 33
            let updated = try XCTUnwrap(r.updatingTransforms(from: first, to: model(layer)))
            XCTAssertTrue(updated.musicNotes === r.musicNotes)
            XCTAssertEqual(try frame(updated), try frame(resources([layer])), "\(kind)")
        }
        // The first pattern of a scene needs its shader, but no new motif.
        let smooth = try model(note())
        let plain = try WSSStaticResources(
            scene: smooth.scene(), assets: WSSStaticTests.Assets(values: [:]),
            device: r.device)
        XCTAssertNil(plain.musicNotes?.hammered)
        XCTAssertNil(try plain.updatingTransforms(from: smooth, to: first))
        XCTAssertEqual(WSSMusicNotesPreparedMotif.preparations, count)
    }

    func testPictureWorksWithEveryShapeEdgeAndImageMode() throws {
        for symbol in WSSMusicNoteSymbol.allCases {
            for profile in WSSMusicNotesRelief.Profile.allCases {
                func layer(_ pattern: Pattern?) -> Layer {
                    var layer = note(pattern, symbol: symbol)
                    layer.relief?.choose(profile)
                    return layer
                }
                let smooth = try frame(resources([layer(nil)]))
                let raised = try frame(resources([layer(custom())]))
                let engraved = try frame(resources([layer(custom(form: .engraved))]))
                let label = "\(symbol) \(profile)"
                // The rim stays smooth down to narrow strokes and leaves a smaller face.
                let least = profile == .rim ? 0.3 : 1
                XCTAssertGreaterThan(difference(smooth, raised), least, label)
                XCTAssertGreaterThan(difference(smooth, engraved), least, label)
                XCTAssertGreaterThan(difference(raised, engraved), least, label)
                XCTAssertEqual(alpha(raised), alpha(smooth), label)
            }
        }
        for mode in WSSMusicNotesSurface.Mode.allCases {
            func layer(_ pattern: Pattern?, _ rotation: Double? = nil) -> Layer {
                var layer = note(pattern, image: 64)
                layer.surface?.mode = mode
                layer.surface?.rotation = rotation
                return layer
            }
            let smooth = try frame(resources([layer(nil)]))
            let raised = try frame(resources([layer(custom())]))
            // Masks leave only a part of the note, so compare all places.
            func total(_ a: [UInt8], _ b: [UInt8]) -> Int {
                zip(a, b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            }
            XCTAssertGreaterThan(total(smooth, raised), 20_000, "\(mode)")
            XCTAssertEqual(alpha(raised), alpha(smooth), "\(mode)")
            // The surface turns on its own. An opaque image is an even alpha mask.
            guard mode != .alphaMask else { continue }
            XCTAssertGreaterThan(
                total(raised, try frame(resources([layer(custom(), 45)]))), 20_000, "\(mode)")
        }
    }

    /// The shader reads the tile upright, turned counterclockwise and with its aspect.
    func testPictureGeometry() throws {
        let pattern = custom(64, 32, size: 0.5, direction: 30)
        let (values, axis) = pattern.uniforms
        XCTAssertEqual(values.x, 6)
        XCTAssertEqual(values.y, 0.5)
        XCTAssertEqual(values.z, 0.7)
        XCTAssertEqual(axis.x, 0.5, accuracy: 1e-6)
        XCTAssertEqual(axis.z, 2)
        let device = try WSSStaticTests().device()
        // The compute kernel uses the shader text of the app.
        let source = """
            #include <metal_stdlib>
            using namespace metal;
            \(WSSReliefPattern.shader)
            kernel void probe(texture2d<float> tile [[texture(0)]],
                              constant float2 *places [[buffer(0)]],
                              constant float4 *settings [[buffer(1)]],
                              device float4 *out [[buffer(2)]], uint i [[thread_position_in_grid]]) {
                ReliefPattern p = picturePattern(places[i], float2(0.001, 0), float2(0, 0.001),
                                                settings[0], settings[1], tile);
                out[i] = float4(p.height, p.slope, p.cell);
            }
            """
        let library = try device.makeLibrary(source: source, options: nil)
        let state = try device.makeComputePipelineState(
            function: XCTUnwrap(library.makeFunction(name: "probe")))
        let tile = try WSSReliefTile.picture(
            WSSNativeSceneTests().png(drawing(128, 64), width: 128, height: 64), device: device)
        func probe(_ pattern: Pattern, _ places: [SIMD2<Float>]) throws -> [SIMD4<Float>] {
            let (a, b) = pattern.uniforms
            let queue = try XCTUnwrap(device.makeCommandQueue())
            let command = try XCTUnwrap(queue.makeCommandBuffer())
            let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
            let out = try XCTUnwrap(
                device.makeBuffer(length: 16 * places.count, options: .storageModeShared))
            encoder.setComputePipelineState(state)
            encoder.setTexture(tile.texture, index: 0)
            encoder.setBytes(places, length: 8 * places.count, index: 0)
            encoder.setBytes([a, b], length: 32, index: 1)
            encoder.setBuffer(out, offset: 0, index: 2)
            encoder.dispatchThreads(
                MTLSize(width: places.count, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
            encoder.endEncoding()
            command.commit()
            command.waitUntilCompleted()
            let values = out.contents().bindMemory(to: SIMD4<Float>.self, capacity: places.count)
            return Array(UnsafeBufferPointer(start: values, count: places.count))
        }
        // The middle of the bright block, a quarter to the left and above the middle (Y down).
        let block = SIMD2<Float>(-0.25 * 2, -0.25) * 0.4
        let upright = try probe(
            custom(128, 64, size: 0.4),
            [
                block, SIMD2(-block.x, block.y), SIMD2(block.x, -block.y), -block,
                // One picture further on it is mirrored, two further on the same again.
                SIMD2(block.x + 0.8, block.y), SIMD2(-block.x + 0.8, block.y),
                SIMD2(block.x + 1.6, block.y), SIMD2(block.x, -block.y + 0.4),
            ])
        XCTAssertEqual(
            upright.map { $0.x > 0.9 }, [true, false, false, false, false, true, true, true])
        XCTAssertTrue(upright.allSatisfy { $0.w == 0 })
        // The height rises to the right at the left border of the block, also mirrored.
        // The block starts at the 14th column and the 8th row.
        let left = SIMD2<Float>((13.0 / 128 - 0.5) * 0.8, block.y)
        let top = SIMD2<Float>(block.x, (7.0 / 64 - 0.5) * 0.4)
        let slopes = try probe(
            custom(128, 64, size: 0.4),
            [left, SIMD2(0.8 - left.x, block.y), top])
        XCTAssertGreaterThan(slopes[0].y, 0.1)
        XCTAssertLessThan(slopes[1].y, -0.1)
        XCTAssertGreaterThan(slopes[2].z, 0.1)
        // Turned by 90 degrees counterclockwise the upper left becomes the lower left.
        let turned = try probe(
            custom(128, 64, size: 0.4, direction: 90),
            [SIMD2(block.y, -block.x), SIMD2(-block.y, block.x)])
        XCTAssertEqual(turned.map { $0.x > 0.9 }, [true, false])
    }

    func testPicturesShareTilesAndCountOnce() throws {
        let smooth = try resources([note()])
        var second = note(custom(size: 1.5))
        second.relief?.pattern?.picture = picture(64, 64, "assets/q.png")
        second.relief?.pattern?.picture?.size = 1.5
        let one = try resources([note(custom())])
        let two = try resources([note(custom()), second])
        let first = try XCTUnwrap(one.musicNotes?.pictures[.init(value: "assets/p.png")])
        XCTAssertTrue(two.musicNotes?.pictures[.init(value: "assets/p.png")] === first)
        XCTAssertTrue(two.musicNotes?.pictures[.init(value: "assets/q.png")] === first)
        XCTAssertEqual(one.textureBytes - smooth.textureBytes, first.texture.allocatedSize)
        XCTAssertEqual(two.textureBytes, one.textureBytes)
        XCTAssertLessThan(first.texture.allocatedSize, 3 << 20)
        weak var released: WSSReliefTile?
        try autoreleasepool {
            var other = note(custom())
            other.relief?.pattern?.picture = picture(48, 64, "assets/r.png")
            let r = try resources([other])
            released = r.musicNotes?.pictures[.init(value: "assets/r.png")]
            XCTAssertNotNil(released)
        }
        XCTAssertNil(released)
        // A stored picture that is not drawn needs no tile, but its file has to be valid.
        let stored = note(
            {
                var pattern = custom()
                pattern.kind = .weave
                return pattern
            }())
        XCTAssertEqual(try resources([stored]).musicNotes?.pictures.count, 0)
    }

    func testPictureValuesUpdateWithoutPreparation() throws {
        let layer = note(custom())
        var model = try WSSSceneDocumentV1.decode(
            data: Data(
                #"{"canvas":{"height":256,"width":256},"format":"wss-scene","layers":[{"musicNotes":{"color":{"blue":1,"green":1,"red":1},"count":1,"direction":0,"hover":false,"opacity":1,"rotation":false,"seed":1,"size":32,"speed":0,"symbols":["quarter"]},"region":{"height":64,"width":64,"x":0,"y":0},"type":"musicNotes"}],"title":"Notes","version":1}"#
                    .utf8))
        model.layers = [.init(content: .musicNotes(layer))]
        XCTAssertEqual(model.referencedPaths, ["assets/p.png"])
        XCTAssertEqual(
            try model.replacingResources(["assets/p.png": "assets/neu.png"]).referencedPaths,
            ["assets/neu.png"])
        let r = try resources([layer])
        func next(_ change: (inout Layer) -> Void) -> (WSSSceneDocumentV1, Layer) {
            var changed = layer
            change(&changed)
            var result = model
            result.layers = [.init(content: .musicNotes(changed))]
            return (result, changed)
        }
        let (values, valueLayer) = next {
            $0.relief?.pattern?.picture?.size = 0.8
            $0.relief?.pattern?.picture?.direction = -45
            $0.relief?.pattern?.picture?.strength = 1.2
            $0.relief?.pattern?.picture?.form = .engraved
        }
        let updated = try XCTUnwrap(r.updatingTransforms(from: model, to: values))
        XCTAssertTrue(updated.musicNotes === r.musicNotes)
        XCTAssertEqual(try frame(updated), try frame(resources([valueLayer])))
        let (other, _) = next {
            $0.relief?.pattern?.picture?.image = picture(64, 64, "assets/q.png").image
        }
        XCTAssertNil(try r.updatingTransforms(from: model, to: other))
        // Pictures have their own shader and tile, both prepared when they are needed.
        let (weave, weaveLayer) = next { $0.relief?.pattern?.kind = .weave }
        XCTAssertNil(try r.updatingTransforms(from: model, to: weave))
        XCTAssertNil(
            try resources([weaveLayer]).updatingTransforms(from: weave, to: model))
    }

    /// Left half red, right half blue: turning counterclockwise brings blue to the top.
    func testImageRotationAndScale() throws {
        let width = 64
        let halves = (0..<(width * width)).flatMap { i -> [UInt8] in
            i % width < width / 2 ? [255, 0, 0, 255] : [0, 0, 255, 255]
        }
        var layer = note(image: width)
        layer.relief = nil
        func colors(_ layer: Layer) throws -> (left: Int, right: Int, top: Int, bottom: Int) {
            let data = try frame(resources([layer], halves))
            var sums = (left: 0, right: 0, top: 0, bottom: 0)
            for y in 0..<side {
                for x in 0..<side {
                    let i = (y * side + x) * 4
                    guard data[i + 3] == 255 else { continue }
                    // Blue minus red.
                    let v = Int(data[i]) - Int(data[i + 2]) > 0 ? 1 : -1
                    if x < 118 { sums.left += v }
                    if x > 138 { sums.right += v }
                    if y < 118 { sums.top += v }
                    if y > 138 { sums.bottom += v }
                }
            }
            return sums
        }
        let plain = try frame(resources([layer], halves))
        var c = try colors(layer)
        XCTAssertLessThan(c.left, -500)
        XCTAssertGreaterThan(c.right, 500)
        layer.surface?.scale = 1
        layer.surface?.rotation = 0
        XCTAssertEqual(try frame(resources([layer], halves)), plain)
        layer.surface?.rotation = 90
        c = try colors(layer)
        XCTAssertGreaterThan(c.top, 500)
        XCTAssertLessThan(c.bottom, -500)
        layer.surface?.rotation = 180
        c = try colors(layer)
        XCTAssertGreaterThan(c.left, 500)
        XCTAssertLessThan(c.right, -500)
        // At half size the mirrored repetition puts red beside red and blue beside blue.
        layer.surface?.rotation = 0
        layer.surface?.scale = 0.5
        let half = try frame(resources([layer], halves))
        XCTAssertEqual(alpha(half), alpha(plain))
        XCTAssertNotEqual(half, plain)
        layer.surface?.scale = 4
        c = try colors(layer)
        XCTAssertLessThan(c.left, -500)
        XCTAssertGreaterThan(c.right, 500)
    }
}
