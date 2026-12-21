// @copyright André Trettin

import CoreGraphics
import Foundation

/// How a staircase is built. The generator picks one for every staircase from the place it is in and the room it has.
enum MapGeneratorStairStyle: Equatable, Sendable, CaseIterable {
    /// Straight, one square (1.5 m) wide: room for two people side by side.
    case straight
    /// Straight and steep, not even a square wide: for a cramped spot.
    case narrow
    /// Straight across the whole area, up to two squares wide.
    case wide
    /// A flight, a landing in the corner, and a second flight turned a quarter.
    case lShaped
    /// Treads wound around a post.
    case spiral
    /// A ladder against the far wall.
    case ladder
}

/// One tread of a staircase from above: its middle, its size and its turn, in the unit of the box the layout was made for. The size
/// is the one before the turn (`width` across x, `depth` along y), like a piece of furniture.
struct MapGeneratorStairTread: Equatable, Sendable {
    var center: CGPoint
    var width: CGFloat
    var depth: CGFloat
    var angle: CGFloat
    /// How many steps above the floor the top of the tread is: 1 for the one nearest the entry, then 2, and so on.
    var level: Int
}

/// The ladder of a staircase: a thin piece against the far wall, with its back to the wall.
struct MapGeneratorStairLadder: Equatable, Sendable {
    var center: CGPoint
    var width: CGFloat
    var depth: CGFloat
    var angle: CGFloat
}

/// Where the parts of a staircase are, from above. The unit is the one of the box it was made for: meters for the 3D table, pixels
/// for the picture of the map.
struct MapGeneratorStairLayout: Equatable, Sendable {
    var treads: [MapGeneratorStairTread] = []
    var ladder: MapGeneratorStairLadder?
    /// The way one walks, from the entry to the top: the points of the arrow on the picture.
    var guide: [CGPoint] = []

    /// How many steps high the stairs are.
    var levelCount: Int { treads.map(\.level).max() ?? 0 }
}

extension MapGeneratedStair {
    /// How deep a tread of each style is, in meters. A narrow stair is steeper.
    private static let straightTread: CGFloat = 0.5
    private static let narrowTread: CGFloat = 0.4
    private static let narrowWidth: CGFloat = 0.9
    private static let ladderWidth: CGFloat = 0.5
    private static let ladderDepth: CGFloat = 0.12
    private static let spiralTreadCount = 12
    private static let spiralDiameter: CGFloat = 2.2

    /// The style that is built: an L needs room for two flights, so a smaller area gets a straight stair instead.
    func builtStyle(across: CGFloat, along: CGFloat, cell: CGFloat) -> MapGeneratorStairStyle {
        switch style {
        case .wide where across < cell * 1.5: .straight
        case .lShaped where across < cell * 1.9 || along < cell * 2.9: .straight
        default: style
        }
    }

    /// The parts of the stairs inside `box`, the box around the stair area, with `cell` the length of a square in the box's unit.
    func layout(in box: CGRect, cell: CGFloat) -> MapGeneratorStairLayout {
        let meter = cell / CGFloat(MapGeneratorBuilder.cellMeters)
        let isAlongX = entry == .east || entry == .west
        let isReversed = entry == .east || entry == .south
        // The frame of the stairs: `s` runs from the entry to the far end, `t` across the area from its low side (north or west).
        let length = isAlongX ? box.width : box.height
        let wholeAcross = isAlongX ? box.height : box.width
        let sVector = isAlongX ? CGPoint(x: isReversed ? -1 : 1, y: 0) : CGPoint(x: 0, y: isReversed ? -1 : 1)
        let tVector = isAlongX ? CGPoint(x: 0, y: 1) : CGPoint(x: 1, y: 0)
        let origin = isAlongX
            ? CGPoint(x: isReversed ? box.maxX : box.minX, y: box.minY)
            : CGPoint(x: box.minX, y: isReversed ? box.maxY : box.minY)
        func world(_ s: CGFloat, _ t: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + sVector.x * s + tVector.x * t, y: origin.y + sVector.y * s + tVector.y * t)
        }
        /// A tread that fills `s0...s1` along and `t0...t1` across, square to the box.
        func tread(_ s0: CGFloat, _ s1: CGFloat, _ t0: CGFloat, _ t1: CGFloat, level: Int) -> MapGeneratorStairTread {
            MapGeneratorStairTread(
                center: world((s0 + s1) / 2, (t0 + t1) / 2),
                width: isAlongX ? s1 - s0 : t1 - t0,
                depth: isAlongX ? t1 - t0 : s1 - s0,
                angle: 0,
                level: level
            )
        }
        // The strip across that straight stairs use: the lane of the stair, or all of it.
        let lane = across(start: 0, size: wholeAcross, cell: cell)
        let style = builtStyle(across: wholeAcross, along: length, cell: cell)
        var result = MapGeneratorStairLayout()

