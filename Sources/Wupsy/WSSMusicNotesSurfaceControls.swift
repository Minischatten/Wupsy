import ImageIO
import SwiftUI

extension WSSMusicNotesSurface {
    static func text(_ key: String) -> String {
        WSSMusicNotesText.text("surface." + key)
    }

    /// Numbers for the size and turn of the image. Defaults are not stored, so such scenes
    /// stay readable for earlier versions.
    enum Parameter: String, CaseIterable {
        case scale, rotation

        var unit: String { self == .scale ? "%" : "°" }
        var standard: Double { self == .scale ? 100 : 0 }
        var range: ClosedRange<Double> {
            switch self {
            case .scale: scaleRange.lowerBound * 100...scaleRange.upperBound * 100
            case .rotation: rotationRange
            }
        }

        func value(in surface: WSSMusicNotesSurface) -> Double {
            switch self {
            case .scale: ((surface.scale ?? 1) * 1e11).rounded() / 1e9
            case .rotation: surface.rotation ?? 0
            }
        }

        func set(_ shown: Double, in surface: inout WSSMusicNotesSurface) {
            let value = shown == standard ? nil : shown
            switch self {
            case .scale: surface.scale = value.map { $0 / 100 }
            case .rotation: surface.rotation = value
            }
        }

        func rounded(_ shown: Double) -> Double {
            min(max((shown * 10).rounded() / 10, range.lowerBound), range.upperBound)
        }
    }
}

struct WSSMusicNotesSurfaceControls: View {
    private typealias Surface = WSSMusicNotesSurface
    let document: WSSEditorDocument
    let layer: WSSLayerID
    let surface: WSSMusicNotesSurface?
    var initiallyExpanded = false
    @State private var rejectsDrag = false
    @State private var error: Error?
    private var resets: WSSResets {
        .init(finishEditing: document.finishEditing, perform: perform)
    }
    private var subject: WSSMaterialSubject {
        document.materialLayer(layer)?.materialSubject ?? .notes
    }

    var body: some View {
        WSSInputDisclosureGroup(
            title: Surface.text("title"), initiallyExpanded: initiallyExpanded,
            fullWidthHeader: true
        ) {
            VStack(alignment: .leading, spacing: 8) {
                if let surface {
                    preview(surface)
                    choose(WSSMusicNotesText.text("texture.replace"))
                    Button(Surface.text("remove")) {
                        perform {
                            try document.removeMusicNotesSurface(
                                layer, name: Surface.text("remove"))
                        }
                    }
                    let standard = Surface(image: surface.image)
                    Toggle(Surface.text("enabled"), isOn: binding(surface, \.enabled, "toggle"))
                        .wssReset(
                            resets, Surface.text("enabled"), "wss.musicNotes.surface.reset.enabled",
                            isStandard: surface.enabled == standard.enabled
                        ) { try restore(\.enabled, standard, "toggle") }
                    picker("mode", Surface.Mode.allCases, surface, \.mode, "changeMode")
                    intensity(surface.intensity * 100, standard: standard.intensity * 100)
                    picker(
                        "mapping", Surface.Mapping.allCases, surface, \.mapping, "changeMapping")
                    ForEach(Surface.Parameter.allCases, id: \.self) { number($0, surface) }
                    if document.textLayer(layer) != nil {
                        WSSTextAreaPicker(
                            document: document, layer: layer, use: .surface, perform: perform)
                    }
                } else {
                    choose(WSSMusicNotesText.text("texture.choose"))
                }
                if let error { WSSRefusalText(error: error) }
            }
            .wupsyPadding(.top, 4)
        }
        .disabled(document.saving)
    }

    private func choose(_ title: String) -> some View {
        WSSNoteTextureButton(title: title) { texture in
            Task { await document.chooseMusicNotesImage(.surface, layer, texture: texture) }
        }
    }

    private func binding<T>(_ value: Surface, _ key: WritableKeyPath<Surface, T>, _ action: String)
        -> Binding<T>
    {
        Binding(
            get: { value[keyPath: key] },
            set: { next in
                guard document.finishEditing() else { return }
                perform {
                    try document.changeMusicNotesSurface(layer, name: Surface.text(action)) {
                        $0[keyPath: key] = next
                    }
                }
            })
    }

    private func restore<T>(
        _ key: WritableKeyPath<Surface, T>, _ standard: Surface, _ action: String
    ) throws {
        try document.changeMusicNotesSurface(layer, name: Surface.text(action)) {
            $0[keyPath: key] = standard[keyPath: key]
        }
    }

    private func picker<T: RawRepresentable & Hashable>(
        _ key: String, _ options: [T], _ surface: Surface,
        _ property: WritableKeyPath<Surface, T>, _ action: String
    ) -> some View where T.RawValue == String {
        let standard = Surface(image: surface.image)
        return VStack(alignment: .leading, spacing: 3) {
            Text(Surface.text(key)).wupsyFont(.caption)
            Picker(Surface.text(key), selection: binding(surface, property, action)) {
                ForEach(options, id: \.self) { option in
                    Text(Surface.text(option.rawValue)).tag(option)
                }
            }.labelsHidden().frame(maxWidth: .infinity)
                .wssReset(
                    resets, Surface.text(key), "wss.musicNotes.surface.reset." + key,
                    isStandard: surface[keyPath: property] == standard[keyPath: property]
                ) { try restore(property, standard, action) }
        }
    }

