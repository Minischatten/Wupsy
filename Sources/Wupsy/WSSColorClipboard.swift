import AppKit
import SwiftUI

/// A colour in transit between editor colour fields. The components are exactly
/// the stored ones, together with the space they are stored in. Scene colours are
/// opaque: opacity and intensity are separate settings and never travel along.
struct WSSClipboardColor: Codable, Equatable, Sendable {
    enum Space: String, Codable, Sendable {
        case sRGB = "srgb"
        case linearSRGB = "linear-srgb"
    }
    var space: Space
    var red: Double
    var green: Double
    var blue: Double

    init(space: Space, red: Double, green: Double, blue: Double) {
        self.space = space
        self.red = red
        self.green = green
        self.blue = blue
    }
    init(_ color: WSSFogConfiguration.Color) {
        self.init(
            space: .sRGB, red: Double(color.red), green: Double(color.green),
            blue: Double(color.blue))
    }
    init(_ color: WSSTrailColor) {
        self.init(
            space: .linearSRGB, red: Double(color.r), green: Double(color.g),
            blue: Double(color.b))
    }

    var sdrColor: WSSFogConfiguration.Color {
        let value = converted(to: .sRGB)
        return .init(red: Float(value.red), green: Float(value.green), blue: Float(value.blue))
    }
    var linearColor: WSSTrailColor {
        let value = converted(to: .linearSRGB)
        return .init(r: Float(value.red), g: Float(value.green), b: Float(value.blue))
    }

    /// Within one space the components stay untouched. Between the spaces only the
    /// sRGB transfer function applies, in double precision.
    func converted(to target: Space) -> WSSClipboardColor {
        guard target != space else { return self }
        let transfer: (Double) -> Double =
            target == .linearSRGB
            ? { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            : { $0 <= 0.0031308 ? $0 * 12.92 : 1.055 * pow($0, 1 / 2.4) - 0.055 }
        func channel(_ value: Double) -> Double { min(1, max(0, transfer(value))) }
        return .init(space: target, red: channel(red), green: channel(green), blue: channel(blue))
    }

    /// `#RRGGBB` in sRGB, as other applications expect it.
    var hex: String {
        let value = converted(to: .sRGB)
        let bytes = [value.red, value.green, value.blue].map {
            Int((min(1, max(0, $0)) * 255).rounded())
        }
        return String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
    }

    /// Accepts `#RRGGBB`, `RRGGBB` and `#RGB`. Values with alpha are not
    /// supported: scene colour fields have none.
    init?(hex text: String) {
        var digits = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        let marked = digits.first == "#"
        if marked { digits = digits.dropFirst() }
        guard digits.utf8.count == 6 || (marked && digits.utf8.count == 3),
            digits.utf8.allSatisfy({ UInt8($0).isASCIIHexDigit })
        else { return nil }
        let full = digits.utf8.count == 3 ? digits.map { "\($0)\($0)" }.joined() : String(digits)
        guard let number = UInt32(full, radix: 16) else { return nil }
        self.init(
            space: .sRGB, red: Double(number >> 16 & 255) / 255,
            green: Double(number >> 8 & 255) / 255, blue: Double(number & 255) / 255)
    }
}

extension UInt8 {
    fileprivate var isASCIIHexDigit: Bool {
        (48...57).contains(self) || (65...70).contains(self) || (97...102).contains(self)
    }
}

enum WSSColorPasteboard {
    /// The lossless Wupsy format. It is versioned and independent of any scene file.
    static let type = NSPasteboard.PasteboardType("com.wirdschonsoftware.wupsy.color")
    private struct Payload: Codable {
        var version: Int
        var color: WSSClipboardColor
    }

    /// The exact colour for Wupsy fields, and its HEX value as text for other apps.
    static func copy(_ color: WSSClipboardColor, to pasteboard: NSPasteboard) {
        guard let data = try? JSONEncoder().encode(Payload(version: 1, color: color)) else {
            return
        }
        pasteboard.clearContents()
        pasteboard.setData(data, forType: type)
        pasteboard.setString(color.hex, forType: .string)
    }
    static func copyHex(_ color: WSSClipboardColor, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.setString(color.hex, forType: .string)
    }
    static func color(in pasteboard: NSPasteboard) -> WSSClipboardColor? {
        guard let data = pasteboard.data(forType: type), data.count <= 4096,
            let payload = try? JSONDecoder().decode(Payload.self, from: data),
            payload.version == 1,
            [payload.color.red, payload.color.green, payload.color.blue].allSatisfy({
                $0.isFinite && (0...1).contains($0)
            })
        else { return nil }
        return payload.color
    }
    static func hexColor(in pasteboard: NSPasteboard) -> WSSClipboardColor? {
        pasteboard.string(forType: .string).flatMap { WSSClipboardColor(hex: $0) }
    }
}

private struct WSSColorPasteboardKey: EnvironmentKey {
    static var defaultValue: NSPasteboard { .general }
}

extension EnvironmentValues {
    /// Tests inject a private pasteboard here.
    var wssColorPasteboard: NSPasteboard {
        get { self[WSSColorPasteboardKey.self] }
        set { self[WSSColorPasteboardKey.self] = newValue }
    }
}

extension View {
    /// Context menu and tooltip of an editor colour field. `color` is the stored
    /// value; `paste` receives the new colour in the same space and records Undo.
    /// Left clicks reach the field unchanged.
    func wssColorClipboard(
        _ color: WSSClipboardColor, paste: @escaping (WSSClipboardColor) -> Void
    ) -> some View {
        modifier(WSSColorClipboardModifier(color: color, paste: paste))
    }
}

private struct WSSColorClipboardModifier: ViewModifier {
    @Environment(\.wssColorPasteboard) private var pasteboard
    @Environment(\.isEnabled) private var isEnabled
    let color: WSSClipboardColor
    let paste: (WSSClipboardColor) -> Void

