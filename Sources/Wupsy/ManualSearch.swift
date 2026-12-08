import Foundation

/// Full-text search of the manual, on the parsed documents and never on the Markdown source.
///
/// The search text is folded (upper and lower case, diacritics, "ß" = "ss", runs of white
/// space = one space) and compared with the folded text of the visible words of every block.
/// Link destinations, heading ids and Markdown characters are not part of a block's plain
/// text, so they cannot produce a hit.
///
/// Logic, as documented in `docs/MANUAL.md`:
/// - Terms are separated by spaces; a term in quotation marks is a phrase.
/// - A section is a hit if **every** term or phrase occurs somewhere in it (heading or
///   content, AND). A phrase must occur in one block.
/// - Terms match inside words ("schnitt" finds "Ausschnitt").
/// - One hit per section: the heading and the blocks up to the next heading of any level.
enum ManualSearchFolding {
    typealias Folded = (scalars: [Unicode.Scalar], origin: [Int32])

    /// Folds a text. `origin[i]` is the offset of the Character that folded scalar `i` came
    /// from, so a match can be mapped back to the original text without string indices.
    static func fold(_ text: String) -> Folded {
        var cache: [Character: [Unicode.Scalar]] = [:]
        var scalars: [Unicode.Scalar] = []
        var origin: [Int32] = []
        scalars.reserveCapacity(text.utf8.count)
        origin.reserveCapacity(text.utf8.count)
        var offset: Int32 = 0
        var lastWasSpace = true  // also drops leading white space
        for character in text {
            let folded: [Unicode.Scalar]
            if let known = cache[character] {
                folded = known
            } else {
                if character.isWhitespace || character.isNewline {
                    folded = [" "]
                } else {
                    folded = Array(
                        String(character).folding(
                            options: [.caseInsensitive, .diacriticInsensitive], locale: nil
                        ).unicodeScalars)
                }
                cache[character] = folded
            }
            for scalar in folded {
                if scalar == " " {
                    if lastWasSpace { continue }
                    lastWasSpace = true
                } else {
                    lastWasSpace = false
                }
                scalars.append(scalar)
                origin.append(offset)
            }
            offset += 1
        }
        if scalars.last == " " {
            scalars.removeLast()
            origin.removeLast()
        }
        return (scalars, origin)
    }
}

/// The terms of one search query, folded.
struct ManualSearchTerms: Equatable, Sendable {
    let terms: [[Unicode.Scalar]]

    var isEmpty: Bool { terms.isEmpty }

    /// Splits the text typed into the search field. Spaces separate terms; text in straight or
    /// typographic quotation marks is one phrase. Leading and trailing spaces are ignored.
    static func parse(_ text: String) -> ManualSearchTerms {
        var pieces: [String] = []
        var current = ""
        var inPhrase = false
        func flush() {
            if !current.isEmpty { pieces.append(current) }
            current = ""
        }
        for character in text {
            if character == "\"" || character == "„" || character == "“" || character == "”" {
                flush()
                inPhrase.toggle()
            } else if character.isWhitespace && !inPhrase {
                flush()
            } else {
                current.append(character)
            }
        }
        flush()
        var seen = Set<[Unicode.Scalar]>()
        var terms: [[Unicode.Scalar]] = []
        for piece in pieces {
            let folded = ManualSearchFolding.fold(piece).scalars
            if !folded.isEmpty, seen.insert(folded).inserted { terms.append(folded) }
        }
        return ManualSearchTerms(terms: terms)
    }

    /// The character ranges of `text` that match any term, merged where they touch.
    func ranges(in text: String) -> [Range<Int>] {
        guard !isEmpty else { return [] }
        let folded = ManualSearchFolding.fold(text)
        return ranges(scalars: folded.scalars, origin: folded.origin)
    }

    func ranges(scalars: [Unicode.Scalar], origin: [Int32]) -> [Range<Int>] {
        var found: [Range<Int>] = []
        for term in terms {
            for range in Self.occurrences(of: term, in: scalars) {
                found.append(
                    Int(origin[range.lowerBound])..<(Int(origin[range.upperBound - 1]) + 1))
            }
        }
        return Self.merged(found)
    }

