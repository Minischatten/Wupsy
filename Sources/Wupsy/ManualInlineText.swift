import SwiftUI

/// Builds the styled text of a block of spans. The only place that decides how bold, italic,
/// code and links look, so a later search highlight has one place to extend.
enum ManualInlineText {
    static let linkScheme = "wupsy-manual"

    struct Styled {
        var text: AttributedString
        /// Link URLs handed to SwiftUI and what they stand for. Only links that lead to a place
        /// in the manual or open in the browser appear.
        var links: [URL: ManualLinkTarget]
    }

    static func make(
        _ spans: [ManualSpan], size: CGFloat, weight: Font.Weight = .regular,
        color: Color = .primary, linkColor: Color = WupsyTheme.lavender,
        highlight: ManualSearchTerms? = nil
    ) -> Styled {
        var result = AttributedString()
        var links: [URL: ManualLinkTarget] = [:]
        for span in spans {
            var piece = AttributedString(span.text)
            var font: Font
            if span.code {
                font = .system(
                    size: size * ManualRenderStyle.codeScale, weight: span.bold ? .bold : weight,
                    design: .monospaced)
                piece.backgroundColor = Color.white.opacity(0.09)
            } else {
                font = .system(size: size, weight: span.bold ? .bold : weight)
            }
            if span.italic { font = font.italic() }
            piece.font = font
            piece.foregroundColor = color
            if let link = span.link, link.target.isNavigable || link.target.browserURL != nil,
                let url = URL(string: "\(linkScheme)://link/\(links.count)")
            {
                links[url] = link.target
                piece.link = url
                piece.foregroundColor = linkColor
                piece.underlineStyle = .single
            }
            result += piece
        }
        if let highlight, !highlight.isEmpty { markMatches(of: highlight, in: &result) }
        return Styled(text: result, links: links)
    }

    /// Marks the matches of a search with a background. Only the background changes, never the
    /// font, so size, line height and table widths stay as they are. Matches are found in the
    /// joined text, so a term may run across differently formatted spans.
    static func markMatches(of terms: ManualSearchTerms, in text: inout AttributedString) {
        let ranges = terms.ranges(in: String(text.characters))
        guard !ranges.isEmpty else { return }
        let indices = Array(text.characters.indices) + [text.endIndex]
        for range in ranges where range.upperBound < indices.count {
            text[indices[range.lowerBound]..<indices[range.upperBound]].backgroundColor =
                searchHighlight
        }
    }

    static let searchHighlight = Color(red: 0.98, green: 0.74, blue: 0.2).opacity(0.5)
}
