import Foundation
import simd

enum WSSTextStrings {
    static var title: String { text("title") }

    static func text(_ key: String) -> String { Localization.string(key: "editor.text." + key) }
}

extension WSSTextLayer {
    /// Starting values depend on the arrangement: many copies of a word hide each other, and
    /// text at a fixed place or on a path should be readable first.
    static func standardCount(_ arrangement: Arrangement) -> Int {
        arrangement == .copies ? 3 : 12
    }
    static func standardSpeed(_ arrangement: Arrangement) -> Float {
        arrangement == .copies || arrangement == .characters ? 24 : 0
    }
    static func standardSize(canvasHeight: Int) -> Float {
        let size = (Float(canvasHeight) / 5).rounded()
        return min(max(size, sizeRange.lowerBound), sizeRange.upperBound)
    }
    static let standardFont = Font(
        postScriptName: "HelveticaNeue-Bold", family: "Helvetica Neue", style: "Bold")

    static func standard(canvas: WSSSceneDocumentV1.Canvas) -> Self {
        .init(
            region: .init(x: 0, y: 0, width: Float(canvas.width), height: Float(canvas.height)),
            text: .init(
                string: WSSTextStrings.text("defaultText"), font: standardFont,
                size: standardSize(canvasHeight: canvas.height)))
    }

    /// Values that still are the starting values of the old arrangement become those of the
    /// new one. The path is made once and never changed on its own afterwards.
    mutating func choose(_ arrangement: Arrangement) {
        let old = motion.arrangement
        guard arrangement != old else { return }
        if motion.count == Self.standardCount(old) {
            motion.count = Self.standardCount(arrangement)
        }
        if arrangement == .copies { motion.count = max(1, motion.count) }
        if motion.speed == Self.standardSpeed(old) {
            motion.speed = Self.standardSpeed(arrangement)
        }
        motion.arrangement = arrangement
        if arrangement == .path {
            if path == nil { path = .editorDefault }
            path?.enabled = true
        }
    }
}

// MARK: Canvas

extension WSSTextLayer {
    /// The contours of still text around the middle of the region, as fractions of the font
    /// size with Y up: the offset of their center and their size.
    private var blockFrame: (offset: SIMD2<Float>, size: SIMD2<Float>) {
        let settings = WSSTextSet.of(.init(self, device: nil)).settings
        // Text without anything to draw still needs a frame to be moved by.
        guard let setting = settings.first else { return (.zero, SIMD2(1, 1)) }
        let frame = setting.frame
        return (
            SIMD2(Float(frame.midX) - setting.middle.x, setting.middle.y - Float(frame.midY)),
            SIMD2(max(0.02, Float(frame.width)), max(0.02, Float(frame.height)))
        )
    }

    var canvasTransform: WSSSceneDocumentV1.Transform {
        guard motion.arrangement == .block else {
            return .init(
                center: [regionCenter.x, regionCenter.y], size: [region.width, region.height])
        }
        let frame = blockFrame
        let center = regionCenter + turned(frame.offset) * text.size
        var transform = WSSSceneDocumentV1.Transform(
            center: [center.x, center.y],
            size: [frame.size.x * text.size, frame.size.y * text.size])
        transform.rotation = blockAngle
        return transform
    }

    private func turned(_ offset: SIMD2<Float>) -> SIMD2<Float> {
        let (c, s) = (cos(blockAngle), sin(blockAngle))
        return SIMD2(c * offset.x - s * offset.y, s * offset.x + c * offset.y)
    }

    /// Where a rotation on the canvas starts. Text turns around the middle that its position
    /// names, which is not always the middle of its contours.
    var rotationTransform: WSSSceneDocumentV1.Transform {
        var transform = canvasTransform
        if motion.arrangement == .block { transform.center = [regionCenter.x, regionCenter.y] }
        return transform
    }

