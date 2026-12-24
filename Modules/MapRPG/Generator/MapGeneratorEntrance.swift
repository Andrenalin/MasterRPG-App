// @copyright André Trettin

import Foundation

/// Gives a floor its way in from outside, after the rooms are laid out: a building gets a door, a gate or a terrace, a
/// dungeon gets steps up to the surface, a cave gets a tunnel or an opening. The way is one more area next to the first
/// room, or a change of its wall; nothing that was laid out moves.
enum MapGeneratorEntranceBuilder {
    /// The squares a way in reaches out from the first room.
    static let reach = 3

    static func add(to floor: inout MapGeneratorFloor, settings: MapGeneratorSettings, random: inout MapGeneratorRandom) {
        switch settings.structure {
        case .building: addToBuilding(&floor, settings: settings, random: &random)
        case .dungeon: addSteps(&floor, random: &random)
        case .cave: addCaveWay(&floor, random: &random)
        }
    }

    // MARK: - Building

    /// The ways in a purpose is built with, with their weights.
    static func buildingStyles(for purpose: MapGeneratorPurpose) -> [(MapGeneratorEntranceStyle, Double)] {
        switch purpose {
        case .house: [(.door, 5), (.terrace, 1)]
        case .manor: [(.terrace, 3), (.door, 2), (.gate, 1)]
        case .tavern: [(.door, 3), (.terrace, 2)]
        case .temple: [(.gate, 3), (.door, 2), (.terrace, 1)]
        case .fortress: [(.gate, 1)]
        case .library: [(.door, 3), (.terrace, 1)]
        case .hospital, .office: [(.gate, 3), (.door, 1)]
        case .warehouse: [(.gate, 2), (.door, 1)]
        case .bar, .cantina: [(.door, 3), (.terrace, 1)]
        default: [(.door, 1)]
        }
    }

    private static func addToBuilding(_ floor: inout MapGeneratorFloor, settings: MapGeneratorSettings, random: inout MapGeneratorRandom) {
        guard let edge = floor.entranceEdge, !edge.isHorizontal else { return }
        let cell = MapGeneratorCell(x: edge.x, y: edge.y)
        guard let hall = floor.owner[cell] else { return }

        let styles = buildingStyles(for: settings.purpose)
        var style = styles[random.weightedIndex(styles.map(\.1)) ?? 0].0
        var entranceArea = hall
        if style == .gate, !addGate(&floor, next: cell, hall: hall) { style = .door }
        if style == .terrace {
            if let terrace = addTerrace(&floor, entrance: cell, hall: hall, random: &random) {
                entranceArea = terrace
            } else {
                style = .door
            }
        }
        floor.entrance = MapGeneratorFloorEntrance(style: style, area: entranceArea, side: .west)
    }

    /// A second door beside the first, in the same wall: a double door.
    private static func addGate(_ floor: inout MapGeneratorFloor, next cell: MapGeneratorCell, hall: Int) -> Bool {
        for step in [1, -1] {
            let other = MapGeneratorCell(x: cell.x, y: cell.y + step)
            guard floor.owner[other] == hall, floor.owner[other.moved(.west)] == nil else { continue }
            floor.doors[MapGeneratorEdge(cell: other, side: .west)] = .door
            return true
        }
        return false
    }

    /// A paved area outside the wall, three squares deep, as wide as the wall allows up to five squares, with the door in it.
    private static func addTerrace(
        _ floor: inout MapGeneratorFloor, entrance cell: MapGeneratorCell, hall: Int, random: inout MapGeneratorRandom
    ) -> Int? {
        var rows = [cell.y]
        for direction in [1, -1] {
            var y = cell.y + direction
            while abs(y - cell.y) <= 2, floor.owner[MapGeneratorCell(x: cell.x, y: y)] == hall {
                rows.append(y)
                y += direction
            }
        }
        rows.sort()
        var cells: [MapGeneratorCell] = []
        for row in rows {
            for depth in 1...reach {
                let outside = MapGeneratorCell(x: cell.x - depth, y: row)
                guard floor.owner[outside] == nil else { return nil }
                cells.append(outside)
            }
        }
        let index = floor.addArea(id: random.uuid(), kind: .terrace, cells: cells)
        floor.addDoor(from: MapGeneratorCell(x: cell.x - 1, y: cell.y), side: .east, style: .door)
        return index
    }

    // MARK: - Dungeon

    /// Steps up to the surface, outside a wall of the first room, two squares wide when the wall allows it.
    private static func addSteps(_ floor: inout MapGeneratorFloor, random: inout MapGeneratorRandom) {
        guard let placement = findPlacement(in: floor, width: 2, depth: reach, random: &random) else { return }
        let index = attach(&floor, kind: .entryStairs, placement: placement, random: &random)
        floor.entrance = MapGeneratorFloorEntrance(style: .stairs, area: index, side: placement.side)
    }

