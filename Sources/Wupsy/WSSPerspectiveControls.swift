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

    private let standard = WSSPathPerspective()
    private var resets: WSSResets {
        .init(finishEditing: document.finishEditing, perform: perform)
    }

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
                .wssReset(
                    resets, title, identifier + ".reset.enabled",
                    isStandard: perspective.enabled == standard.enabled
                ) { try change(title) { $0.enabled = standard.enabled } }
                if perspective.enabled {
                    field("perspectiveStart", \.start)
                    field("perspectiveEnd", \.end)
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
        _ key: String, _ property: WritableKeyPath<WSSPathPerspective, Float>
    ) -> some View {
        let value = perspective[keyPath: property]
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
                try change(title) { $0[keyPath: property] = next }
            }.wupsyControlFrame(width: 100)
                .wssFieldReset(
                    resets, title, identifier + ".reset." + key,
                    isStandard: value == standard[keyPath: property]
                ) {
                    do {
                        try change(title) { $0[keyPath: property] = standard[keyPath: property] }
                    } catch {
                        guard let refused else { throw error }
                        refused(error)
                    }
                }
        }
    }
}
