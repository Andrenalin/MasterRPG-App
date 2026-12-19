// @copyright André Trettin

import Foundation

/// Lays out a cave: round, uneven chambers that grow from the entrance one after the other, each joined to the one it is
/// reached from by a winding tunnel. The walls are drawn along the rock, not along the squares (`MapGeneratorFloor.isCave`).
enum MapGeneratorCaveLayout {
    private struct Point {
        var x: Double
        var y: Double
    }

    private struct Candidate {
        var cells: Set<MapGeneratorCell>
        var center: Point
        var tunnel: [MapGeneratorCell]
        var side: MapGeneratorSide
        var score: Double
    }

    static func layout(
        story: MapGeneratorStoryProgram,
        settings: MapGeneratorSettings,
        gap: ClosedRange<Int>,
        random: inout MapGeneratorRandom
    ) -> MapGeneratorFloor {
        var floor = MapGeneratorFloor()
        floor.isCave = true
        let rooms = story.rooms
        guard !rooms.isEmpty else { return floor }

        var chambers: [Set<MapGeneratorCell>] = []
        var centers: [Point] = []
        var radii: [Double] = []
        var areas: [Int] = []
        var occupied: Set<MapGeneratorCell> = []

        func place(_ index: Int, cells: Set<MapGeneratorCell>, center: Point, radius: Double) {
            chambers.append(cells)
            centers.append(center)
            radii.append(radius)
            areas.append(floor.addArea(id: rooms[index].id, kind: rooms[index].kind, cells: cells))
            occupied.formUnion(cells)
        }

        func radius(of room: MapGeneratorProgramRoom) -> Double {
            max(2.5, Double(room.width + room.depth) / 4)
        }

        let rootRadius = radius(of: rooms[0])
        let rootCenter = Point(x: 0, y: 0)
        place(0, cells: blob(center: rootCenter, radius: rootRadius, random: &random), center: rootCenter, radius: rootRadius)

        let compactness: Double = switch settings.flow {
        case .linear: 0.3
        case .branching: 0.7
        case .hub: 1.0
        }

        for index in 1..<max(rooms.count, 1) {
            let child = rooms[index]
            let childRadius = radius(of: child)
            let preferred = story.parents[index] ?? 0
            var others = (0..<index).filter { $0 != preferred && (!rooms[$0].profile.isDeadEnd || child.profile.near.contains(rooms[$0].kind)) }
            others.shuffle(using: &random)
            let order = [preferred] + others

            var committed = false
            search: for boost in [0, 3, 7, 12] {
                for parentIndex in order.prefix(boost == 0 ? 3 : order.count) {
                    var centroid = Point(x: 0, y: 0)
                    for center in centers {
                        centroid.x += center.x / Double(centers.count)
                        centroid.y += center.y / Double(centers.count)
                    }
                    var best: Candidate?
                    for _ in 0..<10 {
                        let angle = random.double(0...(2 * Double.pi))
                        let distance = radii[parentIndex] + childRadius + Double(random.int(gap.lowerBound...(gap.upperBound + boost)))
                        let center = Point(
                            x: centers[parentIndex].x + cos(angle) * distance,
                            y: centers[parentIndex].y + sin(angle) * distance
                        )
                        let cells = blob(center: center, radius: childRadius, random: &random)
                        guard !cells.isEmpty, isClear(cells, occupied: occupied, allowed: []) else { continue }
                        guard let tunnel = tunnel(
                            from: chambers[parentIndex], to: cells, occupied: occupied, random: &random
                        ) else { continue }
                        var candidate = Candidate(cells: cells, center: center, tunnel: tunnel, side: side(angle: angle), score: 0)
                        let away = ((center.x - centroid.x) * (center.x - centroid.x) + (center.y - centroid.y) * (center.y - centroid.y)).squareRoot()
                        candidate.score = away * compactness + random.double(0...3)
                        if best == nil || candidate.score < best!.score { best = candidate }
                    }
                    guard let best else { continue }
                    place(index, cells: best.cells, center: best.center, radius: childRadius)
                    let tunnelArea = floor.addArea(id: random.uuid(), kind: nil, cells: best.tunnel)
                    occupied.formUnion(best.tunnel)
                    floor.links.append(MapGeneratorLink(
                        first: areas[parentIndex], second: areas[index], passage: tunnelArea,
                        firstSide: best.side, secondSide: best.side.opposite, style: .opening
                    ))
                    committed = true
                    break search
                }
            }
            if !committed {
                // Cannot happen with a free plane; keeps the room rather than losing it.
                let center = Point(x: (centers.map(\.x).max() ?? 0) + childRadius * 3, y: 0)
                place(index, cells: blob(center: center, radius: childRadius, random: &random), center: center, radius: childRadius)
            }
        }

        addLoops(floor: &floor, chambers: chambers, areas: areas, occupied: &occupied, settings: settings, random: &random)
        return floor
    }