    private func number(_ parameter: Surface.Parameter, _ surface: Surface) -> some View {
        WSSResettableNumber(
            title: Surface.text(parameter.rawValue),
            help: subject.surface(parameter.rawValue + "Help"), unit: parameter.unit,
            range: parameter.range, value: parameter.value(in: surface),
            standard: parameter.standard,
            identifier: ("wss.musicNotes.surface.", parameter.rawValue),
            rounded: parameter.rounded,
            set: { try document.setMusicNotesSurface(parameter, value: $0, layer: layer) },
            begin: { document.beginMusicNotesSurface(parameter, layer: layer) },
            end: {
                if document.musicNotesSurfaceDrag?.parameter == parameter {
                    document.endMusicNotesSurface()
                }
            },
            finishEditing: document.finishEditing, perform: perform)
    }

    private func intensity(_ percent: Double, standard: Double) -> some View {
        let title = Surface.text("intensity") + " (%)"
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).wupsyFont(.caption)
                Spacer()
                WSSParameterTextField(
                    value: Float(percent), range: 0...100, title: title, maximumFractionDigits: 3,
                    exactValue: percent, exactRange: 0...100,
                    commitExact: { try document.setMusicNotesIntensity(layer, percent: $0) },
                    commit: { _ in }
                ).wupsyControlFrame(width: 85)
                    .wssFieldReset(
                        resets, title, "wss.musicNotes.surface.reset.intensity",
                        isStandard: percent == standard
                    ) { try document.setMusicNotesIntensity(layer, percent: standard) }
            }
            Slider(
                value: Binding(
                    get: { percent },
                    set: { next in
                        guard !rejectsDrag else { return }
                        if document.musicNotesIntensityDrag == nil, !document.finishEditing() {
                            return
                        }
                        perform { try document.setMusicNotesIntensity(layer, percent: next) }
                    }), in: 0...100,
                onEditingChanged: { editing in
                    if editing {
                        rejectsDrag = !document.beginMusicNotesIntensity(layer)
                    } else {
                        if document.musicNotesIntensityDrag?.layer == layer {
                            document.endMusicNotesIntensity()
                        }
                        rejectsDrag = false
                    }
                }
            )
            .accessibilityLabel(title)
            .wssSliderValue(percent, unit: .percent)
        }
    }

    private func preview(_ surface: Surface) -> some View {
        WSSNoteImagePreview(
            document: document, image: surface.image, name: surface.textureTitle())
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            error = nil
        } catch { self.error = error }
    }
}

/// Opens the bundled textures and the file panel.
struct WSSNoteTextureButton: View {
    let title: String
    var identifier = ""
    let select: (WSSNoteTexture?) -> Void
    @State private var choosing = false

    var body: some View {
        Button(title) { choosing = true }
            .accessibilityIdentifier(identifier)
            .noteTexturePicker(isPresented: $choosing, select: select)
    }
}

extension View {
    func noteTexturePicker(
        isPresented: Binding<Bool>, select: @escaping (WSSNoteTexture?) -> Void
    ) -> some View {
        popover(isPresented: isPresented) {
            WSSNoteTexturePicker { texture in
                isPresented.wrappedValue = false
                select(texture)
            }
            .onExitCommand { isPresented.wrappedValue = false }
        }
    }
}

/// Thumbnail, name and size of an image stored with a layer.
struct WSSNoteImagePreview: View {
    let document: WSSEditorDocument
    let image: WSSNativeImageDefinition
    let name: String

    var body: some View {
        let path = image.asset
        HStack {
            SurfaceThumbnail(
                root: document.project.handle.root, path: path,
                generation: document.state.sessionAssets[path],
                fingerprint: document.state.resourceCatalog[path]
            )
            .id(path)
            VStack(alignment: .leading) {
                Text(verbatim: name).lineLimit(1).truncationMode(.middle).help(Text(verbatim: name))
                Text(verbatim: "\(image.width) × \(image.height) px").foregroundStyle(.secondary)
            }.wupsyFont(.caption)
        }
    }
}

private struct SurfaceThumbnail: View {
    let root: URL
    let path: String
    let generation: WSSImageGeneration?
    let fingerprint: WSSContentFingerprint?
    @State private var thumbnail: CGImage?

    var body: some View {
        Group {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 2).resizable().scaledToFit()
            } else {
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
        }
        .wupsyControlFrame(width: 56, height: 56)
        .accessibilityHidden(true)
        .task {
            guard thumbnail == nil else { return }
            let image = await Self.load(root, path, generation, fingerprint)
            if !Task.isCancelled { thumbnail = image }
        }
    }

    nonisolated private static func load(
        _ root: URL, _ path: String, _ generation: WSSImageGeneration?,
        _ fingerprint: WSSContentFingerprint?
    ) async -> CGImage? {
        var assets = WSSNativeAssets(root: root)
        assets.sessionAssets[path] = generation
        guard !Task.isCancelled,
            let bytes = try? assets.read(path, limit: WSSImageImporter.inputLimit),
            WSSContentFingerprint(bytes) == fingerprint, !Task.isCancelled,
            let source = CGImageSourceCreateWithData(bytes as CFData, nil)
        else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(
            source, 0,
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 168,
                kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary)
    }
}
