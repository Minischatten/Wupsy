import Foundation

/// Turns the Markdown of one guide into `ManualDocument`, using only Foundation.
///
/// The parser refuses what the manual cannot show (code blocks, images, raw HTML, rules,
/// footnotes, task lists, strikethrough) and what would silently lose content. It never
/// returns a partial result.
struct ManualParser: Sendable {
    let manifest: ManualManifest

    private final class Node {
        let kind: PresentationIntent.Kind
        let identity: Int
        var children: [Node] = []
        var spans: [ManualSpan] = []
        init(kind: PresentationIntent.Kind, identity: Int) {
            self.kind = kind
            self.identity = identity
        }
    }

    func parse(markdown: String, file: String) throws -> ManualDocument {
        guard let known = manifest.chapter(file: file) else {
            throw ManualError.file(file, "not listed in manual.json")
        }
        let scan = ManualSourceScan(markdown)
        if let first = scan.unsupported.first {
            throw ManualError.unsupported(file: file, element: first.element, line: first.line)
        }
        let attributed: AttributedString
        do {
            attributed = try AttributedString(
                markdown: markdown,
                options: .init(interpretedSyntax: .full, failurePolicy: .throwError))
        } catch {
            throw ManualError.parse(file: file, error.localizedDescription)
        }
        let resolver = ManualLinkResolver(
            manifest: manifest, chapterID: known.chapter.id, language: known.language)
        let root = Node(kind: .paragraph, identity: -1)
        for run in attributed.runs {
            guard let intent = run.presentationIntent, !intent.components.isEmpty else {
                throw ManualError.unsupported(
                    file: file, element: "text outside a block", line: nil)
            }
            var parent = root
            for component in intent.components.reversed() {
                if let last = parent.children.last, last.identity == component.identity {
                    parent = last
                } else {
                    let node = Node(kind: component.kind, identity: component.identity)
                    parent.children.append(node)
                    parent = node
                }
            }
            parent.spans.append(try span(run, in: attributed, resolver: resolver, file: file))
        }
        var blocks = try root.children.map { try block($0, top: true, file: file) }
        let titles = blocks.compactMap { block -> String? in
            if case .heading(_, _, let spans) = block { return spans.plainText }
            return nil
        }
        let identifiers = ManualAnchor.unique(titles)
        var next = 0
        for index in blocks.indices {
            if case .heading(let level, _, let spans) = blocks[index] {
                blocks[index] = .heading(level: level, id: identifiers[next], spans: spans)
                next += 1
            }
        }
        try scan.verify(blocks: blocks, file: file)
        let sections = Self.sections(of: blocks)
        guard let title = sections.first(where: { $0.level == 1 })?.title, !title.isEmpty else {
            throw ManualError.parse(file: file, "no level-1 heading")
        }
        return ManualDocument(
            chapterID: known.chapter.id, language: known.language, file: file, title: title,
            blocks: blocks, sections: sections)
    }

    // MARK: Inline

    private func span(
        _ run: AttributedString.Runs.Run, in text: AttributedString, resolver: ManualLinkResolver,
        file: String
    ) throws -> ManualSpan {
        if run.imageURL != nil {
            throw ManualError.unsupported(file: file, element: "image", line: nil)
        }
        var piece = ManualSpan(text: String(text[run.range].characters))
        if let intent = run.inlinePresentationIntent {
            let allowed: InlinePresentationIntent = [
                .emphasized, .stronglyEmphasized, .code, .softBreak, .lineBreak,
            ]
            guard intent.subtracting(allowed).isEmpty else {
                throw ManualError.unsupported(
                    file: file, element: "inline style \(intent.rawValue)", line: nil)
            }
            piece.bold = intent.contains(.stronglyEmphasized)
            piece.italic = intent.contains(.emphasized)
            piece.code = intent.contains(.code)
            if intent.contains(.softBreak) { piece.text = " " }
            if intent.contains(.lineBreak) { piece.text = "\n" }
        }
        if let url = run.link {
            let destination = url.relativeString
            piece.link = ManualLink(
                destination: destination, target: resolver.classify(destination))
        }
        return piece
    }

    private static func merged(_ spans: [ManualSpan]) -> [ManualSpan] {
        var result: [ManualSpan] = []
        for span in spans {
            if var last = result.last, last.bold == span.bold, last.italic == span.italic,
                last.code == span.code, last.link == span.link
            {
                last.text += span.text
                result[result.count - 1] = last
            } else {
                result.append(span)
            }
        }
        return result
    }

    // MARK: Blocks

    private func block(_ node: Node, top: Bool, file: String) throws -> ManualBlock {
        func refuse(_ element: String) -> ManualError {
            .unsupported(file: file, element: element, line: nil)
        }
        switch node.kind {
        case .header(let level):
            guard top else { throw refuse("heading inside a list or quote") }
            guard (1...4).contains(level), node.children.isEmpty else {
                throw refuse("heading level \(level)")
            }
            return .heading(level: level, id: "", spans: Self.merged(node.spans))
        case .paragraph:
            return .paragraph(Self.merged(node.spans))
        case .orderedList, .unorderedList:
            var ordered = false
            if case .orderedList = node.kind { ordered = true }
            var start = 1
            if ordered, case .listItem(let ordinal)? = node.children.first?.kind { start = ordinal }
            let items = try node.children.map { item -> ManualListItem in
                guard case .listItem = item.kind else { throw refuse("list structure") }
                var blocks = try item.children.map { try block($0, top: false, file: file) }
                if !item.spans.isEmpty { blocks.insert(.paragraph(Self.merged(item.spans)), at: 0) }
                return ManualListItem(blocks: blocks)
            }
            return .list(ordered: ordered, start: start, items: items)
        case .blockQuote:
            return .quote(try node.children.map { try block($0, top: false, file: file) })
        case .table(let columns):
            return .table(try table(node, columns: columns, file: file))
        case .codeBlock: throw refuse("code block")
        case .thematicBreak: throw refuse("thematic break")
        default: throw refuse("block outside its container")
        }
    }

    private func table(
        _ node: Node, columns: [PresentationIntent.TableColumn], file: String
    ) throws -> ManualTable {
        func cells(_ row: Node) throws -> [[ManualSpan]] {
            var result = [[ManualSpan]](repeating: [], count: columns.count)
            for cell in row.children {
                guard case .tableCell(let column) = cell.kind, column < columns.count else {
                    throw ManualError.unsupported(file: file, element: "table cell", line: nil)
                }
                result[column] = Self.merged(cell.spans)
            }
            return result
        }
        var header: [[ManualSpan]] = []
        var rows: [[[ManualSpan]]] = []
        for row in node.children {
            switch row.kind {
            case .tableHeaderRow: header = try cells(row)
            case .tableRow: rows.append(try cells(row))
            default: throw ManualError.unsupported(file: file, element: "table row", line: nil)
            }
        }
        let alignments = columns.map { column -> ManualAlignment in
            switch column.alignment {
            case .center: return .center
            case .right: return .trailing
            default: return .leading
            }
        }
        return ManualTable(alignments: alignments, header: header, rows: rows)
    }

    private static func sections(of blocks: [ManualBlock]) -> [ManualSection] {
        var sections: [ManualSection] = []
        for (index, block) in blocks.enumerated() {
            guard case .heading(let level, let id, let spans) = block else { continue }
            let end =
                blocks[(index + 1)...].firstIndex { next in
                    if case .heading(let nextLevel, _, _) = next { return nextLevel <= level }
                    return false
                } ?? blocks.count
            sections.append(
                ManualSection(id: id, level: level, title: spans.plainText, blocks: index..<end))
        }
        return sections
    }
}
