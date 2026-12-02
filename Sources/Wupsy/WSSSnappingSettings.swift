import Combine
import SwiftUI

enum WSSSnapMode: String, CaseIterable {
    case content, full
    var title: EditorText {
        switch self {
        case .content: return .snappingContent
        case .full: return .snappingFull
        }
    }
}

/// The snapping preferences shared by all editors. Never part of a wallpaper.
@MainActor final class WSSSnappingSettings: ObservableObject {
    static let enabledKey = "editorSnappingEnabled"
    static let modeKey = "editorSnappingMode"
    static let shared = WSSSnappingSettings()

    private let defaults: UserDefaults
    let changes = PassthroughSubject<Void, Never>()
    @Published var enabled: Bool {
        didSet {
            defaults.set(enabled, forKey: Self.enabledKey)
            changes.send()
        }
    }
    @Published var mode: WSSSnapMode {
        didSet {
            defaults.set(mode.rawValue, forKey: Self.modeKey)
            changes.send()
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        mode = defaults.string(forKey: Self.modeKey).flatMap(WSSSnapMode.init) ?? .content
    }

    var help: String {
        (enabled ? EditorText.snappingOnHelp : .snappingOffHelp).format(mode.title.text)
    }
}

/// A split button: the magnet switches snapping, the arrow chooses the bounds.
struct WSSSnappingControl: View {
    @Environment(\.wupsyMetrics) private var metrics
    @ObservedObject var settings: WSSSnappingSettings

    var body: some View {
        HStack(spacing: 1) {
            Toggle(isOn: $settings.enabled) {
                Image(nsImage: WSSMagnetIcon.image(size: metrics.points(14)))
                    .renderingMode(.template)
            }
            .toggleStyle(.button)
            .help(settings.help)
            .accessibilityLabel(EditorText.snapping.text)
            .accessibilityIdentifier("wss.canvas.snapping")
            Menu {
                Picker(EditorText.snappingBounds.text, selection: $settings.mode) {
                    ForEach(WSSSnapMode.allCases, id: \.self) { mode in
                        Text(mode.title.text).tag(mode)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: "chevron.down")
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .help(EditorText.snappingBounds.text)
            .accessibilityLabel(EditorText.snappingBounds.text)
            .accessibilityIdentifier("wss.canvas.snappingMode")
        }
        .fixedSize()
    }
}

/// A horseshoe magnet as a template image; the system symbols offer none.
enum WSSMagnetIcon {
    static func image(size: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let unit = rect.width / 14
            let path = NSBezierPath()
            // Outer and inner arc of the horseshoe, opening upwards.
            path.move(to: NSPoint(x: 2 * unit, y: 9 * unit))
            path.line(to: NSPoint(x: 2 * unit, y: 6 * unit))
            path.appendArc(
                withCenter: NSPoint(x: 7 * unit, y: 6 * unit), radius: 5 * unit,
                startAngle: 180, endAngle: 360)
            path.line(to: NSPoint(x: 12 * unit, y: 9 * unit))
            path.line(to: NSPoint(x: 9 * unit, y: 9 * unit))
            path.line(to: NSPoint(x: 9 * unit, y: 6 * unit))
            path.appendArc(
                withCenter: NSPoint(x: 7 * unit, y: 6 * unit), radius: 2 * unit,
                startAngle: 0, endAngle: 180, clockwise: true)
            path.line(to: NSPoint(x: 5 * unit, y: 9 * unit))
            path.close()
            // The two separated pole pieces.
            path.appendRect(
                NSRect(x: 2 * unit, y: 10.2 * unit, width: 3 * unit, height: 2.8 * unit))
            path.appendRect(
                NSRect(x: 9 * unit, y: 10.2 * unit, width: 3 * unit, height: 2.8 * unit))
            NSColor.black.setFill()
            path.fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
