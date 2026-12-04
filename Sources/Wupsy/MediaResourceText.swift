import Foundation

/// Reasons a normal image or GIF is refused, in the language of the interface.
enum MediaText: String, CaseIterable {
    case undecodable = "media.undecodable"
    case invalidDimensions = "media.invalidDimensions"
    case imageTooLarge = "media.imageTooLarge"
    case gifTooLarge = "media.gifTooLarge"
    case truncated = "media.truncated"

    func localized(language: String? = nil) -> String {
        Localization.string(
            key: rawValue, language: language.map(RuntimeText.presentationLanguage))
    }
}

extension MediaResourceError {
    func localized(language: String? = nil) -> String {
        let language = language.map(RuntimeText.presentationLanguage)
        let locale = language.map(Locale.init(identifier:)) ?? .current
        func tooLarge(
            _ text: MediaText, _ width: Int, _ height: Int, _ limit: MediaResourceLimit
        ) -> String {
            let numbers = [width, height, limit.maximumPixels, limit.maximumSide].map {
                $0.formatted(.number.locale(locale))
            }
            return String(
                format: text.localized(language: language), locale: locale,
                arguments: numbers.map { $0 as CVarArg })
        }
        switch self {
        case .undecodable: return MediaText.undecodable.localized(language: language)
        case .invalidDimensions: return MediaText.invalidDimensions.localized(language: language)
        case .imageTooLarge(let width, let height):
            return tooLarge(.imageTooLarge, width, height, .image)
        case .gifTooLarge(let width, let height):
            return tooLarge(.gifTooLarge, width, height, .gifCanvas)
        case .gifFrameCount:
            return RuntimeText.gifFrames.format(
                Int64(MediaResourceLimit.maximumGIFFrames), language: language)
        case .truncated: return MediaText.truncated.localized(language: language)
        }
    }
}
