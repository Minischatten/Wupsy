import Foundation

// Main-actor owned by the desktop player. No references to Metal drawables.
struct WSSDesktopFrameHistory {
    struct Frame {
        let time: Double
        let trail: WSSTrailRenderContext.Snapshot?
    }
    private var nextID: UInt64 = 0
    private var pending: [UInt64: Frame] = [:]
    private var latestPresentation: (id: UInt64, hostTime: Double)?
    /// The state a pause freezes. A covered desktop confirms no presentation but
    /// keeps playing, so confirmations do not select it.
    private(set) var submitted: Frame?
    var hasPending: Bool { !pending.isEmpty }

    mutating func submit(_ frame: Frame) -> UInt64 {
        nextID += 1
        submitted = frame
        pending[nextID] = frame
        // GPU completion does not bound presentation callbacks on hidden displays.
        if pending.count > 8, let oldest = pending.keys.min() {
            pending.removeValue(forKey: oldest)
        }
        return nextID
    }

    @discardableResult
    mutating func presented(_ id: UInt64, at hostTime: Double) -> Bool {
        guard pending.removeValue(forKey: id) != nil, hostTime.isFinite, hostTime > 0 else {
            return false
        }
        if let latest = latestPresentation,
            hostTime < latest.hostTime || (hostTime == latest.hostTime && id <= latest.id)
        {
            return false
        }
        latestPresentation = (id, hostTime)
        return true
    }

    mutating func discardPending() { pending.removeAll(keepingCapacity: true) }
}
