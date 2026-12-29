import CoreText
import Foundation
import Metal

/// A text set and computed for drawing. Color, light, material, movement, and sizes with the
/// same field resolution share it.
final class WSSTextPrepared: @unchecked Sendable {
    struct Key: Hashable {
        /// 0 where nothing is drawn.
        fileprivate(set) var device: UInt64
        let string: String
        let font: WSSTextLayer.Font
        let alignment: WSSTextLayer.Alignment
        let lineSpacing, tracking: Double
        let ligatures: Bool
        /// Each character on its own.
        let single: Bool
        let grouping: WSSTextSetting.Grouping
        let fonts: Int

        init(_ layer: WSSTextLayer, device: MTLDevice?) {
            let text = layer.text
            let arrangement = layer.motion.arrangement
            self.device = device?.registryID ?? 0
            single = arrangement == .characters
            // Values without an effect here do not separate equal texts.
            let line = single || arrangement == .path
            string =
                arrangement == .path
                ? text.string.replacingOccurrences(of: "\n", with: " ") : text.string
            font = text.font
            alignment = line ? .left : text.alignment
            lineSpacing = line ? 1 : text.lineSpacing
            tracking = single ? 0 : text.tracking
            ligatures = text.ligatures
            grouping =
                single
                ? .everything
                : arrangement == .path && layer.motion.letters == .rigid ? .glyphs : .touching
            fonts = WSSTextFont.generation
        }
    }

    let key: Key
    let texels: Int
    /// The text, or each of its characters.
    let settings: [WSSTextSetting]
    /// In the order of the blocks of each setting.
    let fields: [[WSSTextField]]
    let strokes: WSSTextStrokes.Value
    let report: WSSTextSetting.Report

    /// All different fields.
    var uniqueFields: [WSSTextField] {
        var seen = Set<ObjectIdentifier>()
        return fields.joined().filter { seen.insert(ObjectIdentifier($0)).inserted }
    }

    /// The fields are drawn coarser than their size needs, because the scene has too many.
    let isReduced: Bool

    private init(
        _ key: Key, texels: Int, isReduced: Bool, strokes: WSSTextStrokes.Value,
        device: MTLDevice
    ) throws {
        self.key = key
        self.texels = texels
        self.isReduced = isReduced
        self.strokes = strokes
        let set = WSSTextSet.of(key)
        settings = set.settings
        report = set.report
        let all = try WSSTextFields.prepare(
            set.settings.flatMap(\.blocks), texels: texels, device: device)
        var next = 0
        fields = set.settings.map { setting in
            defer { next += setting.blocks.count }
            return Array(all[next..<(next + setting.blocks.count)])
        }
    }

    // MARK: Living texts

    private struct Entry: Hashable {
        let key: Key
        let texels: Int
        let isReduced: Bool
    }
    private struct Weak {
        weak var value: WSSTextPrepared?
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var live: [Entry: Weak] = [:]

    /// The largest font size on a large display, which enlarges a small canvas.
    static func shownSize(_ layer: WSSTextLayer, canvasHeight: Int) -> Float {
        let size = layer.text.size * max(1, 2160 / Float(max(1, canvasHeight)))
        guard let factors = layer.activePerspective?.factors else { return size }
        return size * max(factors.x, factors.y)
    }

    /// Texels per font size. The strokes and the edge matter more than the drawn size: thin
    /// strokes and profiles with sharp steps need the fine field.
    static func texels(_ layer: WSSTextLayer, canvasHeight: Int, thin: Float) -> Int {
        let size = shownSize(layer, canvasHeight: canvasHeight)
        let profile = layer.fieldProfile
        let strong = profile == .round && thin >= 0.045 && size <= 512
        let small = profile != .rim && thin >= 0.02 && size <= 128
        return strong || small ? 256 : 512
    }

