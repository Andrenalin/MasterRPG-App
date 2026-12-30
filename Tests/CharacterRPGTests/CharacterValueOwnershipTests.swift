// @copyright André Trettin

import Foundation
import Testing

@testable import CoreRPG
@testable import CharacterRPG

/// A Character's values stay its own: no other Character reads them, however the link would
/// come about.
@MainActor
struct CharacterValueOwnershipTests {
    private typealias Fixture = CharacterDeletionLinkTests.Fixture
    private let formulas = CharacterDeletionLinkTests()

    private func addSquire(_ fixture: Fixture) async -> UUID {
        let squireId = await fixture.root.itemController.addNew(type: .item)
        fixture.root.editController.reset(name: "Squire", itemId: squireId, forceSave: false)
        return squireId
    }

    private func entryIds(_ fixture: Fixture, of itemId: UUID) -> [UUID] {
        fixture.root.itemController.itemOrEmpty(for: itemId).entries.map(\.id)
    }

    private func move(_ fixture: Fixture, entryId: UUID, from itemId: UUID, to targetId: UUID) -> Bool {
        fixture.root.editController.move(itemId: itemId, entryId: entryId, into: ItemRowModel(itemId: targetId, typeId: .value), forceSave: false)
    }

    @Test("A group cannot be moved into itself")
    func movingAGroupIntoItselfIsRefused() async throws {
        let fixture = try await formulas.makeFixture()
        let groupEntry = try #require(
            fixture.root.itemController.itemOrEmpty(for: fixture.characterId).entries.first { $0.valueId == fixture.attributesId }
        )

        #expect(!move(fixture, entryId: groupEntry.id, from: fixture.characterId, to: fixture.attributesId))

