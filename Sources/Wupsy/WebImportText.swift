import AppKit

/// Texts of the web project checks and of their confirmation.
enum WebImportText: String, CaseIterable {
    case entryLimit = "web.entryLimit"
    case depthLimit = "web.depthLimit"
    case incompatiblePath = "web.incompatiblePath"
    case nameCollision = "web.nameCollision"
    case finderAlias = "web.finderAlias"
    case insufficientSpace = "web.insufficientSpace"
    case sourceChanged = "web.sourceChanged"
    case cancelled = "web.cancelled"
    case confirmTitle = "web.confirmTitle"
    case confirmMessage = "web.confirmMessage"
    case confirmMessageOne = "web.confirmMessageOne"
    case confirmImport = "web.confirmImport"
    case confirmCancel = "web.confirmCancel"

    func localized(language: String? = nil) -> String {
        Localization.string(
            key: rawValue, language: language.map(RuntimeText.presentationLanguage))
    }
    func format(_ arguments: CVarArg..., language: String? = nil) -> String {
        String(
            format: localized(language: language), locale: Self.locale(language),
            arguments: arguments)
    }
    static func locale(_ language: String?) -> Locale {
        language.map { Locale(identifier: RuntimeText.presentationLanguage($0)) } ?? .current
    }
    static func count(_ value: Int, language: String? = nil) -> String {
        value.formatted(.number.locale(locale(language)))
    }
    /// Binary units, since the limits are binary.
    static func size(_ bytes: Int64, language: String? = nil) -> String {
        let (unit, name): (Double, String) =
            bytes >= 1 << 30
            ? (1_073_741_824, "GiB") : bytes >= 1 << 20 ? (1_048_576, "MiB") : (1_024, "KiB")
        let value = (Double(bytes) / unit).formatted(
            .number.precision(.fractionLength(0...1)).locale(locale(language)))
        return value + " " + name
    }
}

extension WebImportError {
    func localized(language: String? = nil) -> String {
        switch self {
        case .entryLimit:
            return WebImportText.entryLimit.format(
                WebImportText.count(WebImportLimits.maximumEntries, language: language),
                language: language)
        case .depthLimit(let path):
            return WebImportText.depthLimit.format(
                WebImportText.count(WebImportLimits.maximumDepth, language: language), path,
                language: language)
        case .incompatiblePath(let path):
            return WebImportText.incompatiblePath.format(path, language: language)
        case .nameCollision(let path):
            return WebImportText.nameCollision.format(path, language: language)
        case .finderAlias(let path):
            return WebImportText.finderAlias.format(path, language: language)
        case .insufficientSpace(let required, let available):
            return WebImportText.insufficientSpace.format(
                WebImportText.size(required, language: language),
                WebImportText.size(available, language: language), language: language)
        case .sourceChanged: return WebImportText.sourceChanged.localized(language: language)
        case .cancelled(let name):
            return WebImportText.cancelled.format(name, language: language)
        }
    }
}

extension WebImportConfirmation {
    func message(language: String? = nil) -> String {
        let size = WebImportText.size(bytes, language: language)
        return files == 1
            ? WebImportText.confirmMessageOne.format(name, size, language: language)
            : WebImportText.confirmMessage.format(
                name, WebImportText.count(files, language: language), size, language: language)
    }

    @MainActor func alert(language: String? = nil) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = WebImportText.confirmTitle.localized(language: language)
        alert.informativeText = message(language: language)
        alert.addButton(withTitle: WebImportText.confirmImport.localized(language: language))
        alert.addButton(withTitle: WebImportText.confirmCancel.localized(language: language))
            .keyEquivalent = "\u{1b}"
        return alert
    }

    @MainActor static func ask(_ confirmation: WebImportConfirmation) -> Bool {
        confirmation.alert().runModal() == .alertFirstButtonReturn
    }
}