    /// Whether the term occurs at least once.
    func contains(termAt index: Int, in scalars: [Unicode.Scalar]) -> Bool {
        !Self.occurrences(of: terms[index], in: scalars, limit: 1).isEmpty
    }

    static func occurrences(of term: [Unicode.Scalar], in text: [Unicode.Scalar], limit: Int = .max)
        -> [Range<Int>]
    {
        guard let first = term.first, text.count >= term.count else { return [] }
        var result: [Range<Int>] = []
        var index = 0
        let last = text.count - term.count
        while index <= last {
            if text[index] == first {
                var matches = true
                var offset = 1
                while offset < term.count {
                    if text[index + offset] != term[offset] {
                        matches = false
                        break
                    }
                    offset += 1
                }
                if matches {
                    result.append(index..<(index + term.count))
                    if result.count >= limit { break }
                    index += term.count
                    continue
                }
            }
            index += 1
        }
        return result
    }

    static func merged(_ ranges: [Range<Int>]) -> [Range<Int>] {
        var result: [Range<Int>] = []
        for range in ranges.sorted(by: {
            ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound)
        }) {
            if let last = result.last, range.lowerBound <= last.upperBound {
                result[result.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                result.append(range)
            }
        }
        return result
    }
}

/// The searchable form of one language of the manual. It exists only while a search is open.
struct ManualSearchIndex: Sendable {
    struct Block: Sendable {
        /// Index into `ManualDocument.blocks`.
        let index: Int
        let text: String
        let folded: [Unicode.Scalar]
        let origin: [Int32]
    }

    struct Unit: Sendable {
        let chapterID: String
        let chapterTitle: String
        let chapterOrder: Int
        let sectionID: String
        let sectionTitle: String
        let level: Int
        /// The heading block first, then the content up to the next heading.
        let blocks: [Block]
    }

    let language: ManualLanguage
    let units: [Unit]

    /// `documents` are given in the order of the manual.
    init(language: ManualLanguage, documents: [ManualDocument]) {
        self.language = language
        var units: [Unit] = []
        for (order, document) in documents.enumerated() {
            var heading: (id: String, title: String, level: Int)?
            var blocks: [Block] = []
            func close() {
                guard let heading else { return }
                units.append(
                    Unit(
                        chapterID: document.chapterID, chapterTitle: document.title,
                        chapterOrder: order, sectionID: heading.id, sectionTitle: heading.title,
                        level: heading.level, blocks: blocks))
            }
            for (index, block) in document.blocks.enumerated() {
                if case .heading(let level, let id, let spans) = block {
                    close()
                    heading = (id, spans.plainText, level)
                    blocks = []
                }
                guard heading != nil else { continue }
                let text = block.plainText
                let folded = ManualSearchFolding.fold(text)
                blocks.append(
                    Block(index: index, text: text, folded: folded.scalars, origin: folded.origin))
            }
            close()
        }
        self.units = units
    }
}

/// One result: a section of a chapter in which every search term occurs.
struct ManualSearchHit: Equatable, Identifiable, Sendable {
    /// Where the best match is: in the chapter title, in a heading or in the content.
    enum Rank: Int, Sendable {
        case chapterTitle = 0
        case heading, content
    }

    let chapterID: String
    let chapterTitle: String
    let sectionID: String
    let sectionTitle: String
    let rank: Rank
    /// The block to scroll to: the heading, or the first block with a match.
    let block: Int
    let snippet: String
    /// Character ranges of `snippet` to highlight.
    let highlights: [Range<Int>]
    /// How often the terms occur in the section.
    let matchCount: Int

    var id: String { "\(chapterID)#\(sectionID)" }
}

enum ManualSearch {
    static let contextBefore = 44
    static let contextAfter = 120

