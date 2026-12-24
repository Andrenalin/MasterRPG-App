// @copyright André Trettin

import CoreGraphics
import Foundation

/// The texture of a wall, door or window: a Photo on the vertical faces of the shape on the 3D table. The map's own picture
/// underneath is the look of everything else, so the 2D map and the top of the shape never show it.
public enum MapStructureTexture {
    /// The picture's width divided by its height; 1 for an empty picture.
    public static func aspect(of image: CGImage) -> CGFloat {
        image.height > 0 ? CGFloat(image.width) / CGFloat(image.height) : 1
    }
}

/// The shape of a drawn wall, door or window: a thin rectangle along a line, the way a room scan lays them out.
public enum MapStructureShape {
    /// The thickness of a wall drawn on a map of this size, in map units: a hundred and fiftieth of its longer side, never
    /// thinner than 4. A scanned building is drawn at a similar scale, so drawn and scanned walls look alike.
    public static func defaultThickness(forCanvas size: CGSize) -> CGFloat {
        max(4, max(size.width, size.height) / 150)
    }

    /// How long one picture of a texture of the app is, in map units, on a map of this size: its size in meters, where a wall is
    /// 15 cm thick (`defaultThickness`).
    /// - Returns: `nil` for the id of a Photo, whose picture covers the height of the face.
    public static func textureSide(of textureId: UUID?, forCanvas size: CGSize) -> Double? {
        guard let textureId, let textureSize = MapSystemTexture.size(for: textureId) else { return nil }
        return textureSize.meters * Double(defaultThickness(forCanvas: size)) / 0.15
    }

    /// How high a structure of this type stands on the 3D table when it has no height of its own, in map units: in thicknesses
    /// of a wall, so a scanned wall (15 cm) comes out at 2.4 m, a door at 1.95 m and the top of a window at 2.1 m.
    public static func defaultHeight(for type: MapRoomType, forCanvas size: CGSize) -> CGFloat {
        let thickness = defaultThickness(forCanvas: size)
        switch type {
        case .door: return thickness * 13
        case .window: return thickness * 14
        case .room, .hexGrid, .fill, .wall, .furniture, .cover: return thickness * 16
        }
    }

    /// How high above the floor a window starts when it has no base of its own: 0.9 m in thicknesses of a wall.
    static func defaultBase(for type: MapRoomType, forCanvas size: CGSize) -> CGFloat {
        type == .window ? defaultThickness(forCanvas: size) * 6 : 0
    }

    /// How much one step of the editor's Higher and Lower changes a height: a quarter of it.
    static let heightStep: Double = 1.25

    /// How high above the floor a structure starts on the 3D table: a window's sill, 0 for everything else. Never as high as
    /// its top.
    public static func base(of entry: MapEntryModel, forCanvas size: CGSize) -> Double {
        let top = height(of: entry, forCanvas: size)
        let base = entry.standingBase ?? Double(defaultBase(for: entry.roomType, forCanvas: size))
        return base > 0 && base < top ? base : 0
    }

    /// A piece of wall that closes the opening of a door or window: from `base` to `top` above the floor.
    public struct Infill: Equatable, Sendable {
        public var base: Double
        public var top: Double
        /// A spot of the nearest wall, where the piece takes its colour from the map's picture: the picture shows the door or
        /// window itself at the opening, and the wall around it must look like a wall. `nil` when no wall is near.
        public var colorSource: CGPoint? = nil
        /// The wall that spot is in: the piece takes its texture too, when it has one.
        public var wallId: UUID? = nil

        public init(base: Double, top: Double, colorSource: CGPoint? = nil, wallId: UUID? = nil) {
            self.base = base
            self.top = top
            self.colorSource = colorSource
            self.wallId = wallId
        }
    }

    /// The wall above every door and window and below every window, by entry id: from the top of the opening to the top of the
    /// walls next to it, and from the floor to a window's sill. A door or window next to no wall is closed up to the default
    /// height of a wall. Pieces thinner than a hand are left out.
    public static func infills(of entries: [MapEntryModel], forCanvas size: CGSize) -> [UUID: [Infill]] {
        let thickness = Double(defaultThickness(forCanvas: size))
        let walls = entries.filter { $0.roomType == .wall && $0.coordinates.count >= 3 }.compactMap { entry -> (id: UUID, bounds: CGRect, height: Double, coordinates: [CGPoint])? in
            guard let bounds = entry.coordinates.bounds else { return nil }
            return (entry.id, bounds, height(of: entry, forCanvas: size), entry.coordinates)
        }
        let openings = entries.filter { ($0.roomType == .door || $0.roomType == .window) && $0.coordinates.count >= 3 }.map { entry -> CGPath in
            let path = CGMutablePath()
            path.addLines(between: entry.coordinates)
            path.closeSubpath()
            return path
        }
        let smallest = thickness * 0.5
        var result: [UUID: [Infill]] = [:]
        for entry in entries where (entry.roomType == .door || entry.roomType == .window) && entry.coordinates.count >= 3 {
            guard let bounds = entry.coordinates.bounds else { continue }
            let near = bounds.insetBy(dx: -thickness * 1.5, dy: -thickness * 1.5)
            let nearWalls = walls.filter { $0.bounds.intersects(near) }
            let wallTop = nearWalls.map(\.height).max() ?? Double(defaultHeight(for: .wall, forCanvas: size))
            let source = wallColorSource(near: CGPoint(x: bounds.midX, y: bounds.midY), walls: nearWalls.map(\.coordinates), openings: openings, thickness: thickness)
            let sourceWallId = source.map { nearWalls[$0.wall].id }
            let top = height(of: entry, forCanvas: size)
            let base = base(of: entry, forCanvas: size)
            var pieces: [Infill] = []
            if base > smallest { pieces.append(Infill(base: 0, top: base, colorSource: source?.point, wallId: sourceWallId)) }
            if wallTop - top > smallest { pieces.append(Infill(base: top, top: wallTop, colorSource: source?.point, wallId: sourceWallId)) }
            if !pieces.isEmpty { result[entry.id] = pieces }
        }
        return result
    }

