import AppKit
import simd

/// A path shape as text on the clipboard: the curve and the proportions of its
/// movement rectangle, nothing else of the effect. The format is versioned on its
/// own and documented in docs/formats/WSS-PATH-CLIPBOARD.md. Pasted text is
/// untrusted and passes the same checks as a scene.
struct WSSPathClipboard: Equatable {
    static let type = "wupsy.path"
    static let version = 1
    /// Far more than the 16 anchors of the largest path need.
    static let maximumBytes = 64 * 1024

    /// Width and height of the movement rectangle in scene pixels.
    var frame: SIMD2<Double>
    /// Anchors and grips are fractions of the frame, from its bottom left corner.
    var path: WSSMusicNotesPath

    init(frame: SIMD2<Double>, path: WSSMusicNotesPath) {
        self.frame = frame
        self.path = path
    }

    private struct Header: Decodable {
        var type: String?
        var version: Int?
    }

    private struct Size: Decodable {
        var width: Double
        var height: Double

        enum CodingKeys: String, CodingKey, CaseIterable { case width, height }

        init(from decoder: Decoder) throws {
            try decoder.fields(CodingKeys.allCases.map(\.rawValue))
            let c = try decoder.container(keyedBy: CodingKeys.self)
            width = try c.decode(Double.self, forKey: .width)
            height = try c.decode(Double.self, forKey: .height)
        }
    }

    private struct Body: Decodable {
        var frame: Size
        var closed: Bool
        var direction: WSSMusicNotesPath.Direction
        var anchors: [WSSMusicNotesPath.Anchor]

        enum CodingKeys: String, CodingKey, CaseIterable {
            case type, version, frame, closed, direction, anchors
        }

        init(from decoder: Decoder) throws {
            try decoder.fields(CodingKeys.allCases.map(\.rawValue))
            let c = try decoder.container(keyedBy: CodingKeys.self)
            frame = try c.decode(Size.self, forKey: .frame)
            closed = try c.decode(Bool.self, forKey: .closed)
            direction = try c.decode(WSSMusicNotesPath.Direction.self, forKey: .direction)
            anchors = try c.decode([WSSMusicNotesPath.Anchor].self, forKey: .anchors)
        }
    }

    init(text: String) throws {
        guard text.utf8.count <= Self.maximumBytes else { throw WSSPathClipboardError.tooLarge }
        let data = Data(text.utf8)
        guard
            let object = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
        else { throw WSSPathClipboardError.notJSON }
        guard object is [String: Any],
            let header = try? JSONDecoder().decode(Header.self, from: data),
            header.type == Self.type
        else { throw WSSPathClipboardError.notPathData }
        guard header.version == Self.version else { throw WSSPathClipboardError.version }

        let body: Body
        do {
            body = try JSONDecoder().decode(Body.self, from: data)
        } catch let error as DecodingError {
            throw WSSPathClipboardError.field(Self.name(of: error))
        } catch WSSDocumentError.unknownFields(let fields, _) {
            throw WSSPathClipboardError.unknownField(fields.joined(separator: ", "))
        } catch WSSDocumentError.invalid(let detail) {
            throw WSSPathClipboardError.field(detail)
        }

        frame = SIMD2(body.frame.width, body.frame.height)
        let region = WSSSceneDocumentV1.Region(
            x: 0, y: 0, width: Float(frame.x), height: Float(frame.y))
        guard (try? WSSMusicNotesLayer.validateRegion(region)) != nil else {
            throw WSSPathClipboardError.frame
        }
        let count = body.anchors.count
        guard
            (WSSMusicNotesPath.minimumAnchors...WSSMusicNotesPath.maximumAnchors).contains(count)
        else { throw WSSPathClipboardError.anchorCount }
        for anchor in body.anchors {
            for point in [anchor.position, anchor.incoming, anchor.outgoing] {
                guard (0...1).contains(point.x), (0...1).contains(point.y) else {
                    throw WSSPathClipboardError.coordinates
                }
            }
        }
        path = .init(
            enabled: true, closed: body.closed, direction: body.direction, anchors: body.anchors)
        try Self.check(path, in: region)
    }

    /// The geometry checks of the model, with messages for pasted data.
    static func check(_ path: WSSMusicNotesPath, in region: WSSSceneDocumentV1.Region) throws {
        do {
            _ = try path.prepare(in: region)
        } catch WSSSceneError.invalid(let detail) {
            if detail.hasSuffix("anchors too close") { throw WSSPathClipboardError.tooClose }
            if detail.hasSuffix("sampling budget") || detail.contains(" subdivision ") {
                throw WSSPathClipboardError.tooComplex
            }
            throw WSSSceneError.invalid(detail)
        }
    }

    /// The field a decoding error is about, such as `anchors[1].incoming`.
    private static func name(of error: DecodingError) -> String {
        var keys: [CodingKey]
        switch error {
        case .keyNotFound(let key, let context): keys = context.codingPath + [key]
        case .typeMismatch(_, let context), .valueNotFound(_, let context),
            .dataCorrupted(let context):
            keys = context.codingPath
        @unknown default: keys = []
        }
        return keys.reduce("") { name, key in
            if let index = key.intValue { return name + "[\(index)]" }
            return name.isEmpty ? key.stringValue : name + "." + key.stringValue
        }
    }

