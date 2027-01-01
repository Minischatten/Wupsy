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
private struct ManualReadingOrderKey: EnvironmentKey {
    static let defaultValue = 0.0
}
private struct ManualBlockIndexKey: EnvironmentKey {
    static let defaultValue = 0
}
private struct ManualLinkFocusKey: EnvironmentKey {
    static let defaultValue = ManualLinkFocus()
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
    /// Accessibility sort priority of the current block, up to 1 more for its parts. Without it
    /// SwiftUI orders the elements of a chapter by their lower edge, which puts links before the
    /// paragraph they belong to.
    var manualReadingOrder: Double {
        get { self[ManualReadingOrderKey.self] }
        set { self[ManualReadingOrderKey.self] = newValue }
    }
    /// The block of the chapter the current view belongs to.
    var manualBlockIndex: Int {
        get { self[ManualBlockIndexKey.self] }
        set { self[ManualBlockIndexKey.self] = newValue }
    }
    var manualLinkFocus: ManualLinkFocus {
        get { self[ManualLinkFocusKey.self] }
        set { self[ManualLinkFocusKey.self] = newValue }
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
    /// Builds all blocks at once instead of while scrolling. VoiceOver and keyboard navigation
    /// can only reach what exists.
    var loadsWholeChapter = false
    /// Moves VoiceOver to the start of a chapter that replaces another one, and names it.
    var guidesVoiceOver = false
    /// Reports the block at the top of the reading area while the person scrolls.
    var onTopBlock: (Int) -> Void = { _ in }
    var onLink: (ManualLinkTarget) -> Void = { _ in }

    private struct ScrollTask: Equatable {
        let request: ManualScrollRequest?
        let loadsWholeChapter: Bool
    }

    @Environment(\.wupsyMetrics) private var metrics
    @State private var topBlock: Int?
    /// The last block that was at the top; survives a change of the loading.
    @State private var lastTopBlock: Int?
    @State private var handledRequest: ManualScrollRequest?
    /// The last request whose block is at the top. Until the current one has arrived the scroll
    /// view can still report the block of the chapter before, so no position is passed on.
    @State private var arrivedRequest: ManualScrollRequest?
    @State private var shownFile: String?
    @State private var chapterChanged = false
    @State private var openedWithKeyboard = false
    /// A focus stop without a link, only for the moment after Return opened another chapter: Tab
    /// goes on in the new text instead of starting over in the toolbar.
    @State private var offersStart = false
    @FocusState private var startFocused: Bool
    @AccessibilityFocusState private var voiceOverBlock: Int?

    var body: some View {
        GeometryReader { proxy in
            let width = ManualRenderStyle.contentWidth(
                available: proxy.size.width, scale: metrics.scale.factor)
            ScrollView(.vertical) {
                ManualBlockList(
                    blocks: document.blocks, topLevel: true, lazy: !loadsWholeChapter,
                    voiceOverBlock: $voiceOverBlock
                )
                .frame(width: width, alignment: .leading)
                .padding(.horizontal, metrics.points(ManualRenderStyle.pageInset))
                .padding(.bottom, metrics.points(36))
                .frame(maxWidth: .infinity)
            }
            .id(document.file)
            .accessibilityLabel(ManualText.reading.text(language: document.language))
            .scrollPosition(id: $topBlock, anchor: .top)
            .environment(\.manualContentWidth, width)
            .environment(
                \.manualLinkFocus,
                ManualLinkFocus(
                    focused: { block in
                        // Only scrolling by the person is reported. The keyboard focus is a
                        // reading position too: for the outline, and for coming back.
                        topBlock = nil
                        report(block)
                    },
                    willOpenWithKeyboard: { openedWithKeyboard = true }))
        }
        .overlay(alignment: .topLeading) {
            if offersStart {
                Color.clear.frame(width: 1, height: 1)
                    .focusable(interactions: .activate).focused($startFocused)
                    .focusEffectDisabled().accessibilityHidden(true).allowsHitTesting(false)
            }
        }
        .background(WupsyTheme.background)
        .environment(\.manualLinkAction, onLink)
        .environment(\.manualLanguage, document.language)
        .onChange(of: topBlock) { _, block in
            guard let block else { return }
            report(block)
        }
        .onChange(of: startFocused) { _, now in if !now { offersStart = false } }
        .task(id: ScrollTask(request: scrollRequest, loadsWholeChapter: loadsWholeChapter)) {
            await scroll()
        }
    }

    private func report(_ block: Int) {
        guard arrivedRequest == scrollRequest else { return }
        lastTopBlock = block
        onTopBlock(block)
    }

    private func scroll() async {
        guard let request = scrollRequest else { return }
        if shownFile != document.file {
            chapterChanged = shownFile != nil
            shownFile = document.file
        }
        // Without a new request only the loading has changed: stay where the person reads.
        let block = request == handledRequest ? lastTopBlock ?? request.block : request.block
        handledRequest = request
        lastTopBlock = block
        topBlock = block
        // The scroll view of a chapter that was just opened does not honor a position that
        // is set before its first layout; asking once more after it has been laid out
        // makes a jump into another chapter arrive. This includes the chapter start:
        // otherwise the new chapter opens at the block of the last section jump.
        try? await Task.sleep(nanoseconds: 150_000_000)
        guard !Task.isCancelled else { return }
        topBlock = nil
        await Task.yield()
        topBlock = block
        await Task.yield()
        guard !Task.isCancelled else { return }
        arrivedRequest = request
        await arrive(at: block)
    }

    /// After a change of chapter the elements of the old one are gone. The keyboard focus and
    /// VoiceOver continue in the new text instead of on something that no longer exists.
    private func arrive(at block: Int) async {
        guard chapterChanged else {
            openedWithKeyboard = false
            return
        }
        if openedWithKeyboard {
            offersStart = true
            await Task.yield()
            startFocused = true
        }
        openedWithKeyboard = false
        if guidesVoiceOver {
            voiceOverBlock = nil
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard !Task.isCancelled else { return }
            voiceOverBlock = block
            // Queued behind the text VoiceOver starts to read at its new place.
            NSAccessibility.post(
                element: NSApp as Any, notification: .announcementRequested,
                userInfo: [
                    .announcement: Self.arrivalText(document),
                    .priority: NSAccessibilityPriorityLevel.medium.rawValue,
                ])
        }
        chapterChanged = false
    }

    /// Names the reading area and the chapter it now shows.
    static func arrivalText(_ document: ManualDocument) -> String {
        ManualText.reading.text(language: document.language) + ", " + document.title
    }
}

/// A vertical run of blocks with the spacing the style prescribes.
struct ManualBlockList: View {
    let blocks: [ManualBlock]
    var topLevel = false
    var lazy = true
    var listDepth = 0
    var voiceOverBlock: AccessibilityFocusState<Int?>.Binding?
    @Environment(\.wupsyMetrics) private var metrics