        switch style {
        case .straight, .narrow, .wide:
            var t0: CGFloat = style == .wide ? 0 : lane.start
            var width: CGFloat = style == .wide ? wholeAcross : lane.size
            let treadDepth = (style == .narrow ? Self.narrowTread : Self.straightTread) * meter
            if style == .narrow {
                let narrow = min(width, Self.narrowWidth * meter)
                t0 += (width - narrow) / 2
                width = narrow
            }
            let count = max(2, Int((length / treadDepth).rounded()))
            let depth = length / CGFloat(count)
            result.treads = (0..<count).map { index in
                tread(CGFloat(index) * depth, CGFloat(index + 1) * depth, t0, t0 + width, level: index + 1)
            }
            result.guide = [world(length * 0.3, t0 + width / 2), world(length * 0.9, t0 + width / 2)]

        case .lShaped:
            // The first flight runs along the lane to the far corner, the landing is the square there, and the second flight
            // leaves it across the area, away from the lane.
            let laneStart = lane.start
            let isTowardsHigh = laneStart < wholeAcross / 2
            let flight = length - cell
            let firstCount = max(2, Int((flight / (Self.straightTread * meter)).rounded()))
            let firstDepth = flight / CGFloat(firstCount)
            for index in 0..<firstCount {
                result.treads.append(tread(CGFloat(index) * firstDepth, CGFloat(index + 1) * firstDepth, laneStart, laneStart + cell, level: index + 1))
            }
            result.treads.append(tread(flight, length, laneStart, laneStart + cell, level: firstCount + 1))
            let secondLength = wholeAcross - cell
            let secondCount = max(1, Int((secondLength / (Self.straightTread * meter)).rounded()))
            let secondDepth = secondLength / CGFloat(secondCount)
            for index in 0..<secondCount {
                let near = isTowardsHigh ? laneStart + cell + CGFloat(index) * secondDepth : laneStart - CGFloat(index + 1) * secondDepth
                result.treads.append(tread(flight, length, near, near + secondDepth, level: firstCount + 2 + index))
            }
            let landing = laneStart + cell / 2
            let end = isTowardsHigh ? wholeAcross - cell * 0.1 : cell * 0.1
            result.guide = [world(length * 0.3, landing), world(flight + cell / 2, landing), world(flight + cell / 2, end)]

        case .spiral:
            // Wedges around a post at the far end, the first one pointing back at the entry, turning on from there.
            let diameter = min(wholeAcross - cell * 0.07, Self.spiralDiameter * meter)
            let radius = diameter / 2
            let middleS = length - radius - cell * 0.03
            let middleT = wholeAcross / 2
            let count = Self.spiralTreadCount
            let treadDepth = 2 * .pi * radius * 0.7 / CGFloat(count) * 1.1
            for index in 0..<count {
                let turn = CGFloat.pi + CGFloat(index) * 2 * .pi / CGFloat(count)
                let direction = CGPoint(x: cos(turn), y: sin(turn))
                let center = world(middleS + direction.x * radius / 2, middleT + direction.y * radius / 2)
                let toWorld = CGPoint(x: direction.x * sVector.x + direction.y * tVector.x, y: direction.x * sVector.y + direction.y * tVector.y)
                result.treads.append(MapGeneratorStairTread(
                    center: center, width: radius, depth: treadDepth, angle: atan2(toWorld.y, toWorld.x), level: index + 1
                ))
            }
            var guide = [world(length * 0.3, middleT)]
            for step in 0...6 {
                let turn = CGFloat.pi + CGFloat(step) * 2 * .pi * 0.85 / 6
                guide.append(world(middleS + cos(turn) * radius * 0.62, middleT + sin(turn) * radius * 0.62))
            }
            result.guide = guide

        case .ladder:
            let middleT = lane.start + lane.size / 2
            let depth = Self.ladderDepth * meter
            let backS = length - depth / 2 - cell * 0.015
            // The piece's back is the side of its negative y; it points at the far wall.
            result.ladder = MapGeneratorStairLadder(
                center: world(backS, middleT), width: Self.ladderWidth * meter, depth: depth,
                angle: atan2(sVector.x, -sVector.y)
            )
            result.guide = [world(length * 0.3, middleT), world(length - cell * 0.45, middleT)]
        }
        return result
    }
}
