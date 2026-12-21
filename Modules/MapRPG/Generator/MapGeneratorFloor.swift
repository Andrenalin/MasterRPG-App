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
    /// The corners of round towers that are cut off along a diagonal.
    var chamfers: [MapGeneratorChamfer] = []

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
        result.chamfers = chamfers.map { $0.moved(dx: dx, dy: dy) }
        for (edge, style) in doors { result.doors[move(edge)] = style }
        for area in areas {
            result.areas.append(MapGeneratorArea(id: area.id, kind: area.kind, cells: Set(area.cells.map(move))))
        }
        for (index, area) in result.areas.enumerated() {
            for cell in area.cells { result.owner[cell] = index }
        }
        return result
    }

    /// The floor mirrored on its diagonal: x and y swap, north and west, south and east. A wing laid out along the x axis becomes
    /// one along the y axis.
    func transposed() -> MapGeneratorFloor {
        func turn(_ cell: MapGeneratorCell) -> MapGeneratorCell { MapGeneratorCell(x: cell.y, y: cell.x) }
        func turn(_ edge: MapGeneratorEdge) -> MapGeneratorEdge { MapGeneratorEdge(x: edge.y, y: edge.x, isHorizontal: !edge.isHorizontal) }
        func turn(_ side: MapGeneratorSide) -> MapGeneratorSide {
            switch side {
            case .north: .west
            case .west: .north
            case .south: .east
            case .east: .south
            }
        }
        var result = MapGeneratorFloor()
        result.isCave = isCave
        result.links = links.map { link in
            var turned = link
            turned.edges = link.edges.map(turn)
            turned.firstSide = turn(link.firstSide)
            turned.secondSide = turn(link.secondSide)
            return turned
        }
        result.entranceEdge = entranceEdge.map(turn)
        result.entrance = entrance.map { MapGeneratorFloorEntrance(style: $0.style, area: $0.area, side: turn($0.side)) }
        result.openEdges = Set(openEdges.map(turn))
        result.windows = Set(windows.map(turn))
        result.chamfers = chamfers.map(\.transposed)
        for (edge, style) in doors { result.doors[turn(edge)] = style }
        for area in areas {
            result.areas.append(MapGeneratorArea(id: area.id, kind: area.kind, cells: Set(area.cells.map(turn))))
        }
        for (index, area) in result.areas.enumerated() {
            for cell in area.cells { result.owner[cell] = index }
        }
        return result
    }

    /// Adds the areas, doors and windows of `other` (already in the right place on the grid) to this floor.
    /// - Returns: the indexes the areas of `other` have here.
    @discardableResult
    mutating func append(_ other: MapGeneratorFloor) -> Range<Int> {
        let offset = areas.count
        for area in other.areas {
            addArea(id: area.id, kind: area.kind, cells: area.cells)
        }
        for (edge, style) in other.doors { doors[edge] = style }
        windows.formUnion(other.windows)
        openEdges.formUnion(other.openEdges)
        chamfers += other.chamfers
        for link in other.links {
            var moved = link
            moved.first += offset
            moved.second += offset
            moved.passage = link.passage.map { $0 + offset }
            links.append(moved)
        }
        if entranceEdge == nil { entranceEdge = other.entranceEdge }
        if entrance == nil, let found = other.entrance {
            entrance = MapGeneratorFloorEntrance(style: found.style, area: found.area + offset, side: found.side)
        }
        return offset..<areas.count
    }
}

// MARK: - Windows

