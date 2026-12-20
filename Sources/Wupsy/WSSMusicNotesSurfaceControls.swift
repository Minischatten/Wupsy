import ImageIO
import SwiftUI

extension WSSMusicNotesSurface {
    static func text(_ key: String) -> String {
        WSSMusicNotesText.text("surface." + key)
    }
}

struct WSSMusicNotesSurfaceControls: View {
    private typealias Surface = WSSMusicNotesSurface
    let document: WSSEditorDocument
    let layer: WSSLayerID
    let surface: WSSMusicNotesSurface?
    @State private var choosing = false
    @State private var rejectsDrag = false
    @State private var error: String?

    var body: some View {
        WSSInputDisclosureGroup(title: Surface.text("title"), fullWidthHeader: true) {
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
                    Toggle(Surface.text("enabled"), isOn: binding(surface, \.enabled, "toggle"))
                    picker("mode", Surface.Mode.allCases, binding(surface, \.mode, "changeMode"))
                    intensity(surface.intensity * 100)
                    picker(
                        "mapping", Surface.Mapping.allCases,
                        binding(surface, \.mapping, "changeMapping"))
                } else {
                    choose(WSSMusicNotesText.text("texture.choose"))
                }
                if let error { Text(error).wupsyFont(.caption).foregroundStyle(.red) }
            }
            .wupsyPadding(.top, 4)
        }
        .disabled(document.saving)
    }

    private func choose(_ title: String) -> some View {
        Button(title) {
            choosing = true
        }
        .popover(isPresented: $choosing) {
            WSSNoteTexturePicker { texture in
                choosing = false
                Task { await document.chooseMusicNotesSurface(layer, texture: texture) }
            }
            .onExitCommand { choosing = false }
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

    private func picker<T: RawRepresentable & Hashable>(
        _ key: String, _ options: [T], _ selection: Binding<T>
    ) -> some View where T.RawValue == String {
        VStack(alignment: .leading, spacing: 3) {
            Text(Surface.text(key)).wupsyFont(.caption)
            Picker(Surface.text(key), selection: selection) {
                ForEach(options, id: \.self) { option in
                    Text(Surface.text(option.rawValue)).tag(option)
                }
            }.labelsHidden().frame(maxWidth: .infinity)
        }
    }

    private func intensity(_ percent: Double) -> some View {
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
            .accessibilityValue(percent.formatted(.number.precision(.fractionLength(0...3))) + " %")
        }
    }

    private func preview(_ surface: Surface) -> some View {
        let image = surface.image
        let path = image.asset
        let name = surface.textureTitle()
        return HStack {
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

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            error = nil
        } catch { self.error = EditorErrorPresentation.message(error) }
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
