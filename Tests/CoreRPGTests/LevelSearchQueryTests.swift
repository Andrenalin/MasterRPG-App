// @copyright André Trettin

import Foundation
import Testing

@testable import CoreRPG

/// The global level search: reading "level 4 adventures" from a spoken or typed search, the
/// adventure level from tags and text, and how close a Character's level is.
@Suite("Level search query")
struct LevelSearchQueryTests {

    // MARK: - Parsing

    @Test("Spoken requests become a level, a kind and no leftover text", arguments: [
        ("Give me level 4 adventures", 4, LevelSearchKind?.some(.adventure)),
        ("Any monster for level 9 characters", 9, .some(.monster)),
        ("level 4 adventures", 4, .some(.adventure)),
        ("4th level adventures", 4, .some(.adventure)),
        ("monsters lvl12", 12, .some(.monster)),
        ("CR 5", 5, .some(.monster)),
        ("challenge rating 3", 3, .some(.monster)),
        ("Level four", 4, nil),
        ("Abenteuer für Stufe 3", 3, .some(.adventure)),
        ("Gib mir Monster für Stufe 9 Helden", 9, .some(.monster)),
        ("Zeige Gegner mit HG 7", 7, .some(.monster)),
        ("level 5 adventures and monsters", 5, nil)
    ])
    func parsesSpokenRequests(text: String, level: Int, kind: LevelSearchKind?) throws {
        let query = try #require(LevelSearchQuery(parsing: text))
        #expect(query.filter.level == level)
        #expect(query.filter.kind == kind)
        #expect(query.text.isEmpty, "'\(query.text)' was left over")
    }

    @Test("Words that are no filler stay as the text")
    func keepsTheRemainingWords() throws {
        let query = try #require(LevelSearchQuery(parsing: "Red Dragon level 9"))
        #expect(query.filter == LevelSearchFilter(level: 9))
        #expect(query.text == "Red Dragon")
    }

    @Test("Text without a level is no level search", arguments: [
        "Goblin cave", "level", "level 0", "level 31", "the 2nd floor", "elf level", "Dragon 5"
    ])
    func rejectsTextWithoutALevel(text: String) {
        #expect(LevelSearchQuery(parsing: text) == nil)
    }

    // MARK: - Matching

    @Test("A Character matches within one level, closer is better")
    func levelTolerance() {
        let filter = LevelSearchFilter(level: 9, kind: .monster)
        #expect(filter.levelDistance(to: 9) == 0)
        #expect(filter.levelDistance(to: 8) == 1)
        #expect(filter.levelDistance(to: 10) == 1)
        #expect(filter.levelDistance(to: 7) == nil)
        #expect(filter.levelDistance(to: 11) == nil)
    }

    @Test("An adventure matches when its levels hold the searched level")
    func adventureRange() {
        let filter = LevelSearchFilter(level: 4)
        #expect(filter.matchesAdventure(levels: 1...4))
        #expect(filter.matchesAdventure(levels: 4...4))
        #expect(!filter.matchesAdventure(levels: 5...8))
        #expect(filter.includes(.adventure) && filter.includes(.monster))
        #expect(!LevelSearchFilter(level: 4, kind: .monster).includes(.adventure))
    }

    // MARK: - Adventure levels

    @Test("Adventure levels come from the level tags and from the text")
    func adventureLevels() {
        func levels(_ tags: [String], name: String = "", description: String = "") -> [ClosedRange<Int>] {
            AdventurePartyFacts.adventureLevelRanges(tags: tags, name: name, description: description)
        }
        #expect(levels(["Dungeon", "1-4", "4 PC"]) == [1...4])
        #expect(levels(["Level 6"]) == [6...6])
        #expect(levels(["Stufe 3-5"]) == [3...5])
        #expect(levels(["Ghosts"], name: "Crypt", description: "An adventure for level 3 characters.") == [3...3])
        #expect(levels(["1-4"], name: "Tower", description: "An adventure for level 6 characters.") == [1...4, 6...6])
        #expect(levels(["4 PC"], name: "Tower", description: "The 2nd level of the tower").isEmpty)
        // CODE_AUDIT_31 §5.46: a character noun later in the sentence is no context.
        #expect(levels([], name: "Tower", description: "The 2nd level of the tower holds the party").isEmpty)
        #expect(levels([], name: "Tower", description: "A 2nd-level party") == [2...2])
    }
}
