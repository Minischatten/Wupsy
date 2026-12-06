import Foundation

// Internal typed evidence only; never log the underlying project path or bytes.
struct WSSDirectionCommitFailure {
    enum Stage: Equatable { case paint, adoption }
    enum Category: Equatable {
        case budget, storage, validation, stale, cancelled, other
        /// A temporary editor work file or system resource was unusable.
        case workFile(WSSEditorResourceFault)
    }
    let stage: Stage
    let cause: Error
    let retainedVectorBytes: Int
    var category: Category { Self.classify(cause) }
    private static func classify(_ error: Error) -> Category {
        if let wrapped = error as? WSSDirectionPaintFailure { return classify(wrapped.cause) }
        if error is CancellationError { return .cancelled }
        if let fault = WSSEditorResourceFault(error) { return .workFile(fault) }
        if let error = error as? WSSVectorFieldEditError {
            switch error {
            case .budget: return .budget
            case .stale: return .stale
            case .invalid, .unsupported: return .validation
            }
        }
        if let error = error as? WSSImageImportError {
            switch error {
            case .stagingBudget: return .budget
            case .storage, .cleanup: return .storage
            default: return .validation
            }
        }
        if let error = error as? WSSVectorPaintError {
            switch error {
            case .budget: return .budget
            default: return .validation
            }
        }
        if let error = error as? WSSSceneError, error == .decodedImageBudget { return .budget }
        if error is WSSDocumentError || error is WSSSceneError { return .validation }
        if error is WSSSaveError { return .stale }
        return .other
    }
    var message: String { localizedMessage() }
    func localizedMessage(language: String? = nil) -> String {
        func text(_ resource: EditorText) -> String { resource.localized(language: language) }
        switch category {
        case .budget: return text(.directionResourceBudget)
        case .storage: return text(.directionStorageError)
        case .stale: return text(.directionTargetChanged)
        case .workFile(let fault):
            // The stroke changed nothing; the unusable file or resource is the new fact.
            let reason: [EditorText]
            switch fault {
            case .fileMissing: reason = [.workFileMissing, .workFileOptions]
            case .fileChanged: reason = [.workFileChanged, .workFileOptions]
            case .systemResources: reason = [.workFileSystemResources, .workFileTryAgain]
            }
            return ([.directionCommitError] + reason).map(text).joined(separator: " ")
        default: return text(.directionCommitError)
        }
    }
}
