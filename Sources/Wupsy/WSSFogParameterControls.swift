import AppKit
import SwiftUI

enum WSSEffectReset {
    static var title: String { Localization.string(key: "editor.effect.resetDefaults") }
}

enum WSSFogText {
    static func text(_ key: String) -> String {
        Localization.string(key: "editor.fog." + key)
    }
}

extension WSSFogConfiguration {
    var driftAngle: Double? {
        guard driftX != 0 || driftY != 0 else { return nil }
        let angle = atan2(-Double(driftY), Double(driftX)) * 180 / .pi
        return angle < 0 ? angle + 360 : angle
    }

    mutating func setDriftDirection(_ direction: WSSShootingStarDirection) {
        let radians = direction.rawValue * .pi / 180
        // The compass only uses 45° steps. Snap the axes before normalization.
        let x = cos(radians).rounded()
        let y = -sin(radians).rounded()
        let startingSpeed = 9.0
        setDriftSpeed(driftSpeed > 0 ? driftSpeed : startingSpeed, in: SIMD2(x, y) / hypot(x, y))
    }
}

extension WSSEditorDocument {
    func selectFogDriftDirection(_ direction: WSSShootingStarDirection, layer: WSSLayerID) throws {
        guard permitsStructureEditing, finishEditing() else { return }
        try changeFog(layer, name: WSSFogText.text("driftDirection")) {
            $0.setDriftDirection(direction)
        }
    }

    func fogSpeedDirection(_ layer: WSSLayerID) -> SIMD2<Double> {
        if let drag = fogSpeedDrag, drag.layer == layer { return drag.direction }
        return fogLayer(layer)?.fog.driftUnitDirection ?? fogStoppedDirections[layer] ?? SIMD2(1, 0)
    }

    @discardableResult
    func beginFogSpeedSlider(_ layer: WSSLayerID) -> Bool {
        guard permitsStructureEditing, finishEditing(), let fog = fogLayer(layer)?.fog else {
            return false
        }
        fogSpeedDrag = .init(
            layer: layer, direction: fogSpeedDirection(layer), original: fog, draft: fog)
        return true
    }

