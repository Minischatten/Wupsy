import AppKit
import SwiftUI

/// Marks the search field and the results. A click there keeps the focus in the field, a click
/// anywhere else ends it (`ManualNSWindow`).
struct ManualSearchArea: NSViewRepresentable {
    final class Marker: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {}

    static func contains(_ point: NSPoint, in view: NSView?) -> Bool {
        guard let view else { return false }
        if view is Marker { return view.bounds.contains(view.convert(point, from: nil)) }
        return view.subviews.contains { contains(point, in: $0) }
    }
}

/// The search field in the toolbar of the manual window.
///
/// ⌘F (handled by the window) focuses it and selects the text; Escape ends the search and always
/// leaves the field; ↑ and ↓ move through the results and Return opens the selected one. Typing
/// only changes the results, never the navigation history.
struct ManualSearchField: View {
    @ObservedObject var session: ManualSession
    @Environment(\.wupsyMetrics) private var metrics
    @FocusState private var focused: Bool

    var body: some View {
        let language = session.language
        HStack(spacing: metrics.points(6)) {
            Image(systemName: "magnifyingglass")
                .wupsyFont(size: 12, weight: .medium)
                .foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(
                "", text: $session.searchText,
                prompt: Text(ManualText.searchPlaceholder.text(language: language))
            )
            .textFieldStyle(.plain).wupsyFont(size: 13)
            .focused($focused)
            .accessibilityLabel(ManualText.searchPlaceholder.text(language: language))
            .onSubmit { session.openSelectedHit() }
            .onKeyPress(.escape) {
                session.note(.escape)
                focused = false
                return .handled
            }
            .onKeyPress(.downArrow) {
                session.note(.down)
                return .handled
            }
            .onKeyPress(.upArrow) {
                session.note(.up)
                return .handled
            }
            if !session.searchText.isEmpty {
                Button {
                    session.clearSearch()
                    focused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .wupsyFont(size: 13).foregroundStyle(.secondary)
                        .frame(width: metrics.target(22), height: metrics.target(22))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(ManualText.searchClear.text(language: language))
                .accessibilityLabel(ManualText.searchClear.text(language: language))
            }
        }
        .padding(.leading, metrics.points(9))
        .padding(.trailing, metrics.points(session.searchText.isEmpty ? 9 : 3))
        .frame(height: metrics.target(30))
        .background(
            RoundedRectangle(cornerRadius: metrics.points(7)).fill(Color.white.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: metrics.points(7))
                .stroke(
                    focused ? WupsyTheme.accent : Color.white.opacity(0.14),
                    lineWidth: metrics.points(focused ? 1.5 : 1))
        )
        .background(ManualSearchArea())
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onChange(of: focused) { _, isFocused in
            if isFocused { session.resultsHidden = false }
        }
        .onChange(of: session.searchFocusRequest) {
            focused = true
            // Select the text once the field editor exists.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
            }
        }
    }
}

/// The list of results. It replaces the chapter list while a search is active, or, when that
/// sidebar is hidden or does not fit, floats over the reading area (`floating`).
struct ManualSearchResultsPanel: View {
    @ObservedObject var session: ManualSession
    var floating = false
    @Environment(\.wupsyMetrics) private var metrics

    var body: some View {
        let language = session.language
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: metrics.points(6)) {
                Text(status(language))
                    .wupsyFont(size: 10, weight: .semibold).tracking(metrics.points(1.1))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                if floating {
                    Button {
                        session.resultsHidden = true
                    } label: {
                        Image(systemName: "xmark")
                            .wupsyFont(size: 11, weight: .semibold).foregroundStyle(.secondary)
                            .frame(width: metrics.target(24), height: metrics.target(24))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(ManualText.searchHide.text(language: language))
                    .accessibilityLabel(ManualText.searchHide.text(language: language))
                }
            }
            .padding(.horizontal, metrics.points(14))
            .padding(.top, metrics.points(14)).padding(.bottom, metrics.points(6))
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(session.searchHits) { hit in
                            ManualSearchRow(
                                hit: hit, terms: session.searchTerms,
                                selected: hit.id == session.selectedHit, language: language
                            ) { session.open(hit: hit) }
                            .id(hit.id)
                        }
                    }
                    .padding(.bottom, metrics.points(12))
                }
                .onChange(of: session.selectedHit) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
        }
        .background(WupsyTheme.surface)
        .background(ManualSearchArea())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ManualText.searchResults.text(language: language))
    }

    private func status(_ language: ManualLanguage) -> String {
        if !session.searchHits.isEmpty {
            return ManualText.resultCount(session.searchHits.count, language: language)
        }
        if session.searchPending { return ManualText.searchPreparing.text(language: language) }
        return ManualText.noResults(
            for: session.searchText.trimmingCharacters(in: .whitespacesAndNewlines),
            language: language)
    }
}

