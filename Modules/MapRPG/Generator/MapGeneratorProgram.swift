// @copyright André Trettin

import Foundation

/// A room the generator will place: its kind and size, before it has a place.
struct MapGeneratorProgramRoom: Equatable, Sendable {
    var id: UUID
    var kind: MapGeneratorKind
    /// Squares along the hall (buildings) or east to west (dungeons).
    var width: Int
    var depth: Int
    var progress: Double

    var profile: MapGeneratorKindProfile { kind.profile }
    var area: Int { width * depth }
}

/// The rooms of one part of a building on one floor.
struct MapGeneratorWingProgram: Equatable, Sendable {
    /// The number of the part in `MapGeneratorProgram.wings`.
    var wing: Int
    /// The main room, or hall, the others are along.
    var hub: MapGeneratorProgramRoom?
    var rooms: [MapGeneratorProgramRoom]
}

/// The rooms of one floor, still without a place.
struct MapGeneratorStoryProgram: Equatable, Sendable {
    /// -1 below the ground, 0 on the ground, then up. A dungeon counts its levels from 0 downwards in the picture, left to right.
    var story: Int
    var label: MapGeneratorStoryLabel
    /// The main room, or hall, the others are along. Not used by buildings: they have `wings`.
    var hub: MapGeneratorProgramRoom?
    /// The rooms of a dungeon, a cave or the cellar of a building.
    var rooms: [MapGeneratorProgramRoom]
    /// Dungeons, caves and cellars: the index of the room each room is reached from; the first room has none.
    var parents: [Int?]
    /// Whether the way into the place starts on this floor.
    var hasEntrance: Bool
    /// Buildings above the ground: the rooms of every part that has this floor.
    var wings: [MapGeneratorWingProgram] = []
    /// A cellar of a big building has a hall between its rooms.
    var cellarHasHall = false
    /// The rooms of a cellar that are dug beside the vaults: rooms joined by passages, like a dungeon.
    var cellarAddon: [MapGeneratorProgramRoom] = []
}

enum MapGeneratorStoryLabel: Equatable, Sendable {
    case cellar, ground, upper, level(Int)
    /// One of several floors above the ground floor, counted from 1.
    case upperFloor(Int)

    var title: String {
        switch self {
        case .cellar: String(localized: "Cellar", bundle: .module)
        case .ground: String(localized: "Ground Floor", bundle: .module)
        case .upper: String(localized: "Upper Floor", bundle: .module)
        case let .level(number): String(localized: "Level \(number)", bundle: .module)
        case let .upperFloor(number): String(localized: "Upper Floor \(number)", bundle: .module)
        }
    }
}

struct MapGeneratorProgram: Equatable, Sendable {
    var stories: [MapGeneratorStoryProgram]
    /// The parts of a building: the main building, wings, buildings beside it and towers.
    var wings: [MapGeneratorWing] = []
    /// The part each staircase of a building belongs to: the stairs of one part lead to each other from floor to floor.
    var stairStacks: [UUID: Int] = [:]

    /// The rooms that count towards the number the game master asked for.
    var countedRoomCount: Int {
        var total = 0
        for story in stories {
            for room in story.rooms where !room.profile.isCirculation { total += 1 }
            for room in story.cellarAddon where !room.profile.isCirculation { total += 1 }
            if let hub = story.hub, !hub.profile.isCirculation { total += 1 }
            for wing in story.wings {
                for room in wing.rooms where !room.profile.isCirculation { total += 1 }
                if let hub = wing.hub, !hub.profile.isCirculation { total += 1 }
            }
        }
        return total
    }
}

enum MapGeneratorProgramBuilder {
    static func make(settings: MapGeneratorSettings, random: inout MapGeneratorRandom) -> MapGeneratorProgram {
        let settings = settings.normalized()
        let recipe = MapGeneratorRecipe.recipe(for: settings.purpose, structure: settings.structure)
        switch settings.structure {
        case .building:
            return makeBuilding(settings: settings, recipe: recipe, random: &random)
        case .dungeon, .cave:
            return makeDelve(settings: settings, recipe: recipe, random: &random)
        }
    }

    // MARK: - Choosing kinds

    static func room(_ kind: MapGeneratorKind, random: inout MapGeneratorRandom, progress: Double? = nil) -> MapGeneratorProgramRoom {
        let profile = kind.profile
        return MapGeneratorProgramRoom(
            id: random.uuid(),
            kind: kind,
            width: random.int(profile.width),
            depth: random.int(profile.depth),
            progress: progress ?? profile.progress
        )
    }

