// @copyright André Trettin

import CoreRPG
import Foundation
import DiceRPG
import RPGResourcesDebug
import Testing

@testable import TableRPG

@MainActor
struct SheetControllerTests {
    /// A table with dice and two results, the first of which links to a second table without dice.
    private func makeLinkedTable(in root: TableRootModel) throws -> (tableId: UUID, linkedId: UUID, diceId: UUID, firstId: UUID, secondId: UUID) {
        let ids = (tableId: UUID(), linkedId: UUID(), diceId: UUID(), firstId: UUID(), secondId: UUID())
        root.itemController.replace(model: TableModel(id: ids.linkedId, name: "Gems", entries: []), isInsert: true)
        let link = root.linkController.generateLink(itemId: ids.linkedId)
        let entries = [
            TableEntryModel.fixture(id: ids.firstId, name: "Loot", content: "Roll on \(link)"),
            TableEntryModel.fixture(id: ids.secondId, name: "Nothing", content: "Empty pockets")
        ]
        root.itemController.replace(
            model: TableModel(id: ids.tableId, name: "Pockets", description: "", entries: entries),
            isInsert: true
        )
        root.linkController.validateLinks(on: ids.tableId)
        try #require(root.itemController.itemSync(for: ids.tableId)?.entries.count == 2)
        return ids
    }

    @Test func tableSheetBasic() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        let rootManager = RootManager(diceRoot: root.diceRoot, generatorRoot: root, pdfRoot: root.pdfRoot, tableRoot: root)

        let model = sut.sheet(root: rootManager, itemId: itemId!, destination: nil, level: 0, isShown: true, isEditor: false)