    private static func side(angle: Double) -> MapGeneratorSide {
        let dx = cos(angle)
        let dy = sin(angle)
        if abs(dx) > abs(dy) { return dx > 0 ? .east : .west }
        return dy > 0 ? .south : .north
    }

    // MARK: - Chambers

    /// A chamber: a few overlapping discs with an uneven edge, in one piece.
    private static func blob(center: Point, radius: Double, random: inout MapGeneratorRandom) -> Set<MapGeneratorCell> {
        var lobes = [(x: center.x, y: center.y, radius: radius)]
        for _ in 0..<random.int(2...4) {
            let angle = random.double(0...(2 * Double.pi))
            let distance = radius * random.double(0.35...0.8)
            lobes.append((center.x + cos(angle) * distance, center.y + sin(angle) * distance, radius * random.double(0.5...0.8)))
        }
        let reach = Int(ceil(radius * 2))
        let originX = Int(center.x.rounded(.down))
        let originY = Int(center.y.rounded(.down))
        var cells = Set<MapGeneratorCell>()
        for y in (originY - reach)...(originY + reach) {
            for x in (originX - reach)...(originX + reach) {
                let px = Double(x) + 0.5
                let py = Double(y) + 0.5
                let noise = random.double(-0.35...0.35)
                for lobe in lobes where ((px - lobe.x) * (px - lobe.x) + (py - lobe.y) * (py - lobe.y)).squareRoot() <= lobe.radius + noise {
                    cells.insert(MapGeneratorCell(x: x, y: y))
                    break
                }
            }
        }
        return largestPiece(of: cells)
    }

    /// The biggest group of cells that touch each other along their sides.
    private static func largestPiece(of cells: Set<MapGeneratorCell>) -> Set<MapGeneratorCell> {
        var remaining = cells
        var best: Set<MapGeneratorCell> = []
        while let start = remaining.min(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
            var piece: Set<MapGeneratorCell> = [start]
            var stack = [start]
            remaining.remove(start)
            while let cell = stack.popLast() {
                for side in MapGeneratorSide.allCases {
                    let next = cell.moved(side)
                    if remaining.remove(next) != nil {
                        piece.insert(next)
                        stack.append(next)
                    }
                }
            }
            if piece.count > best.count { best = piece }
        }
        return best
    }

    /// Whether no cell lies on, or next to, anything already there, apart from the `allowed` cells.
    private static func isClear(_ cells: some Collection<MapGeneratorCell>, occupied: Set<MapGeneratorCell>, allowed: Set<MapGeneratorCell>) -> Bool {
        for cell in cells {
            if occupied.contains(cell) { return false }
            for around in cell.surrounding where occupied.contains(around) && !allowed.contains(around) {
                return false
            }
        }
        return true
    }

    // MARK: - Tunnels

    /// A winding tunnel from one chamber to another, the cells outside both chambers; `nil` when it would run into something.
    private static func tunnel(
        from first: Set<MapGeneratorCell>,
        to second: Set<MapGeneratorCell>,
        occupied: Set<MapGeneratorCell>,
        random: inout MapGeneratorRandom
    ) -> [MapGeneratorCell]? {
        guard let target = center(of: second) else { return nil }
        // Starts at the cell of the first chamber that is nearest to the second.
        guard let start = nearest(in: first, to: target) else { return nil }
        guard let goal = nearest(in: second, to: Point(x: Double(start.x) + 0.5, y: Double(start.y) + 0.5)) else { return nil }

        let width = random.chance(0.6) ? 2 : 1
        var position = Point(x: Double(start.x) + 0.5, y: Double(start.y) + 0.5)
        let end = Point(x: Double(goal.x) + 0.5, y: Double(goal.y) + 0.5)
        var wander = 0.0
        var path: [MapGeneratorCell] = []

        func add(_ cell: MapGeneratorCell) {
            if let last = path.last, last.x != cell.x, last.y != cell.y {
                // Cells that meet only at a corner are joined, so the tunnel can be walked.
                path.append(MapGeneratorCell(x: cell.x, y: last.y))
            }
            path.append(cell)
        }

        var steps = 0
        while steps < 240 {
            steps += 1
            let dx = end.x - position.x
            let dy = end.y - position.y
            let length = (dx * dx + dy * dy).squareRoot()
            if length < 0.9 { break }
            wander = max(-0.9, min(0.9, wander * 0.7 + random.double(-0.45...0.45)))
            // Straight on towards the goal, bent sideways by the wandering; less of it near the goal.
            let sideways = min(1, length / 4) * wander
            var moveX = dx / length - dy / length * sideways
            var moveY = dy / length + dx / length * sideways
            let moveLength = (moveX * moveX + moveY * moveY).squareRoot()
            moveX /= moveLength
            moveY /= moveLength
            position.x += moveX
            position.y += moveY
            let cell = MapGeneratorCell(x: Int(position.x.rounded(.down)), y: Int(position.y.rounded(.down)))
            add(cell)
            if width == 2 {
                add(abs(moveX) > abs(moveY) ? MapGeneratorCell(x: cell.x, y: cell.y + 1) : MapGeneratorCell(x: cell.x + 1, y: cell.y))
            }
            if second.contains(cell) { break }
        }
        let inside = first.union(second)
        var seen = Set<MapGeneratorCell>()
        let outside = path.filter { !inside.contains($0) && seen.insert($0).inserted }
        // The piece of the tunnel that really joins the two chambers; a loop of it along a chamber's edge is dropped.
        guard let passage = joiningPiece(of: outside, first: first, second: second) else { return nil }
        // The tunnel touches no chamber or tunnel but the two it joins.
        guard isClear(passage, occupied: occupied, allowed: inside) else { return nil }
        return passage
    }

