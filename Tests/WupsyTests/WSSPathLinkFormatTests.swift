import XCTest

@testable import Wupsy

/// Scene format and validation of path groups (`pathLink`), with synthetic scenes only.
final class WSSPathLinkFormatTests: XCTestCase {
    typealias Document = WSSSceneDocumentV1
    typealias Layer = WSSSceneDocumentV1.Layer
    typealias Path = WSSMusicNotesPath

    // MARK: Synthetic scene

    /// Fractions that need every digit to survive a JSON round trip unchanged.
    static let region = Document.Region(x: -40.375, y: 20.1, width: 400.7, height: 240.3)
    static let open = Path(
        enabled: true, closed: false, direction: .forward,
        anchors: [
            .init(position: [0.1, 1.0 / 3], incoming: [0.1, 1.0 / 3], outgoing: [0.3, 0.9]),
            .init(
                position: [0.5, 0.123456789012345], incoming: [0.35, 0.75],
                outgoing: [0.65, 0.25]),
            .init(position: [0.9, 0.7], incoming: [2.0 / 3, 0.1], outgoing: [0.9, 0.7]),
        ])
    static let closed = Path.EditorTemplate.ellipsePath.makePath(direction: .forward)

    static func base() throws -> Document {
        try .decode(
            data: Data(
                """
                {"format":"wss-scene","version":1,"title":"Path groups","canvas":{"width":640,"height":360},
                 "layers":[{"type":"musicNotes","region":{"x":0,"y":0,"width":100,"height":80},
                 "musicNotes":{"count":12,"size":48,"color":{"red":1,"green":1,"blue":1},"opacity":0.85,
                 "direction":90,"speed":24,"hover":false,"rotation":false,"seed":1,"symbols":["quarter"]}}]}
                """.utf8))
    }

    static func notes(_ path: Path? = open, region: Document.Region = region) -> Layer {
        var layer = WSSMusicNotesLayer(region: region)
        layer.path = path
        return Layer(content: .musicNotes(layer))
    }

    static func particles(_ path: Path = open, region: Document.Region = region) -> Layer {
        var layer = WSSParticlesLayer()
        layer.source = .bezier(region: region, path: path)
        layer.motion.kind = .path
        return Layer(content: .particles(layer))
    }

    static func slime(_ path: Path? = open, region: Document.Region? = region, flows: Bool = true)
        -> Layer
    {
        var layer = WSSSlimeLayer(transform: .init(center: [100, 80], size: [32, 32]))
        if flows { layer.configuration.mode = .surfaceFlow }
        layer.flowRegion = region
        layer.path = path
        return Layer(content: .slime(layer))
    }

    static func text(
        _ path: Path? = open, region: Document.Region = region,
        _ arrangement: WSSTextLayer.Arrangement = .path
    ) -> Layer {
        var layer = WSSTextLayer(
            region: region, text: .init(string: "Wupsy", font: WSSTextLayer.standardFont, size: 72))
        layer.motion.arrangement = arrangement
        layer.path = path
        return Layer(content: .text(layer))
    }

    /// The unlinked layer set of `Fixtures/PathLink/unlinked-baseline.wss.json`: Music
    /// Notes open and closed, Bézier Particles, Slime surface flow and an inactive Slime.
    static func unlinkedScene() throws -> Document {
        var document = try base()
        var reverse = open
        reverse.direction = .reverse
        document.layers = [
            notes(), notes(closed), particles(), particles(closed), slime(), slime(reverse),
            slime(open, flows: false),
        ]
        return document
    }

    func scene(_ layers: [Layer]) throws -> Document {
        var document = try Self.base()
        document.layers = layers
        return document
    }

    func linked(_ layer: Layer, _ id: UUID) -> Layer {
        var layer = layer
        layer.pathLink = id
        return layer
    }

    /// Encodes, decodes and encodes again; both encodings must match.
    @discardableResult
    func roundTrip(
        _ document: Document, file: StaticString = #filePath, line: UInt = #line
    ) throws -> Document {
        let bytes = try document.encoded()
        let decoded = try Document.decode(data: bytes)
        XCTAssertEqual(decoded, document, file: file, line: line)
        XCTAssertEqual(try decoded.encoded(), bytes, file: file, line: line)
        return decoded
    }

    func json(_ document: Document) throws -> [String: Any] {
        try XCTUnwrap(
            JSONSerialization.jsonObject(with: document.encoded()) as? [String: Any])
    }

