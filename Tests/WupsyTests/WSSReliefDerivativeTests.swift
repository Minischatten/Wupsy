import Metal
import XCTest

@testable import Wupsy

/// The light of raised notes and text uses the differences between the four pixels of a block.
/// If one of them has ended before, a graphics chip may use any value, and many always use the
/// same one. The images then only differ on some Macs. These tests therefore replace exactly the
/// values that are not defined, and no image may depend on them.
final class WSSReliefDerivativeTests: XCTestCase {
    private typealias Notes = WSSMusicNotesLayer

    /// How the shader text of the app is changed before it is compiled.
    private struct Change: Equatable {
        /// Ends every empty pixel at once, as before the correction.
        var endsSinglePixels = false
        /// Uses the largest spread wherever a pixel of the block is missing.
        var disturbs = false

        func apply(to source: String, _ test: String) throws -> String {
            let differences = [
                "ny = dfdy(face.normal);", "ny = dfdy(faces[0].normal);",
            ].filter { source.contains($0) }
            // Only the variants for raised shapes have the light, all others stay as they are.
            guard !differences.isEmpty else { return source }
            let end = "quad_all(empty)"
            XCTAssertEqual(source.components(separatedBy: end).count, 2, test)
            var result = source
            if endsSinglePixels { result = result.replacingOccurrences(of: end, with: "empty") }
            if disturbs {
                for line in differences {
                    result = result.replacingOccurrences(
                        of: line,
                        with: line + " if (quad_sum(1u) < 4) { nx = float3(1); ny = float3(1); }")
                }
            }
            return result
        }
    }

    private static let original = Change()
    private static let disturbed = Change(disturbs: true)
    private static let former = Change(endsSinglePixels: true)
    private static let formerDisturbed = Change(endsSinglePixels: true, disturbs: true)

    private var identity: UInt64 = 0xD15_0000_0000

    /// Runs `body` while the device compiles changed shader texts and shares nothing with
    /// resources from before, so that every pipeline is made anew.
    private func with<Result>(
        _ change: Change, _ body: (MTLDevice) async throws -> Result
    ) async throws -> Result {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let type: AnyClass = try XCTUnwrap(object_getClass(device))
        let compile = try XCTUnwrap(
            class_getInstanceMethod(
                type, NSSelectorFromString("newLibraryWithSource:options:error:")))
        let name = try XCTUnwrap(
            class_getInstanceMethod(type, NSSelectorFromString("registryID")))
        let oldCompile = method_getImplementation(compile)
        let oldName = method_getImplementation(name)
        // The result is owned by the caller, so it passes through untouched.
        typealias Compile =
            @convention(c) (
                AnyObject, Selector, NSString, AnyObject?, UnsafeMutableRawPointer?
            ) -> UnsafeMutableRawPointer?
        let selector = method_getName(compile)
        let original = unsafeBitCast(oldCompile, to: Compile.self)
        let title = self.name
        let count = Counter()
        let block:
            @convention(block) (
                AnyObject, NSString, AnyObject?, UnsafeMutableRawPointer?
            ) -> UnsafeMutableRawPointer? = { device, source, options, error in
                let text = source as String
                let changed = (try? change.apply(to: text, title)) ?? text
                if changed != text { count.add() }
                return original(device, selector, changed as NSString, options, error)
            }
        identity += 1
        let number = identity
        let named: @convention(block) (AnyObject) -> UInt64 = { _ in number }
        method_setImplementation(compile, imp_implementationWithBlock(block))
        method_setImplementation(name, imp_implementationWithBlock(named))
        defer {
            method_setImplementation(compile, oldCompile)
            method_setImplementation(name, oldName)
        }
        let result = try await body(device)
        if change != Self.original { XCTAssertGreaterThan(count.value, 0, "nothing changed") }
        return result
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var number = 0
        func add() { lock.withLock { number += 1 } }
        var value: Int { lock.withLock { number } }
    }