    /// `count` kinds: the ones in `first`, then the required ones, then random ones from the pool by weight, never above a
    /// kind's maximum. `fallback` fills what is left when the pool is used up.
    static func kinds(
        count: Int,
        first: [MapGeneratorKind],
        required: [MapGeneratorKind],
        pool: [MapGeneratorRecipe.Entry],
        fallback: MapGeneratorKind,
        random: inout MapGeneratorRandom
    ) -> [MapGeneratorKind] {
        var result = Array(first.prefix(count))
        func used(_ kind: MapGeneratorKind) -> Int { result.count(where: { $0 == kind }) }
        for kind in required where result.count < count && used(kind) < max(pool.first { $0.kind == kind }?.maximum ?? 1, 1) {
            result.append(kind)
        }
        while result.count < count {
            let open = pool.filter { used($0.kind) < $0.maximum }
            if let index = random.weightedIndex(open.map { $0.weight / Double(1 + used($0.kind)) }) {
                result.append(open[index].kind)
            } else {
                result.append(fallback)
            }
        }
        return result
    }

    // MARK: - Dungeons and caves

    private static func makeDelve(settings: MapGeneratorSettings, recipe: MapGeneratorRecipe, random: inout MapGeneratorRandom) -> MapGeneratorProgram {
        let count = settings.roomCount
        var first: [MapGeneratorKind] = [recipe.entrance]
        if let boss = recipe.boss, count >= 4 { first.append(boss) }
        if let treasure = recipe.treasure, count >= 6 { first.append(treasure) }
        let kinds = kinds(
            count: count,
            first: first,
            required: [],
            pool: recipe.pool,
            fallback: settings.structure == .cave ? .cavern : .chamber,
            random: &random
        )

        let isCave = settings.structure == .cave
        var rooms: [MapGeneratorProgramRoom] = kinds.map { kind in
            var made = room(kind, random: &random)
            // A dungeon room lies one way or the other.
            if !isCave, random.chance(0.5) { swap(&made.width, &made.depth) }
            return made
        }
        // The entrance first, the end of the way last; the rest in between by depth, a little mixed.
        let entrance = rooms.removeFirst()
        let keyed = rooms.map { room -> (MapGeneratorProgramRoom, Double) in
            (room, room.progress + random.double(-0.12...0.12))
        }
        rooms = [entrance] + keyed.sorted { $0.1 < $1.1 }.map(\.0)

        let levelCount = isCave ? 1 : settings.floors
        var programs: [MapGeneratorStoryProgram] = []
        var offset = 0
        for level in 0..<levelCount {
            let remaining = rooms.count - offset
            let share = level == levelCount - 1 ? remaining : max(2, remaining / (levelCount - level))
            var chunk = Array(rooms[offset..<min(offset + share, rooms.count)])
            offset += chunk.count
            if level > 0 {
                chunk.insert(room(.stairsUp, random: &random, progress: 0), at: 0)
            }
            if level < levelCount - 1 {
                chunk.append(room(.stairsDown, random: &random, progress: 0.9))
            }
            programs.append(MapGeneratorStoryProgram(
                story: level,
                label: .level(level + 1),
                hub: nil,
                rooms: chunk,
                parents: parents(of: chunk, flow: settings.flow, random: &random),
                hasEntrance: level == 0
            ))
        }
        return MapGeneratorProgram(stories: programs)
    }

    /// Which room each room is reached from. Rooms come in the order they are visited, so a room is reached from an earlier one.
    static func parents(of rooms: [MapGeneratorProgramRoom], flow: MapGeneratorFlow, random: inout MapGeneratorRandom) -> [Int?] {
        guard !rooms.isEmpty else { return [] }
        var parents: [Int?] = [nil]
        var childCounts = [Int](repeating: 0, count: rooms.count)
        // The central room of `.hub`: the biggest of the first rooms.
        let hubIndex = rooms.indices.prefix(4).dropFirst().max { rooms[$0].area < rooms[$1].area } ?? 0

        for index in 1..<max(rooms.count, 1) {
            let child = rooms[index]
            var weights: [Double] = []
            for candidate in 0..<index {
                let parent = rooms[candidate]
                // A dead end leads nowhere, except to the room that belongs to it: the hoard behind the lair.
                guard !parent.profile.isDeadEnd || child.profile.near.contains(parent.kind) else {
                    weights.append(0)
                    continue
                }
                var weight: Double
                switch flow {
                case .linear:
                    weight = candidate == index - 1 ? 8 : 0.3
                case .branching:
                    weight = childCounts[candidate] >= 3 ? 0 : 1 / Double(1 + childCounts[candidate])
                case .hub:
                    if candidate == hubIndex {
                        weight = childCounts[candidate] < 6 ? 6 : 0.2
                    } else {
                        weight = childCounts[candidate] >= 2 ? 0 : 0.25
                    }
                }
                if child.profile.near.contains(parent.kind) { weight += 3 }
                if index == hubIndex, candidate == 0 { weight += 4 }
                weights.append(weight)
            }
            let chosen = random.weightedIndex(weights) ?? (0..<index).last { !rooms[$0].profile.isDeadEnd } ?? 0
            parents.append(chosen)
            childCounts[chosen] += 1
        }
        return parents
    }
}
