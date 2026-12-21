// @copyright André Trettin

import Foundation

/// Lays out one floor of a tower: a square on the grid with a spiral staircase two squares across in a corner (when the tower has
/// more floors than one), and the rest of the floor for one room, or for a few in a big tower. The corners of a round tower are cut
/// later, by the composer, when it is known that nothing stands next to them.
enum MapGeneratorTowerLayout {
    static func layout(
        rooms: [MapGeneratorProgramRoom],
        rect: MapGeneratorRect,
        facing: MapGeneratorSide?,
        stairAtLowEnd: Bool,
        settings: MapGeneratorSettings,
        random: inout MapGeneratorRandom
    ) -> MapGeneratorFloor {
        var floor = MapGeneratorFloor()
        let stair = rooms.first { $0.profile.traits.contains(.stairs) }
        let others = rooms.filter { !$0.profile.traits.contains(.stairs) }.sorted { $0.area > $1.area }

        var remaining = Set(rect.cells)
        var stairArea: Int?
        if let stair {
            var cells = Set(stairRect(in: rect, facing: facing ?? .north, atLowEnd: stairAtLowEnd).cells)
            // A tower floor that is nothing but its staircase.
            if others.isEmpty { cells = remaining }
            stairArea = floor.addArea(id: stair.id, kind: stair.kind, cells: cells)
            remaining.subtract(cells)
        }
        guard !others.isEmpty, !remaining.isEmpty else { return floor }

        let parts = partition(remaining, into: others.count).sorted { $0.count > $1.count }
        var areas: [Int] = []
        for (room, cells) in zip(others, parts) {
            areas.append(floor.addArea(id: room.id, kind: room.kind, cells: cells))
        }

        // The staircase opens to a room it touches; rooms that touch are joined by a door, until all are one piece.
        var component: [Int: Int] = [:]
        for index in floor.areas.indices { component[index] = index }
        func join(_ first: Int, _ second: Int, style: MapGeneratorDoorStyle) {
            guard let from = component[first], let into = component[second], from != into,
                  let edge = sharedEdge(floor, first, second) else { return }
            floor.addDoor(from: edge.cell, side: edge.side, style: style)
            for key in component.keys where component[key] == into { component[key] = from }
        }
        if let stairArea {
            for area in areas { join(stairArea, area, style: .opening) }
        }
        for first in areas.indices {
            for second in areas.indices where second > first {
                join(areas[first], areas[second], style: random.chance(settings.condition.openingChance) ? .opening : .door)
            }
        }
        return floor
    }

    /// The two squares across the staircase takes in the corner of the side that faces the building.
    private static func stairRect(in rect: MapGeneratorRect, facing: MapGeneratorSide, atLowEnd: Bool) -> MapGeneratorRect {
        let across = 2
        switch facing {
        case .north: return MapGeneratorRect(x: atLowEnd ? rect.x : rect.maxX - across, y: rect.y, width: across, height: across)
        case .south: return MapGeneratorRect(x: atLowEnd ? rect.x : rect.maxX - across, y: rect.maxY - across, width: across, height: across)
        case .west: return MapGeneratorRect(x: rect.x, y: atLowEnd ? rect.y : rect.maxY - across, width: across, height: across)
        case .east: return MapGeneratorRect(x: rect.maxX - across, y: atLowEnd ? rect.y : rect.maxY - across, width: across, height: across)
        }
    }

    /// A square of `first` and the side of it that touches `second`; the middle one of all such, so that it is no corner.
    private static func sharedEdge(_ floor: MapGeneratorFloor, _ first: Int, _ second: Int) -> (cell: MapGeneratorCell, side: MapGeneratorSide)? {
        var found: [(cell: MapGeneratorCell, side: MapGeneratorSide)] = []
        for cell in floor.areas[first].cells.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
            for side in MapGeneratorSide.allCases where floor.owner[cell.moved(side)] == second {
                found.append((cell, side))
            }
        }
        guard !found.isEmpty else { return nil }
        return found[found.count / 2]
    }

    // MARK: - Splitting a floor into rooms

    /// Whether the squares are one piece.
    static func isConnected(_ cells: Set<MapGeneratorCell>) -> Bool {
        guard let first = cells.min(by: { ($0.y, $0.x) < ($1.y, $1.x) }) else { return true }
        var seen: Set<MapGeneratorCell> = []
        var stack = [first]
        while let cell = stack.popLast() {
            guard cells.contains(cell), seen.insert(cell).inserted else { continue }
            for side in MapGeneratorSide.allCases { stack.append(cell.moved(side)) }
        }
        return seen.count == cells.count
    }

    /// `count` rooms from a set of squares, each one piece: cut along a straight line where that keeps both halves in one piece,
    /// grown from seeds where it does not.
    static func partition(_ cells: Set<MapGeneratorCell>, into count: Int) -> [Set<MapGeneratorCell>] {
        guard count > 1, cells.count >= count * 2 else { return [cells] }
        let xs = cells.map(\.x)
        let ys = cells.map(\.y)
        let isWide = (xs.max() ?? 0) - (xs.min() ?? 0) >= (ys.max() ?? 0) - (ys.min() ?? 0)
        let leftCount = count / 2
        let target = cells.count * leftCount / count
        for alongX in isWide ? [true, false] : [false, true] {
            var best: (left: Set<MapGeneratorCell>, right: Set<MapGeneratorCell>)?
            var bestGap = Int.max
            let values = Set(cells.map { alongX ? $0.x : $0.y }).sorted()
            for cut in values.dropFirst() {
                let left = cells.filter { (alongX ? $0.x : $0.y) < cut }
                let right = cells.subtracting(left)
                guard left.count >= leftCount * 2, right.count >= (count - leftCount) * 2, isConnected(left), isConnected(right) else { continue }
                let gap = abs(left.count - target)
                if gap < bestGap {
                    bestGap = gap
                    best = (left, right)
                }
            }
            if let best {
                return partition(best.left, into: leftCount) + partition(best.right, into: count - leftCount)
            }
        }
        return grow(cells, into: count)
    }

    /// Rooms grown one square at a time from `count` seeds that are far apart; every room stays one piece.
    private static func grow(_ cells: Set<MapGeneratorCell>, into count: Int) -> [Set<MapGeneratorCell>] {
        let ordered = cells.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        var seeds = [ordered[0]]
        while seeds.count < count {
            let next = ordered.max { lhs, rhs in
                func nearest(_ cell: MapGeneratorCell) -> Int {
                    seeds.map { abs($0.x - cell.x) + abs($0.y - cell.y) }.min() ?? 0
                }
                return nearest(lhs) < nearest(rhs)
            }
            guard let next else { break }
            seeds.append(next)
        }
        var rooms = seeds.map { Set([$0]) }
        var taken = Set(seeds)
        var progressed = true
        while taken.count < cells.count, progressed {
            progressed = false
            for index in rooms.indices {
                let edge = rooms[index].sorted { ($0.y, $0.x) < ($1.y, $1.x) }
                    .flatMap { cell in MapGeneratorSide.allCases.map { cell.moved($0) } }
                    .first { cells.contains($0) && !taken.contains($0) }
                if let edge {
                    rooms[index].insert(edge)
                    taken.insert(edge)
                    progressed = true
                }
            }
        }
        return rooms
    }
}
