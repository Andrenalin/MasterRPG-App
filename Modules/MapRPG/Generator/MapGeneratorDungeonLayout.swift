// @copyright André Trettin

import Foundation

/// Lays out a dungeon level: the rooms grow from the entrance one after the other, each beside the room it is reached from and
/// joined to it by a straight corridor; a few more corridors close loops where two rooms face each other.
enum MapGeneratorDungeonLayout {
    private struct Candidate {
        var rect: MapGeneratorRect
        var corridor: [MapGeneratorCell]
        var parentCell: MapGeneratorCell
        var childCell: MapGeneratorCell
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
        let rooms = story.rooms
        guard !rooms.isEmpty else { return floor }

        var rects: [MapGeneratorRect] = []
        var roomAreas: [Int] = []
        var occupied: Set<MapGeneratorCell> = []
        // The way each room was entered by, for a corridor that keeps going the same way.
        var arrival: [MapGeneratorSide?] = []

        func place(_ index: Int, rect: MapGeneratorRect) {
            rects.append(rect)
            roomAreas.append(floor.addArea(id: rooms[index].id, kind: rooms[index].kind, cells: rect.cells))
            occupied.formUnion(rect.cells)
        }

        let root = rooms[0]
        place(0, rect: MapGeneratorRect(x: 0, y: 0, width: root.width, height: root.depth))
        arrival.append(nil)

        let compactness: Double = switch settings.flow {
        case .linear: 0.3
        case .branching: 0.7
        case .hub: 1.0
        }

        for index in 1..<max(rooms.count, 1) {
            let child = rooms[index]
            let preferred = story.parents[index] ?? 0
            // The room it should be reached from first, then any other that can lead on.
            var others = (0..<index).filter { $0 != preferred && (!rooms[$0].profile.isDeadEnd || child.profile.near.contains(rooms[$0].kind)) }
            others.shuffle(using: &random)
            let order = [preferred] + others

            var committed = false
            search: for boost in [0, 2, 5, 9, 14] {
                let range = gap.lowerBound...(gap.upperBound + boost)
                for parentIndex in order.prefix(boost == 0 ? 3 : order.count) {
                    let centroid = centroidOf(rects)
                    var best: Candidate?
                    for side in MapGeneratorSide.allCases {
                        for _ in 0..<4 {
                            guard var candidate = candidate(
                                parent: rects[parentIndex], child: child, side: side,
                                gap: range, occupied: occupied, random: &random
                            ) else { continue }
                            let center = candidate.rect.center
                            let distance = ((center.x - centroid.x) * (center.x - centroid.x) + (center.y - centroid.y) * (center.y - centroid.y)).squareRoot()
                            candidate.score = distance * compactness + random.double(0...3)
                            if settings.flow == .linear, arrival[parentIndex] == side { candidate.score -= 2.5 }
                            if best == nil || candidate.score < best!.score { best = candidate }
                        }
                    }
                    guard let best else { continue }
                    place(index, rect: best.rect)
                    arrival.append(best.side)
                    let corridorArea = floor.addArea(id: random.uuid(), kind: nil, cells: best.corridor)
                    occupied.formUnion(best.corridor)
                    floor.addPassageLink(
                        from: roomAreas[parentIndex], firstCell: best.parentCell, firstSide: best.side,
                        to: roomAreas[index], secondCell: best.childCell,
                        through: corridorArea,
                        style: random.chance(settings.condition.openingChance) ? .opening : .door
                    )
                    committed = true
                    break search
                }
            }
            if !committed {
                // Cannot happen: the plane is free far enough out. Put the room far away rather than lose it.
                let farthest = (rects.map(\.maxX).max() ?? 0) + gap.upperBound + 2
                place(index, rect: MapGeneratorRect(x: farthest, y: 0, width: child.width, height: child.depth))
                arrival.append(nil)
            }
        }

        addLoops(floor: &floor, rects: rects, roomAreas: roomAreas, occupied: &occupied, settings: settings, random: &random)
        return floor
    }

    private static func centroidOf(_ rects: [MapGeneratorRect]) -> (x: Double, y: Double) {
        guard !rects.isEmpty else { return (0, 0) }
        var x = 0.0
        var y = 0.0
        for rect in rects {
            x += rect.center.x
            y += rect.center.y
        }
        return (x / Double(rects.count), y / Double(rects.count))
    }

