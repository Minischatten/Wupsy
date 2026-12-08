import SwiftUI

private struct ManualContentWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat = 700
}
private struct ManualLinkActionKey: EnvironmentKey {
    static let defaultValue: (ManualLinkTarget) -> Void = { _ in }
}
private struct ManualHighlightKey: EnvironmentKey {
    static let defaultValue: ManualSearchTerms? = nil
}
private struct ManualLanguageKey: EnvironmentKey {
    static let defaultValue = ManualLanguage.en
}

extension EnvironmentValues {
    /// Width the current block may use, reduced by lists and quotes around it.
    var manualContentWidth: CGFloat {
        get { self[ManualContentWidthKey.self] }
        set { self[ManualContentWidthKey.self] = newValue }
    }
    /// Receives every activated navigable link; navigation itself is not part of the renderer.
    var manualLinkAction: (ManualLinkTarget) -> Void {
        get { self[ManualLinkActionKey.self] }
        set { self[ManualLinkActionKey.self] = newValue }
    }
    /// The terms of the active search, marked in every text of the reading area.
    var manualHighlight: ManualSearchTerms? {
        get { self[ManualHighlightKey.self] }
        set { self[ManualHighlightKey.self] = newValue }
    }
    var manualLanguage: ManualLanguage {
        get { self[ManualLanguageKey.self] }
        set { self[ManualLanguageKey.self] = newValue }
    }
}

/// Asks the reading area to scroll a block to the top. A new `serial` makes the request count
/// again even if the block is the same as before.
struct ManualScrollRequest: Equatable, Sendable {
    let serial: Int
    let block: Int
}

/// Shows one parsed guide. It holds no document data of its own beyond the value it is given;
/// dropping the view releases everything. The scale comes from `WupsyAppearanceScope`.
struct ManualDocumentView: View {
    let document: ManualDocument
    /// Scrolls to a block when a new request arrives; also applied when the view appears.
    var scrollRequest: ManualScrollRequest?
    /// Reports the block at the top of the reading area while the person scrolls.
    var onTopBlock: (Int) -> Void = { _ in }
    var onLink: (ManualLinkTarget) -> Void = { _ in }

    @Environment(\.wupsyMetrics) private var metrics
    @State private var topBlock: Int?

    var body: some View {
        GeometryReader { proxy in
            let width = ManualRenderStyle.contentWidth(
                available: proxy.size.width, scale: metrics.scale.factor)
            ScrollView(.vertical) {
                ManualBlockList(blocks: document.blocks, topLevel: true)
                    .frame(width: width, alignment: .leading)
                    .padding(.horizontal, metrics.points(ManualRenderStyle.pageInset))
                    .padding(.bottom, metrics.points(36))
                    .frame(maxWidth: .infinity)
            }
            .id(document.file)
            .accessibilityLabel(ManualText.reading.text(language: document.language))
            .scrollPosition(id: $topBlock, anchor: .top)
            .environment(\.manualContentWidth, width)
        }
        .background(WupsyTheme.background)
        .environment(\.manualLinkAction, onLink)
        .environment(\.manualLanguage, document.language)
        .onChange(of: topBlock) { _, block in
            if let block { onTopBlock(block) }
        }
        .task(id: scrollRequest) {
            guard let request = scrollRequest else { return }
            topBlock = request.block
            // The scroll view of a chapter that was just opened does not honor a position that
            // is set before its first layout; asking once more after it has been laid out
            // makes a jump into another chapter arrive.
            if request.block > 0 {
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard !Task.isCancelled else { return }
                topBlock = nil
                await Task.yield()
                topBlock = request.block
            }
        }
    }
}

/// A vertical run of blocks with the spacing the style prescribes.
struct ManualBlockList: View {
    let blocks: [ManualBlock]
    var topLevel = false
    var listDepth = 0
    @Environment(\.wupsyMetrics) private var metrics

    var body: some View {
        if topLevel {
            LazyVStack(alignment: .leading, spacing: 0) { rows }.scrollTargetLayout()
        } else {
            VStack(alignment: .leading, spacing: 0) { rows }
        }
    }

    private var rows: some View {
        ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
            ManualBlockView(block: block, listDepth: listDepth)
                // The first block carries the page's top margin, so a jump to the chapter
                // start keeps it.
                .padding(
                    .top,
                    metrics.points(
                        ManualRenderStyle.gap(
                            before: block, after: index > 0 ? blocks[index - 1] : nil)
                            + (topLevel && index == 0 ? ManualRenderStyle.pageTop : 0))
                )
                .id(index)
        }
    }
}

struct ManualBlockView: View {
    let block: ManualBlock
    let listDepth: Int
    @Environment(\.wupsyMetrics) private var metrics
    @Environment(\.manualLanguage) private var language

    var body: some View {
        switch block {
        case .heading(let level, _, let spans):
            ManualHeadingView(level: level, spans: spans)
        case .paragraph(let spans):
            ManualRichText(spans: spans, size: ManualRenderStyle.bodySize)
        case .list(let ordered, let start, let items):
            ManualListView(ordered: ordered, start: start, items: items, depth: listDepth)
        case .quote(let blocks):
            ManualQuoteView(blocks: blocks, listDepth: listDepth)
        case .table(let table):
            ManualTableView(table: table)
        }
    }
}

