// @copyright André Trettin

import Foundation

// The questions "Generate Map" asks, and the answers it keeps.

/// What the place is built like.
enum MapGeneratorStructure: Int, CaseIterable, Identifiable, Sendable {
    /// Rooms along halls, one floor on top of the other: a house, an inn, a temple.
    case building
    /// Rooms joined by corridors, dug into the ground.
    case dungeon
    /// Chambers and winding tunnels in rock.
    case cave

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .building: LocalizedStringResource("Building", bundle: .module)
        case .dungeon: LocalizedStringResource("Dungeon", bundle: .module)
        case .cave: LocalizedStringResource("Cave", bundle: .module)
        }
    }

    var systemImage: String {
        switch self {
        case .building: "building.2"
        case .dungeon: "door.left.hand.closed"
        case .cave: "mountain.2"
        }
    }

    var isRectilinear: Bool { self != .cave }
}

/// The outline of a building seen from above. Every shape but the rectangle is made of a main building and wings or buildings
/// beside it.
enum MapGeneratorBuildingShape: Int, CaseIterable, Identifiable, Sendable {
    /// The generator chooses by what the place is for and how many rooms it has.
    case automatic
    case rectangle
    /// A main building and a wing at one end, at a right angle.
    case lShape
    /// A main building with a wing in the middle of one side.
    case tShape
    /// A main building with a wing at each end, opening to one side.
    case uShape
    /// Four wings around a yard.
    case courtyard
    /// A main building with smaller buildings next to it, often with fewer floors.
    case sideBuildings

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .automatic: LocalizedStringResource("Automatic", bundle: .module)
        case .rectangle: LocalizedStringResource("Rectangle", bundle: .module)
        case .lShape: LocalizedStringResource("L Shape", bundle: .module)
        case .tShape: LocalizedStringResource("T Shape", bundle: .module)
        case .uShape: LocalizedStringResource("U Shape", bundle: .module)
        case .courtyard: LocalizedStringResource("Around a Courtyard", bundle: .module)
        case .sideBuildings: LocalizedStringResource("Side Buildings", bundle: .module)
        }
    }

    /// The fewest rooms the shape is made for: with fewer, the generator takes the shape away wing by wing.
    var minimumRooms: Int {
        switch self {
        case .automatic, .rectangle: 3
        case .lShape, .sideBuildings: 5
        case .tShape: 6
        case .uShape: 8
        case .courtyard: 10
        }
    }
}

/// What the place is for. It decides which rooms there are and how they follow each other.
enum MapGeneratorPurpose: Int, CaseIterable, Identifiable, Sendable {
    case house, manor, tavern, temple, shop, library, fortress
    case crypt, mine, sewer, hideout, lair, shrine, caverns

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .house: LocalizedStringResource("House", bundle: .module)
        case .manor: LocalizedStringResource("Manor", bundle: .module)
        case .tavern: LocalizedStringResource("Tavern", bundle: .module)
        case .temple: LocalizedStringResource("Temple", bundle: .module)
        case .shop: LocalizedStringResource("Shop", bundle: .module)
        case .library: LocalizedStringResource("Library", bundle: .module)
        case .fortress: LocalizedStringResource("Fortress", bundle: .module)
        case .crypt: LocalizedStringResource("Crypt", bundle: .module)
        case .mine: LocalizedStringResource("Mine", bundle: .module)
        case .sewer: LocalizedStringResource("Sewer", bundle: .module)
        case .hideout: LocalizedStringResource("Hideout", bundle: .module)
        case .lair: LocalizedStringResource("Monster Lair", bundle: .module)
        case .shrine: LocalizedStringResource("Hidden Shrine", bundle: .module)
        case .caverns: LocalizedStringResource("Natural Caverns", bundle: .module)
        }
    }

    var systemImage: String {
        switch self {
        case .house: "house"
        case .manor: "building.2"
        case .tavern: "wineglass"
        case .temple: "building.columns"
        case .shop: "storefront"
        case .library: "books.vertical"
        case .fortress: "shield.lefthalf.filled"
        case .crypt: "cross"
        case .mine: "hammer"
        case .sewer: "drop"
        case .hideout: "eye.slash"
        case .lair: "pawprint"
        case .shrine: "sparkles"
        case .caverns: "mountain.2"
        }
    }

    /// The kinds of place this purpose is built as.
    var structures: [MapGeneratorStructure] {
        switch self {
        case .house, .manor, .tavern, .shop: [.building]
        case .temple, .library, .fortress: [.building, .dungeon]
        case .crypt, .sewer: [.dungeon]
        case .mine, .lair, .shrine: [.dungeon, .cave]
        case .hideout: [.building, .dungeon, .cave]
        case .caverns: [.cave]
        }
    }

    static func purposes(for structure: MapGeneratorStructure) -> [MapGeneratorPurpose] {
        allCases.filter { $0.structures.contains(structure) }
    }

    /// The English name the writing model is told, whatever language the app is in.
    var englishName: String {
        switch self {
        case .house: "house"
        case .manor: "manor house"
        case .tavern: "tavern with an inn"
        case .temple: "temple"
        case .shop: "shop"
        case .library: "library"
        case .fortress: "fortress"
        case .crypt: "crypt"
        case .mine: "mine"
        case .sewer: "sewer"
        case .hideout: "hideout"
        case .lair: "monster lair"
        case .shrine: "hidden shrine"
        case .caverns: "natural cave system"
        }
    }
}

