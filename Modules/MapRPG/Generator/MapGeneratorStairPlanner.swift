// @copyright André Trettin

import Foundation

/// One floor's view of a staircase: the area it is in on that floor, the floor around it, and how high the room is.
struct MapGeneratorStairView {
    var floorIndex: Int
    var areaIndex: Int
    var area: MapGeneratorArea
    var floor: MapGeneratorFloor
    var ceiling: Double
}

/// Decides how the staircases of a place are built, one stack at a time. A stack is the stairs of one part of a building on every
/// floor (or the two ends of the stairs between two levels of a dungeon), so that:
/// - a spiral is never mixed with another style: a stack is a spiral from bottom to top, or it has none;
/// - a tower is a spiral in four cases out of five, else it has ladders, the last flight to the top floor perhaps a normal stair;
/// - the two floors of a flight have the same stairs (style, height and place), the upper one seen from above;
/// - the highest end of the stairs lies at a wall (see `MapGeneratedStair.layout`).
enum MapGeneratorStairPlanner {
    /// Lets a test or a portfolio build the stairs of one style everywhere it fits.
    @TaskLocal static var forcedStyle: MapGeneratorStairStyle?

    /// How the stairs of a tower are made, by their weights: a spiral; ladders; ladders with a normal stair to the top floor.
    static let towerWeights: [Double] = [0.8, 0.1, 0.1]

    /// The stairs for the views of one stack, from the lowest floor to the highest. The lower floors have stairs going up, the highest
    /// has the end of the flight below it, going down.
    static func plan(
        views: [MapGeneratorStairView], isTower: Bool, settings: MapGeneratorSettings, random: inout MapGeneratorRandom
    ) -> [MapGeneratedStair] {
        guard let first = views.first else { return [] }
        let flights = views.count - 1
        func base(_ index: Int) -> MapGeneratedStair {
            // The highest floor shows the flight below it.
            let flight = min(index, max(flights - 1, 0))
            let kindIsDown = views[index].area.kind == .stairsDown
            let direction: MapGeneratorStairDirection = flights == 0 ? (kindIsDown ? .down : .up) : (index < flights ? .up : .down)
            return MapGeneratedStair(direction: direction, entry: .west, height: views[flight].ceiling)
        }

        var styles: [MapGeneratorStairStyle] = []
        if flights == 0 {
            // A flight of steps on its own (the way in from outside).
            let style = forcedStyle ?? MapGeneratorStairs.style(
                of: first.area, stair: base(0), in: first.floor, settings: settings, random: &random
            )
            styles = [style]
        } else {
            let flightBases = (0..<flights).map(base)
            let canSpiral = (0..<flights).allSatisfy { MapGeneratorStairs.builds(.spiral, height: flightBases[$0].height, in: views[$0].area, floor: views[$0].floor) }
                && MapGeneratorStairs.builds(.spiral, height: flightBases[flights - 1].height, in: views[flights].area, floor: views[flights].floor)
            styles = chooseFlights(
                views: views, bases: flightBases, canSpiral: canSpiral, isTower: isTower, settings: settings, random: &random
            )
        }

        // Both ends of a flight must be able to build the style (the two ends of the stairs of a dungeon lie in rooms of their own):
        // else the first of a straight, a narrow stair and a ladder that both ends can build. A spiral was checked for all of them.
        if flights > 0 {
            for flight in 0..<flights {
                let ends = flight == flights - 1 ? [flight, flights] : [flight]
                func isBuilt(_ style: MapGeneratorStairStyle) -> Bool {
                    ends.allSatisfy { MapGeneratorStairs.builds(style, height: views[flight].ceiling, in: views[$0].area, floor: views[$0].floor) }
                }
                guard styles[flight] != .spiral, !isBuilt(styles[flight]) else { continue }
                styles[flight] = [MapGeneratorStairStyle.straight, .narrow, .ladder].first(where: isBuilt) ?? .ladder
            }
        }

        // The stairs as they are built: a style that does not fit its area is the one that is built instead.
        var stairs: [MapGeneratedStair] = []
        for index in views.indices {
            var stair = base(index)
            let style = styles[min(index, styles.count - 1)]
            stair.style = style
            stairs.append(stair)
        }
        // The last flight and the top floor that shows it are put in the same place; the flights below are put where their own floor
        // has no door in their way.
        var placed = stairs
        let together = flights == 0 ? [0] : [flights - 1, flights]
        let lastOnes = MapGeneratorStairs.placedTogether(together.map { (stairs[$0], views[$0].area, views[$0].floor) })
        for (index, stair) in zip(together, lastOnes) { placed[index] = stair }
        for flight in 0..<max(flights - 1, 0) {
            placed[flight] = MapGeneratorStairs.placedTogether([(stairs[flight], views[flight].area, views[flight].floor)])[0]
        }
        return zip(placed, views).map { stair, view in
            var built = stair
            // The style that is built, so that what is drawn and what is recorded are the same.
            let sized = stair.layout(in: boxOf(view), cell: CGFloat(MapGeneratorBuilder.cellMeters)).style
            built.style = sized
            return built
        }
    }

    /// The styles of the flights of a stack, from the lowest flight up.
    private static func chooseFlights(
        views: [MapGeneratorStairView], bases: [MapGeneratedStair], canSpiral: Bool, isTower: Bool,
        settings: MapGeneratorSettings, random: inout MapGeneratorRandom
    ) -> [MapGeneratorStairStyle] {
        let flights = bases.count
        if let style = forcedStyle {
            let fits = (0..<flights).allSatisfy { MapGeneratorStairs.builds(style, height: bases[$0].height, in: views[$0].area, floor: views[$0].floor) }
            if fits { return [MapGeneratorStairStyle](repeating: style, count: flights) }
        }
        if isTower {
            let weights = [canSpiral ? towerWeights[0] : 0, towerWeights[1], towerWeights[2]]
            switch random.weightedIndex(weights) ?? 1 {
            case 0:
                return [MapGeneratorStairStyle](repeating: .spiral, count: flights)
            case 2:
                // Ladders up to the last floor, which a normal stair leads to.
                var styles = [MapGeneratorStairStyle](repeating: .ladder, count: flights)
                let last = flights - 1
                let normal: [MapGeneratorStairStyle] = [.straight, .narrow]
                if let style = normal.first(where: { MapGeneratorStairs.builds($0, height: bases[last].height, in: views[last].area, floor: views[last].floor) }) {
                    styles[last] = style
                }
                return styles
            default:
                return [MapGeneratorStairStyle](repeating: .ladder, count: flights)
            }
        }
        // Elsewhere the first flight is drawn by what the place is; a spiral there is a spiral all the way up, and any other style
        // is followed by styles that are not a spiral.
        var styles: [MapGeneratorStairStyle] = []
        for flight in 0..<flights {
            let style = MapGeneratorStairs.style(
                of: views[flight].area, stair: bases[flight], in: views[flight].floor, settings: settings, random: &random,
                allowsSpiral: canSpiral && flight == 0
            )
            if style == .spiral, flight == 0 {
                return [MapGeneratorStairStyle](repeating: .spiral, count: flights)
            }
            styles.append(style)
        }
        return styles
    }

    private static func boxOf(_ view: MapGeneratorStairView) -> CGRect {
        MapGeneratorStairs.box(of: view.area, floor: view.floor)
    }
}
