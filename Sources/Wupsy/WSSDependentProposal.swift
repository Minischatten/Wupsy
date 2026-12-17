import Foundation

/// A refused edit that becomes valid when further values change. It carries the complete
/// candidate, already validated through the regular scene validation, and the list of
/// every value that differs from what the user asked for. Nothing is applied by it.
struct WSSDependentProposal: Equatable {
    /// A value other than the requested one. Only the parameters named here may be adjusted.
    struct Adjustment: Equatable {
        enum Parameter: Equatable {
            /// The nominal emission interval of a Slime layer, in scene seconds.
            case slimeEmissionInterval
            /// The smallest or the largest bubble size of a bubble layer, in scene pixels.
            case bubblesSizeMin, bubblesSizeMax
        }
        /// Index of the layer in `WSSSceneDocumentV1.layers`.
        let layerIndex: Int
        let parameter: Parameter
        let old: Float
        let new: Float
    }
    let adjustments: [Adjustment]
    /// The requested change together with the adjustments; valid as a whole.
    let model: WSSSceneDocumentV1
}
