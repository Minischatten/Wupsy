import AppKit

/// Column widths of a table, computed from the text instead of the window.
///
/// Columns keep their natural width while the table fits. Otherwise the space is shared
/// between the columns, long text columns getting more. Columns never become narrower than
/// a readable minimum; when even those do not fit, the table is wider than the text column
/// and the view scrolls that one table horizontally. Text is never scaled down.
enum ManualTableSizing {
    struct Column: Equatable {
        /// Width of the longest unwrapped line, without cell insets.
        var ideal: CGFloat
        /// Width of the longest word, without cell insets.
        var longestWord: CGFloat
    }

    struct Result: Equatable {
        var widths: [CGFloat]
        var overflows: Bool
        var total: CGFloat { widths.reduce(0, +) }
    }

    /// `inset` is the horizontal cell padding on one side, `floor` the readable minimum
    /// for a column that is naturally wider.
    static func widths(columns: [Column], available: CGFloat, inset: CGFloat, floor: CGFloat)
        -> Result
    {
        let ideals = columns.map { $0.ideal + 2 * inset }
        let minimums = zip(columns, ideals).map { column, ideal in
            min(max(column.longestWord + 2 * inset, floor), ideal)
        }
        let totalIdeal = ideals.reduce(0, +)
        let totalMinimum = minimums.reduce(0, +)
        if totalIdeal <= available { return Result(widths: ideals, overflows: false) }
        if totalMinimum <= available {
            let spare = available - totalMinimum
            let wanted = totalIdeal - totalMinimum
            let widths = zip(minimums, ideals).map { minimum, ideal in
                minimum + (ideal - minimum) * spare / wanted
            }
            return Result(widths: widths, overflows: false)
        }
        return Result(widths: minimums, overflows: true)
    }

    // MARK: Measuring

    /// Measures spans with the fonts the view uses. `size` is the final font size in points.
    static func measure(_ spans: [ManualSpan], size: CGFloat, bold: Bool) -> Column {
        var ideal: CGFloat = 0
        var line: CGFloat = 0
        var longestWord: CGFloat = 0
        for span in spans {
            let font = font(for: span, size: size, bold: bold)
            let lines = span.text.split(separator: "\n", omittingEmptySubsequences: false)
            for (index, part) in lines.enumerated() {
                if index > 0 {
                    ideal = max(ideal, line)
                    line = 0
                }
                line += width(String(part), font)
                for word in part.split(whereSeparator: { $0 == " " }) {
                    longestWord = max(longestWord, width(String(word), font))
                }
            }
        }
        ideal = max(ideal, line)
        return Column(ideal: ceil(ideal * 1.03), longestWord: ceil(longestWord * 1.03))
    }

    private static func width(_ text: String, _ font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    private static func font(for span: ManualSpan, size: CGFloat, bold: Bool) -> NSFont {
        if span.code {
            return NSFont.monospacedSystemFont(
                ofSize: size * ManualRenderStyle.codeScale, weight: span.bold ? .bold : .regular)
        }
        return NSFont.systemFont(ofSize: size, weight: bold || span.bold ? .bold : .regular)
    }
}