/// Styled, selectable text. Links report to the `manualLinkAction` of the environment.
struct ManualRichText: View {
    let spans: [ManualSpan]
    let size: CGFloat
    var weight: Font.Weight = .regular
    var color: Color = .primary
    var alignment: TextAlignment = .leading
    /// Set for headings: VoiceOver then finds a real heading of that level.
    var heading: AccessibilityHeadingLevel?
    /// Set for table cells: VoiceOver reads the column heading before the content.
    var accessibilityColumn: String?
    @Environment(\.wupsyMetrics) private var metrics
    @Environment(\.manualLinkAction) private var action
    @Environment(\.manualHighlight) private var highlight

    var body: some View {
        let styled = ManualInlineText.make(
            spans, size: metrics.points(size), weight: weight, color: color,
            highlight: highlight)
        let open = OpenURLAction { url in
            guard let target = styled.links[url] else { return .discarded }
            action(target)
            return .handled
        }
        Text(styled.text)
            .lineSpacing(metrics.points(ManualRenderStyle.lineSpacing))
            .multilineTextAlignment(alignment)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            // Selectable text would otherwise be a text area for VoiceOver (it has to be
            // entered and left again). VoiceOver gets plain text, links and headings instead;
            // the selection of the visible text is not affected.
            .accessibilityRepresentation {
                accessibleText(styled.text).environment(\.openURL, open)
            }
            .environment(\.openURL, open)
    }

    private func accessibleText(_ text: AttributedString) -> some View {
        // Always the same modifiers: a representation whose view type changes with the
        // content is not stable.
        Text(plainAccessibilityText(text))
            .accessibilityAddTraits(heading == nil ? [] : .isHeader)
            .accessibilityHeading(heading ?? .unspecified)
            .accessibilityHint(accessibilityColumn ?? "")
    }

    private func plainAccessibilityText(_ text: AttributedString) -> AttributedString {
        var plain = text
        plain.font = nil
        plain.backgroundColor = nil
        plain.foregroundColor = nil
        return plain
    }
}

struct ManualHeadingView: View {
    let level: Int
    let spans: [ManualSpan]
    @Environment(\.wupsyMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.points(9)) {
            ManualRichText(
                spans: spans, size: ManualRenderStyle.headingSize(level: level),
                weight: level >= 4 ? .semibold : .bold,
                color: level == 4 ? WupsyTheme.lavender : .primary,
                heading: Self.headingLevel(level))
            if level == 2 {
                Rectangle().fill(Color.white.opacity(0.12)).frame(height: metrics.points(1))
                    .accessibilityHidden(true)
            }
        }
    }

    static func headingLevel(_ level: Int) -> AccessibilityHeadingLevel {
        switch level {
        case 1: return .h1
        case 2: return .h2
        case 3: return .h3
        default: return .h4
        }
    }
}

struct ManualListView: View {
    let ordered: Bool
    let start: Int
    let items: [ManualListItem]
    let depth: Int
    @Environment(\.wupsyMetrics) private var metrics
    @Environment(\.manualContentWidth) private var contentWidth

    var body: some View {
        let marker = ManualRenderStyle.markerWidth(
            ordered: ordered, start: start, count: items.count)
        let indent = ManualRenderStyle.listIndent + marker + ManualRenderStyle.listMarkerGap
        VStack(alignment: .leading, spacing: metrics.points(ManualRenderStyle.itemGap(items))) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(
                    alignment: .firstTextBaseline,
                    spacing: metrics.points(ManualRenderStyle.listMarkerGap)
                ) {
                    Group {
                        if ordered {
                            Text("\(start + index).").monospacedDigit()
                        } else {
                            Text(ManualRenderStyle.bulletMarker(depth: depth))
                                .accessibilityHidden(true)
                        }
                    }
                    .font(.system(size: metrics.points(ManualRenderStyle.bodySize)))
                    .foregroundStyle(ordered ? Color.secondary : WupsyTheme.accent)
                    .frame(width: metrics.points(marker), alignment: .trailing)
                    ManualBlockList(blocks: item.blocks, listDepth: depth + 1)
                        .transformEnvironment(\.manualContentWidth) { width in
                            width = max(width - metrics.points(indent), 40)
                        }
                }
                .accessibilityElement(children: .contain)
            }
        }
        .padding(.leading, metrics.points(ManualRenderStyle.listIndent))
    }
}

struct ManualQuoteView: View {
    let blocks: [ManualBlock]
    let listDepth: Int
    @Environment(\.wupsyMetrics) private var metrics
    @Environment(\.manualLanguage) private var language

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Rectangle().fill(WupsyTheme.accent).frame(
                width: metrics.points(ManualRenderStyle.quoteBar)
            )
            .accessibilityHidden(true)
            ManualBlockList(blocks: blocks, listDepth: listDepth)
                .padding(metrics.points(ManualRenderStyle.quoteInset))
                .transformEnvironment(\.manualContentWidth) { width in
                    width = max(
                        width
                            - metrics.points(
                                ManualRenderStyle.quoteBar + 2 * ManualRenderStyle.quoteInset),
                        40)
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WupsyTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: metrics.points(6)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ManualText.quote.text(language: language))
    }
}
