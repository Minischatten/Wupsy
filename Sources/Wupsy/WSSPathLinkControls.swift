import AppKit
import SwiftUI

/// A layer the layer list's context menu offers as the source of a link.
struct WSSPathLinkSource: Identifiable, Equatable {
    let id: WSSLayerID
    /// The layer list name; layers with the same name carry their list position.
    let title: String
    /// The display number of the source's group, nil without a group.
    let group: Int?
    /// Members of the source's group, the source included; 0 without a group.
    let members: Int
    /// False where an existing rule of the target refuses the source's path shape.
    let available: Bool

    /// The menu item text; the group number stays readable without symbol or color.
    var label: String {
        var text = title
        if let group { text = WSSPathLinkText.format("source.linked", text, group, members) }
        if !available { text = WSSPathLinkText.format("source.closed", text) }
        return text
    }
}

/// The colors of path group marks, repeated after the last one; the number tells
/// groups apart in any case. System colors adapt to light and dark appearance.
enum WSSPathGroupStyle {
    static let colors: [NSColor] = [
        .systemBlue, .systemPurple, .systemOrange, .systemTeal, .systemPink, .systemGreen,
        .systemBrown, .systemIndigo,
    ]

    static func color(_ number: Int) -> NSColor { colors[(number - 1) % colors.count] }
}

/// The compact mark of a path group: the chain and the group number in the group color.
struct WSSPathGroupBadge: View {
    let number: Int

    var body: some View {
        HStack(spacing: 1) {
            Image(systemName: "link")
            Text(verbatim: "\(number)").monospacedDigit()
        }
        .wupsyFont(.caption).fontWeight(.semibold)
        .foregroundStyle(Color(nsColor: WSSPathGroupStyle.color(number)))
        .fixedSize()
    }
}

/// The confirmation for an operation that removes the path of a linked layer.
struct WSSPathUnlinkPrompt: Equatable {
    let title: String
    let explanation: String
    let confirm: String

    init(_ operation: WSSPathLifecycleOperation, language: String? = nil) {
        let kind =
            switch operation {
            case .removePath: "removePath"
            case .particlesSource: "source"
            case .textArrangement: "arrangement"
            case .resetText: "resetText"
            }
        title = WSSPathLinkText.text("confirm.\(kind).title", language: language)
        explanation = WSSPathLinkText.text("confirm.\(kind).explanation", language: language)
        confirm = WSSPathLinkText.text("confirm.\(kind).action", language: language)
    }
}

extension WSSEditorDocument {
    /// The layers the context menu of `target` offers as the source of a link, in list
    /// order. Nil where the menu offers no link: the target has no path data a group can share,
    /// or belongs to a group already and must be unlinked first. Uses the model's own
    /// rules; linking validates the complete result again.
    func pathLinkSources(for target: WSSLayerID) -> [WSSPathLinkSource]? {
        let model = state.workingModel
        guard let index = identity.layers.firstIndex(where: { $0.id == target }),
            model.layers.indices.contains(index), model.layers[index].pathLink == nil,
            model.layers[index].content.linkableGeometry != nil
        else { return nil }
        // Slime outside its surface flow keeps its path without showing path controls;
        // Slime paths are always open.
        let allowsClosed =
            pathLayer(target)?.allowsClosedPath ?? !model.layers[index].content.isSlime
        // The layer list shows the top layer first.
        let candidates = model.layers.indices.reversed().filter {
            $0 != index && identity.layers.indices.contains($0)
                && model.layers[$0].content.linkableGeometry != nil
        }
        let names = layerNames
        let numbers = pathGroupNumbers()
        return candidates.map { candidate in
            let name = names[candidate]
            // Also against the target and layers without a path: the list shows them all.
            let duplicate = names.indices.contains { $0 != candidate && names[$0] == name }
            let position = model.layers.count - candidate
            let link = model.layers[candidate].pathLink
            let members = link.map { id in model.layers.filter { $0.pathLink == id }.count }
            let closed = model.layers[candidate].content.linkableGeometry?.closed == true
            return WSSPathLinkSource(
                id: identity.layers[candidate].id,
                title: duplicate
                    ? WSSPathLinkText.format("source.position", name, position) : name,
                group: link.flatMap { numbers[$0] }, members: members ?? 0,
                available: !closed || allowsClosed)
        }
    }

