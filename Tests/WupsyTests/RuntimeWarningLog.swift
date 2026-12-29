import OSLog
import SwiftUI
import XCTest

@testable import Wupsy

/// SwiftUI and AppKit layout warnings this process logs from the moment this is created.
/// Marks in the log itself separate them from the warnings of earlier tests: the store of a
/// process also returns entries from before the requested position.
struct RuntimeWarningLog {
    private static let logger = Logger(subsystem: "WupsyTests", category: "RuntimeWarningLog")
    private static let patterns = [
        "Publishing changes from within view updates", "AttributeGraph: cycle",
        "Unable to simultaneously satisfy", "onChange(of:", "invalid view geometry",
        "Modifying state during view update",
    ]
    struct MissingMark: Error {}

    private let first = Self.mark()

    private static func mark() -> String {
        let mark = "Runtime warning mark " + UUID().uuidString
        logger.notice("\(mark, privacy: .public)")
        return mark
    }

    /// Fails instead of returning an empty list when the log is incomplete.
    func warnings() throws -> [String] {
        let last = Self.mark()
        let messages = try OSLogStore(scope: .currentProcessIdentifier).getEntries().compactMap {
            ($0 as? OSLogEntryLog)?.composedMessage
        }
        guard let start = messages.lastIndex(of: first), let end = messages.lastIndex(of: last),
            start < end
        else { throw MissingMark() }
        return messages[start..<end].filter { message in
            Self.patterns.contains { message.contains($0) }
        }
    }
}

@MainActor final class RuntimeWarningLogTests: XCTestCase {
    private final class Model: ObservableObject {
        @Published var value = 0
        var publishes = false
    }
    private struct Publishing: View {
        @ObservedObject var model: Model
        var body: some View {
            // The mistake the log has to find.
            if model.publishes {
                model.publishes = false
                model.value += 1
            }
            return Text(verbatim: "\(model.value)")
        }
    }

    /// Makes SwiftUI log its own warning.
    private func publishDuringAnUpdate() {
        let model = Model()
        let host = NSHostingView(rootView: Publishing(model: model))
        host.frame = NSRect(x: 0, y: 0, width: 100, height: 100)
        host.layoutSubtreeIfNeeded()
        model.publishes = true
        model.value += 1
        host.layoutSubtreeIfNeeded()
        XCTAssertFalse(model.publishes)
    }

    func testOnlyWarningsSinceTheStartAreReported() throws {
        let outer = RuntimeWarningLog()
        XCTAssertEqual(try outer.warnings(), [])
        publishDuringAnUpdate()
        let earlier = try outer.warnings()
        XCTAssertFalse(earlier.isEmpty)
        XCTAssertTrue(
            earlier.allSatisfy { $0.contains("Publishing changes from within view updates") })

        // A log started right after it does not see the older warning.
        let inner = RuntimeWarningLog()
        XCTAssertEqual(try inner.warnings(), [])
        // A new one is found by both, also when asked repeatedly.
        publishDuringAnUpdate()
        let new = try inner.warnings()
        XCTAssertFalse(new.isEmpty)
        XCTAssertEqual(try inner.warnings(), new)
        XCTAssertEqual(try outer.warnings(), earlier + new)
        XCTAssertEqual(try RuntimeWarningLog().warnings(), [])
    }
}
