import Foundation

/// Which of the two bubble size limits the user edited.
enum WSSBubblesSizeField: Equatable {
    case minimum, maximum
}

/// The minimum and the maximum bubble size must keep their order. When an entry breaks it,
/// the only adjustment is to move the other limit to the entry, so both become equal.
enum WSSBubblesSizeSolver {
    /// Whether `wanted` would break the order for the layer at `index`.
    static func breaksOrder(
        _ configuration: WSSBubblesConfiguration, field: WSSBubblesSizeField, wanted: Double
    ) -> Bool {
        switch field {
        case .minimum: return wanted > configuration.sizeMax
        case .maximum: return wanted < configuration.sizeMin
        }
    }

    /// A complete, validated candidate with both limits at the wanted value, or nil when the
    /// entry is valid on its own, outside the allowed range, or when the combination is not
    /// valid for the scene.
    static func proposal(
        baseline: WSSSceneDocumentV1, layer index: Int, field: WSSBubblesSizeField,
        wanted: Double
    ) -> WSSDependentProposal? {
        guard baseline.layers.indices.contains(index),
            case .bubbles(var layer) = baseline.layers[index].content,
            (try? baseline.explainingLimits { try baseline.scene() }) != nil,
            let own = range(field), let other = range(field == .minimum ? .maximum : .minimum),
            own.contains(wanted), other.contains(wanted),
            breaksOrder(layer.bubbles, field: field, wanted: wanted)
        else { return nil }
        let old = field == .minimum ? layer.bubbles.sizeMax : layer.bubbles.sizeMin
        layer.bubbles.sizeMin = wanted
        layer.bubbles.sizeMax = wanted
        var model = baseline
        model.layers[index].content = .bubbles(layer)
        guard (try? layer.validate()) != nil,
            (try? model.explainingLimits { try model.scene() }) != nil
        else { return nil }
        return .init(
            adjustments: [
                .init(
                    layerIndex: index,
                    parameter: field == .minimum ? .bubblesSizeMax : .bubblesSizeMin,
                    old: Float(old), new: Float(wanted))
            ], model: model)
    }

    private static func range(_ field: WSSBubblesSizeField) -> ClosedRange<Double>? {
        let name = field == .minimum ? "sizeMin" : "sizeMax"
        return WSSBubblesConfiguration.fields.first { $0.name == name }?.range
    }
}
