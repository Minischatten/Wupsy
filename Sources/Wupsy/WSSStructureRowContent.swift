import SwiftUI

/// Everything the non-editing row draws. Selection, moves and menu commands belong to the List.
struct WSSStructureRowPresentation: Identifiable, Equatable {
    struct GroupMark: Equatable {
        let number: Int
        let label: String
    }

    let row: WSSEditorStructureRow
    let metrics: WupsyMetrics
    var id: WSSEditorSelection { row.id }
    var enabled = false
    var visibilityHelp = ""
    var kindSymbol: String?
    var transformHelp: String?
    var transformLabel = ""
    var group: GroupMark?
}

extension WSSEditorDocument {
    func structurePresentations(metrics: WupsyMetrics) -> [WSSStructureRowPresentation] {
        let rows = displayedStructureRows
        let groups = pathGroupNumbers()
        var marks: [Int: WSSStructureRowPresentation.GroupMark] = [:]
        var hints: [WSSTransformHint: String] = [:]
        let hide = EditorText.hideLayer.text
        let show = EditorText.showLayer.text
        let transform = EditorText.transformImage.text
        return rows.map { row in
            var item = WSSStructureRowPresentation(row: row, metrics: metrics)
            guard case .layer(let id) = row.id, let visible = row.visible,
                let index = identity.layers.firstIndex(where: { $0.id == id })
            else { return item }
            let layer = state.workingModel.layers[index]
            item.enabled = !interactionLocked
            item.visibilityHelp = visible ? hide : show
            if !closed, item.enabled, visible {
                item.kindSymbol = layer.content.listSymbol
                if supportsTransform(at: index) {
                    let hint = transformHint(for: id)
                    if hints[hint] == nil { hints[hint] = hint.text }
                    item.transformHelp = hints[hint]
                    item.transformLabel = transform
                }
            }
            if let link = layer.pathLink, let number = groups[link] {
                if marks[number] == nil {
                    marks[number] = .init(
                        number: number, label: WSSPathLinkText.format("groupLabel", number))
                }
                item.group = marks[number]
            }
            return item
        }
    }
}

struct WSSStructureRowContent: View, Equatable {
    let item: WSSStructureRowPresentation
    // Used only by actions. They always target this object and the stable ID, never a snapshot.
    let document: WSSEditorDocument

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.document === rhs.document && lhs.item == rhs.item
    }

    var body: some View {
        layout {
            if case .layer(let id) = item.id {
                title.background(WSSLayerNameHitRegion(layer: id).allowsHitTesting(false))
            } else {
                title
            }
        }
    }

    func layout<Label: View>(@ViewBuilder label: () -> Label) -> some View {
        let row = item.row
        return HStack(spacing: item.metrics.spacing(4)) {
            if case .layer(let id) = row.id {
                WSSLayerVisibilityButton(
                    symbol: row.symbol, help: item.visibilityHelp, enabled: item.enabled
                ) {
                    try? document.toggleVisibility(id)
                }.wupsyControlFrame(width: 26, height: 26)
                if let symbol = item.kindSymbol {
                    if let help = item.transformHelp {
                        Image(systemName: symbol)
                            .wupsyControlFrame(width: 26, height: 26)
                            .contentShape(Rectangle())
                            .help(help)
                            .accessibilityLabel(item.transformLabel)
                            .simultaneousGesture(
                                TapGesture(count: 2).onEnded {
                                    document.activateStructureRow(.layer(id))
                                })
                    } else {
                        Image(systemName: symbol).wupsyControlFrame(width: 26, height: 26)
                    }
                }
            } else {
                Image(systemName: row.symbol)
            }
            label()
            if let group = item.group {
                Spacer(minLength: 0)
                WSSPathGroupListMark(number: group.number, label: group.label)
            }
        }
    }

    private var title: some View {
        Text(item.row.title)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .help(item.row.title)
    }
}

/// Before macOS 27, List inserts a row with an assumed height and then scrolls by the
/// difference to the real one: every added layer moved the list, although it had room.
struct WSSLayerRowHeight: ViewModifier {
    let metrics: WupsyMetrics
    /// The visibility button and the 4 points that List adds above and below, in full points.
    var height: CGFloat { (metrics.target(26) + 8).rounded(.up) }

    func body(content: Content) -> some View {
        if #available(macOS 27, *) {
            content
        } else {
            content.environment(\.defaultMinListRowHeight, height)
        }
    }
}

/// Tab in a list enters the controls of the selected row. SwiftUI does not connect that row
/// with the rest of the window: without a successor Tab started again at the top of the
/// window, and nothing below the list could be reached.
final class WSSLayerVisibilityControl: NSButton {
    private var list: NSTableView? {
        var view = superview
        while let current = view {
            if let list = current as? NSTableView { return list }
            view = current.superview
        }
        return nil
    }
    override var nextValidKeyView: NSView? {
        guard let list else { return super.nextValidKeyView }
        return list.nextValidKeyView
    }
    override var previousValidKeyView: NSView? { list ?? super.previousValidKeyView }
}

struct WSSLayerVisibilityButton: NSViewRepresentable {
    @Environment(\.wupsyMetrics) private var metrics
    let symbol: String
    let help: String
    let enabled: Bool
    let action: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSButton {
        let button = WSSLayerVisibilityControl(
            image: NSImage(), target: context.coordinator, action: #selector(Coordinator.click))
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.setButtonType(.momentaryPushIn)
        return button
    }
    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.update(
            button, symbol: symbol, help: help, enabled: enabled,
            metrics: metrics, action: action)
    }

    final class Coordinator: NSObject {
        private struct Appearance: Equatable {
            let symbol: String
            let help: String
            let enabled: Bool
            let metrics: WupsyMetrics
        }
        private var appearance: Appearance?
        private var action: () -> Void = {}

        @MainActor func update(
            _ button: NSButton, symbol: String, help: String, enabled: Bool,
            metrics: WupsyMetrics, action: @escaping () -> Void
        ) {
            self.action = action
            let next = Appearance(symbol: symbol, help: help, enabled: enabled, metrics: metrics)
            guard appearance != next else { return }
            appearance = next
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)
            button.image =
                metrics.scale == .standard
                ? image
                : image?.withSymbolConfiguration(
                    .init(pointSize: metrics.points(13), weight: .regular))
            button.controlSize = metrics.nativeControlSize
            button.toolTip = help
            button.setAccessibilityLabel(help)
            button.isEnabled = enabled
        }
        @objc func click() { action() }
    }
}
