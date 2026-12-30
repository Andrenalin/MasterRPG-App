// @copyright André Trettin

import Foundation

/// Lays out one floor of a building: a hall (or the main room) in the middle with a row of rooms on each side, doors from every
/// room to the hall, and doors between neighbours that belong together. A big building has several such blocks one above the
/// other, joined by a hall along the west wall.
enum MapGeneratorBuildingLayout {
    private struct Placed {
        var room: MapGeneratorProgramRoom
        var rect: MapGeneratorRect
        var areaIndex: Int
        /// The row's side of the hall: rooms in the top row open to the south.
        var isTop: Bool
    }

    /// One part of a building on one floor, along the x axis, without windows: the area numbers are those of the part alone.
    /// `minLength` is the least length (along the hall) it has, so that the floors of a part have the same length.
    static func layoutWing(
        hub: MapGeneratorProgramRoom?,
        rooms: [MapGeneratorProgramRoom],
        hasEntrance: Bool,
        minLength: Int,
        minThickness: Int = 0,
        settings: MapGeneratorSettings,
        random: inout MapGeneratorRandom
    ) -> MapGeneratorFloor {
        var floor = MapGeneratorFloor()
        // The staircase comes first, at the top left of its block, so that it lies about where it does on the other floors. It
        // does not where one floor needs two blocks and another one: only the pictures show that, the links go by id.
        let ordered = rooms.filter { $0.profile.traits.contains(.stairs) } + rooms.filter { !$0.profile.traits.contains(.stairs) }
        if let hub {
            layoutAlongHub(
                hub: hub, rooms: ordered, hasEntrance: hasEntrance, minLength: minLength, minThickness: minThickness,
                settings: settings, floor: &floor, random: &random
            )
        } else {
            layoutInRow(
                rooms: ordered, hasEntrance: hasEntrance, minLength: minLength, minThickness: minThickness,
                settings: settings, floor: &floor, random: &random
            )
        }
        return floor
    }

    private static func doorStyle(_ settings: MapGeneratorSettings, random: inout MapGeneratorRandom) -> MapGeneratorDoorStyle {
        random.chance(settings.condition.openingChance) ? .opening : .door
    }

    // MARK: - A row of rooms, no hall

    private static func layoutInRow(
        rooms: [MapGeneratorProgramRoom],
        hasEntrance: Bool,
        minLength: Int,
        minThickness: Int,
        settings: MapGeneratorSettings,
        floor: inout MapGeneratorFloor,
        random: inout MapGeneratorRandom
    ) {
        guard !rooms.isEmpty else { return }
        let depth = max(3, rooms.map(\.depth).max() ?? 3, minThickness)
        var x = 0
        var indexes: [Int] = []
        var rects: [MapGeneratorRect] = []
        // The last room that is no staircase takes the length that is missing.
        let natural = rooms.reduce(0) { $0 + $1.width }
        let stretched = rooms.lastIndex { !$0.profile.traits.contains(.stairs) } ?? rooms.count - 1
        for (index, room) in rooms.enumerated() {
            let extra = index == stretched ? max(0, minLength - natural) : 0
            let rect = MapGeneratorRect(x: x, y: 0, width: room.width + extra, height: depth)
            indexes.append(floor.addArea(id: room.id, kind: room.kind, cells: rect.cells))
            rects.append(rect)
            x += rect.width
        }
        for index in 1..<max(rooms.count, 1) {
            let rect = rects[index]
            let row = random.int(0...(depth - 1))
            floor.addDoor(from: MapGeneratorCell(x: rect.x, y: row), side: .west, style: doorStyle(settings, random: &random))
        }
        if hasEntrance {
            floor.entranceEdge = MapGeneratorEdge(cell: MapGeneratorCell(x: 0, y: depth / 2), side: .west)
            floor.doors[floor.entranceEdge!] = .door
        }
    }

    // MARK: - Rows of rooms along a hall

