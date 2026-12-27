import SwiftUI

/// A table with content-based column widths. A table that cannot fit scrolls horizontally on
/// its own; the surrounding document never does.
struct ManualTableView: View {
    let table: ManualTable
    @Environment(\.wupsyMetrics) private var metrics
    @Environment(\.manualContentWidth) private var contentWidth
    @Environment(\.manualLanguage) private var language
    @Environment(\.manualReadingOrder) private var order

    private var allRows: [[[ManualSpan]]] { [table.header] + table.rows }

    var body: some View {
        let sizing = columnSizing()
        let grid = gridView(widths: sizing.widths)
        Group {
            if sizing.overflows {
                ScrollView(.horizontal, showsIndicators: true) { grid }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            } else {
                grid
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            ManualText.tableSummary(
                rows: allRows.count, columns: table.header.count, language: language)
        )
        .accessibilitySortPriority(order)
    }

    private func columnSizing() -> ManualTableSizing.Result {
        let size = metrics.points(ManualRenderStyle.bodySize)
        var columns = [ManualTableSizing.Column](
            repeating: .init(ideal: 0, longestWord: 0), count: table.header.count)
        for (rowIndex, row) in allRows.enumerated() {
            for (column, cell) in row.enumerated() where column < columns.count {
                let measured = ManualTableSizing.measure(cell, size: size, bold: rowIndex == 0)
                columns[column].ideal = max(columns[column].ideal, measured.ideal)
                columns[column].longestWord = max(columns[column].longestWord, measured.longestWord)
            }
        }
        return ManualTableSizing.widths(
            columns: columns, available: contentWidth,
            inset: metrics.points(ManualRenderStyle.tableCellInsetX),
            floor: metrics.points(ManualRenderStyle.tableMinimumColumn))
    }

    private func gridView(widths: [CGFloat]) -> some View {
        let line = Color.white.opacity(0.14)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(allRows.enumerated()), id: \.offset) { rowIndex, row in
                if rowIndex > 0 {
                    Rectangle().fill(line).frame(
                        height: metrics.points(ManualRenderStyle.tableLine))
                }
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(widths.enumerated()), id: \.offset) { column, width in
                        if column > 0 {
                            Rectangle().fill(line).frame(
                                width: metrics.points(ManualRenderStyle.tableLine))
                        }
                        cell(
                            row.indices.contains(column) ? row[column] : [], header: rowIndex == 0,
                            column: column, width: width
                        )
                        .environment(\.manualReadingOrder, Double(widths.count - column))
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .background(rowIndex == 0 ? WupsyTheme.surface : Color.clear)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(
                    ManualText.tableRow(rowIndex, of: allRows.count, language: language))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: metrics.points(6)).stroke(
                line, lineWidth: metrics.points(1))
        )
        .clipShape(RoundedRectangle(cornerRadius: metrics.points(6)))
    }

    private func cell(_ spans: [ManualSpan], header: Bool, column: Int, width: CGFloat) -> some View
    {
        let alignment =
            table.alignments.indices.contains(column) ? table.alignments[column] : .leading
        return ManualRichText(
            spans: spans, size: ManualRenderStyle.bodySize, weight: header ? .semibold : .regular,
            alignment: alignment.textAlignment,
            accessibilityColumn: header
                ? nil
                : columnHeading(column).map {
                    ManualText.tableColumn($0, language: language)
                }
        )
        .padding(.horizontal, metrics.points(ManualRenderStyle.tableCellInsetX))
        .padding(.vertical, metrics.points(ManualRenderStyle.tableCellInsetY))
        .frame(width: width, alignment: alignment.frameAlignment)
        // Tab goes by the place on the page: without this a link in the second line of a cell
        // would come after the links of the cells beside it.
        .focusSection()
    }

    /// The text of the column heading, for the cells below it.
    private func columnHeading(_ column: Int) -> String? {
        table.header.indices.contains(column) ? table.header[column].plainText : nil
    }
}

extension ManualAlignment {
    var textAlignment: TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
    var frameAlignment: Alignment {
        switch self {
        case .leading: return .topLeading
        case .center: return .top
        case .trailing: return .topTrailing
        }
    }
}
