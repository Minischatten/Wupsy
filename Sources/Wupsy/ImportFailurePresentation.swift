import Foundation

// Presentation only. Compatibility decisions and raw diagnostic data remain in
// Phase 11A; this layer neither retries nor authorizes an unsupported import.
struct ImportFailurePresentation: Identifiable {
    let id = UUID()
    let sourceName: String
    let title: String
    let explanation: String
    let technicalDetails: String
    private let diagnosticHeading: String
    var copyText: String { diagnosticHeading + "\n\n" + technicalDetails }

    init(
        source: URL, error: Error, language: String? = nil, wallpaperTitle: String? = nil,
        sourceLabel: String? = nil
    ) {
        diagnosticHeading =
            (wallpaperTitle == nil ? ImportText.diagnosticHeading : .wallpaperFailureDiagnostic)
            .localized(language: language)
        // Canonical entry names need their immediate project name for batch
        // identification. Never display the complete selected path.
        sourceName =
            wallpaperTitle ?? sourceLabel
            ?? Self.name(for: source)
        if let media = error as? MediaResourceError {
            title = wallpaperTitle == nil ? ImportText.failed.localized(language: language) : ""
            explanation = media.localized(language: language)
            technicalDetails = "Details: " + media.localized(language: "en")
            return
        }
        if let web = error as? WebImportError {
            title = ImportText.failed.localized(language: language)
            explanation = web.localized(language: language)
            technicalDetails = "Details: " + web.localized(language: "en")
            return
        }
        let native = WSSFailurePresentation(error, language: language)
        let structured =
            error as? WallpaperImportDiagnostic
            ?? (wallpaperTitle == nil ? WallpaperImportDiagnostic.nativeDocument(error) : nil)
        guard let diagnostic = structured else {
            title = wallpaperTitle == nil ? ImportText.failed.localized(language: language) : ""
            explanation = native?.explanation ?? ImportText.generic.localized(language: language)
            technicalDetails = Self.privatePaths(
                "Details: " + (native?.technicalDetails ?? error.localizedDescription),
                source: source)
            return
        }
        if wallpaperTitle != nil {
            title = ""
        } else if native != nil || Self.isFolderRejection(diagnostic) {
            title = ImportText.failed.localized(language: language)
        } else {
            switch diagnostic.category {
            case .unsupportedSource:
                title = ImportText.unsupportedTitle.localized(language: language)
            case .invalidProject:
                title = ImportText.invalidProjectTitle.localized(language: language)
            case .unsafePath:
                title = ImportText.unsafeTitle.localized(language: language)
            default:
                title = ImportText.failed.localized(language: language)
            }
        }
        if let native {
            explanation = native.explanation
        } else {
            switch diagnostic.category {
            case .unsupportedSource:
                let reason: ImportText
                switch diagnostic.expected {
                case WallpaperImporter.webEntryExpected: reason = .webFolderMissingIndex
                case WallpaperImporter.projectEntryExpected: reason = .folderWithoutProject
                default: reason = .unsupportedSource
                }
                explanation = reason.localized(language: language)
            case .projectComponent:
                explanation = ImportText.projectComponent.format(
                    diagnostic.detail ?? "", language: language)
            case .invalidProject:
                explanation = ImportText.invalidProject.localized(language: language)
            case .invalidResource:
                explanation = ImportText.invalidResource.localized(language: language)
            case .unsafePath: explanation = ImportText.unsafePath.localized(language: language)
            case .resourceLimit:
                explanation = ImportText.resourceLimit.localized(language: language)
            case .storage: explanation = ImportText.storage.localized(language: language)
            case .publish: explanation = ImportText.publish.localized(language: language)
            case .rollback: explanation = ImportText.rollback.localized(language: language)
            case .cleanup: explanation = ImportText.cleanup.localized(language: language)
            }
        }
        // Only unnecessary absolute directory prefixes are removed for sharing.
        var lines = [
            ImportText.diagnosticCategory.format(diagnostic.category.rawValue, language: language),
            ImportText.diagnosticDisposition.format(
                diagnostic.disposition.rawValue, language: language),
        ]
        for (label, value): (ImportText, String?) in [
            (.diagnosticFile, diagnostic.file), (.diagnosticField, diagnostic.field),
            (.diagnosticExpected, diagnostic.expected), (.diagnosticActual, diagnostic.actual),
            (.diagnosticDetail, diagnostic.detail),
        ] {
            if let value { lines.append(label.format(value, language: language)) }
        }
        technicalDetails = Self.privatePaths(lines.joined(separator: "\n"), source: source)
    }

    // "Not yet supported" would misdescribe a folder that lacks its entry file.
    private static func isFolderRejection(_ diagnostic: WallpaperImportDiagnostic) -> Bool {
        diagnostic.category == .unsupportedSource
            && [WallpaperImporter.webEntryExpected, WallpaperImporter.projectEntryExpected]
                .contains(diagnostic.expected)
    }

    static func name(for source: URL) -> String {
        source.lastPathComponent == "scene.wss.json"
            ? source.deletingLastPathComponent().lastPathComponent + "/" + source.lastPathComponent
            : source.lastPathComponent
    }

    static func privatePaths(_ text: String, source: URL) -> String {
        let root = source.hasDirectoryPath ? source.path : source.deletingLastPathComponent().path
        var result = text
        if root != "/" {
            result = result.replacingOccurrences(of: "file://" + root + "/", with: "")
            result = result.replacingOccurrences(of: root + "/", with: "")
        }
        // NSError descriptions can contain quoted paths, file URLs or NSFilePath
        // values with spaces. Keep the leaf name; redact only the local directory.
        let roots = "(?:Users|Volumes|private|var|tmp|home|mnt|media)"
        let pattern =
            #"(?<![\p{L}\p{N}_./])(?:file://)?/"# + roots + "/(?:(?!(?:file://)?/" + roots
            + #"/)[^\n\r\"'<>\[\]{};,()])*"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return result }
        let matches = regex.matches(in: result, range: NSRange(result.startIndex..., in: result))
        for match in matches.reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            let path = String(result[range])
            guard let slash = path.lastIndex(of: "/") else { continue }
            // Preserve the entire leaf and following prose verbatim. This avoids
            // dropping error codes or other evidence following an unquoted path.
            let tail = path[path.index(after: slash)...]
            result.replaceSubrange(range, with: "[lokaler Pfad]/" + tail)
        }
        return result
    }
}

struct ImportFailureReport: Identifiable {
    let id = UUID()
    let failures: [ImportFailurePresentation]
    var heading: String? = nil
    var successes: [String] = []
    var note: String? = nil
}
