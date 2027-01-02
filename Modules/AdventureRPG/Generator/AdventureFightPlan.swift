// @copyright André Trettin

#if !os(tvOS)

import Foundation
import GeneratorRPG
import MapRPG

/// Which rooms of a Solo Game's place hold a fight. Not every room has one: the danger says how many do, whatever the writing
/// model put into the rooms. Pure, and the same for the same seed.
enum AdventureFightPlan {
    /// The part of the rooms to stay in that hold creatures.
    static func share(_ danger: AdventureGeneratorDanger) -> Double {
        switch danger {
        case .easy: 0.2
        case .moderate: 0.3
        case .dangerous: 0.5
        case .deadly: 0.7
        }
    }

    /// Thins the fights out to the share of the danger, or fills empty rooms with more of the place's creatures up to it.
    /// In a Solo Game whoever stands in a room has to be fought, so friends of the party stand in none. The end of the place
    /// and the foes the story names keep their rooms first. Passages are left alone: nobody waits there.
    static func apply(
        to encounters: inout AdventureEncounterResult, rooms: [MapPlaceRoom], danger: AdventureGeneratorDanger, seed: UInt64
    ) {
        let friends = Set(encounters.people.filter { !$0.value.isFoe }.map { $0.key.lowercased() })
        for number in encounters.rooms.keys {
            encounters.rooms[number]?.creatures.removeAll { creature in
                if case let .new(name) = creature.source { friends.contains(name.lowercased()) } else { false }
            }
        }

        let numbers = rooms.filter { !$0.isPassage }.map(\.number).sorted()
        guard let last = numbers.last else { return }
        let target = max(1, Int((share(danger) * Double(numbers.count)).rounded()))
        // A mixed order that the seed decides, so that it is not always the first rooms that are empty or full.
        let mixed = numbers.sorted { mix($0, seed) < mix($1, seed) }
        let fighting = mixed.filter { encounters.rooms[$0]?.creatures.isEmpty == false }

        if fighting.count > target {
            let foes = Set(encounters.people.filter(\.value.isFoe).map { $0.key.lowercased() })
            func rank(_ number: Int) -> Int {
                if number == last { return 0 }
                let holdsStoryFoe = encounters.rooms[number]?.creatures.contains { creature in
                    if case let .new(name) = creature.source { foes.contains(name.lowercased()) } else { false }
                } ?? false
                return holdsStoryFoe ? 1 : 2
            }
            let ordered = fighting.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            for (_, number) in ordered.dropFirst(target) { encounters.rooms[number]?.creatures = [] }
        } else if fighting.count < target {
            // More of what lives here. A person of the story is one of a kind.
            let persons = Set(encounters.people.keys.map { $0.lowercased() })
            let donors = fighting.sorted().flatMap { encounters.rooms[$0]?.creatures ?? [] }.filter { creature in
                if case let .new(name) = creature.source { !persons.contains(name.lowercased()) } else { true }
            }
            guard !donors.isEmpty else { return }
            let empty = mixed.filter { !fighting.contains($0) }
            for (index, number) in empty.prefix(target - fighting.count).enumerated() {
                encounters.rooms[number, default: AdventureEncounterResult.Room()].creatures = [donors[index % donors.count]]
            }
        }

        // A new creature no room holds any more would only be left lying in the library.
        let placed = Set(encounters.rooms.values.flatMap(\.creatures).compactMap { creature -> String? in
            if case let .new(name) = creature.source { name.lowercased() } else { nil }
        })
        for name in Array(encounters.newCreatures.keys)
        where !placed.contains(name.lowercased()) && encounters.people[name] == nil {
            encounters.newCreatures[name] = nil
        }
    }

    private static func mix(_ number: Int, _ seed: UInt64) -> UInt64 {
        var value = (UInt64(truncatingIfNeeded: number) &+ seed) &* 0x9E37_79B9_7F4A_7C15
        value ^= value >> 29
        value &*= 0xBF58_476D_1CE4_E5B9
        return value ^ (value >> 32)
    }
}

#endif