        #expect(entryIds(fixture, of: fixture.characterId).contains(groupEntry.id))
        #expect(!entryIds(fixture, of: fixture.attributesId).contains(groupEntry.id))
    }

    @Test func addingAValueOfAnotherCharacterIsRefused() async throws {
        let fixture = try await formulas.makeFixture()
        let edit = fixture.root.editController
        let squireId = await addSquire(fixture)
        let note = ValueEntryModel(id: UUID(), name: "Note", type: .text, value: "squire")
        edit.add(entry: note, itemId: squireId, forceSave: false)

        // A root value of the Hero and one inside a group of the Hero.
        edit.add(link: "Level", module: .value, itemId: fixture.characterId, entryId: fixture.levelId, destinationItemId: squireId, destinationEntryId: note.id, forceSave: false)
        edit.add(link: "Strength", module: .value, itemId: fixture.attributesId, entryId: fixture.strengthId, destinationItemId: squireId, destinationEntryId: note.id, forceSave: false)

        let stored = fixture.root.itemController.itemOrEmpty(for: squireId)[note.id]
        #expect(stored.value == "squire")
        #expect(stored.type == .text, "a refused link changes nothing")
        // Only the Hero's own formula is registered for the group.
        #expect(edit.linkRegisterController.used(for: ItemRowModel(itemId: fixture.attributesId, typeId: .value)).count == 1)
    }

    @Test(arguments: ["Level", "Strength", "Attack", "Damage"])
    func movingAValueWithALinkInItsCharacterIsRefused(name: String) async throws {
        let fixture = try await formulas.makeFixture()
        let squireId = await addSquire(fixture)
        let (itemId, entryId) = switch name {
        // Read by Attack.
        case "Level": (fixture.characterId, fixture.levelId)
        case "Strength": (fixture.attributesId, fixture.strengthId)
        // Reads Level and Strength, read by Damage.
        case "Attack": (fixture.combatId, fixture.attackId)
        // Only reads: it would read Attack from the other Character.
        default: (fixture.characterId, fixture.damageId)
        }

        #expect(!move(fixture, entryId: entryId, from: itemId, to: squireId))

        #expect(entryIds(fixture, of: itemId).contains(entryId))
        #expect(entryIds(fixture, of: squireId).isEmpty)
    }

    @Test func movingAValueWithoutLinksToAnotherCharacterIsAllowed() async throws {
        let fixture = try await formulas.makeFixture()
        let squireId = await addSquire(fixture)
        let age = ValueEntryModel(id: UUID(), name: "Age", type: .number, value: "20")
        fixture.root.editController.add(entry: age, itemId: fixture.characterId, forceSave: false)

        #expect(move(fixture, entryId: age.id, from: fixture.characterId, to: squireId))

        #expect(entryIds(fixture, of: squireId) == [age.id])
    }

    @Test func movingAReadValueWithinItsCharacterIsAllowed() async throws {
        let fixture = try await formulas.makeFixture()

        #expect(move(fixture, entryId: fixture.strengthId, from: fixture.attributesId, to: fixture.combatId))

        #expect(entryIds(fixture, of: fixture.combatId).contains(fixture.strengthId))
        #expect(formulas.calculated(fixture, itemId: fixture.combatId, entryId: fixture.attackId) == "15")
    }

    /// A group whose formulas read only the group itself moves as a whole, and belongs to the
    /// new Character from then on.
    @Test func movingASelfContainedGroupTakesItsValuesAlong() async throws {
        let fixture = try await formulas.makeFixture()
        let edit = fixture.root.editController
        let items = fixture.root.itemController
        let squireId = await addSquire(fixture)

        let groupEntryId = await edit.addNewGroup(itemId: fixture.characterId, forceSave: false)
        let groupId = try #require(items.itemOrEmpty(for: fixture.characterId)[groupEntryId].valueId)
        let base = ValueEntryModel(id: UUID(), name: "Base", type: .number, value: "4")
        edit.add(entry: base, itemId: groupId, forceSave: false)
        let total = ValueEntryModel(id: UUID(), name: "Total", type: .number, value: "1")
        edit.add(entry: total, itemId: groupId, forceSave: false)
        edit.add(link: "Base", module: .value, itemId: groupId, entryId: base.id, destinationItemId: groupId, destinationEntryId: total.id, forceSave: false)

        #expect(move(fixture, entryId: groupEntryId, from: fixture.characterId, to: squireId))

        #expect((items.itemSync(for: groupId))?.groupId == squireId)
        #expect(formulas.calculated(fixture, itemId: groupId, entryId: total.id) == "5")

        // The Squire reads the group's values now, the Hero no longer.
        let mine = ValueEntryModel(id: UUID(), name: "Mine", type: .number, value: "0")
        edit.add(entry: mine, itemId: squireId, forceSave: false)
        edit.add(link: "Base", module: .value, itemId: groupId, entryId: base.id, destinationItemId: squireId, destinationEntryId: mine.id, forceSave: false)
        #expect(formulas.calculated(fixture, itemId: squireId, entryId: mine.id) == "4")

        let theirs = ValueEntryModel(id: UUID(), name: "Theirs", type: .number, value: "0")
        edit.add(entry: theirs, itemId: fixture.characterId, forceSave: false)
        edit.add(link: "Base", module: .value, itemId: groupId, entryId: base.id, destinationItemId: fixture.characterId, destinationEntryId: theirs.id, forceSave: false)
        #expect(items.itemOrEmpty(for: fixture.characterId)[theirs.id].value == "0")
    }

    @Test func movingAGroupThatReadsValuesOutsideItIsRefused() async throws {
        let fixture = try await formulas.makeFixture()
        let squireId = await addSquire(fixture)
        let combatEntry = try #require(fixture.root.itemController.itemOrEmpty(for: fixture.characterId).entries.first { $0.valueId == fixture.combatId })

        #expect(!move(fixture, entryId: combatEntry.id, from: fixture.characterId, to: squireId))

        #expect(fixture.root.itemController.itemSync(for: fixture.combatId)?.groupId == fixture.characterId)
    }
}