    /// The other members of the layer's path group in list order, empty for a stored
    /// group of one. Nil where the layer is not linked.
    func pathLinkMembers(of id: WSSLayerID) -> [(id: WSSLayerID, name: String)]? {
        guard let members = pathGroup(of: id) else { return nil }
        let names = layerNames
        return members.reversed().compactMap { index in
            guard identity.layers.indices.contains(index), identity.layers[index].id != id
            else { return nil }
            return (identity.layers[index].id, names[index])
        }
    }

    /// Whether the layer belongs to a path group.
    func isPathLinked(_ id: WSSLayerID) -> Bool { pathGroupNumber(of: id) != nil }

    /// The display number of the layer's path group, nil where it is not linked.
    func pathGroupNumber(of id: WSSLayerID) -> Int? {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }),
            state.workingModel.layers.indices.contains(index),
            let link = state.workingModel.layers[index].pathLink
        else { return nil }
        return pathGroupNumbers()[link]
    }

    /// Display numbers of the scene's path groups: presentation only, never saved. A
    /// group keeps its number for the editor session while it exists, also through
    /// renaming, reordering, joining, leaving and Undo; a group without a number gets the
    /// smallest free one, in list order. Numbers start again in list order when the
    /// scene is opened again.
    func pathGroupNumbers() -> [UUID: Int] {
        var present: [UUID] = []
        for layer in state.workingModel.layers.reversed() {
            if let id = layer.pathLink, !present.contains(id) { present.append(id) }
        }
        var numbers: [UUID: Int] = [:]
        var used = Set<Int>()
        for id in present {
            if let number = rememberedPathGroupNumbers[id], !used.contains(number) {
                numbers[id] = number
                used.insert(number)
            }
        }
        for id in present where numbers[id] == nil {
            var number = 1
            while used.contains(number) { number += 1 }
            numbers[id] = number
            used.insert(number)
            rememberedPathGroupNumbers[id] = number
        }
        return numbers
    }

    /// For a path removing `operation` on a linked layer: asks for the combined
    /// operation and runs `perform` after a confirmation, only for the same session,
    /// model revision, selection and conflict; otherwise `failed` gets the reason and
    /// nothing changes. Returns false where no confirmation is needed: the caller then
    /// runs its usual operation.
    func confirmingPathUnlink(
        _ id: WSSLayerID, _ operation: WSSPathLifecycleOperation,
        perform: @escaping () throws -> Void, failed: @escaping (Error) -> Void
    ) -> Bool {
        guard let conflict = pathLinkConflict(id, operation) else { return false }
        guard permitsStructureEditing, finishEditing() else { return true }
        let session = state.sessionID
        let revision = state.workingRevision
        let selected = selectionRevision
        Task { @MainActor [weak self] in
            guard let self else { return }
            let confirmed = await choosePathUnlink?(WSSPathUnlinkPrompt(operation)) == true
            // The inspector was drawn disabled under the sheet; draw it again.
            objectWillChange.send()
            guard confirmed else { return }
            guard !closed, state.sessionID == session, state.workingRevision == revision,
                selectionRevision == selected, selection == .layer(id),
                pathLinkConflict(id, operation) == conflict
            else {
                failed(WSSPathLinkRefusal(reason: .stale, layers: conflict.layers))
                return
            }
            do { try perform() } catch { failed(error) }
        }
        return true
    }

    /// The **Delete Path** button: a linked layer asks first and then unlinks and
    /// deletes in one step; an unlinked layer deletes as before.
    func requestMusicNotesPathRemoval(_ id: WSSLayerID) throws {
        let refused = Localization.string(key: "editor.path.notChanged")
        let asked = confirmingPathUnlink(
            id, .removePath,
            perform: { [weak self] in try self?.removeMusicNotesPath(id, unlinking: true) },
            failed: { [weak self] error in
                let reason = EditorErrorPresentation.message(error)
                Task { await self?.presentRefusal?(refused, reason) }
            })
        guard !asked else { return }
        try changeMusicNotesPath(id, name: WSSMusicNotesText.text("deletePath")) { $0 = nil }
    }

    /// The arrangement picker of text: linked text asks before it leaves the path and then
    /// unlinks and changes in one step.
    func requestTextArrangement(_ arrangement: WSSTextLayer.Arrangement, _ id: WSSLayerID) throws {
        let asked = confirmingPathUnlink(
            id, .textArrangement(arrangement),
            perform: { [weak self] in
                try self?.setTextArrangement(arrangement, id, unlinking: true)
            }, failed: { [weak self] in self?.presentTextRefusal($0) })
        guard !asked else { return }
        try setTextArrangement(arrangement, id)
    }

    /// The reset button of text: linked text asks and then unlinks and resets in one step.
    func requestTextReset(_ id: WSSLayerID) throws {
        let asked = confirmingPathUnlink(
            id, .resetText,
            perform: { [weak self] in try self?.resetText(id, unlinking: true) },
            failed: { [weak self] in self?.presentTextRefusal($0) })
        guard !asked else { return }
        try resetText(id)
    }

    private func presentTextRefusal(_ error: Error) {
        let refused = WSSTextStrings.text("notChanged")
        let reason = EditorErrorPresentation.message(error)
        Task { await presentRefusal?(refused, reason) }
    }
}

