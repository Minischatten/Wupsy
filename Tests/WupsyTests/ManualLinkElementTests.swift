import AppKit
import SwiftUI
import XCTest

@testable import Wupsy

/// The elements that make links usable with the keyboard and VoiceOver.
@MainActor final class ManualLinkElementTests: XCTestCase {
    private func link(_ anchor: String) -> ManualLink {
        ManualLink(destination: "#" + anchor, target: .sameDocument(anchor: anchor))
    }

    func testALinkWithSeveralFormatsIsOneItem() {
        let spans = [
            ManualSpan(text: "Über "),
            ManualSpan(text: "fett", bold: true, link: link("a")),
            ManualSpan(text: " und mehr", link: link("a")),
            ManualSpan(text: " "),
            ManualSpan(text: "zwei", link: link("a")),
            ManualSpan(text: "drei", link: link("b")),
            ManualSpan(
                text: "tot", link: ManualLink(destination: "x", target: .external(url: "x"))),
        ]
        let items = ManualLinkItem.items(in: spans)
        XCTAssertEqual(items.map(\.text), ["fett und mehr", "zwei", "drei"])
        let text = spans.map(\.text).joined() as NSString
        XCTAssertEqual(items.map { text.substring(with: $0.range) }, items.map(\.text))
    }

    /// The highlight has to be where the link is. The reference are the pixels: only links are
    /// drawn in the link color, so all of that color is inside the rectangles, and it reaches
    /// both ends of each of them.
    func testLinkRectanglesMatchTheDrawnLinks() throws {
        _ = NSApplication.shared
        let library = try ManualLibrary(source: XCTUnwrap(ManualSource.bundled))
        var compared = 0
        for language in ManualLanguage.allCases {
            let document = try library.document(chapter: "general", language: language)
            let paragraphs = document.blocks.compactMap { block -> [ManualSpan]? in
                guard case .paragraph(let spans) = block, !ManualLinkItem.items(in: spans).isEmpty
                else { return nil }
                return spans
            }
            XCTAssertGreaterThan(paragraphs.count, 4)
            for width in [CGFloat(700), 431, 287] {
                for spans in paragraphs {
                    compared += try compare(spans, width: width)
                }
            }
        }
        XCTAssertGreaterThan(compared, 150)
    }

    private func compare(_ spans: [ManualSpan], width: CGFloat) throws -> Int {
        let size = ManualRenderStyle.bodySize
        let hosting = NSHostingView(
            rootView: ManualRichText(spans: spans, size: size)
                .frame(width: width, alignment: .topLeading)
                .background(Color.black).environment(\.colorScheme, .dark))
        hosting.appearance = NSAppearance(named: .darkAqua)
        hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
        hosting.layoutSubtreeIfNeeded()
        let image = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: image)
        let scale = CGFloat(image.pixelsWide) / hosting.bounds.width
        // The link color is clearly more blue than green; text and background are gray.
        var drawn: [CGPoint] = []
        for y in 0..<image.pixelsHigh {
            for x in 0..<image.pixelsWide {
                guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                    color.blueComponent > 0.35,
                    color.blueComponent - color.greenComponent > 0.1
                else { continue }
                drawn.append(CGPoint(x: CGFloat(x) / scale, y: CGFloat(y) / scale))
            }
        }
        let items = ManualLinkItem.items(in: spans)
        // The view is as wide as its text, not as wide as the space for it.
        let textWidth = NSHostingController(rootView: ManualRichText(spans: spans, size: size))
            .sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).width
        let rects = ManualLinkGeometry.rects(
            of: items, in: spans, size: size, weight: .regular,
            lineSpacing: ManualRenderStyle.lineSpacing, alignment: .left, width: textWidth
        ).flatMap { $0 }
        let text = spans.map(\.text).joined().prefix(40)
        XCTAssertFalse(drawn.isEmpty, "\(text)")
        let outside = drawn.filter { point in
            !rects.contains { $0.insetBy(dx: -2, dy: -2).contains(point) }
        }
        XCTAssertEqual(outside.count, 0, "\(width) \(text) \(outside.first ?? .zero)")
        for rect in rects {
            let inside = drawn.filter { rect.insetBy(dx: -2, dy: -2).contains($0) }.map(\.x)
            XCTAssertEqual(inside.min() ?? -99, rect.minX, accuracy: 3, "\(width) \(text)")
            XCTAssertEqual(inside.max() ?? -99, rect.maxX, accuracy: 3, "\(width) \(text)")
        }
        return rects.count
    }

    /// The link elements lie above the text but leave the mouse to it, so clicking a link and
    /// selecting text work as without them.
    func testTheMouseStillReachesTheText() throws {
        _ = NSApplication.shared
        let target = ManualLinkTarget.external(url: "https://example.org/")
        let spans = [
            ManualSpan(text: "Before "),
            ManualSpan(
                text: "the link",
                link: ManualLink(destination: "https://example.org/", target: target)),
            ManualSpan(text: " after"),
        ]
        let hosting = NSHostingView(
            rootView: ManualRichText(spans: spans, size: 14)
                .frame(width: 300, height: 40, alignment: .topLeading))
        hosting.frame = NSRect(x: 0, y: 0, width: 300, height: 40)
        let window = NSWindow(
            contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        let rect = try XCTUnwrap(
            ManualLinkGeometry.rects(
                of: ManualLinkItem.items(in: spans), in: spans, size: 14, weight: .regular,
                lineSpacing: ManualRenderStyle.lineSpacing, alignment: .left, width: 300)[0].first)
        // Hosting views are flipped, their superview is not.
        func view(at x: CGFloat) -> NSView? {
            hosting.hitTest(NSPoint(x: x, y: hosting.isFlipped ? 40 - rect.midY : rect.midY))
        }
        let text = try XCTUnwrap(view(at: 5))
        XCTAssertFalse(text === hosting, "the selectable text has a view of its own")
        for x in [rect.minX + 1, rect.midX, rect.maxX - 1] {
            XCTAssertTrue(view(at: x) === text, "\(x)")
        }
    }

    func testAssistanceFollowsBothSettings() {
        var voiceOver = false
        var keyboard = false
        let assistance = ManualAssistance(
            voiceOver: { voiceOver }, keyboardNavigation: { keyboard })
        var changes = 0
        let watching = assistance.objectWillChange.sink { changes += 1 }
        assistance.refresh()
        XCTAssertFalse(assistance.needsWholeChapter)
        XCTAssertEqual(changes, 0, "nothing is published without a change")
        voiceOver = true
        assistance.refresh()
        XCTAssertTrue(assistance.needsWholeChapter)
        keyboard = true
        voiceOver = false
        assistance.refresh()
        XCTAssertTrue(assistance.needsWholeChapter)
        keyboard = false
        assistance.refresh()
        XCTAssertFalse(assistance.needsWholeChapter)
        XCTAssertEqual(changes, 4)
        watching.cancel()
    }
}
