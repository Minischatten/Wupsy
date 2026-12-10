import SwiftUI

/// Numbers and buttons for changing a whole path, as one closed inspector group.
struct WSSPathTransformControls: View {
    @ObservedObject var document: WSSEditorDocument
    let layer: WSSLayerID
    let subject: String
    let perform: (() throws -> Void) -> Void

    var body: some View {
        WSSInputDisclosureGroup(title: WSSPathTransformText.text("title"), fullWidthHeader: true) {
            VStack(alignment: .leading, spacing: 8) {
                help("help")
                field("angle", \.angle, -360...360)
                HStack {
                    button("rotate") { .rotate(degrees: Double($0.angle)) }
                    button("rotateLeft") { _ in .rotate(degrees: 90) }
                    button("rotateRight") { _ in .rotate(degrees: -90) }
                }
                HStack {
                    button("mirrorHorizontal") { _ in .mirrorHorizontally }
                    button("mirrorVertical") { _ in .mirrorVertically }
                }
                Divider()
                field("size", \.size, 1...1000)
                button("scale") {
                    .scale(x: Double($0.size) / 100, y: Double($0.size) / 100)
                }
                field("width", \.width, 1...1000)
                field("height", \.height, 1...1000)
                button("stretch") {
                    .scale(x: Double($0.width) / 100, y: Double($0.height) / 100)
                }
                Divider()
                field("moveX", \.moveX, -8192...8192)
                field("moveY", \.moveY, -8192...8192)
                button("move") { .move(x: Double($0.moveX), y: Double($0.moveY)) }
            }.wupsyPadding(.top, 6)
        }
        .disabled(!document.canTransformPath(layer))
        .accessibilityIdentifier("wss.\(subject).transformPath")
    }

    private func help(_ key: String) -> some View {
        Text(WSSPathTransformText.text(key)).wupsyFont(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func field(
        _ key: String, _ property: WritableKeyPath<WSSPathTransformInput, Float>,
        _ range: ClosedRange<Float>
    ) -> some View {
        let title = WSSPathTransformText.text(key)
        return HStack {
            Text(title).wupsyFont(.caption)
            Spacer()
            WSSParameterTextField(
                value: document.pathTransformInput[keyPath: property], range: range, title: title,
                maximumFractionDigits: 2
            ) {
                document.pathTransformInput[keyPath: property] = $0
            }.wupsyControlFrame(width: 85)
        }
    }

    private func button(
        _ key: String, _ change: @escaping (WSSPathTransformInput) -> WSSPathTransform
    ) -> some View {
        Button(WSSPathTransformText.text(key)) {
            perform {
                // A number still being typed counts.
                guard document.finishEditing() else { return }
                document.showingRefusal(Localization.string(key: "editor.path.notChanged")) {
                    try document.transformPath(change(document.pathTransformInput), layer: layer)
                }
            }
        }
        .accessibilityIdentifier("wss.\(subject).transform.\(key)")
    }
}
