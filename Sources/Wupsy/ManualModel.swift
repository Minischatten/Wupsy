import Foundation

/// Where a Markdown link of a guide leads, decided without touching the file system.
enum ManualLinkTarget: Equatable, Sendable {
    /// `#anchor` inside the same guide.
    case sameDocument(anchor: String)
    /// Another chapter of the manual, in the language of the file that was named.
    case chapter(id: String, language: ManualLanguage, anchor: String?)
    /// The other language version of the current chapter, for example `[Deutsch](X.md)`.
    case otherLanguage(language: ManualLanguage, anchor: String?)
    /// A file of the repository outside the manual. It is shown as plain text, never opened.
    case technical(path: String)
    /// An `http` or `https` address. The manual itself makes no network access; only `https`
    /// can be handed to the default browser, see `browserURL`.
    case external(url: String)
    case invalid(ManualLinkProblem)

    /// Whether the link leads to a place in the manual.
    var isNavigable: Bool {
        switch self {
        case .sameDocument, .chapter, .otherLanguage: return true
        case .technical, .external, .invalid: return false
        }
    }

    /// The address to open in the default browser; nil for everything except complete `https`
    /// addresses, which then stays plain text.
    var browserURL: URL? {
        guard case .external(let address) = self, let url = URL(string: address),
            url.scheme?.lowercased() == "https", url.host()?.isEmpty == false
        else { return nil }
        return url
    }
}

enum ManualLinkProblem: Equatable, Sendable {
    case empty
    case emptyAnchor
    case unsafePath
    case absolutePath
    case unsupportedScheme(String)
    case leavesRepository
    case unknownGuideFile(String)
    case unknownAnchor(String)
}

struct ManualLink: Equatable, Sendable {
    /// The destination exactly as written in Markdown.
    let destination: String
    let target: ManualLinkTarget
}

struct ManualSpan: Equatable, Sendable {
    var text: String
    var bold = false
    var italic = false
    var code = false
    var link: ManualLink?
}

enum ManualAlignment: Equatable, Sendable {
    case leading
    case center
    case trailing
}

struct ManualTable: Equatable, Sendable {
    let alignments: [ManualAlignment]
    let header: [[ManualSpan]]
    let rows: [[[ManualSpan]]]
}

struct ManualListItem: Equatable, Sendable {
    let blocks: [ManualBlock]
}

/// The block elements that occur in the guides. Anything else is refused by the parser.
indirect enum ManualBlock: Equatable, Sendable {
    case heading(level: Int, id: String, spans: [ManualSpan])
    case paragraph([ManualSpan])
    /// `start` is the number of the first item of a numbered list (1 for bullet lists).
    case list(ordered: Bool, start: Int, items: [ManualListItem])
    case quote([ManualBlock])
    case table(ManualTable)

    /// Text without markup, for search results and for anchors.
    var plainText: String {
        switch self {
        case .heading(_, _, let spans), .paragraph(let spans): return spans.plainText
        case .list(_, _, let items):
            return items.map { $0.blocks.map(\.plainText).joined(separator: "\n") }
                .joined(separator: "\n")
        case .quote(let blocks): return blocks.map(\.plainText).joined(separator: "\n")
        case .table(let table):
            let rows = [table.header] + table.rows
            return rows.map { $0.map(\.plainText).joined(separator: " | ") }.joined(separator: "\n")
        }
    }
}

extension Array where Element == ManualSpan {
    var plainText: String { map(\.text).joined() }
}

/// A heading and the blocks up to the next heading of the same or a higher level.
struct ManualSection: Equatable, Sendable {
    /// The GitHub-compatible anchor of the heading, unique inside the document.
    let id: String
    let level: Int
    let title: String
    /// Indices into `ManualDocument.blocks`, starting with the heading itself.
    let blocks: Range<Int>
}

struct ManualDocument: Equatable, Sendable {
    let chapterID: String
    let language: ManualLanguage
    let file: String
    /// The first level-1 heading.
    let title: String
    let blocks: [ManualBlock]
    let sections: [ManualSection]

    func section(anchor: String) -> ManualSection? { sections.first { $0.id == anchor } }

    func plainText(of section: ManualSection) -> String {
        blocks[section.blocks].map(\.plainText).joined(separator: "\n")
    }

    /// Every link of the document in reading order.
    var links: [ManualLink] { blocks.flatMap(\.links) }
}

extension ManualBlock {
    /// Every link inside the block in reading order.
    var links: [ManualLink] {
        switch self {
        case .heading(_, _, let spans), .paragraph(let spans): return spans.compactMap(\.link)
        case .list(_, _, let items): return items.flatMap { $0.blocks.flatMap(\.links) }
        case .quote(let blocks): return blocks.flatMap(\.links)
        case .table(let table):
            return ([table.header] + table.rows).flatMap { $0.flatMap { $0.compactMap(\.link) } }
        }
    }

    /// Table rows including header rows, for comparison with the source.
    var tableRowCount: Int {
        switch self {
        case .heading, .paragraph: return 0
        case .list(_, _, let items):
            return items.flatMap(\.blocks).map(\.tableRowCount).reduce(0, +)
        case .quote(let blocks): return blocks.map(\.tableRowCount).reduce(0, +)
        case .table(let table): return 1 + table.rows.count
        }
    }

    /// Numbers that describe the structure without any language-dependent text.
    var structure: [Int] {
        switch self {
        case .heading: return [1]
        case .paragraph: return [2]
        case .list(let ordered, _, let items):
            return [3, ordered ? 1 : 0, items.count]
                + items.flatMap { $0.blocks.flatMap(\.structure) }
        case .quote(let blocks): return [4, blocks.count] + blocks.flatMap(\.structure)
        case .table(let table): return [5, table.header.count, table.rows.count]
        }
    }
}

/// GitHub-compatible heading anchors, so the same links work on GitHub and in the manual.
enum ManualAnchor {
    static func slug(_ text: String) -> String {
        var result = ""
        for character in text.lowercased() {
            if character.isLetter || character.isNumber || character == "-" || character == "_" {
                result.append(character)
            } else if character == " " {
                result.append("-")
            }
        }
        return result
    }

    /// Slugs for headings in order; repeated slugs get `-1`, `-2`, … like on GitHub.
    static func unique(_ titles: [String]) -> [String] {
        var seen: [String: Int] = [:]
        return titles.map { title in
            let base = slug(title)
            let count = seen[base, default: 0]
            seen[base] = count + 1
            return count == 0 ? base : "\(base)-\(count)"
        }
    }
}
