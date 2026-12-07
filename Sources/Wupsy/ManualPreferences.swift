import Foundation

/// What the manual window remembers between launches: the manual language and which
/// sidebars the person wants. Window size and position are kept by AppKit's frame autosave.
struct ManualPreferences {
    static let languageKey = "manualLanguage"
    static let chaptersKey = "manualShowsChapters"
    static let outlineKey = "manualShowsOutline"

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var language: ManualLanguage? {
        get { defaults.string(forKey: Self.languageKey).flatMap(ManualLanguage.init(rawValue:)) }
        nonmutating set { defaults.set(newValue?.rawValue, forKey: Self.languageKey) }
    }

    var showsChapters: Bool {
        get { defaults.object(forKey: Self.chaptersKey) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Self.chaptersKey) }
    }

    var showsOutline: Bool {
        get { defaults.object(forKey: Self.outlineKey) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Self.outlineKey) }
    }

    /// The stored manual language. The first time it follows the app language and is stored
    /// from then on, so a later change of the app language does not change the manual.
    func resolvedLanguage(appLanguage: ManualLanguage) -> ManualLanguage {
        if let language { return language }
        language = appLanguage
        return appLanguage
    }
}

extension ManualLanguage {
    /// German if the app currently runs in German, English otherwise.
    static var app: ManualLanguage {
        Localization.bundle.preferredLocalizations.first == "de" ? .de : .en
    }
}
