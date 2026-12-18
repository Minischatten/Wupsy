import Foundation

// Editor-only presentation boundary. Backend descriptions, identities and shared
// runtime diagnostics remain technical; opaque details are never parsed.
enum EditorErrorPresentation {
    static func message(_ error: Error, language: String? = nil) -> String {
        let presentationLanguage = language.map {
            Localization.bundle.path(forResource: $0, ofType: "lproj") == nil ? "en" : $0
        }
        func text(_ resource: EditorText) -> String {
            resource.localized(language: presentationLanguage)
        }
        func detail(_ message: String, _ evidence: String) -> String {
            EditorText.errorWithDetail.format(message, evidence, language: presentationLanguage)
        }
        switch error {
        case is WSSResourceExhaustion: return text(.errorResources)
        case let error as WSSStagingError:
            return workFileMessage(
                WSSEditorResourceFault(error) ?? .fileChanged, context: .operation,
                language: presentationLanguage)
        case let error as WSSSlimePuddleError:
            return error.localized()
        case let error as WSSSlimeTimingError:
            return error.localized(language: presentationLanguage)
        case let error as WSSPathRejection:
            return detail(error.localized(language: presentationLanguage), error.detail)
        case let error as WSSPathGroupRefusal:
            return error.localized(language: presentationLanguage)
        case let error as WSSPathLinkRefusal:
            return error.localized(language: presentationLanguage)
        case let error as WSSPathClipboardError:
            return error.localized(language: presentationLanguage)
        case let error as WSSBubblesEditError:
            return error.localized(language: presentationLanguage)
        case let error as WSSEditorLimitError:
            return detail(error.localized(language: presentationLanguage), error.technicalDetail)
        case is WSSTrailAuthoringError: return text(.trailCapacity)
        case let error as WSSRainAuthoringError:
            switch error {
            case .capacity: return text(.rainCapacity)
            case .smallRegion: return text(.rainSmallRegion)
            }
        case let error as WSSImageImportError:
            switch error {
            case .clipboardUnsupported: return text(.errorClipboardImageUnsupported)
            case .clipboardCorrupt: return text(.errorClipboardImageCorrupt)
            case .clipboardSize:
                return EditorText.errorClipboardImageSize.format(
                    Int64(128), language: presentationLanguage)
            case .unsupported: return text(.errorImageUnsupported)
            case .corrupt: return text(.errorImageCorrupt)
            case .truncated: return text(.errorImageTruncated)
            case .dimensions:
                return EditorText.errorImageDimensions.format(
                    Int64(8192), language: presentationLanguage)
            case .pixels:
                return EditorText.errorImagePixels.format(Int64(32), language: presentationLanguage)
            case .decodedBudget:
                return ImportText.decodedBudget.localized(language: presentationLanguage)
            case .fileSize:
                return EditorText.errorImageFileSize.format(
                    Int64(128), language: presentationLanguage)
            case .layerLimit:
                return EditorText.errorImageLayers.format(
                    Int64(128), language: presentationLanguage)
            case .stagingBudget:
                return EditorText.errorImageStaging.format(
                    Int64(512), language: presentationLanguage)
            case .incompatible: return text(.errorImageIncompatible)
            case .stale: return text(.errorImageStale)
            case .storage: return text(.errorImageStorage)
            case .cleanup: return text(.errorImageCleanup)
            }
        case let error as WSSSaveError:
            switch error {
            case .validationFailed(let evidence):
                return detail(text(.errorSaveValidation), evidence)
            case .externalConflict: return text(.errorSaveConflict)
            case .targetDisappeared: return text(.errorSaveTarget)
            case .writeFailed(let evidence): return detail(text(.errorSaveWrite), evidence)
            case .commitFailed(let evidence): return detail(text(.errorSaveCommit), evidence)
            case .editorResource(let fault):
                return workFileMessage(fault, context: .save, language: presentationLanguage)
            }
        case let error as WSSImagePublicationError:
            switch error {
            case .conflict: return text(.imageReplacementConflict)
            }
        case let error as WSSSaveAsError:
            switch error {
            case .busy: return text(.waitSaveAs)
            case .name: return text(.nameBytes)
            case .budget:
                return EditorText.errorCopyBudget.format(Int64(512), language: presentationLanguage)
            case .conflict: return text(.errorCopyConflict)
            case .collision: return text(.errorCopyCollision)
            case .storage: return text(.errorCopyStorage)
            case .invalid: return text(.errorCopyInvalid)
            case .cleanup: return text(.errorCopyCleanup)
            case .library: return text(.errorCopyLibrary)
            case .editorResource(let fault, let firstSave):
                return workFileMessage(
                    fault, context: firstSave ? .firstSave : .saveAs, language: presentationLanguage
                )
            }
        case let error as WSSMaskError:
            switch error {
            case .stale: return text(.errorMaskStale)
            case .unsupported: return text(.errorMaskUnsupported)
            case .invalid: return text(.errorMaskInvalid)
            case .budget: return text(.errorMaskBudget)
            case .transaction: return text(.errorMaskTransaction)
            }
        case let error as WSSVectorFieldEditError:
            // Add Flow can surface these resource-preparation failures. Paint's
            // internal stale/unsupported cases retain the existing C wrappers.
            switch error {
            case .invalid: return text(.errorVectorInvalid)
            case .budget:
                return EditorText.errorVectorBudget.format(
                    Int64(128), language: presentationLanguage)
            case .stale, .unsupported:
                return EditorText.errorOperation.format(
                    error.localizedDescription, language: presentationLanguage)
            }
        default:
            if let wss = WSSFailurePresentation(error, language: presentationLanguage) {
                return detail(wss.explanation, wss.technicalDetails)
            }
            return EditorText.errorOperation.format(
                error.localizedDescription, language: presentationLanguage)
        }
    }

