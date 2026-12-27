import Foundation

/// Texts of the manual's reading view and window. They follow the language of the manual,
/// not the app language; only the menu entries that open the manual use the app language.
enum ManualText: String, CaseIterable {
    case tableSummary = "manual.table.summary"
    case quote = "manual.quote"
    case windowTitle = "manual.window.windowTitle"
    case openFailed = "manual.window.openFailed"
    case back = "manual.window.back"
    case forward = "manual.window.forward"
    case showChapters = "manual.window.showChapters"
    case hideChapters = "manual.window.hideChapters"
    case showOutline = "manual.window.showOutline"
    case hideOutline = "manual.window.hideOutline"
    case noRoom = "manual.window.noRoom"
    case language = "manual.window.language"
    case chapters = "manual.window.chapters"
    case onThisPage = "manual.window.onThisPage"
    case loadFailed = "manual.window.loadFailed"
    case reading = "manual.window.reading"
    case toolbar = "manual.window.toolbar"
    case opensInBrowser = "manual.link.opensInBrowser"
    case tableHeaderRow = "manual.table.headerRow"
    case tableRow = "manual.table.row"
    case tableColumn = "manual.table.column"
    case searchPlaceholder = "manual.search.placeholder"
    case searchClear = "manual.search.clear"
    case searchResults = "manual.search.results"
    case searchCountOne = "manual.search.count.one"
    case searchCountOther = "manual.search.count.other"
    case searchNone = "manual.search.none"
    case searchPreparing = "manual.search.preparing"
    case searchHide = "manual.search.hide"
    case searchMatchesOne = "manual.search.matches.one"
    case searchMatchesOther = "manual.search.matches.other"

    func text(language: ManualLanguage) -> String {
        Localization.string(key: rawValue, language: language.rawValue)
    }

    /// In the language of the app, for menu entries and alerts outside the manual window.
    var appText: String { Localization.string(key: rawValue) }

    static func tableSummary(rows: Int, columns: Int, language: ManualLanguage) -> String {
        String(
            format: ManualText.tableSummary.text(language: language),
            locale: Locale(identifier: language.rawValue), rows, columns)
    }

    static func resultCount(_ count: Int, language: ManualLanguage) -> String {
        String(
            format: (count == 1 ? searchCountOne : searchCountOther).text(language: language),
            locale: Locale(identifier: language.rawValue), count)
    }

    static func matchCount(_ count: Int, language: ManualLanguage) -> String {
        String(
            format: (count == 1 ? searchMatchesOne : searchMatchesOther).text(language: language),
            locale: Locale(identifier: language.rawValue), count)
    }

    static func noResults(for query: String, language: ManualLanguage) -> String {
        String(format: searchNone.text(language: language), query)
    }

    /// "Row 3 of 13" for VoiceOver; the first row of a table is its header row.
    static func tableRow(_ index: Int, of count: Int, language: ManualLanguage) -> String {
        if index == 0 { return tableHeaderRow.text(language: language) }
        return String(
            format: tableRow.text(language: language),
            locale: Locale(identifier: language.rawValue),
            index + 1, count)
    }

    /// Read after a cell: which column heading belongs to it.
    static func tableColumn(_ heading: String, language: ManualLanguage) -> String {
        String(format: tableColumn.text(language: language), heading)
    }
}