    func setFogSpeed(_ speed: Double, layer id: WSSLayerID) throws {
        if var drag = fogSpeedDrag, drag.layer == id {
            let previous = drag.draft
            drag.draft.setDriftSpeed(speed, in: drag.direction)
            guard drag.draft != previous else { return }
            try drag.draft.validate()
            fogSpeedDrag = drag
            if let index = identity.layers.firstIndex(where: { $0.id == id }),
                var layer = fogLayer(id)
            {
                layer.fog = drag.draft
                previewFogDrag(layer, at: index)
            }
            return
        }

        guard permitsStructureEditing, finishParameterInteractions(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .fog(var layer) = state.workingModel.layers[index].content
        else { return }
        let previous = layer.fog
        layer.fog.setDriftSpeed(speed, in: fogSpeedDirection(id))
        guard layer.fog != previous else { return }
        try layer.fog.validate()
        commitFogSpeed(layer, at: index, id: id, previous: previous)
    }

    func setFogNumericSpeed(_ speed: Double, layer id: WSSLayerID) throws {
        guard permitsStructureEditing, finishParameterInteractions(), let layer = fogLayer(id)
        else { return }
        let limit = WSSFogConfiguration.driftSpeedLimit(in: fogSpeedDirection(id))
        guard (0...limit).contains(speed) else { throw WSSSceneError.invalid("fog speed") }
        guard speed != layer.fog.driftSpeed else { return }
        try setFogSpeed(speed, layer: id)
    }

    func resetFog(_ id: WSSLayerID) throws {
        guard permitsStructureEditing, finishEditing(), fogLayer(id) != nil else { return }
        try changeFog(id, name: WSSEffectReset.title) { $0 = .defaults }
    }

    func endFogSpeedSlider() {
        guard let drag = fogSpeedDrag else { return }
        fogSpeedDrag = nil
        guard !closed, drag.draft != drag.original,
            let index = identity.layers.firstIndex(where: { $0.id == drag.layer }),
            case .fog(var layer) = state.workingModel.layers[index].content
        else {
            displayFogDrift?(nil)
            return
        }
        let previous = layer.fog
        layer.fog.driftX = drag.draft.driftX
        layer.fog.driftY = drag.draft.driftY
        guard layer.fog != previous else {
            displayFogDrift?(nil)
            return
        }
        commitFogSpeed(layer, at: index, id: drag.layer, previous: previous)
    }

    private func commitFogSpeed(
        _ layer: WSSFogLayer, at index: Int, id: WSSLayerID, previous: WSSFogConfiguration
    ) {
        if layer.fog.driftSpeed == 0, let direction = previous.driftUnitDirection {
            fogStoppedDirections[id] = direction
        }
        installFogDrift(layer, at: index, undo: true)
    }

    func fogLayer(_ id: WSSLayerID) -> WSSFogLayer? {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .fog(let layer) = state.workingModel.layers[index].content
        else { return nil }
        return layer
    }

    func addFog() throws {
        guard permitsStructureEditing, finishEditing(), permitsStructureEditing else { return }
        try maintenance.withMutation {
            var model = state.workingModel
            guard model.layers.count < 128 else { throw WSSImageImportError.layerLimit }
            let bitmap = try WSSMaskPreparation.uniformMaskBitmap(
                size: model.fogMaskSize, value: 0)
            let used = state.sessionAssets.values.reduce(0) { $0 + $1.fingerprint.byteCount }
            let generation = try WSSMaskPreparation.prepareGeneration(
                bitmap, remainingBudget: WSSImageImporter.stagingLimit - used)
            model.layers.append(
                .init(
                    content: .fog(
                        .init(
                            fog: .defaults,
                            mask: bitmap.definition(path: generation.path)))))
            let scene = try model.explainingLimits { try model.scene() }
            _ = try model.encoded()
            try state.diskBasis.verify(project.handle)
            var assets = try model.assetSource(root: project.handle.root)
            assets.sessionAssets = state.sessionAssets
            assets.sessionAssets[generation.path] = generation
            _ = try model.explainingLimits {
                try WSSStaticResources(
                    scene: scene, assets: assets, device: previewResources.device)
            }
            try state.diskBasis.verify(project.handle)
            try retainImageGeneration(generation)
            var ids = identity
            let id = WSSLayerID()
            ids.layers.append(.init(id: id, effects: []))
            registerModelUndo(state.workingModel, name: WSSFogText.text("title"))
            installMutation(model, ids: ids, selected: .layer(id))
        }
    }

    func changeFog(
        _ id: WSSLayerID, name: String, change: (inout WSSFogConfiguration) -> Void
    ) throws {
        guard permitsStructureEditing, finishParameterInteractions(),
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .fog(var layer) = state.workingModel.layers[index].content
        else { return }
        let previousDirection = layer.fog.driftUnitDirection
        change(&layer.fog)
        var model = state.workingModel
        model.layers[index].content = .fog(layer)
        try mutate(model, name: name)
        if layer.fog.driftUnitDirection == nil, let previousDirection {
            fogStoppedDirections[id] = previousDirection
        }
    }
}

struct WSSFogParameterControls: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    @State private var error: String?
    private let standard = WSSFogConfiguration.defaults
    private var resets: WSSResets {
        .init(finishEditing: document.finishEditing, perform: perform)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let fog = document.fogLayer(layer) {
                Text(WSSFogText.text("title")).wupsyFont(.headline)
                let value = fog.fog
                ForEach(WSSFogParameter.allCases, id: \.self) { parameter in
                    if parameter == .driftX {
                        Text(WSSFogText.text("driftDirection")).wupsyFont(.caption)
                        WSSDirectionGrid(
                            angle: value.driftAngle,
                            currentTitle: WSSFogText.text("driftDirection"),
                            identifierPrefix: "wss.fog.direction."
                        ) { direction in
                            perform {
                                try document.selectFogDriftDirection(direction, layer: layer)
                            }
                        }
                        speedControl(value.driftSpeed)
                    }
                    let title = WSSFogText.text(parameter.rawValue)
                    HStack {
                        Text(title).wupsyFont(.caption)
                        Spacer()
                        WSSParameterTextField(
                            value: value[keyPath: parameter.keyPath], range: parameter.range,
                            title: title, maximumFractionDigits: 3
                        ) { newValue in
                            try document.changeFog(layer, name: title) {
                                $0[keyPath: parameter.keyPath] = newValue
                            }
                        }.wupsyControlFrame(width: 100)
                            .wssFieldReset(
                                resets, title, "wss.fog.reset." + parameter.rawValue,
                                isStandard: value[keyPath: parameter.keyPath]
                                    == standard[keyPath: parameter.keyPath]
                            ) {
                                try document.changeFog(layer, name: title) {
                                    $0[keyPath: parameter.keyPath] =
                                        standard[keyPath: parameter.keyPath]
                                }
                            }
                    }
                }
                HStack {
                    let title = WSSFogText.text("color")
                    Text(title).wupsyFont(.caption)
                    Spacer()
                    WSSNativeSDRColorWell(color: value.color, title: title) { color in
                        perform { try document.changeFog(layer, name: title) { $0.color = color } }
                    }.wupsyControlFrame(width: 50, height: 24)
                        .wssFieldReset(
                            resets, title, "wss.fog.reset.color",
                            isStandard: value.color == standard.color
                        ) {
                            try document.changeFog(layer, name: title) {
                                $0.color = standard.color
                            }
                        }
                }
                Button(WSSEffectReset.title) { perform { try document.resetFog(layer) } }
                if let error { Text(error).wupsyFont(.caption).foregroundStyle(.red) }
            }
        }
        .disabled(!document.permitsStructureEditing)
    }

    private func speedControl(_ speed: Double) -> some View {
        let limit = WSSFogConfiguration.driftSpeedLimit(in: document.fogSpeedDirection(layer))
        return WSSFogSpeedControl(
            speed: speed, limit: limit,
            begin: { document.beginFogSpeedSlider(layer) },
            update: { value in perform { try document.setFogSpeed(value, layer: layer) } },
            end: { document.endFogSpeedSlider() },
            commitExact: { try document.setFogNumericSpeed($0, layer: layer) })
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            if error != nil { error = nil }
        } catch { self.error = EditorErrorPresentation.message(error) }
    }
}

