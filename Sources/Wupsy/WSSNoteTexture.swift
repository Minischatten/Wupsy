import ImageIO
import SwiftUI

enum WSSNoteTexture: String, CaseIterable {
    case marble, metal, waves, weave, grid, fade

    func title(language: String? = nil) -> String {
        Localization.string(key: "editor.musicNotes.texture." + rawValue, language: language)
    }

    func url(in bundle: Bundle = .module) throws -> URL {
        guard let url = bundle.url(forResource: "NoteTexture-" + rawValue, withExtension: "png")
        else { throw WSSImageImportError.corrupt }
        return url
    }

    // nil denotes the file panel and stays above the separator in every language.
    static func choices(language: String? = nil) -> [Self?] {
        let locale = Locale(
            identifier: language ?? Bundle.module.preferredLocalizations.first ?? "en")
        return [nil]
            + allCases.sorted {
                $0.title(language: language).compare(
                    $1.title(language: language), options: [.caseInsensitive], locale: locale)
                    == .orderedAscending
            }
    }

    // Bounded CPU thumbnails, initialized only when the picker is presented.
    private static let previews: [Self: CGImage] = {
        var images = [Self: CGImage]()
        for item in allCases {
            guard let url = try? item.url(),
                let source = CGImageSourceCreateWithURL(url as CFURL, nil)
            else { continue }
            images[item] = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 96,
                    kCGImageSourceShouldCacheImmediately: true,
                ] as CFDictionary)
        }
        return images
    }()

    var preview: CGImage? { Self.previews[self] }

    /// The shown name of a stored note image.
    static func title(
        id: String?, displayName: String?, asset: String, language: String? = nil
    ) -> String {
        if let id, let texture = Self(rawValue: id) { return texture.title(language: language) }
        if let displayName { return displayName }
        let file = (asset as NSString).lastPathComponent
        return file.hasPrefix("editor-") ? WSSMusicNotesSurface.text("image") : file
    }
}

extension WSSMusicNotesSurface {
    func textureTitle(language: String? = nil) -> String {
        WSSNoteTexture.title(
            id: textureID, displayName: displayName, asset: image.asset, language: language)
    }
}

struct WSSNoteTexturePicker: View {
    let select: (WSSNoteTexture?) -> Void
    @FocusState private var customFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(WSSNoteTexture.choices(), id: \.self) { item in
                if let item {
                    Button {
                        select(item)
                    } label: {
                        HStack {
                            Text(item.title())
                            Spacer()
                            if let image = item.preview {
                                Image(decorative: image, scale: 2).resizable()
                                    .wupsyControlFrame(width: 32, height: 32)
                                    .background(Color.gray)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                            }
                        }.contentShape(Rectangle())
                    }
                } else {
                    Button(WSSMusicNotesText.text("texture.custom")) { select(nil) }
                        .focused($customFocused)
                    Divider()
                }
            }
        }
        .buttonStyle(.borderless)
        .fixedSize()
        .wupsyPadding(.all, 12)
        .onAppear { customFocused = true }
    }
}
