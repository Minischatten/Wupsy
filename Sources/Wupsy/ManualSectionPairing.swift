import Foundation

/// Pairs the sections of the German and the English version of one chapter, so a language
/// switch can stay at the matching section.
///
/// Sections are paired by position. A pair counts as verified only when both sides also agree
/// on language-independent facts: heading level, block structure, the chapters they link to,
/// and which sections of their own guide their internal links lead to. An equal number of
/// headings alone proves nothing; sections that differ are listed in `mismatches` and are
/// not paired.
struct ManualSectionPairing: Sendable {
    private(set) var pairs: [(german: String, english: String)] = []
    private(set) var mismatches: [String] = []

    init(german: ManualDocument, english: ManualDocument) {
        guard german.sections.count == english.sections.count else {
            mismatches.append(
                "\(german.sections.count) sections against \(english.sections.count)")
            return
        }
        for (index, (left, right)) in zip(german.sections, english.sections).enumerated() {
            let a = Self.fingerprint(index, in: german)
            let b = Self.fingerprint(index, in: english)
            if a == b {
                pairs.append((left.id, right.id))
            } else {
                mismatches.append("section \(index + 1) \"\(left.title)\" / \"\(right.title)\"")
            }
        }
    }

    func counterpart(of anchor: String, from language: ManualLanguage) -> String? {
        pairs.first { (language == .de ? $0.german : $0.english) == anchor }
            .map { language == .de ? $0.english : $0.german }
    }

    /// Only the section's own blocks count; nested sections are verified on their own.
    private static func fingerprint(_ index: Int, in document: ManualDocument) -> [Int] {
        let section = document.sections[index]
        var numbers = [section.level]
        let end =
            index + 1 < document.sections.count
            ? document.sections[index + 1].blocks.lowerBound : document.blocks.count
        let slice = Array(document.blocks[section.blocks.lowerBound..<end])
        var targets: [Int] = []
        numbers += slice.flatMap(\.structure)
        for link in slice.flatMap(\.links) {
            switch link.target {
            case .sameDocument(let anchor):
                targets.append(1000 + (document.sections.firstIndex { $0.id == anchor } ?? -1))
            case .chapter(let id, _, _):
                targets.append(2000 + stableNumber(id))
            case .otherLanguage: targets.append(3000)
            case .technical(let path): targets.append(4000 + stableNumber(path))
            case .external: targets.append(5000)
            case .invalid: targets.append(6000)
            }
        }
        return numbers + [-1] + targets
    }

    private static func stableNumber(_ text: String) -> Int {
        text.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) % 900 }
    }
}