    /// Still text is moved, turned and gets another font size; everything else has a rectangle.
    func applying(
        _ transform: WSSSceneDocumentV1.Transform, original: Self, kind: WSSCanvasGesture.Kind
    ) -> Self {
        var layer = self
        let center = SIMD2(transform.center[0], transform.center[1])
        guard motion.arrangement == .block else {
            let size = SIMD2(
                transform.size[0] * transform.scale[0], transform.size[1] * transform.scale[1])
            layer.region = .init(
                x: center.x - size.x / 2, y: center.y - size.y / 2, width: size.x,
                height: size.y)
            return layer
        }
        if kind == .rotate {
            let degrees = (Double(transform.rotation) * 180 / .pi).remainder(dividingBy: 360)
            layer.rotation = min(
                max((degrees * 100).rounded() / 100, Self.rotationRange.lowerBound),
                Self.rotationRange.upperBound)
            return layer
        }
        let frame = original.blockFrame
        if kind != .move {
            layer.text.size =
                original.text.size * transform.size[0] * transform.scale[0]
                / original.canvasTransform.size[0]
        }
        layer.moveCenter(to: center - layer.turned(frame.offset) * layer.text.size)
        return layer
    }

    mutating func moveCenter(to center: SIMD2<Float>) {
        region = .init(
            x: center.x - region.width / 2, y: center.y - region.height / 2,
            width: region.width, height: region.height)
    }
}

// MARK: Numbers

/// A number of the inspector, in the unit it is shown in.
enum WSSTextParameter: String, CaseIterable {
    case size, opacity, lineSpacing, tracking
    case positionX, positionY, rotation
    case count, direction, speed, position
    case hoverStrength, hoverFrequency, rockingStrength, rockingFrequency, spinPeriod
    case edgeWidth
    case gradientAngle, gradientPosition

    var title: String { WSSTextStrings.text(rawValue) }
    var help: String { WSSTextStrings.text(rawValue + "Help") }

    var unit: String {
        switch self {
        case .size, .positionX, .positionY: "px"
        case .speed: "px/s"
        case .count: ""
        case .direction, .gradientAngle, .rotation: "°"
        case .hoverFrequency, .rockingFrequency: "Hz"
        case .spinPeriod: "s"
        default: "%"
        }
    }

    var range: ClosedRange<Double> {
        func percent(_ range: ClosedRange<Double>) -> ClosedRange<Double> {
            (range.lowerBound * 100).rounded(
                toDecimals: 6)...(range.upperBound * 100).rounded(
                    toDecimals: 6)
        }
        func double(_ range: ClosedRange<Float>) -> ClosedRange<Double> {
            Double(range.lowerBound)...Double(range.upperBound)
        }
        switch self {
        case .size: return double(WSSTextLayer.sizeRange)
        case .lineSpacing: return percent(WSSTextLayer.lineSpacingRange)
        case .tracking: return percent(WSSTextLayer.trackingRange)
        case .positionX, .positionY: return double(WSSMusicNotesLayer.singlePositionRange)
        case .rotation: return WSSTextLayer.rotationRange
        case .count: return 1...Double(WSSTextLayer.maximumCount)
        case .direction: return 0...360
        case .gradientAngle: return WSSColorGradient.Parameter.angle.range
        case .gradientPosition: return WSSColorGradient.Parameter.position.range
        case .speed: return double(WSSMusicNotesLayer.speedRange)
        case .hoverStrength: return WSSMusicNotesLayer.MotionParameter.hoverStrength.range
        case .hoverFrequency: return WSSMusicNotesLayer.MotionParameter.hoverFrequency.range
        case .rockingStrength: return WSSMusicNotesLayer.MotionParameter.rotationStrength.range
        case .rockingFrequency: return WSSMusicNotesLayer.MotionParameter.rotationFrequency.range
        case .spinPeriod: return WSSMusicNotesLayer.SingleSymbol.spinPeriodRange
        case .edgeWidth: return percent(WSSTextRelief.widthRange)
        case .opacity, .position: return 0...100
        }
    }

