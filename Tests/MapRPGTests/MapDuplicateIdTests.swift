// @copyright André Trettin

#if canImport(Testing)
import CoreData
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

/// A wall piece that shares its id with another one is lost on the next change of the map.
@MainActor
struct MapDuplicateIdTests {
    @Test("Pieces of one wall never share an id, however long the wall is")
    func pieceIdsAreUnique() {
        let wall = UUID()
        let starts = stride(from: Float(0), to: 60, by: 0.05)
        let ids = starts.map { RoomScanLayout.pieceId(wall, $0) }

        #expect(Set(ids).count == ids.count)
        #expect(ids.first == wall)
        // 2.55 m along a wall gave the wall's own id, pieces 2.56 m apart the same one.
        #expect(RoomScanLayout.pieceId(wall, 2.55) != wall)
        #expect(RoomScanLayout.pieceId(wall, 1) != RoomScanLayout.pieceId(wall, 3.56))
        #expect(RoomScanLayout.pieceId(wall, 2.55) == RoomScanLayout.pieceId(wall, 2.55))
    }

    @Test("Generated places have no two entries or walls with one id", arguments: [MapGeneratorPurpose.tavern, .fortress, .caverns])
    func generatedPlacesHaveUniqueIds(purpose: MapGeneratorPurpose) {
        for seed in 1...40 {
            var settings = MapGeneratorSettings()
            settings.purpose = purpose
            settings.structure = purpose.structures[0]
            settings.roomCount = 16
            settings.seed = UInt64(seed)
            let result = MapGeneratorBuilder.generate(settings)
            let stories = RoomScanLayout.stories(of: result.plan)
            for story in result.stories {
                let plan = RoomScanPlan(
                    rooms: result.plan.rooms.filter { $0.story == story },
                    surfaces: result.plan.surfaces.filter { (stories[$0.id] ?? 0) == story },
                    furniture: result.plan.furniture.filter { $0.story == story }
                )
                let layout = RoomScanLayout(plan: plan, pixelsPerMeter: result.pixelsPerMeter)
                let entryIds = layout.mapEntries(joinsWalls: settings.structure == .cave).map(\.id)
                let wallIds = layout.mapWalls().map(\.id)
                #expect(Set(entryIds).count == entryIds.count, "seed \(seed), floor \(story)")
                #expect(Set(wallIds).count == wallIds.count, "seed \(seed), floor \(story)")
            }
        }
    }

    @Test("A map saved with a shared entry id keeps both entries")
    func savedDuplicatesAreRepaired() async throws {
        let store = try PersistentTestStore(bundles: [CoreRPG.Resources.bundle, MapRPG.Resources.bundle])
        let sut = DataController(context: store.context, token: NetworkModules.map.token)
        let shared = UUID()
        let itemId = UUID()
        let first = MapEntryModel(id: shared, name: "", content: "", coordinates: [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)], roomType: .wall)
        let second = MapEntryModel(id: shared, name: "", content: "", coordinates: [CGPoint(x: 50, y: 0), CGPoint(x: 60, y: 0)], roomType: .wall)
        let walls = [
            MapWallModel(sourceIdentifier: "roomscan:\(shared)", start: .zero, end: CGPoint(x: 10, y: 0)),
            MapWallModel(sourceIdentifier: "roomscan:\(shared)", start: CGPoint(x: 50, y: 0), end: CGPoint(x: 60, y: 0))
        ]
        try sut.replaceSync(id: itemId, with: MapModel(id: itemId, name: "Map", entries: [first, second], walls: walls))
        try await sut.save()

        let loaded = try #require(try await sut.fetch(id: itemId) as? MapModel)
        #expect(Set(loaded.entries.map(\.id)).count == 2)
        #expect(Set(loaded.walls.map(\.id)).count == 2)

        // The change that used to delete one of the two rows.
        loaded.entries[0].name = "North Wall"
        try sut.replaceSync(id: itemId, with: loaded)
        try await sut.save()

        let changed = try #require(try await sut.fetch(id: itemId) as? MapModel)
        #expect(changed.entries.count == 2)
        #expect(Set(changed.entries.map(\.id)) == Set(loaded.entries.map(\.id)))
        #expect(Set(changed.entries.compactMap(\.coordinates.first?.x)) == [0, 50])
        #expect(changed.walls.count == 2)
    }

    @Test("Walls with one id get ids of their own, the same on every device")
    func wallRepairIsDeterministic() {
        let walls = CRDTDataUpdate(wrappedValue: [
            MapWallModel(sourceIdentifier: "roomscan:a", start: .zero, end: CGPoint(x: 1, y: 0)),
            MapWallModel(sourceIdentifier: "roomscan:a", start: CGPoint(x: 2, y: 0), end: CGPoint(x: 3, y: 0)),
            MapWallModel(sourceIdentifier: "roomscan:a", start: CGPoint(x: 2, y: 0), end: CGPoint(x: 3, y: 0))
        ])

        let repaired = MapDuplicateIdRepair.repair(walls: walls)

        #expect(repaired.wrappedValue.count == 2)
        #expect(repaired.wrappedValue == MapDuplicateIdRepair.repair(walls: walls).wrappedValue)
        #expect(repaired.wrappedValue[0] == walls.wrappedValue[0])
        #expect(repaired.wrappedValue[1].id != repaired.wrappedValue[0].id)
        #expect(repaired.update == walls.update)
    }
}
#endif
