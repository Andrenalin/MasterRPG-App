// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG
@testable import MapRPG

@Suite("Ways over stairs and out of houses and villages")
@MainActor
struct MapWayTests {
    private static let pictureStore = MapRootModel.GeneratedPictureStore(add: { _, _ in UUID() }, remove: { _ in })

    /// A generated house of `floors` floors, saved as opened from `parentId`.
    private static func house(floors: Int, parentId: UUID?, in root: MapRootModel) async throws -> [MapModel] {
        var settings = MapGeneratorSettings()
        settings.structure = .building
        settings.roomCount = 12
        settings.floors = floors
        settings.seed = 7
        let result = MapGeneratorBuilder.generate(settings.normalized())
        let saved = try #require(await root.saveGeneratedPlace(result, pictureStore: pictureStore, parentMapId: parentId))
        return try saved.mapIds.map { try #require(root.itemController.itemSync(for: $0)) }
    }

    private static func room(_ name: String, at origin: CGPoint, content: String = "", id: UUID = UUID()) -> MapEntryModel {
        MapEntryModel(id: id, name: name, content: content, coordinates: [
            origin, CGPoint(x: origin.x + 100, y: origin.y), CGPoint(x: origin.x + 100, y: origin.y + 300),
            CGPoint(x: origin.x, y: origin.y + 300)
        ])
    }

    @Test("The stairs of one floor lead to the other floor and back; the way out is at the entrance only")
    func floors() async throws {
        let root = try await MockRoot.emptyRoot()
        let village = MapModel(id: UUID(), name: "Village", category: .map)
        root.itemController.replace(model: village, isInsert: true)
        let maps = try await Self.house(floors: 2, parentId: village.id, in: root)
        try #require(maps.count > 1)
        let ground = maps[0]

        let ways = root.wayStops(of: ground).flatMap(\.ways)
        let upstairs = ways.filter { !$0.isBack }
        #expect(!upstairs.isEmpty)
        #expect(upstairs.allSatisfy { way in maps.dropFirst().contains { $0.id == way.mapId } })
        #expect(ways.filter(\.isBack).map(\.mapId) == [village.id])
        // The entrance is stored, and is the room the numbers start at.
        #expect(ground.entranceRoom?.name.hasPrefix("1. ") == true)

        let upper = maps[1]
        let upperWays = root.wayStops(of: upper).flatMap(\.ways)
        #expect(upperWays.contains { $0.mapId == ground.id })
        #expect(upperWays.allSatisfy { !$0.isBack })

        // A stair way ends in a room of the floor it leads to.
        let way = try #require(upstairs.first)
        guard case let .stairs(roomId) = way.kind else {
            Issue.record("not stairs")
            return
        }
        let target = try #require(maps.first { $0.id == way.mapId })
        #expect(target.entries.contains { $0.id == roomId })
    }

    @Test("A map made before the entrance was stored has its way out at room 1")
    func storedBefore() {
        let map = MapModel(id: UUID(), name: "Mill", category: .building, entries: [
            Self.room("2. Kitchen", at: .zero), Self.room("1. Hall", at: CGPoint(x: 200, y: 50))
        ])
        #expect(map.wayStops(back: UUID()) { _ in "Village" }.isEmpty)

        map.generation = MapGeneratorRecord(parentMapId: UUID(), place: MapGeneratorSettings())
        let stops = map.wayStops(back: UUID()) { _ in "Village" }

        #expect(stops.map(\.point) == [CGPoint(x: 250, y: 50)])
        #expect(stops.first?.ways.map(\.isBack) == [true])
    }

    @Test("Stairs up and down in one room are two buttons at one spot")
    func twoWaysAtOneRoom() {
        let up = LinkBuilder.markdown(name: "Up", module: .map, itemId: UUID(), entryId: UUID())
        let down = LinkBuilder.markdown(name: "Down", module: .map, itemId: UUID(), entryId: UUID())
        let map = MapModel(id: UUID(), name: "Tower – Ground", category: .building, entries: [
            Self.room("1. Stairs", at: .zero, content: up + "\n" + down)
        ])

        let stops = map.wayStops(back: nil) { _ in "Tower – Cellar" }

        #expect(stops.count == 1)
        #expect(stops.first?.ways.map(\.title) == ["Cellar", "Cellar"])
        #expect(stops.first?.isHidden == true)
    }

    @Test("Stairs to a map that is gone have no button")
    func missingMap() {
        let link = LinkBuilder.markdown(name: "Cellar", module: .map, itemId: UUID(), entryId: UUID())
        let map = MapModel(id: UUID(), name: "Mill", category: .building, entries: [Self.room("Stairs", at: .zero, content: link)])

        #expect(map.wayStops(back: nil) { _ in nil }.isEmpty)
    }

    @Test("Only the floors of one place lose their common name")
    func shortNames() {
        #expect(MapModel.shortName("Mill – Cellar", beside: "Mill – Ground Floor") == "Cellar")
        #expect(MapModel.shortName("Inn – Cellar", beside: "Mill – Ground Floor") == "Inn – Cellar")
        #expect(MapModel.shortName("Cellar", beside: "Mill") == "Cellar")
    }

    @Test("A village is left where its record says, and at the bottom when it says nothing")
    func villageWayOut() {
        let map = MapModel(id: UUID(), name: "Village", category: .map)
        map.width = 1000
        map.height = 800
        map.generation = MapGeneratorRecord(settlement: MapSettlementRecord(settings: MapSettlementSettings()))

        #expect(map.wayStops(back: UUID()) { _ in "Land" }.map(\.point) == [CGPoint(x: 500, y: 752)])

        map.generation?.entrancePoint = CGPoint(x: 0.1, y: 0.5)
        #expect(map.wayStops(back: UUID()) { _ in "Land" }.map(\.point) == [CGPoint(x: 100, y: 400)])
    }

    @Test("The entrance is kept when the record is stored and merged")
    func recordKeepsTheEntrance() throws {
        var record = MapGeneratorRecord(place: MapGeneratorSettings())
        record.entranceRoomId = UUID()
        record.entrancePoint = CGPoint(x: 0.5, y: 0.9)

        let read = try #require(MapGeneratorRecord(storedData: record.storedData))

        #expect(read.entranceRoomId == record.entranceRoomId)
        #expect(read.entrancePoint == record.entrancePoint)
        #expect(record.merged(local: MapGeneratorRecord()).entranceRoomId == record.entranceRoomId)
    }

    @Test("Arriving pins all stand inside the room, a narrow one too", arguments: [
        CGRect(x: 0, y: 0, width: 300, height: 200), CGRect(x: 50, y: 20, width: 60, height: 240),
        CGRect(x: 0, y: 0, width: 40, height: 40)
    ])
    func gathered(bounds: CGRect) {
        let pins = (0..<6).map { MapPinModel(id: UUID(), name: "\($0)") }

        let spots = MapPinPlacement.gathered(pins, in: bounds, pinScale: 1)

        #expect(spots.count == 6)
        #expect(spots.allSatisfy { bounds.contains($0) })
    }

    @Test("Taking stairs in a game shows the other floor, reveals the room and puts the players in it")
    func arriving() async throws {
        let root = try await MockRoot.emptyRoot()
        let stairsId = UUID()
        let cellar = MapModel(id: UUID(), name: "Mill – Cellar", category: .dungeon, entries: [
            Self.room("Cave", at: .zero), Self.room("Stairs", at: CGPoint(x: 500, y: 100), id: stairsId)
        ])
        cellar.width = 1000
        cellar.height = 800
        root.itemController.replace(model: cellar, isInsert: true)
        let characterId = UUID()
        root.characterRoot.itemController.replace(model: ValueModel(id: characterId, name: "Anna"), isInsert: true)
        let player = PlayerGameModel(id: UUID(), type: .player, name: "Anna", characterId: characterId)
        root.gameController.resetPlayerPins(for: [player])
        let model = MapDrilldownModel(root: root)

        await model.openInGame(MapDrilldownModel.Request(mapId: cellar.id, roomId: stairsId)) { _ in }

        let map = root.gameController.gameItem(for: cellar.id)
        #expect(map.entries.first { $0.id == stairsId }?.isShown == true)
        let pin = try #require(map.mapPins.first { $0.isPlayer })
        #expect(CGRect(x: 500, y: 100, width: 100, height: 300).contains(pin.location))
    }

    @Test("Leaving a house finds its building on the village map")
    func leaving() {
        let root = MapRootModel.previewFixture(models: [])
        let buildingId = UUID()
        let village = MapModel(id: UUID(), name: "Village", category: .map, entries: [Self.room("Inn", at: .zero)])
        village.generation = MapGeneratorRecord(links: ["room:\(village.entries[0].id.uuidString)": buildingId])
        village.terrain = .flat(buildings: [
            MapTerrainBuilding(x: 0.5, y: 0.5, width: 0.1, depth: 0.1, angle: 0, height: 0.05, roof: 0, wallColor: 0, roofColor: 0)
        ])
        let model = MapDrilldownModel(root: root)

        #expect(model.room(leadingTo: buildingId, on: village) == village.entries[0].id)
        #expect(model.room(leadingTo: UUID(), on: village) == nil)
    }
}
#endif