    /// All hits, best first: chapter titles, then headings, then content; inside one rank in
    /// the order of the manual.
    static func search(_ terms: ManualSearchTerms, in index: ManualSearchIndex) -> [ManualSearchHit]
    {
        guard !terms.isEmpty else { return [] }
        var hits: [(order: Int, hit: ManualSearchHit)] = []
        for (position, unit) in index.units.enumerated() {
            guard let hit = hit(for: unit, terms: terms) else { continue }
            hits.append((position, hit))
        }
        return hits.sorted {
            ($0.hit.rank.rawValue, $0.order) < ($1.hit.rank.rawValue, $1.order)
        }.map(\.hit)
    }

    private static func hit(for unit: ManualSearchIndex.Unit, terms: ManualSearchTerms)
        -> ManualSearchHit?
    {
        guard let heading = unit.blocks.first else { return nil }
        // Every term must occur somewhere in the section.
        var inHeading = false
        for term in terms.terms.indices {
            let inThisHeading = terms.contains(termAt: term, in: heading.folded)
            if inThisHeading { inHeading = true }
            if !inThisHeading
                && !unit.blocks.dropFirst().contains(where: {
                    terms.contains(termAt: term, in: $0.folded)
                })
            {
                return nil
            }
        }
        var count = 0
        var firstContent: (block: ManualSearchIndex.Block, ranges: [Range<Int>])?
        for block in unit.blocks {
            let ranges = terms.ranges(scalars: block.folded, origin: block.origin)
            guard !ranges.isEmpty else { continue }
            count += ranges.count
            if block.index != heading.index, firstContent == nil {
                firstContent = (block, ranges)
            }
        }
        let rank: ManualSearchHit.Rank =
            inHeading ? (unit.level == 1 ? .chapterTitle : .heading) : .content
        let source: (text: String, ranges: [Range<Int>])
        let target: Int
        if let firstContent {
            source = (firstContent.block.text, firstContent.ranges)
            target = inHeading ? heading.index : firstContent.block.index
        } else if let next = unit.blocks.dropFirst().first {
            // Only the heading matches: show how the section begins.
            source = (next.text, [])
            target = heading.index
        } else {
            source = ("", [])
            target = heading.index
        }
        let excerpt = snippet(text: source.text, ranges: source.ranges)
        return ManualSearchHit(
            chapterID: unit.chapterID, chapterTitle: unit.chapterTitle,
            sectionID: unit.sectionID, sectionTitle: unit.sectionTitle, rank: rank,
            block: target, snippet: excerpt.text, highlights: excerpt.highlights,
            matchCount: count)
    }

    /// A short piece of the text around the first match, on one line, with the ranges to
    /// highlight. Offsets are Character offsets, so no string index outlives its string.
    static func snippet(text: String, ranges: [Range<Int>]) -> (
        text: String, highlights: [Range<Int>]
    ) {
        var characters = Array(text).map { $0.isNewline ? " " : $0 }
        guard !characters.isEmpty else { return ("", []) }
        let first = ranges.first
        var start = max((first?.lowerBound ?? 0) - contextBefore, 0)
        var end = min((first?.upperBound ?? 0) + contextAfter, characters.count)
        if first == nil { end = min(contextBefore + contextAfter, characters.count) }
        // Start and end at word borders.
        if start > 0, let space = characters[start...].firstIndex(of: " "),
            space < (first?.lowerBound ?? end)
        {
            start = space + 1
        }
        if end < characters.count, let space = characters[..<end].lastIndex(of: " "),
            space > max(start, first?.upperBound ?? start)
        {
            end = space
        }
        characters = Array(characters[start..<end])
        var prefix = 0
        var result = String(characters)
        if start > 0 {
            result = "…" + result
            prefix = 1
        }
        if end < Array(text).count { result += "…" }
        let highlights = ranges.compactMap { range -> Range<Int>? in
            let lower = max(range.lowerBound, start)
            let upper = min(range.upperBound, end)
            guard lower < upper else { return nil }
            return (lower - start + prefix)..<(upper - start + prefix)
        }
        return (result, highlights)
    }
}
