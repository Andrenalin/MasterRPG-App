// @copyright André Trettin

import Foundation
import Testing

@testable import CharacterRPG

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
        ("1.25-1.35 m", 1.30)
    ])
    func parses(text: String, expected: Double) throws {
        let meters = try #require(CharacterHeight.meters(from: text))
        #expect(abs(meters - expected) < 0.001)
    }

    @Test("A value without a plausible height is ignored", arguments: ["", "tall", "0", "-3", "99999"])
    func rejects(text: String) {
        #expect(CharacterHeight.meters(from: text) == nil)
    }

    @Test("The entry names include the German sheet label")
    func entryNames() {
        #expect(CharacterHeight.entryNames.contains("Height"))
        #expect(CharacterHeight.entryNames.contains("Größe"))
    }
}
