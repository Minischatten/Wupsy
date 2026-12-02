import Metal
import XCTest
import simd

@testable import Wupsy

final class WSSAlphaBoundsTests: XCTestCase {
    private func pixels(_ width: Int, _ height: Int, _ alpha: (Int, Int) -> UInt8) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width { result[(y * width + x) * 4 + 3] = alpha(x, y) }
        }
        return result
    }

    private func box(_ content: WSSImageContent) throws -> (SIMD2<Float>, SIMD2<Float>) {
        guard case .hull(let points) = content else {
            XCTFail("expected a hull, got \(content)")
            throw CancellationError()
        }
        return (
            points.dropFirst().reduce(points[0], simd_min),
            points.dropFirst().reduce(points[0], simd_max)
        )
    }

    private func assertBox(
        _ content: WSSImageContent, _ minimum: SIMD2<Float>, _ maximum: SIMD2<Float>,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let value = try box(content)
        XCTAssertEqual(simd_distance(value.0, minimum), 0, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(simd_distance(value.1, maximum), 0, accuracy: 0.0001, file: file, line: line)
    }

    func testAsymmetricMarginsKeepImageRowsUpright() throws {
        // Visible texels x 10..<30, rows 2..<8 from the top.
        let data = pixels(40, 20) { x, y in (10..<30).contains(x) && (2..<8).contains(y) ? 255 : 0 }
        try assertBox(
            WSSAlphaAnalysis.content(rgba: data, width: 40, height: 20),
            SIMD2(-0.25, 0.1), SIMD2(0.25, 0.4))
    }

    func testThresholdIncludesAlphaEightAndSoftAreasAboveIt() throws {
        // A soft edge rising by one alpha step per column.
        let ramp = pixels(20, 4) { x, _ in UInt8(x) }
        try assertBox(
            WSSAlphaAnalysis.content(rgba: ramp, width: 20, height: 4),
            SIMD2(-0.1, -0.5), SIMD2(0.5, 0.5))
        XCTAssertEqual(
            WSSAlphaAnalysis.content(rgba: pixels(4, 4) { _, _ in 7 }, width: 4, height: 4), .empty)
        XCTAssertEqual(
            WSSAlphaAnalysis.content(rgba: pixels(4, 4) { _, _ in 8 }, width: 4, height: 4), .full)
    }

    func testOnlyTheShownTextureRegionCounts() throws {
        let data = pixels(40, 20) { x, y in x >= 10 && y < 10 ? 255 : 0 }
        try assertBox(
            WSSAlphaAnalysis.content(
                rgba: data, width: 40, height: 20, uvScale: SIMD2(0.5, 1)),
            SIMD2(0, 0), SIMD2(0.5, 0.5))
    }

    func testRotatedContentUsesItsVisiblePixelsNotItsRectangle() throws {
        // A disc: at 45° its true box stays one diameter, a turned rectangle would not.
        let side = 400
        let disc = pixels(side, side) { x, y in
            let dx = Double(x) + 0.5 - 200
            let dy = Double(y) + 0.5 - 200
            return dx * dx + dy * dy <= 100 * 100 ? 255 : 0
        }
        let content = WSSAlphaAnalysis.content(rgba: disc, width: side, height: side)
        let t = WSSImageTransform(center: .zero, size: SIMD2(400, 400), rotation: .pi / 4)
        let bounds = WSSSnapBounds.content(content, transform: t)
        XCTAssertEqual(bounds.maximum.x, 100, accuracy: 1.5)
        XCTAssertEqual(bounds.minimum.y, -100, accuracy: 1.5)
    }

    /// The hull gives exactly the box of all visible texel corners at any transform.
    func testHullMatchesEveryVisibleTexelCorner() throws {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<60 {
            let width = Int.random(in: 1...12, using: &generator)
            let height = Int.random(in: 1...12, using: &generator)
            let data = pixels(width, height) { _, _ in Int.random(in: 0..<5) == 0 ? 200 : 0 }
            let content = WSSAlphaAnalysis.content(rgba: data, width: width, height: height)
            let t = WSSImageTransform(
                center: .zero, size: SIMD2(Float(width) * 7, Float(height) * 3),
                scale: SIMD2(1.3, 2.1), rotation: Float.random(in: -4...4))
            var corners: [SIMD2<Float>] = []
            for y in 0..<height {
                for x in 0..<width where data[(y * width + x) * 4 + 3] >= 8 {
                    for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                        let local = SIMD2(
                            Float(x + dx) / Float(width) - 0.5,
                            0.5 - Float(y + dy) / Float(height))
                        corners.append(t.point(local))
                    }
                }
            }
            if corners.isEmpty {
                XCTAssertEqual(content, .empty)
                continue
            }
            let expected = (
                corners.dropFirst().reduce(corners[0], simd_min),
                corners.dropFirst().reduce(corners[0], simd_max)
            )
            let bounds = WSSSnapBounds.content(content, transform: t)
            XCTAssertEqual(simd_distance(bounds.minimum, expected.0), 0, accuracy: 0.001)
            XCTAssertEqual(simd_distance(bounds.maximum, expected.1), 0, accuracy: 0.001)
        }
    }

    private func texture(
        _ data: [UInt8], _ width: Int, _ height: Int, storage: MTLStorageMode = .shared
    ) throws -> MTLTexture {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        descriptor.storageMode = storage
        let result = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        if storage == .shared {
            result.replace(
                region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data,
                bytesPerRow: width * 4)
        }
        return result
    }

    func testTextureIsReadInBoundedStrips() throws {
        let width = 8192
        let height = 700
        let rows = WSSAlphaAnalysis.stripRows(width: width, height: height)
        XCTAssertEqual(rows, 256)
        XCTAssertLessThanOrEqual(width * rows * 4, 8 * 1024 * 1024)
        // Content crosses both strip boundaries.
        let data = pixels(width, height) { x, y in
            (100..<200).contains(x) && (250..<600).contains(y) ? 255 : 0
        }
        let source = WSSAlphaSource(
            texture: try texture(data, width, height), uvScale: SIMD2(1, 1))
        XCTAssertEqual(
            try WSSAlphaAnalysis.content(of: source),
            WSSAlphaAnalysis.content(rgba: data, width: width, height: height))
    }

    func testPrivateTexturesAreOpaqueAndNotRead() throws {
        let source = WSSAlphaSource(
            texture: try texture([], 8, 8, storage: .private), uvScale: SIMD2(1, 1))
        XCTAssertEqual(try WSSAlphaAnalysis.content(of: source), .full)
    }

    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var running = 0
        private(set) var maximum = 0
        private(set) var calls = 0
        func enter() {
            lock.lock()
            running += 1
            calls += 1
            maximum = max(maximum, running)
            lock.unlock()
        }
        func leave() {
            lock.lock()
            running -= 1
            lock.unlock()
        }
    }

    func testAnalysesRunOneAtATime() async throws {
        let gate = Gate()
        let analyzer = WSSAlphaAnalyzer { _ in
            gate.enter()
            Thread.sleep(forTimeInterval: 0.02)
            gate.leave()
            return .full
        }
        let source = WSSAlphaSource(
            texture: try texture(pixels(2, 2) { _, _ in 255 }, 2, 2), uvScale: SIMD2(1, 1))
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<6 { group.addTask { _ = try await analyzer.content(of: source) } }
            try await group.waitForAll()
        }
        XCTAssertEqual(gate.calls, 6)
        XCTAssertEqual(gate.maximum, 1)
    }

    @MainActor func testStoreAnalysesEachContentOnceAndKeepsResultsApart() async throws {
        let store = WSSAlphaBoundsStore()
        let gate = Gate()
        store.analyze = { source in
            gate.enter()
            gate.leave()
            return source.texture.width == 2 ? .empty : .full
        }
        let old = WSSAlphaSource(
            texture: try texture(pixels(2, 2) { _, _ in 0 }, 2, 2), uvScale: SIMD2(1, 1))
        let new = WSSAlphaSource(
            texture: try texture(pixels(4, 4) { _, _ in 255 }, 4, 4), uvScale: SIMD2(1, 1))
        let oldKey = WSSAlphaKey(content: Data([1]), width: 2, height: 2, uvScale: SIMD2(1, 1))
        let newKey = WSSAlphaKey(content: Data([2]), width: 4, height: 4, uvScale: SIMD2(1, 1))
        store.request(oldKey, source: old)
        store.request(oldKey, source: old)
        XCTAssertEqual(store.pendingCount, 1)
        XCTAssertNil(store.content(for: newKey))
        await store.waitForAnalyses()
        XCTAssertNil(store.content(for: newKey), "the old result never describes new content")
        store.request(newKey, source: new)
        await store.waitForAnalyses()
        store.request(oldKey, source: old)
        store.request(newKey, source: new)
        XCTAssertEqual(store.pendingCount, 0)
        XCTAssertEqual(gate.calls, 2)
        XCTAssertEqual(store.content(for: oldKey), .empty)
        XCTAssertEqual(store.content(for: newKey), .full)
    }

    @MainActor func testClosingCancelsAnalysesAndReleasesTextures() async throws {
        let store = WSSAlphaBoundsStore()
        store.analyze = { source in
            while !Task.isCancelled { await Task.yield() }
            return try WSSAlphaAnalysis.content(of: source)
        }
        weak var released: MTLTexture?
        let key = WSSAlphaKey(content: Data([3]), width: 2, height: 2, uvScale: SIMD2(1, 1))
        var task: [Task<Void, Never>] = []
        try autoreleasepool {
            let value = try texture(pixels(2, 2) { _, _ in 255 }, 2, 2)
            released = value
            store.request(key, source: WSSAlphaSource(texture: value, uvScale: SIMD2(1, 1)))
        }
        task.append(Task { await store.waitForAnalyses() })
        await Task.yield()
        store.close()
        for value in task { await value.value }
        for _ in 0..<1000 where released != nil { await Task.yield() }
        XCTAssertNil(released)
        XCTAssertNil(store.content(for: key))
        XCTAssertEqual(store.pendingCount, 0)
        store.request(
            key,
            source: WSSAlphaSource(
                texture: try texture(pixels(2, 2) { _, _ in 255 }, 2, 2), uvScale: SIMD2(1, 1)))
        XCTAssertEqual(store.pendingCount, 0)
    }
}
