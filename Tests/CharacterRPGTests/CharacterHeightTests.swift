// @copyright André Trettin

import Foundation
import Testing

@testable import CoreRPG

@Suite("Character height")
struct CharacterHeightTests {
    @Test("A sheet value is read as meters", arguments: [
        ("1.75", 1.75),
        ("1,75", 1.75),
        ("1.75 m", 1.75),
        ("1.75m", 1.75),
        ("175", 1.75),
        ("175 cm", 1.75),
        ("1750 mm", 1.75),
        ("5'10\"", 1.7780),
        ("5 ft 10 in", 1.7780),
        ("125-135 cm", 1.30),
        ("125 – 135 cm", 1.30),
        ("125 to 135 cm", 1.30),
        ("125 bis 135", 1.30),
        ("1.25-1.35 m", 1.30),
        ("1m80", 1.80),
        ("1 m 80 cm", 1.80),
        ("6 Fuß", 1.8288),
        ("5 Fuss 10 Zoll", 1.7780)
    ])
    func parses(text: String, expected: Double) throws {
        let meters = try #require(CharacterHeight.meters(from: text))
        #expect(abs(meters - expected) < 0.001)
    }

    @Test("A range keeps both ends, smaller first", arguments: [
        ("155-210", 1.55, 2.10),
        ("155 - 210 cm", 1.55, 2.10),
        ("210-155", 1.55, 2.10),
        ("1.5 to 2.1 m", 1.5, 2.1),
        ("125 bis 135", 1.25, 1.35),
        ("1,25–1,35 m", 1.25, 1.35),
        ("1.75 m", 1.75, 1.75),
        ("175", 1.75, 1.75),
        ("5'10\"", 1.7780, 1.7780),
        ("4'7\"-6'11\"", 1.397, 2.1082),
        ("5’10” – 6’2”", 1.7780, 1.8796),
        ("6-7 ft", 1.8288, 2.1336),
        ("5-foot-10", 1.7780, 1.7780),
        ("70 in", 1.7780, 1.7780)
    ])
    func ranges(text: String, low: Double, high: Double) throws {
        let range = try #require(CharacterHeight.range(from: text))
        #expect(abs(range.lowerBound - low) < 0.001)
        #expect(abs(range.upperBound - high) < 0.001)
    }

    @Test("A range with an implausible end is ignored", arguments: ["155-99999", "0-210", "tall-short"])
    func rejectsRanges(text: String) {
        #expect(CharacterHeight.range(from: text) == nil)
    }

    @Test("A value without a plausible height is ignored", arguments: ["", "tall", "0", "-3", "99999"])
    func rejects(text: String) {
        #expect(CharacterHeight.meters(from: text) == nil)
    }

    @Test("Typed text is stored in centimeters", arguments: [
        ("175", BodyHeightUnit.metric, "175"),
        ("1,75 m", .metric, "175"),
        ("155 - 200", .metric, "155-200"),
        ("5'10\"", .metric, "178"),
        ("Large", .metric, "210-400"),
        ("", .metric, "140-210"),
        ("5'10", .imperial, "178"),
        ("5 10", .imperial, "178"),
        ("6", .imperial, "183"),
        ("70", .imperial, "178"),
        ("5-6", .imperial, "152-183"),
        ("175 cm", .imperial, "175"),
        ("Huge", .imperial, "400-800")
    ])
    func stores(typed: String, unit: BodyHeightUnit, expected: String) {
        #expect(BodyHeight.stored(typed: typed, unit: unit) == expected)
    }

    @Test("Text that says no height is not stored", arguments: ["tall", "x"])
    func storesNothing(typed: String) {
        #expect(BodyHeight.stored(typed: typed, unit: .metric) == nil)
        #expect(BodyHeight.stored(typed: typed, unit: .imperial) == nil)
    }

    @Test("Centimeters are shown in the chosen unit")
    func shows() {
        #expect(BodyHeight.text("140-210", unit: .metric) == "140-210")
        #expect(BodyHeight.text("140-210", unit: .imperial) == "4'7\"-6'11\"")
        #expect(BodyHeight.text("178", unit: .imperial) == "5'10\"")
    }

    @Test("The unit of the region is the first choice")
    func regionUnit() {
        #expect(BodyHeightUnit(locale: Locale(identifier: "de_DE")) == .metric)
        #expect(BodyHeightUnit(locale: Locale(identifier: "en_US")) == .imperial)
    }

    @Test("The size of each category is found again from its range, and a single height belongs to one")
    func sizes() {
        for size in CreatureSize.allCases {
            #expect(CreatureSize(containing: size.centimeters) == size)
        }
        #expect(CreatureSize(containing: 175...175) == .normal)
        #expect(BodyHeight.standard == "140-210")
    }
}
