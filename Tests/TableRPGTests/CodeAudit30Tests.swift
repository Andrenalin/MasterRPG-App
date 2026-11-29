// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
@testable import DiceRPG
import Foundation
@testable import PdfRPG
import Testing

@testable import TableRPG

// MARK: - §5 Bugs

@MainActor
@Suite("Code audit 30 – TableRPG bugs")
struct CodeAudit30TableTests {
    private func makeRoot() -> TableRootModel {
        TableRootModel.testRoot(diceRoot: DiceRootModel.testRoot(), pdfRoot: PdfRootModel.testRoot())
    }

    @Test("An imported Foundry table rolls by the ranges the import wrote (§5.8)")
    func importedRangesDecideTheRoll() {
        let controller = makeRoot().generationController
        // The Foundry import keeps the result text as the name and writes the range into the content.
        let entries = [
            TableGenerationEntry(id: UUID(), name: "Wolves", content: "A pack.\nRange: 1–50; Weight: 50", tableLinks: []),
            TableGenerationEntry(id: UUID(), name: "Bear", content: "Range: 51–90", tableLinks: []),
            TableGenerationEntry(id: UUID(), name: "Dragon", content: "Range: 91–100", tableLinks: [])
        ]
        let table = TableGenerationOccurrence(tableId: UUID(), tableName: "Encounters", tableType: .dice, diceId: nil, entries: entries, depth: 0, tablePath: [])

        #expect(controller.matchingEntry(for: 47, in: table)?.id == entries[0].id, "47 is in 1–50")
        #expect(controller.matchingEntry(for: 2, in: table)?.id == entries[0].id, "a low roll is not taken by position")
        #expect(controller.matchingEntry(for: 60, in: table)?.id == entries[1].id)
        #expect(controller.matchingEntry(for: 100, in: table)?.id == entries[2].id)
    }

    @Test("A range in the entry name still wins over the content (§5.8)")
    func nameRangeStillWins() {
        let controller = makeRoot().generationController
        let entries = [
            TableGenerationEntry(id: UUID(), name: "1-3", content: "Range: 50–60", tableLinks: []),
            TableGenerationEntry(id: UUID(), name: "4-6", content: "", tableLinks: [])
        ]
        let table = TableGenerationOccurrence(tableId: UUID(), tableName: "D6", tableType: .dice, diceId: nil, entries: entries, depth: 0, tablePath: [])

        #expect(controller.matchingEntry(for: 2, in: table)?.id == entries[0].id)
        #expect(controller.matchingEntry(for: 5, in: table)?.id == entries[1].id)
    }

    @Test("A table export takes the photos its entries link along (§5.9)")
    func exportCarriesPhotoLinks() async throws {
        let root = makeRoot()
        // A stand-in for the Photo module: TableRPG does not link PhotoRPG. The export asks the
        // root the link's module names, so any root that knows the item proves the routing.
        let photoStandIn = PdfRootModel.testRoot()
        let photoId = UUID()
        photoStandIn.itemController.replace(model: PdfModel(id: photoId, name: "Wolf", description: ""), isInsert: true)
        // What `TableRootModel.setUp` hands the module's controllers.
        root.generationController.rootManagerBox.rootManager = RootManager(
            adventureRoot: root.rootController,
            audioRoot: root.rootController,
            characterRoot: root.rootController,
            diceRoot: root.diceRoot.rootController,
            generatorRoot: root.rootController,
            mapRoot: root.rootController,
            pdfRoot: root.pdfRoot.rootController,
            photoRoot: photoStandIn.rootController,
            spaceRoot: root.rootController,
            tableRoot: root.rootController,
            weatherRoot: root.rootController
        )
        let tableId = UUID()
        let table = TableModel.empty(tableId)
        table.name = "Encounters"
        table.entries = [TableEntryModel(id: UUID(), name: "Wolves", content: "A pack. [Wolf](RPG://PHOTOS/0/\(photoId.uuidString))")]
        root.itemController.replace(model: table, isInsert: true)

        let ids = root.exportController.exporting(itemIds: ItemModuleIds(dictionary: [.table: [tableId]]))

        #expect(ids.ids.values.contains { $0.contains(photoId) }, "the linked photo travels with the table")
    }

