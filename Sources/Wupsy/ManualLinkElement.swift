import AppKit
import SwiftUI

/// One link of a text block, as the keyboard and VoiceOver use it.
struct ManualLinkItem: Equatable {
    let target: ManualLinkTarget
    /// The visible text of the link.
    var text: String
    /// Where that text is in the block, in UTF-16 units.
    var range: NSRange

    /// What VoiceOver says: a web link also tells that it leaves the manual.
    func label(language: ManualLanguage) -> String {
        target.browserURL == nil
            ? text : text + ", " + ManualText.opensInBrowser.text(language: language)
    }

    /// The links of a block in reading order. A link whose text is formatted in several ways is
    /// still one link.
    static func items(in spans: [ManualSpan]) -> [ManualLinkItem] {
        var items: [ManualLinkItem] = []
        var position = 0
        for span in spans {
            let length = (span.text as NSString).length
            defer { position += length }
            guard let target = span.link?.target, target.isNavigable || target.browserURL != nil
            else { continue }
            if let last = items.last, last.target == target, NSMaxRange(last.range) == position {
                items[items.count - 1].text += span.text
                items[items.count - 1].range.length += length
            } else {
                items.append(
                    ManualLinkItem(
                        target: target, text: span.text,
                        range: NSRange(location: position, length: length)))
            }
        }
        return items
    }
}

/// Finds out where links are inside a wrapped text block. SwiftUI does not tell on macOS 14, so
/// the block is laid out once more with the fonts and the width of the visible text.
enum ManualLinkGeometry {
    /// The rectangles of each link, one per line it touches.
    static func rects(
        of items: [ManualLinkItem], in spans: [ManualSpan], size: CGFloat, weight: NSFont.Weight,
        lineSpacing: CGFloat, alignment: NSTextAlignment, width: CGFloat
    ) -> [[CGRect]] {
        guard width > 0 else { return items.map { _ in [] } }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        paragraph.alignment = alignment
        let text = NSMutableAttributedString()
        for span in spans {
            text.append(
                NSAttributedString(
                    string: span.text,
                    attributes: [
                        .font: font(for: span, size: size, weight: weight),
                        .paragraphStyle: paragraph,
                    ]))
        }
        let storage = NSTextStorage(attributedString: text)
        let manager = NSLayoutManager()
        // Exactly the width of the view: with any other a word may wrap in one of them only.
        let container = NSTextContainer(
            size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        let characters = text.string as NSString
        func isSpace(_ index: Int) -> Bool { characters.character(at: index) == 0x20 }
        return items.map { item in
            var rects: [CGRect] = []
            let glyphs = manager.glyphRange(
                forCharacterRange: item.range, actualCharacterRange: nil)
            manager.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, line, _ in
                var part = NSIntersectionRange(line, glyphs)
                // The space at which a line wraps is not drawn.
                while part.length > 0,
                    isSpace(manager.characterIndexForGlyph(at: NSMaxRange(part) - 1))
                { part.length -= 1 }
                guard part.length > 0 else { return }
                var rect = manager.boundingRect(forGlyphRange: part, in: container)
                rect.origin.y = used.minY
                // The last line has no spacing below it.
                let isLast = NSMaxRange(line) >= manager.numberOfGlyphs
                rect.size.height = used.height - (isLast ? 0 : lineSpacing)
                rects.append(rect)
            }
            return rects
        }
    }

    private static func font(for span: ManualSpan, size: CGFloat, weight: NSFont.Weight) -> NSFont {
        var font =
            span.code
            ? NSFont.monospacedSystemFont(
                ofSize: size * ManualRenderStyle.codeScale, weight: span.bold ? .bold : weight)
            : NSFont.systemFont(ofSize: size, weight: span.bold ? .bold : weight)
        if span.italic {
            font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        }
        return font
    }
}

/// What links need from the reading area around them.
struct ManualLinkFocus {
    /// A link of the given block has got the keyboard focus.
    var focused: (Int) -> Void = { _ in }
    /// A link is opened with Return; the focus must not get lost with the old chapter.
    var willOpenWithKeyboard: () -> Void = {}
}

