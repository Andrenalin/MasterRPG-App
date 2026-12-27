// @copyright André Trettin

import Foundation
import Testing

@testable import CoreRPG
@testable import CharacterRPG
@testable import PhotoRPG

/// Deleting a Character takes its groups with it, so a link between the Character and its groups
/// is no reason to ask whether the Character shall be removed.
@MainActor
struct CharacterDeletionLinkTests {
    struct Fixture {
        let root: CharacterRootModel
        let characterId: UUID
        /// Root number entry of the Character (value 3), read by the formula in the group.
        let levelId: UUID
        /// Group "Attributes" and its entry "Strength" (value 12).
        let attributesId: UUID
        let strengthId: UUID
        /// Group "Combat" and its entry "Attack": Level (outside the group) + Strength (other group).
        let combatId: UUID
        let attackId: UUID
        /// Root entry "Damage": 1 + Attack, a value out of a group.
        let damageId: UUID

        var row: ItemRowModel { ItemRowModel(itemId: characterId, typeId: .value) }
    }

    func makeFixture() async throws -> Fixture {
        let root = try await MockRoot.importTestData()
        try await MockRoot.resetTestData(for: root)
        let edit = root.editController

        let characterId = await root.itemController.addNew(type: .item)
        edit.reset(name: "Hero", itemId: characterId, forceSave: false)

        let level = ValueEntryModel(id: UUID(), name: "Level", type: .number, value: "3")
        edit.add(entry: level, itemId: characterId, forceSave: false)

        let attributesEntryId = await edit.addNewGroup(itemId: characterId, forceSave: false)
        let attributesId = try #require(root.itemController.itemOrEmpty(for: characterId)[attributesEntryId].valueId)
        let strength = ValueEntryModel(id: UUID(), name: "Strength", type: .number, value: "12")
        edit.add(entry: strength, itemId: attributesId, forceSave: false)

        let combatEntryId = await edit.addNewGroup(itemId: characterId, forceSave: false)
        let combatId = try #require(root.itemController.itemOrEmpty(for: characterId)[combatEntryId].valueId)
        let attack = ValueEntryModel(id: UUID(), name: "Attack", type: .number, value: "")
        edit.add(entry: attack, itemId: combatId, forceSave: false)
        edit.add(link: "Level", module: .value, itemId: characterId, entryId: level.id, destinationItemId: combatId, destinationEntryId: attack.id, forceSave: false)
        edit.add(link: "Strength", module: .value, itemId: attributesId, entryId: strength.id, destinationItemId: combatId, destinationEntryId: attack.id, forceSave: false)

        let damage = ValueEntryModel(id: UUID(), name: "Damage", type: .number, value: "1")
        edit.add(entry: damage, itemId: characterId, forceSave: false)
        edit.add(link: "Attack", module: .value, itemId: combatId, entryId: attack.id, destinationItemId: characterId, destinationEntryId: damage.id, forceSave: false)

        return Fixture(
            root: root, characterId: characterId, levelId: level.id,
            attributesId: attributesId, strengthId: strength.id,
            combatId: combatId, attackId: attack.id, damageId: damage.id
        )
    }

    func calculated(_ fixture: Fixture, itemId: UUID, entryId: UUID) -> String? {
        let entry = fixture.root.itemController.itemOrEmpty(for: itemId)[entryId]
        return fixture.root.linkController.calculate(entry: entry)
    }

    private func linkTree(_ fixture: Fixture, removing rows: [ItemRowModel]) -> [RemoveLinkTreeModel] {
        RemoveEntryListModel.linkTree(itemControllable: fixture.root.itemController, removeItems: rows)
    }

    /// A link from one Character to the value of another. The editor refuses to add one, so only
    /// data stored before holds it: it is written into the register directly.
    private func storeLink(_ fixture: Fixture, from source: ItemRowModel, to destination: ItemRowModel) {
        fixture.root.editController.linkRegisterController.register(links: [
            LinkRegisterModel(name: "", source: source, destination: destination)
        ])
    }

    @Test func deletingACharacterDoesNotAskForValuesOnlyItUses() async throws {
        let fixture = try await makeFixture()
        #expect(calculated(fixture, itemId: fixture.combatId, entryId: fixture.attackId) == "15", "Level 3 + Strength 12")
        #expect(calculated(fixture, itemId: fixture.characterId, entryId: fixture.damageId) == "16", "1 + Attack 15")

        // What the Delete command hands to the panel.
        let removeItems = fixture.root.editController.collectionItemsForRemoval(for: [fixture.row])
        let tree = linkTree(fixture, removing: removeItems)

        let row = try #require(tree.first)
        #expect(tree.count == 1, "no row for an item that is deleted itself: \(tree.compactMap(\.link?.title))")
        #expect(row.item.itemId == fixture.characterId)
        #expect(row.counter == 0)
        #expect(row.canRemove, "nothing to mark, Remove is enabled right away")

        fixture.root.editController.confirmRemoval(of: removeItems, keeping: [], forceSave: false)
        #expect(fixture.root.itemController.itemSync(for: fixture.characterId)?.isHidden == true)
    }

