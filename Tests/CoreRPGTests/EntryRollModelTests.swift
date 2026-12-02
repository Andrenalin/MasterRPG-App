// @copyright André Trettin

import Foundation
import Testing
@testable import CoreRPG

@MainActor
@Suite("Entry roll model")
struct EntryRollModelTests {
    private let key = EntryRollKey(itemId: UUID(), entryId: UUID())

    @Test("A roll outside a battle has no round")
    func rollWithoutBattle() {
        let sut = EntryRollModel()

        sut.record(resultText: "17", for: key)

        #expect(sut.record(for: key) == EntryRollRecord(round: nil, resultText: "17"))
    }

    @Test("A roll takes the battle round it was made in, the surprise round included")
    func rollInBattle() {
        let sut = EntryRollModel()

        sut.battleRound = 0
        sut.record(resultText: "5", for: key)
        #expect(sut.record(for: key)?.round == 0)

        sut.battleRound = 3
        sut.record(resultText: "17", for: key)
        #expect(sut.record(for: key) == EntryRollRecord(round: 3, resultText: "17"))
    }

    @Test("A later round does not change an earlier roll")
    func roundChangeKeepsRecord() {
        let sut = EntryRollModel()
        sut.battleRound = 2
        sut.record(resultText: "9", for: key)

        sut.battleRound = 4

        #expect(sut.record(for: key)?.round == 2)
    }

    @Test("A re-roll replaces the last roll and the round")
    func rerollReplaces() {
        let sut = EntryRollModel()
        sut.battleRound = 1
        sut.record(resultText: "3", for: key)
        sut.battleRound = 2

        sut.record(resultText: "12", for: key)

        #expect(sut.record(for: key) == EntryRollRecord(round: 2, resultText: "12"))
        #expect(sut.records.count == 1)
    }

    @Test("Entries are kept apart, also two entries of one item")
    func entriesAreIndependent() {
        let sut = EntryRollModel()
        let sibling = EntryRollKey(itemId: key.itemId, entryId: UUID())

        sut.record(resultText: "1", for: key)
        sut.record(resultText: "2", for: sibling)

        #expect(sut.record(for: key)?.resultText == "1")
        #expect(sut.record(for: sibling)?.resultText == "2")
    }

    @Test("Reset forgets the rolls and the round")
    func resetClears() {
        let sut = EntryRollModel()
        sut.battleRound = 2
        sut.record(resultText: "1", for: key)

        sut.reset()

        #expect(sut.records.isEmpty)
        #expect(sut.battleRound == nil)
    }

    @Test("Only a value roll with an entry id has a key")
    func keyFromResultCategory() {
        let itemId = UUID()
        let entryId = UUID()

        #expect(EntryRollKey(resultCategory: ResultCategory(id: itemId, childId: entryId, module: .value)) == EntryRollKey(itemId: itemId, entryId: entryId))
        #expect(EntryRollKey(resultCategory: ResultCategory(id: itemId, module: .value)) == nil)
        #expect(EntryRollKey(resultCategory: ResultCategory(id: itemId, childId: entryId, module: .dice)) == nil)
        #expect(EntryRollKey(resultCategory: nil) == nil)
    }
}
