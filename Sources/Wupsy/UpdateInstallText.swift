import Foundation

enum UpdateInstallText: String, CaseIterable {
    case backUpAndInstall, install, installAnyway, searchAgain, retry, quitAnyway, show
    case searching, notesTitle, notesOnlyEnglish, notesOnlyGerman, notesMissing
    case restartHint, recommendation, incompleteTitle, incompleteDetail
    case downloading, preparing, preparingDetail, restarting, restartingDetail
    case withdrawing, withdrawingPreparing, unconfirmedTitle, unconfirmedDetail
    case searchFailedDetail, searchOffline, searchUnreachable, searchTimedOut, searchMissing
    case searchServerError, searchUnreadable
    case unchanged, failedTitle, notAuthenticDetail, downloadFailedDetail
    case errorDetail, unclearDetail, changedDetail, quitRefusedDetail, recordDetail
    case authorizationDetail
    case busyTitle, busyDetail, locationTitle, moveDetail, rightsDetail
    case rootDetail
    case updatedTitle, updatedDetail, notCompletedTitle, notCompletedDetail
    case damagedTitle, damagedDetail

    func text(language: String? = nil) -> String {
        Localization.string(key: "updates.install." + rawValue, language: language)
    }
    func format(_ values: CVarArg..., language: String? = nil) -> String {
        String(
            format: text(language: language),
            locale: language.map(Locale.init(identifier:)) ?? .current, arguments: values)
    }
}