    var body: some View {
        if topLevel, lazy {
            LazyVStack(alignment: .leading, spacing: 0) { rows }.scrollTargetLayout()
        } else if topLevel {
            VStack(alignment: .leading, spacing: 0) { rows }.scrollTargetLayout()
        } else {
            VStack(alignment: .leading, spacing: 0) { rows }
        }
    }

    private var rows: some View {
        ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
            ManualBlockView(block: block, listDepth: listDepth)
                .environment(\.manualReadingOrder, Double(blocks.count - index))
                .transformEnvironment(\.manualBlockIndex) { if topLevel { $0 = index } }
                .modifier(ManualVoiceOverTarget(focus: voiceOverBlock, block: index))
                .modifier(
                    ManualTextWithLinksGroup(
                        isActive: topLevel && ManualRichText.hasTextAndLinks(block),
                        order: Double(blocks.count - index))
                )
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

private struct ManualVoiceOverTarget: ViewModifier {
    let focus: AccessibilityFocusState<Int?>.Binding?
    let block: Int

    func body(content: Content) -> some View {
        if let focus {
            content.accessibilityFocused(focus, equals: block)
        } else {
            content
        }
    }
}

/// VoiceOver walks through a scroll area by the vertical middle of its elements, whatever their
/// order is. A paragraph would come between its own links. Within a group the order counts.
private struct ManualTextWithLinksGroup: ViewModifier {
    let isActive: Bool
    let order: Double

    func body(content: Content) -> some View {
        if isActive {
            content.accessibilityElement(children: .contain).accessibilitySortPriority(order)
        } else {
            content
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
/// For the keyboard and VoiceOver every link is an element of its own (`ManualLinkElements`).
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
    @Environment(\.manualReadingOrder) private var order
    @Environment(\.manualLanguage) private var language

    var body: some View {
        let styled = ManualInlineText.make(
            spans, size: metrics.points(size), weight: weight, color: color,
            highlight: highlight)
        let items = ManualLinkItem.items(in: spans)
        // A text that is nothing but a link would be read twice.
        let onlyLink = heading == nil && Self.isOnlyLink(spans, items)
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
            // entered and left again). VoiceOver gets plain text and headings instead; the
            // selection of the visible text is not affected. The links follow as elements of
            // their own, because links inside a text can neither be focused nor pressed.
            .accessibilityRepresentation { accessibleText(styled.text) }
            .accessibilityHidden(onlyLink)
            .accessibilitySortPriority(order + 0.9)
            .environment(\.openURL, open)
            .overlay(alignment: .topLeading) {
                if !items.isEmpty {
                    GeometryReader { proxy in
                        ManualLinkElements(
                            items: items,
                            rects: ManualLinkGeometry.rects(
                                of: items, in: spans, size: metrics.points(size),
                                weight: nativeWeight,
                                lineSpacing: metrics.points(ManualRenderStyle.lineSpacing),
                                alignment: nativeAlignment, width: proxy.size.width),
                            column: accessibilityColumn)
                    }
                }
            }
    }

    private static func isOnlyLink(_ spans: [ManualSpan], _ items: [ManualLinkItem]) -> Bool {
        items.count == 1 && items[0].text == spans.map(\.text).joined()
    }

    /// Whether the block is a text that consists of several elements for VoiceOver.
    static func hasTextAndLinks(_ block: ManualBlock) -> Bool {
        switch block {
        case .heading(_, _, let spans): return !ManualLinkItem.items(in: spans).isEmpty
        case .paragraph(let spans):
            let items = ManualLinkItem.items(in: spans)
            return !items.isEmpty && !isOnlyLink(spans, items)
        default: return false
        }
    }

    private var nativeWeight: NSFont.Weight {
        switch weight {
        case .bold: return .bold
        case .semibold: return .semibold
        default: return .regular
        }
    }

    private var nativeAlignment: NSTextAlignment {
        switch alignment {
        case .leading: return .left
        case .center: return .center
        case .trailing: return .right
        }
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
        plain.link = nil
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
    @Environment(\.manualReadingOrder) private var order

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
                                .accessibilitySortPriority(Double(item.blocks.count + 1))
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
                .accessibilitySortPriority(
                    order + Double(items.count - index) / Double(items.count + 1))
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
    @Environment(\.manualReadingOrder) private var order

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
        .accessibilitySortPriority(order)
    }
}
