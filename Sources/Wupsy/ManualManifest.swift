import Foundation

/// A language of the built-in manual. It is independent of the app language.
enum ManualLanguage: String, CaseIterable, Sendable, Hashable {
    case de
    case en

    var other: ManualLanguage { self == .de ? .en : .de }
}

/// Developer-facing failures of the manual data layer. Nothing here is shown to users yet.
enum ManualError: Error, Equatable, CustomStringConvertible {
    case manifest(String)
    case file(String, String)
    case parse(file: String, String)
    case unsupported(file: String, element: String, line: Int?)

    var description: String {
        switch self {
        case .manifest(let message): return "manual.json: \(message)"
        case .file(let name, let message): return "\(name): \(message)"
        case .parse(let file, let message): return "\(file): \(message)"
        case .unsupported(let file, let element, let line):
            return "\(file): unsupported Markdown element \(element)"
                + (line.map { " (line \($0))" } ?? "")
        }
    }
}

/// Chapters, groups, order and language pairs of the manual, read from `manual.json`.
///
/// The Markdown guides stay the only content source; the manifest only names them.
struct ManualManifest: Equatable, Sendable {
    static let fileName = "manual.json"
    static let supportedFormat = 1

    struct Chapter: Equatable, Sendable {
        let id: String
        let files: [ManualLanguage: String]
    }

    struct Group: Equatable, Sendable {
        let id: String
        let titles: [ManualLanguage: String]
        let chapters: [Chapter]
    }

    /// A language-neutral key for later context help, for example from the editor.
    struct Context: Equatable, Sendable {
        let id: String
        let chapterID: String
        /// Heading anchors per language inside the chapter's guide.
        let sections: [ManualLanguage: String]
    }

    let groups: [Group]
    let contexts: [Context]

    var chapters: [Chapter] { groups.flatMap(\.chapters) }
    var fileNames: Set<String> { Set(chapters.flatMap { $0.files.values }) }

    func chapter(id: String) -> Chapter? { chapters.first { $0.id == id } }

    func chapter(file: String) -> (chapter: Chapter, language: ManualLanguage)? {
        for chapter in chapters {
            for (language, name) in chapter.files where name == file { return (chapter, language) }
        }
        return nil
    }

    func title(of group: Group, language: ManualLanguage) -> String { group.titles[language] ?? "" }

    // MARK: Decoding and validation

    private struct Raw: Decodable {
        struct Chapter: Decodable {
            let id: String?
            let files: [String: String]?
        }
        struct Group: Decodable {
            let id: String?
            let title: [String: String]?
            let chapters: [Chapter]?
        }
        struct Context: Decodable {
            let id: String?
            let chapter: String?
            let sections: [String: String]?
        }
        let format: Int?
        let groups: [Group]?
        let contexts: [Context]?
    }

    static func decode(_ data: Data) throws -> ManualManifest {
        let raw: Raw
        do { raw = try JSONDecoder().decode(Raw.self, from: data) } catch {
            throw ManualError.manifest("not readable: \(error.localizedDescription)")
        }
        guard raw.format == supportedFormat else {
            throw ManualError.manifest("unsupported or missing format \(raw.format ?? 0)")
        }
        guard let rawGroups = raw.groups, !rawGroups.isEmpty else {
            throw ManualError.manifest("no groups")
        }
        var groupIDs = Set<String>()
        var chapterIDs = Set<String>()
        var fileNames = Set<String>()
        var groups: [Group] = []
        for rawGroup in rawGroups {
            let id = try identifier(rawGroup.id, "group")
            guard groupIDs.insert(id).inserted else {
                throw ManualError.manifest("duplicate group id \(id)")
            }
            let titles = try perLanguage(rawGroup.title, "title of group \(id)")
            guard let rawChapters = rawGroup.chapters, !rawChapters.isEmpty else {
                throw ManualError.manifest("group \(id) has no chapters")
            }
            var chapters: [Chapter] = []
            for rawChapter in rawChapters {
                let chapterID = try identifier(rawChapter.id, "chapter")
                guard chapterIDs.insert(chapterID).inserted else {
                    throw ManualError.manifest("duplicate chapter id \(chapterID)")
                }
                let files = try perLanguage(rawChapter.files, "files of chapter \(chapterID)")
                for name in files.values {
                    try checkFileName(name, chapter: chapterID)
                    guard fileNames.insert(name).inserted else {
                        throw ManualError.manifest("file \(name) is used twice")
                    }
                }
                chapters.append(Chapter(id: chapterID, files: files))
            }
            groups.append(Group(id: id, titles: titles, chapters: chapters))
        }
        var contextIDs = Set<String>()
        var contexts: [Context] = []
        for rawContext in raw.contexts ?? [] {
            let id = try identifier(rawContext.id, "context")
            guard contextIDs.insert(id).inserted else {
                throw ManualError.manifest("duplicate context id \(id)")
            }
            guard let chapter = rawContext.chapter, chapterIDs.contains(chapter) else {
                throw ManualError.manifest("context \(id) names an unknown chapter")
            }
            let sections = try perLanguage(rawContext.sections, "sections of context \(id)")
            contexts.append(Context(id: id, chapterID: chapter, sections: sections))
        }
        return ManualManifest(groups: groups, contexts: contexts)
    }

    private static func identifier(_ value: String?, _ what: String) throws -> String {
        guard let value,
            value.range(of: "^[a-z0-9]+(-[a-z0-9]+)*$", options: .regularExpression) != nil
        else { throw ManualError.manifest("missing or invalid \(what) id \(value ?? "nil")") }
        return value
    }

    private static func perLanguage(_ value: [String: String]?, _ what: String) throws
        -> [ManualLanguage: String]
    {
        guard let value, Set(value.keys) == Set(ManualLanguage.allCases.map(\.rawValue)) else {
            throw ManualError.manifest("\(what) needs exactly \"de\" and \"en\"")
        }
        var result: [ManualLanguage: String] = [:]
        for (key, text) in value {
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw ManualError.manifest("\(what) has an empty \(key) entry")
            }
            result[ManualLanguage(rawValue: key)!] = text
        }
        return result
    }

    private static func checkFileName(_ name: String, chapter: String) throws {
        let pattern = "^[A-Za-z0-9][A-Za-z0-9._-]*\\.md$"
        guard name.range(of: pattern, options: .regularExpression) != nil, !name.contains("..")
        else {
            throw ManualError.manifest("chapter \(chapter) names an invalid file \(name)")
        }
    }
}
