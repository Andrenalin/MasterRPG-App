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
    /// The style that was built, which is not the style asked for when that did not fit.
    var style: MapGeneratorStairStyle = .straight
    var treads: [MapGeneratorStairTread] = []
    var ladder: MapGeneratorStairLadder?
    /// The way one walks, from the entry to the top: the points of the arrow on the picture.
    var guide: [CGPoint] = []
    /// How many risers the climb has: the treads are one fewer, because the last riser leads onto the floor above.
    var riserCount = 1
    /// The part of the area along the stairs that they take, measured from the entry end, in the unit of the box. It always ends at
    /// the far end of the area: the highest end of the stairs is at a wall.
    var span: ClosedRange<CGFloat> = 0...0
    /// Whether the stairs need both long walls of the area free of doors: wide, L-shaped and spiral stairs reach across the area.
    var usesBothWalls = false

    /// How many steps high the stairs are.
    var levelCount: Int { treads.map(\.level).max() ?? 0 }
}

/// How a staircase is dimensioned: the default step sizes and the height it has to climb decide how many steps there are and how
/// long the stairs are, so a staircase never stretches over a whole long room.
enum MapGeneratorStairRule {
    /// A comfortable step: 19 cm high and 27 cm deep (twice the riser plus the tread is about a pace, 65 cm).
    static let riser = 0.19
    static let tread = 0.27
    /// A steep step, for a narrow stair: 23 cm high, 20 cm deep.
    static let steepRiser = 0.23
    static let steepTread = 0.2
    /// The most a stair may be squeezed: treads this deep and risers this high are still safe to walk.
    static let leastTread = 0.22
    static let leastSteepTread = 0.17
    static let highestRiser = 0.22
    static let highestSteepRiser = 0.25

    /// How many risers a climb of `rise` meters has.
    static func risers(rise: Double, riser: Double) -> Int {
        max(2, Int((rise / riser).rounded()))
    }

    /// The straight flight for a climb of `rise` meters in `available` meters: the number of risers and the depth of a tread. The
    /// steps keep their default size when they fit; otherwise they are squeezed, then made steeper; `nil` when even that is too
    /// long for the room.
    static func flight(rise: Double, available: Double, steep: Bool) -> (risers: Int, tread: Double)? {
        let risers = risers(rise: rise, riser: steep ? steepRiser : riser)
        let ideal = steep ? steepTread : tread
        let least = steep ? leastSteepTread : leastTread
        if Double(risers - 1) * ideal <= available { return (risers, ideal) }
        if available / Double(risers - 1) >= least { return (risers, available / Double(risers - 1)) }
        let steeper = max(2, Int((rise / (steep ? highestSteepRiser : highestRiser)).rounded(.up)))
        if available / Double(steeper - 1) >= least { return (steeper, available / Double(steeper - 1)) }
        return nil
    }
}

extension MapGeneratedStair {
    /// The sizes of the parts of the stairs, in meters. The steps themselves follow `MapGeneratorStairRule`.
    private static let narrowWidth: CGFloat = 0.9
    private static let ladderWidth: CGFloat = 0.5
    private static let ladderDepth: CGFloat = 0.12
    private static let spiralDiameter: CGFloat = 2.2

    /// The style that is built: an L needs room for two flights, so a smaller area gets a straight stair instead. Stairs that do not
    /// fit the length of the area even squeezed and made steeper become a ladder, never a spiral: a spiral is never mixed with
    /// another style in the stairs of a part (the planner decides that for the whole stack and checks it fits beforehand).
    func builtStyle(across: CGFloat, along: CGFloat, cell: CGFloat) -> MapGeneratorStairStyle {
        let meter = cell / CGFloat(MapGeneratorBuilder.cellMeters)
        var built = style
        if built == .wide, across < cell * 1.5 { built = .straight }
        if built == .lShaped, across < cell * 1.9 || along < cell * 2.9 || lShape(across: Double(across / meter), along: Double(along / meter)) == nil {
            built = .straight
        }
        if built == .narrow, MapGeneratorStairRule.flight(rise: height, available: Double(along / meter), steep: true) == nil {
            built = .straight
        }
        if built == .straight || built == .wide,
           MapGeneratorStairRule.flight(rise: height, available: Double(along / meter), steep: false) == nil {
            built = .ladder
        }
        return built
    }

