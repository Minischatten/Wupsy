import Foundation

/// Reads the manual files. Only names that `manual.json` lists can be read, so a link or a
/// manifest entry can never lead to another file.
struct ManualSource: Sendable {
    static let maximumFileSize = 4 * 1024 * 1024

    let root: URL

    /// The guides inside this app. Nothing is looked up until this is asked for.
    static var bundled: ManualSource? {
        Bundle.module.url(forResource: "Manual", withExtension: nil).map(ManualSource.init)
    }

    func manifest() throws -> ManualManifest {
        try ManualManifest.decode(read(ManualManifest.fileName))
    }

    func markdown(file: String, manifest: ManualManifest) throws -> String {
        guard manifest.fileNames.contains(file) else {
            throw ManualError.file(file, "not listed in manual.json")
        }
        let data = try read(file)
        guard let text = String(data: data, encoding: .utf8) else {
            throw ManualError.file(file, "not valid UTF-8")
        }
        return text
    }

    private func read(_ name: String) throws -> Data {
        guard !name.isEmpty, !name.contains("/"), !name.contains("\\"), !name.hasPrefix(".") else {
            throw ManualError.file(name, "not a plain file name")
        }
        let url = root.appendingPathComponent(name, isDirectory: false)
        let values = try? url.resourceValues(forKeys: [
            .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
        ])
        guard let values, values.isRegularFile == true, values.isSymbolicLink != true else {
            throw ManualError.file(name, "missing or not a regular file")
        }
        guard (values.fileSize ?? 0) <= Self.maximumFileSize else {
            throw ManualError.file(name, "too large")
        }
        do { return try Data(contentsOf: url) } catch {
            throw ManualError.file(name, error.localizedDescription)
        }
    }
}

struct ManualIssue: Equatable, CustomStringConvertible, Sendable {
    let file: String
    let message: String
    var description: String { "\(file): \(message)" }
}

/// The manual's data: manifest plus lazily parsed guides.
///
/// Creating a library reads only the small manifest; guides are parsed when asked for. All
/// functions are plain synchronous work without shared state, so callers may run them off
/// the main thread (`loadAll()` does).
struct ManualLibrary: Sendable {
    let source: ManualSource
    let manifest: ManualManifest

    init(source: ManualSource) throws {
        self.source = source
        manifest = try source.manifest()
    }

    func document(chapter: String, language: ManualLanguage) throws -> ManualDocument {
        guard let file = manifest.chapter(id: chapter)?.files[language] else {
            throw ManualError.manifest("unknown chapter \(chapter)")
        }
        let text = try source.markdown(file: file, manifest: manifest)
        return try ManualParser(manifest: manifest).parse(markdown: text, file: file)
    }

    func documents(language: ManualLanguage) throws -> [ManualDocument] {
        try manifest.chapters.map { try document(chapter: $0.id, language: language) }
    }

    func allDocuments() throws -> [ManualDocument] {
        try ManualLanguage.allCases.flatMap { try documents(language: $0) }
    }

    /// Parses every guide on a background thread.
    func loadAll() async throws -> [ManualDocument] {
        let library = self
        return try await Task.detached(priority: .utility) { try library.allDocuments() }.value
    }

    // MARK: Validation

    /// Checks links, anchors, contexts and language pairs of the given guides.
    func validate(_ documents: [ManualDocument]) -> [ManualIssue] {
        var issues: [ManualIssue] = []
        var index: [String: ManualDocument] = [:]
        for document in documents {
            index["\(document.chapterID)/\(document.language.rawValue)"] = document
        }
        for document in documents {
            for link in document.links {
                switch link.target {
                case .sameDocument(let anchor):
                    if document.section(anchor: anchor) == nil {
                        issues.append(issue(document, "unknown anchor #\(anchor)"))
                    }
                case .chapter(let id, let language, let anchor):
                    guard let anchor else { continue }
                    if let target = index["\(id)/\(language.rawValue)"],
                        target.section(anchor: anchor) == nil
                    {
                        issues.append(issue(document, "unknown anchor \(link.destination)"))
                    }
                case .otherLanguage(let language, let anchor):
                    guard let anchor else { continue }
                    if let target = index["\(document.chapterID)/\(language.rawValue)"],
                        target.section(anchor: anchor) == nil
                    {
                        issues.append(issue(document, "unknown anchor \(link.destination)"))
                    }
                case .invalid(let problem):
                    issues.append(issue(document, "invalid link \(link.destination): \(problem)"))
                case .technical, .external: break
                }
            }
        }
        for context in manifest.contexts {
            for (language, anchor) in context.sections {
                let target = index["\(context.chapterID)/\(language.rawValue)"]
                if target?.section(anchor: anchor) == nil {
                    issues.append(
                        ManualIssue(
                            file: "manual.json",
                            message:
                                "context \(context.id): unknown section \(language.rawValue)#\(anchor)"
                        ))
                }
            }
        }
        for chapter in manifest.chapters {
            guard let german = index["\(chapter.id)/de"], let english = index["\(chapter.id)/en"]
            else { continue }
            for mismatch in ManualSectionPairing(german: german, english: english).mismatches {
                issues.append(issue(german, "section pairing with \(english.file): \(mismatch)"))
            }
        }
        return issues
    }

    private func issue(_ document: ManualDocument, _ message: String) -> ManualIssue {
        ManualIssue(file: document.file, message: message)
    }
}
