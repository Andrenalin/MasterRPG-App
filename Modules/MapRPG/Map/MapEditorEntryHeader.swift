// @copyright André Trettin

import CoreRPG
import Foundation

/// The entries of one type the map editor walks through with Previous and Next, and what its header says about them.
/// The type is the one chosen in the Draw menu: rooms, walls, doors or windows.
@MainActor
enum MapEditorEntryHeader {
    /// The entries of the type, in the order of the map.
    static func entries(in map: MapModel, type: MapRoomType) -> [MapEntryModel] {
        // The cover tile is no entry of the map: its stand-in is there once it has points.
        if type == .cover {
            return map.displayConfig.tileCoordinates.isEmpty ? [] : [.cover(of: map.displayConfig)]
        }
        return map.entries.filter { $0.roomType == type }
    }

    /// The header's second line. Without an entry being edited it counts the entries of the type ("23 Entries", "4 Walls");
    /// with one it names it and its place ("Kitchen 1/23", "Wall 2/4"). A wall, door or window has no name of its own, so
    /// its type stands in.
    /// - Parameter tileCount: the map tiles, which are no entries.
    static func subtitle(in map: MapModel, type: MapRoomType, entryId: UUID?, tileCount: Int = 0) -> String {
        if type == .tile { return count(tileCount, of: type) }
        let entries = entries(in: map, type: type)
        guard let entryId, let index = entries.firstIndex(where: { $0.id == entryId }) else {
            return count(entries.count, of: type)
        }
        let name = entries[index].name
        let label = name.isEmpty ? typeName(type) : name
        return "\(label) \(index + 1)/\(entries.count)"
    }

    private static func count(_ count: Int, of type: MapRoomType) -> String {
        switch type {
        case .room, .hexGrid: String(localized: "\(count) Entries", bundle: .module)
        case .fill: String(localized: "\(count) Fills", bundle: .module)
        case .wall: String(localized: "\(count) Walls", bundle: .module)
        case .door: String(localized: "\(count) Doors", bundle: .module)
        case .window: String(localized: "\(count) Windows", bundle: .module)
        case .furniture: String(localized: "\(count) Furniture", bundle: .module)
        case .cover: String(localized: "\(count) Cover Tiles", bundle: .module)
        case .tile: String(localized: "\(count) Map Tiles", bundle: .module)
        }
    }

    /// The singular name of a type.
    static func typeName(_ type: MapRoomType) -> String {
        switch type {
        case .room, .hexGrid: String(localized: "Room", bundle: .module)
        case .fill: String(localized: "Fill", bundle: .module)
        case .wall: String(localized: "Wall", bundle: .module)
        case .door: String(localized: "Door", bundle: .module)
        case .window: String(localized: "Window", bundle: .module)
        case .furniture: String(localized: "Furniture", bundle: .module)
        case .cover: String(localized: "Cover Tile", bundle: .module)
        case .tile: String(localized: "Map Tile", bundle: .module)
        }
    }
}