    private func frame(
        _ scene: WSSScene, _ assets: some WSSImageAssetSource, _ device: MTLDevice, _ side: Int
    ) async throws -> Data {
        let r = try WSSStaticResources(scene: scene, assets: assets, device: device)
        let target = try WSSRippleChainTests().target(device, width: side, height: side)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .store
        let command = try XCTUnwrap(r.queue.makeCommandBuffer())
        try r.encode(
            command: command, descriptor: pass, size: CGSize(width: side, height: side), time: 0)
        command.commit()
        await command.completed()
        XCTAssertNil(command.error)
        var data = Data(count: side * side * 4)
        data.withUnsafeMutableBytes {
            target.getBytes(
                $0.baseAddress!, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side),
                mipmapLevel: 0)
        }
        return data
    }

    /// Places of pixels that differ, never the images themselves, which would fill the log.
    private func differences(_ a: Data, _ b: Data) -> [Int] {
        stride(from: 0, to: a.count, by: 4).filter { a[$0..<$0 + 4] != b[$0..<$0 + 4] }
            .map { $0 / 4 }
    }

    /// Draws the scene with the shader of the app and with the former order, each with and
    /// without disturbed values. Returns the number of pixels the former order got wrong.
    private func check(
        _ scene: WSSScene, _ assets: some WSSImageAssetSource, side: Int, _ title: String
    ) async throws -> Int {
        func draw(_ change: Change) async throws -> Data {
            try await with(change) { try await frame(scene, assets, $0, side) }
        }
        let shown = try await draw(Self.original)
        let changed = try await draw(Self.disturbed)
        XCTAssertGreaterThan(shown.count { $0 > 0 }, 1000, title)
        XCTAssertEqual(differences(shown, changed).count, 0, title)
        let former = try await draw(Self.former)
        let wrong = try await differences(former, draw(Self.formerDisturbed))
        // The correction changes light, never the shape.
        for place in differences(shown, former) {
            XCTAssertEqual(shown[place * 4 + 3], former[place * 4 + 3], "\(title) \(place)")
        }
        return wrong.count
    }

    private func picture(_ alpha: UInt8) throws -> (WSSNativeImageDefinition, WSSNativeAssets) {
        let definition = WSSNativeImageDefinition(
            asset: "assets/a.png", encoding: "image", width: 2, height: 2, uvScale: [1, 1],
            filter: "linear", edge: "clamp", mipmapped: true)
        var assets = WSSNativeAssets(root: FileManager.default.temporaryDirectory)
        assets.imageDefinitions[.init(value: definition.asset)] = definition
        let pixels: [UInt8] = [
            255, 0, 0, alpha, 0, 255, 0, alpha, 0, 0, 255, alpha, 90, 90, 90, 255,
        ]
        assets.fileBytes = [
            definition.asset: try WSSNativeSceneTests().png(
                alpha == 0 ? Array(repeating: 0, count: 16) : pixels, width: 2, height: 2)
        ]
        return (definition, assets)
    }

    private func note(
        _ symbol: WSSMusicNoteSymbol, _ profile: WSSMusicNotesRelief.Profile
    ) -> Notes {
        var layer = Notes(region: .init(x: 0, y: 0, width: 256, height: 256))
        layer.placement = .freeSingle
        layer.freeSymbol = .init()
        layer.freeSymbol?.size = 180
        layer.freeSymbol?.symbol = symbol
        layer.freeSymbol?.opacity = 1
        layer.relief = .init()
        layer.relief?.profile = profile
        return layer
    }

    private func check(
        _ layer: Notes, _ title: String, assets: WSSNativeAssets? = nil
    ) async throws -> Int {
        let empty = WSSNativeAssets(root: FileManager.default.temporaryDirectory)
        return try await check(
            WSSScene(width: 256, height: 256, layers: [.musicNotes(layer)]), assets ?? empty,
            side: 256, title)
    }

    func testNotesNeverUseUndefinedDifferences() async throws {
        for symbol in WSSMusicNoteSymbol.allCases {
            for profile in WSSMusicNotesRelief.Profile.allCases {
                let layer = note(symbol, profile)
                let wrong = try await check(layer, "\(symbol) \(profile)")
                // Bevels and rims have looks of their own at the edge.
                if profile == .round { XCTAssertGreaterThan(wrong, 0, "\(symbol)") }
            }
        }
    }

    func testNotesWithEveryAdditionNeverUseUndefinedDifferences() async throws {
        var gradient = note(.quarter, .round)
        gradient.gradient = .init()
        var wrong = try await check(gradient, "gradient")
        XCTAssertGreaterThan(wrong, 0)

        var pattern = note(.double, .round)
        pattern.relief?.pattern = WSSReliefPattern(.hammered)
        pattern.relief?.pattern?.enabled = true
        wrong = try await check(pattern, "pattern")
        XCTAssertGreaterThan(wrong, 0)

        for profile in WSSMusicNotesRelief.Profile.allCases {
            var shadow = note(.eighth, profile)
            shadow.relief?.shadow = .init()
            shadow.relief?.shadow?.enabled = true
            shadow.relief?.outline = .init()
            shadow.relief?.outline?.enabled = true
            _ = try await check(shadow, "shadow \(profile)")
        }
        for alpha: UInt8 in [0, 128, 255] {
            let (image, assets) = try picture(alpha)
            for mode in WSSMusicNotesSurface.Mode.allCases {
                var layer = note(.quarter, .round)
                layer.surface = .init(image: image, mode: mode)
                layer.surface?.intensity = 1
                // A mask without anything in it hides the note.
                if alpha == 0, [.alphaMask, .luminanceMask].contains(mode) {
                    layer.surface?.intensity = 0.5
                }
                wrong = try await check(layer, "\(mode) \(alpha)", assets: assets)
                XCTAssertGreaterThan(wrong, 0, "\(mode) \(alpha)")
            }
        }
    }

    func testTextNeverUsesUndefinedDifferences() async throws {
        let helvetica = WSSTextLayer.Font(
            postScriptName: "Helvetica-Bold", family: "Helvetica", style: "Bold")
        func text(_ profile: WSSMusicNotesRelief.Profile) -> WSSTextLayer {
            var layer = WSSTextLayer(
                region: .init(x: 0, y: 0, width: 256, height: 256),
                text: .init(string: "Rg", font: helvetica, size: 150), relief: WSSTextRelief())
            layer.relief?.profile = profile
            return layer
        }
        func check(
            _ layer: WSSTextLayer, _ title: String, assets: WSSNativeAssets? = nil
        ) async throws -> Int {
            let empty = WSSNativeAssets(root: FileManager.default.temporaryDirectory)
            return try await self.check(
                WSSScene(width: 256, height: 256, layers: [.text(layer)]), assets ?? empty,
                side: 256, title)
        }
        for profile in WSSMusicNotesRelief.Profile.allCases {
            var layer = text(profile)
            // Narrow bevels and rims have looks of their own, wide ones use the differences.
            layer.relief?.width = 0.12
            let wrong = try await check(layer, "\(profile)")
            XCTAssertGreaterThan(wrong, 0, "\(profile)")
            layer.relief?.width = 0.01
            _ = try await check(layer, "narrow \(profile)")
            layer = text(profile)
            layer.relief?.shadow = .init()
            layer.relief?.shadow?.enabled = true
            layer.relief?.outline = .init()
            layer.relief?.outline?.enabled = true
            _ = try await check(layer, "shadow \(profile)")
            // Drawn as one group.
            layer.text.opacity = 0.5
            XCTAssertEqual(WSSTextRenderer.order(layer), .group)
            _ = try await check(layer, "group \(profile)")
        }
        var layer = text(.round)
        layer.gradient = .init()
        layer.relief?.pattern = WSSReliefPattern(.hammered)
        layer.relief?.pattern?.enabled = true
        var wrong = try await check(layer, "gradient and pattern")
        XCTAssertGreaterThan(wrong, 0)
        for alpha: UInt8 in [0, 128] {
            let (image, assets) = try picture(alpha)
            layer = text(.round)
            layer.surface = .init(image: image, mode: .imageColor)
            wrong = try await check(layer, "image \(alpha)", assets: assets)
            XCTAssertGreaterThan(wrong, 0, "image \(alpha)")
        }
    }
}
