import Foundation

/// Why a temporary editor work file or a system resource could not be used. Only the
/// categories that the existing checks establish reliably: a missing file, a file
/// that is no longer the one the editor created (changed, replaced or unreadable),
/// and a system that lacks a resource. It carries no path, name or content, and it
/// never claims who removed or changed a file.
enum WSSEditorResourceFault: Equatable {
    case fileMissing, fileChanged, systemResources

    init?(_ error: Error) {
        switch error {
        case let error as WSSStagingError:
            self = error == .missing ? .fileMissing : .fileChanged
        case is WSSResourceExhaustion:
            self = .systemResources
        default:
            return nil
        }
    }

    /// The technical description. Presentation uses localized text instead.
    var technicalDescription: String {
        switch self {
        case .fileMissing: return "a temporary editor file is missing"
        case .fileChanged: return "a temporary editor file was changed or replaced"
        case .systemResources: return "the system lacks a resource for a file operation"
        }
    }
}