    @Test func deletingACharacterStillAsksWhenAnotherCharacterUsesItsValue() async throws {
        let fixture = try await makeFixture()
        let edit = fixture.root.editController
        let otherId = await fixture.root.itemController.addNew(type: .item)
        edit.reset(name: "Squire", itemId: otherId, forceSave: false)
        let bonus = ValueEntryModel(id: UUID(), name: "Bonus", type: .number, value: "1")
        edit.add(entry: bonus, itemId: otherId, forceSave: false)
        storeLink(fixture, from: ItemRowModel(itemId: otherId, entryId: bonus.id, typeId: .value), to: ItemRowModel(itemId: fixture.characterId, entryId: fixture.levelId, typeId: .value))

        let tree = linkTree(fixture, removing: [fixture.row])

        let row = try #require(tree.first)
        #expect(row.counter == 1, "only the other Character counts")
        #expect(!row.canRemove)
        #expect(tree.compactMap(\.link?.name) == ["Squire"])
    }

    /// A trashed Character's groups are not marked as trashed themselves; what they link to is
    /// free all the same.
    @Test func photoOfADeletedCharactersGroupIsRemovedWithoutMarking() async throws {
        let fixture = try await makeFixture()
        let root = fixture.root
        // Characters and photos share one link register, as in the app; each test root has its own.
        root.photoRoot.itemControllable.itemDataModel.linkRegisterController = root.itemController.linkRegisterController
        let photoId = await root.photoRoot.itemControllable.addNew(type: .item)
        root.editController.add(selection: [WindowItemSelection(itemId: photoId)], itemId: fixture.attributesId, forceSave: false)
        let photoRow = ItemRowModel(itemId: photoId, typeId: .photo)
        func photoTree() -> [RemoveLinkTreeModel] {
            RemoveEntryListModel.linkTree(itemControllable: root.photoRoot.itemControllable, removeItems: [photoRow])
        }
        #expect(photoTree().map(\.canRemove) == [false, false], "the group uses the photo")

        let removeItems = root.editController.collectionItemsForRemoval(for: [fixture.row])
        root.editController.confirmRemoval(of: removeItems, keeping: [], forceSave: true)

        #expect(photoTree().map(\.canRemove) == [true])
    }

    /// A Character's formulas read its own values only, so a copy reads the copy's values.
    @Test func duplicatedCharacterReadsOnlyItsOwnValues() async throws {
        let fixture = try await makeFixture()
        let items = fixture.root.itemController

        let copyId = await fixture.root.editController.duplicate(itemId: fixture.characterId, withCopy: true)

        let copy = items.itemOrEmpty(for: copyId)
        let groupIds = copy.entries.compactMap(\.valueId)
        try #require(groupIds.count == 2)
        #expect(Set(groupIds).isDisjoint(with: [fixture.attributesId, fixture.combatId]))

        let ownIds = Set(groupIds + [copyId])
        let entries = ownIds.flatMap { items.itemOrEmpty(for: $0).entries }
        let links = entries.flatMap { LinkReplaceController.links(for: $0.value) }
        #expect(links.count == 3)
        #expect(links.allSatisfy { ownIds.contains($0.itemId) }, "\(links.map(\.originalMarkDown))")

        let damage = try #require(copy.entries.first { $0.name == "Damage" })
        #expect(calculated(fixture, itemId: copyId, entryId: damage.id) == "16")
    }

    /// A third Character uses the Squire, the Squire uses the Hero: deleting both keeps the
    /// Squire by default, so the Hero still has to be asked for.
    @Test func deletingACharacterAsksWhenADeletedUserOfItIsKept() async throws {
        let fixture = try await makeFixture()
        let edit = fixture.root.editController
        let squireId = await fixture.root.itemController.addNew(type: .item)
        edit.reset(name: "Squire", itemId: squireId, forceSave: false)
        let bonus = ValueEntryModel(id: UUID(), name: "Bonus", type: .number, value: "1")
        edit.add(entry: bonus, itemId: squireId, forceSave: false)
        storeLink(fixture, from: ItemRowModel(itemId: squireId, entryId: bonus.id, typeId: .value), to: ItemRowModel(itemId: fixture.characterId, entryId: fixture.levelId, typeId: .value))
        let squireRow = ItemRowModel(itemId: squireId, typeId: .value)

        // Both deleted: nothing outside uses either of them.
        let pair = linkTree(fixture, removing: [fixture.row, squireRow])
        #expect(pair.map(\.canRemove) == [true, true])

        let knightId = await fixture.root.itemController.addNew(type: .item)
        edit.reset(name: "Knight", itemId: knightId, forceSave: false)
        let aid = ValueEntryModel(id: UUID(), name: "Aid", type: .number, value: "1")
        edit.add(entry: aid, itemId: knightId, forceSave: false)
        storeLink(fixture, from: ItemRowModel(itemId: knightId, entryId: aid.id, typeId: .value), to: ItemRowModel(itemId: squireId, entryId: bonus.id, typeId: .value))

        let tree = linkTree(fixture, removing: [fixture.row, squireRow])

        #expect(tree.compactMap(\.link?.name) == ["Squire", "Knight"])
        #expect(tree.filter { $0.link == nil }.map(\.canRemove) == [false, false])
    }
}
