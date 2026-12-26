// @copyright André Trettin

import CoreData
import Foundation
import Testing

@testable import RolePlayGameKit

/// A store a released version wrote has to open with today's model, or that user's library does not load.
///
/// `Fixtures/release-<tag>.sqlite` holds one row of every entity of the models of that tag, written with those models:
/// a change that lightweight migration cannot follow (a removed, renamed or retyped attribute, a new required one without
/// a default) fails here. For a new release, build the store from the tag's `.xcdatamodel` files and add it to the list.
@MainActor
@Suite("Migration from released stores")
struct ReleaseStoreMigrationTests {
    private final class BundleToken {}

    nonisolated static let releases = ["3.0.1", "3.1.0", "3.2.0"]

    @Test("The store of a release opens with today's model and keeps every row", arguments: releases)
    func releasedStoreOpens(release: String) throws {
        let fixture = try #require(Bundle(for: BundleToken.self).url(forResource: "release-\(release)", withExtension: "sqlite"))
        let folder = URL.temporaryDirectory.appending(path: "ReleaseStore-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let storeUrl = folder.appending(path: "store.sqlite")
        try FileManager.default.copyItem(at: fixture, to: storeUrl)
        let released = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: storeUrl)
        let releasedEntities = try #require(released[NSStoreModelVersionHashesKey] as? [String: Data])
        let model = try #require(NSManagedObjectModel.mergedModel(from: DataBaseModel.rpgModuleBundles))
        // The module classes belong to the models the other suites load.
        for entity in model.entities { entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self) }

        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        _ = try coordinator.addPersistentStore(
            type: .sqlite, configuration: nil, at: storeUrl,
            options: [NSMigratePersistentStoresAutomaticallyOption: true, NSInferMappingModelAutomaticallyOption: true]
        )

        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        #expect(!releasedEntities.isEmpty)
        let currentEntities = Set(model.entitiesByName.keys)
        for entity in releasedEntities.keys.sorted() {
            #expect(currentEntities.contains(entity), "\(entity) is gone")
            guard currentEntities.contains(entity) else { continue }
            let count = try context.performAndWait {
                let request = NSFetchRequest<NSManagedObject>(entityName: entity)
                request.includesSubentities = false
                return try context.count(for: request)
            }
            #expect(count == 1, "\(entity)")
        }
    }
}
