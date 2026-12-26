// @copyright André Trettin

import CoreData
import Foundation

/// An in-memory Core Data store built from the modules' models, so a test reads back what reached
/// the database. Shared through the `Tests/TestSupport` folder.
struct PersistentTestStore {
    let container: NSPersistentContainer
    let context: NSManagedObjectContext

    @MainActor
    init(bundles: [Bundle]) throws {
        guard let model = NSManagedObjectModel.mergedModel(from: bundles) else {
            throw CocoaError(.coderReadCorrupt)
        }
        container = NSPersistentContainer(name: "PersistentTestStore-\(UUID().uuidString)", managedObjectModel: model)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var loadError: (any Error)?
        container.loadPersistentStores { _, error in
            loadError = error
        }
        if let loadError {
            throw loadError
        }
        context = container.newBackgroundContext()
    }
}
