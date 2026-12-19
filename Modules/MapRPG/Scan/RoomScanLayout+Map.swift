// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

extension RoomScanLayout {
    /// How thick the wall and door entries are drawn, in meters: a scanned wall has no thickness of its own.
    static let structureThickness: CGFloat = 0.15

    /// The scan as map entries with coordinates: the rooms (their floor outlines), then the walls, doors and windows as thin
    /// polygons along the line the scan found. They all start hidden, like the rooms of any new map: the game master reveals
    /// the rooms. Walls, doors and windows are no rooms and stay out of the room list, the fog and the sheets.
    func mapEntries() -> [MapEntryModel] {
        let roomEntries = rooms.enumerated().map { index, room in
            let name = room.name.isEmpty ? String(localized: "Room \(index + 1)", bundle: .module) : room.name
            return MapEntryModel(id: room.id, name: name, content: "", coordinates: room.outline)
        }
        let structureEntries = pieces.compactMap { piece -> MapEntryModel? in
            let outline = polygon(of: piece)
            guard outline.count == 4 else { return nil }
            return MapEntryModel(
                id: piece.id,
                name: "",
                content: "",
                coordinates: outline,
                roomType: Self.roomType(of: piece.kind),
                standingHeight: Self.structureHeight(of: piece, pixelsPerMeter: pixelsPerMeter),
                standingBase: Self.structureBase(of: piece, pixelsPerMeter: pixelsPerMeter),
                displayState: DisplayStateMask.groupHidden.rawValue
            )
        }
        return roomEntries + structureEntries + furnitureEntries()
    }

    /// The furniture as entries: the rectangle around each piece, its kind, its texture from the app and its height. Like
    /// the walls they start hidden and are no rooms.
    func furnitureEntries() -> [MapEntryModel] {
        furniture.map { item in
            MapEntryModel(
                id: item.id,
                name: String(localized: item.kind.title),
                content: "",
                coordinates: MapFurnitureShape.footprint(center: item.center, width: item.width, depth: item.depth, angle: item.angle),
                roomType: .furniture,
                textureId: MapSystemTexture.id(of: item.texture),
                standingHeight: Double(item.height),
                furnitureKind: item.kind,
                displayState: DisplayStateMask.groupHidden.rawValue
            )
        }
    }

    /// How high the top of a scanned piece is above the floor, in map units: a wall's height, and for a door or window the
    /// top of its opening (the wall above it and the sill below it are the table's to fill). `nil` for a piece without a
    /// height, which takes the default of its type.
    static func structureHeight(of piece: Piece, pixelsPerMeter: CGFloat) -> Double? {
        let meters = piece.top - (piece.kind == .wall ? piece.bottom : piece.floor)
        guard meters.isFinite, meters > 0 else { return nil }
        return meters * Double(pixelsPerMeter)
    }

    /// How high above the floor a door or window starts: the sill of a window. `nil` on the floor, and for a wall.
    static func structureBase(of piece: Piece, pixelsPerMeter: CGFloat) -> Double? {
        guard piece.kind != .wall else { return nil }
        let meters = piece.bottom - piece.floor
        guard meters.isFinite, meters > 0.05 else { return nil }
        return meters * Double(pixelsPerMeter)
    }

    /// The entry type of a scanned piece. An opening has no piece, so it never gets here; it would be a wall.
    static func roomType(of kind: RoomScanPlan.SurfaceKind) -> MapRoomType {
        switch kind {
        case .door: .door
        case .window: .window
        case .wall, .opening: .wall
        }
    }

    /// The four corners of a piece as a thin rectangle along its line. Empty for a piece without length.
    func polygon(of piece: Piece) -> [CGPoint] {
        MapStructureShape.rectangle(from: piece.start, to: piece.end, thickness: Self.structureThickness * pixelsPerMeter)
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
