import Foundation
import SwiftUI

/// What the adjustment dialog shows: the requested change and the one value that must
/// follow it, each with the previous and the new value.
struct WSSAdjustmentPrompt: Equatable {
    struct Row: Equatable {
        let name: String
        let old: String
        let new: String
        /// Marks the row as the user's entry or as the adjusted value.
        let tag: String
    }
    let title: String
    let explanation: String
    let rows: [Row]
    let applyTitle: String
}

/// What a picker change led to.
enum WSSChoiceOutcome: Equatable {
    case applied
    /// Refused, and the dialog or the notice below the picker took over.
    case handled
    /// Refused for another reason: the message for the general error line.
    case failed(String)
}

/// The reason a field refused its value, shown directly below that field.
struct WSSFieldNotice: Equatable {
    let layer: WSSLayerID
    /// The title of the field the entry was made in.
    let field: String
    let text: String
    /// Distinguishes two identical refusals, so the inspector scrolls to each.
    let serial: Int
    /// Set for a notice that explains one refused choice: it belongs to exactly this
    /// document state and is gone after any other change or when another layer is selected.
    var revision: UInt64? = nil
}

extension WSSEditorDocument {
    /// The notice for this field of this layer, if it still applies.
    func fieldNotice(layer: WSSLayerID, field: String) -> WSSFieldNotice? {
        guard let notice = fieldNotice, notice.layer == layer, notice.field == field,
            notice.revision.map({ $0 == state.workingRevision }) ?? true
                || heldFieldNotice == notice.serial
        else { return nil }
        return notice
    }

    /// A slider interaction begins: a notice that still applies stays on screen until it
    /// ends, also while the drag changes the model.
    func holdFieldNotice() {
        guard let notice = fieldNotice, let revision = notice.revision,
            revision == state.workingRevision
        else { return }
        heldFieldNotice = notice.serial
    }

    /// The interaction ended, was cancelled or the window lost focus: the held notice goes
    /// now if the model changed meanwhile, and stays if nothing changed.
    func releaseFieldNotice() {
        guard let held = heldFieldNotice else { return }
        heldFieldNotice = nil
        if let notice = fieldNotice, notice.serial == held,
            notice.revision != state.workingRevision
        {
            fieldNotice = nil
        }
    }
}

/// A warning sign next to a reason in the regular text color.
struct WSSWarningNotice: View {
    let text: String
    /// Limits and causes, quieter below the reason.
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(text).foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail).foregroundStyle(.wupsyQuiet)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .wupsyFont(.caption)
        }
        .wupsyPadding(.all, 6)
        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .combine)
    }
}

/// Why the inspector of a text or a material refused a change. The memory limit of text is
/// long enough to need the readable notice.
struct WSSRefusalText: View {
    let error: Error

    var body: some View {
        if let limit = error as? WSSEditorLimitError, let detail = limit.detail() {
            WSSWarningNotice(text: limit.summary(), detail: detail)
                .accessibilityIdentifier("wss.text.limit")
        } else {
            Text(EditorErrorPresentation.message(error)).wupsyFont(.caption)
                .foregroundStyle(.red)
        }
    }
}