    /// The message of an error without its technical details, and those details where
    /// the message has them, for presentations that add their own sentences before the
    /// details. `message(_:language:)` is the explanation followed by the details.
    static func parts(_ error: Error, language: String? = nil) -> (
        explanation: String, detail: String?
    ) {
        let presentationLanguage = language.map {
            Localization.bundle.path(forResource: $0, ofType: "lproj") == nil ? "en" : $0
        }
        switch error {
        case let error as WSSPathRejection:
            return (error.localized(language: presentationLanguage), error.detail)
        case let error as WSSEditorLimitError:
            return (error.localized(language: presentationLanguage), error.technicalDetail)
        case is WSSSceneError, is WSSDocumentError:
            // The same split `message` shows through its default presentation.
            if let wss = WSSFailurePresentation(error, language: presentationLanguage) {
                return (wss.explanation, wss.technicalDetails)
            }
            return (message(error, language: language), nil)
        default:
            return (message(error, language: language), nil)
        }
    }

    /// The action a message about an unusable work file belongs to.
    enum WorkFileContext { case operation, save, saveAs, firstSave }

    /// What failed, whether the saved state is intact, and which ways out exist, built
    /// only from what the fault and the context establish. It never says who removed
    /// or changed a file, and it promises no recovery.
    static func workFileMessage(
        _ fault: WSSEditorResourceFault, context: WorkFileContext, language: String? = nil
    ) -> String {
        func text(_ resource: EditorText) -> String { resource.localized(language: language) }
        var sentences: [String]
        switch fault {
        case .fileMissing: sentences = [text(.workFileMissing)]
        case .fileChanged: sentences = [text(.workFileChanged)]
        case .systemResources: sentences = [text(.workFileSystemResources)]
        }
        switch context {
        case .operation:
            if fault == .systemResources { return text(.errorResources) }
            sentences += [text(.workFileNothingChanged), text(.workFileOptions)]
        case .save:
            sentences.append(text(.workFileStateSave))
            sentences +=
                fault == .systemResources
                ? [text(.workFileTryAgain)] : [text(.workFileOptions), text(.workFileReopen)]
        case .saveAs:
            sentences.append(text(.workFileStateSaveAs))
            sentences +=
                fault == .systemResources
                ? [text(.workFileTryAgain)] : [text(.workFileOptions), text(.workFileReopen)]
        case .firstSave:
            sentences.append(text(.workFileStateFirstSave))
            sentences +=
                fault == .systemResources
                ? [text(.workFileTryAgain)] : [text(.workFileOptions)]
        }
        return sentences.joined(separator: " ")
    }

    /// The message of a failed first save of a never saved wallpaper. Its project is a
    /// temporary draft: a draft file that is gone or changed shows up as an external
    /// change or a vanished target, and neither can be reloaded.
    static func firstSaveMessage(_ error: Error, language: String? = nil) -> String {
        if let error = error as? WSSSaveError,
            error == .externalConflict || error == .targetDisappeared
        {
            return EditorText.draftFilesUnavailable.localized(language: language)
        }
        return message(error, language: language)
    }
}