    /// The texts if all are ready, without computing a field. Finer ones also serve while they
    /// fit into the budget.
    static func ready(_ layers: [WSSTextLayer], canvasHeight: Int, device: MTLDevice)
        -> [WSSTextPrepared]?
    {
        let keys = layers.map { Key($0, device: device) }
        guard
            let demand = try? WSSTextDemand(
                layers, keys, canvasHeight: canvasHeight, device: device, measures: false)
        else { return nil }
        func find(finer: Bool) -> [WSSTextPrepared]? {
            var result: [WSSTextPrepared] = []
            for (key, needed) in zip(keys, demand.texels) {
                let sizes = finer && needed < 512 ? [needed, 512] : [needed]
                guard
                    let text = sizes.lazy.compactMap({
                        live[Entry(key: key, texels: $0, isReduced: demand.isReduced)]?.value
                    }).first
                else { return nil }
                result.append(text)
            }
            return result
        }
        return lock.withLock {
            if !demand.isReduced, let texts = find(finer: true),
                WSSStaticResources.textFieldBytes(texts) <= WSSTextDemand.budget
            {
                return texts
            }
            return find(finer: false)
        }
    }

    /// Sets and computes what is missing. Never on the main thread.
    static func prepare(_ layers: [WSSTextLayer], canvasHeight: Int, device: MTLDevice) throws
        -> [WSSTextPrepared]
    {
        if let ready = ready(layers, canvasHeight: canvasHeight, device: device) { return ready }
        let keys = layers.map { Key($0, device: device) }
        let demand = try WSSTextDemand(
            layers, keys, canvasHeight: canvasHeight, device: device, measures: true)
        return try zip(keys, demand.texels).map { key, texels in
            try Task.checkCancellation()
            let entry = Entry(key: key, texels: texels, isReduced: demand.isReduced)
            if let ready = lock.withLock({ live[entry]?.value }) { return ready }
            let made = try WSSTextPrepared(
                key, texels: texels, isReduced: demand.isReduced,
                strokes: WSSTextStrokes.measure(key, device: device), device: device)
            lock.withLock {
                live = live.filter { $0.value.value != nil }
                live[entry] = Weak(value: made)
            }
            return made
        }
    }

    /// The texts of a scene by layer index.
    static func prepare(scene: WSSScene, device: MTLDevice) throws -> [Int: WSSTextPrepared] {
        let texts = scene.textLayers
        let prepared = try prepare(
            texts.map(\.layer), canvasHeight: scene.height, device: device)
        return Dictionary(uniqueKeysWithValues: zip(texts.map(\.index), prepared))
    }

    static func ready(scene: WSSScene, device: MTLDevice) -> [Int: WSSTextPrepared]? {
        let texts = scene.textLayers
        return ready(texts.map(\.layer), canvasHeight: scene.height, device: device).map {
            Dictionary(uniqueKeysWithValues: zip(texts.map(\.index), $0))
        }
    }
}

extension WSSScene {
    fileprivate var textLayers: [(index: Int, layer: WSSTextLayer)] {
        layers.enumerated().compactMap { index, node in
            if case .text(let layer) = node { (index, layer) } else { nil }
        }
    }
}

/// A text as Core Text sets it. The same text is set once for the editor, which asks for its
/// frame and its fields on every change, and for the drawing.
final class WSSTextSet: @unchecked Sendable {
    /// The text, or each of its characters.
    let settings: [WSSTextSetting]
    let report: WSSTextSetting.Report

    private init(_ key: WSSTextPrepared.Key) {
        let font = WSSTextFont.resolve(key.font)
        func set(_ string: String) -> WSSTextSetting {
            WSSTextSetting(
                string, font: font, tracking: key.tracking, ligatures: key.ligatures,
                lineSpacing: key.lineSpacing, alignment: key.alignment, grouping: key.grouping)
        }
        let all =
            key.single
            ? key.string.filter { !$0.isWhitespace }.map { set(String($0)) } : [set(key.string)]
        report = all.reduce(into: .init()) { $0.merge($1.report) }
        settings = all.filter { !$0.blocks.isEmpty }
    }

