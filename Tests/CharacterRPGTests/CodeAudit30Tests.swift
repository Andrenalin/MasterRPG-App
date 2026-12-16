// @copyright André Trettin

#if canImport(Testing)
import Foundation
import Testing

@testable import CharacterRPG
@testable import CoreRPG
@testable import DiceRPG

// MARK: - §5 Bugs

@MainActor
@Suite("Code audit 30 – CharacterRPG bugs")
struct CodeAudit30CharacterTests {
    private struct Fixture {
        let root: CharacterRootModel
        let characterId: UUID
        let strengthId: UUID
        let healthId: UUID
    }

    /// A character whose first entry opens a group holding Strength, then HP.
    private func fixture() -> Fixture {
        let root = CharacterRootModel.previewFixture(models: [])
        let characterId = UUID()
        let groupId = UUID()
        let strengthId = UUID()
        let healthId = UUID()
        let group = ValueModel(id: groupId, name: "Stats", entries: [
            ValueEntryModel(id: strengthId, name: "Strength", type: .number, value: "14"),
            ValueEntryModel(id: healthId, name: "HP", type: .number, value: "20")
        ])
        let character = ValueModel(id: characterId, name: "Hero", entries: [
            ValueEntryModel(id: UUID(), name: "Stats", type: .text, value: "", valueId: groupId)
        ])
        root.itemController.replace(model: group, isInsert: true)
        root.itemController.replace(model: character, isInsert: true)
        return Fixture(root: root, characterId: characterId, strengthId: strengthId, healthId: healthId)
    }

    private func update(_ fixture: Fixture, entryId: UUID, path: [Int]) -> GameValueEntryUpdate {
        GameValueEntryUpdate(
            characterId: fixture.characterId,
            entryId: entryId,
            name: "HP",
            typeRawValue: ValueEntryModel.ValueType.number.rawValue,
            isGenerator: false,
            value: "20|-3",
            displayState: 0,
            path: path
        )
    }

    @Test("A grouped update whose path points at another entry lands on the entry with its id (§5.24)")
    func pathToAnotherEntryFindsTheEntryById() throws {
        let fixture = fixture()
        // On the player's device HP is the group's first entry.
        #expect(fixture.root.gameController.applyGameValueEntryUpdate(update(fixture, entryId: fixture.healthId, path: [0, 0])))

        let strength = try #require(fixture.root.gameController.gameEntry(characterId: fixture.characterId, entryId: fixture.strengthId))
        let health = try #require(fixture.root.gameController.gameEntry(characterId: fixture.characterId, entryId: fixture.healthId))
        #expect(strength.name == "Strength" && strength.value == "14", "Strength is not overwritten")
        #expect(health.value == "20|-3")
    }

    @Test("Validate & Repair never turns a visible Character a group item links to into a hidden group item (§5.27)")
    func repairKeepsALinkedVisibleCharacter() async throws {
        let root = CharacterRootModel.previewFixture(models: [])
        let heroId = UUID()
        let groupId = UUID()
        let villainId = UUID()
        let villain = ValueModel(id: villainId, name: "Villain", entries: [])
        let group = ValueModel(id: groupId, name: "Allies", entries: [
            ValueEntryModel(id: UUID(), name: "Villain", type: .text, value: "", valueId: villainId)
        ])
        group.groupId = heroId
        group.displayState = DisplayStateMask.groupHidden.rawValue
        let hero = ValueModel(id: heroId, name: "Hero", entries: [
            ValueEntryModel(id: UUID(), name: "Allies", type: .text, value: "", valueId: groupId)
        ])
        root.itemController.replace(model: villain, isInsert: true)
        root.itemController.replace(model: group, isInsert: true)
        root.itemController.replace(model: hero, isInsert: true)

        await root.checkFolders(reportModel: ValidateRepairModel())

        let repairedVillain = try #require(root.itemController.itemSync(for: villainId))
        #expect(repairedVillain.displayState == DisplayStateMask.fullVisible.rawValue, "the Character stays visible")
        #expect(repairedVillain.groupId == nil)
        let repairedGroup = try #require(root.itemController.itemSync(for: groupId))
        #expect(repairedGroup.entries.first?.valueId == nil, "the group item's link to a Character is cleared")
    }