        #expect(model.isShown == true)
        #expect(model.level == 0)
        #expect(model.sheetType == SheetModelType.item)
        #expect(model.source.itemId == itemId)
        #expect(!model.name.isEmpty)
    }

    @Test("A table with dice shows them inline; one without shows none")
    func tableSheetWithDice() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makeLinkedTable(in: root)
        // Set after the link validation, which clears dice that are not in the library.
        root.itemController.itemOrEmpty(for: fixture.tableId).diceId = fixture.diceId
        let sut = SheetController(itemController: root.itemController)
        let rootManager = RootManager(diceRoot: root.diceRoot, generatorRoot: root, pdfRoot: root.pdfRoot, tableRoot: root)

        let model = sut.sheet(root: rootManager, itemId: fixture.tableId, destination: nil, level: 0, isShown: true, isEditor: false)
        let linked = sut.sheet(root: rootManager, itemId: fixture.linkedId, destination: nil, level: 0, isShown: true, isEditor: false)

        let dice = try #require(model.inlineEntries.first)
        #expect(model.inlineEntries.count == 1)
        #expect(dice.sheetType == SheetModelType.dice)
        #expect(dice.source.itemId == fixture.diceId)
        #expect(linked.inlineEntries.isEmpty)
    }

    @Test("The sheet has one row per result, in order")
    func tableSheetEntries() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makeLinkedTable(in: root)
        let sut = SheetController(itemController: root.itemController)

        let model = sut.sheet(root: RootManager(diceRoot: root.diceRoot, generatorRoot: root, pdfRoot: root.pdfRoot, tableRoot: root), itemId: fixture.tableId, destination: nil, level: 0, isShown: true, isEditor: false)

        #expect(model.entries.map(\.source.entryId) == [fixture.firstId, fixture.secondId])
        #expect(model.entries.map(\.name) == ["Loot", "Nothing"])
        #expect(model.entries.allSatisfy { $0.level == 0 })
    }

    @Test("A linked table is one hidden, folded sheet a level down")
    func tableSheetWithLinks() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makeLinkedTable(in: root)
        let sut = SheetController(itemController: root.itemController)

        let entries = sut.sheetEntries(root: RootManager(diceRoot: root.diceRoot, generatorRoot: root, pdfRoot: root.pdfRoot, tableRoot: root), itemId: fixture.tableId, level: 0, moduleDepth: 0, isEditor: false)

        try #require(entries.count == 2)
        #expect(entries[0].entries.count == 1)
        let link = try #require(entries[0].entries.first)
        #expect(link.source.itemId == fixture.linkedId)
        #expect(link.source.typeId == NetworkModules.table)
        #expect(link.isShown == false) // Links default to hidden
        #expect(link.level == 1)
        #expect(link.isFolded)
        #expect(entries[1].entries.isEmpty)
    }

    @Test func tableSheetIsShownPropagation() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        let rootManager = RootManager(diceRoot: root.diceRoot, generatorRoot: root, pdfRoot: root.pdfRoot, tableRoot: root)

        let modelShown = sut.sheet(root: rootManager, itemId: itemId!, destination: nil, level: 0, isShown: true, isEditor: false)
        #expect(modelShown.isShown == true)

        let modelHidden = sut.sheet(root: rootManager, itemId: itemId!, destination: nil, level: 0, isShown: false, isEditor: false)
        #expect(modelHidden.isShown == false)
    }

    @Test func tableSheetLevelLimit() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        let rootManager = RootManager(diceRoot: root.diceRoot, generatorRoot: root, pdfRoot: root.pdfRoot, tableRoot: root)

        // Test isFolded at moduleDepth >= 1
        let modelFolded = sut.sheet(root: rootManager, itemId: itemId!, destination: nil, level: 0, isShown: true, moduleDepth: 1, isEditor: false)
        #expect(modelFolded.isFolded == true)
        #expect(modelFolded.entries.isEmpty)

        let modelNotFolded = sut.sheet(root: rootManager, itemId: itemId!, destination: nil, level: 0, isShown: true, moduleDepth: 0, isEditor: false)
        #expect(modelNotFolded.isFolded == false)

        // Test isFolded in editor mode at level > 0
        let modelFoldedEditor = sut.sheet(root: rootManager, itemId: itemId!, destination: nil, level: 1, isShown: true, moduleDepth: 0, isEditor: true)
        #expect(modelFoldedEditor.isFolded == true)
        #expect(modelFoldedEditor.entries.isEmpty)
    }

    @Test func tableSheetDestination() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        let rootManager = RootManager(diceRoot: root.diceRoot, generatorRoot: root, pdfRoot: root.pdfRoot, tableRoot: root)

        let destination = ItemRowModel(itemId: Foundation.UUID(), typeId: NetworkModules.table)
        let model = sut.sheet(root: rootManager, itemId: itemId!, destination: destination, level: 0, isShown: true, isEditor: false)

        #expect(model.destination.itemId == destination.itemId)
    }

    @Test func tableUpdateRefreshesChangedFieldsEntriesAndDiceInline() async throws {
        let root = try await MockRoot.importTestData()
        let rootManager = RootManager(diceRoot: root.diceRoot, generatorRoot: root, pdfRoot: root.pdfRoot, tableRoot: root)
        let sut = SheetController(itemController: root.itemController)
        let itemId = UUID()
        let originalDiceId = UUID()
        let updatedDiceId = UUID()
        let keptEntry = TableEntryModel.fixture(name: "Old Result", content: "Old text")
        let removedEntry = TableEntryModel.fixture(name: "Removed Result", content: "Gone")

        root.itemController.replace(
            model: TableModel(
                id: itemId,
                name: "Old Table",
                description: "Old description",
                diceId: originalDiceId,
                entries: [keptEntry, removedEntry]
            ),
            isInsert: true
        )

        let sheetModel = sut.sheet(root: rootManager, itemId: itemId, destination: nil, level: 0, isShown: true, isEditor: false)

        var updatedEntry = keptEntry
        updatedEntry.name = "Updated Result"
        updatedEntry.content = "Updated text"
        let newEntry = TableEntryModel.fixture(name: "New Result", content: "Fresh text")
        let item = root.itemController.itemOrEmpty(for: itemId)
        item.name = "Updated Table"
        item.description = "Updated description"
        item.diceId = updatedDiceId
        item.entries = [updatedEntry, newEntry]

        sut.update(root: rootManager, sheetModel: sheetModel, isEditor: false)

        #expect(sheetModel.name == "Updated Table")
        #expect(sheetModel.description == "Updated description")
        #expect(sheetModel.inlineEntries.map(\.source.itemId) == [updatedDiceId])
        #expect(sheetModel.entries.map(\.source.entryId).contains(keptEntry.id))
        #expect(!sheetModel.entries.map(\.source.entryId).contains(removedEntry.id))
        #expect(sheetModel.entries.map(\.source.entryId).contains(newEntry.id))
        #expect(sheetModel.entries.first { $0.source.entryId == keptEntry.id }?.name == "Updated Result")
        #expect(sheetModel.entries.first { $0.source.entryId == keptEntry.id }?.description == "Updated text")
    }

    @Test func tableUpdateLeavesFoldedEntriesCollapsed() async throws {
        let root = try await MockRoot.importTestData()
        let rootManager = RootManager(diceRoot: root.diceRoot, generatorRoot: root, pdfRoot: root.pdfRoot, tableRoot: root)
        let sut = SheetController(itemController: root.itemController)
        let itemId = UUID()

        root.itemController.replace(
            model: TableModel(
                id: itemId,
                name: "Folded Table",
                description: "Folded description",
                entries: [TableEntryModel.fixture(name: "Hidden", content: "Hidden text")]
            ),
            isInsert: true
        )

        let sheetModel = sut.sheet(root: rootManager, itemId: itemId, destination: nil, level: 0, isShown: true, moduleDepth: 1, isEditor: false)
        root.itemController.itemOrEmpty(for: itemId).name = "Folded Updated"

        sut.update(root: rootManager, sheetModel: sheetModel, isEditor: false)

        #expect(sheetModel.name == "Folded Updated")
        #expect(sheetModel.isFolded)
        #expect(sheetModel.entries.isEmpty)
    }
}
