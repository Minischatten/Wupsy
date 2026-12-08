import Foundation

/// How much of the three-part window is shown for a given width. The person's choice
/// (`wants…`) is never changed by this; a sidebar that does not fit is only left out of the
/// picture until the window is wide enough again.
enum ManualWindowLayout {
    static let chaptersWidth: CGFloat = 236
    static let outlineWidth: CGFloat = 228
    static let minimumReadingWidth: CGFloat = 400
    static let minimumWindowWidth: CGFloat = 540
    static let minimumWindowHeight: CGFloat = 380
    static let defaultWindowSize = CGSize(width: 1180, height: 760)

    struct Result: Equatable {
        var showsChapters: Bool
        var showsOutline: Bool
        /// Whether switching the sidebar on would leave enough room for the reading area.
        var canShowChapters: Bool
        var canShowOutline: Bool
    }

    /// `width` is the width of the whole window content, `scale` the interface size factor.
    static func resolve(width: CGFloat, scale: CGFloat, wantsChapters: Bool, wantsOutline: Bool)
        -> Result
    {
        let reading = minimumReadingWidth * scale
        let chapters = chaptersWidth * scale
        let outline = outlineWidth * scale
        var chaptersShown = wantsChapters
        var outlineShown = wantsOutline
        // The outline gives way first, then the chapter list.
        if outlineShown && width < reading + outline + (chaptersShown ? chapters : 0) {
            outlineShown = false
        }
        if chaptersShown && width < reading + chapters { chaptersShown = false }
        if outlineShown && width < reading + outline { outlineShown = false }
        return Result(
            showsChapters: chaptersShown, showsOutline: outlineShown,
            canShowChapters: width >= reading + chapters + (outlineShown ? outline : 0),
            canShowOutline: width >= reading + outline + (chaptersShown ? chapters : 0))
    }

    enum ResultsPlacement: Equatable {
        case none
        /// In the place of the chapter list.
        case sidebar
        /// Over the reading area, because the chapter sidebar is hidden or does not fit.
        case floating
    }

    /// Where the search results are shown. The person's sidebar choice is not changed.
    static func resultsPlacement(searching: Bool, showsChapters: Bool, hidden: Bool)
        -> ResultsPlacement
    {
        guard searching else { return .none }
        if showsChapters { return .sidebar }
        return hidden ? .none : .floating
    }
}
