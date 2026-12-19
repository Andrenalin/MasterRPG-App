// @copyright André Trettin

import Foundation

/// What the floor of a room is made of: the picture draws it.
enum MapGeneratorFloorTexture: Int, CaseIterable, Identifiable, Equatable, Sendable {
    case planks, parquet, flagstones, tiles, marble, paving, cobblestone, earth, rock

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .planks: LocalizedStringResource("Wooden Planks", bundle: .module)
        case .parquet: LocalizedStringResource("Parquet", bundle: .module)
        case .flagstones: LocalizedStringResource("Flagstones", bundle: .module)
        case .tiles: LocalizedStringResource("Tiles", bundle: .module)
        case .marble: LocalizedStringResource("Marble", bundle: .module)
        case .paving: LocalizedStringResource("Paving", bundle: .module)
        case .cobblestone: LocalizedStringResource("Cobblestones", bundle: .module)
        case .earth: LocalizedStringResource("Packed Earth", bundle: .module)
        case .rock: LocalizedStringResource("Rough Rock", bundle: .module)
        }
    }

    /// The floor the most important rooms of a place get when their place is floored with this one: wood gives way to stone, and
    /// stone to something finer.
    var accent: MapGeneratorFloorTexture {
        switch self {
        case .planks: .flagstones
        case .parquet: .marble
        case .flagstones: .marble
        case .tiles: .marble
        case .marble: .parquet
        case .paving: .flagstones
        case .cobblestone: .flagstones
        case .earth: .cobblestone
        case .rock: .flagstones
        }
    }
}

/// The floor the whole place is made of, which the game master picks: the other floors of its rooms follow from it.
enum MapGeneratorFloorStyle: Hashable, Identifiable, Sendable {
    /// By the kind of place and the importance of each room.
    case automatic
    case texture(MapGeneratorFloorTexture)

    var id: Int {
        switch self {
        case .automatic: -1
        case .texture(let texture): texture.rawValue
        }
    }

    static var allCases: [MapGeneratorFloorStyle] {
        [.automatic] + MapGeneratorFloorTexture.allCases.map { .texture($0) }
    }

    var title: LocalizedStringResource {
        switch self {
        case .automatic: LocalizedStringResource("Automatic", bundle: .module)
        case .texture(let texture): texture.title
        }
    }
}

/// How much a room matters in its place: the great hall of a manor, the nave of a temple, the lair of a monster.
enum MapGeneratorImportance: Int, Comparable, Sendable {
    case service, ordinary, notable, main

    static func < (lhs: MapGeneratorImportance, rhs: MapGeneratorImportance) -> Bool { lhs.rawValue < rhs.rawValue }
}

extension MapGeneratorKind {
    var importance: MapGeneratorImportance {
        switch self {
        case .greatHall, .nave, .readingHall, .commonRoom, .sarcophagusChamber, .lair, .greatCavern, .shopFloor:
            .main
        case .sanctuary, .diningRoom, .masterBedroom, .study, .livingRoom, .reliquary, .treasury, .vault, .leaderChamber, .hoard,
             .burialChamber, .antechamber, .chapel, .scriptorium, .archive, .countingRoom, .officerQuarters, .warRoom, .laboratory,
             .shrineChamber, .spring, .cistern, .armory:
            .notable
        case .kitchen, .pantry, .cellar, .storeroom, .washroom, .stable, .workshop, .toolStore, .pumpRoom, .verminNest, .bonePit,
             .prisonCell, .ossuary, .embalmingRoom:
            .service
        default:
            .ordinary
        }
    }

