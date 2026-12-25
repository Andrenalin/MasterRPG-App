// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import MapRPG

/// A creature standing in a room: a Character of the library or one the generator made.
struct AdventureResolvedCreature: Equatable, Sendable {
    var characterId: UUID
    var name: String
    var count: Int
}

/// What a room of a generated place holds, with every creature tied to a Character.
struct AdventureResolvedRoom: Equatable, Sendable {
    var creatures: [AdventureResolvedCreature] = []
    var loot = ""
    var plot = ""

    var isEmpty: Bool { creatures.isEmpty && loot.isEmpty && plot.isEmpty }
}

/// A place of the adventure as it was saved, for the Adventure's entries.
struct AdventureGeneratedLocation: Sendable {
    var location: AdventureOutline.Location
    var rooms: [MapPlaceRoom]
    var saved: MapPlaceSaved
    /// By room number.
    var plans: [Int: AdventureResolvedRoom]
    /// The entries of the rooms, of a Solo Game only.
    var roomEntries: [AdventureEntryModel] = []
}

/// The texts of a generated adventure: what is added to the entry of each room on its Map, and the entries of the Adventure.
/// Pure, so the wording and the links can be tested.
enum AdventureGeneratorAssembler {
    struct LootTable: Equatable, Sendable {
        var id: UUID
        var name: String
    }

    /// The names of people that are a shorter form of another one ("Diebin" of "Diebin Kora"), in lower case, with the
    /// fuller name: two places that name a person so mean the same one.
    static func shortNames(among names: Set<String>) -> [String: String] {
        let words = names.map { (name: $0, words: Set($0.lowercased().split(separator: " "))) }
        var result: [String: String] = [:]
        for short in words {
            // With two fuller names it could be either: it stays somebody of its own.
            let fuller = words.filter { short.words.isStrictSubset(of: $0.words) }
            if fuller.count == 1 { result[short.name.lowercased()] = fuller[0].name }
        }
        return result
    }

    /// The lines added to the entry of a room: its creatures as links with their number, the loot, and what the story needs.
    /// The outline with its names on one line each. A line break typed into a name would break the link built from it, and
    /// the story is read line by line.
    static func normalized(_ outline: AdventureOutline) -> AdventureOutline {
        func oneLine(_ text: String) -> String {
            text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        var outline = outline
        outline.title = oneLine(outline.title)
        for index in outline.locations.indices {
            outline.locations[index].name = oneLine(outline.locations[index].name)
        }
        return outline
    }

    static func roomText(_ room: AdventureResolvedRoom, lootTable: LootTable?) -> String {
        var lines: [String] = []
        if !room.creatures.isEmpty {
            let list = room.creatures.map { creature in
                let link = LinkBuilder.markdown(name: creature.name, module: .value, itemId: creature.characterId)
                return creature.count > 1 ? "\(link) ×\(creature.count)" : link
            }.joined(separator: ", ")
            lines.append(String(localized: "Creatures", bundle: .module) + ": " + list)
        }
        if !room.loot.isEmpty {
            var line = String(localized: "Loot", bundle: .module) + ": " + room.loot
            if let lootTable {
                let link = LinkBuilder.markdown(name: lootTable.name, module: .table, itemId: lootTable.id)
                line += " " + String(localized: "More to roll: \(link)", bundle: .module)
            }
            lines.append(line)
        }
        if !room.plot.isEmpty {
            lines.append(String(localized: "Needed for the story", bundle: .module) + ": " + room.plot)
        }
        return lines.joined(separator: "\n")
    }

    /// The pins of a room: one kind of Character with a count each.
    static func pins(of room: AdventureResolvedRoom) -> [MapPlaceFill.Pin] {
        room.creatures.map { MapPlaceFill.Pin(characterId: $0.characterId, count: $0.count) }
    }

    /// The entries of the Adventure: the overview, one for every place, and the ending.
    static func entries(outline: AdventureOutline, locations: [AdventureGeneratedLocation], lootTable: LootTable?) -> [AdventureEntryModel] {
        var entries: [AdventureEntryModel] = []

        var overview = [outline.hook]
        let places = locations.map { generated -> String in
            "- " + LinkBuilder.markdown(name: generated.location.name, module: .map, itemId: generated.saved.mainMapId)
        }
        if !places.isEmpty {
            overview.append(String(localized: "Places", bundle: .module) + "\n" + places.joined(separator: "\n"))
        }
        entries.append(AdventureEntryModel(id: UUID(), name: String(localized: "Overview", bundle: .module), content: overview.joined(separator: "\n\n")))

        for generated in locations {
            entries.append(AdventureEntryModel(id: UUID(), name: generated.location.name, content: locationText(generated)))
        }

        var ending = [outline.ending].filter { !$0.isEmpty }
        if let lootTable {
            let link = LinkBuilder.markdown(name: lootTable.name, module: .table, itemId: lootTable.id)
            ending.append(String(localized: "Loot to roll: \(link)", bundle: .module))
        }
        if !ending.isEmpty {
            entries.append(AdventureEntryModel(id: UUID(), name: String(localized: "Ending", bundle: .module), content: ending.joined(separator: "\n\n")))
        }
        return entries
    }

    /// The entry of one place: what happens, its maps, the people and foes met there, the rooms that matter and the clue.
    static func locationText(_ generated: AdventureGeneratedLocation) -> String {
        var parts = [generated.location.summary]
        let maps = generated.saved.mapIds.map { id in
            "- " + LinkBuilder.markdown(name: generated.saved.mapNames[id] ?? generated.location.name, module: .map, itemId: id)
        }
        parts.append(String(localized: "Map", bundle: .module) + "\n" + maps.joined(separator: "\n"))

        var seen: Set<UUID> = []
        let people = generated.rooms.sorted { $0.number < $1.number }.flatMap { generated.plans[$0.number]?.creatures ?? [] }
            .filter { seen.insert($0.characterId).inserted }
        if !people.isEmpty {
            let list = people.map { "- " + LinkBuilder.markdown(name: $0.name, module: .value, itemId: $0.characterId) }
            parts.append(String(localized: "People and foes", bundle: .module) + "\n" + list.joined(separator: "\n"))
        }

        let rooms = generated.rooms.sorted { $0.number < $1.number }.compactMap { room -> String? in
            guard let plan = generated.plans[room.number], !plan.isEmpty, let mapId = generated.saved.mapOfRoom[room.id] else { return nil }
            var line = "- " + LinkBuilder.markdown(name: "\(room.number). \(room.name)", module: .map, itemId: mapId, entryId: room.id)
            var details: [String] = []
            if !plan.creatures.isEmpty {
                details.append(plan.creatures.map { $0.count > 1 ? "\($0.name) ×\($0.count)" : $0.name }.joined(separator: ", "))
            }
            if !plan.plot.isEmpty { details.append(plan.plot) }
            if !details.isEmpty { line += ": " + details.joined(separator: "; ") }
            return line
        }
        if !rooms.isEmpty {
            parts.append(String(localized: "Rooms that matter", bundle: .module) + "\n" + rooms.joined(separator: "\n"))
        }
        if !generated.location.clue.isEmpty {
            parts.append(String(localized: "Clue", bundle: .module) + ": " + generated.location.clue)
        }
        return parts.joined(separator: "\n\n")
    }
}

#endif
