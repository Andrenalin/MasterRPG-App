// @copyright André Trettin

import Foundation

enum MapGeneratorDoorStyle: Equatable, Sendable {
    /// A door in the wall.
    case door
    /// A doorway without a door: the wall is open there.
    case opening
    /// A door that looks like wall. The picture shows a wall; only the text knows.
    case secret
}

/// How the way in from outside looks.
enum MapGeneratorEntranceStyle: Equatable, Sendable {
    /// A building: a door in the outer wall.
    case door
    /// A building: a wide double door.
    case gate
    /// A building: an open paved terrace with the door behind it.
    case terrace
    /// A dungeon: steps up to the surface.
    case stairs
    /// A cave: a long narrow tunnel out of the rock.
    case tunnel
    /// A cave: a wide opening.
    case opening
}

/// The way in from outside on a floor.
struct MapGeneratorFloorEntrance: Equatable, Sendable {
    var style: MapGeneratorEntranceStyle
    /// The area that touches the outside: the hall of a building, or the terrace, stairs, tunnel or opening.
    var area: Int
    /// The side of the place it faces.
    var side: MapGeneratorSide
}

/// A room, hall, corridor or tunnel on the grid.
struct MapGeneratorArea: Equatable, Sendable {
    var id: UUID
    /// What the room is for; `nil` for a corridor or tunnel between rooms.
    var kind: MapGeneratorKind?
    var cells: Set<MapGeneratorCell>

    var isPassage: Bool { kind == nil }
}

/// A way from one room to another.
struct MapGeneratorLink: Equatable, Sendable {
    /// Indexes into `MapGeneratorFloor.areas`.
    var first: Int
    var second: Int
    /// The corridor or tunnel between the rooms, when there is one.
    var passage: Int?
    /// The side of each room the way leaves it on.
    var firstSide: MapGeneratorSide
    var secondSide: MapGeneratorSide
    var style: MapGeneratorDoorStyle
    /// The doors on the grid that make the way: one at each end of a corridor.
    var edges: [MapGeneratorEdge] = []
}

/// One floor of the place on the grid: the areas, and the doors and windows between and around them.
struct MapGeneratorFloor: Equatable, Sendable {
    var areas: [MapGeneratorArea] = []
    var owner: [MapGeneratorCell: Int] = [:]
    var doors: [MapGeneratorEdge: MapGeneratorDoorStyle] = [:]
    var windows: Set<MapGeneratorEdge> = []
    var links: [MapGeneratorLink] = []
    /// The door to the outside, when the way into the place starts on this floor and it is a building.
    var entranceEdge: MapGeneratorEdge?
    /// The way in from outside, when it starts on this floor.
    var entrance: MapGeneratorFloorEntrance?
    /// Edges of a cave that stay open to the outside: no wall is drawn there.
    var openEdges: Set<MapGeneratorEdge> = []
    /// A cave has walls that follow the rock, not the grid.
    var isCave = false

    @discardableResult
    mutating func addArea(id: UUID, kind: MapGeneratorKind?, cells: some Sequence<MapGeneratorCell>) -> Int {
        let index = areas.count
        let set = Set(cells)
        areas.append(MapGeneratorArea(id: id, kind: kind, cells: set))
        for cell in set { owner[cell] = index }
        return index
    }

    /// Adds `cells` to an area that exists.
    mutating func extendArea(_ index: Int, with cells: some Sequence<MapGeneratorCell>) {
        for cell in cells {
            areas[index].cells.insert(cell)
            owner[cell] = index
        }
    }

    var isOccupied: Bool { !owner.isEmpty }

    /// The area on the other side of `edge` from `cell`, nil for the outside.
    func neighbor(of cell: MapGeneratorCell, side: MapGeneratorSide) -> Int? {
        owner[cell.moved(side)]
    }

    /// Registers a door on `edge`, which lies on `side` of `cell`, and the way it makes between the two areas.
    /// - Returns: `false` when the edge does not separate two different areas.
    @discardableResult
    mutating func addDoor(from cell: MapGeneratorCell, side: MapGeneratorSide, style: MapGeneratorDoorStyle, passage: Int? = nil) -> Bool {
        guard let first = owner[cell], let second = owner[cell.moved(side)], first != second else { return false }
        let edge = MapGeneratorEdge(cell: cell, side: side)
        doors[edge] = style
        links.append(MapGeneratorLink(first: first, second: second, passage: passage, firstSide: side, secondSide: side.opposite, style: style, edges: [edge]))
        return true
    }