/// The reason below the field that refused its value, across the inspector width: red for
/// a refused value, and with a warning sign in the regular text color for a refused choice
/// whose notice says what stayed unchanged.
struct WSSFieldNoticeView: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    let field: String
    var identifier = "wss.slime.fieldNotice"

    var body: some View {
        if let notice = document.fieldNotice(layer: layer, field: field) {
            Group {
                if notice.revision == nil {
                    Text(notice.text).wupsyFont(.caption).foregroundStyle(.red)
                } else {
                    WSSWarningNotice(text: notice.text)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(identifier)
            .id("wss.fieldNotice")
        }
    }
}

extension WSSEditorDocument {
    /// A model refusal of an in-range Slime field value. `true` means it was handled and the
    /// field returns to the model value: either the adjustment dialog was scheduled or a
    /// non-modal notice was published. `false` leaves the rejected draft as before.
    func resolveSlimeRefusal(
        layer id: WSSLayerID, title: String, shown: Double, entry: String, typed: Double,
        error: Error,
        edit: (inout WSSSlimeLayer) -> Void
    ) -> Bool {
        resolveSlimeRefusal(
            layer: id, title: title, shown: Self.adjustmentNumber(shown), entry: entry,
            isChoice: false, error: error, edit: edit)
    }

    /// The mode picker: the regular change, or else the adjustment dialog or the notice.
    func requestSlimeMode(_ id: WSSLayerID, to mode: WSSSlimeConfiguration.Mode)
        -> WSSChoiceOutcome
    {
        do {
            try changeSlimeMode(id, to: mode)
            return .applied
        } catch {
            let canvas = state.workingModel.canvas
            let handled = resolveSlimeChoiceRefusal(
                layer: id, title: WSSSlimeText.text("mode"),
                shown: WSSSlimeText.text(slimeLayer(id)?.configuration.mode.rawValue ?? ""),
                wanted: WSSSlimeText.text(mode.rawValue), error: error,
                edit: {
                    $0.configuration.mode = mode
                    if mode == .surfaceFlow { $0.prepareSurfaceFlow(canvas: canvas) }
                })
            return handled ? .handled : .failed(EditorErrorPresentation.message(error))
        }
    }

    /// The timing picker, in the same way.
    func requestSlimeTiming(_ id: WSSLayerID, to timing: WSSSlimeConfiguration.Timing)
        -> WSSChoiceOutcome
    {
        let title = WSSSlimeText.text("timing")
        do {
            try changeSlime(id, name: title) { $0.configuration.timing = timing }
            return .applied
        } catch {
            let flows = slimeLayer(id)?.flows == true
            func name(_ value: WSSSlimeConfiguration.Timing) -> String {
                WSSSlimeText.text(
                    flows && value == .fixedInterval ? "fixedFlowInterval" : value.rawValue)
            }
            let shown = slimeLayer(id)?.configuration.timing ?? .automaticCycle
            let handled = resolveSlimeChoiceRefusal(
                layer: id, title: title, shown: name(shown), wanted: name(timing), error: error,
                edit: { $0.configuration.timing = timing })
            return handled ? .handled : .failed(EditorErrorPresentation.message(error))
        }
    }

    /// The same for a choice in a picker (mode, timing): the labels are the localized names
    /// of the shown and the wanted choice.
    func resolveSlimeChoiceRefusal(
        layer id: WSSLayerID, title: String, shown: String, wanted: String, error: Error,
        edit: (inout WSSSlimeLayer) -> Void
    ) -> Bool {
        resolveSlimeRefusal(
            layer: id, title: title, shown: shown, entry: wanted, isChoice: true, error: error,
            edit: edit)
    }

    private func resolveSlimeRefusal(
        layer id: WSSLayerID, title: String, shown: String, entry: String, isChoice: Bool,
        error: Error, edit: (inout WSSSlimeLayer) -> Void
    ) -> Bool {
        // Only refusals that come from timing and budgets; a malformed entry (a fraction for
        // the number of drip sources, say) stays an ordinary rejected input.
        guard let timing = error as? WSSSlimeTimingError else { return false }
        switch timing {
        case .minimum, .formationsMinimum, .sceneCapacity, .flowMinimum, .flowSceneCapacity: break
        default: return false
        }
        guard !closed, let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .slime(var layer) = state.workingModel.layers[index].content
        else { return false }
        let baseline = state.workingModel
        edit(&layer)
        var candidate = baseline
        candidate.layers[index].content = .slime(layer)

        if let proposal = WSSSlimeIntervalSolver.proposal(
            baseline: baseline, candidate: candidate, layer: index),
            let change = proposal.adjustments.first
        {
            // At most one dialog; the field is restored either way.
            guard !adjustmentPending else { return true }
            let interval = WSSSlimeText.text(layer.flows ? "emissionInterval" : "dropInterval")
            let prompt = WSSAdjustmentPrompt(
                title: Localization.string(key: "editor.dependent.title"),
                explanation: String(
                    format: Localization.string(
                        key: isChoice
                            ? "editor.dependent.explanationChoice"
                            : "editor.dependent.explanationInterval"),
                    locale: .current, title),
                rows: [
                    .init(
                        name: title, old: shown, new: entry,
                        tag: Localization.string(
                            key: isChoice
                                ? "editor.dependent.yourChoice" : "editor.dependent.yourEntry")),
                    .init(
                        name: interval, old: Self.adjustmentNumber(Double(change.old)),
                        new: Self.adjustmentNumber(Double(change.new)),
                        tag: Localization.string(key: "editor.dependent.adjusted")),
                ],
                applyTitle: Localization.string(key: "editor.dependent.apply"))
            offerAdjustment(
                proposal, prompt: prompt, layer: id, index: index, undoName: title,
                revision: state.workingRevision)
            return true
        }
        // A shared scene budget: name the edited layer and the budget, never one other layer.
        let reason: String
        switch timing {
        case .sceneCapacity:
            reason = String(
                format: Localization.string(key: "editor.slime.budgetDrops"),
                locale: .current, layerDisplayName(at: index))
        case .flowSceneCapacity:
            reason = String(
                format: Localization.string(key: "editor.slime.budgetFlow"),
                locale: .current, layerDisplayName(at: index))
        default: reason = EditorErrorPresentation.message(error)
        }
        var text = String(
            format: Localization.string(
                key: isChoice ? "editor.slime.choiceRefused" : "editor.slime.fieldRefused"),
            locale: .current, title, entry, reason)
        // The interval typed directly: name it and the minimum, like the grey hint does.
        let required: Float?
        switch timing {
        case .minimum(let seconds), .flowMinimum(let seconds):
            required = seconds <= WSSSlimeConfiguration.intervalRange.upperBound ? seconds : nil
        default: required = nil
        }
        if case .slime(let before) = baseline.layers[index].content,
            before.configuration.dropInterval != layer.configuration.dropInterval,
            let required, !isChoice
        {
            text = String(
                format: Localization.string(key: "editor.slime.intervalTooShort"),
                locale: .current, entry,
                Self.adjustmentNumber(Double(required)))
        }
        publishFieldNotice(id, title, text)
        return true
    }

    /// Landesübliche Zahl without grouping, at most three decimals, like the fields.
    static func adjustmentNumber(_ value: Double) -> String {
        // Enough digits for the smallest fields (0,0013) and still exact for milliseconds.
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...6)))
    }

    // The field may be refused while SwiftUI is updating: publish on the next turn.
    func publishFieldNotice(
        _ id: WSSLayerID, _ field: String, _ text: String?, revision: UInt64? = nil
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            noticeSerial += 1
            fieldNotice = text.map {
                WSSFieldNotice(
                    layer: id, field: field, text: $0, serial: self.noticeSerial,
                    revision: revision)
            }
        }
    }

    func offerAdjustment(
        _ proposal: WSSDependentProposal, prompt: WSSAdjustmentPrompt, layer id: WSSLayerID,
        index: Int, undoName: String, revision: UInt64
    ) {
        adjustmentPending = true
        publishFieldNotice(id, undoName, nil)
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { adjustmentPending = false }
            let apply = await chooseDependentAdjustment?(prompt) == true
            // The inspector disables itself while a sheet is attached and was drawn that way
            // meanwhile; after the sheet it has to be drawn again, also after Cancel.
            objectWillChange.send()
            guard apply else { return }
            // The proposal belongs to exactly this document state, layer and selection.
            guard !closed, state.workingRevision == revision, selection?.layer == id,
                identity.layers.indices.contains(index), identity.layers[index].id == id
            else {
                publishFieldNotice(id, undoName, Localization.string(key: "editor.dependent.stale"))
                return
            }
            guard permitsStructureEditing, finishParameterInteractions() else { return }
            do {
                // One model change, validated again, one Undo step, one preview update.
                try mutate(proposal.model, name: undoName)
                fieldNotice = nil
            } catch {
                publishFieldNotice(
                    id, undoName,
                    String(
                        format: Localization.string(key: "editor.dependent.notApplied"),
                        locale: .current, EditorErrorPresentation.message(error)))
            }
        }
    }
}