/// How the rooms of a dungeon or cave follow each other.
enum MapGeneratorFlow: Int, CaseIterable, Identifiable, Sendable {
    /// One way through, from the entrance to the deepest room.
    case linear
    /// A main way with side rooms and dead ends.
    case branching
    /// A big central room with the others around it.
    case hub

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .linear: LocalizedStringResource("One Way Through", bundle: .module)
        case .branching: LocalizedStringResource("Branching", bundle: .module)
        case .hub: LocalizedStringResource("Central Room", bundle: .module)
        }
    }
}

/// How many extra connections there are besides the one way every room is reached.
enum MapGeneratorLoops: Int, CaseIterable, Identifiable, Sendable {
    case none, some, many

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .none: LocalizedStringResource("None", bundle: .module)
        case .some: LocalizedStringResource("A Few", bundle: .module)
        case .many: LocalizedStringResource("Many", bundle: .module)
        }
    }

    /// Extra connections per room.
    var ratio: Double {
        switch self {
        case .none: 0
        case .some: 0.2
        case .many: 0.45
        }
    }
}

/// What state the place is in. It changes the doors and the wording of the descriptions.
enum MapGeneratorCondition: Int, CaseIterable, Identifiable, Sendable {
    case intact, worn, abandoned, ruined

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .intact: LocalizedStringResource("Intact", bundle: .module)
        case .worn: LocalizedStringResource("Worn", bundle: .module)
        case .abandoned: LocalizedStringResource("Abandoned", bundle: .module)
        case .ruined: LocalizedStringResource("Ruined", bundle: .module)
        }
    }

    var englishName: String {
        switch self {
        case .intact: "well kept"
        case .worn: "worn and old"
        case .abandoned: "abandoned"
        case .ruined: "ruined"
        }
    }

    /// How likely a doorway has lost its door.
    var openingChance: Double {
        switch self {
        case .intact: 0.08
        case .worn: 0.15
        case .abandoned: 0.3
        case .ruined: 0.5
        }
    }
}

/// The answers to the questions of "Generate Map".
struct MapGeneratorSettings: Equatable, Sendable {
    static let roomCountRange = 3...40

    var structure: MapGeneratorStructure = .building
    var purpose: MapGeneratorPurpose = .tavern
    /// The rooms of the place. Halls, corridors and passages come on top.
    var roomCount = 8
    /// The floors above the ground of a building, the levels of a dungeon.
    var floors = 1
    /// The outline of a building.
    var buildingShape: MapGeneratorBuildingShape = .automatic
    /// Whether a building may have towers, round or square.
    var hasTowers = true
    /// Whether a building has a cellar below the ground floor.
    var hasCellar = false
    var flow: MapGeneratorFlow = .branching
    var loops: MapGeneratorLoops = .some
    var hasSecretDoors = false
    /// Whether the picture has a line around every square. The floors are textured either way.
    var showsGrid = true
    /// Whether the rooms hold furniture: beds, tables, chairs, chests, and what else their purpose calls for.
    var furnishes = true
    /// Whether a dungeon has chambers in its solid ground that no door leads to.
    var hasSealedRooms = true
    /// The floor of the place; the rooms that matter more or less get another one.
    var floorStyle: MapGeneratorFloorStyle = .automatic
    var condition: MapGeneratorCondition = .intact
    /// What the game master wants the place to be about, in their own words. Only the writing model reads it.
    var idea = ""
    var seed: UInt64 = 1

    /// A cave is one level; a place needs three rooms for every floor. A building has up to four floors above the ground, a
    /// dungeon three levels.
    var maximumFloors: Int {
        switch structure {
        case .cave: 1
        case .dungeon: max(1, min(3, roomCount / 3))
        case .building: max(1, min(4, roomCount / 3))
        }
    }

    /// A cellar needs a few rooms of its own.
    var canHaveCellar: Bool {
        structure == .building && roomCount >= 6
    }

    /// The same answers made consistent: a purpose the structure can be, a room count and floor count in range.
    func normalized() -> MapGeneratorSettings {
        var result = self
        result.roomCount = min(max(roomCount, Self.roomCountRange.lowerBound), Self.roomCountRange.upperBound)
        if !purpose.structures.contains(structure) {
            result.purpose = MapGeneratorPurpose.purposes(for: structure).first ?? .caverns
        }
        result.floors = min(max(floors, 1), result.maximumFloors)
        result.hasCellar = hasCellar && result.canHaveCellar
        result.idea = idea.trimmingCharacters(in: .whitespacesAndNewlines)
        return result
    }
}