    var hasSlider: Bool { ![.positionX, .positionY, .spinPeriod].contains(self) }

    /// Slider positions become plain numbers.
    func rounded(_ value: Double) -> Double {
        let digits: Int
        switch self {
        case .gradientAngle: return WSSColorGradient.Parameter.angle.rounded(value)
        case .gradientPosition: return WSSColorGradient.Parameter.position.rounded(value)
        case .count, .size, .rotation, .direction, .speed: digits = 0
        case .hoverFrequency, .rockingFrequency, .edgeWidth: digits = 2
        default: digits = 1
        }
        return min(max(value.rounded(toDecimals: digits), range.lowerBound), range.upperBound)
    }

    func value(in layer: WSSTextLayer) -> Double {
        // Floats would show digits nobody typed.
        func plain(_ value: Float) -> Double { Double(value.description) ?? Double(value) }
        func percent(_ value: Double) -> Double { (value * 100).rounded(toDecimals: 9) }
        let motion = layer.motion
        switch self {
        case .size: return plain(layer.text.size)
        case .opacity: return percent(plain(layer.text.opacity))
        case .lineSpacing: return percent(layer.text.lineSpacing)
        case .tracking: return percent(layer.text.tracking)
        case .positionX: return plain(layer.regionCenter.x)
        case .positionY: return plain(layer.regionCenter.y)
        case .rotation: return layer.rotation
        case .count: return Double(motion.count)
        case .direction: return plain(motion.direction)
        case .speed: return plain(motion.speed)
        case .position: return plain(motion.position)
        case .hoverStrength: return (motion.hover ?? .hovering).strength
        case .hoverFrequency: return (motion.hover ?? .hovering).frequency
        case .rockingStrength: return (motion.rocking ?? .rocking).strength
        case .rockingFrequency: return (motion.rocking ?? .rocking).frequency
        case .spinPeriod: return (motion.spin ?? .init()).period
        case .edgeWidth: return percent(layer.relief?.width ?? 0)
        case .gradientAngle: return WSSColorGradient.Parameter.angle.value(in: layer.gradient)
        case .gradientPosition:
            return WSSColorGradient.Parameter.position.value(in: layer.gradient)
        }
    }

    /// Parts that were switched off meanwhile stay off.
    func set(_ value: Double, in layer: inout WSSTextLayer) {
        switch self {
        case .size: layer.text.size = Float(value)
        case .opacity: layer.text.opacity = Float(value / 100)
        case .lineSpacing: layer.text.lineSpacing = value / 100
        case .tracking: layer.text.tracking = value / 100
        case .positionX: layer.moveCenter(to: SIMD2(Float(value), layer.regionCenter.y))
        case .positionY: layer.moveCenter(to: SIMD2(layer.regionCenter.x, Float(value)))
        case .rotation: layer.rotation = value
        case .count: layer.motion.count = Int(value)
        case .direction: layer.motion.direction = Float(value)
        case .speed: layer.motion.speed = Float(value)
        case .position: layer.motion.position = Float(value)
        case .hoverStrength: layer.motion.hover?.strength = value
        case .hoverFrequency: layer.motion.hover?.frequency = value
        case .rockingStrength: layer.motion.rocking?.strength = value
        case .rockingFrequency: layer.motion.rocking?.frequency = value
        case .spinPeriod: layer.motion.spin?.period = value
        case .edgeWidth: if layer.relief?.width != nil { layer.relief?.width = value / 100 }
        case .gradientAngle: WSSColorGradient.Parameter.angle.set(value, in: &layer.gradient)
        case .gradientPosition: WSSColorGradient.Parameter.position.set(value, in: &layer.gradient)
        }
    }