    /// The two flights of an L in an area of `across` by `along` meters: how many treads the first and the second flight have and
    /// how deep a tread of each is. The landing in the corner at the far wall is one square; the second flight leaves it across the
    /// area and ends at the far side wall, so the highest end is at a wall. `nil` when the flights do not fit.
    func lShape(across: Double, along: Double) -> (first: Int, second: Int, tread: Double, secondTread: Double)? {
        let landing = Double(MapGeneratorBuilder.cellMeters)
        let treads = MapGeneratorStairRule.risers(rise: height, riser: MapGeneratorStairRule.riser) - 1
        let sideRun = across - landing
        guard sideRun > 0.4 else { return nil }
        let second = max(1, Int((sideRun / MapGeneratorStairRule.tread).rounded()))
        let first = treads - 1 - second
        guard first >= 2 else { return nil }
        // The second flight fills the way to the wall; its treads may be a little deeper or shallower than the default.
        let secondTread = sideRun / Double(second)
        guard secondTread >= MapGeneratorStairRule.leastTread, secondTread <= 0.4 else { return nil }
        // The first flight and the landing lie along the area; squeeze the treads when they do not fit.
        let tread = min(MapGeneratorStairRule.tread, (along - landing) / Double(first))
        guard tread >= MapGeneratorStairRule.leastTread else { return nil }
        return (first, second, tread, secondTread)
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
        result.style = style

        switch style {
        case .straight, .narrow, .wide:
            var t0: CGFloat = style == .wide ? 0 : lane.start
            var width: CGFloat = style == .wide ? wholeAcross : lane.size
            let narrow = style == .narrow
            if narrow {
                let slim = min(width, Self.narrowWidth * meter)
                t0 += (width - slim) / 2
                width = slim
            }
            // The steps keep their default size and the stairs end where the last tread does; the rest of the area is floor.
            let flight = MapGeneratorStairRule.flight(rise: height, available: Double(length / meter), steep: narrow)
                ?? (MapGeneratorStairRule.risers(rise: height, riser: MapGeneratorStairRule.riser), MapGeneratorStairRule.tread)
            let depth = CGFloat(flight.tread) * meter
            let count = flight.risers - 1
            result.riserCount = flight.risers
            // The highest end is at the far wall; what is left of a long area is floor in front of the lowest step.
            let run = depth * CGFloat(count)
            let start = length - run
            result.treads = (0..<count).map { index in
                tread(start + CGFloat(index) * depth, start + CGFloat(index + 1) * depth, t0, t0 + width, level: index + 1)
            }
            result.span = start...length
            result.usesBothWalls = style == .wide
            result.guide = [world(start + run * 0.1, t0 + width / 2), world(start + run * 0.85, t0 + width / 2)]

        case .lShaped:
            // The landing is the square in the corner at the far wall; the first flight runs along the lane from the entry to it,
            // and the second flight leaves it across the area, away from the lane, and ends at the side wall. What lies before the
            // first flight is floor.
            let laneStart = lane.start
            let isTowardsHigh = laneStart < wholeAcross / 2
            guard let shape = lShape(across: Double(wholeAcross / meter), along: Double(length / meter)) else { break }
            let depth = CGFloat(shape.tread) * meter
            let secondDepth = CGFloat(shape.secondTread) * meter
            let landingStart = length - cell
            let flightStart = landingStart - depth * CGFloat(shape.first)
            for index in 0..<shape.first {
                result.treads.append(tread(
                    flightStart + CGFloat(index) * depth, flightStart + CGFloat(index + 1) * depth, laneStart, laneStart + cell, level: index + 1
                ))
            }
            result.treads.append(tread(landingStart, length, laneStart, laneStart + cell, level: shape.first + 1))
            for index in 0..<shape.second {
                let near = isTowardsHigh ? laneStart + cell + CGFloat(index) * secondDepth : laneStart - CGFloat(index + 1) * secondDepth
                result.treads.append(tread(landingStart, length, near, near + secondDepth, level: shape.first + 2 + index))
            }
            result.riserCount = result.treads.count + 1
            result.span = flightStart...length
            result.usesBothWalls = true
            let landing = laneStart + cell / 2
            let reach = secondDepth * CGFloat(shape.second) * 0.85
            let end = isTowardsHigh ? laneStart + cell + reach : laneStart - reach
            result.guide = [
                world(flightStart + depth * CGFloat(shape.first) * 0.15, landing), world(landingStart + cell / 2, landing), world(landingStart + cell / 2, end)
            ]

        case .spiral:
            // Wedges around a post in the corner at the far wall, the first one pointing back at the entry, turning on from there.
            let diameter = min(wholeAcross - cell * 0.07, length - cell * 0.07, Self.spiralDiameter * meter)
            let radius = diameter / 2
            let middleS = length - radius - cell * 0.035
            let middleT = wholeAcross / 2
            let risers = MapGeneratorStairRule.risers(rise: height, riser: MapGeneratorStairRule.riser)
            let count = risers - 1
            result.riserCount = risers
            result.span = (middleS - radius)...length
            result.usesBothWalls = true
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
            var guide = [world(max(cell * 0.05, middleS - radius - cell * 0.02), middleT)]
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
            result.span = max(0, length - cell)...length
        }
        // The stairs are the same seen from above or below; one who goes down starts at the highest end, at the far wall.
        if direction == .down { result.guide.reverse() }
        return result
    }
}
