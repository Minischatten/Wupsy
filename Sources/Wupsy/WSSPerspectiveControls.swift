import SwiftUI

/// Inspector controls of a path perspective, shared between path layers. They are
/// one block in the surrounding stack. The shared texts are stored under the
/// Music Notes keys; an effect adds its own controls in `extra`.
struct WSSPerspectiveControls<Extra: View>: View {
    @ObservedObject var document: WSSEditorDocument
    let perspective: WSSPathPerspective
    /// Why perspective cannot be used now, or nil where it can.
    var unavailable: String? = nil
    let identifier: String
    var showsHeading = true
    let perform: (() throws -> Void) -> Void
    /// Shows a value the scene has no room for; the field then returns to the value before.
    var refused: ((Error) -> Void)? = nil
    /// Applies one change under this undo name.
    let change: (_ name: String, _ change: (inout WSSPathPerspective) -> Void) throws -> Void
    /// Shown below the shared controls while perspective is enabled.
    @ViewBuilder var extra: Extra

    private func text(_ key: String) -> String { WSSMusicNotesText.text(key) }

    var body: some View {
        let title = text("perspectiveTitle")
        VStack(alignment: .leading, spacing: 6) {
            if showsHeading { Text(title).wupsyFont(.headline) }
            if let unavailable {
                Text(unavailable)
                    .wupsyFont(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Toggle(
                    title,
                    isOn: Binding(
                        get: { perspective.enabled },
                        set: { enabled in
                            perform {
                                guard document.finishEditing() else { return }
                                try change(title) { $0.enabled = enabled }
                            }
                        })
                )
                .accessibilityIdentifier(identifier + ".enabled")
                if perspective.enabled {
                    field("perspectiveStart", perspective.start) { $0.start = $1 }
                    field("perspectiveEnd", perspective.end) { $0.end = $1 }
                    Button(text("perspectiveSwap")) {
                        perform {
                            guard document.finishEditing() else { return }
                            try change(text("perspectiveSwap")) {
                                ($0.start, $0.end) = ($0.end, $0.start)
                            }
                        }
                    }
                    extra
                }
            }
        }
    }

    private func field(
        _ key: String, _ value: Float, set: @escaping (inout WSSPathPerspective, Float) -> Void
    ) -> some View {
        let title = text(key)
        return HStack {
            Text(title).wupsyFont(.caption)
            Spacer()
            WSSParameterTextField(
                value: value, range: WSSPathPerspective.percentRange, title: title,
                maximumFractionDigits: 3,
                onRefusal: refused.map { show in
                    { error, _, _ in
                        show(error)
                        return true
                    }
                }
            ) { next in
                try change(title) { set(&$0, next) }
            }.wupsyControlFrame(width: 100)
        }
    }
}