    private static let lock = NSLock()
    /// The latest last.
    nonisolated(unsafe) private static var latest: [(WSSTextPrepared.Key, WSSTextSet)] = []
    private static let kept = 32

    static func of(_ key: WSSTextPrepared.Key) -> WSSTextSet {
        var key = key
        key.device = 0
        let known = lock.withLock { () -> WSSTextSet? in
            guard let index = latest.lastIndex(where: { $0.0 == key }) else { return nil }
            let entry = latest.remove(at: index)
            latest.append(entry)
            return entry.1
        }
        if let known { return known }
        let made = WSSTextSet(key)
        lock.withLock {
            latest.append((key, made))
            if latest.count > kept { latest.removeFirst() }
        }
        return made
    }
}

/// The fields that the texts of a scene need, known before one is computed.
struct WSSTextDemand {
    /// For all text fields of a scene, next to the budget for images.
    static let budget = 128 * 1024 * 1024
    /// Upper bounds of the resolution that a scene over the budget goes through.
    private static let bounds = [384, 256, 192, 128, 96, 64, 48, 32, 24, 16]

    /// Texels per font size for each layer.
    let texels: [Int]
    /// Bytes at the full resolution.
    let bytes: Int
    var isReduced: Bool { bytes > Self.budget }

    /// - Parameter measures: Whether unknown strokes are measured, which computes a small field.
    fileprivate init(
        _ layers: [WSSTextLayer], _ keys: [WSSTextPrepared.Key], canvasHeight: Int,
        device: MTLDevice, measures: Bool
    ) throws {
        let full = try zip(layers, keys).map { layer, key in
            guard
                let strokes = try measures
                    ? WSSTextStrokes.measure(key, device: device) : WSSTextStrokes.ready(key)
            else { throw CancellationError() }
            return WSSTextPrepared.texels(layer, canvasHeight: canvasHeight, thin: strokes.thin)
        }
        let sets = keys.map(WSSTextSet.of)
        func bytes(_ texels: [Int]) -> Int {
            // Equal shapes share a field.
            var seen: [Int: Set<Data>] = [:]
            var sum = 0
            for (set, texels) in zip(sets, texels) {
                for block in set.settings.lazy.flatMap(\.blocks)
                where seen[texels, default: []].insert(block.contourID).inserted {
                    sum += WSSTextField.bytes(block, texels: texels, device: device)
                }
            }
            return sum
        }
        let needed = bytes(full)
        self.bytes = needed
        guard needed > Self.budget else {
            texels = full
            return
        }
        // Never refuses to open a scene whose font became larger, only draws it coarser.
        for bound in Self.bounds {
            let reduced = full.map { min($0, bound) }
            if bytes(reduced) <= Self.budget {
                texels = reduced
                return
            }
        }
        throw WSSSceneError.invalid("text field budget")
    }

    /// For a change in the editor. Measures the strokes of a new font.
    init(_ model: WSSSceneDocumentV1, device: MTLDevice) throws {
        let layers = model.textLayers
        try self.init(
            layers, layers.map { WSSTextPrepared.Key($0, device: device) },
            canvasHeight: model.canvas.height, device: device, measures: true)
    }
}

extension WSSTextLayer {
    fileprivate var fieldProfile: WSSTextRelief.Profile {
        relief.flatMap { $0.enabled ? $0.profile : nil } ?? .round
    }
}

extension WSSSceneDocumentV1 {
    /// Everything that decides which text fields a scene needs.
    private struct TextFieldInput: Hashable {
        let key: WSSTextPrepared.Key
        let size: Float
        let profile: WSSTextRelief.Profile
    }
    private var textFieldInputs: Set<TextFieldInput> {
        Set(
            textLayers.map {
                TextFieldInput(
                    key: .init($0, device: nil),
                    size: WSSTextPrepared.shownSize($0, canvasHeight: canvas.height),
                    profile: $0.fieldProfile)
            })
    }

