// @copyright André Trettin

#if canImport(Testing)
import CoreData
@testable import CoreRPG
import CoreSpotlight
import Foundation
import SwiftUI
import Testing

@testable import DiceRPG

// MARK: - §5 Bugs

@MainActor
@Suite("Code audit 30 – DiceRPG bugs")
struct CodeAudit30DiceTests {
    private func dice(_ id: UUID, name: String) -> DiceModel {
        DiceModel(id: id, name: name, description: "", tags: [], category: .rules, displayState: 0, dice: [DieModel(id: UUID(), die: .six)])
    }

    @Test("A name that differs only by spaces the save trims is no edit (§5.46)")
    func trailingSpaceIsNoEdit() {
        let root = DiceRootModel.testRoot()
        let id = UUID()
        root.itemController.replace(model: dice(id, name: "Goblin"), isInsert: true)
        let undoBefore = root.editController.canUndo

        root.editController.reset(name: "Goblin ", description: nil, tags: nil, itemId: id, forceSave: false)
        #expect(root.editController.canUndo == undoBefore, "no save and no undo step")

        root.editController.reset(name: "Orc", description: nil, tags: nil, itemId: id, forceSave: false)
        #expect(root.editController.canUndo, "a real edit is still an undo step")
    }

    @Test("A d100 keeps its tens and ones die when the set reorders its dice (§5.44)")
    func percentDiceKeepTheirPlaces() {
        let root = DiceRootModel.testRoot()
        let percent = DiceModel(
            id: UUID(),
            dice: [DieModel(id: UUID(), die: .ten, result: [2]), DieModel(id: UUID(), die: .ten, result: [7])],
            percentDice: true,
            reorderDice: true
        )

        #expect(root.gameController.sumResult(of: percent) == 27)
    }

    @Test("A deleted item stays deleted when another module's save rolls the shared context back (§5.1)")
    func deletionSurvivesARollbackAfterItemDelete() async throws {
        let store = try Audit30LedgerStore(bundles: [CoreRPG.Resources.bundle, DiceRPG.Resources.bundle])
        let sut = DataController(context: store.context, token: NetworkModules.dice.token)
        let itemId = UUID()
        try sut.replaceSync(id: itemId, with: dice(itemId, name: "Doomed"))
        try await sut.save()
        let root = ItemRootController.previewFixture(dataControllable: sut)
        root.itemControllable.resetModel(with: FakeItemModel(id: itemId, name: "Doomed", category: .entry))

        await root.itemControllable.delete(itemId: itemId)
        // Another module's save fails before the next save and rolls the shared context back.
        await store.context.perform {
            store.context.rollbackRestoringFlushedOperations()
        }
        try await sut.save()

        #expect(try await sut.fetchIds().isEmpty, "the deletion was re-queued, not lost")
    }