extension MapGeneratorFloor {
    /// Windows in the outer walls of the rooms: one in every third square of a wall, not at the corners and not where a
    /// door is. Passages and rooms that have none (`noWindows`) get no window. The rooms of a tower (`towers`) get theirs from
    /// `addTowerWindows`.
    mutating func addWindows(excluding towers: Set<Int> = []) {
        for (areaIndex, area) in areas.enumerated() where !towers.contains(areaIndex) {
            guard let kind = area.kind else { continue }
            let traits = kind.profile.traits
            guard !traits.contains(.noWindows), !traits.contains(.stairs) else { continue }
            for side in MapGeneratorSide.allCases {
                // The cells of this room that face the outside on `side`, in order along the wall.
                let facing = area.cells
                    .filter { owner[$0.moved(side)] == nil && !isCutStep(MapGeneratorEdge(cell: $0, side: side)) }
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

    /// One window in the middle of every straight stretch of the outer wall of a tower room, however short.
    mutating func addTowerWindows(of towers: Set<Int>) {
        for areaIndex in towers.sorted() {
            let area = areas[areaIndex]
            guard let kind = area.kind else { continue }
            let traits = kind.profile.traits
            guard !traits.contains(.noWindows), !traits.contains(.stairs) else { continue }
            for side in MapGeneratorSide.allCases {
                let facing = area.cells
                    .filter { owner[$0.moved(side)] == nil && !isCutStep(MapGeneratorEdge(cell: $0, side: side)) }
                    .sorted { side.isHorizontal ? $0.x < $1.x : $0.y < $1.y }
                var run: [MapGeneratorCell] = []
                func closeRun() {
                    if !run.isEmpty {
                        let middle = run.count / 2
                        for position in [middle, middle - 1] where position >= 0 && position < run.count {
                            let edge = MapGeneratorEdge(cell: run[position], side: side)
                            if doors[edge] == nil {
                                windows.insert(edge)
                                break
                            }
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

// MARK: - Round corners

/// A corner of a round tower: the square corner is cut off along a diagonal. The cells in front of the cut are not part of the
/// room, the wall runs along the diagonal instead of in steps.
struct MapGeneratorChamfer: Hashable, Sendable {
    /// The corner of the tower's rectangle.
    var corner: MapGeneratorCorner
    /// Which way the cut leads into the room: +1 or -1 along x, and along y.
    var dx: Int
    var dy: Int
    /// How many squares the cut is long along each wall.
    var length: Int

    /// The two ends of the diagonal wall.
    var chord: (MapGeneratorCorner, MapGeneratorCorner) {
        (MapGeneratorCorner(x: corner.x + dx * length, y: corner.y), MapGeneratorCorner(x: corner.x, y: corner.y + dy * length))
    }

    /// The squares in front of the cut, which the room does not have.
    var removedCells: [MapGeneratorCell] {
        let originX = dx > 0 ? corner.x : corner.x - 1
        let originY = dy > 0 ? corner.y : corner.y - 1
        var result: [MapGeneratorCell] = []
        for i in 0..<length {
            for j in 0..<(length - i) {
                result.append(MapGeneratorCell(x: originX + dx * i, y: originY + dy * j))
            }
        }
        return result
    }

    /// The squares just behind the cut, which have the wall along their edge.
    var behindCells: [MapGeneratorCell] {
        let originX = dx > 0 ? corner.x : corner.x - 1
        let originY = dy > 0 ? corner.y : corner.y - 1
        return (0...length).map { i in
            MapGeneratorCell(x: originX + dx * i, y: originY + dy * (length - i))
        }
    }

    /// The position of a grid corner measured from the cut corner into the room.
    private func relative(_ point: MapGeneratorCorner) -> (x: Int, y: Int) {
        (dx * (point.x - corner.x), dy * (point.y - corner.y))
    }

    /// Whether `edge` is a step of the staircase that the cut replaces by its diagonal.
    func covers(_ edge: MapGeneratorEdge) -> Bool {
        let start = relative(edge.start)
        let end = relative(edge.end)
        return [start, end].allSatisfy { $0.x >= 0 && $0.y >= 0 && $0.x <= length && $0.y <= length && $0.x + $0.y >= length }
    }

    /// Whether the corner of an outline lies on the steps that the diagonal replaces and not on its ends.
    func replaces(_ point: MapGeneratorCorner) -> Bool {
        let place = relative(point)
        return place.x > 0 && place.y > 0 && place.x <= length && place.y <= length && place.x + place.y <= length + 1
    }

    func moved(dx shiftX: Int, dy shiftY: Int) -> MapGeneratorChamfer {
        MapGeneratorChamfer(corner: MapGeneratorCorner(x: corner.x + shiftX, y: corner.y + shiftY), dx: dx, dy: dy, length: length)
    }

    var transposed: MapGeneratorChamfer {
        MapGeneratorChamfer(corner: MapGeneratorCorner(x: corner.y, y: corner.x), dx: dy, dy: dx, length: length)
    }
}

extension MapGeneratorFloor {
    /// Cuts the corner `chamfer` off the area that has the square there. Nothing happens when a stair, a door or another area
    /// is in the way, or the room would be left in pieces.
    /// - Returns: whether the corner was cut.
    @discardableResult
    mutating func cut(_ chamfer: MapGeneratorChamfer) -> Bool {
        let removed = chamfer.removedCells
        guard let area = owner[removed[0]], removed.allSatisfy({ owner[$0] == area }) else { return false }
        guard areas[area].kind?.profile.traits.contains(.stairs) != true else { return false }
        // Both walls of the corner face the outside, and nothing is in the cut.
        for cell in removed {
            for side in MapGeneratorSide.allCases {
                let edge = MapGeneratorEdge(cell: cell, side: side)
                if doors[edge] != nil || windows.contains(edge) || entranceEdge == edge { return false }
            }
        }
        let rest = areas[area].cells.subtracting(removed)
        guard let first = rest.min(by: { ($0.y, $0.x) < ($1.y, $1.x) }), rest.count >= 3 else { return false }
        var piece: Set<MapGeneratorCell> = []
        var stack = [first]
        while let cell = stack.popLast() {
            guard rest.contains(cell), piece.insert(cell).inserted else { continue }
            for side in MapGeneratorSide.allCases { stack.append(cell.moved(side)) }
        }
        guard piece.count == rest.count else { return false }
        // The cut is facing the outside: the squares in front of it must not touch another area.
        let around = Set(removed.flatMap { cell in MapGeneratorSide.allCases.map { cell.moved($0) } }).subtracting(removed)
        for cell in around where owner[cell] != nil && owner[cell] != area {
            if chamfer.behindCells.contains(cell) == false { return false }
        }
        areas[area].cells = rest
        for cell in removed { owner[cell] = nil }
        chamfers.append(chamfer)
        return true
    }

    /// Whether `edge` is one of the steps that a cut corner replaces by its diagonal wall.
    func isCutStep(_ edge: MapGeneratorEdge) -> Bool {
        chamfers.contains { $0.covers(edge) }
    }

    /// The corners of the outline of a set of squares, with the steps of the cut corners left out so that the outline runs along
    /// the diagonal there.
    func outlineCorners(of cells: some Collection<MapGeneratorCell>) -> [MapGeneratorCorner] {
        let loop = MapGeneratorOutline.largestLoop(of: cells)
        guard !chamfers.isEmpty else { return loop }
        return loop.filter { point in !chamfers.contains { $0.replaces(point) } }
    }
}
