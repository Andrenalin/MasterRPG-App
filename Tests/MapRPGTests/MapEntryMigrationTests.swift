// @copyright André Trettin

#if canImport(Testing)
import CoreData
import Foundation
import Testing

@testable import MapRPG

/// A room (`RPGMapEntry`) gained `roomType`, an Integer 16 with the default 0 (a room), and `textureId`, an optional UUID. They are added to the model
/// in place; a store written before must open with the lightweight migration the persistence
/// controllers switch on and read every old room as a room. The hex grid flag stays beside it, and the
/// data controller reads a flagged entry as a hex grid cell. The old schema is the current model
/// without the attribute.
@Suite("Map entry migration")
struct MapEntryMigrationTests {
    private static func currentModel() throws -> NSManagedObjectModel {
        let momd = try #require(MapRPG.Resources.bundle.url(forResource: "Model", withExtension: "momd"))
        let url = momd.appending(path: "RPGMap.mom")
        return try #require(NSManagedObjectModel(contentsOf: url))
    }

    private static func modelBeforeRoomType() throws -> NSManagedObjectModel {
        let model = try #require(currentModel().copy() as? NSManagedObjectModel)
        let entry = try #require(model.entitiesByName["RPGMapEntry"])
        entry.properties = entry.properties.filter { !["roomType", "textureId"].contains($0.name) }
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

    @Test("The room type is an Integer 16 that defaults to a room, and the only difference to the schema before it")
    func onlyTheRoomTypeIsNew() throws {
        let before = try Self.modelBeforeRoomType()
        let current = try Self.currentModel()
        let beforeEntry = try #require(before.entitiesByName["RPGMapEntry"])
        let currentEntry = try #require(current.entitiesByName["RPGMapEntry"])
        let attribute = try #require(currentEntry.attributesByName["roomType"])

        #expect(attribute.attributeType == .integer16AttributeType)
        #expect(!attribute.isOptional)
        #expect((attribute.defaultValue as? NSNumber)?.intValue == MapRoomType.room.rawValue)
        let texture = try #require(currentEntry.attributesByName["textureId"])
        #expect(texture.attributeType == .UUIDAttributeType)
        #expect(texture.isOptional, "an old entry has no texture")
        #expect(Set(currentEntry.attributesByName.keys).subtracting(beforeEntry.attributesByName.keys) == ["roomType", "textureId"])
        #expect(currentEntry.attributesByName["isHexGrid"] != nil, "the flag stays, older versions read it")
        #expect(currentEntry.attributesByName["isWall"] == nil)
        #expect(before.entityVersionHashesByName["RPGMapEntry"] != current.entityVersionHashesByName["RPGMapEntry"])
        #expect(before.entityVersionHashesByName["RPGMap"] == current.entityVersionHashesByName["RPGMap"])
    }

    @Test("A mapping model can be inferred for the new attribute")
    func mappingIsInferred() throws {
        let mapping = try NSMappingModel.inferredMappingModel(
            forSourceModel: Self.modelBeforeRoomType(),
            destinationModel: Self.currentModel()
        )

        #expect(!mapping.entityMappings.isEmpty)
    }

    @Test("A store from before the room type opens with the migration, keeps its rooms and reads them as rooms")
    func existingStoreMigrates() throws {
        let url = try Self.temporaryStoreUrl()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let before = try Self.modelBeforeRoomType()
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
            #expect(room.value(forKey: "roomType") as? Int16 == Int16(MapRoomType.room.rawValue), "an old room is a room")
            #expect((room.value(forKey: "map") as? NSManagedObject)?.value(forKey: "uuid") as? UUID == mapId)

            room.setValue(Int16(MapRoomType.wall.rawValue), forKey: "roomType")
            try context.save()
            context.refreshAllObjects()
            #expect(try context.fetch(request).first?.value(forKey: "roomType") as? Int16 == Int16(MapRoomType.wall.rawValue))
        }
    }
}
#endif
