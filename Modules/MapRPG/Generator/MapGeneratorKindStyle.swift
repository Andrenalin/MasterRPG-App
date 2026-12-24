// @copyright André Trettin

import Foundation

/// What the floor of a room is made of: the picture draws it.
enum MapGeneratorFloorTexture: Int, CaseIterable, Identifiable, Equatable, Codable, Sendable {
    case planks, parquet, flagstones, tiles, marble, paving, cobblestone, earth, rock
    // Added later; the raw values are stored as the id of a texture of the app, so never renumber a case.
    case gravel, blueGravel, sand, dirt, stoneBlocks, brick, lightWood, darkWood, ironPlate, copper, steel, carpet
    // Of the present day and the future.
    case concrete, linoleum, plastic, rubber, glass, deckPlate, hullPanel, screen, upholstery, greenery
    // For the houses of villages and cities: roofs, and two walls.
    case roofTiles, slate, thatch, shingles, corrugated, roofFelt, plaster, timberFrame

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
        case .gravel: LocalizedStringResource("Grey Gravel", bundle: .module)
        case .blueGravel: LocalizedStringResource("Blue-Grey Gravel", bundle: .module)
        case .sand: LocalizedStringResource("Sand", bundle: .module)
        case .dirt: LocalizedStringResource("Dirt", bundle: .module)
        case .stoneBlocks: LocalizedStringResource("Stone Blocks", bundle: .module)
        case .brick: LocalizedStringResource("Bricks", bundle: .module)
        case .lightWood: LocalizedStringResource("Light Wood", bundle: .module)
        case .darkWood: LocalizedStringResource("Dark Wood", bundle: .module)
        case .ironPlate: LocalizedStringResource("Iron Plates", bundle: .module)
        case .copper: LocalizedStringResource("Copper", bundle: .module)
        case .steel: LocalizedStringResource("Steel Tread", bundle: .module)
        case .carpet: LocalizedStringResource("Carpet", bundle: .module)
        case .concrete: LocalizedStringResource("Concrete", bundle: .module)
        case .linoleum: LocalizedStringResource("Linoleum", bundle: .module)
        case .plastic: LocalizedStringResource("White Plastic", bundle: .module)
        case .rubber: LocalizedStringResource("Black Rubber", bundle: .module)
        case .glass: LocalizedStringResource("Glass", bundle: .module)
        case .deckPlate: LocalizedStringResource("Deck Plates", bundle: .module)
        case .hullPanel: LocalizedStringResource("Hull Panels", bundle: .module)
        case .screen: LocalizedStringResource("Screen", bundle: .module)
        case .upholstery: LocalizedStringResource("Upholstery", bundle: .module)
        case .greenery: LocalizedStringResource("Greenery", bundle: .module)
        case .roofTiles: LocalizedStringResource("Roof Tiles", bundle: .module)
        case .slate: LocalizedStringResource("Slate", bundle: .module)
        case .thatch: LocalizedStringResource("Thatch", bundle: .module)
        case .shingles: LocalizedStringResource("Wood Shingles", bundle: .module)
        case .corrugated: LocalizedStringResource("Corrugated Metal", bundle: .module)
        case .roofFelt: LocalizedStringResource("Roofing Felt", bundle: .module)
        case .plaster: LocalizedStringResource("Plaster", bundle: .module)
        case .timberFrame: LocalizedStringResource("Timber Frame", bundle: .module)
        }
    }

    /// What the texture is made of, to sort the picker.
    enum Category: CaseIterable, Identifiable {
        case wood, stone, ground, metal, fabric, synthetic, roof

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .wood: LocalizedStringResource("Wood", bundle: .module)
            case .stone: LocalizedStringResource("Stone", bundle: .module)
            case .ground: LocalizedStringResource("Ground", bundle: .module)
            case .metal: LocalizedStringResource("Metal", bundle: .module)
            case .fabric: LocalizedStringResource("Fabric", bundle: .module)
            case .synthetic: LocalizedStringResource("Modern Materials", bundle: .module)
            case .roof: LocalizedStringResource("Roofs", bundle: .module)
            }
        }

        /// The textures of the category, from light to dark where that makes sense.
        var textures: [MapGeneratorFloorTexture] {
            switch self {
            case .wood: [.lightWood, .planks, .parquet, .darkWood, .timberFrame]
            case .stone: [.flagstones, .stoneBlocks, .brick, .tiles, .marble, .paving, .cobblestone, .rock, .concrete, .plaster]
            case .ground: [.sand, .earth, .dirt, .gravel, .blueGravel, .greenery]
            case .metal: [.steel, .ironPlate, .copper, .deckPlate, .hullPanel]
            case .fabric: [.carpet, .upholstery]
            case .synthetic: [.plastic, .linoleum, .rubber, .glass, .screen]
            case .roof: [.roofTiles, .slate, .thatch, .shingles, .corrugated, .roofFelt]
            }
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
        case .gravel, .blueGravel: .paving
        case .sand, .dirt: .cobblestone
        case .stoneBlocks: .marble
        case .brick: .flagstones
        case .lightWood: .parquet
        case .darkWood: .marble
        case .ironPlate, .copper: .steel
        case .steel: .ironPlate
        case .carpet: .parquet
        case .concrete: .linoleum
        case .linoleum: .parquet
        case .plastic: .hullPanel
        case .rubber: .concrete
        case .glass: .plastic
        case .deckPlate: .hullPanel
        case .hullPanel: .deckPlate
        case .screen: .rubber
        case .upholstery: .carpet
        case .greenery: .concrete
        case .roofTiles: .slate
        case .slate: .roofTiles
        case .thatch: .shingles
        case .shingles: .thatch
        case .corrugated: .roofFelt
        case .roofFelt: .corrugated
        case .plaster: .timberFrame
        case .timberFrame: .plaster
        }
    }
}

