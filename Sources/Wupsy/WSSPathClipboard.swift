import AppKit
import simd

extension CodingUserInfoKey {
    fileprivate static let pathVersion = CodingUserInfoKey(rawValue: "pathVersion")!
}

/// A path shape as text on the clipboard: the curve and the proportions of its
/// movement rectangle, nothing else of the effect. The format is versioned on its
/// own and documented in docs/formats/WSS-PATH-CLIPBOARD.md. Pasted text is
/// untrusted and passes the same checks as a scene.
struct WSSPathClipboard: Equatable {
    static let type = "wupsy.path"
    static let positionedType = NSPasteboard.PasteboardType("com.wirdschonsoftware.wupsy.path-v2")
    var perspective: WSSPathPerspective?
    var depth: WSSMusicNotesDepth?
    var originalRegion: WSSSceneDocumentV1.Region?
    var canvas: WSSSceneDocumentV1.Canvas?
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
        var origin: SIMD2<Double>?
        var width: Double
        var height: Double

        enum CodingKeys: String, CodingKey, CaseIterable { case x, y, width, height }

        init(from decoder: Decoder) throws {
            let positioned = decoder.userInfo[.pathVersion] as? Int == 2
            try decoder.fields(positioned ? ["x", "y", "width", "height"] : ["width", "height"])
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if positioned {
                origin = try SIMD2(
                    c.decode(Double.self, forKey: .x), c.decode(Double.self, forKey: .y))
            }
            width = try c.decode(Double.self, forKey: .width)
            height = try c.decode(Double.self, forKey: .height)
        }
    }

    private struct Body: Decodable {
        var canvas: WSSSceneDocumentV1.Canvas?
        var perspective: WSSPathPerspective?
        var depth: WSSMusicNotesDepth?
        var frame: Size
        var closed: Bool
        var direction: WSSMusicNotesPath.Direction
        var anchors: [WSSMusicNotesPath.Anchor]

        enum CodingKeys: String, CodingKey, CaseIterable {
            case type, version, frame, closed, direction, anchors, canvas, perspective, depth
        }

        init(from decoder: Decoder) throws {
            let positioned = decoder.userInfo[.pathVersion] as? Int == 2
            try decoder.fields(
                CodingKeys.allCases.filter {
                    positioned || ![.canvas, .perspective, .depth].contains($0)
                }.map(\.rawValue))
            let c = try decoder.container(keyedBy: CodingKeys.self)
            perspective = try c.decodeIfPresent(WSSPathPerspective.self, forKey: .perspective)
            depth = try c.decodeIfPresent(WSSMusicNotesDepth.self, forKey: .depth)
            if c.contains(.canvas) {
                canvas = try c.decode(WSSSceneDocumentV1.Canvas.self, forKey: .canvas)
            }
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
        guard let version = header.version, version == 1 || version == 2 else {
            throw WSSPathClipboardError.version
        }

        let body: Body
        do {
            let decoder = JSONDecoder()
            decoder.userInfo[.pathVersion] = version
            body = try decoder.decode(Body.self, from: data)
        } catch let error as DecodingError {
            throw WSSPathClipboardError.field(Self.name(of: error))
        } catch WSSDocumentError.unknownFields(let fields, _) {
            throw WSSPathClipboardError.unknownField(fields.joined(separator: ", "))
        } catch WSSSceneError.invalid(let detail) {
            throw WSSPathClipboardError.field(detail)
        } catch WSSDocumentError.invalid(let detail) {
            throw WSSPathClipboardError.field(detail)
        }

        perspective = body.perspective
        depth = body.depth
        frame = SIMD2(body.frame.width, body.frame.height)
        let origin = body.frame.origin ?? .zero
        if version == 2 {
            guard abs(origin.x) <= 1_000_000, abs(origin.y) <= 1_000_000,
                (1...8192).contains(frame.x), (1...8192).contains(frame.y),
                frame.x * frame.y <= 33_554_432,
                [origin.x, origin.y].allSatisfy({ $0 == 0 || Float($0) != 0 })
            else { throw WSSPathClipboardError.frame }
            if let size = body.canvas {
                guard size.width > 0, size.height > 0 else {
                    throw WSSPathClipboardError.field("canvas")
                }
                canvas = size
            }
        }
        let region = WSSSceneDocumentV1.Region(
            x: Float(origin.x), y: Float(origin.y), width: Float(frame.x), height: Float(frame.y))
        guard (try? WSSMusicNotesLayer.validateRegion(region)) != nil else {
            throw WSSPathClipboardError.frame
        }
        if version == 2 { originalRegion = region }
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
            if detail.hasSuffix(" region") { throw WSSPathClipboardError.frame }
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
        let origin = originalRegion.map { "\"x\": \(Double($0.x)), \"y\": \(Double($0.y)), " } ?? ""
        func field<T: Encodable>(_ key: String, _ value: T?) -> String {
            guard originalRegion != nil, let value, let data = try? JSONEncoder().encode(value)
            else { return "" }
            return "\"\(key)\": \(String(decoding: data, as: UTF8.self)), "
        }
        let extras = field("perspective", perspective) + field("depth", depth)
        let hint =
            canvas.map { "\"canvas\": {\"width\": \($0.width), \"height\": \($0.height)}, " } ?? ""
        return """
            {
              "type": "\(Self.type)",
              "version": \(originalRegion == nil ? 1 : 2),
              \(extras)\(hint)"frame": {\(origin)"width": \(number(frame.x)), "height": \(number(frame.y))},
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
    case changed, image
    case missingOrigin
    case field(String)
    case unknownField(String)

    func localized(language: String? = nil) -> String {
        func text(_ key: String) -> String {
            WSSPathClipboardText.text("error." + key, language: language)
        }
        switch self {
        case .changed: return text("changed")
        case .image: return text("image")
        case .missingOrigin: return text("missingOrigin")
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
        var value = WSSPathClipboard(frame: size, path: path)
        let item = NSPasteboardItem()
        item.setString(value.text, forType: .string)
        value.originalRegion = layer.region
        value.canvas = state.workingModel.canvas
        value.perspective = layer.perspective
        value.depth = layer.depth
        if case .musicNotes = layer.content, value.depth?.includesStaff == nil {
            value.depth?.includesStaff = false
        }
        item.setData(Data(value.text.utf8), forType: WSSPathClipboard.positionedType)
        pathPasteboard.clearContents()
        pathCopyOrigin = nil
        if pathPasteboard.writeObjects([item]), let route = value.depth,
            let option = depthTargetOptions.first(where: {
                $0.depthID == route.target && $0.visible
            }),
            let asset = pathImageAsset(option.id)
        {
            pathCopyOrigin = WSSPathCopyOrigin(
                board: pathPasteboard, count: pathPasteboard.changeCount,
                session: state.sessionID, wallpaper: project.handle.wallpaper.id, image: option.id,
                asset: asset, value: value
            )
        }
    }

    /// Keep the public text path independent of the additional positioned representation.
    func readPath(original: Bool) throws -> WSSPathClipboard {
        if original, let item = pathPasteboard.pasteboardItems?.first,
            item.types.contains(WSSPathClipboard.positionedType)
        {
            guard let data = item.data(forType: WSSPathClipboard.positionedType) else {
                throw WSSPathClipboardError.empty
            }
            guard data.count <= WSSPathClipboard.maximumBytes else {
                throw WSSPathClipboardError.tooLarge
            }
            guard
                let text = String(data: data, encoding: .utf8)
            else { throw WSSPathClipboardError.notJSON }
            return try WSSPathClipboard(text: text)
        }
        guard let text = pathPasteboard.string(forType: .string), !text.isEmpty else {
            throw WSSPathClipboardError.empty
        }
        return try WSSPathClipboard(text: text)
    }

    func pastePath(
        _ id: WSSLayerID, original: Bool = false,
        settings: WSSPathPasteSettings? = nil,
        confirm: ([String]) -> Bool = { _ in false }
    ) throws {
        guard canPastePath(id), finishEditing(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            let layer = pathLayer(id)
        else { return }
        let pasted = try settings?.value ?? readPath(original: original)
        try settings?.check(self, id)

        if original || settings != nil, case .musicNotes(let notes) = layer.content,
            notes.placementMode == .freeSingle
        {
            throw WSSPathClipboardError.field("placement")
        }
        guard layer.allowsClosedPath || !pasted.path.closed else {
            throw WSSPathClipboardError.closed
        }
        let region: WSSSceneDocumentV1.Region
        let path: WSSMusicNotesPath
        if original {
            guard let source = pasted.originalRegion else {
                throw WSSPathClipboardError.missingOrigin
            }
            region = source
            path = pasted.path
        } else {
            region = layer.region
            path = pasted.placed(in: SIMD2(Double(region.width), Double(region.height)))
        }
        try WSSPathClipboard.check(path, in: region)

        finishMusicNotesPathGesture()
        endCanvasTransform()
        let before = state.workingModel
        var model = before
        model.layers[index].content = try model.layers[index].content.replacingPath(
            path, region: region, stretched: false)
        if let settings {
            try settings.apply(to: &model, index: index, document: self)
        }
        // A linked layer: the pasted shape becomes the geometry of its whole path group,
        // checked as one candidate. Settings and direction stay with this layer.
        if model.layers[index].pathLink != nil {
            var base = model
            base.layers[index].content = before.layers[index].content
            if let linked = try linkedPathModel(
                at: index, content: model.layers[index].content, context: .change, base: base)
            {
                model = linked
            }
        }
        if original {
            let warnings = pasted.warnings(in: model.canvas)
            if !warnings.isEmpty {
                _ = try model.explainingLimits { try model.scene() }
                guard confirm(warnings), canPastePath(id), state.workingModel == before,
                    identity.layers[index].id == id
                else { return }
            }
        }
        try settings?.check(self, id)
        try mutate(
            model,
            name: WSSPathClipboardText.text(
                settings != nil ? "settings" : original ? "original" : "pasteUndo"))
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

extension WSSPathClipboard {
    func warnings(in target: WSSSceneDocumentV1.Canvas) -> [String] {
        guard let region = originalRegion else { return [] }
        var messages: [String] = []
        if let canvas, canvas != target { messages.append("resolution") }
        let bounds = CGRect(x: 0, y: 0, width: target.width, height: target.height)
        let curve = CGMutablePath()
        func point(_ p: SIMD2<Double>) -> CGPoint {
            CGPoint(
                x: Double(region.x) + p.x * Double(region.width),
                y: Double(region.y) + p.y * Double(region.height))
        }
        let anchors = path.anchors
        curve.move(to: point(anchors[0].position))
        for i in 0..<(path.closed ? anchors.count : anchors.count - 1) {
            let next = anchors[(i + 1) % anchors.count]
            curve.addCurve(
                to: point(next.position), control1: point(anchors[i].outgoing),
                control2: point(next.incoming))
        }
        let box = curve.boundingBoxOfPath
        if box.minX < 0 || box.minY < 0 || box.maxX > bounds.maxX || box.maxY > bounds.maxY {
            // Intersections with the four edges, including curves with both endpoints outside.
            let boundary = CGPath(rect: bounds, transform: nil)
            let first = point(anchors[0].position)
            let enters = bounds.contains(first) || !curve.lineIntersection(boundary).isEmpty
            messages.append(enters ? "partial" : "outside")
        }
        return messages
    }
}
