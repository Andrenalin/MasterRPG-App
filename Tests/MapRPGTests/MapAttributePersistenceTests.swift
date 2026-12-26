// @copyright André Trettin

#if canImport(Testing)
import CoreData
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

/// The attributes of a Map that only JSON and copy tests knew: a dropped line of the store mapping loses them at the
/// next launch and on every other device.
@MainActor
struct MapAttributePersistenceTests {
    private struct Fixture {
        let mapId = UUID()
        let sceneId = UUID()
        let textureId = UUID()
        let pinId = UUID()
        let entryId = UUID()

        @MainActor var map: MapModel {
            let pin = MapPinModel(id: pinId, name: "Torchbearer", lightRadius: 9, vision: .dark)
            let chest = MapEntryModel(
                id: entryId, name: "Chest", content: "", coordinates: [CGPoint(x: 1, y: 2), CGPoint(x: 3, y: 4), CGPoint(x: 5, y: 6)],
                roomType: .furniture, textureId: textureId, standingHeight: 1.5, standingBase: 0.5, furnitureKind: .chest, isShown: true
            )
            var flashlight = MapFlashlight(isOn: true)
            flashlight.explore([CGPoint(x: 0, y: 0), CGPoint(x: 400, y: 0), CGPoint(x: 400, y: 400)], canvas: CGSize(width: 1200, height: 800))
            let map = MapModel(id: mapId, name: "Vault", entries: [chest], mapPins: [pin])
            map.sceneObjectId = sceneId
            map.isSceneOnTable = true
            map.pixelsPerMeter = 42.5
            map.flashlight = flashlight
            return map
        }
    }

    private func expectSame(_ loaded: MapModel, _ expected: MapModel, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let pin = try #require(loaded.mapPins.first, sourceLocation: sourceLocation)
        let expectedPin = try #require(expected.mapPins.first, sourceLocation: sourceLocation)
        #expect(pin.lightRadius == expectedPin.lightRadius, sourceLocation: sourceLocation)
        #expect(pin.vision == expectedPin.vision, sourceLocation: sourceLocation)
        let entry = try #require(loaded.entries.first, sourceLocation: sourceLocation)
        let expectedEntry = try #require(expected.entries.first, sourceLocation: sourceLocation)
        #expect(entry.furnitureKind == expectedEntry.furnitureKind, sourceLocation: sourceLocation)
        #expect(entry.textureId == expectedEntry.textureId, sourceLocation: sourceLocation)
        #expect(entry.standingHeight == expectedEntry.standingHeight, sourceLocation: sourceLocation)
        #expect(entry.standingBase == expectedEntry.standingBase, sourceLocation: sourceLocation)
        #expect(loaded.sceneObjectId == expected.sceneObjectId, sourceLocation: sourceLocation)
        #expect(loaded.isSceneOnTable == expected.isSceneOnTable, sourceLocation: sourceLocation)
        #expect(loaded.pixelsPerMeter == expected.pixelsPerMeter, sourceLocation: sourceLocation)
        #expect(loaded.flashlight == expected.flashlight, sourceLocation: sourceLocation)
    }

    @Test("New Map attributes are saved, fetched and cleared again")
    func attributesSurviveTheStore() async throws {
        let store = try PersistentTestStore(bundles: [CoreRPG.Resources.bundle, MapRPG.Resources.bundle])
        let sut = DataController(context: store.context, token: NetworkModules.map.token)
        let fixture = Fixture()
        let map = fixture.map
        try #require(map.flashlight?.explored.isEmpty == false)

        try sut.replaceSync(id: fixture.mapId, with: map)
        try await sut.save()
        let loaded = try #require(try await sut.fetch(id: fixture.mapId) as? MapModel)
        try expectSame(loaded, map)

        var pins = loaded.mapPins
        pins[0].lightRadius = nil
        pins[0].vision = nil
        loaded.mapPins = pins
        var entries = loaded.entries
        entries[0].furnitureKind = nil
        entries[0].textureId = nil
        entries[0].standingHeight = nil
        entries[0].standingBase = nil
        loaded.entries = entries
        loaded.sceneObjectId = nil
        loaded.isSceneOnTable = false
        loaded.pixelsPerMeter = 0
        loaded.flashlight = nil
        try sut.replaceSync(id: fixture.mapId, with: loaded)
        try await sut.save()

        let cleared = try #require(try await sut.fetch(id: fixture.mapId) as? MapModel)
        try expectSame(cleared, loaded)
        #expect(cleared.mapPins.first?.lightRadius == nil)
        #expect(cleared.flashlight == nil)
    }

    @Test("New Map attributes travel in the package form")
    func attributesSurviveThePackage() throws {
        let map = Fixture().map

        let decoded = try JSONDecoder().decode(MapModel.self, from: JSONEncoder().encode(map))

        try expectSame(decoded, map)
    }
}
#endif
