// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import simd

/// A scanned building as plain data in meters: the part of a RoomPlan `CapturedStructure` the map needs. Keeping it free of
/// RoomPlan lets the geometry run, and be tested, on every platform; only the scanner itself exists on iOS.
///
/// The ground is the x/z plane (RoomPlan's y axis points up), so a point on the floor is `SIMD2(x, z)`.
struct RoomScanPlan: Equatable, Sendable {
    enum SurfaceKind: Equatable, Sendable {
        case wall
        case door
        case window
        /// A doorway without a door: it is neither seen nor walked as a wall.
        case opening
    }

    /// A wall, door, window or opening seen from above: the line it takes on the floor.
    struct Surface: Equatable, Sendable {
        var id: UUID
        var kind: SurfaceKind
        /// The wall this surface sits in; a door or window without a wall is drawn where it is.
        var parentId: UUID?
        var start: SIMD2<Float>
        var end: SIMD2<Float>
        /// Height above the floor of the scan's origin.
        var bottom: Float
        var top: Float
        /// What the faces of the surface are made of; `nil` for a surface that is plain, like every scanned one.
        var texture: MapGeneratorFloorTexture?
        /// The floor the surface is on, where its maker knows it; a scan does not, and it is found from the rooms.
        var story: Int?
    }

    struct Room: Equatable, Sendable {
        var id: UUID
        var name: String
        /// The floor of the building the room is on; rooms of other floors are laid out beside each other.
        var story: Int
        /// The outline of the floor, counter-clockwise or clockwise, without the closing point.
        var outline: [SIMD2<Float>]
    }

    /// A piece of furniture on the floor of a room, in meters.
    struct Furniture: Equatable, Sendable {
        var id: UUID
        var kind: MapFurnitureKind
        var story: Int
        var center: SIMD2<Float>
        /// Across and front to back, before the turn.
        var width: Float
        var depth: Float
        /// The turn around the center in radians: 0 puts the back at the top (north) of the plan, a quarter turn at the right.
        var angle: Float
        var height: Float
        var texture: MapGeneratorFloorTexture
        /// A candle, torch, lamp or fire that burns when the map is made.
        var isLit = false
    }

    var rooms: [Room]
    var surfaces: [Surface]
    /// What stands in the rooms; a scan has none.
    var furniture: [Furniture] = []

    var isEmpty: Bool {
        rooms.isEmpty && surfaces.isEmpty
    }
}

/// What a finished scan gives the map: the plan to lay out, and the 3D model of the whole building.
struct RoomScanOutcome: Sendable {
    var plan: RoomScanPlan
    /// The USDZ file of the merged rooms, in a temporary folder of its own that the saving of the map removes.
    var modelUrl: URL
    var roomCount: Int
    /// What the floors of the rooms look like on the picture of the map; `nil` leaves them plain.
    var floorTexture: MapGeneratorFloorTexture?
}

/// The scan on the canvas of a map: pixels instead of meters, rooms as outlines, and walls cut open where a door, window or
/// opening is. The rooms of different floors stand beside each other, so every room has its own place on the picture.
struct RoomScanLayout: Equatable, Sendable {
    /// One pixel of the picture is a centimeter of the building at this scale.
    static let defaultPixelsPerMeter: CGFloat = 100
    /// The free border around the building, in meters.
    static let margin: CGFloat = 1
    /// The free space between two floors laid out beside each other, in meters.
    static let storyGap: CGFloat = 2
    /// The largest side of the picture a map is given; a larger building is drawn smaller.
    static let maximumPixels: CGFloat = 8192
    /// A scan shorter than this is noise of the sensor, not a wall.
    static let minimumSegmentLength: Float = 0.05

    struct Room: Equatable, Sendable {
        var id: UUID
        var name: String
        var story: Int
        var outline: [CGPoint]
    }

    /// A piece of a scanned surface on the canvas.
    struct Piece: Equatable, Sendable {
        var id: UUID
        var kind: RoomScanPlan.SurfaceKind
        var start: CGPoint
        var end: CGPoint
        var bottom: Double
        var top: Double
        /// Where the floor is at this piece: the bottom of the wall a door or window sits in, its own bottom otherwise. The sill of
        /// a window is `bottom - floor`.
        var floor: Double
        /// What the faces of the piece are made of, from the surface it was cut from.
        var texture: MapGeneratorFloorTexture?
    }

    /// A piece of furniture on the canvas: the center and size in pixels, its height in pixels too.
    struct Furnishing: Equatable, Sendable {
        var id: UUID
        var kind: MapFurnitureKind
        var story: Int
        var center: CGPoint
        var width: CGFloat
        var depth: CGFloat
        var angle: CGFloat
        var height: CGFloat
        var texture: MapGeneratorFloorTexture
        var isLit = false
    }

    var canvasSize: CGSize
    var pixelsPerMeter: CGFloat
    var rooms: [Room]
    var pieces: [Piece]
    var furniture: [Furnishing]

