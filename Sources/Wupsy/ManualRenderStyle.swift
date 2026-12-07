import CoreGraphics
import Foundation

/// Design values of the manual's reading view in points at interface size 100 %.
///
/// The view multiplies every value once with the scale of `WupsyMetrics`; nothing here
/// knows about SwiftUI, so spacing and widths can be tested without a window.
enum ManualRenderStyle {
    static let bodySize: CGFloat = 14
    static let codeScale: CGFloat = 0.92
    static let lineSpacing: CGFloat = 3.5
    static let readingWidth: CGFloat = 700
    static let pageInset: CGFloat = 28
    static let pageTop: CGFloat = 26
    static let minimumContentWidth: CGFloat = 160
    static let tableCellInsetX: CGFloat = 10
    static let tableCellInsetY: CGFloat = 7
    static let tableMinimumColumn: CGFloat = 84
    static let tableLine: CGFloat = 1
    static let listMarkerGap: CGFloat = 8
    static let listIndent: CGFloat = 4
    static let quoteBar: CGFloat = 3
    static let quoteInset: CGFloat = 14

    static func headingSize(level: Int) -> CGFloat {
        switch level {
        case 1: return 28
        case 2: return 21
        case 3: return 17
        default: return 14.5
        }
    }

    /// Width of the text column for a window that offers `available` points.
    static func contentWidth(available: CGFloat, scale: CGFloat) -> CGFloat {
        let wanted = readingWidth * scale
        let room = available - 2 * pageInset * scale
        return max(min(wanted, room), min(minimumContentWidth * scale, max(available, 0)))
    }

    /// Space above a block, depending on what precedes it.
    static func gap(before block: ManualBlock, after previous: ManualBlock?) -> CGFloat {
        guard let previous else { return 0 }
        switch block {
        case .heading(let level, _, _):
            switch level {
            case 1: return 28
            case 2: return 34
            case 3: return 24
            default: return 18
            }
        case .table, .quote:
            return gapAfterHeading(previous, normal: 18)
        case .paragraph, .list:
            return gapAfterHeading(previous, normal: 12)
        }
    }

    private static func gapAfterHeading(_ previous: ManualBlock, normal: CGFloat) -> CGFloat {
        guard case .heading(let level, _, _) = previous else { return normal }
        return level <= 2 ? 14 : 10
    }

    /// Space between two list items; items with several blocks get more air.
    static func itemGap(_ items: [ManualListItem]) -> CGFloat {
        items.contains { $0.blocks.count > 1 } ? 10 : 6
    }

    /// Width of the marker column of a list, so numbers of several digits stay aligned.
    static func markerWidth(ordered: Bool, start: Int, count: Int) -> CGFloat {
        guard ordered else { return 14 }
        let digits = String(max(start + count - 1, 1)).count
        return CGFloat(9 * digits + 10)
    }

    static func bulletMarker(depth: Int) -> String {
        ["•", "◦", "▪"][depth % 3]
    }
}
