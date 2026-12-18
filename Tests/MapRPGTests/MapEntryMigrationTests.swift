// @copyright André Trettin

#if canImport(Testing)
import CoreData
import Foundation
import Testing

@testable import MapRPG

/// A room (`RPGMapEntry`) gained `isWall`, a Boolean with the default `NO`. It is added to the model
/// in place; a store written before must open with the lightweight migration the persistence
/// controllers switch on and read every old room as no wall. The old schema is the current model
/// without the attribute.
@Suite("Map entry migration")
struct MapEntryMigrationTests {
    private static func currentModel() throws -> NSManagedObjectModel {
        let momd = try #require(MapRPG.Resources.bundle.url(forResource: "Model", withExtension: "momd"))
        let url = momd.appending(path: "RPGMap.mom")
        return try #require(NSManagedObjectModel(contentsOf: url))
    }

    private static func modelBeforeWalls() throws -> NSManagedObjectModel {
        let model = try #require(currentModel().copy() as? NSManagedObjectModel)
        let entry = try #require(model.entitiesByName["RPGMapEntry"])
        entry.properties = entry.properties.filter { $0.name != "isWall" }
        return model
    }

    private static func temporaryStoreUrl() throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "MapEntryMigrationTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "store.sqlite")
    }

    private static func loadStore(at url: URL, model: NSManagedObjectModel, migrate: Bool) throws -> NSPersistentStoreCoordinator {
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        let options: [AnyHashable: Any] = migrate
            ? [NSMigratePersistentStoresAutomaticallyOption: true, NSInferMappingModelAutomaticallyOption: true]
            : [:]
        let _ = try coordinator.addPersistentStore(type: .sqlite, configuration: nil, at: url, options: options)
        return coordinator
    }

    @Test("The flag is a Boolean that defaults to no, and the only difference to the schema before it")
    func onlyTheFlagIsNew() throws {
        let before = try Self.modelBeforeWalls()
        let current = try Self.currentModel()
        let beforeEntry = try #require(before.entitiesByName["RPGMapEntry"])
        let currentEntry = try #require(current.entitiesByName["RPGMapEntry"])
        let attribute = try #require(currentEntry.attributesByName["isWall"])

        #expect(attribute.attributeType == .booleanAttributeType)
        #expect(!attribute.isOptional)
        #expect((attribute.defaultValue as? NSNumber)?.boolValue == false)
        #expect(Set(currentEntry.attributesByName.keys).subtracting(beforeEntry.attributesByName.keys) == ["isWall"])
        #expect(before.entityVersionHashesByName["RPGMapEntry"] != current.entityVersionHashesByName["RPGMapEntry"])
        #expect(before.entityVersionHashesByName["RPGMap"] == current.entityVersionHashesByName["RPGMap"])
    }

    @Test("A mapping model can be inferred for the new attribute")
    func mappingIsInferred() throws {
        let mapping = try NSMappingModel.inferredMappingModel(
            forSourceModel: Self.modelBeforeWalls(),
            destinationModel: Self.currentModel()
        )

        #expect(!mapping.entityMappings.isEmpty)
    }

    @Test("A store from before the walls opens with the migration, keeps its rooms and reads them as no walls")
    func existingStoreMigrates() throws {
        let url = try Self.temporaryStoreUrl()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let before = try Self.modelBeforeWalls()
        let current = try Self.currentModel()
        let mapId = UUID()
        let roomId = UUID()

        do {
            let coordinator = try Self.loadStore(at: url, model: before, migrate: false)
            let context = NSManagedObjectContext(.privateQueue)
            context.persistentStoreCoordinator = coordinator
            try context.performAndWait {
                let map = NSEntityDescription.insertNewObject(forEntityName: "RPGMap", into: context)
                map.setValue(mapId, forKey: "uuid")
                map.setValue("Old map", forKey: "name")
                let room = NSEntityDescription.insertNewObject(forEntityName: "RPGMapEntry", into: context)
                room.setValue(roomId, forKey: "uuid")
                room.setValue("Hall", forKey: "name")
                room.setValue(true, forKey: "isShown")
                room.setValue(map, forKey: "map")
                try context.save()
            }
            for store in coordinator.persistentStores {
                try coordinator.remove(store)
            }
        }

        // Without the migration options the current model refuses the old store.
        #expect(throws: (any Error).self) {
            _ = try Self.loadStore(at: url, model: current, migrate: false)
        }

        let coordinator = try Self.loadStore(at: url, model: current, migrate: true)
        let context = NSManagedObjectContext(.privateQueue)
        context.persistentStoreCoordinator = coordinator
        try context.performAndWait {
            let request = NSFetchRequest<NSManagedObject>(entityName: "RPGMapEntry")
            let rooms = try context.fetch(request)
            #expect(rooms.count == 1)
            let room = try #require(rooms.first)
            #expect(room.value(forKey: "uuid") as? UUID == roomId)
            #expect(room.value(forKey: "name") as? String == "Hall")
            #expect(room.value(forKey: "isShown") as? Bool == true)
            #expect(room.value(forKey: "isWall") as? Bool == false, "an old room is no wall")
            #expect((room.value(forKey: "map") as? NSManagedObject)?.value(forKey: "uuid") as? UUID == mapId)

            room.setValue(true, forKey: "isWall")
            try context.save()
            context.refreshAllObjects()
            #expect(try context.fetch(request).first?.value(forKey: "isWall") as? Bool == true)
        }
    }
}
#endif
