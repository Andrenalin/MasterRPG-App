// @copyright André Trettin

import CoreGraphics
import Foundation

/// What a piece of furniture is. The raw value is saved in the database (`RPGMapEntry.furnitureKind`), so never renumber a
/// case; 0 is no furniture.
public enum MapFurnitureKind: Int, CaseIterable, Identifiable, Codable, Sendable {
    case table = 1, roundTable, chair, bench, bed, chest, bookcase, counter, altar, barrel, sarcophagus, throne
    case carpet, cupboard, shelf, fireplace, stove, cauldron, washstand, toilet, bathtub
    /// One tread of a staircase: a slab as high as the step it makes, on the scale of its own entry.
    case step

    public var id: Int { rawValue }

    public var title: LocalizedStringResource {
        switch self {
        case .table: LocalizedStringResource("Table", bundle: .module)
        case .roundTable: LocalizedStringResource("Round Table", bundle: .module)
        case .chair: LocalizedStringResource("Chair", bundle: .module)
        case .bench: LocalizedStringResource("Bench", bundle: .module)
        case .bed: LocalizedStringResource("Bed", bundle: .module)
        case .chest: LocalizedStringResource("Chest", bundle: .module)
        case .bookcase: LocalizedStringResource("Bookcase", bundle: .module)
        case .counter: LocalizedStringResource("Counter", bundle: .module)
        case .altar: LocalizedStringResource("Altar", bundle: .module)
        case .barrel: LocalizedStringResource("Barrel", bundle: .module)
        case .sarcophagus: LocalizedStringResource("Sarcophagus", bundle: .module)
        case .throne: LocalizedStringResource("Throne", bundle: .module)
        case .carpet: LocalizedStringResource("Carpet", bundle: .module)
        case .cupboard: LocalizedStringResource("Cupboard", bundle: .module)
        case .shelf: LocalizedStringResource("Shelf", bundle: .module)
        case .fireplace: LocalizedStringResource("Fireplace", bundle: .module)
        case .stove: LocalizedStringResource("Stove", bundle: .module)
        case .cauldron: LocalizedStringResource("Cauldron", bundle: .module)
        case .washstand: LocalizedStringResource("Washstand", bundle: .module)
        case .toilet: LocalizedStringResource("Toilet", bundle: .module)
        case .bathtub: LocalizedStringResource("Bathtub", bundle: .module)
        case .step: LocalizedStringResource("Step", bundle: .module)
        }
    }

    /// Whether the footprint is the ellipse in its rectangle: seen from above, the piece is round.
    public var isRound: Bool {
        self == .roundTable || self == .barrel || self == .cauldron
    }

    /// Whether the piece lies on the floor and can be walked on and stood on: a carpet.
    public var isFlat: Bool {
        self == .carpet
    }

    /// How big the piece is when it is made, in meters: across (x), along (y) and high (z). Its back is on the side of the
    /// negative y.
    public var nominalSize: MapFurnitureSize {
        switch self {
        case .table: MapFurnitureSize(width: 1.6, depth: 0.9, height: 0.75)
        case .roundTable: MapFurnitureSize(width: 1.2, depth: 1.2, height: 0.75)
        case .chair: MapFurnitureSize(width: 0.45, depth: 0.45, height: 0.9)
        case .bench: MapFurnitureSize(width: 1.6, depth: 0.4, height: 0.45)
        case .bed: MapFurnitureSize(width: 1.0, depth: 2.0, height: 0.8)
        case .chest: MapFurnitureSize(width: 0.9, depth: 0.5, height: 0.55)
        case .bookcase: MapFurnitureSize(width: 1.2, depth: 0.4, height: 1.9)
        case .counter: MapFurnitureSize(width: 2.0, depth: 0.6, height: 1.0)
        case .altar: MapFurnitureSize(width: 1.2, depth: 0.7, height: 1.0)
        case .barrel: MapFurnitureSize(width: 0.6, depth: 0.6, height: 0.9)
        case .sarcophagus: MapFurnitureSize(width: 0.9, depth: 2.1, height: 0.8)
        case .throne: MapFurnitureSize(width: 0.7, depth: 0.7, height: 1.3)
        case .carpet: MapFurnitureSize(width: 2.0, depth: 1.5, height: 0.02)
        case .cupboard: MapFurnitureSize(width: 1.0, depth: 0.5, height: 1.8)
        case .shelf: MapFurnitureSize(width: 1.2, depth: 0.3, height: 1.3)
        case .fireplace: MapFurnitureSize(width: 1.8, depth: 0.8, height: 1.7)
        case .stove: MapFurnitureSize(width: 1.0, depth: 0.7, height: 1.6)
        case .cauldron: MapFurnitureSize(width: 0.7, depth: 0.7, height: 0.6)
        case .washstand: MapFurnitureSize(width: 0.6, depth: 0.45, height: 0.95)
        case .toilet: MapFurnitureSize(width: 0.4, depth: 0.65, height: 0.8)
        case .bathtub: MapFurnitureSize(width: 1.7, depth: 0.8, height: 0.6)
        case .step: MapFurnitureSize(width: 1.0, depth: 1.0, height: 1.0)
        }
    }

