import Foundation

/// The table of contents of one chapter and the mapping between scroll position and section.
/// Pure functions on the parsed document, so they can be tested without a window.
enum ManualOutline {
    struct Item: Identifiable, Equatable {
        /// The heading's anchor.
        let id: String
        let level: Int
        let title: String
        /// Index of the heading block, the scroll target.
        let block: Int
    }

    /// Headings of level 1 to 3: the chapter title, its sections and their subsections.
    static func items(of document: ManualDocument) -> [Item] {
        document.sections.filter { $0.level <= 3 }.map {
            Item(id: $0.id, level: $0.level, title: $0.title, block: $0.blocks.lowerBound)
        }
    }

    /// The outline entry that covers the block at the top of the reading area.
    static func activeItem(in document: ManualDocument, block: Int) -> String? {
        let items = items(of: document)
        return items.last { $0.block <= block }?.id ?? items.first?.id
    }

    /// The nearest section of any level that starts at or before the block. Used to find the
    /// same place again after a language switch.
    static func section(containing block: Int, in document: ManualDocument) -> ManualSection? {
        document.sections.last { $0.blocks.lowerBound <= block }
    }
}