    /// The group of `cells` (touching along their sides) that touches both chambers, in a stable order.
    private static func joiningPiece(of cells: [MapGeneratorCell], first: Set<MapGeneratorCell>, second: Set<MapGeneratorCell>) -> [MapGeneratorCell]? {
        var remaining = Set(cells)
        for start in cells where remaining.contains(start) {
            var piece: [MapGeneratorCell] = []
            var stack = [start]
            remaining.remove(start)
            while let cell = stack.popLast() {
                piece.append(cell)
                for side in MapGeneratorSide.allCases {
                    let next = cell.moved(side)
                    if remaining.remove(next) != nil { stack.append(next) }
                }
            }
            let touches: (Set<MapGeneratorCell>) -> Bool = { chamber in
                piece.contains { cell in MapGeneratorSide.allCases.contains { chamber.contains(cell.moved($0)) } }
            }
            if touches(first), touches(second) {
                return piece.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
            }
        }
        return nil
    }

    /// The cell nearest to `point`; the one that comes first when two are as near.
    private static func nearest(in cells: Set<MapGeneratorCell>, to point: Point) -> MapGeneratorCell? {
        cells.min { left, right in
            let a = distanceSquared(left, to: point)
            let b = distanceSquared(right, to: point)
            return a != b ? a < b : (left.y, left.x) < (right.y, right.x)
        }
    }

    private static func center(of cells: Set<MapGeneratorCell>) -> Point? {
        guard !cells.isEmpty else { return nil }
        var x = 0.0
        var y = 0.0
        for cell in cells {
            x += Double(cell.x) + 0.5
            y += Double(cell.y) + 0.5
        }
        return Point(x: x / Double(cells.count), y: y / Double(cells.count))
    }

    private static func distanceSquared(_ cell: MapGeneratorCell, to point: Point) -> Double {
        let dx = Double(cell.x) + 0.5 - point.x
        let dy = Double(cell.y) + 0.5 - point.y
        return dx * dx + dy * dy
    }

    // MARK: - Loops

    private static func addLoops(
        floor: inout MapGeneratorFloor,
        chambers: [Set<MapGeneratorCell>],
        areas: [Int],
        occupied: inout Set<MapGeneratorCell>,
        settings: MapGeneratorSettings,
        random: inout MapGeneratorRandom
    ) {
        let wanted = Int((Double(chambers.count) * settings.loops.ratio).rounded())
        guard wanted > 0, chambers.count > 2 else { return }
        var joined = Set<[Int]>()
        for link in floor.links { joined.insert([min(link.first, link.second), max(link.first, link.second)]) }

        var added = 0
        var attempts = 0
        while added < wanted, attempts < 40 {
            attempts += 1
            let first = random.int(0...(chambers.count - 1))
            let second = random.int(0...(chambers.count - 1))
            guard first != second, !joined.contains([min(areas[first], areas[second]), max(areas[first], areas[second])]) else { continue }
            guard let from = center(of: chambers[first]), let to = center(of: chambers[second]) else { continue }
            let distance = ((from.x - to.x) * (from.x - to.x) + (from.y - to.y) * (from.y - to.y)).squareRoot()
            guard distance < 26 else { continue }
            guard let tunnel = tunnel(from: chambers[first], to: chambers[second], occupied: occupied, random: &random) else { continue }
            let angle = atan2(to.y - from.y, to.x - from.x)
            let tunnelArea = floor.addArea(id: random.uuid(), kind: nil, cells: tunnel)
            occupied.formUnion(tunnel)
            floor.links.append(MapGeneratorLink(
                first: areas[first], second: areas[second], passage: tunnelArea,
                firstSide: side(angle: angle), secondSide: side(angle: angle).opposite, style: .opening
            ))
            joined.insert([min(areas[first], areas[second]), max(areas[first], areas[second])])
            added += 1
        }
    }
}
