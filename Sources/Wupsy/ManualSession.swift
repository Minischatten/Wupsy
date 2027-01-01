import Combine
import Foundation

/// One place in the manual, as remembered by the navigation history.
struct ManualHistoryEntry: Equatable {
    var chapter: String
    /// The language `anchor` and `block` belong to.
    var language: ManualLanguage
    /// The section at the top of the reading area, of any heading level.
    var anchor: String?
    /// The block at the top of the reading area, exact within one language.
    var block: Int?
}

/// The keys of the search field that change the search.
enum ManualSearchKey { case up, down, escape }

/// The state of an open manual window: chapter, language, position, history and sidebars.
///
/// A session exists only while the window is open; closing the window drops it together with
/// the parsed chapter. It never touches AppKit, so navigation is testable without a window.
/// Chapters are parsed off the main thread, one at a time, and only the chapter on screen is
/// kept; the chapter titles of the sidebar are the only data kept for the others.
@MainActor final class ManualSession: ObservableObject {
    typealias Loader =
        @Sendable (_ chapter: String, _ language: ManualLanguage) throws ->
        ManualDocument

    /// Position updates caused by a jump are ignored for this long, so the scroll position
    /// that the jump itself produces can never steer the navigation back.
    static let jumpSettleTime: TimeInterval = 0.6
    static let historyLimit = 100

    let manifest: ManualManifest
    private let loader: Loader
    private let preferences: ManualPreferences
    private let now: () -> Date
    private let openInBrowser: (URL) -> Void

    @Published private(set) var language: ManualLanguage
    @Published private(set) var chapterID: String
    /// The chapter on screen. It follows `chapterID` as soon as the chapter is parsed.
    @Published private(set) var document: ManualDocument?
    @Published private(set) var loadFailed = false
    /// Outline entry that covers the top of the reading area.
    @Published private(set) var activeSection: String?
    @Published private(set) var scrollRequest: ManualScrollRequest?
    @Published private(set) var titles: [ManualLanguage: [String: String]] = [:]
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published var showsChapters: Bool { didSet { preferences.showsChapters = showsChapters } }
    @Published var showsOutline: Bool { didSet { preferences.showsOutline = showsOutline } }

    // Search. The text is what the person typed; the terms exist while it is not empty.
    @Published var searchText = "" {
        didSet { if searchText != oldValue { searchTextChanged() } }
    }
    @Published private(set) var searchTerms: ManualSearchTerms?
    @Published private(set) var searchHits: [ManualSearchHit] = []
    /// True while the search index is being prepared or a search is running.
    @Published private(set) var searchPending = false
    @Published var selectedHit: String?
    /// The person closed the results panel; the search and its marks stay.
    @Published var resultsHidden = false
    @Published private(set) var searchFocusRequest = 0
    private var notedKeys: [ManualSearchKey] = []
    var isSearching: Bool { searchTerms != nil }
    /// Whether any search data (index, running preparation) is held; for tests.
    var holdsSearchData: Bool { searchIndex != nil || indexJob != nil || searchTask != nil }

    private(set) var history: [ManualHistoryEntry]
    private(set) var historyIndex = 0

    private enum Target: Sendable {
        case top
        case anchor(String)
        case position(block: Int?, anchor: String?, language: ManualLanguage)
        case block(Int)
    }
    private var pending: Target?
    private var generation = 0
    private var serial = 0
    private var jumpLockedUntil = Date.distantPast
    private var loadTask: Task<Void, Never>?
    private var titleTasks: [ManualLanguage: Task<Void, Never>] = [:]
    private var searchIndex: ManualSearchIndex?
    private var indexJob: (language: ManualLanguage, task: Task<ManualSearchIndex?, Never>)?
    private var searchTask: Task<Void, Never>?
    private var searchGeneration = 0

    init(
        manifest: ManualManifest, loader: @escaping Loader, preferences: ManualPreferences,
        appLanguage: ManualLanguage = .app, now: @escaping () -> Date = Date.init,
        openInBrowser: @escaping (URL) -> Void = { _ in }
    ) {
        self.manifest = manifest
        self.loader = loader
        self.preferences = preferences
        self.now = now
        self.openInBrowser = openInBrowser
        let language = preferences.resolvedLanguage(appLanguage: appLanguage)
        let first = manifest.chapters.first?.id ?? ""
        self.language = language
        chapterID = first
        showsChapters = preferences.showsChapters
        showsOutline = preferences.showsOutline
        history = [ManualHistoryEntry(chapter: first, language: language)]
        begin(chapter: first, target: .top)
        loadTitles(language)
    }