    init(plan: RoomScanPlan, pixelsPerMeter: CGFloat = RoomScanLayout.defaultPixelsPerMeter) {
        // Floors beside each other, left to right in the order of the floors.
        let storyOfSurface = RoomScanLayout.stories(of: plan)
        var bounds: [Int: (min: SIMD2<Float>, max: SIMD2<Float>)] = [:]
        func extend(_ story: Int, with point: SIMD2<Float>) {
            if let existing = bounds[story] {
                bounds[story] = (pointwiseMin(existing.min, point), pointwiseMax(existing.max, point))
            } else {
                bounds[story] = (point, point)
            }
        }
        for room in plan.rooms {
            for point in room.outline { extend(room.story, with: point) }
        }
        for surface in plan.surfaces {
            let story = storyOfSurface[surface.id] ?? 0
            extend(story, with: surface.start)
            extend(story, with: surface.end)
        }

        let orderedStories = bounds.keys.sorted()

        // The offset that moves the lower left corner of a floor to its place, in meters.
        var offsets: [Int: SIMD2<Float>] = [:]
        var cursor: Float = Float(Self.margin)
        var height: Float = 0
        for story in orderedStories {
            guard let box = bounds[story] else { continue }
            offsets[story] = SIMD2(cursor - box.min.x, Float(Self.margin) - box.min.y)
            cursor += (box.max.x - box.min.x) + Float(Self.storyGap)
            height = max(height, box.max.y - box.min.y)
        }
        let widthMeters = max(cursor - Float(Self.storyGap) + Float(Self.margin), 1)
        let heightMeters = max(height + 2 * Float(Self.margin), 1)

        // A very large building is drawn smaller, not cut off.
        var scale = pixelsPerMeter
        let longest = CGFloat(max(widthMeters, heightMeters))
        if longest * scale > Self.maximumPixels { scale = Self.maximumPixels / longest }
        self.pixelsPerMeter = scale
        self.canvasSize = CGSize(
            width: (CGFloat(widthMeters) * scale).rounded(.up),
            height: (CGFloat(heightMeters) * scale).rounded(.up)
        )

        func canvasPoint(_ point: SIMD2<Float>, story: Int) -> CGPoint {
            let moved = point + (offsets[story] ?? .zero)
            return CGPoint(x: CGFloat(moved.x) * scale, y: CGFloat(moved.y) * scale)
        }

        self.rooms = plan.rooms.map { room in
            Room(id: room.id, name: room.name, story: room.story, outline: room.outline.map { canvasPoint($0, story: room.story) })
        }
        self.furniture = plan.furniture.map { item in
            Furnishing(
                id: item.id, kind: item.kind, story: item.story,
                center: canvasPoint(item.center, story: item.story),
                width: CGFloat(item.width) * scale, depth: CGFloat(item.depth) * scale,
                angle: CGFloat(item.angle), height: CGFloat(item.height) * scale,
                texture: item.texture,
                isLit: item.isLit
            )
        }
        self.pieces = Self.pieces(of: plan, storyOfSurface: storyOfSurface).map { piece in
            Piece(
                id: piece.id,
                kind: piece.kind,
                start: canvasPoint(piece.start, story: piece.story),
                end: canvasPoint(piece.end, story: piece.story),
                bottom: Double(piece.bottom),
                top: Double(piece.top),
                floor: Double(piece.floor),
                texture: piece.texture
            )
        }
    }

    // MARK: - Walls cut open at doors, windows and openings

    private struct MeterPiece {
        var id: UUID
        var kind: RoomScanPlan.SurfaceKind
        var start: SIMD2<Float>
        var end: SIMD2<Float>
        var bottom: Float
        var top: Float
        var floor: Float
        var story: Int
        var texture: MapGeneratorFloorTexture?
    }

    /// The floor a surface is on: the floor of the room whose outline holds the surface's middle, the first floor otherwise.
    static func stories(of plan: RoomScanPlan) -> [UUID: Int] {
        var result: [UUID: Int] = [:]
        for surface in plan.surfaces {
            if let story = surface.story {
                result[surface.id] = story
                continue
            }
            let middle = (surface.start + surface.end) / 2
            let room = plan.rooms.first { RoomScanGeometry.contains($0.outline, point: middle, tolerance: 0.3) }
            result[surface.id] = room?.story ?? plan.rooms.first?.story ?? 0
        }
        return result
    }

