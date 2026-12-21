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
    /// How high the stairs climb in meters: the height of the walls around them, so that one reaches the floor above.
    var height: Double = 2.6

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
    /// The way a staircase leads and where it is entered. `exitStyle` is the stairs exit that links it to the next floor, if any.
    /// `ceiling` is the height the stairs have to climb: the walls around them. The step sizes are in `MapGeneratorStairRule`.
    static func stair(
        of area: MapGeneratorArea, in floor: MapGeneratorFloor, exitStyle: MapGeneratorExitStyle?,
        ceiling: Double = 2.6, style: MapGeneratorStairStyle = .straight
    ) -> MapGeneratedStair? {
        guard let kind = area.kind, kind.profile.traits.contains(.stairs) else { return nil }
        let direction: MapGeneratorStairDirection = switch (kind, exitStyle) {
        case (.stairsDown, _), (_, .stairsDown?): .down
        default: .up
        }
        return placed(MapGeneratedStair(direction: direction, entry: .west, height: ceiling), style: style, area: area, floor: floor)
    }

    // MARK: - Placement

    /// The doors around a stair area, sorted by the wall they are in. Positions are in squares counted from the low end (west or
    /// north) of the area and from its low side.
    private struct DoorSites {
        let isAlongX: Bool
        let alongCount: Int
        let acrossCount: Int
        /// Doors in the long walls: which wall (the high one is south or east) and the square along it.
        var longWalls: [(isHigh: Bool, along: Int)] = []
        /// Doors in the short walls at the ends: which end (the high one is east or south) and the square across.
        var ends: [(isHigh: Bool, across: Int)] = []

        init?(area: MapGeneratorArea, floor: MapGeneratorFloor) {
            guard let minX = area.cells.map(\.x).min(), let maxX = area.cells.map(\.x).max(),
                  let minY = area.cells.map(\.y).min(), let maxY = area.cells.map(\.y).max() else { return nil }
            isAlongX = maxX - minX >= maxY - minY
            alongCount = isAlongX ? maxX - minX + 1 : maxY - minY + 1
            acrossCount = isAlongX ? maxY - minY + 1 : maxX - minX + 1
            for cell in area.cells {
                for side in MapGeneratorSide.allCases {
                    let edge = MapGeneratorEdge(cell: cell, side: side)
                    guard floor.doors[edge] != nil || floor.entranceEdge == edge else { continue }
                    let along = isAlongX ? cell.x - minX : cell.y - minY
                    let across = isAlongX ? cell.y - minY : cell.x - minX
                    switch (isAlongX, side) {
                    case (true, .north), (false, .west): longWalls.append((false, along))
                    case (true, .south), (false, .east): longWalls.append((true, along))
                    case (true, .west), (false, .north): ends.append((false, across))
                    case (true, .east), (false, .south): ends.append((true, across))
                    }
                }
            }
        }

        /// The side the stairs are entered from for the entry at the low or high end.
        func entry(isHigh: Bool) -> MapGeneratorSide {
            isAlongX ? (isHigh ? .east : .west) : (isHigh ? .south : .north)
        }

        /// The area as a box in meters, from the origin.
        var box: CGRect {
            let cell = CGFloat(MapGeneratorBuilder.cellMeters)
            return CGRect(
                x: 0, y: 0, width: CGFloat(isAlongX ? alongCount : acrossCount) * cell, height: CGFloat(isAlongX ? acrossCount : alongCount) * cell
            )
        }
    }

    /// Where the stairs go in the area, for the style given: at the end where the door is, along a long wall that has no door
    /// where the stairs are. The beginning and the end of the stairs may be doors in the short walls. When every wall has a door
    /// the one with the fewest in the way is taken.
    static func placed(
        _ base: MapGeneratedStair, style: MapGeneratorStairStyle, area: MapGeneratorArea, floor: MapGeneratorFloor
    ) -> MapGeneratedStair {
        guard let sites = DoorSites(area: area, floor: floor) else { return base }
        var best: (score: [Double], stair: MapGeneratedStair)?
        let lanes: [MapGeneratorStairLane] = sites.acrossCount <= 1 || style == .wide ? [.whole] : [.near, .far]
        for isHigh in [false, true] {
            for lane in lanes {
                var candidate = base
                candidate.style = style
                candidate.entry = sites.entry(isHigh: isHigh)
                candidate.lane = lane
                let blocked = doorsInTheWay(of: candidate, sites: sites, isHigh: isHigh)
                let endDoors = sites.ends.filter { $0.isHigh == isHigh }
                let isAligned = endDoors.contains { ($0.across * 2 < sites.acrossCount) == (lane == .near) }
                let nearest = sites.longWalls.map { Double(isHigh ? sites.alongCount - 1 - $0.along : $0.along) }.min() ?? 0
                let score = [Double(blocked), endDoors.isEmpty ? 1 : 0, isAligned || lane == .whole ? 0 : 1, nearest, isHigh ? 1 : 0]
                if let current = best, !score.lexicographicallyPrecedes(current.score) { continue }
                best = (score, candidate)
            }
        }
        return best?.stair ?? base
    }

    /// How many doors open onto the stairs from the side: those in the long wall the stairs run along (or both walls for stairs that
    /// take the whole width), where the stairs are. A ladder also needs the short wall behind it free.
    static func doorsInTheWay(of stair: MapGeneratedStair, in area: MapGeneratorArea, floor: MapGeneratorFloor) -> Int {
        guard let sites = DoorSites(area: area, floor: floor) else { return 0 }
        return doorsInTheWay(of: stair, sites: sites, isHigh: stair.entry == .east || stair.entry == .south)
    }

    private static func doorsInTheWay(of stair: MapGeneratedStair, sites: DoorSites, isHigh: Bool) -> Int {
        let layout = stair.layout(in: sites.box, cell: CGFloat(MapGeneratorBuilder.cellMeters))
        let cell = Double(MapGeneratorBuilder.cellMeters)
        let span = Double(layout.span.lowerBound)...Double(layout.span.upperBound)
        let isWholeWidth = stair.lane == .whole || layout.usesBothWalls
        var count = 0
        for door in sites.longWalls {
            let wallIsInTheWay = isWholeWidth || door.isHigh == (stair.lane == .far)
            guard wallIsInTheWay else { continue }
            // The square the door is in, from the entry end.
            let start = Double(isHigh ? sites.alongCount - 1 - door.along : door.along) * cell
            if start < span.upperBound - 0.01, start + cell > span.lowerBound + 0.01 { count += 1 }
        }
        if layout.ladder != nil {
            // The ladder stands against the short wall at the far end.
            let isFarHigh = !isHigh
            count += sites.ends.count { $0.isHigh == isFarHigh && (isWholeWidth || ($0.across * 2 < sites.acrossCount) == (stair.lane == .near)) }
        }
        return count
    }

    /// The treads of a staircase as pieces of furniture of the kind `step`, in meters.
    static func steps(
        of area: MapGeneratorArea, stair: MapGeneratedStair, story: Int, offset: SIMD2<Float>, texture: MapGeneratorFloorTexture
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
                height: max(1.8, Float(stair.height) - 0.1),
                texture: .planks
            ))
        }
        // Every riser is the same: the climb divided by the number of risers, the last of which leads onto the floor above.
        let rise = Float(stair.height) / Float(max(layout.riserCount, 1))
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
    /// A style whose stairs would have a door beside them wherever they are put is left out; a straight stair is always possible.
    static func style(
        of area: MapGeneratorArea, stair: MapGeneratedStair, in floor: MapGeneratorFloor,
        settings: MapGeneratorSettings, random: inout MapGeneratorRandom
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
        // The draw is made over all options, so a door somewhere does not change what the random numbers decide elsewhere.
        guard let index = random.weightedIndex(options.map(\.1)) else { return .straight }
        let chosen = options[index].0
        let isFree = doorsInTheWay(of: placed(stair, style: chosen, area: area, floor: floor), in: area, floor: floor) == 0
        if isFree || chosen == .straight { return chosen }
        // Another style that has room for its stairs beside no door, by the weights; else the straight one.
        let free = options.filter { option in
            option.0 != chosen && doorsInTheWay(of: placed(stair, style: option.0, area: area, floor: floor), in: area, floor: floor) == 0
        }
        guard let second = random.weightedIndex(free.map(\.1)) else { return .straight }
        return free[second].0
    }

    /// The same ids for the same staircase, so that a map made again from the same seed has the same entries.
    private static func stepId(of areaId: UUID, index: Int) -> UUID {
        var bytes = areaId.uuid
        bytes.15 = bytes.15 &+ UInt8(truncatingIfNeeded: index + 1)
        bytes.14 ^= 0x5A
        return UUID(uuid: bytes)
    }
}
