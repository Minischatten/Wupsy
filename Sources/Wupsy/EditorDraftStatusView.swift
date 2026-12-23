import AppKit
import SwiftUI

/// The status of the automatic draft of one editor. An object of its own, so that a backup
/// never redraws the editor.
@MainActor final class EditorDraftStatusModel: ObservableObject {
    /// Nil while this editor keeps no drafts.
    @Published var status: EditorDraftStatus?
}

/// What an editor says about its draft. Quiet as long as everything works.
struct EditorDraftStatusContent: Equatable {
    var text: String
    var isWarning = false

    /// `isUnsaved`: there is something the user has not saved. Only then a draft matters.
    init(_ status: EditorDraftStatus, isUnsaved: Bool, language: String? = nil) {
        func text(_ key: EditorDraftText) -> String { key.text(language: language) }
        guard isUnsaved else {
            self.text = text(.statusSaved)
            return
        }
        if let error = status.error {
            // Even an error leaves the previous draft valid, but it is never called current.
            self.text = [
                text(status.draft == .none ? .statusFailedNone : .statusFailedOutdated),
                text(EditorDraftText.reason(error)),
                text(error.isPermanent ? .statusNoRetry : .statusRetry),
            ].joined(separator: " ")
            isWarning = true
            return
        }
        switch status.draft {
        case .none: self.text = text(.statusNone)
        case .outdated: self.text = text(.statusOutdated)
        case .current: self.text = text(.statusCurrent)
        }
    }
}

/// Below the layer list, so that the canvas keeps its size when a message comes or goes.
struct EditorDraftStatusView: View {
    @ObservedObject var model: EditorDraftStatusModel
    let isUnsaved: Bool
    let restoration: EditorDraftRestoration?
    var language: String?

    var body: some View {
        if let status = model.status {
            let content = EditorDraftStatusContent(
                status, isUnsaved: isUnsaved, language: language)
            VStack(alignment: .leading, spacing: 4) {
                if let restoration {
                    Text(verbatim: EditorDraftText.restored.text(language: language))
                        .fontWeight(.semibold)
                    Text(
                        verbatim: EditorDraftText.restoredHelp.format(
                            EditorDraftText.date(restoration.savedAt, language: language),
                            language: language)
                    ).foregroundStyle(.wupsyQuiet)
                }
                if content.isWarning {
                    Label {
                        Text(verbatim: content.text)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange).accessibilityHidden(true)
                    }
                } else {
                    Text(verbatim: content.text).foregroundStyle(.wupsyQuiet)
                }
            }
            .wupsyFont(.caption)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(EditorDraftText.statusHelp.text(language: language))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("wss.draft.status")
            .wupsyPadding(.horizontal, 10).wupsyPadding(.bottom, 10)
        }
    }
}

extension EditorDraftStatusModel {
    /// The line below the window title: only what the user must not overlook.
    static func subtitle(
        restoration: EditorDraftRestoration?, status: EditorDraftStatus?, isUnsaved: Bool,
        language: String? = nil
    ) -> String {
        var parts: [EditorDraftText] = []
        if restoration != nil { parts.append(.restored) }
        if isUnsaved, status?.error != nil { parts.append(.statusFailedShort) }
        return parts.map { $0.text(language: language) }.joined(separator: " · ")
    }
}

extension ShapeStyle where Self == Color {
    /// Quieter than the text next to it, but above a contrast of 4.5:1 on every window
    /// background. The secondary system color is not, in the light appearance.
    static var wupsyQuiet: Color { .primary.opacity(0.75) }
}