    /// A wall becomes the pieces between its doors, windows and openings; each of those becomes a piece of its own, except an
    /// opening, which leaves a gap. A door or window that has no wall is kept as the piece it is.
    private static func pieces(of plan: RoomScanPlan, storyOfSurface: [UUID: Int]) -> [MeterPiece] {
        let walls = plan.surfaces.filter { $0.kind == .wall }
        let wallIds = Set(walls.map(\.id))
        let children = Dictionary(grouping: plan.surfaces.filter { $0.kind != .wall && $0.parentId.map(wallIds.contains) == true }) { $0.parentId! }
        var result: [MeterPiece] = []

        for wall in walls {
            let story = storyOfSurface[wall.id] ?? 0
            let length = simd_length(wall.end - wall.start)
            guard length >= minimumSegmentLength else { continue }
            let direction = (wall.end - wall.start) / length
            // The parts of the wall that a child covers, as distances along the wall.
            var covered: [(from: Float, to: Float, child: RoomScanPlan.Surface)] = []
            for child in children[wall.id] ?? [] {
                let a = simd_dot(child.start - wall.start, direction)
                let b = simd_dot(child.end - wall.start, direction)
                let from = max(0, min(a, b))
                let to = min(length, max(a, b))
                if to - from >= minimumSegmentLength { covered.append((from, to, child)) }
            }
            covered.sort { $0.from < $1.from }

            var position: Float = 0
            func addWall(from: Float, to: Float) {
                guard to - from >= minimumSegmentLength else { return }
                result.append(MeterPiece(
                    id: pieceId(wall.id, from), kind: .wall,
                    start: wall.start + direction * from, end: wall.start + direction * to,
                    bottom: wall.bottom, top: wall.top, floor: wall.bottom, story: story, texture: wall.texture
                ))
            }
            for part in covered {
                addWall(from: position, to: part.from)
                if part.child.kind != .opening {
                    result.append(MeterPiece(
                        id: part.child.id, kind: part.child.kind,
                        start: wall.start + direction * part.from, end: wall.start + direction * part.to,
                        bottom: part.child.bottom, top: part.child.top, floor: wall.bottom, story: story, texture: part.child.texture
                    ))
                }
                position = max(position, part.to)
            }
            addWall(from: position, to: length)
        }

        for surface in plan.surfaces where surface.kind != .wall && surface.parentId.map(wallIds.contains) != true {
            guard surface.kind != .opening, simd_length(surface.end - surface.start) >= minimumSegmentLength else { continue }
            result.append(MeterPiece(
                id: surface.id, kind: surface.kind, start: surface.start, end: surface.end,
                bottom: surface.bottom, top: surface.top, floor: surface.bottom, story: storyOfSurface[surface.id] ?? 0, texture: surface.texture
            ))
        }
        return result
    }

    /// The same id for the same piece of the same wall on every scan import, so a second import of one scan matches. The
    /// piece that starts the wall keeps the wall's id; every other one is hashed from the wall's id and where it starts, in
    /// millimeters. Pieces of one wall start further apart than that, so no two of them share an id: a shared one makes the
    /// store lose a wall on the next change of the map.
    static func pieceId(_ wallId: UUID, _ from: Float) -> UUID {
        guard from > 0 else { return wallId }
        return DeterministicUUID.uuid(
            hashing: "roomscan-piece:\(wallId.uuidString):\(Int((Double(from) * 1000).rounded()))", version: .v8
        )
    }
}

/// The floor geometry the layout needs.
enum RoomScanGeometry {
    /// Whether `point` is inside `outline` or no further than `tolerance` meters away from its corners' box.
    static func contains(_ outline: [SIMD2<Float>], point: SIMD2<Float>, tolerance: Float = 0) -> Bool {
        guard outline.count >= 3 else { return false }
        var inside = false
        var previous = outline[outline.count - 1]
        for current in outline {
            if (current.y > point.y) != (previous.y > point.y),
               point.x < (previous.x - current.x) * (point.y - current.y) / (previous.y - current.y) + current.x {
                inside.toggle()
            }
            previous = current
        }
        if inside || tolerance <= 0 { return inside }
        // Walls stand on the edge of the floor, so the middle of a wall is often a hair outside the outline.
        var closest = Float.greatestFiniteMagnitude
        previous = outline[outline.count - 1]
        for current in outline {
            closest = min(closest, distance(from: point, toSegment: previous, current))
            previous = current
        }
        return closest <= tolerance
    }

    static func distance(from point: SIMD2<Float>, toSegment a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
        let edge = b - a
        let lengthSquared = simd_dot(edge, edge)
        guard lengthSquared > 0 else { return simd_length(point - a) }
        let t = max(0, min(1, simd_dot(point - a, edge) / lengthSquared))
        return simd_length(point - (a + edge * t))
    }

    /// The convex hull of `points` (Andrew's monotone chain), for a room whose scan has no floor outline.
    static func convexHull(_ points: [SIMD2<Float>]) -> [SIMD2<Float>] {
        let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard sorted.count > 2 else { return sorted }
        func cross(_ o: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower: [SIMD2<Float>] = []
        for point in sorted {
            while lower.count >= 2, cross(lower[lower.count - 2], lower[lower.count - 1], point) <= 0 { lower.removeLast() }
            lower.append(point)
        }
        var upper: [SIMD2<Float>] = []
        for point in sorted.reversed() {
            while upper.count >= 2, cross(upper[upper.count - 2], upper[upper.count - 1], point) <= 0 { upper.removeLast() }
            upper.append(point)
        }
        return Array(lower.dropLast()) + Array(upper.dropLast())
    }
}
