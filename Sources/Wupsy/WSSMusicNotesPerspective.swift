import Foundation

typealias WSSMusicNotesPerspective = WSSPathPerspective

extension WSSMusicNotesLayer {
    var supportsPerspective: Bool {
        placementMode == .animatedPath && path?.enabled == true && path?.closed == false
    }

    var activePerspective: WSSMusicNotesPerspective? {
        guard supportsPerspective, let perspective, !perspective.isNeutral else { return nil }
        return perspective
    }
}