    /// A way between two rooms through a corridor: a door at each end of it.
    mutating func addPassageLink(
        from first: Int, firstCell: MapGeneratorCell, firstSide: MapGeneratorSide,
        to second: Int, secondCell: MapGeneratorCell,
        through passage: Int, style: MapGeneratorDoorStyle
    ) {
        let startEdge = MapGeneratorEdge(cell: firstCell, side: firstSide)
        let endEdge = MapGeneratorEdge(cell: secondCell, side: firstSide.opposite)
        doors[startEdge] = style
        doors[endEdge] = style
        links.append(MapGeneratorLink(
            first: first, second: second, passage: passage,
            firstSide: firstSide, secondSide: firstSide.opposite, style: style, edges: [startEdge, endEdge]
        ))
    }

    /// Makes the way `index` a secret door: the wall looks closed in the picture.
    mutating func makeSecret(linkIndex index: Int) {
        links[index].style = .secret
        for edge in links[index].edges { doors[edge] = .secret }
    }

    /// The smallest rectangle that holds every cell: (minimum x, minimum y, maximum x, maximum y), the maxima inclusive.
    var bounds: (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
        guard let first = owner.keys.first else { return nil }
        var result = (minX: first.x, minY: first.y, maxX: first.x, maxY: first.y)
        for cell in owner.keys {
            result.minX = min(result.minX, cell.x)
            result.minY = min(result.minY, cell.y)
            result.maxX = max(result.maxX, cell.x)
            result.maxY = max(result.maxY, cell.y)
        }
        return result
    }

    /// The floor moved by whole squares.
    func shifted(dx: Int, dy: Int) -> MapGeneratorFloor {
        func move(_ cell: MapGeneratorCell) -> MapGeneratorCell { MapGeneratorCell(x: cell.x + dx, y: cell.y + dy) }
        func move(_ edge: MapGeneratorEdge) -> MapGeneratorEdge { MapGeneratorEdge(x: edge.x + dx, y: edge.y + dy, isHorizontal: edge.isHorizontal) }
        var result = MapGeneratorFloor()
        result.isCave = isCave
        result.links = links.map { link in
            var moved = link
            moved.edges = link.edges.map(move)
            return moved
        }
        result.entranceEdge = entranceEdge.map(move)
        result.entrance = entrance
        result.openEdges = Set(openEdges.map(move))
        result.windows = Set(windows.map(move))
        for (edge, style) in doors { result.doors[move(edge)] = style }
        for area in areas {
            result.areas.append(MapGeneratorArea(id: area.id, kind: area.kind, cells: Set(area.cells.map(move))))
        }
        for (index, area) in result.areas.enumerated() {
            for cell in area.cells { result.owner[cell] = index }
        }
        return result
    }
}

// MARK: - Windows

extension MapGeneratorFloor {
    /// Windows in the outer walls of the rooms: one in every third square of a wall, not at the corners and not where a
    /// door is. Passages and rooms that have none (`noWindows`) get no window.
    mutating func addWindows() {
        for area in areas {
            guard let kind = area.kind else { continue }
            let traits = kind.profile.traits
            guard !traits.contains(.noWindows), !traits.contains(.stairs) else { continue }
            for side in MapGeneratorSide.allCases {
                // The cells of this room that face the outside on `side`, in order along the wall.
                let facing = area.cells
                    .filter { owner[$0.moved(side)] == nil }
                    .sorted { side.isHorizontal ? $0.x < $1.x : $0.y < $1.y }
                // A run is a stretch of the wall without a break.
                var run: [MapGeneratorCell] = []
                func closeRun() {
                    if run.count >= 3 {
                        var position = 1
                        while position < run.count - 1 {
                            let edge = MapGeneratorEdge(cell: run[position], side: side)
                            if doors[edge] == nil { windows.insert(edge) }
                            position += 3
                        }
                    }
                    run.removeAll()
                }
                for cell in facing {
                    if let last = run.last {
                        let step = side.isHorizontal ? cell.x - last.x : cell.y - last.y
                        if step != 1 { closeRun() }
                    }
                    run.append(cell)
                }
                closeRun()
            }
        }
    }
}