    /// Refuses an edit whose texts need more fields than a scene may have. An edit that
    /// needs no more than before stays possible in a scene that is over the budget already.
    func checkTextFields(replacing previous: Self, device: MTLDevice) throws {
        let inputs = textFieldInputs
        guard !inputs.isEmpty, !inputs.isSubset(of: previous.textFieldInputs) else { return }
        let needed = try WSSTextDemand(self, device: device)
        guard needed.isReduced,
            try needed.bytes > WSSTextDemand(previous, device: device).bytes
        else { return }
        throw WSSEditorLimitError(limit: .textFields)
    }

    var textLayers: [WSSTextLayer] {
        layers.compactMap { if case .text(let layer) = $0.content { layer } else { nil } }
    }
}

/// Stroke widths of fonts, measured once on a few letters.
enum WSSTextStrokes {
    struct Value: Equatable {
        /// A tenth of the strokes is thinner.
        let thin: Float
        /// The usual width, which automatic edges follow.
        let stroke: Float
    }
    private struct Key: Hashable {
        let font: WSSTextLayer.Font
        let sample: String
        let fonts: Int
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var values: [Key: Value] = [:]

    private static func key(_ text: WSSTextPrepared.Key) -> Key {
        Key(font: text.font, sample: sample(text), fonts: text.fonts)
    }

    /// Latin letters if the font has them, otherwise the first letters of the text itself.
    private static func sample(_ text: WSSTextPrepared.Key) -> String {
        let latin = "HOnoe"
        let font = WSSTextFont.resolve(text.font).font
        let units = Array(latin.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        if CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count) { return latin }
        return String(text.string.filter { !$0.isWhitespace }.prefix(5))
    }

    static func ready(_ text: WSSTextPrepared.Key) -> Value? {
        let key = key(text)
        return lock.withLock { values[key] }
    }

    static func measure(_ text: WSSTextPrepared.Key, device: MTLDevice) throws -> Value {
        let key = key(text)
        if let value = lock.withLock({ values[key] }) { return value }
        let setting = WSSTextSetting(
            key.sample, font: WSSTextFont.resolve(text.font), tracking: 0.3,
            grouping: .everything)
        var value = Value(thin: 0.02, stroke: 0.08)
        if let block = setting.blocks.first {
            let field = try WSSTextField(block, texels: 256, device: device)
            value = Value(thin: field.thin, stroke: field.stroke)
        }
        lock.withLock { values[key] = value }
        return value
    }
}

/// Sets and computes changed texts in the background, so that an ordinary text change does not
/// prepare the whole scene again. The old picture stays until the new one is ready.
enum WSSTextPreparation {
    /// Keeps the prepared texts alive until resources take them over.
    final class Ahead: Sendable {
        let texts: [WSSTextPrepared]
        let renderer: WSSTextRenderer

        fileprivate init(texts: [WSSTextPrepared], renderer: WSSTextRenderer) {
            self.texts = texts
            self.renderer = renderer
        }
    }

    /// Nil if the scene has no text or all of it is ready.
    static func ahead(_ model: WSSSceneDocumentV1, device: MTLDevice) async throws -> Ahead? {
        let layers = model.textLayers
        let height = model.canvas.height
        guard
            WSSTextPrepared.ready(layers, canvasHeight: height, device: device) == nil
                || !layers.allSatisfy({ WSSTextRenderer.isReady(for: $0, device: device) })
        else { return nil }
        let work = Task.detached(priority: .userInitiated) {
            for layer in layers { try layer.validate() }
            let renderer = try WSSTextRenderer.shared(device: device)
            try renderer.prepare(WSSTextRenderer.Demand(layers))
            return Ahead(
                texts: try WSSTextPrepared.prepare(
                    layers, canvasHeight: height, device: device), renderer: renderer)
        }
        return try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            work.cancel()
        }
    }
}
