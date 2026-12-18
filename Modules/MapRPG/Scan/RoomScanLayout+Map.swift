// @copyright André Trettin

import CoreGraphics
import Foundation

extension RoomScanLayout {
    /// The rooms of the scan as map areas. They start hidden, like the rooms of any new map: the game master reveals them.
    func mapEntries() -> [MapEntryModel] {
        rooms.enumerated().map { index, room in
            let name = room.name.isEmpty ? String(localized: "Room \(index + 1)", bundle: .module) : room.name
            return MapEntryModel(id: room.id, name: name, content: "", coordinates: room.outline)
        }
    }

    /// The walls, doors and windows of the scan as map walls. The same scan gives the same ids.
    func mapWalls() -> [MapWallModel] {
        pieces.map { piece in
            let source = "roomscan:\(piece.id.uuidString)"
            var wall = MapWallModel(
                sourceIdentifier: source,
                start: piece.start,
                end: piece.end,
                minimumElevation: piece.bottom,
                maximumElevation: piece.top
            )
            switch piece.kind {
            case .wall, .opening:
                break
            case .door:
                wall.doorType = .door
                wall.doorState = .closed
            case .window:
                // A window stops a step but not the view.
                wall.sightRestriction = .none
            }
            return wall
        }
    }
}
