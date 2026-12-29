import XCTest

@testable import Wupsy

final class WSSEditorAddMenuTests: XCTestCase {
    func testStandaloneLayersAreAlphabeticalInGermanAndEnglish() {
        XCTAssertEqual(
            WSSAddMenuLayer.sorted(language: "de").map { $0.localizedTitle(language: "de") },
            [
                "Blasen", "Gewitter", "Maustrail", "Musiknoten", "Nebel", "Partikel", "Regen",
                "Schleim",
                "Schleimpfütze", "Schrift", "Sternenfeld",
            ])
        XCTAssertEqual(
            WSSAddMenuLayer.sorted(language: "en").map { $0.localizedTitle(language: "en") },
            [
                "Bubbles", "Cursor Trail", "Fog", "Music Notes", "Particles", "Rain", "Slime",
                "Slime Puddle",
                "Starfield", "Storm", "Text",
            ])
    }

    func testImageEffectsAreAlphabeticalInGermanAndEnglish() {
        XCTAssertEqual(
            WSSAddableEffect.sortedForMenu(language: "de").map {
                $0.localizedTitle(language: "de")
            },
            ["Strömung", "Wellen", "Wolken"])
        XCTAssertEqual(
            WSSAddableEffect.sortedForMenu(language: "en").map {
                $0.localizedTitle(language: "en")
            },
            ["Clouds", "Flow", "Ripple"])
    }

    func testEveryEntryKeepsItsOwnAddition() {
        let expected: [WSSAddMenuLayer: WSSLayerAddition?] = [
            .trail: .trail, .starfield: .starfield, .musicNotes: .musicNotes, .slime: .slime,
            .slimePuddle: .slimePuddle, .fog: nil, .bubbles: .bubbles, .storm: .storm,
            .rain: .rain, .particles: .particles, .text: .text,
        ]
        XCTAssertEqual(expected.count, WSSAddMenuLayer.allCases.count)
        for entry in WSSAddMenuLayer.allCases {
            XCTAssertEqual(expected[entry], .some(entry.addition), "\(entry)")
        }
    }
}
