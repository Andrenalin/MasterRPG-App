// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

/// CODE_AUDIT_32 §8.4: the "Shown" switch of a room's row outside the editor saves the map.
@MainActor
@Suite("Code audit 32 interface: maps")
struct CodeAudit32MapInterfaceTests {
    @Test("Showing a room from its row is stored with the map")
    func roomShownFromRow() async throws {
        let root = try await MockRoot.emptyRoot()
        let mapId = await root.itemController.addNew(type: .item)
        let room = MapEntryModel(
            id: UUID(), name: "Hall", content: "",
            coordinates: [.zero, CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100)]
        )
        let map = try #require(root.editController.editModel(for: mapId))
        map.entries = [room]
        root.editController.save(updated: map, message: "Add room", forceSave: false)
        let wasShown = try #require(root.itemController.itemSync(for: mapId)?.entries.first).isShown

        root.editController.setRoomShown(!wasShown, entryId: room.id, itemId: mapId)

        #expect(root.itemController.itemSync(for: mapId)?.entries.first?.isShown == !wasShown)
    }
}
#endif
