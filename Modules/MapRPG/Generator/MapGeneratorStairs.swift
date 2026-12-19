// @copyright André Trettin

import Foundation

/// Which way a staircase leads.
enum MapGeneratorStairDirection: Equatable, Sendable {
    case up, down
}

/// A staircase of the generated place: the way it leads and the side of its area one steps onto it from.
struct MapGeneratedStair: Equatable, Sendable {
    var direction: MapGeneratorStairDirection
    /// The end of the area where the door is: one walks from there along the stairs.
    var entry: MapGeneratorSide
}

/// The steps of the staircases: every tread is a slab of its own, each one higher than the last when the stairs lead up, and
/// each one lower when they lead down, so that the 3D table shows the climb.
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
        for cell in area.cells.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
            for side in MapGeneratorSide.allCases {
                let edge = MapGeneratorEdge(cell: cell, side: side)
                guard floor.doors[edge] != nil || floor.entranceEdge == edge else { continue }
                let position: Double = switch side {
                case .north, .south: isAlongX ? Double(cell.x) + 0.5 : Double(cell.y) + (side == .north ? 0 : 1)
                case .west, .east: isAlongX ? Double(cell.x) + (side == .west ? 0 : 1) : Double(cell.y) + 0.5
                }
                doorPosition = doorPosition ?? position
            }
        }
        let middle = isAlongX ? Double(minX + maxX + 1) / 2 : Double(minY + maxY + 1) / 2
        let isFar = (doorPosition ?? middle - 1) > middle
        let entry: MapGeneratorSide = isAlongX ? (isFar ? .east : .west) : (isFar ? .south : .north)
        return MapGeneratedStair(direction: direction, entry: entry)
    }

    /// The treads of a staircase as pieces of furniture of the kind `step`, in meters.
    static func steps(
        of area: MapGeneratorArea, stair: MapGeneratedStair, story: Int, offset: SIMD2<Float>, ceiling: Double, texture: MapGeneratorFloorTexture
    ) -> [RoomScanPlan.Furniture] {
        guard let minX = area.cells.map(\.x).min(), let maxX = area.cells.map(\.x).max(),
              let minY = area.cells.map(\.y).min(), let maxY = area.cells.map(\.y).max() else { return [] }
        let cell = MapGeneratorBuilder.cellMeters
        let low = SIMD2<Float>(Float(minX), Float(minY)) * cell + offset
        let high = SIMD2<Float>(Float(maxX + 1), Float(maxY + 1)) * cell + offset
        let isAlongX = stair.entry == .east || stair.entry == .west
        let length = isAlongX ? high.x - low.x : high.y - low.y
        let count = max(2, Int((length / treadDepth).rounded()))
        let tread = length / Float(count)
        let isReversed = stair.entry == .east || stair.entry == .south
        let rise = min(riser, Float(ceiling) * 0.8 / Float(count))
        return (0..<count).map { index in
            // The tread nearest the entry is number 0.
            let along = isReversed ? count - 1 - index : index
            let steps = stair.direction == .up ? index + 1 : count - index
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