    @Test("The arrow keys walk the visible rows in order, nested rows included (§5.36)")
    func arrowKeysWalkNestedRows() throws {
        let fixture = fixture()
        let root = fixture.root
        let character = try #require(root.itemController.itemSync(for: fixture.characterId))
        character.entries.append(ValueEntryModel(id: UUID(), name: "Notes", type: .text, value: "Loot"))
        root.itemController.replace(model: character, isInsert: false)
        let sheet = SheetRootModel(
            rootManager: try #require(root.rootManager),
            linkControllable: root.rootController.linkControllable,
            sheetControllable: root.rootController.sheetControllable,
            itemId: fixture.characterId,
            isEditor: false
        )
        func visible(_ model: SheetModel) -> [UUID] {
            model.entries.filter { !$0.isHidden && !$0.isGeneratedHidden }.flatMap { entry in
                [entry.id] + (entry.isFolded ? [] : visible(entry))
            }
        }
        let order = visible(sheet.sheetModel)
        try #require(order.count > sheet.sheetModel.entries.count, "the sheet shows nested rows")

        var walked: [UUID] = []
        for _ in order {
            sheet.selectNextEntry()
            walked.append(try #require(sheet.selectedEntryId))
        }
        #expect(walked == order)
        for _ in order.dropLast() {
            sheet.selectPreviousEntry()
        }
        #expect(sheet.selectedEntryId == order.first)
    }

    @Test("Closing the editor of an entry added to a group rebuilds the sheet with the entry (§5.36)")
    func closingGroupEntryEditorRebuildsSheet() throws {
        let fixture = fixture()
        let root = fixture.root
        let sheet = SheetRootModel(
            rootManager: try #require(root.rootManager),
            linkControllable: root.rootController.linkControllable,
            sheetControllable: root.rootController.sheetControllable,
            itemId: fixture.characterId,
            isEditor: false
        )
        // The group row belongs to the Character; its first child is the group's own item with the group's entries.
        let groupRow = try #require(sheet.sheetModel.entries.first)
        let groupSheet = try #require(groupRow.entries.first)
        let groupItemId = groupSheet.source.itemId
        try #require(groupItemId != fixture.characterId, "the group is its own item")
        let countBefore = groupSheet.entries.count

        // What the entry editor does: the entry is added to the group's item, the editor opens on it and closes on Save.
        let group = try #require(root.itemController.itemSync(for: groupItemId))
        let newEntryId = UUID()
        group.entries.append(ValueEntryModel(id: newEntryId, name: "Dexterity", type: .number, value: "12"))
        root.itemController.replace(model: group, isInsert: false)
        sheet.editorModel.itemId = groupItemId
        sheet.editorModel.entryId = newEntryId
        sheet.update(sheetModel: sheet.sheetModel, previousEntryId: newEntryId, currentEntryId: nil)

        #expect(groupSheet.entries.count == countBefore + 1)
        #expect(SheetRootModel.entry(withEntryId: newEntryId, in: sheet.sheetModel) != nil)
    }

    @Test("Removing a battle clone also removes the game dice made for it (§5.44)")
    func battleCloneTakesItsGameDice() {
        let root = CharacterRootModel.previewFixture(models: [])
        let controller = root.gameController
        let diceGame = controller.diceRoot.gameController
        let entryId = UUID()
        let cloneId = UUID()
        controller.gameModel.itemData[cloneId] = ValueModel(id: cloneId, name: "Goblin 2", entries: [
            ValueEntryModel(id: entryId, name: "Attack", type: .number, value: "3")
        ])
        controller.gameModel.items.append(cloneId)
        let entryDice = diceGame.createGameDice(for: UUID(), gameDiceId: nil)
        let itemDice = diceGame.createGameDice(for: UUID(), gameDiceId: nil)
        controller.gameDiceModel.gameDiceId[entryId] = entryDice
        controller.gameDiceModel.gameDiceId[cloneId] = itemDice

        controller.removeBattleCharacterCopies([cloneId])

        #expect(diceGame.gameModel.itemData[entryDice] == nil)
        #expect(diceGame.gameModel.itemData[itemDice] == nil)
        #expect(!diceGame.gameModel.items.contains(entryDice))
    }

    @Test("A grouped update for an entry the master does not have is dropped (§5.24)")
    func unknownEntryIsDropped() throws {
        let fixture = fixture()

        #expect(!fixture.root.gameController.applyGameValueEntryUpdate(update(fixture, entryId: UUID(), path: [0, 0])))

        let strength = try #require(fixture.root.gameController.gameEntry(characterId: fixture.characterId, entryId: fixture.strengthId))
        #expect(strength.name == "Strength" && strength.value == "14")
    }
}

// MARK: - §8 SwiftUI / UI

@MainActor
@Suite("Code audit 30 – CharacterRPG UI")
struct CodeAudit30CharacterUITests {
    @Test("A row whose source names no entry is equal to itself rebuilt, so it is not redrawn (§8.3)")
    func rowWithoutEntryIdIsStable() {
        let source = ItemRowModel(itemId: UUID(), typeId: .value)
        let entry = ValueEntryModel(id: UUID(), name: "Strength", type: .number, value: "14")

        let first = AdditionalEntryRow(source: source, entry: entry, textModel: nil)
        let rebuilt = AdditionalEntryRow(source: source, entry: entry, textModel: nil)

        #expect(first == rebuilt, "each init minted a new fallback id, so no two rows were ever equal")
    }
}

#endif