    func standard(for layer: WSSTextLayer, canvas: WSSSceneDocumentV1.Canvas) -> Double {
        switch self {
        case .size: return Double(WSSTextLayer.standardSize(canvasHeight: canvas.height))
        case .positionX: return Double(canvas.width) / 2
        case .positionY: return Double(canvas.height) / 2
        case .count: return Double(WSSTextLayer.standardCount(layer.motion.arrangement))
        case .speed: return Double(WSSTextLayer.standardSpeed(layer.motion.arrangement))
        case .edgeWidth:
            return ((layer.relief?.profile ?? .round).defaultWidth * 100).rounded(toDecimals: 9)
        default:
            var fresh = WSSTextLayer.standard(canvas: canvas)
            fresh.motion.hover = .hovering
            fresh.motion.rocking = .rocking
            fresh.motion.spin = .init()
            fresh.gradient = .init()
            return value(in: fresh)
        }
    }
}

extension Double {
    func rounded(toDecimals digits: Int) -> Double {
        let scale = pow(10, Double(digits))
        return (self * scale).rounded() / scale
    }
}

extension WSSTextLayer.Motion.Swing {
    /// The starting values of notes.
    static let hovering = Self(
        strength: WSSMusicNotesLayer.MotionParameter.hoverStrength.defaultValue,
        frequency: WSSMusicNotesLayer.MotionParameter.hoverFrequency.defaultValue)
    static let rocking = Self(
        strength: WSSMusicNotesLayer.MotionParameter.rotationStrength.defaultValue,
        frequency: WSSMusicNotesLayer.MotionParameter.rotationFrequency.defaultValue)
}

// MARK: Document

extension WSSEditorDocument {
    func textLayer(_ id: WSSLayerID) -> WSSTextLayer? {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .text(let layer) = state.workingModel.layers[index].content
        else { return nil }
        return layer
    }

    /// Some text is drawn coarser than its size needs, because a font of the scene was
    /// replaced by one that needs more memory.
    var showsReducedText: Bool { previewResources.texts.values.contains(where: \.isReduced) }

    func modelAddingText() throws -> WSSSceneDocumentV1 {
        var model = state.workingModel
        guard model.layers.count < 128 else { throw WSSImageImportError.layerLimit }
        model.layers.append(.init(content: .text(.standard(canvas: model.canvas))))
        return model
    }

    /// Without a seed the model's fixed default stays.
    func addText(seed: UInt32? = nil) throws {
        guard permitsStructureEditing, finishEditing(), permitsStructureEditing else { return }
        try maintenance.withMutation {
            var model = try modelAddingText()
            if let seed, case .text(var layer) = model.layers[model.layers.count - 1].content {
                layer.motion.seed = seed
                model.layers[model.layers.count - 1].content = .text(layer)
            }
            var ids = identity
            let id = WSSLayerID()
            ids.layers.append(.init(id: id, effects: []))
            try mutate(model, name: WSSTextStrings.title, ids: ids, selected: .layer(id))
            _ = activateTransformMode(id)
        }
    }

    /// Everything but the written text, its place and a drawn curve. The running direction is a
    /// setting and goes back. The text then stands at a
    /// fixed place, so a linked layer needs `unlinking`, the explicitly confirmed combined
    /// operation in one Undo step. Without it `WSSPathLinkRefusal` (`.linked`) is thrown.
    func resetText(_ id: WSSLayerID, unlinking: Bool = false) throws {
        guard finishEditing() else { return }
        if let conflict = pathLinkConflict(id, .resetText), !unlinking { throw conflict }
        let canvas = state.workingModel.canvas
        try changeText(id, name: WSSEffectReset.title, unlinking: unlinking) {
            var fresh = WSSTextLayer.standard(canvas: canvas)
            fresh.visible = $0.visible
            fresh.text.string = $0.text.string
            fresh.region = $0.region
            fresh.path = $0.path
            fresh.path?.direction = .forward
            $0 = fresh
        }
    }