    /// The text for the clipboard: one anchor per line, so it stays readable.
    var text: String {
        func number(_ value: Double) -> String {
            value == value.rounded() && abs(value) < 1e9 ? String(Int(value)) : String(value)
        }
        func point(_ value: SIMD2<Double>) -> String {
            "[\(number(value.x)), \(number(value.y))]"
        }
        let anchors = path.anchors.map {
            "    {\"position\": \(point($0.position)), \"incoming\": \(point($0.incoming)), "
                + "\"outgoing\": \(point($0.outgoing))}"
        }.joined(separator: ",\n")
        return """
            {
              "type": "\(Self.type)",
              "version": \(Self.version),
              "frame": {"width": \(number(frame.x)), "height": \(number(frame.y))},
              "closed": \(path.closed),
              "direction": "\(path.direction.rawValue)",
              "anchors": [
            \(anchors)
              ]
            }

            """
    }

    /// The curve inside a movement rectangle of the given size: as large as fits
    /// without distorting it, and centered. A rectangle of the same proportions
    /// takes the stored fractions unchanged.
    func placed(in size: SIMD2<Double>) -> WSSMusicNotesPath {
        let fit = min(size.x / frame.x, size.y / frame.y)
        var share = frame * fit / size
        for axis in 0..<2 where abs(share[axis] - 1) < 1e-6 { share[axis] = 1 }
        let offset = (SIMD2<Double>(1, 1) - share) / 2
        func place(_ point: SIMD2<Double>) -> SIMD2<Double> {
            // Only removes rounding noise; the result lies inside by construction.
            simd_clamp(offset + point * share, SIMD2(0, 0), SIMD2(1, 1))
        }
        var result = path
        result.anchors = path.anchors.map {
            .init(
                position: place($0.position), incoming: place($0.incoming),
                outgoing: place($0.outgoing))
        }
        return result
    }
}

enum WSSPathClipboardError: Error, Equatable {
    case empty, tooLarge, notJSON, notPathData, version, frame, anchorCount, coordinates
    case tooClose, tooComplex, closed
    case field(String)
    case unknownField(String)

    func localized(language: String? = nil) -> String {
        func text(_ key: String) -> String {
            WSSPathClipboardText.text("error." + key, language: language)
        }
        switch self {
        case .empty: return text("empty")
        case .tooLarge: return text("tooLarge")
        case .notJSON: return text("notJSON")
        case .notPathData: return text("notPathData")
        case .version: return text("version")
        case .frame: return text("frame")
        case .anchorCount: return text("anchorCount")
        case .coordinates: return text("coordinates")
        case .tooClose: return text("tooClose")
        case .tooComplex: return text("tooComplex")
        case .closed: return text("closed")
        case .field(let name): return String(format: text("field"), name)
        case .unknownField(let name): return String(format: text("unknownField"), name)
        }
    }
}

extension WSSEditorDocument {
    func canCopyPath(_ id: WSSLayerID) -> Bool {
        pathDrawing == nil && pathLayer(id)?.usesActivePath == true && pathLayer(id)?.path != nil
    }

    func canPastePath(_ id: WSSLayerID) -> Bool {
        permitsStructureEditing && pathDrawing == nil && pathLayer(id) != nil
    }

    /// Writes the path shape to the clipboard. The document stays untouched.
    func copyPath(_ id: WSSLayerID) {
        guard canCopyPath(id), let layer = pathLayer(id), let path = layer.path else { return }
        let size = SIMD2(Double(layer.region.width), Double(layer.region.height))
        pathPasteboard.clearContents()
        pathPasteboard.setString(
            WSSPathClipboard(frame: size, path: path).text, forType: .string)
    }

    /// Replaces the curve of the layer with the one on the clipboard, inside the
    /// layer's own movement rectangle, as one Undo step. Like a path template it
    /// changes no other setting. Anything invalid changes nothing.
    func pastePath(_ id: WSSLayerID) throws {
        guard canPastePath(id), finishEditing(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            let layer = pathLayer(id)
        else { return }
        guard let text = pathPasteboard.string(forType: .string), !text.isEmpty else {
            throw WSSPathClipboardError.empty
        }
        let pasted = try WSSPathClipboard(text: text)
        guard layer.allowsClosedPath || !pasted.path.closed else {
            throw WSSPathClipboardError.closed
        }
        let region = layer.region
        let path = pasted.placed(in: SIMD2(Double(region.width), Double(region.height)))
        try WSSPathClipboard.check(path, in: region)

        finishMusicNotesPathGesture()
        endCanvasTransform()
        var model = state.workingModel
        model.layers[index].content = try model.layers[index].content.replacingPath(
            path, region: region, stretched: false)
        try mutate(model, name: WSSPathClipboardText.text("pasteUndo"))
        if musicNotesPathEditLayer == id { musicNotesPathAnchor = nil }
    }

    /// The Paste Path button.
    func pastePathShowingRefusal(_ id: WSSLayerID) {
        showingRefusal(WSSPathClipboardText.text("refused")) { try pastePath(id) }
    }
}

enum WSSPathClipboardText {
    static func text(_ key: String, language: String? = nil) -> String {
        let full = "editor.path.clipboard." + key
        if let language { return Localization.string(key: full, language: language) }
        return Localization.string(key: full)
    }
}
