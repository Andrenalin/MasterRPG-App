// @copyright André Trettin

import Foundation

/// Lays out the cellar of a building. Most cellars are rooms next to each other under the building, without a hall; a big building
/// has a hall between two rows of vaults. One cellar in five also has a dug part: rooms joined by passages, like a dungeon, that
/// reach out beside the vaults. The stairs lie where the stairs of the ground floor lie.
enum MapGeneratorCellarLayout {
    /// What the ground floor tells the cellar: how much room the main building has, and where its staircase is, measured from the
    /// corner of the main building.
    struct Ground: Equatable, Sendable {
        var width: Int
        var height: Int
        var stair: MapGeneratorRect
    }

    static func layout(
        story: MapGeneratorStoryProgram,
        ground: Ground?,
        settings: MapGeneratorSettings,
        random: inout MapGeneratorRandom
    ) -> MapGeneratorFloor {
        if let block = vaults(story: story, ground: ground, settings: settings, random: &random) {
            guard !story.cellarAddon.isEmpty, let bounds = block.bounds else { return block }
            return dig(story: story, block: block, size: (bounds.maxX + 1, bounds.maxY + 1), settings: settings, random: &random)
        }
        // The rooms do not fit under the building: the whole cellar is dug.
        var dug = story
        dug.rooms += story.cellarAddon
        dug.parents = MapGeneratorProgramBuilder.parents(of: dug.rooms, flow: .branching, random: &random)
        return MapGeneratorDungeonLayout.layout(story: dug, settings: settings, gap: 1...4, random: &random)
    }

    // MARK: - Vaults next to each other

