import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

/// The size sliders of the Widgets page, the only sliders outside the editor: VoiceOver must get
/// the percentage shown beside them, not the position within 60 to 250 percent. These tests read
/// the provided values; nothing here listens to VoiceOver itself.
@MainActor final class WidgetSliderValueTests: XCTestCase {
    private var domain = ""
    private var defaults: UserDefaults!
    private var widgets: DesktopWidgets!

    override func setUp() async throws {
        _ = NSApplication.shared
        enableEnhancedUserInterface()
        domain = testDomain("widget-slider.tests")
        defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        widgets = DesktopWidgets(defaults: defaults)
    }

    override func tearDown() async throws {
        widgets.shutdownForMaintenance()
        defaults.removePersistentDomain(forName: domain)
    }

    private func read(_ object: NSObject, _ key: String) -> Any? {
        object.responds(to: NSSelectorFromString(key))
            ? object.perform(NSSelectorFromString(key))?.takeUnretainedValue() : nil
    }
    private func nodes(_ any: Any, _ depth: Int = 0) -> [NSObject] {
        guard depth < 60, let object = any as? NSObject else { return [] }
        return [object]
            + (read(object, "accessibilityChildren") as? [Any] ?? []).flatMap {
                nodes($0, depth + 1)
            }
    }
    private func slider(_ kind: WidgetKind, _ host: NSView) throws -> NSObject {
        try XCTUnwrap(
            nodes(host).first {
                read($0, "accessibilityRole") as? String == "AXSlider"
                    && read($0, "accessibilityLabel") as? String
                        == WidgetText.sizeAX.format(kind.title)
            })
    }
    private func shown(_ kind: WidgetKind) -> String {
        WidgetValues.percent(widgets.scale(kind) * 100, digits: 0)
    }
    private func show() async throws -> NSView {
        let host = NSHostingView(
            rootView: WidgetStudio(widgets: widgets).frame(width: 900, height: 1600))
        let window = NSWindow(
            contentRect: NSRect(x: 40, y: 40, width: 900, height: 1600), styleMask: .titled,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        return host
    }
    /// The spoken value belongs to the percentage shown as text on the page.
    private func check(
        _ kind: WidgetKind, _ host: NSView, _ stage: String, line: UInt = #line
    ) async throws {
        let word = Localization.bundle.preferredLocalizations.first == "de" ? "Prozent" : "percent"
        let number = shown(kind).filter(\.isNumber)
        var spoken: String?
        var texts: [String] = []
        for _ in 0..<60 {
            spoken = read(try slider(kind, host), "accessibilityValueDescription") as? String
            texts = nodes(host).compactMap { read($0, "accessibilityValue") as? String }
            if spoken == "\(number) \(word)", texts.contains(shown(kind)) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail(
            "\(kind) \(stage): \(spoken ?? "no value") instead of \(number) \(word)", line: line)
    }

    func testEverySizeSliderStatesTheShownPercentage() async throws {
        let host = try await show()
        defer { host.window?.close() }
        XCTAssertEqual(
            nodes(host).filter { read($0, "accessibilityRole") as? String == "AXSlider" }.count,
            WidgetKind.allCases.count)
        for kind in WidgetKind.allCases {
            try await check(kind, host, "start")
            let control = try slider(kind, host)
            // 100 percent is a position of about a fifth.
            XCTAssertEqual(
                (read(control, "accessibilityMinValue") as? NSNumber)?.doubleValue ?? .nan, 0.6,
                accuracy: 0.001)
            XCTAssertEqual(
                (read(control, "accessibilityMaxValue") as? NSNumber)?.doubleValue ?? .nan, 2.5,
                accuracy: 0.001)
            for scale in [0.6, 2.5, 1.015, 1.337, 0.995, 1] {
                widgets.setScale(kind, scale)
                try await check(kind, host, "\(scale)")
            }
            for up in [true, true, true, false, false] {
                let before = widgets.scale(kind)
                _ = control.perform(
                    NSSelectorFromString(
                        up ? "accessibilityPerformIncrement" : "accessibilityPerformDecrement"))
                await Task.yield()
                XCTAssertEqual(widgets.scale(kind) > before, up)
                try await check(kind, host, "step \(up)")
            }
        }
        widgets.resetLayout()
        for kind in WidgetKind.allCases {
            XCTAssertEqual(shown(kind).filter(\.isNumber), "100")
            try await check(kind, host, "layout reset")
        }
    }

    /// Clicking and dragging on the track, as real events.
    func testMouse() async throws {
        let host = try await show()
        defer { host.window?.close() }
        let window = try XCTUnwrap(host.window)
        let kind = WidgetKind.clock
        let frame = try XCTUnwrap(
            (slider(kind, host).value(forKey: "accessibilityFrame") as? NSValue)?.rectValue)
        func send(_ type: NSEvent.EventType, _ part: Double) throws {
            let point = window.convertPoint(
                fromScreen: NSPoint(x: frame.minX + frame.width * part, y: frame.midY))
            window.sendEvent(
                try XCTUnwrap(
                    NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                        clickCount: 1, pressure: 1)))
        }
        try send(.leftMouseDown, 0.21)
        for part in [0.5, 0.8, 0.35] {
            let before = widgets.scale(kind)
            try send(.leftMouseDragged, part)
            try await Task.sleep(for: .milliseconds(30))
            XCTAssertNotEqual(widgets.scale(kind), before)
            try await check(kind, host, "drag \(part)")
        }
        try send(.leftMouseUp, 0.35)
        try await check(kind, host, "released")
    }

    /// Text and spoken value round alike for every size, also at halves such as 101.5.
    func testSpokenNumberIsTheShownOneInBothLanguages() {
        for (identifier, language, word) in [
            ("de_DE", "de", "Prozent"), ("en_US", "en", "percent"),
        ] {
            let locale = Locale(identifier: identifier)
            var wrong: [Double] = []
            for step in 0...3800 {
                let exact = Double(1200 + step) / 2000
                for scale in [exact, exact.nextUp, exact.nextDown, 0.6 + Double(step) * 0.0005] {
                    let shown = WidgetValues.percent(scale * 100, digits: 0, locale: locale)
                    let spoken = WSSValueUnit.percent.spoken(
                        WidgetValues.percentNumber(scale: scale), digits: 0, locale: locale,
                        language: language)
                    if spoken != shown.filter(\.isNumber) + " " + word { wrong.append(scale) }
                }
            }
            XCTAssertEqual(wrong, [])
        }
    }
}
