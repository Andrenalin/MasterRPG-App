// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import MapRPG

/// A Solo Game's rooms as entries of the Adventure.
@MainActor
@Suite("Solo Game room entries")
struct SoloRoomEntryTests {
    private let mapId = UUID()
    private let roomId = UUID()

    @Test("A room's entry is no step of the story; its text is kept for the room")
    func roomEntry() throws {
        let adventureId = UUID(), endId = UUID()
        let start = AdventureEntryModel(
            id: UUID(), name: "Start",
            content: "A bell rings.\n\n→ " + LinkBuilder.markdown(name: "Go", module: .adventure, itemId: adventureId, entryId: endId)
        )
        let room = AdventureEntryModel(
            id: UUID(), name: "Inn – Taproom",
            content: "🚪 " + LinkBuilder.markdown(name: "Taproom", module: .map, itemId: mapId, entryId: roomId)
                + "\n\nA warm room.\n\n🔍 A silver coin."
        )
        let end = AdventureEntryModel(id: endId, name: "End", content: "Done.")

        let tree = try #require(CoMasterTree(title: "Bells", entries: [start, room, end]))

        #expect(tree.node(room.id) == nil)
        #expect(tree.rooms[roomId] == "A warm room.\n\n🔍 A silver coin.")
        #expect(CoMasterRoomActions(content: try #require(tree.rooms[roomId])).search == "A silver coin.")
    }

    @Test("A generated Solo Game has an entry for every room, linked from the Map")
    func generated() async throws {
        let root = try await MockRoot.importTestData()
        var settings = AdventureGeneratorSettings()
        settings.size = .small
        settings.coMaster = CoMasterSettings()

        let id = try await root.generateAdventure(
            outline: AdventureGeneratorTests.outline(), settings: settings, writers: AdventureGeneratorTests.writers()
        ) { _ in }.adventureId

        let adventure = try #require(root.itemController.itemSync(for: id))
        let tree = try #require(root.coMasterTree(for: id))
        let roomEntries = adventure.entries.filter { $0.content.hasPrefix(CoMasterTree.roomMarker) }
        #expect(!roomEntries.isEmpty)
        #expect(tree.rooms.count == roomEntries.count)
        let entry = try #require(roomEntries.first)
        // The room entries follow the step of their place, whose first Map is that of the place.
        let mapId = try #require(tree.allNodes.first { $0.name == "Place 1" }?.mapIds.first)
        let map = try #require(root.mapRoot.itemControllable.itemSync(for: mapId) as? MapModel)
        #expect(map.entries.contains { $0.content.contains(entry.id.uuidString) })
    }
}
#endif
