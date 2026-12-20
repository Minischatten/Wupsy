import Foundation
import ImageIO
import UniformTypeIdentifiers

/// One immutable source shared by every placement of a Music Notes layer.
struct WSSMusicNotesSurface: Codable, Equatable {
    enum Mode: String, Codable, CaseIterable {
        case darken, modulate, lightAndShadow, imageColor, alphaMask, luminanceMask
    }
    enum Mapping: String, Codable, CaseIterable {
        case fill, stretch
    }

    var image: WSSNativeImageDefinition
    // Only the project asset identifies the pixels. The ID is a localization hint.
    var displayName: String?
    var textureID: String?
    var enabled = true
    var mode: Mode = .modulate
    var intensity: Double = 1
    var mapping: Mapping = .fill

    enum CodingKeys: String, CodingKey, CaseIterable {
        case image, enabled, mode, intensity, mapping, displayName, textureID
    }

    func validate() throws {
        if let displayName {
            guard !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                displayName.utf8.count <= 1024, displayName != ".", displayName != "..",
                !displayName.contains("/"), !displayName.contains("\\"),
                !displayName.unicodeScalars.contains(where: {
                    $0.properties.generalCategory == .control
                })
            else { throw WSSDocumentError.invalid("musicNotes.surface.displayName") }
        }
        if let textureID {
            guard displayName != nil, (1...64).contains(textureID.utf8.count),
                textureID.allSatisfy({
                    $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_")
                })
            else { throw WSSDocumentError.invalid("musicNotes.surface.textureID") }
        }
        try WSSNativeAssets.validatePath(image.asset)
        try WSSImageImporter.validateDimensions(image.width, image.height)
        guard intensity.isFinite, (0...1).contains(intensity),
            image.encoding == "image", image.uvScale == [1, 1],
            image.filter == "linear", image.edge == "clamp", image.mipmapped,
            ["png", "jpg", "jpeg"].contains((image.asset as NSString).pathExtension.lowercased())
        else { throw WSSDocumentError.invalid("musicNotes.surface") }
    }

    /// Logical RGBA8 bytes, including all levels down to 1x1, before device alignment.
    var mipChainBytes: Int {
        var width = image.width
        var height = image.height
        var bytes = 0
        while true {
            bytes += width * height * 4
            if width == 1 && height == 1 { return bytes }
            width = max(1, width / 2)
            height = max(1, height / 2)
        }
    }

    private func checkImage(_ asset: WSSImageAsset) throws {
        let png = image.asset.lowercased().hasSuffix(".png")
        guard asset.width == image.width, asset.height == image.height,
            case .encoded(let bytes) = asset.payload,
            png
                ? bytes.starts(with: [137, 80, 78, 71, 13, 10, 26, 10])
                : WSSJPEGStructure.parse(bytes) != nil,
            let source = CGImageSourceCreateWithData(bytes as CFData, nil),
            CGImageSourceGetType(source) as String?
                == (png ? UTType.png.identifier : UTType.jpeg.identifier),
            CGImageSourceGetCount(source) == 1,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            (properties[kCGImagePropertyOrientation] as? Int ?? 1) == 1,
            let decoded = CGImageSourceCreateImageAtIndex(
                source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
            decoded.width == image.width, decoded.height == image.height,
            decoded.bitsPerComponent == 8,
            CGImageSourceGetStatus(source) == .statusComplete,
            CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
        else { throw WSSDocumentError.invalidResource(image.asset) }
    }

    // Admission of stored images is independent of visibility, animation and GPU residency.
    // The existing image loop already charges the base level of shared image layers.
    static func validateAssets(
        in scene: WSSScene, assets: any WSSImageAssetSource, budget: inout Int,
        onValidated: (WSSAssetID, WSSImageAsset) throws -> Void = { _, _ in }
    ) throws {
        var seen = Set<WSSAssetID>()
        for case .musicNotes(let layer) in scene.layers {
            guard let surface = layer.surface else { continue }
            let id = WSSAssetID(value: surface.image.asset)
            guard seen.insert(id).inserted else { continue }
            try Task.checkCancellation()
            try surface.validate()
            budget += surface.mipChainBytes
            if scene.imageLayers.contains(where: { $0.asset == id }) {
                budget -= surface.image.width * surface.image.height * 4
            }
            guard budget <= 128 * 1024 * 1024 else { throw WSSSceneError.decodedImageBudget }
            try autoreleasepool {
                let image = try assets.image(for: id)
                try surface.checkImage(image)
                try onValidated(id, image)
            }
        }
    }
}

extension WSSMusicNotesSurface {
    init(from decoder: Decoder) throws {
        try decoder.fields(CodingKeys.allCases.map(\.rawValue))
        let c = try decoder.container(keyedBy: CodingKeys.self)
        image = try c.decode(WSSNativeImageDefinition.self, forKey: .image)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
        textureID = try c.decodeIfPresent(String.self, forKey: .textureID)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        mode = try c.decode(Mode.self, forKey: .mode)
        intensity = try c.decode(Double.self, forKey: .intensity)
        mapping = try c.decode(Mapping.self, forKey: .mapping)
        try validate()
    }
}