    private static func vaults(
        story: MapGeneratorStoryProgram, ground: Ground?, settings: MapGeneratorSettings, random: inout MapGeneratorRandom
    ) -> MapGeneratorFloor? {
        guard let stairRoom = story.rooms.first else { return nil }
        let rooms = Array(story.rooms.dropFirst())
        let stairSize = (width: ground?.stair.width ?? max(stairRoom.width, 1), height: ground?.stair.height ?? max(stairRoom.depth, 3))
        let stair = MapGeneratorRect(x: 0, y: 0, width: stairSize.width, height: stairSize.height)

        // Room enough for the rooms: a block in the corner of the main building where the stairs are.
        let need = max(rooms.reduce(0) { $0 + $1.area }, 12 * rooms.count) + stair.width * stair.height
        let mainWidth = ground?.width ?? 16
        let mainHeight = ground?.height ?? 10
        let aspect = Double(max(mainWidth, 1)) / Double(max(mainHeight, 1))
        var height = Int((Double(need) / aspect).squareRoot().rounded(.up))
        height = min(max(height, stair.maxY + 3), max(mainHeight, stair.maxY + 3))
        var width = Int((Double(need) / Double(height)).rounded(.up))
        width = min(max(width, stair.maxX + 3), max(mainWidth, stair.maxX + 3))
        // A little more room until every room has space for itself.
        var attempts = 0
        while capacity(width: width, height: height, stair: stair, hasHall: story.cellarHasHall) < rooms.count, attempts < 12 {
            if width <= height { width += 1 } else { height += 1 }
            attempts += 1
        }

        // The parts of the block that hold rooms: right of the stairs, and below them.
        var regions: [MapGeneratorRect] = []
        let right = MapGeneratorRect(x: stair.maxX, y: 0, width: width - stair.maxX, height: stair.maxY)
        if right.width >= 2, right.height >= 2 { regions.append(right) }
        var hallRect: MapGeneratorRect?
        let below = MapGeneratorRect(x: 0, y: stair.maxY, width: width, height: height - stair.maxY)
        if story.cellarHasHall, below.height >= 7 {
            let band = (below.height - 2) / 2
            regions.append(MapGeneratorRect(x: 0, y: below.y, width: width, height: band))
            hallRect = MapGeneratorRect(x: 0, y: below.y + band, width: width, height: 2)
            regions.append(MapGeneratorRect(x: 0, y: below.y + band + 2, width: width, height: below.height - band - 2))
        } else if below.height >= 2 {
            regions.append(below)
        }
        guard !regions.isEmpty else { return nil }

        // How many rooms go to each part: one at least, so that nothing is left empty; the rest by size, never more than it holds.
        guard rooms.count >= regions.count else { return nil }
        var counts = [Int](repeating: 1, count: regions.count)
        var remaining = rooms.count - regions.count
        let totalArea = regions.reduce(0) { $0 + $1.width * $1.height }
        for index in regions.indices where remaining > 0 {
            let share = Int((Double(rooms.count) * Double(regions[index].width * regions[index].height) / Double(totalArea)).rounded()) - 1
            let add = min(max(share, 0), remaining, maxLeaves(regions[index]) - counts[index])
            counts[index] += add
            remaining -= add
        }
        while remaining > 0 {
            guard let index = regions.indices.filter({ counts[$0] < maxLeaves(regions[$0]) }).max(by: {
                regions[$0].width * regions[$0].height < regions[$1].width * regions[$1].height
            }) else { return nil }
            counts[index] += 1
            remaining -= 1
        }

        var leaves: [MapGeneratorRect] = []
        for (region, count) in zip(regions, counts) where count > 0 {
            guard let packed = pack(region, count: count, random: &random) else { return nil }
            leaves += packed
        }
        // The biggest rooms of the program get the biggest places.
        leaves.sort { ($0.width * $0.height, $1.y, $1.x) > ($1.width * $1.height, $0.y, $0.x) }
        let ordered = rooms.sorted { $0.area > $1.area }

        var floor = MapGeneratorFloor()
        let stairArea = floor.addArea(id: stairRoom.id, kind: stairRoom.kind, cells: stair.cells)
        var roomAreas: [Int] = []
        for (room, leaf) in zip(ordered, leaves) {
            roomAreas.append(floor.addArea(id: room.id, kind: room.kind, cells: leaf.cells))
        }
        var hallArea: Int?
        if let hallRect { hallArea = floor.addArea(id: random.uuid(), kind: .hall, cells: hallRect.cells) }

        // Doors: the rooms along a hall open to it; then every room is joined to the rest; a few more by chance.
        var component = Dictionary(uniqueKeysWithValues: floor.areas.indices.map { ($0, $0) })
        func join(_ first: Int, _ second: Int, force: Bool = false) {
            guard let from = component[first], let into = component[second], force || from != into,
                  let edge = sharedEdge(floor, first, second, random: &random) else { return }
            let style: MapGeneratorDoorStyle = random.chance(settings.condition.openingChance) ? .opening : .door
            guard floor.addDoor(from: edge.cell, side: edge.side, style: style) else { return }
            for key in component.keys where component[key] == into { component[key] = from }
        }
        if let hallArea {
            for area in roomAreas { join(area, hallArea) }
            join(stairArea, hallArea)
        }
        let all = [stairArea] + roomAreas
        for first in all {
            for second in all where second > first { join(first, second) }
        }
        var loops: [(Int, Int)] = []
        for first in all {
            for second in all where second > first && floor.links.contains(where: { Set([$0.first, $0.second]) == [first, second] }) == false {
                if sharedEdge(floor, first, second, random: &random) != nil { loops.append((first, second)) }
            }
        }
        for pair in loops where hallArea == nil && random.chance(settings.loops.ratio * 0.6) {
            join(pair.0, pair.1, force: true)
        }

        if settings.hasSecretDoors {
            let candidates = floor.links.indices.filter { index in
                let link = floor.links[index]
                return link.style == .door && link.first != stairArea && link.second != stairArea
                    && link.first != hallArea && link.second != hallArea
            }
            if let chosen = random.pick(candidates) { floor.makeSecret(linkIndex: chosen) }
        }
        return floor
    }

    // MARK: - Packing rooms into a rectangle

    /// How many rooms of at least two squares across a rectangle holds.
    private static func maxLeaves(_ rect: MapGeneratorRect) -> Int {
        (rect.width / 2) * (rect.height / 2)
    }

    private static func capacity(width: Int, height: Int, stair: MapGeneratorRect, hasHall: Bool) -> Int {
        let right = MapGeneratorRect(x: stair.maxX, y: 0, width: max(width - stair.maxX, 0), height: stair.maxY)
        let below = MapGeneratorRect(x: 0, y: stair.maxY, width: width, height: max(height - stair.maxY, 0))
        // A room in a cellar wants more than the least: about nine squares.
        return (maxLeaves(right) + maxLeaves(below)) * 2 / 3
    }