    private static func layoutAlongHub(
        hub: MapGeneratorProgramRoom,
        rooms: [MapGeneratorProgramRoom],
        hasEntrance: Bool,
        minLength: Int,
        minThickness: Int,
        settings: MapGeneratorSettings,
        floor: inout MapGeneratorFloor,
        random: inout MapGeneratorRandom
    ) {
        let hubIsCirculation = hub.profile.isCirculation
        let capacity = hubIsCirculation ? 10 : 8
        let blockCount = max(1, (rooms.count + capacity - 1) / capacity)
        // Contiguous chunks, so the public rooms are in the first block, next to the entrance.
        var blocks: [[MapGeneratorProgramRoom]] = []
        var start = 0
        for block in 0..<blockCount {
            let size = (rooms.count - start + (blockCount - block) - 1) / (blockCount - block)
            blocks.append(Array(rooms[start..<(start + size)]))
            start += size
        }

        struct Rows {
            var top: [MapGeneratorProgramRoom] = []
            var bottom: [MapGeneratorProgramRoom] = []
            /// Depth added to the row so that the part is as thick as its other floors.
            var topExtra = 0
            var bottomExtra = 0
            var topWidth: Int { top.reduce(0) { $0 + $1.width } }
            var bottomWidth: Int { bottom.reduce(0) { $0 + $1.width } }
            var topDepth: Int { top.isEmpty ? 0 : max(3, top.map(\.depth).max() ?? 3) + topExtra }
            var bottomDepth: Int { bottom.isEmpty ? 0 : max(3, bottom.map(\.depth).max() ?? 3) + bottomExtra }
        }
        var rows = blocks.map { block -> Rows in
            var result = Rows()
            for group in groups(of: block) {
                if result.topWidth <= result.bottomWidth {
                    result.top += group
                } else {
                    result.bottom += group
                }
            }
            return result
        }

        let spineWidth = blockCount > 1 ? 2 : 0
        var hubThickness = max(hub.depth, 1)
        let hallThickness = 2
        // As thick as the part is on its other floors: the first block takes what is missing.
        var naturalHeight = 0
        for index in rows.indices {
            naturalHeight += rows[index].topDepth + (index == 0 ? hubThickness : hallThickness) + rows[index].bottomDepth
        }
        let missing = max(0, minThickness - naturalHeight)
        if missing > 0 {
            if !rows[0].bottom.isEmpty {
                rows[0].bottomExtra = missing
            } else if !rows[0].top.isEmpty {
                rows[0].topExtra = missing
            } else {
                hubThickness += missing
            }
        }
        let width = max(hub.width, rows.map { max($0.topWidth, $0.bottomWidth) }.max() ?? 0, 4, minLength - spineWidth)

        // The blocks from north to south, the first block at the bottom.
        var blockTops = [Int](repeating: 0, count: blockCount)
        var cursor = 0
        for index in (0..<blockCount).reversed() {
            blockTops[index] = cursor
            cursor += rows[index].topDepth + (index == 0 ? hubThickness : hallThickness) + rows[index].bottomDepth
        }
        let totalHeight = cursor

        var hallCells: Set<MapGeneratorCell> = []
        var hubRect: MapGeneratorRect?
        var hubY = 0
        var placedByBlock: [[Placed]] = Array(repeating: [], count: blockCount)

        // Hall cells are collected first; rooms get their areas as they are placed, and the halls' areas are added after them,
        // so the room indexes below are known when doors are made.
        struct Pending {
            var room: MapGeneratorProgramRoom
            var rect: MapGeneratorRect
            var isTop: Bool
            var block: Int
        }
        var pending: [Pending] = []

        for index in 0..<blockCount {
            let thickness = index == 0 ? hubThickness : hallThickness
            let top = blockTops[index]
            let hallY = top + rows[index].topDepth
            if index == 0 {
                hubY = hallY
                hubRect = MapGeneratorRect(x: spineWidth, y: hallY, width: width, height: thickness)
            }
            let hallRect = MapGeneratorRect(x: spineWidth, y: hallY, width: width, height: thickness)
            if !(index == 0 && !hubIsCirculation) {
                hallCells.formUnion(hallRect.cells)
            }
            for (isTop, row) in [(true, rows[index].top), (false, rows[index].bottom)] where !row.isEmpty {
                let y = isTop ? top : hallY + thickness
                let depth = isTop ? rows[index].topDepth : rows[index].bottomDepth
                let extra = width - row.reduce(0) { $0 + $1.width }
                // The row is stretched to the width of the building; a staircase stays as wide as it is, a stretch of one or two
                // squares, unless it is all the row has.
                let stretching = row.filter { !$0.profile.traits.contains(.stairs) }
                let stretched = stretching.isEmpty ? row.map(\.id) : stretching.map(\.id)
                var x = spineWidth
                for room in row {
                    var stretch = 0
                    if let position = stretched.firstIndex(of: room.id) {
                        stretch = extra / stretched.count + (position < extra % stretched.count ? 1 : 0)
                    }
                    let rect = MapGeneratorRect(x: x, y: y, width: room.width + stretch, height: depth)
                    pending.append(Pending(room: room, rect: rect, isTop: isTop, block: index))
                    x += rect.width
                }
            }
        }
        if spineWidth > 0 {
            hallCells.formUnion(MapGeneratorRect(x: 0, y: 0, width: spineWidth, height: totalHeight).cells)
        }

        // Areas: the main room first, the hall, then the rooms in the order they were made.
        var hubAreaIndex: Int?
        if !hubIsCirculation, let hubRect {
            hubAreaIndex = floor.addArea(id: hub.id, kind: hub.kind, cells: hubRect.cells)
        }
        var hallAreaIndex: Int?
        if !hallCells.isEmpty {
            // The hall of a building whose main room is the hall gets the main room's id.
            hallAreaIndex = floor.addArea(id: hubIsCirculation ? hub.id : random.uuid(), kind: .hall, cells: hallCells)
        }
        for item in pending {
            let index = floor.addArea(id: item.room.id, kind: item.room.kind, cells: item.rect.cells)
            let placed = Placed(room: item.room, rect: item.rect, areaIndex: index, isTop: item.isTop)
            placedByBlock[item.block].append(placed)
        }

        // Doors from the rooms to the hall of their block, and between neighbours.
        let neighbourChance = settings.loops.ratio
        var extraDoors: [(MapGeneratorCell, MapGeneratorSide)] = []
        for block in 0..<blockCount {
            for isTop in [true, false] {
                let row = placedByBlock[block].filter { $0.isTop == isTop }
                for (position, placed) in row.enumerated() {
                    let profile = placed.room.profile
                    let left = position > 0 ? row[position - 1] : nil
                    let right = position + 1 < row.count ? row[position + 1] : nil
                    // A small room that belongs to its neighbour (a pantry to the kitchen) opens to that room only.
                    var annexPartner: Placed?
                    if profile.traits.contains(.annex) {
                        annexPartner = [left, right].compactMap { $0 }.first { profile.near.contains($0.room.kind) }
                    }
                    if let partner = annexPartner {
                        let isLeft = partner.rect.x < placed.rect.x
                        let edgeCell = MapGeneratorCell(
                            x: isLeft ? placed.rect.x : placed.rect.maxX - 1,
                            y: placed.rect.y + random.int(0...(placed.rect.height - 1))
                        )
                        floor.addDoor(from: edgeCell, side: isLeft ? .west : .east, style: doorStyle(settings, random: &random))
                    } else {
                        let column = doorColumn(of: placed.rect, random: &random)
                        let cell = MapGeneratorCell(x: column, y: isTop ? placed.rect.maxY - 1 : placed.rect.y)
                        floor.addDoor(from: cell, side: isTop ? .south : .north, style: doorStyle(settings, random: &random))
                    }
                    // A door to the next room when the two belong together; a few more by chance.
                    if let next = right, !(next.room.profile.traits.contains(.annex) && next.room.profile.near.contains(placed.room.kind)) {
                        let related = profile.near.contains(next.room.kind) || next.room.profile.near.contains(placed.room.kind)
                        let isAnnexPair = annexPartner?.areaIndex == next.areaIndex
                        if !isAnnexPair, related ? random.chance(0.85) : random.chance(neighbourChance) {
                            let overlapMin = max(placed.rect.y, next.rect.y)
                            let overlapMax = min(placed.rect.maxY, next.rect.maxY) - 1
                            if overlapMin <= overlapMax {
                                let cell = MapGeneratorCell(x: placed.rect.maxX - 1, y: random.int(overlapMin...overlapMax))
                                extraDoors.append((cell, .east))
                            }
                        }
                    }
                }
            }
        }
        for (cell, side) in extraDoors where floor.doors[MapGeneratorEdge(cell: cell, side: side)] == nil {
            floor.addDoor(from: cell, side: side, style: doorStyle(settings, random: &random))
        }

        // The main room opens to the hall along the west wall of a building with several blocks.
        if let hubRect, hubAreaIndex != nil, hallAreaIndex != nil, spineWidth > 0 {
            for y in hubRect.y..<hubRect.maxY {
                floor.doors[MapGeneratorEdge(cell: MapGeneratorCell(x: hubRect.x, y: y), side: .west)] = .opening
            }
            if let hubAreaIndex, let hallAreaIndex {
                let edges = (hubRect.y..<hubRect.maxY).map { MapGeneratorEdge(cell: MapGeneratorCell(x: hubRect.x, y: $0), side: .west) }
                floor.links.append(MapGeneratorLink(first: hubAreaIndex, second: hallAreaIndex, passage: nil, firstSide: .west, secondSide: .east, style: .opening, edges: edges))
            }
        }

        // The way in: a door in the west wall at the height of the main room.
        if hasEntrance, let hubRect {
            let cell = MapGeneratorCell(x: 0, y: hubY + hubRect.height / 2)
            if floor.owner[cell] != nil {
                let edge = MapGeneratorEdge(cell: cell, side: .west)
                floor.entranceEdge = edge
                floor.doors[edge] = .door
            }
        }
        // A secret door joins two neighbouring rooms: a door that is there already, or a new one between two rooms that have none.
        if settings.hasSecretDoors {
            let mainRoom = hubAreaIndex
            let existing = floor.links.indices.filter { index in
                let link = floor.links[index]
                guard link.style == .door, link.first != mainRoom, link.second != mainRoom else { return false }
                // Not a pair that is joined by another way as well: the exits of a room list one way to every neighbour.
                guard !floor.links.indices.contains(where: { other in
                    other != index && Set([floor.links[other].first, floor.links[other].second]) == Set([link.first, link.second])
                }) else { return false }
                return floor.areas[link.first].kind?.profile.isCirculation == false && floor.areas[link.second].kind?.profile.isCirculation == false
            }
            if let chosen = random.pick(existing) {
                floor.makeSecret(linkIndex: chosen)
            } else {
                addSecretDoor(between: placedByBlock, floor: &floor, random: &random)
            }
        }
    }

