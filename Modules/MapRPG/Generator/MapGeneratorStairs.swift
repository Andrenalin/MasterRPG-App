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
    /// How deep a tread is and how much a step rises, in meters.
    static let treadDepth: Float = 0.5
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
        let isAlongX = stair.entry == .east || stair.entry == .west
        // Stairs leading down are not raised: they start on the floor and the picture of the map shows their treads and the way down.
        // A raised slab would read as stairs up, and nothing can be lower than the map.
        guard stair.direction == .up else { return [] }
        var low = SIMD2<Float>(Float(minX), Float(minY)) * cell + offset
        var high = SIMD2<Float>(Float(maxX + 1), Float(maxY + 1)) * cell + offset
        // Only the lane of the stairs is stepped.
        if isAlongX {
            let lane = stair.across(start: CGFloat(low.y), size: CGFloat(high.y - low.y), cell: CGFloat(cell))
            (low.y, high.y) = (Float(lane.start), Float(lane.start + lane.size))
        } else {
            let lane = stair.across(start: CGFloat(low.x), size: CGFloat(high.x - low.x), cell: CGFloat(cell))
            (low.x, high.x) = (Float(lane.start), Float(lane.start + lane.size))
        }
        let length = isAlongX ? high.x - low.x : high.y - low.y
        let count = max(2, Int((length / treadDepth).rounded()))
        let tread = length / Float(count)
        let isReversed = stair.entry == .east || stair.entry == .south
        let rise = min(riser, Float(ceiling) * 0.8 / Float(count))
        return (0..<count).map { index in
            // The tread nearest the entry is number 0.
            let along = isReversed ? count - 1 - index : index
            let steps = index + 1
            let center = isAlongX
                ? SIMD2<Float>(low.x + (Float(along) + 0.5) * tread, (low.y + high.y) / 2)
                : SIMD2<Float>((low.x + high.x) / 2, low.y + (Float(along) + 0.5) * tread)
            return RoomScanPlan.Furniture(
                id: stepId(of: area.id, index: index),
                kind: .step,
                story: story,
                center: center,
                width: isAlongX ? tread : high.x - low.x,
                depth: isAlongX ? high.y - low.y : tread,
                angle: 0,
                height: rise * Float(steps),
                texture: texture
            )
        }
    }

    /// The same ids for the same staircase, so that a map made again from the same seed has the same entries.
    private static func stepId(of areaId: UUID, index: Int) -> UUID {
        var bytes = areaId.uuid
        bytes.15 = bytes.15 &+ UInt8(truncatingIfNeeded: index + 1)
        bytes.14 ^= 0x5A
        return UUID(uuid: bytes)
    }
}