/// The link entries of a layer's context menu in the layer list. The clicked layer is
/// the target, whichever layer is selected: it takes the path of the chosen source, or
/// leaves its group.
struct WSSPathLinkContextItems: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID

    var body: some View {
        if let sources = document.pathLinkSources(for: layer) {
            Menu(WSSPathLinkText.text("menu")) {
                if sources.isEmpty {
                    Text(WSSPathLinkText.text("noSources"))
                } else {
                    Section(WSSPathLinkText.format("takesPath", targetName)) {
                        ForEach(sources) { source in
                            Button {
                                document.showingRefusal(WSSPathLinkText.text("notLinked")) {
                                    try document.linkPath(layer, to: source.id)
                                }
                            } label: {
                                if source.group != nil {
                                    // macOS 15 leaves out the icon otherwise, and macOS 27 hides it.
                                    Label(source.label, systemImage: "link")
                                        .labelStyle(.titleAndIcon)
                                } else {
                                    Text(source.label)
                                }
                            }
                            .disabled(!source.available)
                        }
                    }
                }
            }
            .disabled(!document.permitsStructureEditing)
        }
        if let number = document.pathGroupNumber(of: layer) {
            Button(WSSPathLinkText.format("unlinkGroup", number)) {
                document.showingRefusal(Localization.string(key: "editor.path.notChanged")) {
                    try document.unlinkPath(layer)
                }
            }
            .disabled(!document.permitsStructureEditing)
        }
    }

    private var targetName: String {
        guard let index = document.identity.layers.firstIndex(where: { $0.id == layer }) else {
            return ""
        }
        return document.layerDisplayName(at: index)
    }
}

/// The group mark of a linked layer in the layer list, with its group in help and
/// accessibility.
struct WSSPathGroupListMark: View {
    let number: Int
    let label: String

    var body: some View {
        WSSPathGroupBadge(number: number)
            .help(label)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityIdentifier("wss.layer.pathLink")
    }
}

/// The information on a linked path at the top of the path controls: the group mark,
/// the number and names of the other members. Long member lists are cut to two lines;
/// the help shows all names. Linking and unlinking live in the layer list's context menu.
struct WSSPathLinkIndicator: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID

    var body: some View {
        if let members = document.pathLinkMembers(of: layer),
            let number = document.pathGroupNumber(of: layer)
        {
            let names = members.map(\.name)
            let count =
                switch names.count {
                case 0: WSSPathLinkText.text("members.none")
                case 1: WSSPathLinkText.text("members.one")
                default: WSSPathLinkText.format("members.many", names.count)
                }
            let title = WSSPathLinkText.format("groupLabel", number)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                WSSPathGroupBadge(number: number).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title + " · " + count)
                        .wupsyFont(.caption).fontWeight(.semibold)
                        .fixedSize(horizontal: false, vertical: true)
                    if !names.isEmpty {
                        Text(names.joined(separator: ", "))
                            .wupsyFont(.caption).foregroundStyle(.secondary)
                            .lineLimit(2).truncationMode(.tail)
                            .help(names.joined(separator: "\n"))
                            .accessibilityIdentifier("wss.path.linkMembers")
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
            .accessibilityIdentifier("wss.path.link")
        }
    }
}

extension WSSPathLinkText {
    static func text(_ key: String, language: String?) -> String {
        Localization.string(key: "editor.path.link." + key, language: language)
    }

    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: text(key), locale: .current, arguments: arguments)
    }
}