    func rejects(
        _ document: Document, _ detail: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertThrowsError(try document.scene(), file: file, line: line) { error in
            guard case WSSSceneError.invalid(let message) = error else {
                return XCTFail("\(error)", file: file, line: line)
            }
            XCTAssertEqual(message, detail, file: file, line: line)
        }
        XCTAssertThrowsError(try document.encoded(), file: file, line: line)
    }

    func rejectsJSON(
        _ object: [String: Any], file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertThrowsError(
            try Document.decode(data: JSONSerialization.data(withJSONObject: object)),
            file: file, line: line)
    }

    // MARK: Unlinked scenes

    static var baselineURL: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/PathLink/unlinked-baseline.wss.json")
    }

    /// The baseline was written by the codec before path groups (commit a60ae0f).
    func testUnlinkedScenesKeepThePreviousCodecBytes() throws {
        let baseline = try Data(contentsOf: Self.baselineURL)
        XCTAssertEqual(try Self.unlinkedScene().encoded(), baseline)
        let decoded = try Document.decode(data: baseline)
        XCTAssertTrue(decoded.layers.allSatisfy { $0.pathLink == nil })
        XCTAssertEqual(try decoded.encoded(), baseline)
        XCTAssertNil(String(data: baseline, encoding: .utf8)?.range(of: "pathLink"))
    }

    // MARK: Linked scenes

    func testLinkedSceneRoundTripsWithExactGeometry() throws {
        let id = UUID()
        let document = try scene([
            linked(Self.notes(), id), linked(Self.particles(), id), linked(Self.slime(), id),
            Self.notes(),
        ])
        let decoded = try roundTrip(document)
        XCTAssertEqual(decoded.layers.map(\.pathLink), [id, id, id, nil])
        let geometries = decoded.layers.compactMap(\.content.linkableGeometry)
        XCTAssertEqual(geometries.count, 4)
        for geometry in geometries {
            XCTAssertEqual(geometry.region.x.bitPattern, Self.region.x.bitPattern)
            XCTAssertEqual(geometry.region.y.bitPattern, Self.region.y.bitPattern)
            XCTAssertEqual(geometry.region.width.bitPattern, Self.region.width.bitPattern)
            XCTAssertEqual(geometry.region.height.bitPattern, Self.region.height.bitPattern)
            for (anchor, expected) in zip(geometry.anchors, Self.open.anchors) {
                for (a, b) in [
                    (anchor.position, expected.position), (anchor.incoming, expected.incoming),
                    (anchor.outgoing, expected.outgoing),
                ] {
                    XCTAssertEqual(a.x.bitPattern, b.x.bitPattern)
                    XCTAssertEqual(a.y.bitPattern, b.y.bitPattern)
                }
            }
        }
        let layers = try XCTUnwrap(json(document)["layers"] as? [[String: Any]])
        XCTAssertEqual(
            layers.compactMap { $0["pathLink"] as? String },
            Array(repeating: id.uuidString, count: 3))
        XCTAssertNil(layers[3]["pathLink"])
    }

    func testEveryPermittedCombination() throws {
        let open: [(String, () -> Layer)] = [
            ("musicNotes", { Self.notes() }), ("particles", { Self.particles() }),
            ("slime", { Self.slime() }),
        ]
        for (i, first) in open.enumerated() {
            for second in open[i...] {
                let id = UUID()
                XCTAssertNoThrow(
                    try roundTrip(scene([linked(first.1(), id), linked(second.1(), id)])),
                    "\(first.0) + \(second.0)")
            }
        }
        let closed: [(String, () -> Layer)] = [
            ("musicNotes", { Self.notes(Self.closed) }),
            ("particles", { Self.particles(Self.closed) }),
        ]
        for (i, first) in closed.enumerated() {
            for second in closed[i...] {
                let id = UUID()
                XCTAssertNoThrow(
                    try roundTrip(scene([linked(first.1(), id), linked(second.1(), id)])),
                    "closed \(first.0) + \(second.0)")
            }
        }
    }

    func testTextAlongAPathLinksWithEveryEffectAndOtherText() throws {
        let others: [(String, (Path) -> Layer, Bool)] = [
            ("text", { Self.text($0) }, true), ("musicNotes", { Self.notes($0) }, true),
            ("particles", { Self.particles($0) }, true), ("slime", { Self.slime($0) }, false),
        ]
        for (name, other, closes) in others {
            for path in closes ? [Self.open, Self.closed] : [Self.open] {
                for textFirst in [true, false] {
                    let id = UUID()
                    let pair = [linked(Self.text(path), id), linked(other(path), id)]
                    let decoded = try roundTrip(scene(textFirst ? pair : pair.reversed()))
                    XCTAssertEqual(decoded.layers.map(\.pathLink), [id, id], name)
                    XCTAssertNoThrow(try decoded.scene(), name)
                }
            }
        }
        let id = UUID()
        let all = [
            Self.text(), Self.notes(), Self.particles(), Self.slime(), Self.text(),
        ].map { linked($0, id) }
        XCTAssertEqual(try roundTrip(scene(all)).pathGroupMembers(of: 0), [0, 1, 2, 3, 4])
        // A path Slime cannot take is refused in a group with text as well.
        XCTAssertThrowsError(
            try scene([linked(Self.text(Self.closed), id), linked(Self.slime(), id)]).scene())
    }

    func testTextOutsideItsPathOrWithAnotherPathIsRejected() throws {
        let id = UUID()
        for arrangement in WSSTextLayer.Arrangement.allCases where arrangement != .path {
            // The kept path of another arrangement is no path to share.
            XCTAssertNil(Self.text(Self.open, arrangement).content.linkableGeometry)
            XCTAssertNil(Self.text(Self.open, arrangement).content.storedPath)
            let model = try scene([
                linked(Self.notes(), id), linked(Self.text(Self.open, arrangement), id),
            ])
            rejects(model, "path link member without path")
        }
        var other = Self.open
        other.anchors[1].position.x += 0.000001
        rejects(
            try scene([linked(Self.notes(), id), linked(Self.text(other), id)]),
            "path link geometry differs")
        let moved = Document.Region(
            x: Self.region.x + 1, y: Self.region.y, width: Self.region.width,
            height: Self.region.height)
        rejects(
            try scene([linked(Self.text(), id), linked(Self.text(region: moved), id)]),
            "path link geometry differs")
        // Rejected also when read from a file.
        var object = try json(scene([linked(Self.notes(), id), linked(Self.text(), id)]))
        var layers = try XCTUnwrap(object["layers"] as? [[String: Any]])
        var motion = try XCTUnwrap(layers[1]["motion"] as? [String: Any])
        motion["arrangement"] = "block"
        layers[1]["motion"] = motion
        object["layers"] = layers
        XCTAssertThrowsError(
            try Document.decode(data: JSONSerialization.data(withJSONObject: object)).scene())
        // An unlinked text layer writes no link.
        XCTAssertNil(
            String(data: try scene([Self.text()]).encoded(), encoding: .utf8)?.range(
                of: "pathLink"))
    }

    func testSeveralIndependentGroups() throws {
        let a = UUID()
        let b = UUID()
        let c = UUID()
        let other = Document.Region(x: 10, y: 10, width: 300, height: 200)
        let decoded = try roundTrip(
            scene([
                linked(Self.notes(), a), linked(Self.notes(Self.closed, region: other), b),
                linked(Self.particles(), a), linked(Self.particles(Self.closed, region: other), b),
                linked(Self.slime(), c), linked(Self.particles(), c), Self.slime(),
            ]))
        XCTAssertEqual(decoded.layers.map(\.pathLink), [a, b, a, b, c, c, nil])
    }

    func testDirectionEnablementAndSettingsStayIndividual() throws {
        let id = UUID()
        var notesPath = Self.open
        notesPath.direction = .reverse
        notesPath.enabled = false
        var notes = WSSMusicNotesLayer(region: Self.region)
        notes.path = notesPath
        notes.notes.speed = 80
        notes.notes.color = .init(red: 1, green: 0.2, blue: 0.1)
        var perspective = WSSPathPerspective()
        perspective.enabled = true
        perspective.start = 150
        notes.perspective = perspective
        var depth = WSSMusicNotesDepth(target: UUID())
        depth.changes = [.init(position: 40, side: .behind)]
        notes.depth = depth
        var particles = WSSParticlesLayer()
        particles.source = .bezier(region: Self.region, path: Self.open)
        particles.motion.kind = .path
        particles.motion.speed = 12
        particles.appearance.size = 9
        var slimePath = Self.open
        slimePath.direction = .reverse
        var slime = WSSSlimeLayer(transform: .init(center: [100, 80], size: [32, 32]))
        slime.configuration.mode = .surfaceFlow
        slime.configuration.flowSpeed = 90
        slime.flowRegion = Self.region
        slime.path = slimePath
        let decoded = try roundTrip(
            scene([
                linked(Layer(content: .musicNotes(notes)), id),
                linked(Layer(content: .particles(particles)), id),
                linked(Layer(content: .slime(slime)), id),
            ]))
        guard case .musicNotes(let n) = decoded.layers[0].content,
            case .particles(let p) = decoded.layers[1].content,
            case .slime(let s) = decoded.layers[2].content
        else { return XCTFail("layer types") }
        XCTAssertEqual(n, notes)
        XCTAssertEqual(p, particles)
        XCTAssertEqual(s, slime)
        XCTAssertEqual(n.path?.direction, .reverse)
        XCTAssertEqual(n.path?.enabled, false)
        XCTAssertEqual(p.path?.direction, .forward)
        XCTAssertEqual(s.path?.direction, .reverse)
    }

    func testHiddenAndInactiveMembersAreValidAndStillChecked() throws {
        let id = UUID()
        var hidden = Self.particles()
        if case .particles(var layer) = hidden.content {
            layer.visible = false
            hidden.content = .particles(layer)
        }
        var linear = Self.open
        linear.enabled = false
        let members = [
            linked(Self.notes(linear), id), linked(Self.slime(Self.open, flows: false), id),
            linked(hidden, id),
        ]
        try roundTrip(scene(members))
        // A hidden member with other geometry still breaks the group.
        var moved = Self.particles(region: .init(x: 0, y: 0, width: 400.7, height: 240.3))
        if case .particles(var layer) = moved.content {
            layer.visible = false
            moved.content = .particles(layer)
        }
        rejects(try scene(members + [linked(moved, id)]), "path link geometry differs")
    }

    func testSingleMemberIsValid() throws {
        for layer in [Self.notes(), Self.particles(), Self.slime()] {
            try roundTrip(scene([linked(layer, UUID())]))
        }
    }

    // MARK: Rejections

    func testInvalidNullAndMistypedIdentifiersAreRejected() throws {
        let document = try scene([linked(Self.notes(), UUID()), linked(Self.particles(), UUID())])
        let original = try json(document)
        for value: Any in [
            NSNull(), "not-a-uuid", "", 7, true, ["id": UUID().uuidString],
            UUID().uuidString + "0",
        ] {
            var object = original
            var layers = try XCTUnwrap(object["layers"] as? [[String: Any]])
            layers[0]["pathLink"] = value
            object["layers"] = layers
            rejectsJSON(object)
        }
    }

    func testUnsupportedLayerTypesAreRejected() throws {
        // The decoder only lists the key for path layer types.
        var object = try json(try Self.unlinkedScene())
        let image: [String: Any] = [
            "type": "image", "image": "assets/base.png",
            "transform": ["center": [32, 32], "size": [64, 64]], "pathLink": UUID().uuidString,
        ]
        let fog: [String: Any] = [
            "type": "fog",
            "fog": try JSONSerialization.jsonObject(
                with: JSONEncoder().encode(WSSFogConfiguration.defaults)),
            "pathLink": UUID().uuidString,
        ]
        for layer in [image, fog] {
            var layers = try XCTUnwrap(object["layers"] as? [[String: Any]])
            layers.append(layer)
            object["layers"] = layers
            rejectsJSON(object)
            layers.removeLast()
            object["layers"] = layers
        }
        // The model check covers content written without the decoder.
        var fogLayer = Layer(content: .fog(WSSFogLayer(fog: .defaults)))
        fogLayer.pathLink = UUID()
        rejects(try scene([Self.notes(), fogLayer]), "path link on unsupported layer type")
    }

    func testMembersWithoutSuitablePathDataAreRejected() throws {
        let id = UUID()
        rejects(try scene([linked(Self.notes(nil), id)]), "path link member without path")
        rejects(
            try scene([linked(Self.slime(nil, region: nil, flows: false), id)]),
            "path link member without path")
        rejects(
            try scene([linked(Self.slime(nil, region: Self.region, flows: false), id)]),
            "path link member without path")
        let sources: [WSSParticlesLayer.Source] = [
            .scene, .rectangle(Self.region), .point(center: [100, 100], radius: 20),
            .line(start: [10, 10], end: [300, 200], reverse: false),
        ]
        for source in sources {
            var layer = WSSParticlesLayer()
            layer.source = source
            if case .line = source { layer.motion.kind = .path }
            rejects(
                try scene([linked(Self.notes(), id), linked(Layer(content: .particles(layer)), id)]
                ),
                "path link member without path")
        }
    }

    func testDifferentGeometriesAreRejected() throws {
        let id = UUID()
        var anchor = Self.open
        anchor.anchors[1].position.x += 0.000001
        var grip = Self.open
        grip.anchors[0].outgoing.y = 0.8
        var incoming = Self.open
        incoming.anchors[2].incoming.x = 0.6
        var count = Self.open
        count.anchors.removeLast()
        var order = Self.open
        order.anchors.reverse()
        let r = Self.region
        let regions: [Document.Region] = [
            .init(x: r.x + 1, y: r.y, width: r.width, height: r.height),
            .init(x: r.x, y: r.y + 0.5, width: r.width, height: r.height),
            .init(x: r.x, y: r.y, width: r.width + 1, height: r.height),
            .init(x: r.x, y: r.y, width: r.width, height: r.height - 1),
        ]
        for path in [anchor, grip, incoming, count, order] {
            rejects(
                try scene([linked(Self.notes(), id), linked(Self.particles(path), id)]),
                "path link geometry differs")
        }
        for region in regions {
            rejects(
                try scene([linked(Self.notes(), id), linked(Self.slime(region: region), id)]),
                "path link geometry differs")
        }
        // Open against closed with the same anchors.
        var closedOpen = Self.open
        closedOpen.closed = true
        rejects(
            try scene([linked(Self.notes(), id), linked(Self.particles(closedOpen), id)]),
            "path link geometry differs")
        // Rejected also when read from a file.
        var object = try json(
            try scene([linked(Self.notes(), id), linked(Self.particles(), id)]))
        var layers = try XCTUnwrap(object["layers"] as? [[String: Any]])
        var source = try XCTUnwrap(layers[1]["source"] as? [String: Any])
        var region = try XCTUnwrap(source["region"] as? [String: Any])
        region["x"] = 0
        source["region"] = region
        layers[1]["source"] = source
        object["layers"] = layers
        rejectsJSON(object)
    }

    func testClosedPathsInGroupsWithSlimeAreRejected() throws {
        let id = UUID()
        for closed in [Self.notes(Self.closed), Self.particles(Self.closed)] {
            rejects(
                try scene([linked(closed, id), linked(Self.slime(), id)]),
                "path link closed path with slime")
            rejects(
                try scene([linked(Self.slime(), id), linked(closed, id)]),
                "path link closed path with slime")
        }
    }

    func testExistingEffectRulesStillApplyToMembers() throws {
        let id = UUID()
        // A closed Slime path is invalid on its own, linked or not.
        var slime = WSSSlimeLayer(transform: .init(center: [100, 80], size: [32, 32]))
        slime.configuration.mode = .surfaceFlow
        slime.flowRegion = Self.region
        slime.path = Self.closed
        XCTAssertThrowsError(
            try scene([
                linked(Layer(content: .slime(slime)), id), linked(Self.notes(Self.closed), id),
            ])
            .scene())
        // A disabled Bézier source is invalid for Particles.
        var disabled = Self.open
        disabled.enabled = false
        XCTAssertThrowsError(
            try scene([linked(Self.notes(), id), linked(Self.particles(disabled), id)]).scene())
        // An out-of-range movement rectangle fails the shared path check of every member.
        let huge = Document.Region(x: 0, y: 0, width: 9000, height: 100)
        XCTAssertThrowsError(
            try scene([
                linked(Self.notes(region: huge), id), linked(Self.particles(region: huge), id),
            ])
            .scene())
    }

    func testPreviousScenesValidateUnchanged() throws {
        let document = try Self.unlinkedScene()
        XCTAssertNoThrow(try document.scene())
        // Unlinked layers with different geometry need no relation at all.
        var other = Self.open
        other.anchors[0].position = [0.2, 0.2]
        other.anchors[0].incoming = [0.2, 0.2]
        XCTAssertNoThrow(
            try scene([
                Self.notes(), Self.particles(other),
                Self.slime(
                    Self.open, region: .init(x: 1, y: 2, width: 50, height: 60), flows: false),
            ]).scene())
    }
}