    @Test("A failed read of one item is reported, not taken as a missing row (§5.23)")
    func failedReadThrows() async throws {
        // A store whose every fetch fails (a coordinator without stores answers an empty list).
        let model = try #require(NSManagedObjectModel.mergedModel(from: [CoreRPG.Resources.bundle, DiceRPG.Resources.bundle]))
        NSPersistentStoreCoordinator.registerStoreClass(Audit30FailingStore.self, type: NSPersistentStore.StoreType(rawValue: Audit30FailingStore.storeType))
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        _ = try coordinator.addPersistentStore(type: NSPersistentStore.StoreType(rawValue: Audit30FailingStore.storeType), at: URL(filePath: "/dev/null"))
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        let sut = DataController(context: context, token: NetworkModules.dice.token)

        await #expect(throws: (any Error).self) {
            _ = try await sut.fetch(id: UUID())
        }
    }

    @Test("A dice set's tags reach Spotlight as keywords (§5.18)")
    func tagsReachSpotlight() throws {
        let store = try Audit30LedgerStore(bundles: [CoreRPG.Resources.bundle, DiceRPG.Resources.bundle])
        let entity = try #require(store.container.managedObjectModel.entitiesByName["RPGDice"])
        let row = RPGDice(entity: entity, insertInto: store.container.viewContext)
        row.uuid = UUID()
        row.tags = CRDT(wrappedValue: ["Fire", "Ice"]).rawValue

        #expect(row.attributeSet().keywords == ["Fire", "Ice"])
    }

    @Test("Rolling a dice puts a copy into game memory, never the library model (§5.4)")
    func diceRollCopiesIntoGameMemory() async throws {
        let root = DiceRootModel.testRoot()
        let itemId = UUID()
        root.itemController.replace(model: dice(itemId, name: "Bag"), isInsert: true)
        let library = try #require(root.itemController.itemSync(for: itemId) as? DiceModel)
        let category = ResultCategory(id: UUID(), module: .table)

        _ = await root.gameController.createDiceResult(for: itemId, resultCategory: category)

        let game = try #require(root.gameController.gameModel.itemData[itemId] as? DiceModel)
        #expect(game !== library)
        #expect(library.resultCategory == nil, "the library dice keeps its category")
    }

    @Test("Roll from a row's context menu rolls that row, not the dice shown in the detail (§5.5)")
    func contextMenuRollTargetsTheRow() async throws {
        let root = DiceRootModel.testRoot()
        let shown = UUID()
        let row = UUID()
        root.itemController.replace(model: dice(shown, name: "Shown"), isInsert: true)
        root.itemController.replace(model: dice(row, name: "Row"), isInsert: true)
        root.folderListController.listModel.set(selectedItemId: shown)

        ItemPrimaryAction.perform(root: root.rootController, scenesManager: ScenesManager(), itemId: row)

        #expect(root.rootController.currentSelectedItemId == row, "the detail switches to the row it acts on")
        #expect(root.navigationModel.triggerSpaceAction)
    }

    @Test("Edit from a row's context menu edits that row, not the dice shown in the detail (§5.5)")
    func contextMenuEditTargetsTheRow() async throws {
        let root = DiceRootModel.testRoot()
        let shown = UUID()
        let row = UUID()
        root.itemController.replace(model: dice(shown, name: "Shown"), isInsert: true)
        root.itemController.replace(model: dice(row, name: "Row"), isInsert: true)
        root.folderListController.listModel.set(selectedItemId: shown)

        ItemPrimaryAction.editHeader(root: root.rootController, itemId: row)

        #expect(root.rootController.currentSelectedItemId == row, "the header editor opens for the row")
        #expect(root.navigationModel.openHeaderEditor)
    }

    @Test("Resetting a die's rotation after a roll does not move the dice's update marker (§5.16)")
    func rotationResetKeepsTheMarker() {
        let model = dice(UUID(), name: "Bag")
        var die = model.dice[0]
        die.rotation = 90
        model.setRolledDice([die])
        let marker = model.dice_.update

        model.resetRotation(of: die.id)

        #expect(model.dice[0].rotation == 0)
        #expect(model.dice_.update == marker, "a display reset is no edit")
    }

    @Test("Replacing a dice set keeps the incoming dice, whatever the counters were (§5.16)")
    func replaceKeepsIncomingDice() {
        let local = DiceModel(id: UUID(), name: "Bag", description: "", tags: [], category: .rules, displayState: 0, dice: [DieModel(id: UUID(), die: .six), DieModel(id: UUID(), die: .six)])
        local.compareValue = 12
        local.addDiceEvery = 6
        let incomingDice = (0..<5).map { _ in DieModel(id: UUID(), die: .four) }
        let incoming = DiceModel(id: local.id, name: "Bag", description: "", tags: [], category: .rules, displayState: 0, dice: incomingDice)
        incoming.compareValue = 18
        incoming.addDiceEvery = 4
        #expect(incoming.dice.map(\.id) == incomingDice.map(\.id), "the incoming set is consistent")

        _ = local.replace(with: incoming)

        #expect(local.dice.map(\.id) == incomingDice.map(\.id))
    }

    @Test("A single tossed die is the whole result: the other dice are cleared and the result keeps its place (§5.17)")
    func singleTossIsTheWholeResult() throws {
        let root = DiceRootModel.testRoot()
        let itemId = UUID()
        let bag = DiceModel(id: itemId, name: "Bag", description: "", tags: [], category: .rules, displayState: 0, dice: (0..<3).map { _ in DieModel(id: UUID(), die: .six) })
        root.itemController.replace(model: bag, isInsert: true)
        let game = bag.copy()
        root.gameController.gameModel.itemData[itemId] = game
        root.gameController.gameModel.items.insert(itemId, at: 0)
        game.setRolledDice(game.dice.map { $0.roll(rerollOptions: []) })
        let tossed = game.dice[1].id

        let value = try #require(root.gameController.rollDie(tossed, of: itemId, networkActions: nil))

        let rolled = root.gameController.gameItem(for: itemId)
        #expect(rolled.dice[0].result.isEmpty && rolled.dice[2].result.isEmpty, "the other dice are cleared")
        let values = root.gameController.calculate(itemId: itemId).values
        #expect(values == "|\(value)|", "the tossed die keeps its place")

        // A receiver applies the result to a set with all three dice.
        let receiver = bag.copy(withId: UUID())
        receiver.applyResult(text: values)
        #expect(receiver.dice[1].result == [value])
        #expect(receiver.dice[0].result.isEmpty && receiver.dice[2].result.isEmpty)
    }
}

/// An in-memory store with the module models.
private struct Audit30LedgerStore {
    let container: NSPersistentContainer
    let context: NSManagedObjectContext

    @MainActor
    init(bundles: [Bundle]) throws {
        let model = try #require(NSManagedObjectModel.mergedModel(from: bundles))
        container = NSPersistentContainer(name: "Audit30Ledger-\(UUID().uuidString)", managedObjectModel: model)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var loadError: (any Error)?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }
        context = container.newBackgroundContext()
    }
}

/// A store whose every request fails, as a read of a broken or busy store does.
final class Audit30FailingStore: NSIncrementalStore, @unchecked Sendable {
    static let storeType = "Audit30FailingStore"

    override var type: String { Self.storeType }

    override func loadMetadata() throws {
        metadata = [NSStoreTypeKey: Self.storeType, NSStoreUUIDKey: UUID().uuidString]
    }

    override func execute(_ request: NSPersistentStoreRequest, with context: NSManagedObjectContext?) throws -> Any {
        throw NSError(domain: NSCocoaErrorDomain, code: NSCoreDataError)
    }
}

#endif
