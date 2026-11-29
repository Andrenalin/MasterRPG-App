// @copyright André Trettin

#if canImport(Testing)
import CoreData
import CoreRPG
import Foundation
import Testing

@testable import RuleRPG

// MARK: - §5 Bugs

@Suite("Code audit 30 – RuleRPG bugs", .serialized)
@MainActor
struct CodeAudit30RuleTests {
    @Test("Two rule entries that share an id both survive a second save (§5.25)")
    func sharedIdEntriesSurviveTwoSaves() async throws {
        let store = try Audit30RuleStore()
        let controller = DataController(context: store.context, token: NetworkModules.rule.token)
        let itemId = UUID()
        let shared = UUID()
        let rule = RuleModel.fixture(id: itemId, name: "Imported", entries: [
            .fixture(id: shared, name: "First", content: "A"),
            .fixture(id: shared, name: "Second", content: "B")
        ])
        try controller.replaceSync(id: itemId, with: rule)
        try await controller.save()
        let loaded = try #require(try await controller.fetch(id: itemId) as? RuleModel)
        #expect(loaded.entries.count == 2)

        // Any later save of the entries.
        var entries = loaded.entries
        entries[1].content = "B, revised"
        loaded.entries = entries
        try controller.replaceSync(id: itemId, with: loaded)
        try await controller.save()
        let reloaded = try #require(try await controller.fetch(id: itemId) as? RuleModel)

        #expect(reloaded.entries.count == 2, "no entry is merged onto another's row")
        #expect(Set(reloaded.entries.map(\.content)) == ["A", "B, revised"])
    }

    @Test("Normalizing rule entries gives a repeated id a stable new id (§5.25)")
    func normalizedMakesIdsUnique() {
        let shared = UUID()
        let entries: [RuleEntryModel] = [.fixture(id: shared, name: "First"), .fixture(id: shared, name: "Second")]

        let first = RuleEntryTree.normalized(entries)
        let second = RuleEntryTree.normalized(entries)

        #expect(first[0].id == shared, "the first keeps its id, so links to it still work")
        #expect(first[1].id != shared)
        #expect(first.map(\.id) == second.map(\.id), "the same on every device and every run")
    }

    @Test("A Foundry object value is stored with sorted keys (§5.26)")
    func objectValueHasSortedKeys() throws {
        let keys = ["kappa", "alpha", "zeta", "delta", "omega", "beta", "gamma", "eta", "theta", "iota"]
        let value = FoundryJSONValue.object(Dictionary(uniqueKeysWithValues: keys.map { ($0, .integer(1)) }))

        let text = RuleModel.presentation(value)

        let positions = try keys.sorted().map { key in
            try #require(text.range(of: "\"\(key)\"")).lowerBound
        }
        #expect(positions == positions.sorted(), "got \(text)")
    }
}

/// An in-memory store with the Rule model.
private struct Audit30RuleStore {
    let container: NSPersistentContainer
    let context: NSManagedObjectContext

    init() throws {
        let model = try #require(NSManagedObjectModel.mergedModel(from: [CoreRPG.Resources.bundle, RuleRPG.Resources.bundle]))
        container = NSPersistentContainer(name: "Audit30Rule-\(UUID().uuidString)", managedObjectModel: model)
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

#endif
