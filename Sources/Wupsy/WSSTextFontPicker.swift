import AppKit
import CoreText
import SwiftUI

/// The active fonts of this Mac that can draw contours, by family. Fonts the user installs or
/// enables while Wupsy runs appear when a list is opened next.
@MainActor enum WSSTextFontList {
    struct Family: Identifiable, Equatable {
        let name: String
        /// In the language of the interface.
        let title: String
        /// The font a row of the list is written in.
        let sample: String
        var id: String { name }
    }

    private static var known: (generation: Int, families: [Family])?

    static var families: [Family] {
        let generation = WSSTextFont.generation
        if let known, known.generation == generation { return known.families }
        let manager = NSFontManager.shared
        let found = manager.availableFontFamilies.compactMap { name -> Family? in
            // Names with a leading dot belong to macOS itself.
            guard !name.hasPrefix("."),
                let sample = styles(of: name).min(by: {
                    abs($0.weight - 5) < abs($1.weight - 5)
                }), !drawsColor(sample.font.postScriptName)
            else { return nil }
            return Family(
                name: name, title: manager.localizedName(forFamily: name, face: nil),
                sample: sample.font.postScriptName)
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        known = (generation, found)
        return found
    }

    /// The styles of a family from light to heavy, as macOS orders them.
    static func styles(of family: String) -> [(font: WSSTextLayer.Font, weight: Int)] {
        (NSFontManager.shared.availableMembers(ofFontFamily: family) ?? []).compactMap {
            guard $0.count >= 3, let name = $0[0] as? String, let style = $0[1] as? String,
                let weight = $0[2] as? Int, !name.hasPrefix(".")
            else { return nil }
            return (.init(postScriptName: name, family: family, style: style), weight)
        }
    }

    /// The style of another family that comes nearest to the one in use.
    static func font(in family: String, like font: WSSTextLayer.Font) -> WSSTextLayer.Font? {
        let wanted = WSSTextFont.Style(of: font)
        return styles(of: family).map(\.font).min {
            WSSTextFont.Style(ofActive: $0).distance(to: wanted)
                < WSSTextFont.Style(ofActive: $1).distance(to: wanted)
        }
    }

    static func search(_ families: [Family], for text: String) -> [Family] {
        let words = text.split(separator: " ")
        guard !words.isEmpty else { return families }
        return families.filter { family in
            words.allSatisfy {
                family.title.localizedStandardContains($0)
                    || family.name.localizedStandardContains($0)
            }
        }
    }

    /// Color pictures such as emoji have no contours.
    private static func drawsColor(_ name: String) -> Bool {
        let font = CTFontCreateWithName(name as CFString, 12, nil)
        return CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs)
    }
}

/// The chosen font with a searchable list of all families and a menu of its styles.
struct WSSTextFontPicker: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    let perform: (() throws -> Void) -> Void
    @State private var choosing = false
    @State private var returnsFocus = false
    @FocusState private var focused: Bool
    @AccessibilityFocusState private var spoken: Bool

    var body: some View {
        if let text = document.textLayer(layer)?.text {
            let styles = WSSTextFontList.styles(of: text.font.family).map(\.font)
            VStack(alignment: .leading, spacing: 4) {
                Text(WSSTextStrings.text("font")).wupsyFont(.caption)
                Button {
                    guard document.finishEditing() else { return }
                    returnsFocus = false
                    choosing = true
                } label: {
                    HStack {
                        Text(title(text.font.family)).lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                            .accessibilityHidden(true)
                    }.frame(maxWidth: .infinity)
                }
                .accessibilityLabel(WSSTextStrings.text("font"))
                .accessibilityValue(title(text.font.family))
                .accessibilityHint(WSSTextStrings.text("fontHelp"))
                .accessibilityIdentifier("wss.text.font")
                .help(WSSTextStrings.text("fontHelp"))
                .focused($focused)
                .accessibilityFocused($spoken)
                .popover(isPresented: $choosing, arrowEdge: .leading) {
                    WSSTextFontListView(
                        current: text.font.family, sample: sample(text.string),
                        finished: { returnsFocus = true }
                    ) { choose($0, in: text.font, finished: $1) }
                }
                // Not when the content disappears: that can be seconds later, when the list is
                // already open again.
                .onChange(of: choosing) { _, open in
                    guard !open else { return }
                    // Everything tried out in one opened list is one Undo step.
                    document.endTextChangeLater(layer, key: WSSEditorDocument.textFontKey)
                    // Back to where the list was opened. A click outside has chosen another
                    // place.
                    guard returnsFocus || Self.closesWithKey() else { return }
                    DispatchQueue.main.async {
                        focused = true
                        spoken = true
                    }
                }
                // Family and style are one stored setting.
                .wssReset(
                    .init(finishEditing: document.finishEditing, perform: perform),
                    WSSTextStrings.text("font"), "wss.text.reset.font",
                    isStandard: text.font == WSSTextLayer.standardFont
                ) {
                    try document.changeText(layer, name: WSSTextStrings.text("font")) {
                        $0.text.font = WSSTextLayer.standardFont
                    }
                }
                Text(WSSTextStrings.text("style")).wupsyFont(.caption)
                Picker(
                    WSSTextStrings.text("style"),
                    selection: Binding(
                        get: { document.textLayer(layer)?.text.font ?? text.font },
                        set: { font in
                            perform {
                                guard document.finishEditing() else { return }
                                try document.changeText(layer, name: WSSTextStrings.text("style")) {
                                    $0.text.font = font
                                }
                            }
                        })
                ) {
                    // A missing style stays selected until another one is chosen.
                    if !styles.contains(text.font) {
                        Text(text.font.style).tag(text.font)
                        Divider()
                    }
                    ForEach(styles, id: \.self) { Text($0.style).tag($0) }
                }
                .labelsHidden().frame(maxWidth: .infinity)
                .accessibilityIdentifier("wss.text.style")
            }
            // The inspector can go away while the list is open.
            .onDisappear {
                document.endTextChangeLater(layer, key: WSSEditorDocument.textFontKey)
            }
        }
    }

    /// In the list itself Escape closes the popover without asking its content.
    /// Replaced by tests.
    @MainActor static var closesWithKey = {
        guard let type = NSApp.currentEvent?.type else { return false }
        return type == .keyDown || type == .keyUp
    }

    private func title(_ family: String) -> String {
        WSSTextFontList.families.first { $0.name == family }?.title ?? family
    }

    /// The beginning of the own text shows more than an alphabet.
    private func sample(_ string: String) -> String {
        let line = string.split(separator: "\n").first { $0.contains { !$0.isWhitespace } }
        return line.map { String($0.prefix(24)) } ?? "AaBbCc 123"
    }

    /// The list calls this while SwiftUI updates its views.
    private func choose(
        _ family: String, in font: WSSTextLayer.Font, finished: @escaping (Bool) -> Void
    ) {
        // A choice before this one can still wait for its turn.
        let waiting = document.textFontChoice.flatMap { $0.layer == layer ? $0.font : nil }
        let font = waiting ?? font
        // A list that is closing chooses nothing more.
        guard choosing, family != font.family,
            let next = WSSTextFontList.font(in: family, like: font)
        else { return DispatchQueue.main.async { finished(false) } }
        document.chooseTextFontLater(next, layer: layer) { error in
            perform { if let error { throw error } }
            finished(document.textLayer(layer)?.text.font == next)
        }
    }
}

