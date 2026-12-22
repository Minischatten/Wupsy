import Foundation

/// When an automatically found version may be offered (again). The manual search never asks.
struct UpdateReminder {
    enum Key {
        static let version = "updates.declinedVersion"
        static let date = "updates.declinedAt"
    }
    static let interval: TimeInterval = 7 * 24 * 60 * 60
    let defaults: UserDefaults
    var now: () -> Date = Date.init

    func allowsAutomaticOffer(of version: ReleaseVersion) -> Bool {
        // Skipped before the update window existed; there is no button for it any more.
        if defaults.string(forKey: UpdateCheckCoordinator.Key.skipped) == version.description {
            return false
        }
        guard defaults.string(forKey: Key.version) == version.description,
            let date = defaults.object(forKey: Key.date) as? Date,
            date.timeIntervalSince1970.isFinite
        else { return true }
        let time = now()
        if date > time {
            // A backwards clock starts the wait again instead of extending it.
            defaults.set(time, forKey: Key.date)
            return false
        }
        return time.timeIntervalSince(date) >= Self.interval
    }
    func recordDeclined(_ version: ReleaseVersion) {
        defaults.set(version.description, forKey: Key.version)
        defaults.set(now(), forKey: Key.date)
    }
}
