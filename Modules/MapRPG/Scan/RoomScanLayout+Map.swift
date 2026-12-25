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
    ///
    /// - Parameter joinsWalls: Whether wall pieces that follow each other are one wall: a cave's rock is one polygon along its outline,
    ///   from one way in to the next, not a rectangle for every stretch of it.
    func mapEntries(joinsWalls: Bool = false) -> [MapEntryModel] {
        let roomEntries = rooms.enumerated().map { index, room in
            let name = room.name.isEmpty ? MapGeneratorLanguage.text("Room \(index + 1)") : room.name
            return MapEntryModel(id: room.id, name: name, content: "", coordinates: room.outline)
        }
        let joined = joinsWalls ? joinedWallEntries() : []
        let structureEntries = pieces.compactMap { piece -> MapEntryModel? in
            if joinsWalls, piece.kind == .wall { return nil }
            let outline = polygon(of: piece)
            guard outline.count == 4 else { return nil }
            return MapEntryModel(
                id: piece.id,
                name: "",
                content: "",
                coordinates: outline,
                roomType: Self.roomType(of: piece.kind),
                textureId: piece.texture.map(MapSystemTexture.id(of:)),
                standingHeight: Self.structureHeight(of: piece, pixelsPerMeter: pixelsPerMeter),
                standingBase: Self.structureBase(of: piece, pixelsPerMeter: pixelsPerMeter),
                displayState: DisplayStateMask.groupHidden.rawValue
            )
        }
        return roomEntries + joined + structureEntries + furnitureEntries()
    }

    /// How thick the wall of a cave is, in meters: rock, not a partition.
    static let joinedWallThickness: CGFloat = 0.5

    /// The wall pieces that join end to start as one polygon each: the band of `joinedWallThickness` around the line they follow.
    /// A line that comes back to where it started is cut there. A wall is as high as its pieces are on average.
    func joinedWallEntries() -> [MapEntryModel] {
        struct Key: Hashable {
            var x: Int
            var y: Int
            init(_ point: CGPoint) {
                x = Int((point.x * 10).rounded())
                y = Int((point.y * 10).rounded())
            }
        }
        let walls = pieces.filter { $0.kind == .wall }
        var byStart: [Key: [Int]] = [:]
        for (index, piece) in walls.enumerated() { byStart[Key(piece.start), default: []].append(index) }
        let ends = Set(walls.map { Key($0.end) })
        // A chain that is open starts at its first piece; the rest are loops, which start anywhere.
        let order = walls.indices.filter { !ends.contains(Key(walls[$0].start)) } + walls.indices.filter { ends.contains(Key(walls[$0].start)) }
        var used = Set<Int>()
        var entries: [MapEntryModel] = []
        for first in order where !used.contains(first) {
            used.insert(first)
            var chain = [walls[first]]
            while let next = byStart[Key(chain[chain.count - 1].end)]?.first(where: { !used.contains($0) }) {
                used.insert(next)
                chain.append(walls[next])
            }
            let line = chain.map(\.start) + [chain[chain.count - 1].end]
            let outline = Self.band(around: line, thickness: Self.joinedWallThickness * pixelsPerMeter)
            guard outline.count >= 4 else { continue }
            let heights = chain.compactMap { Self.structureHeight(of: $0, pixelsPerMeter: pixelsPerMeter) }
            entries.append(MapEntryModel(
                id: chain[0].id,
                name: "",
                content: "",
                coordinates: outline,
                roomType: .wall,
                textureId: chain[0].texture.map(MapSystemTexture.id(of:)),
                standingHeight: heights.isEmpty ? nil : heights.reduce(0, +) / Double(heights.count),
                displayState: DisplayStateMask.groupHidden.rawValue
            ))
        }
        return entries
    }

    /// The polygon that is `thickness` wide around a line: one side along it, the other side back. Corners are mitered, up to
    /// twice the half thickness, so a bend does not shoot out a spike.
    static func band(around line: [CGPoint], thickness: CGFloat) -> [CGPoint] {
        var points: [CGPoint] = []
        for point in line where points.last.map({ hypot($0.x - point.x, $0.y - point.y) > 0.01 }) ?? true { points.append(point) }
        guard points.count >= 2, thickness > 0 else { return [] }
        func direction(_ from: CGPoint, _ to: CGPoint) -> CGPoint {
            let length = hypot(to.x - from.x, to.y - from.y)
            return CGPoint(x: (to.x - from.x) / length, y: (to.y - from.y) / length)
        }
        let half = thickness / 2
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        for index in points.indices {
            let before = index > 0 ? direction(points[index - 1], points[index]) : direction(points[index], points[index + 1])
            let after = index < points.count - 1 ? direction(points[index], points[index + 1]) : before
            let normalBefore = CGPoint(x: -before.y, y: before.x)
            let normalAfter = CGPoint(x: -after.y, y: after.x)
            var middle = CGPoint(x: normalBefore.x + normalAfter.x, y: normalBefore.y + normalAfter.y)
            let length = hypot(middle.x, middle.y)
            // A turn back on itself has no miter: the line's own side is used.
            middle = length > 0.001 ? CGPoint(x: middle.x / length, y: middle.y / length) : normalAfter
            let scale = half / max(middle.x * normalAfter.x + middle.y * normalAfter.y, 0.5)
            left.append(CGPoint(x: points[index].x + middle.x * scale, y: points[index].y + middle.y * scale))
            right.append(CGPoint(x: points[index].x - middle.x * scale, y: points[index].y - middle.y * scale))
        }
        return left + right.reversed()
    }

    /// The furniture as entries: the rectangle around each piece, its kind, its texture from the app and its height. Like
    /// the walls they start hidden and are no rooms.
    func furnitureEntries() -> [MapEntryModel] {
        furniture.map { item in
            MapEntryModel(
                id: item.id,
                // In the language of the place: an adventure in German gets German furniture, whatever the app speaks.
                name: MapGeneratorLanguage.string(item.kind.title),
                content: "",
                coordinates: MapFurnitureShape.footprint(center: item.center, width: item.width, depth: item.depth, angle: item.angle),
                roomType: .furniture,
                textureId: MapSystemTexture.id(of: item.texture),
                standingHeight: Double(item.height),
                furnitureKind: item.kind,
                isShown: item.isLit,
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
