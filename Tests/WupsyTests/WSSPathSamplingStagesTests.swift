import XCTest
import simd

@testable import Wupsy

/// The refinement stages of open-path tables (1025, 2049, 4097 samples) and the
/// rejection messages of interactive path changes.
final class WSSPathSamplingStagesTests: XCTestCase {
    typealias Path = WSSMusicNotesPath
    typealias Anchor = WSSMusicNotesPath.Anchor
    typealias Region = WSSSceneDocumentV1.Region

    static func region(_ width: Double, _ height: Double) -> Region {
        .init(x: 0, y: 0, width: Float(width), height: Float(height))
    }

    static func corners(_ points: [SIMD2<Double>], closed: Bool = false) -> Path {
        Path(
            enabled: true, closed: closed, direction: .forward,
            anchors: points.map { .init(position: $0, incoming: $0, outgoing: $0) })
    }

    /// The seven corners of the zigzag of the T4a screenshot, as shares of the frame.
    static let screenshot: [SIMD2<Double>] = [
        (455, 862), (668, 614), (566, 844), (750, 648), (654, 835), (870, 672), (778, 855),
    ].map { SIMD2(($0.0 - 425) / 1498, 1 - ($0.1 - 392) / 842) }

    /// A zigzag of equal segments (with a small, seeded spread), fitted into the frame.
    static func zigzag(
        anchors count: Int, interior degrees: Double, length: Double, in size: SIMD2<Double>,
        seed: UInt64
    ) -> Path {
        var state = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        func random() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(1 << 53)
        }
        let first = -49.0 * .pi / 180
        func direction(_ index: Int) -> SIMD2<Double> {
            let angle = index % 2 == 0 ? first : first + (.pi - degrees * .pi / 180)
            return SIMD2(cos(angle), sin(angle))
        }
        let lengths = (0..<(count - 1)).map { _ in 1 + (random() * 2 - 1) * 0.04 }
        var points = [SIMD2<Double>(0, 0)]
        for index in 0..<(count - 1) {
            points.append(points[index] + direction(index) * lengths[index])
        }
        let low = points.reduce(points[0], simd_min)
        let high = points.reduce(points[0], simd_max)
        let extent = high - low
        let scale = min(
            length / lengths.reduce(0, +), 0.98 * size.x / max(extent.x, 1e-9),
            0.98 * size.y / max(extent.y, 1e-9))
        let middle = (low + high) / 2
        return corners(points.map { ((($0 - middle) * scale) + size / 2) / size })
    }

    /// The largest distance between a flattened vertex and the table at the same arc
    /// length, in logical units.
    static func deviation(_ path: Path, region: Region, table: Path.Table) throws -> Double {
        let scale = SIMD2(Double(region.width), Double(region.height))
        let line = try path.staffCenterline(scale: scale)
        let last = Double(table.samples.count - 1)
        return zip(line.points, line.progress).map { point, progress in
            let index = Double(progress) * last
            let lower = min(table.samples.count - 2, Int(index))
            let a = SIMD2<Double>(table.samples[lower].position)
            let b = SIMD2<Double>(table.samples[lower + 1].position)
            return simd_distance(point, a + (b - a) * (index - Double(lower)))
        }.max() ?? 0
    }

    /// Every smaller stage fails, the chosen one is the one `prepare` returns.
    func assertSmallest(
        _ path: Path, _ region: Region, file: StaticString = #filePath, line: UInt = #line
    ) throws -> Path.Table {
        let table = try path.prepare(in: region)
        let count = table.samples.count
        XCTAssertTrue(
            [257, 513, 1025, 2049, 4097].contains(count), "\(count)", file: file, line: line)
        if count > 513 {
            let stages = Path.openRefinementSampleCounts
            for stage in stages where stage < count {
                XCTAssertThrowsError(
                    try path.table(in: region, openStages: stages.filter { $0 <= stage }),
                    "\(stage) would have been enough", file: file, line: line)
            }
            XCTAssertEqual(
                try path.table(in: region, openStages: stages.filter { $0 <= count }), table,
                file: file, line: line)
        }
        return table
    }

    // MARK: Screenshot path and long zigzags

    func testScreenshotZigzagIsAcceptedAtLargeResolutions() throws {
        let path = Self.corners(Self.screenshot)
        var counts: [Int: Int] = [:]
        for (width, height) in [
            (1280.0, 720.0), (1920, 1080), (2560, 1440), (3840, 2160), (5120, 2880),
            (7680, 4320),
        ] {
            let region = Self.region(width, height)
            let table = try assertSmallest(path, region)
            counts[Int(width)] = table.samples.count
            XCTAssertLessThanOrEqual(
                try Self.deviation(path, region: region, table: table), 2.0005, "\(width)")
        }
        XCTAssertEqual(counts[1280], 513, "Accepted before the correction: unchanged")
        XCTAssertEqual(counts[1920], 513)
        for width in [2560, 3840, 5120, 7680] {
            XCTAssertGreaterThan(counts[width] ?? 0, 513, "\(width)")
        }
    }

    func testLongSharpZigzagsStayWithinTheTwoUnitLimit() throws {
        let size = SIMD2(8000.0, 4000.0)
        let region = Self.region(size.x, size.y)
        var used: Set<Int> = []
        for anchors in [7, 16] {
            for interior in [17.0, 30, 60, 90] {
                for length in [2000.0, 4000, 6000] {
                    for seed in 0..<4 as Range<UInt64> {
                        let path = Self.zigzag(
                            anchors: anchors, interior: interior, length: length, in: size,
                            seed: seed)
                        let table = try assertSmallest(path, region)
                        used.insert(table.samples.count)
                        XCTAssertLessThanOrEqual(
                            try Self.deviation(path, region: region, table: table), 2.0005,
                            "\(anchors) \(interior) \(length) \(seed)")
                    }
                }
            }
        }
        XCTAssertTrue(used.isSuperset(of: [513, 1025, 2049]), "\(used)")
    }

    func testTheLargestStageIsUsedOnlyWhenTheSmallerOnesFail() throws {
        let size = SIMD2(8000.0, 4000.0)
        let region = Self.region(size.x, size.y)
        var largest = 0
        for seed in 0..<8 as Range<UInt64> {
            let path = Self.zigzag(anchors: 8, interior: 17, length: 12000, in: size, seed: seed)
            let table = try assertSmallest(path, region)
            if table.samples.count == 4097 {
                largest += 1
                XCTAssertLessThanOrEqual(
                    try Self.deviation(path, region: region, table: table), 2.0005)
            }
        }
        XCTAssertGreaterThan(largest, 0, "The 4097 stage is reachable")
        // Moderate paths never reach it.
        for seed in 0..<8 as Range<UInt64> {
            let path = Self.zigzag(anchors: 8, interior: 60, length: 3000, in: size, seed: seed)
            XCTAssertLessThan(try path.prepare(in: region).samples.count, 4097)
        }
    }

    // MARK: Unchanged tables

    private func randomPath(_ seed: UInt64) -> (Path, Region) {
        var state = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        func random() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(1 << 53)
        }
        let sizes: [(Double, Double)] = [
            (640, 360), (1280, 720), (1920, 1080), (2560, 1440), (3840, 2160), (8000, 4000),
        ]
        let size = sizes[Int(random() * Double(sizes.count))]
        let count = 2 + Int(random() * 15)
        let closed = count >= 3 && random() < 0.3
        let cornerShare = [0.0, 0.5, 1.0][Int(random() * 3)]
        let spread = [0.1, 0.3, 1.0][Int(random() * 3)]
        func clamp(_ value: SIMD2<Double>) -> SIMD2<Double> {
            simd_clamp(value, .zero, SIMD2(repeating: 1))
        }
        let anchors: [Anchor] = (0..<count).map { _ in
            let point = clamp(SIMD2(0.5, 0.5) + (SIMD2(random(), random()) - 0.5) * spread)
            if random() < cornerShare {
                return .init(position: point, incoming: point, outgoing: point)
            }
            let grip = SIMD2(random() * 2 - 1, random() * 2 - 1) * (0.02 + random() * 0.2) * spread
            return .init(
                position: point, incoming: clamp(point - grip), outgoing: clamp(point + grip))
        }
        return (
            Path(enabled: true, closed: closed, direction: .forward, anchors: anchors),
            Self.region(size.0, size.1)
        )
    }

    func testValidPathsKeepTheirTablesAndClosedPathsAreUntouched() throws {
        var valid = 0
        var refined = 0
        for seed in 0..<600 as Range<UInt64> {
            let (path, region) = randomPath(seed)
            // No stages is the behavior before the refinement.
            let before = try? path.table(in: region, openStages: [])
            let after = try? path.prepare(in: region)
            if let before {
                valid += 1
                XCTAssertEqual(after, before, "seed \(seed) \(path.closed)")
            } else if path.closed {
                XCTAssertNil(after, "A rejected closed path stays rejected: seed \(seed)")
            } else if let after {
                refined += 1
                XCTAssertGreaterThan(after.samples.count, 513, "seed \(seed)")
            }
        }
        XCTAssertGreaterThan(valid, 100)
        XCTAssertGreaterThan(refined, 20)
    }

    // MARK: Length and arc-length mapping

    func testLengthAndPositionsAlongTheArcStayExact() throws {
        let size = SIMD2(3840.0, 2160.0)
        let region = Self.region(size.x, size.y)
        for path in [
            Self.corners(Self.screenshot),
            Self.zigzag(anchors: 12, interior: 30, length: 7000, in: SIMD2(8000, 4000), seed: 3),
        ] {
            let frame = path.anchors.count == 7 ? region : Self.region(8000, 4000)
            let scale = SIMD2(Double(frame.width), Double(frame.height))
            let table = try assertSmallest(path, frame)
            let line = try path.staffCenterline(scale: scale)
            var total = 0.0
            var cumulative = [0.0]
            for index in 1..<line.points.count {
                total += simd_distance(line.points[index - 1], line.points[index])
                cumulative.append(total)
            }
            XCTAssertEqual(table.length, total, accuracy: total * 1e-9)
            for step in 0...20 {
                let distance = total * Double(step) / 20
                let upper = cumulative.firstIndex { $0 >= distance } ?? cumulative.count - 1
                let lower = max(0, upper - 1)
                let span = cumulative[upper] - cumulative[lower]
                let fraction = span > 0 ? (distance - cumulative[lower]) / span : 0
                let exact =
                    line.points[lower] + (line.points[upper] - line.points[lower]) * fraction
                let index = Double(step) / 20 * Double(table.samples.count - 1)
                let sample = min(table.samples.count - 2, Int(index))
                let a = SIMD2<Double>(table.samples[sample].position)
                let b = SIMD2<Double>(table.samples[sample + 1].position)
                let found = a + (b - a) * (index - Double(sample))
                XCTAssertLessThanOrEqual(simd_distance(found, exact), 2.0005, "step \(step)")
            }
        }
    }

    // MARK: Paths that stay rejected

    func testImpossiblePathsAreStillRejectedWithTheirReason() throws {
        let size = SIMD2(8000.0, 4000.0)
        let region = Self.region(size.x, size.y)
        // Far too long for 4097 samples at sharp turns.
        let reversing = Self.zigzag(anchors: 16, interior: 17, length: 60000, in: size, seed: 1)
        XCTAssertThrowsError(try reversing.prepare(in: region)) {
            XCTAssertEqual($0 as? WSSSceneError, .invalid("musicNotes path sampling budget"))
        }
        XCTAssertThrowsError(try reversing.table(in: region, openStages: [1025, 2049, 4097]))
        // Frame limits are unchanged.
        XCTAssertThrowsError(
            try Self.corners([[0.1, 0.1], [0.9, 0.9]]).prepare(in: Self.region(9000, 100))
        ) {
            XCTAssertEqual($0 as? WSSSceneError, .invalid("musicNotes region"))
        }
        XCTAssertThrowsError(try Self.corners([[0.1, 0.1], [0.1, 0.1]]).prepare(in: region)) {
            XCTAssertEqual($0 as? WSSSceneError, .invalid("musicNotes path anchors too close"))
        }
    }

    // MARK: Messages

    func testRejectionReasonsAreClassifiedWhateverTheLayerName() {
        for subject in ["musicNotes", "slime", "particles"] {
            XCTAssertEqual(
                WSSPathRejection.reason(ofDetail: "\(subject) path sampling budget"), .sampling)
            XCTAssertEqual(
                WSSPathRejection.reason(ofDetail: "\(subject) path subdivision budget"),
                .complexity)
            XCTAssertEqual(
                WSSPathRejection.reason(ofDetail: "\(subject) path subdivision depth"),
                .complexity)
            XCTAssertEqual(
                WSSPathRejection.reason(ofDetail: "\(subject) path anchors too close"), .tooClose)
            XCTAssertEqual(WSSPathRejection.reason(ofDetail: "\(subject) region"), .region)
            XCTAssertNil(WSSPathRejection.reason(ofDetail: "\(subject) path anchor count"))
        }
    }

    func testMessagesExplainTheReasonInBothLanguagesWithoutBlamingTheFile() {
        let forbidden = [
            "Szenendatei", "scene file", "Hintergrundbild", "wallpaper", "Musiknoten",
            "Music Notes", "musicNotes", "beschädigt", "damaged",
        ]
        var texts: Set<String> = []
        for reason in WSSPathRejection.Reason.allCases {
            for context in WSSPathRejection.Context.allCases {
                let error = WSSPathRejection(
                    reason: reason, context: context, detail: "slime path x")
                for language in ["de", "en"] {
                    let text = error.localized(language: language)
                    XCTAssertFalse(text.hasPrefix("editor.path.reject"), "\(reason) \(context)")
                    for word in forbidden {
                        XCTAssertFalse(
                            text.contains(word), "\(language) \(reason) \(context): \(word)")
                    }
                    texts.insert(text)
                    let shown = EditorErrorPresentation.message(error, language: language)
                    XCTAssertTrue(shown.contains(text))
                    XCTAssertTrue(shown.contains("slime path x"), "The detail line stays")
                }
            }
        }
        XCTAssertEqual(texts.count, 32, "Every reason, context and language has its own text")
    }

    func testLoadingAnInvalidSceneKeepsTheFileMessage() {
        let error = WSSSceneError.invalid("musicNotes path sampling budget")
        XCTAssertTrue(
            EditorErrorPresentation.message(error, language: "de").contains("Szenendatei"))
        XCTAssertTrue(
            EditorErrorPresentation.message(error, language: "en").contains("scene file"))
    }

    func testPastedPathsGetTheSamePathMessages() throws {
        let size = SIMD2(8000.0, 4000.0)
        let sharp = Self.zigzag(anchors: 16, interior: 17, length: 60000, in: size, seed: 1)
        XCTAssertThrowsError(try WSSPathClipboard.check(sharp, in: Self.region(size.x, size.y))) {
            XCTAssertEqual($0 as? WSSPathClipboardError, .tooComplex)
        }
        for language in ["de", "en"] {
            let text = WSSPathClipboardError.tooComplex.localized(language: language)
            XCTAssertFalse(text.contains("Bewegungsrahmen dieser Ebene zu lang oder zu stark"))
            XCTAssertFalse(text.isEmpty)
        }
        XCTAssertThrowsError(
            try WSSPathClipboard.check(
                Self.corners([[0.1, 0.1], [0.9, 0.9]]), in: Self.region(9000, 100))
        ) {
            XCTAssertEqual($0 as? WSSPathClipboardError, .frame)
        }
    }
}