    /// - Parameter key: Set for a change that belongs to the open one of this key and layer,
    ///   which becomes one Undo step when it ends.
    /// - Parameter unlinking: Takes the layer out of its path group in the same step.
    func changeText(
        _ id: WSSLayerID, name: String, key: String? = nil, unlinking: Bool = false,
        change: (inout WSSTextLayer) throws -> Void
    ) throws {
        let continues = key != nil && textDrag.map { $0.layer == id && $0.key == key } == true
        guard permitsStructureEditing, continues || finishParameterInteractions(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            let original = textLayer(id)
        else { return }
        var layer = original
        try change(&layer)
        guard layer != original else { return }
        try layer.validate()
        var model = state.workingModel
        if unlinking, let unlinked = model.unlinkingPath(at: index)?.model { model = unlinked }
        model.layers[index].content = .text(layer)
        try mutate(model, name: name, undo: !continues)
    }

    /// A linked layer that leaves its path needs `unlinking`, as for `resetText`.
    func setTextArrangement(
        _ arrangement: WSSTextLayer.Arrangement, _ id: WSSLayerID, unlinking: Bool = false
    ) throws {
        guard finishEditing() else { return }
        if let conflict = pathLinkConflict(id, .textArrangement(arrangement)), !unlinking {
            throw conflict
        }
        if arrangement != .path, musicNotesPathEditLayer == id {
            leaveMusicNotesPathEditing(restoreTransform: true)
        }
        try changeText(id, name: WSSTextStrings.text("arrangement"), unlinking: unlinking) {
            $0.choose(arrangement)
        }
    }

    /// Typing keeps the keyboard focus, so this does not finish text input.
    @discardableResult
    func beginTextChange(_ id: WSSLayerID, key: String, name: String) -> Bool {
        if textDrag.map({ $0.layer == id && $0.key == key }) == true { return true }
        guard permitsStructureEditing, finishParameterInteractions(), textLayer(id) != nil else {
            return false
        }
        textDrag = (id, key, name, state.workingModel)
        return true
    }

    /// For the font list: SwiftUI reports a selection while it updates its views, and publishing
    /// at that moment is not allowed. The choice waits for the end of that update and keeps its
    /// layer. Whatever finishes the open change before that applies it first.
    /// - Parameter finished: With the error of a refused change.
    func chooseTextFontLater(
        _ font: WSSTextLayer.Font, layer: WSSLayerID, finished: @escaping (Error?) -> Void
    ) {
        textFontChoice = (layer, font, finished)
        DispatchQueue.main.async { [weak self] in self?.applyTextFontChoice() }
    }

    private func applyTextFontChoice() {
        guard let choice = textFontChoice else { return }
        textFontChoice = nil
        let name = WSSTextStrings.text("font")
        do {
            if beginTextChange(choice.layer, key: Self.textFontKey, name: name) {
                try changeText(choice.layer, name: name, key: Self.textFontKey) {
                    $0.text.font = choice.font
                }
            }
            choice.finished(nil)
        } catch { choice.finished(error) }
    }

    func endTextChange() {
        applyTextFontChoice()
        guard let drag = textDrag else { return }
        textDrag = nil
        guard drag.original != state.workingModel else { return }
        registerModelUndo(drag.original, name: drag.name)
        objectWillChange.send()
    }

    /// For views that SwiftUI is removing. Publishing at that moment can end the app.
    func endTextChangeLater(_ id: WSSLayerID, key: String) {
        guard
            textDrag.map({ $0.layer == id && $0.key == key }) == true
                || key == Self.textFontKey && textFontChoice?.layer == id
        else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.textDrag.map({ $0.layer == id && $0.key == key }) == true
            else { return }
            self.endTextChange()
        }
    }

    func setText(_ parameter: WSSTextParameter, value: Double, layer id: WSSLayerID) throws {
        guard parameter.range.contains(value),
            parameter != .count || value.rounded() == value
        else { throw WSSDocumentError.invalid("text." + parameter.rawValue) }
        guard let layer = textLayer(id), parameter.value(in: layer) != value else { return }
        try changeText(id, name: parameter.title, key: parameter.rawValue) {
            parameter.set(value, in: &$0)
        }
    }
}
