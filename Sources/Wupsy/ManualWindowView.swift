import SwiftUI

/// The content of the manual window: toolbar on top, chapters on the left, the guide in the
/// middle and the outline of the chapter on the right. Every size goes through
/// `WupsyMetrics`, so the window follows the global interface size like the other windows.
struct ManualWindowView: View {
    @ObservedObject var session: ManualSession
    @ObservedObject var assistance: ManualAssistance
    @Environment(\.wupsyMetrics) private var metrics

    var body: some View {
        GeometryReader { proxy in
            let layout = ManualWindowLayout.resolve(
                width: proxy.size.width, scale: metrics.scale.factor,
                wantsChapters: session.showsChapters, wantsOutline: session.showsOutline)
            let placement = ManualWindowLayout.resultsPlacement(
                searching: session.isSearching, showsChapters: layout.showsChapters,
                hidden: session.resultsHidden)
            VStack(spacing: 0) {
                ManualToolbar(session: session, layout: layout)
                ManualDivider(vertical: false)
                HStack(spacing: 0) {
                    if layout.showsChapters {
                        // While a search is active the results take the place of the chapters.
                        Group {
                            if placement == .sidebar {
                                ManualSearchResultsPanel(session: session)
                            } else {
                                ManualChapterSidebar(session: session)
                            }
                        }
                        .frame(width: metrics.points(ManualWindowLayout.chaptersWidth))
                        // Tab goes through one column after the other, not from row to row
                        // across all three.
                        .focusSection()
                        ManualDivider(vertical: true)
                    }
                    reading.focusSection()
                    if layout.showsOutline {
                        ManualDivider(vertical: true)
                        ManualOutlineSidebar(session: session)
                            .frame(width: metrics.points(ManualWindowLayout.outlineWidth))
                            .focusSection()
                    }
                }
                // Without the chapter sidebar the results float over the reading area; the
                // person's sidebar choice is not touched.
                .overlay(alignment: .topLeading) {
                    if placement == .floating {
                        floatingResults(in: proxy.size)
                    }
                }
            }
        }
        .background(WupsyTheme.background)
        .environment(\.manualLanguage, session.language)
        .environment(\.manualHighlight, session.searchTerms)
        .modifier(ManualSearchAnnouncement(session: session))
    }

    private func floatingResults(in size: CGSize) -> some View {
        let margin = metrics.points(8)
        return ManualSearchResultsPanel(session: session, floating: true)
            .frame(
                width: min(
                    metrics.points(ManualWindowLayout.chaptersWidth + 70), size.width - 2 * margin),
                height: session.searchHits.isEmpty
                    ? metrics.points(64)
                    : min(max(size.height - metrics.points(86), 140), metrics.points(480))
            )
            .clipShape(RoundedRectangle(cornerRadius: metrics.points(9)))
            .overlay(
                RoundedRectangle(cornerRadius: metrics.points(9)).stroke(
                    Color.white.opacity(0.18), lineWidth: metrics.points(1))
            )
            .shadow(color: .black.opacity(0.45), radius: metrics.points(14), y: metrics.points(5))
            .padding(margin)
    }

