// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

/// Co-Master game: a staircase room links to the stairs of the other floor, and that link loads the floor.
@Suite("Map stair link")
struct MapStairLinkTests {
    private let here = UUID()
    private let there = UUID()
    private let stairs = UUID()

    private func room(content: String) -> MapEntryModel {
        MapEntryModel(id: UUID(), name: "Stairs", content: content, coordinates: [.zero, CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10)])
    }

    @Test("The link to a room of another map is the way up or down")
    func destination() {
        let link = LinkBuilder.markdown(name: "Cellar", module: .map, itemId: there, entryId: stairs)
        let result = MapStairLink.destination(of: room(content: "Narrow steps.\n\(link)"), leaving: here)
        #expect(result == MapStairLink.Destination(mapId: there, roomId: stairs))
    }

    @Test("A link to the map the room is on, to another module, or to no room is no staircase")
    func notAStaircase() {
        let sameMap = LinkBuilder.markdown(name: "Hall", module: .map, itemId: here, entryId: stairs)
        let character = LinkBuilder.markdown(name: "Goblin", module: .value, itemId: there, entryId: stairs)
        let wholeMap = LinkBuilder.markdown(name: "Cellar", module: .map, itemId: there)
        for content in ["", "Just a room.", sameMap, character, wholeMap, "[web](https://example.com/a/b/c/d/e)"] {
            #expect(MapStairLink.destination(of: room(content: content), leaving: here) == nil, "\(content)")
        }
    }

    @Test("Of two links the first one that leaves the map counts")
    func firstLeaving() {
        let sameMap = LinkBuilder.markdown(name: "Hall", module: .map, itemId: here, entryId: UUID())
        let other = LinkBuilder.markdown(name: "Cellar", module: .map, itemId: there, entryId: stairs)
        #expect(MapStairLink.destination(in: sameMap + " " + other, leaving: here)?.mapId == there)
    }

    @Test("Only a room can be a staircase")
    func onlyRooms() {
        let link = LinkBuilder.markdown(name: "Cellar", module: .map, itemId: there, entryId: stairs)
        var door = room(content: link)
        door.roomType = .door
        #expect(MapStairLink.destination(of: door, leaving: here) == nil)
    }
}
