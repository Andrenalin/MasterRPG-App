// @copyright André Trettin

#if !os(tvOS) && canImport(Testing)
import CoreRPG
import Foundation
import simd
import Testing

@testable import MapRPG

/// Saving a scanned building, and a generated world that cannot be saved whole.
@Suite("Map saves and their failure")
@MainActor
struct MapSaveRollbackTests {
    private func outcome(_ plan: RoomScanPlan) throws -> RoomScanOutcome {
        let folder = URL.temporaryDirectory.appending(path: "Scan-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model = folder.appending(path: "rooms.usdz")
        try Data("usdz".utf8).write(to: model)
        return RoomScanOutcome(plan: plan, modelUrl: model, roomCount: plan.rooms.count, floorTexture: nil)
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    @Test("A scan becomes a Map with its rooms, walls and picture, and the scan's folder is removed")
    func savesScan() async throws {
        let roomId = UUID(), wallId = UUID()
        let plan = RoomScanPlan(
            rooms: [.init(id: roomId, name: "Hall", story: 0, outline: [SIMD2(0, 0), SIMD2(4, 0), SIMD2(4, 3), SIMD2(0, 3)])],
            surfaces: [.init(id: wallId, kind: .wall, parentId: nil, start: SIMD2(0, 0), end: SIMD2(4, 0), bottom: 0, top: 2.5)]
        )
        let root = MapRootModel.previewFixture(models: [])
        let scan = try outcome(plan)
        let layout = RoomScanLayout(plan: plan)

        let id = try #require(await root.saveScannedMap(scan, name: "Office"))

        let map = try #require(root.itemController.itemSync(for: id, noGame: true))
        #expect(map.name == "Office")
        #expect(map.entries.map(\.name) == layout.mapEntries().map(\.name))
        #expect(map.walls.count == layout.mapWalls().count)
        #expect(map.width == layout.canvasSize.width)
        #expect(map.height == layout.canvasSize.height)
        #expect(map.pixelsPerMeter == Double(layout.pixelsPerMeter))
        #expect(map.photoId != nil)
        #expect(!exists(scan.modelUrl.deletingLastPathComponent()))
    }

    @Test("A world whose village cannot be saved leaves no Map and no picture behind")
    func worldRollsBack() async throws {
        let places = [
            MapWorldRequest.Place(name: "Oakford", summary: "A village."),
            MapWorldRequest.Place(name: "Ashby", summary: "A hamlet.")
        ]
        let request = MapWorldRequest(regionName: "Vale", regionSummary: "Hills.", places: places, period: .fantasy, seed: 7, languageCode: "en")
        let plan = try #require(await MapWorldBuilder.plan(request))
        let root = MapRootModel.previewFixture(models: [])
        var added: [UUID] = []
        var removed: [UUID] = []
        // The region gets its picture, the first village none.
        let store = MapRootModel.GeneratedPictureStore(
            add: { _, _ in
                guard added.isEmpty else { return nil }
                added.append(UUID())
                return added.last
            },
            remove: { removed.append($0) }
        )

        #expect(await root.saveWorld(plan, pictureStore: store) == nil)

        #expect(added.count == 1)
        #expect(removed == added)
        #expect(root.itemController.itemSync(for: plan.regionMapId, noGame: true) == nil)
    }
}
#endif