    func body(content: Content) -> some View {
        content
            .overlay(
                WSSColorClipboardTarget(
                    color: color, pasteboard: pasteboard, permitsPaste: isEnabled, paste: paste)
            )
            .help(EditorText.colorClipboardHelp.text)
    }
}

private struct WSSColorClipboardTarget: NSViewRepresentable {
    let color: WSSClipboardColor
    let pasteboard: NSPasteboard
    let permitsPaste: Bool
    let paste: (WSSClipboardColor) -> Void

    func makeNSView(context: Context) -> WSSColorClipboardView { WSSColorClipboardView() }

    func updateNSView(_ view: WSSColorClipboardView, context: Context) {
        view.color = color
        view.pasteboard = pasteboard
        view.permitsPaste = permitsPaste
        view.paste = paste
        view.toolTip = EditorText.colorClipboardHelp.text
    }
}

/// Lies over a colour field and takes only context clicks.
final class WSSColorClipboardView: NSView {
    var color = WSSClipboardColor(space: .sRGB, red: 0, green: 0, blue: 0)
    var pasteboard = NSPasteboard.general
    var permitsPaste = false
    var paste: ((WSSClipboardColor) -> Void)?

    static func isContextClick(_ event: NSEvent) -> Bool {
        switch event.type {
        case .rightMouseDown, .rightMouseUp: return true
        case .leftMouseDown: return event.modifierFlags.contains(.control)
        default: return false
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let event = NSApp.currentEvent, Self.isContextClick(event),
            super.hitTest(point) != nil
        else { return nil }
        return self
    }

    override func menu(for event: NSEvent) -> NSMenu? { contextMenu() }

    override func mouseDown(with event: NSEvent) {
        guard Self.isContextClick(event) else { return super.mouseDown(with: event) }
        NSMenu.popUpContextMenu(contextMenu(), with: event, for: self)
    }

    /// Built on every click, so the paste items follow the current clipboard.
    func contextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: EditorText, _ action: Selector, enabled: Bool) {
            let item = NSMenuItem(title: title.text, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = enabled
            menu.addItem(item)
        }
        add(.copyColor, #selector(copyColor), enabled: true)
        add(
            .pasteColor, #selector(pasteColor),
            enabled: permitsPaste && WSSColorPasteboard.color(in: pasteboard) != nil)
        menu.addItem(.separator())
        add(.copyHexValue, #selector(copyHexValue), enabled: true)
        add(
            .pasteHexValue, #selector(pasteHexValue),
            enabled: permitsPaste && WSSColorPasteboard.hexColor(in: pasteboard) != nil)
        return menu
    }

    @objc private func copyColor() { WSSColorPasteboard.copy(color, to: pasteboard) }
    @objc private func copyHexValue() { WSSColorPasteboard.copyHex(color, to: pasteboard) }
    @objc private func pasteColor() { apply(WSSColorPasteboard.color(in: pasteboard)) }
    @objc private func pasteHexValue() { apply(WSSColorPasteboard.hexColor(in: pasteboard)) }

    private func apply(_ source: WSSClipboardColor?) {
        guard permitsPaste, let source else { return }
        let value = source.converted(to: color.space)
        guard value != color else { return }
        // A well that is still bound to the colour panel could report the new
        // value back through the system's colour conversion.
        if let root = window?.contentView { deactivateColorWells(in: root) }
        paste?(value)
    }

    private func deactivateColorWells(in view: NSView) {
        if let well = view as? NSColorWell, well.isActive,
            well.convert(well.bounds, to: nil).intersects(convert(bounds, to: nil))
        {
            well.deactivate()
        }
        for subview in view.subviews { deactivateColorWells(in: subview) }
    }
}