    /// How high the ceiling of the room is, in meters, before it varies a little: low in a cellar or a corridor, high in the nave
    /// of a temple, a great hall or the cavern of a monster.
    var ceilingRange: ClosedRange<Double> {
        switch self {
        case .nave: 6...8
        case .sanctuary: 5...6
        case .greatHall: 4.5...5.5
        case .readingHall: 4...5
        case .commonRoom, .shopFloor, .stable, .refectory, .gatehouse, .barracks: 3...3.5
        case .masterBedroom, .diningRoom, .livingRoom, .warRoom, .chapel, .scriptorium: 2.7...3.1
        case .cellar, .storeroom, .pantry, .prisonCell, .vault, .treasury: 2...2.3
        case .hall, .staircase, .stairsUp, .stairsDown, .entryStairs: 2.4...2.6
        case .terrace: 3...3
        case .sarcophagusChamber, .burialChamber: 3.5...4.5
        case .cistern: 4.5...5.5
        case .mineShaft: 7...9
        case .oreChamber, .antechamber, .reliquary, .junction: 2.8...3.4
        case .greatCavern: 6...10
        case .lair: 5...8
        case .cavern, .hoard, .floodedCavern: 3.5...6
        case .grotto, .gallery, .spring, .shrineChamber, .den, .bonePit: 2.5...4
        case .caveMouth, .caveOpening: 3...4
        case .entranceTunnel: 2...2.4
        default: 2.4...2.7
        }
    }
}

extension MapGeneratorFloorTexture {
    /// The floor of a room of this kind, or of a corridor or tunnel (`nil`).
    static func texture(of kind: MapGeneratorKind?, settings: MapGeneratorSettings) -> MapGeneratorFloorTexture {
        if kind == .terrace { return .paving }
        let importance = kind?.importance ?? .ordinary
        if case .texture(let chosen) = settings.floorStyle {
            return kind != nil && importance == .main && settings.structure == .building ? chosen.accent : chosen
        }
        switch settings.structure {
        case .cave: return caveTexture(of: kind)
        case .dungeon: return dungeonTexture(of: kind, settings: settings, importance: importance)
        case .building: return buildingTexture(of: kind, purpose: settings.purpose, importance: importance)
        }
    }

    private static func caveTexture(of kind: MapGeneratorKind?) -> MapGeneratorFloorTexture {
        guard let kind else { return .earth }
        switch kind {
        case .den, .lair, .bonePit, .entranceTunnel, .caveOpening, .caveMouth: return .earth
        case .spring, .floodedCavern, .grotto: return .cobblestone
        default: return .rock
        }
    }

    private static func dungeonTexture(of kind: MapGeneratorKind?, settings: MapGeneratorSettings, importance: MapGeneratorImportance) -> MapGeneratorFloorTexture {
        // Corridors are laid with square pavers.
        guard let kind else { return settings.purpose == .sewer ? .cobblestone : .paving }
        switch kind {
        case .entryStairs: return .flagstones
        case .ossuary, .verminNest, .bonePit, .mineShaft, .oreChamber, .minerQuarters, .toolStore: return .earth
        case .cistern, .pumpRoom, .sewerEntrance, .junction, .floodedCavern: return .cobblestone
        case .sarcophagusChamber, .burialChamber, .treasury, .vault, .reliquary, .leaderChamber, .hoard: return .marble
        case .antechamber, .warRoom, .laboratory: return .tiles
        default: break
        }
        if settings.purpose == .mine { return .earth }
        return importance == .main ? .tiles : .flagstones
    }

    private static func buildingTexture(of kind: MapGeneratorKind?, purpose: MapGeneratorPurpose, importance: MapGeneratorImportance) -> MapGeneratorFloorTexture {
        switch importance {
        case .service:
            return kind == .stable ? .earth : .flagstones
        case .main:
            switch purpose {
            case .manor, .fortress: return .flagstones
            case .temple: return .marble
            case .library: return .parquet
            default: return .planks
            }
        case .notable:
            switch purpose {
            case .manor, .library: return .parquet
            case .temple: return kind == .sanctuary ? .marble : .flagstones
            case .fortress: return .flagstones
            default: return .planks
            }
        case .ordinary:
            switch purpose {
            case .fortress, .temple: return .flagstones
            case .manor: return kind == .hall ? .parquet : .planks
            default: return .planks
            }
        }
    }
}