    /// The name of the symbol that stands for the piece.
    public var symbolName: String {
        switch self {
        case .table, .roundTable, .counter, .altar: "table.furniture"
        case .chair, .throne: "chair"
        case .bench: "chair.lounge"
        case .bed, .sarcophagus: "bed.double"
        case .chest: "shippingbox"
        case .bookcase: "books.vertical"
        case .barrel, .cauldron: "cylinder"
        case .carpet: "rectangle.pattern.checkered"
        case .cupboard, .shelf: "cabinet"
        case .fireplace, .stove: "flame"
        case .washstand, .toilet: "toilet"
        case .bathtub: "bathtub"
        case .step: "stairs"
        }
    }

    /// The simple solids the piece is made of, in meters from its middle: the top of a table on four legs, the seat and back of a
    /// chair.
    public var parts: [MapFurniturePart] {
        let size = nominalSize
        let halfWidth = size.width / 2
        let halfDepth = size.depth / 2
        switch self {
        case .table:
            // The top on two trestles.
            let top = size.height
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: top - 0.07, top: top),
                MapFurniturePart(minX: -halfWidth + 0.1, minY: -halfDepth + 0.08, maxX: -halfWidth + 0.17, maxY: halfDepth - 0.08, base: 0, top: top - 0.07),
                MapFurniturePart(minX: halfWidth - 0.17, minY: -halfDepth + 0.08, maxX: halfWidth - 0.1, maxY: halfDepth - 0.08, base: 0, top: top - 0.07)
            ]
        case .roundTable:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: size.height - 0.07, top: size.height, isRound: true),
                MapFurniturePart(minX: -0.12, minY: -0.12, maxX: 0.12, maxY: 0.12, base: 0.04, top: size.height - 0.07, isRound: true),
                MapFurniturePart(minX: -0.35, minY: -0.35, maxX: 0.35, maxY: 0.35, base: 0, top: 0.04, isRound: true)
            ]
        case .chair:
            // The seat, the back, and a panel on each side.
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.42, top: 0.46),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.04, base: 0.46, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: -halfWidth + 0.04, maxY: halfDepth, base: 0, top: 0.42),
                MapFurniturePart(minX: halfWidth - 0.04, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.42)
            ]
        case .bench:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.40, top: size.height),
                MapFurniturePart(minX: -halfWidth + 0.08, minY: -halfDepth, maxX: -halfWidth + 0.14, maxY: halfDepth, base: 0, top: 0.40),
                MapFurniturePart(minX: halfWidth - 0.14, minY: -halfDepth, maxX: halfWidth - 0.08, maxY: halfDepth, base: 0, top: 0.40)
            ]
        case .bed:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.1, top: 0.3),
                MapFurniturePart(minX: -halfWidth + 0.04, minY: -halfDepth + 0.06, maxX: halfWidth - 0.04, maxY: halfDepth - 0.02, base: 0.3, top: 0.44),
                MapFurniturePart(minX: -halfWidth + 0.15, minY: -halfDepth + 0.12, maxX: halfWidth - 0.15, maxY: -halfDepth + 0.45, base: 0.44, top: 0.52),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.06, base: 0, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: halfDepth - 0.05, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.4)
            ]
        case .chest:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.42),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.42, top: size.height)
            ]
        case .bookcase:
            // Two sides, a back, and four shelves with the top.
            var result = [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: -halfWidth + 0.04, maxY: halfDepth, base: 0, top: size.height),
                MapFurniturePart(minX: halfWidth - 0.04, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.03, base: 0, top: size.height)
            ]
            for level in 0..<3 {
                let base = 0.05 + Double(level) * 0.6
                result.append(MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: base, top: base + 0.04))
            }
            result.append(MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: size.height - 0.04, top: size.height))
            return result
        case .counter:
            return [
                MapFurniturePart(minX: -halfWidth + 0.03, minY: -halfDepth + 0.03, maxX: halfWidth - 0.03, maxY: halfDepth - 0.03, base: 0, top: size.height - 0.05),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: size.height - 0.05, top: size.height)
            ]
        case .altar:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.12),
                MapFurniturePart(minX: -halfWidth + 0.12, minY: -halfDepth + 0.1, maxX: halfWidth - 0.12, maxY: halfDepth - 0.1, base: 0.12, top: 0.9),
                MapFurniturePart(minX: -halfWidth + 0.03, minY: -halfDepth + 0.03, maxX: halfWidth - 0.03, maxY: halfDepth - 0.03, base: 0.9, top: size.height)
            ]
        case .barrel:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: size.height, isRound: true)
            ]
        case .sarcophagus:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.5),
                MapFurniturePart(minX: -halfWidth + 0.06, minY: -halfDepth + 0.06, maxX: halfWidth - 0.06, maxY: halfDepth - 0.06, base: 0.5, top: size.height)
            ]
        case .throne:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.5),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.1, base: 0.5, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth + 0.1, maxX: -halfWidth + 0.07, maxY: halfDepth - 0.05, base: 0.5, top: 0.7),
                MapFurniturePart(minX: halfWidth - 0.07, minY: -halfDepth + 0.1, maxX: halfWidth, maxY: halfDepth - 0.05, base: 0.5, top: 0.7)
            ]
        case .step:
            return [MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: size.height)]
        case .carpet:
            return [MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: size.height)]
        case .cupboard:
            return [
                MapFurniturePart(minX: -halfWidth + 0.02, minY: -halfDepth + 0.02, maxX: halfWidth - 0.02, maxY: halfDepth - 0.02, base: 0.06, top: size.height - 0.05),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: size.height - 0.05, top: size.height),
                MapFurniturePart(minX: -halfWidth + 0.04, minY: -halfDepth + 0.04, maxX: halfWidth - 0.04, maxY: halfDepth - 0.04, base: 0, top: 0.06)
            ]
        case .shelf:
            var result = [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: -halfWidth + 0.04, maxY: halfDepth, base: 0, top: size.height),
                MapFurniturePart(minX: halfWidth - 0.04, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.02, base: 0, top: size.height)
            ]
            for level in 0..<3 {
                let base = 0.15 + Double(level) * 0.4
                result.append(MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: base, top: base + 0.03))
            }
            return result
        case .fireplace:
            // Two pillars, the back, a mantel, and the hood above it.
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: -halfWidth + 0.35, maxY: halfDepth, base: 0, top: 1.25),
                MapFurniturePart(minX: halfWidth - 0.35, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 1.25),
                MapFurniturePart(minX: -halfWidth + 0.35, minY: -halfDepth, maxX: halfWidth - 0.35, maxY: -halfDepth + 0.25, base: 0, top: 1.25),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 1.25, top: 1.4),
                MapFurniturePart(minX: -halfWidth + 0.25, minY: -halfDepth, maxX: halfWidth - 0.25, maxY: -halfDepth + 0.45, base: 1.4, top: size.height)
            ]
        case .stove:
            return [
                MapFurniturePart(minX: -halfWidth + 0.02, minY: -halfDepth + 0.02, maxX: halfWidth - 0.02, maxY: halfDepth - 0.02, base: 0, top: 0.85),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.85, top: 0.9),
                MapFurniturePart(minX: halfWidth - 0.3, minY: -halfDepth + 0.05, maxX: halfWidth - 0.1, maxY: -halfDepth + 0.25, base: 0.9, top: size.height, isRound: true)
            ]
        case .cauldron:
            return [
                MapFurniturePart(minX: -0.25, minY: -0.25, maxX: 0.25, maxY: 0.25, base: 0, top: 0.12, isRound: true),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.12, top: size.height, isRound: true)
            ]
        case .washstand:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.8),
                MapFurniturePart(minX: -halfWidth + 0.04, minY: -halfDepth + 0.05, maxX: halfWidth - 0.04, maxY: halfDepth - 0.04, base: 0.8, top: 0.88, isRound: true),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.03, base: 0.8, top: size.height)
            ]
        case .toilet:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.18, base: 0.3, top: size.height),
                MapFurniturePart(minX: -halfWidth + 0.03, minY: -halfDepth + 0.1, maxX: halfWidth - 0.03, maxY: halfDepth, base: 0, top: 0.42, isRound: true)
            ]
        case .bathtub:
            let wall = 0.08
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.2),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + wall, base: 0.2, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: halfDepth - wall, maxX: halfWidth, maxY: halfDepth, base: 0.2, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth + wall, maxX: -halfWidth + wall, maxY: halfDepth - wall, base: 0.2, top: size.height),
                MapFurniturePart(minX: halfWidth - wall, minY: -halfDepth + wall, maxX: halfWidth, maxY: halfDepth - wall, base: 0.2, top: size.height)
            ]
        }
    }
}

