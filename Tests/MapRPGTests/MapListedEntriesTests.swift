// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

/// A map's lists show its rooms only: hex cells, walls and the other drawn entries are no rows.
@MainActor
@Suite("Entries a map lists")
struct MapListedEntriesTests {
    private func entry(_ name: String, type: MapRoomType) -> MapEntryModel {
        MapEntryModel(id: UUID(), name: name, content: "", coordinates: [.zero, CGPoint(x: 10, y: 0), CGPoint(x: 0, y: 10)], roomType: type)
    }

    @Test("Only a room is listed", arguments: MapRoomType.allCases)
    func onlyRoomsAreListed(type: MapRoomType) {
        #expect(entry("Entry", type: type).isListed == (type == .room))
    }

    @Test("Expanding and searching a map leaves its hex cells and walls out")
    func listsLeaveHexCellsOut() async throws {
        let root = try await MockRoot.importTestData()
        let room = entry("Cellar 1", type: .room)
        let hexMap = MapModel(id: UUID(), name: "Wilds", entries: [entry("Cellar 2", type: .hexGrid), entry("Cellar 3", type: .wall)])
        let mixed = MapModel(id: UUID(), name: "Keep", entries: [room, entry("Cellar 4", type: .hexGrid)])
        for model in [hexMap, mixed] {
            root.itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        }
        let search = SearchController(itemController: root.itemController)
        let list = SearchLinkController(
            searchController: search,
            searchModel: root.searchModel.newSearchModel,
            listDisplayModel: ListDisplayModel()
        )

        #expect(list.syncExpandResults(focusId: mixed.id).map(\.entryId) == [room.id])
        #expect(list.syncExpandResults(focusId: hexMap.id).isEmpty)

        let all = await list.results(text: "")
        #expect(all.first { $0.itemId == hexMap.id }?.canOpen == false)
        #expect(all.first { $0.itemId == mixed.id }?.canOpen == true)

        let found = await list.results(text: "Cellar")
        #expect(found.flatMap(\.children).compactMap(\.entryId) == [room.id])
        try await MockRoot.resetTestData(for: root)
    }
}
#endif