    /// A room on `side` of `parent` at the end of a straight corridor, or `nil` when it does not fit.
    private static func candidate(
        parent: MapGeneratorRect,
        child: MapGeneratorProgramRoom,
        side: MapGeneratorSide,
        gap: ClosedRange<Int>,
        occupied: Set<MapGeneratorCell>,
        random: inout MapGeneratorRandom
    ) -> Candidate? {
        let length = random.int(gap)
        let rect: MapGeneratorRect
        var corridor: [MapGeneratorCell] = []
        let parentCell: MapGeneratorCell
        let childCell: MapGeneratorCell

        switch side {
        case .east, .west:
            let row = random.int(parent.y...(parent.maxY - 1))
            let top = row - random.int(0...(child.depth - 1))
            if side == .east {
                rect = MapGeneratorRect(x: parent.maxX + length, y: top, width: child.width, height: child.depth)
                corridor = (0..<length).map { MapGeneratorCell(x: parent.maxX + $0, y: row) }
                parentCell = MapGeneratorCell(x: parent.maxX - 1, y: row)
                childCell = MapGeneratorCell(x: rect.x, y: row)
            } else {
                rect = MapGeneratorRect(x: parent.x - length - child.width, y: top, width: child.width, height: child.depth)
                corridor = (0..<length).map { MapGeneratorCell(x: parent.x - 1 - $0, y: row) }
                parentCell = MapGeneratorCell(x: parent.x, y: row)
                childCell = MapGeneratorCell(x: rect.maxX - 1, y: row)
            }
        case .north, .south:
            let column = random.int(parent.x...(parent.maxX - 1))
            let left = column - random.int(0...(child.width - 1))
            if side == .south {
                rect = MapGeneratorRect(x: left, y: parent.maxY + length, width: child.width, height: child.depth)
                corridor = (0..<length).map { MapGeneratorCell(x: column, y: parent.maxY + $0) }
                parentCell = MapGeneratorCell(x: column, y: parent.maxY - 1)
                childCell = MapGeneratorCell(x: column, y: rect.y)
            } else {
                rect = MapGeneratorRect(x: left, y: parent.y - length - child.depth, width: child.width, height: child.depth)
                corridor = (0..<length).map { MapGeneratorCell(x: column, y: parent.y - 1 - $0) }
                parentCell = MapGeneratorCell(x: column, y: parent.y)
                childCell = MapGeneratorCell(x: column, y: rect.maxY - 1)
            }
        }

        // Nothing of the new room or corridor may lie on, or touch, anything but the room it comes from.
        for cell in rect.cells + corridor {
            if occupied.contains(cell) { return nil }
            for around in cell.surrounding where occupied.contains(around) && !parent.contains(around) {
                return nil
            }
        }
        return Candidate(rect: rect, corridor: corridor, parentCell: parentCell, childCell: childCell, side: side, score: 0)
    }

    // MARK: - Loops

    private struct Loop {
        var first: Int
        var second: Int
        var side: MapGeneratorSide
        var corridor: [MapGeneratorCell]
        var firstCell: MapGeneratorCell
        var secondCell: MapGeneratorCell
    }

    /// The longest corridor that closes a loop.
    private static let longestLoop = 9