/// A click or the arrow keys apply a family at once, and the list stays open for comparing.
struct WSSTextFontListView: View {
    let current: String
    let sample: String
    /// The list is closed with its button or Escape, not by a click outside.
    let finished: () -> Void
    /// With the family and what to call later: whether the layer now has the font. A choice
    /// that follows before that replaces this one.
    let choose: (String, @escaping (Bool) -> Void) -> Void
    /// The selected row, already before the layer has the font.
    @State private var chosen: String?
    @State private var waiting = false
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var families: [WSSTextFontList.Family] = []
    @FocusState private var focus: Part?
    private enum Part { case search, list }

    var body: some View {
        let shown = WSSTextFontList.search(families, for: search)
        VStack(spacing: 8) {
            TextField(WSSTextStrings.text("fontSearch"), text: $search)
                .textFieldStyle(.roundedBorder)
                .focused($focus, equals: .search)
                .accessibilityIdentifier("wss.text.fontSearch")
                .onKeyPress(.downArrow) {
                    guard let first = shown.first else { return .ignored }
                    if !shown.contains(where: { $0.name == current }) { select(first.name) }
                    focus = .list
                    return .handled
                }
                .onSubmit { if let first = shown.first, !search.isEmpty { select(first.name) } }
            ScrollViewReader { reader in
                List(
                    selection: Binding<String?>(
                        get: { chosen ?? current }, set: { if let name = $0 { select(name) } })
                ) {
                    ForEach(shown) { family in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(family.title)
                            Text(sample).font(.custom(family.sample, fixedSize: 17)).lineLimit(1)
                                .frame(height: 26).accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .combine)
                        .tag(family.name).id(family.name)
                    }
                }
                .focused($focus, equals: .list)
                .accessibilityLabel(WSSTextStrings.text("font"))
                .accessibilityIdentifier("wss.text.fontList")
                .onAppear {
                    families = WSSTextFontList.families
                    focus = .search
                    // The rows exist only after this update.
                    DispatchQueue.main.async { reader.scrollTo(current, anchor: .center) }
                }
                .onChange(of: search) { _, text in
                    if text.isEmpty { reader.scrollTo(current, anchor: .center) }
                }
            }
            if shown.isEmpty, !families.isEmpty {
                Text(WSSTextStrings.text("fontNone")).wupsyFont(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button(WSSTextStrings.text("fontDone")) { close() }
                    .help(WSSTextStrings.text("fontDoneHelp"))
                    .accessibilityHint(WSSTextStrings.text("fontDoneHelp"))
                    .accessibilityIdentifier("wss.text.fontDone")
            }
        }
        .padding(12)
        .frame(width: 320, height: 452)
        // Undo can change the font while the list is open.
        .onChange(of: current) { _, family in if !waiting { chosen = family } }
        .onExitCommand { close() }
    }

    private func select(_ family: String) {
        guard family != chosen ?? current else { return }
        chosen = family
        waiting = true
        choose(family) { applied in
            waiting = false
            if !applied { chosen = nil }
        }
    }

    private func close() {
        finished()
        dismiss()
    }
}
