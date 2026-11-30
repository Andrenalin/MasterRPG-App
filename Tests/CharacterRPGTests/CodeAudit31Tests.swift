// @copyright André Trettin

#if canImport(Testing)
import Foundation
import RPGResourcesDebug
import Testing

@testable import CharacterRPG
@testable import CoreRPG

@MainActor
@Suite("Code audit 31: Character bugs", .serialized)
struct CodeAudit31CharacterBugTests {
    /// §5.10: "Convert to group" on an entry that already is a group overwrote its group id and
    /// orphaned the old group item, which was then no longer deleted with its host.
    @Test("Converting a group entry again keeps its group")
    func convertingGroupEntryKeepsGroup() async throws {
        let root = try await MockRoot.importTestData()
        let itemId = UUID()
        let entry = ValueEntryModel(id: UUID(), name: "Skills", type: .text, value: "A collection of skills.")
        root.itemController.replace(
            model: ValueModel(id: itemId, name: "Character", description: "", category: .character, entries: [entry]),
            isInsert: true
        )
        let firstGroup = await root.editController.convertToGroup(itemId: itemId, entryId: entry.id, existingItemId: nil, forceSave: false)
        let itemCount = root.itemController.itemDataModel.items.count

        _ = await root.editController.convertToGroup(itemId: itemId, entryId: entry.id, existingItemId: nil, forceSave: false)

        let converted = try #require(root.itemController.itemSync(for: itemId)?.entries.first { $0.id == entry.id })
        #expect(converted.groupItemId == firstGroup)
        #expect(root.itemController.itemDataModel.items.count == itemCount, "no second group item")
    }
}

/// CODE_AUDIT_31 §5.51: Character Lows.
@MainActor
@Suite("Code audit 31: Character Lows", .serialized)
struct CodeAudit31CharacterLowTests {
    @Test("Adding a sheet to a Character returns the new value's id")
    func addItemReturnsValueId() async throws {
        let root = try await MockRoot.importTestData()
        let characterId = UUID()
        root.itemController.replace(
            model: ValueModel(id: characterId, name: "Hero", description: "", category: .character, entries: []),
            isInsert: true
        )
        let wrapper = SheetModel(source: .empty, name: "Loot", description: "A sword", entries: [])
        let sheet = SheetModel(source: .empty, name: "", description: "", entries: [wrapper])

        let valueId = try #require(await root.gameController.addItem(sheet: sheet, characterId: characterId, forceSave: false))

        #expect(root.itemController.itemSync(for: valueId)?.name == "Loot")
        #expect(await root.gameController.addItem(sheet: sheet, characterId: UUID(), forceSave: false) == nil)
    }

    @Test("Export leaves out an entry's deleted dice")
    func exportSkipsDanglingEntryDice() async throws {
        let root = try await MockRoot.importTestData()
        let characterId = UUID()
        let missingDiceId = UUID()
        let entry = ValueEntryModel(id: UUID(), name: "Attack", type: .text, value: "", diceId: missingDiceId)
        root.itemController.replace(
            model: ValueModel(id: characterId, name: "Hero", description: "", category: .character, entries: [entry]),
            isInsert: true
        )

        let ids = root.exportController.exporting(itemIds: ItemModuleIds(ids: Set([characterId]), module: .value))

        #expect(ids.ids[.dice, default: []].contains(missingDiceId) == false)
    }
}
#endif