private struct ManualSearchRow: View {
    let hit: ManualSearchHit
    let terms: ManualSearchTerms?
    let selected: Bool
    let language: ManualLanguage
    let action: () -> Void
    @Environment(\.wupsyMetrics) private var metrics
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Rectangle().fill(selected ? WupsyTheme.accent : .clear)
                    .frame(width: metrics.points(3))
                VStack(alignment: .leading, spacing: metrics.points(3)) {
                    Text(marked(hit.chapterTitle, size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    if hit.sectionTitle != hit.chapterTitle {
                        Text(marked(hit.sectionTitle, size: 13, weight: .semibold))
                    }
                    if !hit.snippet.isEmpty {
                        Text(snippet())
                            .foregroundStyle(Color.primary.opacity(0.78))
                            .lineLimit(4)
                    }
                    if hit.matchCount > 1 {
                        Text(ManualText.matchCount(hit.matchCount, language: language))
                            .wupsyFont(size: 10.5).foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, metrics.points(11)).padding(.trailing, metrics.points(10))
                .padding(.vertical, metrics.points(8))
            }
            .background(
                selected
                    ? WupsyTheme.accent.opacity(0.16) : Color.white.opacity(hovering ? 0.06 : 0)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [hit.chapterTitle, hit.sectionTitle, hit.snippet].filter { !$0.isEmpty }
                .joined(separator: ", ")
        )
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func marked(_ text: String, size: CGFloat, weight: Font.Weight) -> AttributedString {
        var result = AttributedString(text)
        result.font = .system(size: metrics.points(size), weight: weight)
        if let terms { ManualInlineText.markMatches(of: terms, in: &result) }
        return result
    }

    /// The snippet with the ranges the search computed.
    private func snippet() -> AttributedString {
        var result = AttributedString(hit.snippet)
        result.font = .system(size: metrics.points(12))
        let indices = Array(result.characters.indices) + [result.endIndex]
        for range in hit.highlights where range.upperBound < indices.count {
            result[indices[range.lowerBound]..<indices[range.upperBound]].backgroundColor =
                ManualInlineText.searchHighlight
        }
        return result
    }
}

/// Tells VoiceOver how many results a search has, once, after the person has stopped typing.
/// Every keystroke starts the wait again, so typing never produces a stream of announcements;
/// without VoiceOver nothing happens at all.
struct ManualSearchAnnouncement: ViewModifier {
    @ObservedObject var session: ManualSession
    static let quietTime: UInt64 = 800_000_000

    private struct Key: Equatable {
        let terms: ManualSearchTerms?
        let count: Int
        let pending: Bool
        let language: ManualLanguage
    }

    /// The sentence announced for a finished search.
    static func text(count: Int, query: String, language: ManualLanguage) -> String {
        count == 0
            ? ManualText.noResults(for: query, language: language)
            : ManualText.resultCount(count, language: language)
    }

    func body(content: Content) -> some View {
        content.task(
            id: Key(
                terms: session.searchTerms, count: session.searchHits.count,
                pending: session.searchPending, language: session.language)
        ) {
            guard session.isSearching, !session.searchPending,
                NSWorkspace.shared.isVoiceOverEnabled
            else { return }
            try? await Task.sleep(nanoseconds: Self.quietTime)
            guard !Task.isCancelled else { return }
            NSAccessibility.post(
                element: NSApp as Any, notification: .announcementRequested,
                userInfo: [
                    .announcement: Self.text(
                        count: session.searchHits.count,
                        query: session.searchText.trimmingCharacters(in: .whitespacesAndNewlines),
                        language: session.language),
                    .priority: NSAccessibilityPriorityLevel.low.rawValue,
                ])
        }
    }
}
