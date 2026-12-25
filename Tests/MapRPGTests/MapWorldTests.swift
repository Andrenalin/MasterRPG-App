// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

@Suite("World of a story")
struct MapWorldTests {
    private static func request(places count: Int, seed: UInt64 = 11) -> MapWorldRequest {
        MapWorldRequest(
            regionName: "The Vale", regionSummary: "A green valley.",
            places: (1...count).map { MapWorldRequest.Place(name: "Place \($0)", summary: "Summary \($0).") },
            period: .fantasy, seed: seed, languageCode: "en"
        )
    }

    @Test("Every place gets a village of its own with a building that opens it", arguments: [1, 3, 6])
    func plans(count: Int) async throws {
        let plan = try #require(await MapWorldBuilder.plan(Self.request(places: count)))

        #expect(plan.sites.count == count)
        #expect(Set(plan.sites.map(\.villageName)).count == count)
        #expect(Set(plan.sites.map(\.villageMapId)).count == count)
        for (index, site) in plan.sites.enumerated() {
            #expect(site.villageMapId == MapDrilldownId.village(anchorId: site.regionRoomId))
            #expect(site.placeMapId == MapDrilldownId.building(mapId: site.villageMapId, entryId: site.placeRoomId))
            #expect(site.innRoomId != site.placeRoomId)
            #expect(plan.villages[index].places.contains { $0.id == site.placeRoomId })
        }
    }

    @Test("Without places there is no world")
    func nothing() async {
        let request = MapWorldRequest(regionName: "R", regionSummary: "", places: [], period: .fantasy, seed: 1, languageCode: "en")
        #expect(await MapWorldBuilder.plan(request) == nil)
    }

    @Test("The saved region links to the villages and each village to its place")
    @MainActor
    func saves() async throws {
        let plan = try #require(await MapWorldBuilder.plan(Self.request(places: 2)))
        let root = MapRootModel.previewFixture(models: [])

        let saved = try #require(await root.saveWorld(
            plan, pictureStore: MapRootModel.GeneratedPictureStore(add: { _, _ in UUID() }, remove: { _ in })
        ))

        #expect(saved.mapIds == [plan.regionMapId] + plan.sites.map(\.villageMapId))
        #expect(saved.photoIds.count == 3)
        let region = try #require(root.itemController.itemSync(for: plan.regionMapId) as? MapModel)
        for site in plan.sites {
            let room = try #require(region.entries.first { $0.id == site.regionRoomId })
            #expect(room.content.contains(site.villageMapId.uuidString))
            let village = try #require(root.itemController.itemSync(for: site.villageMapId) as? MapModel)
            let building = try #require(village.entries.first { $0.id == site.placeRoomId })
            #expect(building.content.contains(site.placeMapId.uuidString))
            #expect(village.generation?.parentMapId == plan.regionMapId)
        }
        #expect(region.entries.contains { $0.isHexGrid })

        // Travelling from the first village to the second shows the ground on the way and around the goal.
        let arrived = MapHexTravel.cells(toReveal: region.entries, from: nil, to: plan.sites[1].regionRoomId)
        let travelled = MapHexTravel.cells(toReveal: region.entries, from: plan.sites[0].regionRoomId, to: plan.sites[1].regionRoomId)
        #expect(!arrived.isEmpty)
        #expect(travelled.count > arrived.count)
        #expect(Set(arrived).isSubset(of: travelled))
        #expect(travelled.count < region.entries.filter(\.isHexGrid).count, "not the whole region")
        let village = try #require(root.itemController.itemSync(for: plan.sites[0].villageMapId) as? MapModel)
        let inVillage = MapHexTravel.cells(toReveal: village.entries, from: nil, to: plan.sites[0].innRoomId)
        #expect(inVillage.isEmpty, "a village has no hexes")
    }
}
#endif