/// The floor the whole place is made of, which the game master picks: the other floors of its rooms follow from it.
enum MapGeneratorFloorStyle: Hashable, Identifiable, Codable, Sendable {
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
        case .greatHall, .nave, .readingHall, .commonRoom, .sarcophagusChamber, .lair, .greatCavern, .shopFloor, .openOffice,
             .barRoom, .squadRoom, .storageHall, .bridge, .commandCenter:
            .main
        case .meetingRoom, .executiveOffice, .operatingRoom, .ward, .reception, .captainQuarters, .medbay, .engineRoom,
             .reactorChamber, .cargoHold, .hangar:
            .notable
        case .sanctuary, .diningRoom, .masterBedroom, .study, .livingRoom, .reliquary, .treasury, .vault, .leaderChamber, .hoard,
             .burialChamber, .antechamber, .chapel, .scriptorium, .archive, .countingRoom, .officerQuarters, .warRoom, .laboratory,
             .shrineChamber, .spring, .cistern, .armory:
            .notable
        case .kitchen, .pantry, .cellar, .storeroom, .washroom, .stable, .workshop, .toolStore, .pumpRoom, .verminNest, .bonePit,
             .prisonCell, .ossuary, .embalmingRoom, .laundry, .garage, .serverRoom, .securityRoom, .breakRoom, .pharmacy,
             .airlock, .loadingBay:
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
        case .hangar: 5...7
        case .storageHall, .reactorChamber: 4.5...6
        case .loadingBay, .engineRoom, .cargoHold: 3.5...4.5
        case .bridge, .commandCenter, .barRoom, .operatingRoom: 3...3.4
        case .openOffice, .squadRoom, .ward, .hydroponics, .messHall: 2.8...3.2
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
        if settings.period != .fantasy, settings.structure != .cave {
            return periodTexture(of: kind, settings: settings)
        }
        switch settings.structure {
        case .cave: return caveTexture(of: kind)
        case .dungeon: return dungeonTexture(of: kind, settings: settings, importance: importance)
        case .building: return buildingTexture(of: kind, purpose: settings.purpose, importance: importance)
        }
    }

    /// What the faces of a wall, door or window of a generated place are made of: rock in a cave, blocks of stone in a dungeon,
    /// and in a building what the kind of place is built of. Doors are wooden. A window has no texture: the table shows it as
    /// glass.
    /// - Returns: `nil` for a surface that stays plain.
    static func texture(ofSurface kind: RoomScanPlan.SurfaceKind, settings: MapGeneratorSettings) -> MapGeneratorFloorTexture? {
        switch kind {
        case .window, .opening:
            return nil
        case .door:
            switch settings.period {
            case .fantasy: return settings.purpose == .sewer ? .ironPlate : .darkWood
            case .modern:
                switch settings.purpose {
                case .apartment, .bar: return .lightWood
                case .bunker: return .ironPlate
                default: return .plastic
                }
            case .future: return .deckPlate
            }
        case .wall:
            if settings.period == .future { return settings.structure == .cave ? .rock : .hullPanel }
            if settings.period == .modern {
                switch settings.purpose {
                case .bar: return .brick
                case .warehouse, .policeStation, .bunker: return .concrete
                default: return .plastic
                }
            }
            switch settings.structure {
            case .cave: return .rock
            case .dungeon: return settings.purpose == .sewer ? .brick : (settings.purpose == .mine ? .rock : .stoneBlocks)
            case .building:
                switch settings.purpose {
                case .fortress, .temple: return .stoneBlocks
                case .manor, .library: return .brick
                case .shop, .house, .tavern: return .lightWood
                default: return .brick
                }
            }
        }
    }

    /// The floors of the present day and the future, by what the room is for.
    private static func periodTexture(of kind: MapGeneratorKind?, settings: MapGeneratorSettings) -> MapGeneratorFloorTexture {
        let isFuture = settings.period == .future
        let base: MapGeneratorFloorTexture = switch settings.purpose {
        case .apartment, .bar: .parquet
        case .office, .hospital, .policeStation: .linoleum
        case .warehouse, .bunker: .concrete
        case .cantina: .rubber
        case .colonyHabitat, .researchLab: .linoleum
        default: .deckPlate
        }
        guard let kind else { return base }
        switch kind {
        case .washroom, .morgue: return isFuture ? .plastic : .tiles
        case .operatingRoom: return .tiles
        case .medbay, .cryoChamber, .laboratory: return isFuture ? .plastic : .linoleum
        case .kitchen, .pantry, .laundry: return isFuture ? .deckPlate : .tiles
        case .bedroom, .masterBedroom, .guestRoom, .captainQuarters: return .carpet
        case .executiveOffice, .meetingRoom: return isFuture ? .upholstery : .parquet
        case .garage, .loadingBay, .storageHall, .cellar: return .concrete
        case .engineRoom, .reactorChamber, .cargoHold, .hangar, .airlock, .robotBay: return isFuture ? .steel : .concrete
        case .serverRoom, .hydroponics: return .rubber
        case .entryStairs, .terrace: return isFuture ? .steel : .paving
        default: return base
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
