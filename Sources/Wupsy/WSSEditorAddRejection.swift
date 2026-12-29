import Foundation

/// The layer kinds of the "+" menu whose refusal depends on the document state alone
/// (layer count, per-kind limits, Rain drops). Fog and image effects create staged
/// resources and are not part of this.
enum WSSLayerAddition: Equatable {
    case trail, starfield, musicNotes, slime, slimePuddle, storm, rain, bubbles, particles, text
}

extension WSSEditorDocument {
    /// Whether the same addition would be accepted by the current state. It builds the
    /// same candidate as the add command and runs the validation that `mutate` runs,
    /// without installing anything, creating a resource or touching Undo.
    func additionWouldSucceed(_ kind: WSSLayerAddition) -> Bool {
        do {
            let model: WSSSceneDocumentV1
            switch kind {
            case .particles: model = try modelAddingParticles()
            case .trail: model = try modelAddingTrail()
            case .starfield: model = try modelAddingStarfield()
            case .musicNotes: model = try modelAddingMusicNotes()
            case .slime: model = try modelAddingSlime()
            case .slimePuddle: model = try modelAddingSlimePuddle()
            case .storm: model = try modelAddingStorm()
            case .bubbles: model = try modelAddingBubbles()
            case .text: model = try modelAddingText()
            case .rain:
                model = try modelAddingRain()
                _ = try model.encoded()
            }
            _ = try model.explainingLimits { try model.scene() }
            try model.checkTextFields(
                replacing: state.workingModel, device: previewResources.device)
            return true
        } catch { return false }
    }
    var addingRainWouldSucceed: Bool { additionWouldSucceed(.rain) }
}

/// A refused addition is a message about one attempt. It is removed only when the same
/// attempt would now succeed; any other message is returned unchanged.
struct WSSAddRejection: Equatable {
    let message: String
    let kind: WSSLayerAddition

    static func refreshed(
        message: String?, rejection: WSSAddRejection?, wouldSucceed: (WSSLayerAddition) -> Bool
    ) -> (message: String?, rejection: WSSAddRejection?) {
        guard let rejection else { return (message, nil) }
        guard message == rejection.message else { return (message, nil) }
        return wouldSucceed(rejection.kind) ? (nil, nil) : (message, rejection)
    }
}
