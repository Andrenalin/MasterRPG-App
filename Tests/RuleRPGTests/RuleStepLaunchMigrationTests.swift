// @copyright André Trettin

#if canImport(Testing)
import CoreData
import CoreRPG
import Foundation
import Testing

@testable import RuleRPG

/// The launch migration of stored Rules: a Rule of an older version gets its ⚙ lines turned into typed steps in the store.
@Suite("Rule step launch migration")
@MainActor
struct RuleStepLaunchMigrationTests {
    @Test("A stored Rule with a ⚙ line is rewritten at launch")
    func storedRuleIsRewritten() async throws {
        let model = try #require(NSManagedObjectModel.mergedModel(from: [CoreRPG.Resources.bundle, RuleRPG.Resources.bundle]))
        let container = NSPersistentContainer(name: "RuleStepLaunchMigrationTests-\(UUID().uuidString)", managedObjectModel: model)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var loadError: (any Error)?
        container.loadPersistentStores { _, error in loadError = error }
        try #require(loadError == nil)

        let id = UUID()
        let entry = RuleEntryModel(id: UUID(), name: "Stufe", content: "Du beginnst auf Stufe 1.\n⚙ set Stufe = 1")
        let older = DataController(context: container.newBackgroundContext(), token: NetworkModules.rule.token)
        try older.replaceSync(id: id, with: RuleModel(id: id, name: "Old Rule", entries: [entry]))
        try await older.save()

        // The app starts on that store.
        let root = RuleRootModel(tagController: .preview)
        let rootManager = RootManager(anyRoot: root)
        root.setUp(
            context: container.newBackgroundContext(), rootManager: rootManager, adventureRootControllable: root,
            linkRegisterController: LinkRegisterController(root: rootManager)
        )

        #expect(await awaitCondition { root.itemController.itemSync(for: id, noGame: true)?.entries.first?.step != nil })
        await root.itemController.save()

        let reader = DataController(context: container.newBackgroundContext(), token: NetworkModules.rule.token)
        #expect(try await reader.idsWithStepLines().isEmpty)
        let stored = try #require(try await reader.fetch(id: id) as? RuleModel)
        #expect(stored.entries.map(\.content) == ["Du beginnst auf Stufe 1."])
        #expect(stored.entries.first?.step == RuleStep(kind: .set, name: "Stufe", expression: "1"))
        withExtendedLifetime((root, rootManager)) {}
    }
}
#endif