    /// A spot inside the wall nearest to `center` that no door or window covers: the picture shows a wall there. Looks at the
    /// walls' edges from the nearest on and steps a little to either side of it, into the wall.
    static func wallColorSource(near center: CGPoint, walls: [[CGPoint]], openings: [CGPath], thickness: Double) -> (point: CGPoint, wall: Int)? {
        var edges: [(start: CGPoint, end: CGPoint, polygon: CGPath, spot: CGPoint, distance: CGFloat, wall: Int)] = []
        for (wall, coordinates) in walls.enumerated() {
            let polygon = CGMutablePath()
            polygon.addLines(between: coordinates)
            polygon.closeSubpath()
            for index in coordinates.indices {
                let start = coordinates[index]
                let end = coordinates[(index + 1) % coordinates.count]
                let dx = end.x - start.x
                let dy = end.y - start.y
                let squared = dx * dx + dy * dy
                guard squared > 0 else { continue }
                let t = max(0, min(1, ((center.x - start.x) * dx + (center.y - start.y) * dy) / squared))
                let spot = CGPoint(x: start.x + dx * t, y: start.y + dy * t)
                edges.append((start, end, polygon, spot, hypot(center.x - spot.x, center.y - spot.y), wall))
            }
        }
        for edge in edges.sorted(by: { $0.distance < $1.distance }).prefix(16) {
            let dx = edge.end.x - edge.start.x
            let dy = edge.end.y - edge.start.y
            let length = (dx * dx + dy * dy).squareRoot()
            let step = CGFloat(thickness) * 0.25
            for side in [CGFloat(1), -1] {
                let probe = CGPoint(x: edge.spot.x - dy / length * step * side, y: edge.spot.y + dx / length * step * side)
                if edge.polygon.contains(probe) && !openings.contains(where: { $0.contains(probe) }) {
                    return (probe, edge.wall)
                }
            }
        }
        return nil
    }

    /// The height of a structure on the 3D table: its own, or the default of its type.
    public static func height(of entry: MapEntryModel, forCanvas size: CGSize) -> Double {
        if let own = entry.standingHeight { return own }
        // A piece of furniture is as high as its kind is for its width.
        if entry.roomType == .furniture, let height = MapFurnitureShape.defaultHeight(of: entry) { return height }
        return Double(defaultHeight(for: entry.roomType, forCanvas: size))
    }

    /// The four corners of the rectangle around the line from `start` to `end`: the first side lies on the left of the
    /// line's direction, so the picture of a texture runs from `start` to `end`. Empty for a line without length.
    public static func rectangle(from start: CGPoint, to end: CGPoint, thickness: CGFloat) -> [CGPoint] {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 0, thickness > 0 else { return [] }
        let half = thickness / 2
        // The normal of the line, as long as half the thickness.
        let nx = -dy / length * half
        let ny = dx / length * half
        return [
            CGPoint(x: start.x + nx, y: start.y + ny),
            CGPoint(x: end.x + nx, y: end.y + ny),
            CGPoint(x: end.x - nx, y: end.y - ny),
            CGPoint(x: start.x - nx, y: start.y - ny)
        ]
    }
}

/// Which wall, door or window a tap on the map meant. They are thin, so a tap close to the shape counts.
public enum MapStructureHitTest {
    /// The nearest structure of `entries` within `tolerance` (map units) of `point`, `nil` when none is. A tap inside a shape
    /// is at distance zero; of two shapes at the same distance the later one wins, like the one drawn on top, but a carpet
    /// never wins over what stands on it.
    public static func structureId(at point: CGPoint, in entries: [MapEntryModel], tolerance: CGFloat) -> UUID? {
        var best: (id: UUID, distance: CGFloat, isFlat: Bool)?
        for entry in entries where entry.isStructure {
            let distance = distance(from: point, to: entry.coordinates)
            guard distance <= tolerance else { continue }
            let isFlat = entry.furnitureKind?.isFlat == true
            if let best, distance > best.distance || (distance == best.distance && isFlat && !best.isFlat) { continue }
            best = (entry.id, distance, isFlat)
        }
        return best?.id
    }

    /// 0 inside the polygon, otherwise the distance to its nearest edge.
    public static func distance(from point: CGPoint, to polygon: [CGPoint]) -> CGFloat {
        guard polygon.count >= 3 else { return .infinity }
        let path = CGMutablePath()
        path.addLines(between: polygon)
        path.closeSubpath()
        if path.contains(point) { return 0 }
        var nearest = CGFloat.infinity
        for index in polygon.indices {
            let a = polygon[index]
            let b = polygon[(index + 1) % polygon.count]
            nearest = min(nearest, distance(from: point, toSegmentFrom: a, to: b))
        }
        return nearest
    }

    private static func distance(from point: CGPoint, toSegmentFrom a: CGPoint, to b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(point.x - a.x, point.y - a.y) }
        let t = max(0, min(1, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared))
        return hypot(point.x - (a.x + t * dx), point.y - (a.y + t * dy))
    }
}