    convenience init(
        library: ManualLibrary, preferences: ManualPreferences,
        openInBrowser: @escaping (URL) -> Void = { _ in }
    ) {
        self.init(
            manifest: library.manifest,
            loader: { try library.document(chapter: $0, language: $1) },
            preferences: preferences, openInBrowser: openInBrowser)
    }

    /// Stops all work. The session is not used again afterwards.
    func cancel() {
        notedKeys = []
        generation += 1
        loadTask?.cancel()
        for task in titleTasks.values { task.cancel() }
        loadTask = nil
        titleTasks = [:]
        document = nil
        endSearchState()
    }

    /// Waits until loading has finished; for tests.
    func settle() async {
        await loadTask?.value
        for task in titleTasks.values { await task.value }
    }

    /// Waits until the running search has finished; for tests.
    func settleSearch() async { await searchTask?.value }

    // MARK: Navigation

    /// Goes to a chapter, at its start or at a section, and adds a history entry.
    func navigate(chapter: String, anchor: String? = nil) {
        guard manifest.chapter(id: chapter) != nil else { return }
        if chapter == chapterID, anchor == nil {
            // The same chapter again: back to its start, no new entry.
            begin(chapter: chapter, target: .top)
            return
        }
        if chapter == chapterID, let anchor, history[historyIndex].anchor == anchor {
            // Already at that section: scroll back to its start, no new entry.
            begin(chapter: chapter, target: .anchor(anchor))
            return
        }
        push(ManualHistoryEntry(chapter: chapter, language: language, anchor: anchor))
        begin(chapter: chapter, target: anchor.map(Target.anchor) ?? .top)
    }

    /// Goes to a section of the chapter on screen.
    func navigate(section anchor: String) { navigate(chapter: chapterID, anchor: anchor) }

    /// Handles a link that the reading area reports.
    func open(_ target: ManualLinkTarget) {
        switch target {
        case .sameDocument(let anchor):
            navigate(section: anchor)
        case .chapter(let id, let linked, let anchor):
            // A link names a file, so it also names its language.
            if linked != language { setLanguage(linked, keepingPosition: false) }
            navigate(chapter: id, anchor: anchor)
        case .otherLanguage(let linked, _):
            setLanguage(linked)
        case .external:
            // Chapter, position and history stay as they are.
            if let url = target.browserURL { openInBrowser(url) }
        case .technical, .invalid:
            break
        }
    }

    /// Opens the place that a language-neutral help context names; false if it is unknown.
    @discardableResult func open(context id: String) -> Bool {
        guard let context = manifest.contexts.first(where: { $0.id == id }) else { return false }
        navigate(chapter: context.chapterID, anchor: context.sections[language])
        return true
    }

    func goBack() { move(to: historyIndex - 1) }
    func goForward() { move(to: historyIndex + 1) }

    private func move(to index: Int) {
        guard history.indices.contains(index) else { return }
        historyIndex = index
        updateHistoryState()
        let entry = history[index]
        begin(
            chapter: entry.chapter,
            target: .position(block: entry.block, anchor: entry.anchor, language: entry.language))
    }

    // MARK: Language

    /// Switches the manual language and stays at the same chapter and section. This is not a
    /// navigation step and adds no history entry.
    func setLanguage(_ new: ManualLanguage, keepingPosition: Bool = true) {
        guard new != language else { return }
        let anchor = keepingPosition ? history[historyIndex].anchor : nil
        let old = language
        language = new
        preferences.language = new
        loadTitles(new)
        // The results of the old language are dropped; the same text is searched again.
        dropSearchData()
        selectedHit = nil
        searchHits = []
        if searchTerms != nil { runSearch() }
        begin(
            chapter: chapterID,
            target: keepingPosition ? .position(block: nil, anchor: anchor, language: old) : .top)
    }

    // MARK: Position

    /// The reading area reports the block at its top. Scrolling updates the highlighted
    /// section and the current history entry, but never adds an entry.
    func topBlockChanged(_ block: Int) {
        guard let document, now() >= jumpLockedUntil, block >= 0, block < document.blocks.count
        else { return }
        let active = ManualOutline.activeItem(in: document, block: block)
        if active != activeSection { activeSection = active }
        record(block: block, in: document)
    }

    private func record(block: Int, in document: ManualDocument) {
        history[historyIndex].chapter = document.chapterID
        history[historyIndex].language = document.language
        history[historyIndex].block = block
        history[historyIndex].anchor = ManualOutline.section(containing: block, in: document)?.id
    }

