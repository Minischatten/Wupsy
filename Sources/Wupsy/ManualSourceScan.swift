import Foundation

/// A cheap line-based pass over the Markdown source. It finds elements the parser result
/// would hide (rules, HTML) and counts what must survive parsing (links, table rows), so a
/// silent loss of content becomes an error instead of a partial result.
struct ManualSourceScan {
    struct Finding: Equatable {
        let element: String
        let line: Int
    }

    private(set) var unsupported: [Finding] = []
    private var tableRows = 0
    private var destinations = Set<String>()

    init(_ markdown: String) {
        let lines = markdown.split(separator: "\n", omittingEmptySubsequences: false)
        for (offset, substring) in lines.enumerated() {
            let line = String(substring)
            let number = offset + 1
            func flag(_ element: String) {
                unsupported.append(Finding(element: element, line: number))
            }
            if Self.matches(line, #"^ {0,3}(`{3,}|~{3,})"#) { flag("code block") }
            if Self.matches(line, #"^ {0,3}([-*_])( *\1){2,} *$"#) { flag("thematic break") }
            if Self.matches(line, #"^ {0,3}<[A-Za-z/!?]"#) { flag("HTML block") }
            if Self.matches(line, #"^ {0,3}\[[^\]]+\]:\s*\S"#) { flag("link reference definition") }
            if Self.matches(line, #"^\s*([-*+]|\d+[.)])\s+\[[ xX]\]\s"#) { flag("task list") }
            let text = Self.withoutCode(line)
            if text.contains("![") { flag("image") }
            if Self.matches(text, #"\[\^[^\]]+\]"#) { flag("footnote") }
            if Self.matches(text, #"<(?!https?:)/?[A-Za-z][^>]*>"#) { flag("inline HTML") }
            if text.contains("~~") { flag("strikethrough") }
            if line.drop(while: { $0 == " " }).hasPrefix("|") {
                let rest = line.filter { !"|:- \t".contains($0) }
                if !(rest.isEmpty && line.contains("-")) { tableRows += 1 }
            }
            for destination in Self.destinations(in: text) {
                destinations.insert(destination.removingPercentEncoding ?? destination)
            }
        }
    }

    /// Fails when parsing dropped table rows or links that the source contains.
    func verify(blocks: [ManualBlock], file: String) throws {
        let parsedRows = blocks.map(\.tableRowCount).reduce(0, +)
        let parsedDestinations = Set(
            blocks.flatMap(\.links).map { $0.destination.removingPercentEncoding ?? $0.destination }
        )
        guard parsedRows == tableRows else {
            throw ManualError.parse(
                file: file, "table rows in source \(tableRows), after parsing \(parsedRows)")
        }
        let lost = destinations.subtracting(parsedDestinations)
        guard lost.isEmpty else {
            throw ManualError.parse(file: file, "links lost while parsing: \(lost.sorted())")
        }
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func withoutCode(_ line: String) -> String {
        line.replacingOccurrences(
            of: #"(`+)[^`]+?\1"#, with: "", options: .regularExpression)
    }

    private static func destinations(in text: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: #"\]\(([^)\s]+)(?:\s+"[^"]*")?\)"#)
        else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return expression.matches(in: text, range: range).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
    }
}
