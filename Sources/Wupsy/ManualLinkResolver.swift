import Foundation

/// Classifies link destinations of one guide. It never reads files: a relative path only
/// becomes a chapter when the manifest names it, and nothing else can be opened through it.
struct ManualLinkResolver: Sendable {
    /// The folder of the guides, relative to the repository root.
    static let guideFolder = ["docs", "anleitungen"]

    let manifest: ManualManifest
    let chapterID: String
    let language: ManualLanguage

    func classify(_ destination: String) -> ManualLinkTarget {
        let text = destination.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return .invalid(.empty) }
        guard !text.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }),
            !text.contains("\\")
        else { return .invalid(.unsafePath) }
        if let scheme = Self.scheme(of: text) {
            guard ["http", "https"].contains(scheme.lowercased()) else {
                return .invalid(.unsupportedScheme(scheme))
            }
            return .external(url: text)
        }
        guard !text.hasPrefix("/") else { return .invalid(.absolutePath) }
        let parts = text.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        guard let rawPath = parts.first.map(String.init) else { return .invalid(.empty) }
        var anchor: String?
        if parts.count > 1 {
            guard let decoded = String(parts[1]).removingPercentEncoding, !decoded.isEmpty else {
                return .invalid(.emptyAnchor)
            }
            anchor = decoded
        }
        if rawPath.isEmpty {
            guard let anchor else { return .invalid(.emptyAnchor) }
            return .sameDocument(anchor: anchor)
        }
        guard let path = rawPath.removingPercentEncoding, !path.unicodeScalars.contains("\0")
        else { return .invalid(.unsafePath) }
        var stack = Self.guideFolder
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard let last = components.last, last != ".", last != ".." else {
            return .invalid(.unsafePath)
        }
        var named = false  // `..` is only allowed as a prefix, never after a name
        for component in components {
            switch component {
            case ".": continue
            case "..":
                guard !named else { return .invalid(.unsafePath) }
                guard !stack.isEmpty else { return .invalid(.leavesRepository) }
                stack.removeLast()
            case "": return .invalid(.unsafePath)
            default:
                named = true
                stack.append(String(component))
            }
        }
        guard stack.count > Self.guideFolder.count || stack != Self.guideFolder else {
            return .invalid(.unsafePath)
        }
        guard !stack.isEmpty else { return .invalid(.unsafePath) }
        if stack.starts(with: Self.guideFolder) {
            guard stack.count == Self.guideFolder.count + 1, let file = stack.last,
                let match = manifest.chapter(file: file)
            else { return .invalid(.unknownGuideFile(stack.last ?? path)) }
            if match.chapter.id == chapterID, match.language == language.other {
                return .otherLanguage(language: match.language, anchor: anchor)
            }
            return .chapter(id: match.chapter.id, language: match.language, anchor: anchor)
        }
        return .technical(path: stack.joined(separator: "/"))
    }

    private static func scheme(of text: String) -> String? {
        guard let colon = text.firstIndex(of: ":") else { return nil }
        let candidate = text[..<colon]
        guard let first = candidate.first, first.isASCII, first.isLetter,
            candidate.allSatisfy({
                $0.isASCII && ($0.isLetter || $0.isNumber || "+-.".contains($0))
            })
        else { return nil }
        return String(candidate)
    }
}
