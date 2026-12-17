import Foundation

extension WSSEditorDocument {
    /// A refused entry for the smallest or the largest bubble size. When it breaks the order
    /// of the two, the same dialog as for Slime offers to move the other limit to the entry;
    /// both values change together or not at all. `false` leaves every other refusal to the
    /// regular handling of the field.
    func resolveBubblesSizeRefusal(
        layer id: WSSLayerID, title: String, shown: Double, entry: String, typed: Double,
        field: WSSBubblesSizeField
    ) -> Bool {
        guard !closed, let index = identity.layers.firstIndex(where: { $0.id == id }),
            case .bubbles(let layer) = state.workingModel.layers[index].content,
            WSSBubblesSizeSolver.breaksOrder(layer.bubbles, field: field, wanted: typed)
        else { return false }
        let otherKey = field == .minimum ? "sizeMax" : "sizeMin"
        let other = WSSBubblesText.text(otherKey)
        if let proposal = WSSBubblesSizeSolver.proposal(
            baseline: state.workingModel, layer: index, field: field, wanted: typed),
            let change = proposal.adjustments.first
        {
            // At most one dialog; the field is restored either way.
            guard !adjustmentPending else { return true }
            let prompt = WSSAdjustmentPrompt(
                title: Localization.string(key: "editor.dependent.title"),
                explanation: String(
                    format: Localization.string(
                        key: field == .minimum
                            ? "editor.bubbles.explanationSizeMin"
                            : "editor.bubbles.explanationSizeMax"),
                    locale: .current, title, entry, other),
                rows: [
                    .init(
                        name: title, old: Self.adjustmentNumber(shown), new: entry,
                        tag: Localization.string(key: "editor.dependent.yourEntry")),
                    .init(
                        name: other, old: Self.adjustmentNumber(Double(change.old)), new: entry,
                        tag: Localization.string(key: "editor.dependent.adjusted")),
                ],
                applyTitle: Localization.string(key: "editor.dependent.apply"))
            offerAdjustment(
                proposal, prompt: prompt, layer: id, index: index, undoName: title,
                revision: state.workingRevision)
            return true
        }
        publishFieldNotice(
            id, title,
            String(
                format: Localization.string(key: "editor.slime.fieldRefused"), locale: .current,
                title, entry,
                Localization.string(key: "editor.bubbles.sizeOrder")))
        return true
    }
}
