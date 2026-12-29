import Foundation

/// The entries of the editor's "+" menu. It has two groups, the standalone effect layers
/// and the image-bound effects (`WSSAddableEffect`); each group is listed alphabetically
/// by the displayed name, so a new entry finds its place without a hand-kept order.
enum WSSAddMenuLayer: CaseIterable {
    case trail, starfield, musicNotes, slime, slimePuddle, fog, bubbles, storm, rain, particles,
        text

    /// The addition behind the entry; nil for Fog, which creates staged resources and has
    /// its own command.
    var addition: WSSLayerAddition? {
        switch self {
        case .particles: return .particles
        case .text: return .text
        case .trail: return .trail
        case .starfield: return .starfield
        case .musicNotes: return .musicNotes
        case .slime: return .slime
        case .slimePuddle: return .slimePuddle
        case .fog: return nil
        case .bubbles: return .bubbles
        case .storm: return .storm
        case .rain: return .rain
        }
    }

    func localizedTitle(language: String? = nil) -> String {
        let key: String
        switch self {
        case .trail: return EditorText.effectTrail.localized(language: language)
        case .rain: return EditorText.effectRain.localized(language: language)
        case .particles: key = "editor.particles.title"
        case .starfield: key = "editor.starfield.title"
        case .text: key = "editor.text.title"
        case .musicNotes: key = "editor.musicNotes.title"
        case .slime: key = "editor.slime.title"
        case .slimePuddle: key = "editor.slimePuddle.title"
        case .fog: key = "editor.fog.title"
        case .bubbles: key = "editor.bubbles.title"
        case .storm: key = "editor.storm.title"
        }
        return Localization.string(key: key, language: language)
    }

    static func sorted(language: String? = nil) -> [WSSAddMenuLayer] {
        sortedByTitle(allCases, language: language) { $0.localizedTitle(language: language) }
    }
}

extension WSSAddableEffect {
    static func sortedForMenu(language: String? = nil) -> [WSSAddableEffect] {
        sortedByTitle(allCases, language: language) { $0.localizedTitle(language: language) }
    }
}

/// Sorts by the rules of the language the titles are shown in, not of the system region.
private func sortedByTitle<Entry>(
    _ entries: [Entry], language: String?, title: (Entry) -> String
) -> [Entry] {
    let locale = Locale(
        identifier: language ?? Localization.bundle.preferredLocalizations.first ?? "en")
    return entries.sorted {
        title($0).compare(title($1), options: .caseInsensitive, locale: locale)
            == .orderedAscending
    }
}