    @Test("A dice table without a usable Dice rolls over its whole range (§5.20)", arguments: [false, true])
    func diceTableWithoutDiceRollsItsRange(hasDeadDice: Bool) {
        let root = makeRoot()
        let controller = root.generationController
        let entries = [
            TableGenerationEntry(id: UUID(), name: "1-50", content: "Wolves", tableLinks: []),
            TableGenerationEntry(id: UUID(), name: "51-100", content: "Bear", tableLinks: [])
        ]
        let table = TableGenerationOccurrence(tableId: UUID(), tableName: "Encounters", tableType: .dice, diceId: hasDeadDice ? UUID() : nil, entries: entries, depth: 0, tablePath: [])
        let model = TableGenerationModel(root: table)

        let rolls = (0..<200).compactMap { _ in controller.roll(occurrence: table, model: model) }

        #expect(rolls.count == 200)
        #expect(rolls.allSatisfy { (1...100).contains($0) }, "got \(Set(rolls).sorted().prefix(5))")
        #expect(rolls.contains { $0 > 2 }, "not only 1...entries.count")
        #expect(model.errorMessage == nil)
    }

    @Test("A player's table roll counts by its sum, also when the sum is not above 0 (§5.20)")
    func playerRollUsesTheSum() {
        let dice = DiceModel(id: UUID(), name: "D6-2", description: "", tags: [], category: .rules, displayState: 0, dice: [DieModel(id: UUID(), die: .six)])
        let rolled = DiceResultModel(diceModel: DiceSnapshot(dice), result: .rolled, values: "1", sum: -1, checked: false)
        let fumbled = DiceResultModel(diceModel: DiceSnapshot(dice), result: .fumble, values: "4", sum: 0, checked: false)

        #expect(TableGenerationSessionStore.rollValue(of: rolled) == -1, "not the first face")
        #expect(TableGenerationSessionStore.rollValue(of: fumbled) == 4, "a fumble has no sum")
    }

    @Test("A broken entry link with a stale stored number is repaired (§5.15)")
    func staleNumberedBrokenLinkIsRepaired() throws {
        let root = makeRoot()
        let table = TableModel.empty(UUID())
        table.name = "Weapons"
        let axe = TableEntryModel(id: UUID(), name: "Axe", content: "")
        table.entries = [axe]
        root.itemController.replace(model: table, isInsert: true)
        // Stored number 3 where the numbering gives 0, and an entry id that no longer exists.
        let broken = table.url(linkNumber: 3, entryId: axe.id).replacing(axe.id.uuidString, with: UUID().uuidString)
        let link = try #require(LinkReplaceController.links(for: broken).first)

        let repaired = root.linkController.repairLink(link, for: broken, for: [.all])

        #expect(repaired == table.url(linkNumber: 0, entryId: axe.id))
    }

    @Test("The broken-link note goes after the link it belongs to, never inside another link (§5.15)")
    func brokenLinkNoteGoesAfterTheLink() throws {
        let root = makeRoot()
        let tableId = UUID()
        let entryLink = "[Gone: Axe](RPG://TABLES/0/\(tableId.uuidString)/\(UUID().uuidString))"
        let itemLink = "[Gone](RPG://TABLES/0/\(tableId.uuidString))"
        let text = "\(entryLink) and \(itemLink)"
        let url = try #require(URL(string: "RPG://TABLES/0/\(tableId.uuidString)"))

        let result = root.linkController.handleTextLink(url: url, in: text, shareResult: nil, toggler: nil, editAction: nil)

        #expect(result.hasPrefix("\(entryLink) and \(itemLink)➡️🚨"), "got \(result)")
    }
}

#endif