    // MARK: Loading

    private func begin(chapter: String, target: Target) {
        chapterID = chapter
        pending = target
        generation += 1
        let wanted = language
        if let document, document.chapterID == chapter, document.language == wanted,
            !Self.needsTranslation(target, into: wanted)
        {
            resolve(translatedAnchor: nil)
            return
        }
        let loader = self.loader
        let generation = self.generation
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                () -> (ManualDocument, String?)? in
                guard let document = try? loader(chapter, wanted) else { return nil }
                return (document, Self.translate(target, chapter: chapter, into: document, loader))
            }.value
            guard let self, self.generation == generation, !Task.isCancelled else { return }
            if let (document, translated) = result {
                self.document = document
                self.loadFailed = false
                self.resolve(translatedAnchor: translated)
            } else {
                self.document = nil
                self.loadFailed = true
                self.pending = nil
            }
        }
    }

    private nonisolated static func needsTranslation(
        _ target: Target, into language: ManualLanguage
    )
        -> Bool
    {
        if case .position(_, _?, let from) = target { return from != language }
        return false
    }

    /// Finds the section that matches a position remembered in the other language, with the
    /// section pairing that the data layer verified.
    private nonisolated static func translate(
        _ target: Target, chapter: String, into document: ManualDocument, _ loader: Loader
    ) -> String? {
        guard case .position(_, let anchor?, let from) = target, from != document.language,
            let other = try? loader(chapter, from)
        else { return nil }
        let pairing =
            from == .de
            ? ManualSectionPairing(german: other, english: document)
            : ManualSectionPairing(german: document, english: other)
        return pairing.counterpart(of: anchor, from: from)
    }

    private func resolve(translatedAnchor: String?) {
        guard let document, let target = pending else { return }
        pending = nil
        var block = 0
        switch target {
        case .top:
            break
        case .anchor(let anchor):
            block = document.section(anchor: anchor)?.blocks.lowerBound ?? 0
        case .block(let wanted):
            block = min(max(wanted, 0), max(document.blocks.count - 1, 0))
        case .position(let exact, let anchor, let from):
            if from == document.language {
                if let exact, exact < document.blocks.count {
                    block = exact
                } else if let anchor {
                    block = document.section(anchor: anchor)?.blocks.lowerBound ?? 0
                }
            } else if let translatedAnchor {
                block = document.section(anchor: translatedAnchor)?.blocks.lowerBound ?? 0
            }
        }
        serial += 1
        scrollRequest = ManualScrollRequest(serial: serial, block: block)
        jumpLockedUntil = now().addingTimeInterval(Self.jumpSettleTime)
        let active = ManualOutline.activeItem(in: document, block: block)
        if active != activeSection { activeSection = active }
        record(block: block, in: document)
    }

    private func push(_ entry: ManualHistoryEntry) {
        history.removeSubrange((historyIndex + 1)...)
        history.append(entry)
        if history.count > Self.historyLimit {
            history.removeFirst(history.count - Self.historyLimit)
        }
        historyIndex = history.count - 1
        updateHistoryState()
    }

    private func updateHistoryState() {
        canGoBack = historyIndex > 0
        canGoForward = historyIndex < history.count - 1
    }

    // MARK: Search

    /// Focuses the search field (⌘F) and shows the results panel again if it was closed.
    func requestSearchFocus() {
        resultsHidden = false
        searchFocusRequest += 1
    }

    /// A key that the search field accepted. SwiftUI delivers it during a view update, in which
    /// nothing may be published, so it is only noted. The manual window carries it out as soon as
    /// it has delivered the event, before the next one.
    func note(_ key: ManualSearchKey) {
        notedKeys.append(key)
        // Only for keys that did not come through the event of the window.
        if notedKeys.count == 1 { Task { [weak self] in self?.carryOutNotedKeys() } }
    }

    func carryOutNotedKeys() {
        while !notedKeys.isEmpty {
            switch notedKeys.removeFirst() {
            case .up: moveSelection(by: -1)
            case .down: moveSelection(by: 1)
            case .escape: if isSearching || !searchText.isEmpty { clearSearch() }
            }
        }
    }

    /// Ends the search: text, results, marks and index. The reading position stays.
    func clearSearch() {
        if searchText.isEmpty { endSearchState() } else { searchText = "" }
    }

    private func searchTextChanged() {
        resultsHidden = false
        let terms = ManualSearchTerms.parse(searchText)
        if terms.isEmpty {
            endSearchState()
            return
        }
        searchTerms = terms
        runSearch()
    }

    private func dropSearchData() {
        indexJob?.task.cancel()
        indexJob = nil
        searchIndex = nil
    }

    private func endSearchState() {
        searchGeneration += 1
        searchTask?.cancel()
        searchTask = nil
        dropSearchData()
        if searchTerms != nil { searchTerms = nil }
        if !searchHits.isEmpty { searchHits = [] }
        selectedHit = nil
        searchPending = false
    }

    /// Searches off the main thread. Only the answer to the newest query is used.
    private func runSearch() {
        guard let terms = searchTerms else { return }
        searchGeneration += 1
        let generation = searchGeneration
        searchTask?.cancel()
        let wanted = language
        let ready = searchIndex?.language == wanted ? searchIndex : nil
        let job = ready == nil ? makeIndexJob(for: wanted) : nil
        if ready == nil { searchPending = true }
        searchTask = Task { [weak self] in
            var index = ready
            if index == nil, let job { index = await job.value }
            guard let index, let self, self.searchGeneration == generation, !Task.isCancelled
            else { return }
            self.searchIndex = index
            self.indexJob = nil
            let hits = await Task.detached(priority: .userInitiated) {
                ManualSearch.search(terms, in: index)
            }.value
            guard self.searchGeneration == generation, !Task.isCancelled else { return }
            self.searchHits = hits
            self.searchPending = false
            if let selected = self.selectedHit, !hits.contains(where: { $0.id == selected }) {
                self.selectedHit = nil
            }
        }
    }

    private func makeIndexJob(for language: ManualLanguage) -> Task<ManualSearchIndex?, Never> {
        if let indexJob, indexJob.language == language { return indexJob.task }
        indexJob?.task.cancel()
        let chapters = manifest.chapters.map(\.id)
        let loader = self.loader
        // The chapter on screen is already parsed; the others are parsed once for the index.
        let current = document?.language == language ? document : nil
        let task = Task.detached(priority: .userInitiated) { () -> ManualSearchIndex? in
            var documents: [ManualDocument] = []
            for chapter in chapters {
                if Task.isCancelled { return nil }
                if let current, current.chapterID == chapter {
                    documents.append(current)
                } else if let parsed = try? loader(chapter, language) {
                    documents.append(parsed)
                }
            }
            return ManualSearchIndex(language: language, documents: documents)
        }
        indexJob = (language, task)
        return task
    }

    func moveSelection(by step: Int) {
        guard !searchHits.isEmpty else { return }
        let current = searchHits.firstIndex { $0.id == selectedHit }
        let next = current.map { $0 + step } ?? (step > 0 ? 0 : searchHits.count - 1)
        selectedHit = searchHits[min(max(next, 0), searchHits.count - 1)].id
    }

    /// Return in the search field: opens the selected result, or the first one.
    func openSelectedHit() {
        let hit = searchHits.first { $0.id == selectedHit } ?? searchHits.first
        if let hit { open(hit: hit) }
    }

    /// Opens a result with the normal navigation: one history entry, unless the person is
    /// already at that block. The results stay open.
    func open(hit: ManualSearchHit) {
        selectedHit = hit.id
        guard manifest.chapter(id: hit.chapterID) != nil else { return }
        if hit.chapterID == chapterID, history[historyIndex].block == hit.block,
            history[historyIndex].language == language
        {
            begin(chapter: hit.chapterID, target: .block(hit.block))
            return
        }
        push(
            ManualHistoryEntry(
                chapter: hit.chapterID, language: language, anchor: hit.sectionID,
                block: hit.block))
        begin(chapter: hit.chapterID, target: .block(hit.block))
    }

    // MARK: Chapter titles

    private func loadTitles(_ language: ManualLanguage) {
        guard titles[language] == nil, titleTasks[language] == nil else { return }
        let chapters = manifest.chapters.map(\.id)
        let loader = self.loader
        titleTasks[language] = Task { [weak self] in
            let found = await Task.detached(priority: .utility) { () -> [String: String] in
                var result: [String: String] = [:]
                for chapter in chapters {
                    if let document = try? loader(chapter, language) {
                        result[chapter] = document.title
                    }
                }
                return result
            }.value
            guard let self, !Task.isCancelled else { return }
            self.titles[language] = found
            self.titleTasks[language] = nil
        }
    }

    /// Title of a chapter in the manual language, empty until it is known.
    func title(of chapter: String) -> String { titles[language]?[chapter] ?? "" }
}
