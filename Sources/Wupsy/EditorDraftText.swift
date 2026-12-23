import Foundation

/// Texts about automatic drafts. "Save" always means the regular save of a wallpaper; a
/// draft is kept, never saved.
enum EditorDraftText: String, CaseIterable {
    case title
    case menu
    case menuCount
    case intro
    case laterHint
    case emptyTitle
    case emptyDetail
    case listFailed
    case lastState
    case size
    case titleDamaged
    case titleNewer
    case titleInUse
    case titleUnreadable
    case originalNone
    case originalUnchanged
    case originalChanged
    case originalMissing
    case damaged
    case newer
    case inUse
    case unreadable
    case interrupted
    case working
    case restore
    case discard
    case later
    case close
    case restoreAX
    case discardAX
    case finderAX
    case discardTitle
    case discardDetail
    case discardNeverSaved
    case discardUnusable
    case discardConfirm
    case openTitle
    case openDetail
    case openRestore
    case openOriginal
    case originalFailedTitle
    case originalFailedDetail
    case nowChangedTitle
    case nowChangedDetail
    case errorSpace = "error.space"
    case errorAccess = "error.access"
    case errorInUse = "error.inUse"
    case errorMissing = "error.missing"
    case errorEdited = "error.edited"
    case errorBusy = "error.busy"
    case errorDamaged = "error.damaged"
    case errorGeneral = "error.general"
    case restored
    case restoredHelp
    case restoredName
    case statusSaved = "status.saved"
    case statusNone = "status.none"
    case statusOutdated = "status.outdated"
    case statusCurrent = "status.current"
    case statusHelp = "status.help"
    case statusFailedShort = "status.failedShort"
    case statusFailedOutdated = "status.failedOutdated"
    case statusFailedNone = "status.failedNone"
    case statusSpace = "status.space"
    case statusAccess = "status.access"
    case statusLimit = "status.limit"
    case statusSource = "status.source"
    case statusGeneral = "status.general"
    case statusRetry = "status.retry"
    case statusNoRetry = "status.noRetry"

    func text(language: String? = nil) -> String {
        Localization.string(key: "drafts." + rawValue, language: language)
    }
    func format(_ values: CVarArg..., language: String? = nil) -> String {
        String(
            format: text(language: language),
            locale: language.map(Locale.init(identifier:)) ?? .current, arguments: values)
    }
    static func date(_ date: Date, language: String? = nil) -> String {
        date.formatted(
            Date.FormatStyle(date: .long, time: .shortened)
                .locale(language.map(Locale.init(identifier:)) ?? .current))
    }
    static func amount(_ bytes: Int, language: String? = nil) -> String {
        Int64(bytes).formatted(
            ByteCountFormatStyle(style: .file)
                .locale(language.map(Locale.init(identifier:)) ?? .current))
    }
}

extension EditorDraftText {
    private static func isSpace(_ code: Int32) -> Bool { code == ENOSPC || code == EDQUOT }
    private static func isAccess(_ code: Int32) -> Bool {
        [EACCES, EPERM, EROFS].contains(code)
    }

    /// Why a restore or a discard failed. Nil if Wupsy is quitting or the user stopped it.
    static func failure(_ error: Error) -> EditorDraftText? {
        switch error {
        case is CancellationError: return nil
        case EditorDraftRecoveryError.damaged: return .errorDamaged
        case EditorDraftRecoveryError.newerFormat: return .newer
        case EditorDraftRecoveryError.originalIsEdited: return .errorEdited
        case EditorDraftError.storage(_, let code) where isSpace(code): return .errorSpace
        case EditorDraftError.storage(_, let code) where isAccess(code): return .errorAccess
        case EditorDraftError.inUse, WSSSaveAsError.busy: return .errorInUse
        case EditorDraftError.missing: return .errorMissing
        case is MaintenanceError: return .errorBusy
        default: return .errorGeneral
        }
    }

    /// Why the open editor could not be backed up.
    static func reason(_ error: EditorDraftError) -> EditorDraftText {
        switch error {
        case .storage(_, let code) where isSpace(code): return .statusSpace
        case .storage(_, let code) where isAccess(code): return .statusAccess
        case .limit: return .statusLimit
        case .sourceUnavailable, .sourceChanged: return .statusSource
        default: return .statusGeneral
        }
    }
}
