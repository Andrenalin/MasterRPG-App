// @copyright André Trettin

import CoreGraphics
import Foundation

/// Which way a staircase leads.
enum MapGeneratorStairDirection: Equatable, Sendable {
    case up, down
}

/// Where the stairs lie across a stair area that is wider than the stairs themselves: the rest of the area is plain floor, like the
/// landing of a bigger room.
enum MapGeneratorStairLane: Equatable, Sendable {
    /// The stairs fill the area across.
    case whole
    /// One square wide, at the low side of the area across (north or west).
    case near
    /// One square wide, at the high side of the area across (south or east).
    case far
}

/// A staircase of the generated place: the way it leads and the side of its area one steps onto it from.
struct MapGeneratedStair: Equatable, Sendable {
    var direction: MapGeneratorStairDirection
    /// The end of the area where the door is: one walks from there along the stairs.
    var entry: MapGeneratorSide
    /// Where the stairs lie across the area: stairs are one square wide (1.5 m, two people side by side), never as wide as a room.
    var lane: MapGeneratorStairLane = .whole
    /// How the stairs are built: straight, steep, wide, in an L, wound around a post, or a ladder.
    var style: MapGeneratorStairStyle = .straight

    /// The part of a box across the stairs that the stairs take, given the box's own start and size and the length of a square.
    func across(start: CGFloat, size: CGFloat, cell: CGFloat) -> (start: CGFloat, size: CGFloat) {
        guard size > cell * 1.01 else { return (start, size) }
        switch lane {
        case .whole: return (start, size)
        case .near: return (start, cell)
        case .far: return (start + size - cell, cell)
        }
    }
}

/// The steps of the staircases that lead up: every tread is a slab of its own, each one higher than the last, so that the 3D table
/// shows the climb. Stairs that lead down have none: they start on the floor, and the picture of the map draws them.
enum MapGeneratorStairs {
    /// How much a step rises, in meters. The depth of the treads is in `MapGeneratorStairLayout`.
    static let riser: Float = 0.2

