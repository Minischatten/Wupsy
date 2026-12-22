import Foundation

/// Texts of the automatic check that the update window uses as well.
enum UpdateText: String, CaseIterable {
    case automatic, checkNow, available, availableDetail, current, currentDetail
    case failed, network, download, close

    func text(language: String? = nil) -> String {
        Localization.string(key: "updates." + rawValue, language: language)
    }
    func format(_ values: CVarArg..., language: String? = nil) -> String {
        String(
            format: text(language: language),
            locale: language.map(Locale.init(identifier:)) ?? .current,
            arguments: values)
    }
}