/// The links of one text block as elements of their own, above the visible text: one stop for
/// Tab, opened with Return, and one pressable link for VoiceOver. They are invisible until they
/// have the keyboard focus and never take part in mouse handling, so clicking links and
/// selecting text work on the text below as before.
struct ManualLinkElements: View {
    let items: [ManualLinkItem]
    let rects: [[CGRect]]
    /// The heading of the table column, if the text is a table cell.
    let column: String?
    @Environment(\.manualReadingOrder) private var order

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                ManualLinkElement(
                    item: item, rects: rects.indices.contains(index) ? rects[index] : [],
                    column: column,
                    order: order + 0.8 * Double(items.count - index) / Double(items.count))
            }
        }
        .allowsHitTesting(false)
    }
}

private struct ManualLinkElement: View {
    let item: ManualLinkItem
    let rects: [CGRect]
    let column: String?
    let order: Double
    @Environment(\.wupsyMetrics) private var metrics
    @Environment(\.manualLinkAction) private var action
    @Environment(\.manualLinkFocus) private var focus
    @Environment(\.manualBlockIndex) private var block
    @Environment(\.manualLanguage) private var language
    @FocusState private var focused: Bool
    private static let revealMargin: CGFloat = 28
    private static let minimumLeading: CGFloat = 1

    var body: some View {
        // Tab and VoiceOver go by the place of the elements, not by their order in the view. So
        // the element is where the link begins: a rectangle around all lines of a wrapped link
        // would begin at the left edge, cover its neighbors and be sorted among them wrongly.
        let frame = rects.first ?? .zero
        // A link at the start of a line would tie with the paragraph, which has to come first.
        let leading = max(frame.minX, Self.minimumLeading)
        ZStack(alignment: .topLeading) {
            if focused {
                let all = rects.dropFirst().reduce(frame) { $0.union($1) }
                ManualLinkReveal(margin: metrics.points(Self.revealMargin))
                    .frame(width: all.width, height: all.height)
                    .offset(x: all.minX, y: all.minY)
                    .accessibilityHidden(true)
                ForEach(Array(rects.enumerated()), id: \.offset) { _, rect in highlight(rect) }
            }
            Color.clear
                .frame(width: max(frame.maxX - leading, 1), height: max(frame.height, 1))
                .focusable(interactions: .activate)
                .focused($focused)
                .focusEffectDisabled()
                .onKeyPress(.return) {
                    focus.willOpenWithKeyboard()
                    action(item.target)
                    return .handled
                }
                .accessibilityElement()
                .accessibilityLabel(item.label(language: language))
                .accessibilityHint(column ?? "")
                .accessibilityAddTraits(.isLink)
                .accessibilityAction { action(item.target) }
                .accessibilitySortPriority(order)
                .padding(.leading, leading)
                .padding(.top, max(frame.minY, 0))
        }
        .onChange(of: focused) { _, now in if now { focus.focused(block) } }
    }

    private func highlight(_ rect: CGRect) -> some View {
        let margin = metrics.points(2)
        let shape = RoundedRectangle(cornerRadius: metrics.points(4))
        return shape.fill(WupsyTheme.accent.opacity(0.3))
            .overlay(shape.strokeBorder(WupsyTheme.lavender, lineWidth: metrics.points(2)))
            .frame(width: rect.width + 2 * margin, height: rect.height + 2 * margin)
            .offset(x: rect.minX - margin, y: rect.minY - margin)
            .accessibilityHidden(true)
    }
}

/// Exists while a link has the keyboard focus and scrolls it into view, with some room above and
/// below so the highlight is not cut off. A SwiftUI scroll target with that room would enlarge the
/// frame of the table row or list item around it, and with it the cursor of VoiceOver.
private struct ManualLinkReveal: NSViewRepresentable {
    let margin: CGFloat

    func makeNSView(context: Context) -> RevealView { RevealView(margin: margin) }
    func updateNSView(_ view: RevealView, context: Context) {}

    final class RevealView: NSView {
        private let margin: CGFloat

        init(margin: CGFloat) {
            self.margin = margin
            super.init(frame: .zero)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            // The size and place are set right after this.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil else { return }
                self.scrollToVisible(self.bounds.insetBy(dx: 0, dy: -self.margin))
            }
        }
    }
}
