import SwiftUI

/// Builds the styled text of a block of spans. The only place that decides how bold, italic,
/// code and links look, so a later search highlight has one place to extend.
enum ManualInlineText {
    static let linkScheme = "wupsy-manual"

    struct Styled {
        var text: AttributedString
        /// Link URLs handed to SwiftUI and what they stand for. Only navigable links appear.
        var links: [URL: ManualLinkTarget]
    }

    static func make(
        _ spans: [ManualSpan], size: CGFloat, weight: Font.Weight = .regular,
        color: Color = .primary, linkColor: Color = WupsyTheme.lavender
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
            if let link = span.link, link.target.isNavigable,
                let url = URL(string: "\(linkScheme)://link/\(links.count)")
            {
                links[url] = link.target
                piece.link = url
                piece.foregroundColor = linkColor
                piece.underlineStyle = .single
            }
            result += piece
        }
        return Styled(text: result, links: links)
    }
}