// A mouse drag updates only this row and the native preview until it commits. Label,
// range and numeric field sit above the slider, like the other slider rows.
private struct WSSFogSpeedControl: View {
    let speed: Double
    let limit: Double
    let begin: () -> Bool
    let update: (Double) -> Void
    let end: () -> Void
    let commitExact: (Double) throws -> Void
    @State private var draftPosition: Double?

    var body: some View {
        let logRange = log1p(limit / 0.1)
        let position = min(1, log1p(speed / 0.1) / logRange)
        let displayedSpeed = draftPosition.map { speed(at: $0, logRange: logRange) } ?? speed
        let title = WSSFogText.text("speed")
        let bounds = "0–\(limit.formatted(.number.precision(.fractionLength(0...3))))"
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading) {
                    Text(title).wupsyFont(.caption)
                    Text(bounds).wupsyFont(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                WSSParameterTextField(
                    value: Float(displayedSpeed), range: 0...Float(limit),
                    title: "\(title) (\(bounds))", maximumFractionDigits: 3,
                    exactValue: displayedSpeed, exactRange: 0...limit,
                    commitExact: { try commitExact($0) },
                    commit: { try commitExact(Double($0)) }
                ).wupsyControlFrame(width: 85)
            }
            WSSFineSlider(
                position: Binding(
                    get: { draftPosition ?? position },
                    set: { value in
                        if draftPosition != nil { draftPosition = value }
                        update(speed(at: value, logRange: logRange))
                    })
            ) {
                Text(title).wupsyFont(.caption)
            } onEditingChanged: { active in
                if active {
                    if begin() { draftPosition = position }
                } else {
                    end()
                    draftPosition = nil
                }
            }
            .wssSliderValue(displayedSpeed)
        }
    }

    private func speed(at position: Double, logRange: Double) -> Double {
        0.1 * expm1(position * logRange)
    }
}

/// The opaque sRGB colour field of the editor, with copy and paste.
struct WSSNativeSDRColorWell: View {
    let color: WSSFogConfiguration.Color
    let title: String
    let change: (WSSFogConfiguration.Color) -> Void

    var body: some View {
        WSSNativeSDRColorWellHost(color: color, title: title, change: change)
            .wssColorClipboard(.init(color)) { change($0.sdrColor) }
    }
}

// Use AppKit target/action for continuous delivery from the shared native color panel.
private struct WSSNativeSDRColorWellHost: NSViewRepresentable {
    @Environment(\.wupsyMetrics) private var metrics
    @Environment(\.isEnabled) private var isEnabled
    let color: WSSFogConfiguration.Color
    let title: String
    let change: (WSSFogConfiguration.Color) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(change: change) }

    func makeNSView(context: Context) -> NSColorWell {
        let well = NSColorWell()
        well.supportsAlpha = false
        well.isContinuous = true
        well.target = context.coordinator
        well.action = #selector(Coordinator.update(_:))
        return well
    }

    func updateNSView(_ well: NSColorWell, context: Context) {
        context.coordinator.change = change
        well.setAccessibilityLabel(title)
        well.isEnabled = isEnabled
        well.controlSize = metrics.nativeControlSize
        let selected = NSColor(
            srgbRed: CGFloat(color.red), green: CGFloat(color.green), blue: CGFloat(color.blue),
            alpha: 1)
        if well.color != selected { well.color = selected }
        context.coordinator.follow(context.environment.wssFocusRequest, to: well)
    }

    static func dismantleNSView(_ well: NSColorWell, coordinator: Coordinator) {
        well.deactivate()
    }

    final class Coordinator: NSObject {
        var change: (WSSFogConfiguration.Color) -> Void
        private var followedRequest: Int?
        init(change: @escaping (WSSFogConfiguration.Color) -> Void) { self.change = change }

        /// After the update that disables the reset button which had the focus.
        func follow(_ request: Int, to well: NSColorWell) {
            defer { followedRequest = request }
            guard let followedRequest, request != followedRequest else { return }
            DispatchQueue.main.async { [weak well] in
                guard let well, well.isEnabled else { return }
                well.window?.makeFirstResponder(well)
            }
        }

        @objc func update(_ well: NSColorWell) {
            guard let color = well.color.usingColorSpace(.sRGB) else { return }
            change(
                .init(
                    red: Float(min(1, max(0, color.redComponent))),
                    green: Float(min(1, max(0, color.greenComponent))),
                    blue: Float(min(1, max(0, color.blueComponent)))))
        }
    }
}