    // MARK: - Cave

    /// A long narrow tunnel or a wide opening at the first chamber; the far end stays open to the outside.
    private static func addCaveWay(_ floor: inout MapGeneratorFloor, random: inout MapGeneratorRandom) {
        let isTunnel = random.chance(0.5)
        let width = isTunnel ? 1 : 3
        let depth = isTunnel ? random.int(4...6) : 2
        guard let placement = findPlacement(in: floor, width: width, depth: depth, random: &random) else { return }
        let index = attach(&floor, kind: isTunnel ? .entranceTunnel : .caveOpening, placement: placement, random: &random)
        // The squares at the far end have no wall beyond them.
        for step in 0..<placement.width {
            let last = placement.start(step: step).moved(placement.side, by: placement.depth)
            floor.openEdges.insert(MapGeneratorEdge(cell: last, side: placement.side))
        }
        floor.entrance = MapGeneratorFloorEntrance(style: isTunnel ? .tunnel : .opening, area: index, side: placement.side)
    }

    // MARK: - Placing

    /// Where a way in goes: from the cell `origin` of the first room, out through its `side`, `width` squares across (along
    /// `across`) and `depth` squares deep.
    struct Placement {
        var origin: MapGeneratorCell
        var side: MapGeneratorSide
        var across: MapGeneratorSide
        var width: Int
        var depth: Int

        /// The cell of the room the `step`-th column leaves from.
        func start(step: Int) -> MapGeneratorCell { origin.moved(across, by: step) }

        /// The squares of the way, nearest the room first.
        var cells: [MapGeneratorCell] {
            var result: [MapGeneratorCell] = []
            for distance in 1...depth {
                for step in 0..<width { result.append(start(step: step).moved(side, by: distance)) }
            }
            return result
        }
    }

    private static func across(of side: MapGeneratorSide) -> MapGeneratorSide {
        side.isHorizontal ? .east : .south
    }

    /// A place outside the first room that is free, and for choice free all around too. The width shrinks to one square
    /// when the wall does not take more. `nil` when no wall of any room has room for it.
    private static func findPlacement(in floor: MapGeneratorFloor, width: Int, depth: Int, random: inout MapGeneratorRandom) -> Placement? {
        let roomIndexes = floor.areas.indices.filter { !floor.areas[$0].isPassage }
        for roomIndex in roomIndexes {
            for requiredWidth in (width > 1 ? [width, 1] : [1]) {
                for isolated in [true, false] {
                    var candidates: [Placement] = []
                    let cells = floor.areas[roomIndex].cells.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
                    for cell in cells {
                        for side in MapGeneratorSide.allCases where floor.owner[cell.moved(side)] == nil {
                            let placement = Placement(origin: cell, side: side, across: across(of: side), width: requiredWidth, depth: depth)
                            if isFree(placement, in: floor, roomIndex: roomIndex, isolated: isolated) { candidates.append(placement) }
                        }
                    }
                    if let chosen = random.pick(candidates) { return chosen }
                }
            }
        }
        return nil
    }

    private static func isFree(_ placement: Placement, in floor: MapGeneratorFloor, roomIndex: Int, isolated: Bool) -> Bool {
        for cell in placement.cells where floor.owner[cell] != nil { return false }
        // Every column leaves a square of the room.
        for step in 0..<placement.width where floor.owner[placement.start(step: step)] != roomIndex { return false }
        guard isolated else { return true }
        // Nothing beside the way or beyond its end, so that it stands free.
        for distance in 1...placement.depth {
            let first = placement.start(step: 0).moved(placement.side, by: distance)
            let last = placement.start(step: placement.width - 1).moved(placement.side, by: distance)
            if floor.owner[first.moved(placement.across.opposite)] != nil || floor.owner[last.moved(placement.across)] != nil { return false }
        }
        for step in 0..<placement.width where floor.owner[placement.start(step: step).moved(placement.side, by: placement.depth + 1)] != nil {
            return false
        }
        return true
    }

    /// Adds the area of a placement, opens the wall between it and the room, and returns its index.
    private static func attach(_ floor: inout MapGeneratorFloor, kind: MapGeneratorKind, placement: Placement, random: inout MapGeneratorRandom) -> Int {
        let index = floor.addArea(id: random.uuid(), kind: kind, cells: placement.cells)
        floor.addDoor(from: placement.origin, side: placement.side, style: .opening)
        // The other columns are open as well; they are part of the same way.
        for step in 1..<max(placement.width, 1) {
            let edge = MapGeneratorEdge(cell: placement.start(step: step), side: placement.side)
            floor.doors[edge] = .opening
            if let link = floor.links.indices.last { floor.links[link].edges.append(edge) }
        }
        return index
    }
}
