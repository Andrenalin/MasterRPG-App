// @copyright André Trettin

import Foundation

extension MapGeneratorProgramBuilder {
    /// A floor of a part of a building (or the cellar) that rooms are put on.
    private struct Slot {
        var wing: Int
        var story: Int
        var minimum: Int
        var capacity: Int
        var weight: Double
        var isTower: Bool
        var isMainGround: Bool
        /// The order the slots are filled in: the narrow ones first.
        var rank: Int
        var rooms: [Int] = []
    }

    static func makeBuilding(settings: MapGeneratorSettings, recipe: MapGeneratorRecipe, random: inout MapGeneratorRandom) -> MapGeneratorProgram {
        let hubKind = recipe.hub
        let hubCounts = !hubKind.profile.isCirculation
        let hasCellar = settings.hasCellar
        let wings = MapGeneratorWingPlanner.plan(settings: settings, hubCounts: hubCounts, random: &random)
        let kinds = kinds(
            count: settings.roomCount - (hubCounts ? 1 : 0),
            first: [],
            required: recipe.required,
            pool: recipe.pool,
            fallback: .storeroom,
            random: &random
        )
        var rooms = kinds.map { room($0, random: &random) }
        rooms.sort { $0.progress < $1.progress }

        // The floors rooms go on.
        var slots: [Slot] = []
        if hasCellar {
            slots.append(Slot(
                wing: 0, story: -1, minimum: 2, capacity: max(2, settings.roomCount / 3), weight: 1.6,
                isTower: false, isMainGround: false, rank: 0
            ))
        }
        for wing in wings {
            for level in 0..<wing.levels {
                let weight: Double = switch wing.role {
                case .main: level == 0 ? 3.0 : 2.2
                case .side: level == 0 ? 1.8 : 1.3
                case .tower: wing.size >= 8 ? 1.6 : (wing.size >= 6 ? 0.9 : 0.5)
                }
                let isMainGround = wing.role == .main && level == 0
                slots.append(Slot(
                    wing: wing.id, story: level,
                    minimum: isMainGround && hubCounts ? 0 : 1,
                    capacity: wing.capacity(ofLevel: level),
                    weight: weight,
                    isTower: wing.isTower,
                    isMainGround: isMainGround,
                    rank: wing.isTower ? 1 : (level > 0 ? 2 : (wing.role == .side ? 3 : 4))
                ))
            }
        }

        func affinity(_ room: MapGeneratorProgramRoom, _ slot: Slot) -> Double {
            let traits = room.profile.traits
            var score = 0.0
            if slot.story < 0 {
                score += traits.contains(.below) ? 4 : (traits.contains(.noWindows) ? 1.5 : -2)
                if traits.contains(.upper) { score -= 3 }
            } else {
                if traits.contains(.below), hasCellar { score -= 4 }
                if slot.story == 0 {
                    score += traits.contains(.upper) ? -3 : 1.5
                } else {
                    score += traits.contains(.upper) ? 3 : -1.5
                    score += room.progress
                }
            }
            if slot.isTower {
                score += room.area <= 20 ? 1.5 : (room.area > 40 ? -2 : 0)
                score += room.progress
            }
            return score
        }

        // Every floor gets one room first (a cellar two), the fitting ones.
        var free = Set(rooms.indices)
        for slotIndex in slots.indices.sorted(by: { (slots[$0].rank, $0) < (slots[$1].rank, $1) }) {
            for _ in 0..<slots[slotIndex].minimum {
                let best = free.sorted().max { affinity(rooms[$0], slots[slotIndex]) < affinity(rooms[$1], slots[slotIndex]) }
                guard let best else { break }
                slots[slotIndex].rooms.append(best)
                free.remove(best)
            }
        }
        // The rest goes where it fits and where the floor is smallest for its size.
        let totalWeight = slots.reduce(0) { $0 + $1.weight }
        for index in free.sorted() {
            var best: (slot: Int, score: Double)?
            for slotIndex in slots.indices where slots[slotIndex].rooms.count < slots[slotIndex].capacity {
                let slot = slots[slotIndex]
                let held = slot.rooms.count + (slot.isMainGround && hubCounts ? 1 : 0)
                let desired = slot.weight / totalWeight * Double(settings.roomCount)
                let score = affinity(rooms[index], slot) + 1.5 * (desired - Double(held))
                if best == nil || score > best!.score { best = (slotIndex, score) }
            }
            if let best { slots[best.slot].rooms.append(index) }
        }

        // The floors, from the cellar up.
        let levelCount = wings.map(\.levels).max() ?? 1
        var stairStacks: [UUID: Int] = [:]
        var programs: [MapGeneratorStoryProgram] = []
        // The cellar is made after the staircases are known: its stairs are as big as those of the main building.
        let cellarSlot = hasCellar ? slots.first(where: { $0.story < 0 }) : nil
        // The staircase of a part is built the same on every floor, so that it lies one above the other.
        var prototypes: [Int: MapGeneratorProgramRoom] = [:]
        for wing in wings {
            var stair = room(.staircase, random: &random, progress: 0.3)
            // A tower holds a spiral staircase two squares across.
            if wing.isTower {
                stair.width = 2
                stair.depth = 2
            }
            prototypes[wing.id] = stair
        }
        if let slot = cellarSlot {
            var stair = prototypes[0] ?? room(.staircase, random: &random, progress: 0)
            stair.kind = .stairsUp
            stair.id = random.uuid()
            stair.progress = 0
            stairStacks[stair.id] = 0
            let cellarRooms = slot.rooms.map { rooms[$0] }.sorted { $0.progress < $1.progress }
            // Most cellars are rooms next to each other, without a hall; a big building such as a castle has a hall. One cellar in
            // five has a dug part with passages beside the vaults.
            let isBig = settings.roomCount >= 16 && [.fortress, .manor, .temple, .library].contains(settings.purpose)
            var packed = cellarRooms
            var addon: [MapGeneratorProgramRoom] = []
            if cellarRooms.count >= 4, random.chance(0.2) {
                let count = max(2, cellarRooms.count / 2)
                addon = Array(cellarRooms.suffix(count))
                packed = Array(cellarRooms.dropLast(count))
            }
            var story = MapGeneratorStoryProgram(
                story: -1,
                label: .cellar,
                hub: nil,
                rooms: [stair] + packed,
                parents: [],
                hasEntrance: false
            )
            story.cellarHasHall = isBig && packed.count >= 4
            story.cellarAddon = addon
            programs.append(story)
        }
        for story in 0..<levelCount {
            var parts: [MapGeneratorWingProgram] = []
            for wing in wings where story < wing.levels {
                guard let slot = slots.first(where: { $0.wing == wing.id && $0.story == story }) else { continue }
                var wingRooms = slot.rooms.map { rooms[$0] }
                if wing.hasStair(onLevel: story, hasCellar: hasCellar) {
                    var stair = prototypes[wing.id] ?? room(.staircase, random: &random, progress: 0.3)
                    stair.id = random.uuid()
                    stairStacks[stair.id] = wing.id
                    wingRooms.append(stair)
                }
                wingRooms.sort { $0.progress < $1.progress }
                var hub: MapGeneratorProgramRoom?
                if wing.role == .main, story == 0 {
                    hub = room(hubKind, random: &random, progress: 0)
                } else if !wing.isTower, wingRooms.count >= 4 {
                    hub = room(.hall, random: &random, progress: 0)
                }
                parts.append(MapGeneratorWingProgram(wing: wing.id, hub: hub, rooms: wingRooms))
            }
            let label: MapGeneratorStoryLabel = story == 0 ? .ground : (levelCount == 2 ? .upper : .upperFloor(story))
            programs.append(MapGeneratorStoryProgram(
                story: story,
                label: label,
                hub: nil,
                rooms: [],
                parents: [],
                hasEntrance: story == 0,
                wings: parts
            ))
        }
        return MapGeneratorProgram(stories: programs, wings: wings, stairStacks: stairStacks)
    }
}