    /// `count` rectangles that fill `rect` between them: cut across its longer side again and again.
    static func pack(_ rect: MapGeneratorRect, count: Int, random: inout MapGeneratorRandom) -> [MapGeneratorRect]? {
        guard count > 0 else { return [] }
        guard count > 1 else { return [rect] }
        let firstCount = count / 2
        let secondCount = count - firstCount
        let acrossX = rect.width >= rect.height
        for alongX in acrossX ? [true, false] : [false, true] {
            let length = alongX ? rect.width : rect.height
            guard length >= 4 else { continue }
            // Cut where the share of the first group is, a little off by chance.
            let ideal = Double(length) * Double(firstCount) / Double(count)
            let jitter = length >= 8 ? random.int(-1...1) : 0
            let cut = min(max(Int(ideal.rounded()) + jitter, 2), length - 2)
            let first = alongX
                ? MapGeneratorRect(x: rect.x, y: rect.y, width: cut, height: rect.height)
                : MapGeneratorRect(x: rect.x, y: rect.y, width: rect.width, height: cut)
            let second = alongX
                ? MapGeneratorRect(x: rect.x + cut, y: rect.y, width: rect.width - cut, height: rect.height)
                : MapGeneratorRect(x: rect.x, y: rect.y + cut, width: rect.width, height: rect.height - cut)
            guard maxLeaves(first) >= firstCount, maxLeaves(second) >= secondCount,
                  let left = pack(first, count: firstCount, random: &random),
                  let right = pack(second, count: secondCount, random: &random) else { continue }
            return left + right
        }
        return nil
    }

    /// A square of `first` and the side of it that touches `second`, not at a corner where the wall is long enough.
    private static func sharedEdge(
        _ floor: MapGeneratorFloor, _ first: Int, _ second: Int, random: inout MapGeneratorRandom
    ) -> (cell: MapGeneratorCell, side: MapGeneratorSide)? {
        var found: [(cell: MapGeneratorCell, side: MapGeneratorSide)] = []
        for cell in floor.areas[first].cells.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
            for side in MapGeneratorSide.allCases where floor.owner[cell.moved(side)] == second {
                found.append((cell, side))
            }
        }
        guard !found.isEmpty else { return nil }
        let inner = found.count >= 3 ? Array(found.dropFirst().dropLast()) : found
        return random.pick(inner)
    }

    // MARK: - A dug part beside the vaults

    /// Dungeon rooms around the block of vaults: the block is the first room of a dungeon layout, and is cut into its rooms again
    /// afterwards. The passages that left the block lead into the vault they meet.
    private static func dig(
        story: MapGeneratorStoryProgram, block: MapGeneratorFloor, size: (width: Int, height: Int),
        settings: MapGeneratorSettings, random: inout MapGeneratorRandom
    ) -> MapGeneratorFloor {
        var placeholder = MapGeneratorProgramBuilder.room(.hall, random: &random, progress: 0)
        placeholder.width = size.width
        placeholder.depth = size.height
        var synthetic = story
        synthetic.rooms = [placeholder] + story.cellarAddon
        synthetic.parents = MapGeneratorProgramBuilder.parents(of: synthetic.rooms, flow: .branching, random: &random)
        var result = MapGeneratorDungeonLayout.layout(story: synthetic, settings: settings, gap: 2...4, random: &random)
        guard !result.areas.isEmpty else { return block }

        // The cells of the vaults decide which vault a passage reaches.
        var vaultOf: [MapGeneratorCell: Int] = [:]
        var mapping: [Int: Int] = [0: 0]
        for index in block.areas.indices.dropFirst() { mapping[index] = result.areas.count + index - 1 }
        for (index, area) in block.areas.enumerated() {
            for cell in area.cells { vaultOf[cell] = mapping[index] }
        }

        // A passage that came to the block now comes to the vault whose wall it meets.
        func vault(at edge: MapGeneratorEdge) -> Int? {
            [edge.cells.first, edge.cells.second].compactMap { vaultOf[$0] }.first
        }
        for index in result.links.indices {
            if result.links[index].first == 0, let edge = result.links[index].edges.first, let target = vault(at: edge) {
                result.links[index].first = target
            }
            if result.links[index].second == 0, let edge = result.links[index].edges.last, let target = vault(at: edge) {
                result.links[index].second = target
            }
        }

        // The vaults take the place of the block.
        guard let first = block.areas.first else { return result }
        result.areas[0].id = first.id
        result.areas[0].kind = first.kind
        result.areas[0].cells = first.cells
        for index in block.areas.indices.dropFirst() {
            result.areas.append(block.areas[index])
        }
        for (cell, area) in vaultOf { result.owner[cell] = area }
        for (edge, style) in block.doors { result.doors[edge] = style }
        for link in block.links {
            var moved = link
            moved.first = mapping[link.first] ?? link.first
            moved.second = mapping[link.second] ?? link.second
            moved.passage = link.passage.map { mapping[$0] ?? $0 }
            result.links.append(moved)
        }
        return result
    }
}