/// How big a piece of furniture is, in meters.
public struct MapFurnitureSize: Equatable, Sendable {
    /// Across: the side the entry's first edge runs along.
    public var width: Double
    /// Along: front to back. The back is on the side of the entry's first corner.
    public var depth: Double
    public var height: Double
}

/// One solid of a piece of furniture: a box (or its ellipse) from `minX`, `minY` to `maxX`, `maxY`, standing from `base` up to
/// `top`. The position is in meters from the middle of the piece.
public struct MapFurniturePart: Equatable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double
    public var base: Double
    public var top: Double
    public var isRound = false
}

/// A solid of a piece of furniture on the map: its outline, and how high above the floor it starts and ends, in the map's
/// own unit.
public struct MapFurniturePlacedPart: Equatable, Sendable {
    public var coordinates: [CGPoint]
    public var base: Double
    public var top: Double
}

/// The geometry of a piece of furniture on a map.
public enum MapFurnitureShape {
    /// How many corners the outline of a round solid has.
    static let roundCornerCount = 12

    /// The footprint of a piece: the rectangle around it, turned by `angle` (radians) around `center`. The first corner is at the
    /// back on the side of the negative x, so the other corners follow from it.
    public static func footprint(center: CGPoint, width: CGFloat, depth: CGFloat, angle: CGFloat) -> [CGPoint] {
        let cosine = cos(angle)
        let sine = sin(angle)
        return [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)].map { corner in
            let x = corner.0 * width
            let y = corner.1 * depth
            return CGPoint(x: center.x + x * cosine - y * sine, y: center.y + x * sine + y * cosine)
        }
    }

    /// The solids of the entry's piece, in the map's own unit; empty for an entry that is no piece of furniture. An entry whose
    /// footprint is not a rectangle, or that has no kind, is one box over its outline.
    public static func parts(of entry: MapEntryModel, forCanvas size: CGSize) -> [MapFurniturePlacedPart] {
        guard entry.roomType == .furniture else { return [] }
        let height = MapStructureShape.height(of: entry, forCanvas: size)
        guard let kind = entry.furnitureKind, entry.coordinates.count == 4 else {
            return entry.coordinates.count >= 3 ? [MapFurniturePlacedPart(coordinates: entry.coordinates, base: 0, top: height)] : []
        }
        let corners = entry.coordinates
        let across = CGPoint(x: corners[1].x - corners[0].x, y: corners[1].y - corners[0].y)
        let along = CGPoint(x: corners[3].x - corners[0].x, y: corners[3].y - corners[0].y)
        let width = hypot(across.x, across.y)
        let depth = hypot(along.x, along.y)
        guard width > 0, depth > 0 else { return [] }
        let center = CGPoint(x: (corners[0].x + corners[2].x) / 2, y: (corners[0].y + corners[2].y) / 2)
        let nominal = kind.nominalSize
        let scaleX = width / nominal.width
        let scaleY = depth / nominal.depth
        let scaleZ = height / nominal.height
        let unitX = CGPoint(x: across.x / width, y: across.y / width)
        let unitY = CGPoint(x: along.x / depth, y: along.y / depth)

        func point(_ x: Double, _ y: Double) -> CGPoint {
            let acrossLength = CGFloat(x) * scaleX
            let alongLength = CGFloat(y) * scaleY
            let pointX: CGFloat = center.x + unitX.x * acrossLength + unitY.x * alongLength
            let pointY: CGFloat = center.y + unitX.y * acrossLength + unitY.y * alongLength
            return CGPoint(x: pointX, y: pointY)
        }
        return kind.parts.map { part in
            let outline: [CGPoint]
            if part.isRound {
                let middleX = (part.minX + part.maxX) / 2
                let middleY = (part.minY + part.maxY) / 2
                let radiusX = (part.maxX - part.minX) / 2
                let radiusY = (part.maxY - part.minY) / 2
                outline = (0..<roundCornerCount).map { index in
                    let turn = Double(index) / Double(roundCornerCount) * 2 * .pi
                    return point(middleX + cos(turn) * radiusX, middleY + sin(turn) * radiusY)
                }
            } else {
                outline = [point(part.minX, part.minY), point(part.maxX, part.minY), point(part.maxX, part.maxY), point(part.minX, part.maxY)]
            }
            return MapFurniturePlacedPart(coordinates: outline, base: part.base * scaleZ, top: part.top * scaleZ)
        }
    }

    /// The middle of the box around the entry's outline; `nil` for an entry without one.
    public static func center(of entry: MapEntryModel) -> CGPoint? {
        entry.coordinates.bounds.map { CGPoint(x: $0.midX, y: $0.midY) }
    }

    /// How high a piece of furniture stands when the entry has no height of its own: its nominal height, on the scale of its width.
    static func defaultHeight(of entry: MapEntryModel) -> Double? {
        guard let kind = entry.furnitureKind, entry.coordinates.count == 4 else { return nil }
        let corners = entry.coordinates
        let width = hypot(corners[1].x - corners[0].x, corners[1].y - corners[0].y)
        guard width > 0 else { return nil }
        return kind.nominalSize.height * width / kind.nominalSize.width
    }
}
