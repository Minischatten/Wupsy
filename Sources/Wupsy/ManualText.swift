import Foundation

/// Texts of the manual's reading view (accessibility labels). They follow the language of
/// the manual document, not the app language.
enum ManualText: String, CaseIterable {
    case tableSummary = "manual.table.summary"
    case quote = "manual.quote"

    func text(language: ManualLanguage) -> String {
        Localization.string(key: rawValue, language: language.rawValue)
    }

    static func tableSummary(rows: Int, columns: Int, language: ManualLanguage) -> String {
        String(
            format: ManualText.tableSummary.text(language: language),
            locale: Locale(identifier: language.rawValue), rows, columns)
    }
}