    /// A secret door in the wall between two neighbours of a row that have no door between them.
    private static func addSecretDoor(between blocks: [[Placed]], floor: inout MapGeneratorFloor, random: inout MapGeneratorRandom) {
        var candidates: [(MapGeneratorCell, MapGeneratorSide)] = []
        for block in blocks {
            for isTop in [true, false] {
                let row = block.filter { $0.isTop == isTop }
                for position in 0..<max(row.count - 1, 0) {
                    let placed = row[position]
                    let next = row[position + 1]
                    let cell = MapGeneratorCell(x: placed.rect.maxX - 1, y: placed.rect.y + placed.rect.height / 2)
                    guard !placed.room.profile.isCirculation, !next.room.profile.isCirculation,
                          floor.doors[MapGeneratorEdge(cell: cell, side: .east)] == nil,
                          let first = floor.owner[cell], let second = floor.owner[cell.moved(.east)],
                          !floor.links.contains(where: { Set([$0.first, $0.second]) == Set([first, second]) }) else { continue }
                    candidates.append((cell, .east))
                }
            }
        }
        guard let chosen = random.pick(candidates) else { return }
        floor.addDoor(from: chosen.0, side: chosen.1, style: .secret)
    }

    /// The column of the door in the wall of a room: near the middle, never in a corner of a room wider than two squares.
    private static func doorColumn(of rect: MapGeneratorRect, random: inout MapGeneratorRandom) -> Int {
        guard rect.width > 2 else { return rect.x + random.int(0...(rect.width - 1)) }
        let middle = rect.x + rect.width / 2
        return min(max(middle + random.int(-1...1), rect.x + 1), rect.maxX - 2)
    }

    /// Rooms in the order they stand, those that belong together in a group of up to three.
    private static func groups(of rooms: [MapGeneratorProgramRoom]) -> [[MapGeneratorProgramRoom]] {
        var groups: [[MapGeneratorProgramRoom]] = []
        for room in rooms {
            let near = room.profile.near
            if let index = groups.firstIndex(where: { group in
                group.count < 3 && group.contains { near.contains($0.kind) || $0.profile.near.contains(room.kind) }
            }) {
                groups[index].append(room)
            } else {
                groups.append([room])
            }
        }
        return groups
    }
}
