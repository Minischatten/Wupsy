import Foundation
import ImageIO
import UniformTypeIdentifiers

extension WSSMusicNotesLayer {
    /// The images stored with the layer, whether they are drawn or not.
    var storedImages: [WSSNativeImageDefinition] {
        [surface?.image, relief?.pattern?.picture?.image].compactMap { $0 }
    }
}

/// The contract shared by the images of Music Notes and text: their surface and their pattern.
enum WSSNoteImage {
    static func validate(
        _ image: WSSNativeImageDefinition, displayName: String?, textureID: String?, field: String
    ) throws {
        if let displayName {
            guard !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                displayName.utf8.count <= 1024, displayName != ".", displayName != "..",
                !displayName.contains("/"), !displayName.contains("\\"),
                !displayName.unicodeScalars.contains(where: {
                    $0.properties.generalCategory == .control
                })
            else { throw WSSDocumentError.invalid(field + ".displayName") }
        }
        if let textureID {
            guard displayName != nil, (1...64).contains(textureID.utf8.count),
                textureID.allSatisfy({
                    $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_")
                })
            else { throw WSSDocumentError.invalid(field + ".textureID") }
        }
        try WSSNativeAssets.validatePath(image.asset)
        try WSSImageImporter.validateDimensions(image.width, image.height)
        guard image.encoding == "image", image.uvScale == [1, 1],
            image.filter == "linear", image.edge == "clamp", image.mipmapped,
            ["png", "jpg", "jpeg"].contains((image.asset as NSString).pathExtension.lowercased())
        else { throw WSSDocumentError.invalid(field) }
    }

    /// Logical RGBA8 bytes, including all levels down to 1x1, before device alignment.
    private static func mipChainBytes(_ image: WSSNativeImageDefinition) -> Int {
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

    private static func check(_ asset: WSSImageAsset, against image: WSSNativeImageDefinition)
        throws
    {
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
        for node in scene.layers {
            var images: [WSSNativeImageDefinition] = []
            switch node {
            case .musicNotes(let layer):
                try layer.surface?.validate()
                try layer.relief?.pattern?.validate()
                images = layer.storedImages
            case .text(let layer):
                try layer.surface?.validate()
                try layer.relief?.pattern?.validate()
                images = layer.storedImages
            default: break
            }
            for image in images {
                let id = WSSAssetID(value: image.asset)
                guard seen.insert(id).inserted else { continue }
                try Task.checkCancellation()
                budget += mipChainBytes(image)
                if scene.imageLayers.contains(where: { $0.asset == id }) {
                    budget -= image.width * image.height * 4
                }
                guard budget <= 128 * 1024 * 1024 else { throw WSSSceneError.decodedImageBudget }
                try autoreleasepool {
                    let asset = try assets.image(for: id)
                    try check(asset, against: image)
                    try onValidated(id, asset)
                }
            }
        }
    }
}