    /// The way a staircase leads and where it is entered. `exitStyle` is the stairs exit that links it to the next floor, if any.
    static func stair(of area: MapGeneratorArea, in floor: MapGeneratorFloor, exitStyle: MapGeneratorExitStyle?) -> MapGeneratedStair? {
        guard let kind = area.kind, kind.profile.traits.contains(.stairs),
              let minX = area.cells.map(\.x).min(), let maxX = area.cells.map(\.x).max(),
              let minY = area.cells.map(\.y).min(), let maxY = area.cells.map(\.y).max() else { return nil }
        let direction: MapGeneratorStairDirection = switch (kind, exitStyle) {
        case (.stairsDown, _), (_, .stairsDown?): .down
        default: .up
        }
        let isAlongX = maxX - minX >= maxY - minY
        // Where the door is along the long axis, in cells.
        var doorPosition: Double?
        // Where the door is across the long axis, in cells.
        var doorAcross: Double?
        for cell in area.cells.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
            for side in MapGeneratorSide.allCases {
                let edge = MapGeneratorEdge(cell: cell, side: side)
                guard floor.doors[edge] != nil || floor.entranceEdge == edge else { continue }
                let position: Double = switch side {
                case .north, .south: isAlongX ? Double(cell.x) + 0.5 : Double(cell.y) + (side == .north ? 0 : 1)
                case .west, .east: isAlongX ? Double(cell.x) + (side == .west ? 0 : 1) : Double(cell.y) + 0.5
                }
                doorPosition = doorPosition ?? position
                let across: Double = switch side {
                case .north, .south: isAlongX ? Double(cell.y) + (side == .north ? 0 : 1) : Double(cell.x) + 0.5
                case .west, .east: isAlongX ? Double(cell.y) + 0.5 : Double(cell.x) + (side == .west ? 0 : 1)
                }
                doorAcross = doorAcross ?? across
            }
        }
        let middle = isAlongX ? Double(minX + maxX + 1) / 2 : Double(minY + maxY + 1) / 2
        let isFar = (doorPosition ?? middle - 1) > middle
        let entry: MapGeneratorSide = isAlongX ? (isFar ? .east : .west) : (isFar ? .south : .north)
        // A wider area than one square holds the stairs in a lane on the side of the door; the rest is floor.
        let acrossMiddle = isAlongX ? Double(minY + maxY + 1) / 2 : Double(minX + maxX + 1) / 2
        let acrossSize = isAlongX ? maxY - minY + 1 : maxX - minX + 1
        let lane: MapGeneratorStairLane = acrossSize <= 1 ? .whole : (doorAcross ?? acrossMiddle - 1) > acrossMiddle ? .far : .near
        return MapGeneratedStair(direction: direction, entry: entry, lane: lane)
    }

    /// The treads of a staircase as pieces of furniture of the kind `step`, in meters.
    static func steps(
        of area: MapGeneratorArea, stair: MapGeneratedStair, story: Int, offset: SIMD2<Float>, ceiling: Double, texture: MapGeneratorFloorTexture
    ) -> [RoomScanPlan.Furniture] {
        guard let minX = area.cells.map(\.x).min(), let maxX = area.cells.map(\.x).max(),
              let minY = area.cells.map(\.y).min(), let maxY = area.cells.map(\.y).max() else { return [] }
        let cell = MapGeneratorBuilder.cellMeters
        // Stairs leading down are not raised: they start on the floor and the picture of the map shows their treads and the way down.
        // A raised slab would read as stairs up, and nothing can be lower than the map.
        guard stair.direction == .up else { return [] }
        let low = SIMD2<Float>(Float(minX), Float(minY)) * cell + offset
        let high = SIMD2<Float>(Float(maxX + 1), Float(maxY + 1)) * cell + offset
        let box = CGRect(x: CGFloat(low.x), y: CGFloat(low.y), width: CGFloat(high.x - low.x), height: CGFloat(high.y - low.y))
        let layout = stair.layout(in: box, cell: CGFloat(cell))
        var pieces: [RoomScanPlan.Furniture] = []
        if let ladder = layout.ladder {
            // A ladder goes up to the hatch in the ceiling; it is wood in a dungeon as well.
            pieces.append(RoomScanPlan.Furniture(
                id: stepId(of: area.id, index: 0),
                kind: .ladder,
                story: story,
                center: SIMD2(Float(ladder.center.x), Float(ladder.center.y)),
                width: Float(ladder.width),
                depth: Float(ladder.depth),
                angle: Float(ladder.angle),
                height: max(1.8, Float(ceiling) - 0.1),
                texture: .planks
            ))
        }
        let rise = min(riser, Float(ceiling) * 0.8 / Float(max(layout.levelCount, 1)))
        for (index, tread) in layout.treads.enumerated() {
            pieces.append(RoomScanPlan.Furniture(
                id: stepId(of: area.id, index: index),
                kind: .step,
                story: story,
                center: SIMD2(Float(tread.center.x), Float(tread.center.y)),
                width: Float(tread.width),
                depth: Float(tread.depth),
                angle: Float(tread.angle),
                height: rise * Float(tread.level),
                texture: texture
            ))
        }
        return pieces
    }

    /// How the stairs of an area are built: chosen from what the place is, with the area's size deciding what fits. Wide and L-shaped
    /// stairs need an area wider than a square, an L also a long one. A ladder is for places that are rough, never for a manor.
    static func style(
        of area: MapGeneratorArea, stair: MapGeneratedStair, settings: MapGeneratorSettings, random: inout MapGeneratorRandom
    ) -> MapGeneratorStairStyle {
        guard let minX = area.cells.map(\.x).min(), let maxX = area.cells.map(\.x).max(),
              let minY = area.cells.map(\.y).min(), let maxY = area.cells.map(\.y).max() else { return .straight }
        let isAlongX = stair.entry == .east || stair.entry == .west
        let along = isAlongX ? maxX - minX + 1 : maxY - minY + 1
        let across = isAlongX ? maxY - minY + 1 : maxX - minX + 1
        // The way in from outside is a flight of steps.
        let isEntry = area.kind == .entryStairs
        let purpose = settings.purpose
        func weight(_ favoured: [MapGeneratorPurpose], _ fallback: Double, favoured boost: Double) -> Double {
            favoured.contains(purpose) ? boost : fallback
        }
        var options: [(MapGeneratorStairStyle, Double)] = [(.straight, 4)]
        options.append((.narrow, weight([.hideout, .mine, .sewer, .crypt, .lair, .shrine, .house, .shop], 1, favoured: 2)))
        if across >= 2 {
            options.append((.wide, weight([.manor, .temple, .fortress, .library, .tavern], 1, favoured: 3)))
            if along >= 3, !isEntry {
                options.append((.lShaped, weight([.manor, .house, .tavern, .library, .shop], 0.5, favoured: 2)))
            }
        }
        if !isEntry {
            options.append((.spiral, weight([.fortress, .library, .temple, .crypt, .shrine, .manor], 0, favoured: 1.5)))
            options.append((.ladder, weight([.hideout, .mine, .sewer, .lair, .shop, .house, .tavern], 0, favoured: 2)))
        }
        guard let index = random.weightedIndex(options.map(\.1)) else { return .straight }
        return options[index].0
    }

    /// The same ids for the same staircase, so that a map made again from the same seed has the same entries.
    private static func stepId(of areaId: UUID, index: Int) -> UUID {
        var bytes = areaId.uuid
        bytes.15 = bytes.15 &+ UInt8(truncatingIfNeeded: index + 1)
        bytes.14 ^= 0x5A
        return UUID(uuid: bytes)
    }
}