    @ViewBuilder private var reading: some View {
        if let document = session.document {
            ManualDocumentView(
                document: document, scrollRequest: session.scrollRequest,
                loadsWholeChapter: assistance.needsWholeChapter,
                guidesVoiceOver: assistance.voiceOver,
                onTopBlock: { session.topBlockChanged($0) }, onLink: { session.open($0) }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack {
                if session.loadFailed {
                    Text(ManualText.loadFailed.text(language: session.language))
                        .wupsyFont(size: 13).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).wupsyPadding(.all, 24)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct ManualDivider: View {
    let vertical: Bool
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let thickness = 1 / max(displayScale, 1)
        Rectangle().fill(WupsyTheme.border)
            .frame(width: vertical ? thickness : nil, height: vertical ? nil : thickness)
            .accessibilityHidden(true)
    }
}

// MARK: Toolbar

private struct ManualToolbar: View {
    @ObservedObject var session: ManualSession
    let layout: ManualWindowLayout.Result
    @Environment(\.wupsyMetrics) private var metrics

    var body: some View {
        let language = session.language
        HStack(spacing: metrics.points(6)) {
            ManualToolbarButton(
                symbol: "sidebar.left", on: layout.showsChapters,
                label: (session.showsChapters ? ManualText.hideChapters : .showChapters)
                    .text(language: language),
                enabled: layout.canShowChapters || session.showsChapters,
                disabledHelp: ManualText.noRoom.text(language: language)
            ) { session.showsChapters.toggle() }
            Spacer().frame(width: metrics.points(8))
            ManualToolbarButton(
                symbol: "chevron.left", on: false,
                label: ManualText.back.text(language: language), enabled: session.canGoBack,
                disabledHelp: ManualText.back.text(language: language)
            ) { session.goBack() }
            ManualToolbarButton(
                symbol: "chevron.right", on: false,
                label: ManualText.forward.text(language: language), enabled: session.canGoForward,
                disabledHelp: ManualText.forward.text(language: language)
            ) { session.goForward() }
            Spacer(minLength: metrics.points(8))
            ManualSearchField(session: session)
                .frame(
                    minWidth: metrics.points(120), idealWidth: metrics.points(240),
                    maxWidth: metrics.points(280))
            Spacer().frame(width: metrics.points(8))
            Picker(
                ManualText.language.text(language: language),
                selection: Binding(get: { session.language }, set: { session.setLanguage($0) })
            ) {
                Text("DE").tag(ManualLanguage.de)
                Text("EN").tag(ManualLanguage.en)
            }
            .pickerStyle(.segmented).labelsHidden()
            .frame(width: metrics.points(104))
            .help(ManualText.language.text(language: language))
            Spacer().frame(width: metrics.points(8))
            ManualToolbarButton(
                symbol: "sidebar.right", on: layout.showsOutline,
                label: (session.showsOutline ? ManualText.hideOutline : .showOutline)
                    .text(language: language),
                enabled: layout.canShowOutline || session.showsOutline,
                disabledHelp: ManualText.noRoom.text(language: language)
            ) { session.showsOutline.toggle() }
        }
        .wupsyPadding(.horizontal, 12).wupsyPadding(.vertical, 7)
        .background(WupsyTheme.surface)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ManualText.toolbar.text(language: language))
    }
}

private struct ManualToolbarButton: View {
    let symbol: String
    let on: Bool
    let label: String
    let enabled: Bool
    let disabledHelp: String
    let action: () -> Void
    @Environment(\.wupsyMetrics) private var metrics
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .wupsyFont(size: 14, weight: .medium)
                .foregroundStyle(on ? WupsyTheme.lavender : Color.primary.opacity(0.85))
                .frame(width: metrics.target(34), height: metrics.target(30))
                .background(
                    RoundedRectangle(cornerRadius: metrics.points(7))
                        .fill(
                            on
                                ? WupsyTheme.accent.opacity(0.2)
                                : Color.white.opacity(hovering && enabled ? 0.09 : 0))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .onHover { hovering = $0 }
        .help(enabled ? label : disabledHelp)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: Sidebars

/// One row of a sidebar. The selected row is marked by a bar, a tint and a heavier weight, not
/// by color alone. Long names wrap instead of being cut off.
private struct ManualSidebarRow: View {
    let title: String
    let selected: Bool
    var indent: CGFloat = 0
    var size: CGFloat = 13
    var weight: Font.Weight = .regular
    let action: () -> Void
    @Environment(\.wupsyMetrics) private var metrics
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Rectangle().fill(selected ? WupsyTheme.accent : .clear)
                    .frame(width: metrics.points(3))
                Text(title)
                    .wupsyFont(size: size, weight: selected ? .semibold : weight)
                    .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.82))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, metrics.points(11 + indent))
                    .padding(.trailing, metrics.points(10))
                    .padding(.vertical, metrics.points(7))
            }
            .background(
                selected
                    ? WupsyTheme.accent.opacity(0.16) : Color.white.opacity(hovering ? 0.06 : 0)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ManualSidebarHeader: View {
    let text: String
    @Environment(\.wupsyMetrics) private var metrics

    var body: some View {
        Text(text.uppercased())
            .wupsyFont(size: 10, weight: .semibold).tracking(metrics.points(1.4))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, metrics.points(14))
            .padding(.top, metrics.points(16)).padding(.bottom, metrics.points(5))
            .accessibilityAddTraits(.isHeader)
    }
}

private struct ManualChapterSidebar: View {
    @ObservedObject var session: ManualSession

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(session.manifest.groups, id: \.id) { group in
                        ManualSidebarHeader(
                            text: session.manifest.title(of: group, language: session.language))
                        ForEach(group.chapters, id: \.id) { chapter in
                            let title = session.title(of: chapter.id)
                            if !title.isEmpty {
                                ManualSidebarRow(
                                    title: title, selected: chapter.id == session.chapterID
                                ) { session.navigate(chapter: chapter.id) }
                                .id(chapter.id)
                            }
                        }
                    }
                }
                .padding(.bottom, 16)
            }
            .onChange(of: session.chapterID) { _, id in proxy.scrollTo(id) }
        }
        .background(WupsyTheme.surface)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ManualText.chapters.text(language: session.language))
    }
}

private struct ManualOutlineSidebar: View {
    @ObservedObject var session: ManualSession

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ManualSidebarHeader(
                        text: ManualText.onThisPage.text(language: session.language))
                    if let document = session.document {
                        ForEach(ManualOutline.items(of: document)) { item in
                            ManualSidebarRow(
                                title: item.title, selected: item.id == session.activeSection,
                                indent: item.level == 3 ? 14 : 0,
                                size: item.level == 3 ? 12 : 13,
                                weight: item.level == 1 ? .semibold : .regular
                            ) { session.navigate(section: item.id) }
                            .id(item.id)
                        }
                    }
                }
                .padding(.bottom, 16)
            }
            // Keeps the highlighted section in view without moving the list otherwise.
            .onChange(of: session.activeSection) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
        .background(WupsyTheme.surface)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ManualText.onThisPage.text(language: session.language))
    }
}
