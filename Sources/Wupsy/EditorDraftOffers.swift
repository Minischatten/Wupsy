import Combine
import Foundation

/// State and actions for the recovery window. Shows nothing itself and never restores
/// without a request.
@MainActor final class EditorDraftOffers: ObservableObject {
    /// Drafts of earlier runs that wait for a decision, the latest first.
    @Published private(set) var entries: [EditorDraftEntry] = []
    /// The window should appear by itself. Once for each draft; afterwards only the menu
    /// leads to it.
    @Published private(set) var needsAttention = false
    /// Why the drafts could not be listed or cleaned up. The files stay.
    @Published private(set) var error: Error?
    /// Drafts whose restore or discard is running.
    @Published private(set) var busy: Set<UUID> = []

    private static let offeredKey = "editorDraftsOffered"
    private let recovery: EditorDraftRecovery
    private let editors: WSSEditorCoordinator
    private let defaults: UserDefaults

    init(recovery: EditorDraftRecovery, editors: WSSEditorCoordinator, defaults: UserDefaults) {
        self.recovery = recovery
        self.editors = editors
        self.defaults = defaults
    }

    private var offered: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.offeredKey) ?? []) }
        set {
            defaults.set(newValue.isEmpty ? nil : newValue.sorted(), forKey: Self.offeredKey)
        }
    }

    /// Once at the start, after a restore of the library and before an editor opens.
    func start() async {
        do { try await recovery.cleanUp() } catch { self.error = error }
        await refresh()
        guard error == nil else { return }
        let found = Set(entries.map(\.id.uuidString))
        needsAttention = !found.subtracting(offered).isEmpty
        // Identifiers of drafts that are gone are forgotten here as well.
        if found != offered { offered = found }
    }
    /// Reads the drafts again, for example when the window or the menu opens.
    func refresh() async {
        do {
            let own = await editors.openDraftIDs()
            // The drafts of open editors are no offers.
            entries = try await recovery.entries().filter { !own.contains($0.id) }
            error = nil
        } catch { self.error = error }
    }
    /// Decides nothing: every draft stays exactly as it is.
    func later() { needsAttention = false }

    /// The draft to ask about before the original is opened normally. Nil if there is none
    /// or an editor already shows the wallpaper.
    func entry(forOpening wallpaper: UUID) async -> EditorDraftEntry? {
        guard !editors.openIDs.contains(wallpaper) else { return nil }
        return try? await recovery.entry(forOpening: wallpaper)
    }
    func restore(_ id: UUID) async throws -> WSSEditorCoordinator.RestoredDraft {
        busy.insert(id)
        defer { busy.remove(id) }
        do {
            let result = try await editors.restoreDraft(id)
            // If Wupsy ends unexpectedly again, the same draft needs attention again.
            offered.remove(id.uuidString)
            await refresh()
            return result
        } catch {
            await refresh()
            throw error
        }
    }
    /// Final. Ask before.
    func discard(_ id: UUID) async throws {
        busy.insert(id)
        defer { busy.remove(id) }
        do { try await recovery.discard(id) } catch {
            await refresh()
            throw error
        }
        offered.remove(id.uuidString)
        await refresh()
    }
}
