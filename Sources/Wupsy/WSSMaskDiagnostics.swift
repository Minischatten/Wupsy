import Foundation
import os

/// The technical cause of a failed mask operation for the system log. Only type,
/// case and error numbers are written: no paths, names or wallpaper content.
enum WSSMaskDiagnostics {
    enum Operation: String {
        case load, begin, prepare, stroke, apply, manage, shape
    }
    private static let log = Logger(
        subsystem: ProductIdentity.bundleIdentifier, category: "editor-mask")

    static func summary(_ operation: Operation, _ error: Error) -> String {
        let cause: String
        switch error {
        case let error as WSSResourceExhaustion:
            cause = "resource-exhausted errno=\(error.code)"
        case let error as WSSStagingError:
            cause = "staging-file \(caseName(error))"
        default:
            let bridged = error as NSError
            let type = String(describing: Swift.type(of: error))
            var text = "\(type).\(caseName(error)) domain=\(bridged.domain) code=\(bridged.code)"
            if let underlying = bridged.userInfo[NSUnderlyingErrorKey] as? NSError {
                text += " underlying=\(underlying.domain):\(underlying.code)"
            }
            cause = "error " + text
        }
        return "mask \(operation.rawValue) failed: \(cause)"
    }

    /// The case without its associated values, which may name files.
    private static func caseName(_ error: Error) -> String {
        let mirror = Mirror(reflecting: error)
        guard mirror.displayStyle == .enum else { return "-" }
        return mirror.children.first?.label ?? String(describing: error)
    }

    @discardableResult
    static func report(_ operation: Operation, _ error: Error) -> String {
        let text = summary(operation, error)
        if !(error is CancellationError) { log.error("\(text, privacy: .public)") }
        return text
    }

    /// The hint shown for a stroke that was not applied.
    static func strokeMessage(_ error: Error, language: String? = nil) -> String {
        switch error {
        case is WSSResourceExhaustion:
            return EditorText.maskStrokeResourceError.localized(language: language)
        case let error as WSSStagingError:
            // The stroke changed nothing; the unusable file is the new fact.
            let lead: EditorText = error == .missing ? .workFileMissing : .workFileChanged
            return [EditorText.maskStrokeError, lead, .workFileOptions]
                .map { $0.localized(language: language) }.joined(separator: " ")
        case WSSImageImportError.stagingBudget:
            return EditorText.maskStrokeStagingBudget.format(
                Int64(WSSImageImporter.stagingLimit / (1024 * 1024)), language: language)
        default: return EditorText.maskStrokeError.localized(language: language)
        }
    }
}