    private static func addLoops(
        floor: inout MapGeneratorFloor,
        rects: [MapGeneratorRect],
        roomAreas: [Int],
        occupied: inout Set<MapGeneratorCell>,
        settings: MapGeneratorSettings,
        random: inout MapGeneratorRandom
    ) {
        let wanted = Int((Double(rects.count) * settings.loops.ratio).rounded())
        let target = max(wanted, settings.hasSecretDoors ? 1 : 0)
        var addedLoops = 0
        var madeSecret = false

        if target > 0 {
            var joined = Set<[Int]>()
            for link in floor.links { joined.insert([min(link.first, link.second), max(link.first, link.second)]) }

            var candidates: [Loop] = []
            for first in rects.indices {
                for second in rects.indices where second > first && !joined.contains([roomAreas[first], roomAreas[second]].sorted()) {
                    for side in MapGeneratorSide.allCases {
                        if let loop = corridor(from: first, to: second, rects: rects, side: side, random: &random) {
                            candidates.append(loop)
                        }
                    }
                }
            }
            candidates.shuffle(using: &random)
            candidates.sort { $0.corridor.count < $1.corridor.count }

            for loop in candidates where addedLoops < target {
                let a = rects[loop.first]
                let b = rects[loop.second]
                guard isClear(loop.corridor, between: a, and: b, occupied: occupied) else { continue }
                let area = floor.addArea(id: random.uuid(), kind: nil, cells: loop.corridor)
                occupied.formUnion(loop.corridor)
                let secret = settings.hasSecretDoors && !madeSecret
                madeSecret = madeSecret || secret
                floor.addPassageLink(
                    from: roomAreas[loop.first], firstCell: loop.firstCell, firstSide: loop.side,
                    to: roomAreas[loop.second], secondCell: loop.secondCell,
                    through: area,
                    style: secret ? .secret : (random.chance(settings.condition.openingChance) ? .opening : .door)
                )
                addedLoops += 1
            }
        }

        // No loop to hide a door in: the way to a treasure room is the secret one.
        if settings.hasSecretDoors, !madeSecret {
            let deadEnds = floor.links.indices.filter { floor.areas[floor.links[$0].second].kind?.profile.isDeadEnd == true }
            if let chosen = random.pick(deadEnds) { floor.makeSecret(linkIndex: chosen) }
        }
    }

    /// The straight corridor from room `first` to room `second` on `side` of the first, when the two face each other.
    private static func corridor(
        from first: Int,
        to second: Int,
        rects: [MapGeneratorRect],
        side: MapGeneratorSide,
        random: inout MapGeneratorRandom
    ) -> Loop? {
        let a = rects[first]
        let b = rects[second]
        let length: Int
        switch side {
        case .east: length = b.x - a.maxX
        case .west: length = a.x - b.maxX
        case .south: length = b.y - a.maxY
        case .north: length = a.y - b.maxY
        }
        guard length >= 1, length <= longestLoop else { return nil }

        let corridor: [MapGeneratorCell]
        let firstCell: MapGeneratorCell
        let secondCell: MapGeneratorCell
        if side.isHorizontal {
            let low = max(a.x, b.x)
            let high = min(a.maxX, b.maxX) - 1
            guard low <= high else { return nil }
            let column = random.int(low...high)
            switch side {
            case .south:
                corridor = (0..<length).map { MapGeneratorCell(x: column, y: a.maxY + $0) }
                firstCell = MapGeneratorCell(x: column, y: a.maxY - 1)
                secondCell = MapGeneratorCell(x: column, y: b.y)
            default:
                corridor = (0..<length).map { MapGeneratorCell(x: column, y: a.y - 1 - $0) }
                firstCell = MapGeneratorCell(x: column, y: a.y)
                secondCell = MapGeneratorCell(x: column, y: b.maxY - 1)
            }
        } else {
            let low = max(a.y, b.y)
            let high = min(a.maxY, b.maxY) - 1
            guard low <= high else { return nil }
            let row = random.int(low...high)
            switch side {
            case .east:
                corridor = (0..<length).map { MapGeneratorCell(x: a.maxX + $0, y: row) }
                firstCell = MapGeneratorCell(x: a.maxX - 1, y: row)
                secondCell = MapGeneratorCell(x: b.x, y: row)
            default:
                corridor = (0..<length).map { MapGeneratorCell(x: a.x - 1 - $0, y: row) }
                firstCell = MapGeneratorCell(x: a.x, y: row)
                secondCell = MapGeneratorCell(x: b.maxX - 1, y: row)
            }
        }
        return Loop(first: first, second: second, side: side, corridor: corridor, firstCell: firstCell, secondCell: secondCell)
    }

    /// Whether a corridor between two rooms is on free ground and touches nothing but those rooms.
    private static func isClear(_ corridor: [MapGeneratorCell], between a: MapGeneratorRect, and b: MapGeneratorRect, occupied: Set<MapGeneratorCell>) -> Bool {
        for cell in corridor {
            if occupied.contains(cell) { return false }
            for around in cell.surrounding where occupied.contains(around) && !a.contains(around) && !b.contains(around) {
                return false
            }
        }
        return true
    }
}
