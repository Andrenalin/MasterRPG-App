// @copyright André Trettin

import Foundation

/// Which rooms a purpose has, and how a dungeon or cave of it is shaped: the random table of the generator.
struct MapGeneratorRecipe: Sendable {
    struct Entry: Sendable {
        var kind: MapGeneratorKind
        var weight: Double
        /// How often the kind may appear in one place.
        var maximum: Int
    }

    /// Buildings: the main room the others are along. A hall when it is a passage only.
    var hub: MapGeneratorKind = .hall
    /// Dungeons and caves: the first room, the room at the end that the way leads to, and the one behind it.
    var entrance: MapGeneratorKind = .antechamber
    var boss: MapGeneratorKind?
    var treasure: MapGeneratorKind?
    /// Rooms every place of this purpose has, in the order they are taken when there are few rooms.
    var required: [MapGeneratorKind] = []
    var pool: [Entry] = []
    /// How many squares of corridor lie between two rooms of a dungeon, or of tunnel between two caves.
    var gap: ClosedRange<Int> = 2...5

    private static func entries(_ items: [(MapGeneratorKind, Double, Int)]) -> [Entry] {
        items.map { Entry(kind: $0.0, weight: $0.1, maximum: $0.2) }
    }

    static func recipe(for purpose: MapGeneratorPurpose, structure: MapGeneratorStructure) -> MapGeneratorRecipe {
        switch structure {
        case .building: building(purpose)
        case .dungeon: dungeon(purpose)
        case .cave: cave(purpose)
        }
    }

    // MARK: Buildings

    private static func building(_ purpose: MapGeneratorPurpose) -> MapGeneratorRecipe {
        switch purpose {
        case .house, .caverns, .mine, .sewer, .crypt, .lair, .shrine:
            MapGeneratorRecipe(
                hub: .hall,
                required: [.livingRoom, .kitchen, .bedroom],
                pool: entries([
                    (.bedroom, 2, 3), (.diningRoom, 1.5, 1), (.study, 1, 1), (.pantry, 1, 1), (.washroom, 1, 1),
                    (.storeroom, 1, 1), (.workshop, 1, 1), (.cellar, 1, 1), (.masterBedroom, 1.5, 1), (.guestRoom, 1, 2)
                ])
            )
        case .manor:
            MapGeneratorRecipe(
                hub: .hall,
                required: [.diningRoom, .kitchen, .masterBedroom, .livingRoom, .study],
                pool: entries([
                    (.study, 1, 2), (.guestRoom, 2, 4), (.servantsQuarters, 1.5, 1), (.pantry, 1, 1), (.storeroom, 1, 2),
                    (.cellar, 1, 1), (.washroom, 1, 2), (.stable, 1, 1), (.bedroom, 1.5, 3)
                ])
            )
        case .tavern:
            MapGeneratorRecipe(
                hub: .commonRoom,
                required: [.kitchen, .guestRoom, .cellar],
                pool: entries([
                    (.guestRoom, 3, 5), (.pantry, 1, 1), (.storeroom, 1, 2), (.cellar, 1, 1), (.stable, 1, 1),
                    (.bedroom, 1, 1), (.washroom, 1, 1), (.backRoom, 1, 1)
                ])
            )
        case .temple:
            MapGeneratorRecipe(
                hub: .nave,
                required: [.sanctuary, .sacristy],
                pool: entries([
                    (.chapel, 1.5, 3), (.acolyteCell, 2, 4), (.reliquary, 1, 1), (.refectory, 1, 1), (.kitchen, 1, 1),
                    (.archive, 1, 1), (.storeroom, 1, 1), (.washroom, 1, 1), (.cellar, 1, 1)
                ])
            )
        case .shop:
            MapGeneratorRecipe(
                hub: .shopFloor,
                required: [.storeroom, .backRoom],
                pool: entries([
                    (.workshop, 1, 1), (.countingRoom, 1, 1), (.bedroom, 1.5, 2), (.kitchen, 1, 1), (.cellar, 1, 1),
                    (.pantry, 1, 1), (.washroom, 1, 1), (.livingRoom, 1, 1)
                ])
            )
        case .library:
            MapGeneratorRecipe(
                hub: .readingHall,
                required: [.archive, .scriptorium],
                pool: entries([
                    (.archive, 2, 3), (.scriptorium, 1, 2), (.study, 1.5, 2), (.bedroom, 1, 2), (.storeroom, 1, 1),
                    (.laboratory, 1, 1), (.washroom, 1, 1), (.treasury, 0.5, 1)
                ])
            )
        case .fortress:
            MapGeneratorRecipe(
                hub: .greatHall,
                required: [.barracks, .armory, .guardRoom, .kitchen],
                pool: entries([
                    (.guardRoom, 1.5, 3), (.barracks, 1.5, 2), (.prisonCell, 2, 3), (.jailerOffice, 1, 1), (.warRoom, 1, 1),
                    (.treasury, 1, 1), (.officerQuarters, 1.5, 2), (.storeroom, 1, 2), (.cellar, 1, 1), (.stable, 1, 1),
                    (.gatehouse, 1, 1)
                ])
            )
        case .hideout:
            MapGeneratorRecipe(
                hub: .hall,
                required: [.guardRoom, .storeroom, .leaderChamber],
                pool: entries([
                    (.storeroom, 2, 3), (.barracks, 1, 1), (.kitchen, 1, 1), (.trapRoom, 1.5, 2), (.guardRoom, 1, 2),
                    (.countingRoom, 1, 1), (.prisonCell, 1, 1), (.cellar, 1, 1), (.workshop, 1, 1)
                ])
            )
        }
    }

    // MARK: Dungeons

    private static func dungeon(_ purpose: MapGeneratorPurpose) -> MapGeneratorRecipe {
        switch purpose {
        case .temple:
            MapGeneratorRecipe(
                entrance: .antechamber, boss: .sanctuary, treasure: .reliquary,
                pool: entries([
                    (.chapel, 2, 3), (.acolyteCell, 2, 3), (.sacristy, 1, 1), (.burialChamber, 1.5, 2), (.trapRoom, 1.5, 2),
                    (.chamber, 2, 3), (.storeroom, 1, 1), (.prisonCell, 1, 1), (.archive, 1, 1), (.refectory, 1, 1)
                ]),
                gap: 1...5
            )
        case .library:
            MapGeneratorRecipe(
                entrance: .antechamber, boss: .readingHall, treasure: .vault,
                pool: entries([
                    (.archive, 3, 4), (.scriptorium, 1.5, 2), (.study, 1.5, 2), (.trapRoom, 1.5, 2), (.chamber, 2, 3),
                    (.laboratory, 1.5, 2), (.storeroom, 1, 1)
                ]),
                gap: 1...4
            )
        case .fortress:
            MapGeneratorRecipe(
                entrance: .gatehouse, boss: .greatHall, treasure: .treasury,
                pool: entries([
                    (.guardRoom, 2, 3), (.barracks, 1.5, 2), (.armory, 1, 1), (.prisonCell, 3, 5), (.jailerOffice, 1, 1),
                    (.interrogationRoom, 1, 1), (.warRoom, 1, 1), (.storeroom, 1.5, 2), (.kitchen, 1, 1), (.chamber, 1.5, 2),
                    (.trapRoom, 1, 1)
                ]),
                gap: 2...5
            )
        case .crypt:
            MapGeneratorRecipe(
                entrance: .antechamber, boss: .sarcophagusChamber, treasure: .vault,
                pool: entries([
                    (.burialChamber, 4, 5), (.ossuary, 1.5, 2), (.embalmingRoom, 1, 1), (.chapel, 1, 1), (.trapRoom, 1.5, 2),
                    (.chamber, 1.5, 2)
                ]),
                gap: 1...4
            )
        case .mine:
            MapGeneratorRecipe(
                entrance: .mineEntrance, boss: .den, treasure: .hoard,
                pool: entries([
                    (.mineShaft, 2, 3), (.oreChamber, 2.5, 3), (.minerQuarters, 1, 1), (.toolStore, 1, 1), (.floodedCavern, 1, 1),
                    (.chamber, 1.5, 2), (.trapRoom, 0.5, 1)
                ]),
                gap: 2...6
            )
        case .sewer:
            MapGeneratorRecipe(
                entrance: .sewerEntrance, boss: .verminNest, treasure: .smugglersStash,
                pool: entries([
                    (.junction, 3, 4), (.cistern, 1.5, 2), (.pumpRoom, 1, 1), (.chamber, 1.5, 2), (.storeroom, 1, 1),
                    (.floodedCavern, 1, 1)
                ]),
                gap: 3...7
            )
        case .hideout:
            MapGeneratorRecipe(
                entrance: .lookout, boss: .leaderChamber, treasure: .treasury,
                pool: entries([
                    (.storeroom, 2, 2), (.barracks, 1, 1), (.kitchen, 1, 1), (.trapRoom, 1.5, 2), (.guardRoom, 2, 2),
                    (.prisonCell, 1.5, 2), (.chamber, 1.5, 2), (.laboratory, 1, 1), (.countingRoom, 1, 1)
                ]),
                gap: 2...5
            )
        case .lair:
            MapGeneratorRecipe(
                entrance: .antechamber, boss: .lair, treasure: .hoard,
                pool: entries([
                    (.den, 3, 3), (.bonePit, 1, 1), (.chamber, 2, 3), (.floodedCavern, 1, 1), (.prisonCell, 1, 1), (.trapRoom, 0.5, 1)
                ]),
                gap: 2...6
            )
        case .shrine:
            MapGeneratorRecipe(
                entrance: .antechamber, boss: .shrineChamber, treasure: .reliquary,
                pool: entries([
                    (.spring, 1.5, 1), (.chapel, 2, 2), (.acolyteCell, 1.5, 2), (.trapRoom, 1.5, 2), (.chamber, 2, 3), (.sacristy, 1, 1)
                ]),
                gap: 1...5
            )
        case .house, .manor, .tavern, .shop, .caverns:
            MapGeneratorRecipe(
                entrance: .antechamber, boss: .sarcophagusChamber, treasure: .vault,
                pool: entries([(.chamber, 3, 40), (.trapRoom, 1, 2)]),
                gap: 2...5
            )
        }
    }

    // MARK: Caves

    private static func cave(_ purpose: MapGeneratorPurpose) -> MapGeneratorRecipe {
        switch purpose {
        case .mine:
            MapGeneratorRecipe(
                entrance: .mineEntrance, boss: .den, treasure: .hoard,
                pool: entries([
                    (.mineShaft, 1.5, 2), (.oreChamber, 2.5, 3), (.minerQuarters, 1, 1), (.toolStore, 1, 1), (.floodedCavern, 1, 1),
                    (.cavern, 3, 4), (.grotto, 1.5, 2)
                ]),
                gap: 3...8
            )
        case .hideout:
            MapGeneratorRecipe(
                entrance: .lookout, boss: .leaderChamber, treasure: .treasury,
                pool: entries([
                    (.storeroom, 2, 2), (.barracks, 1, 1), (.kitchen, 1, 1), (.guardRoom, 2, 2), (.prisonCell, 1.5, 2),
                    (.cavern, 3, 4), (.grotto, 1, 1), (.trapRoom, 1, 1)
                ]),
                gap: 3...8
            )
        case .lair:
            MapGeneratorRecipe(
                entrance: .caveMouth, boss: .lair, treasure: .hoard,
                pool: entries([
                    (.den, 3, 3), (.bonePit, 1, 1), (.cavern, 4, 5), (.grotto, 1.5, 2), (.floodedCavern, 1, 1),
                    (.prisonCell, 1, 1), (.gallery, 1, 1)
                ]),
                gap: 3...8
            )
        case .shrine:
            MapGeneratorRecipe(
                entrance: .caveMouth, boss: .shrineChamber, treasure: .reliquary,
                pool: entries([
                    (.spring, 2, 2), (.grotto, 2, 2), (.cavern, 3, 4), (.acolyteCell, 1, 1), (.chapel, 1, 1), (.trapRoom, 1, 1),
                    (.gallery, 1, 1)
                ]),
                gap: 3...8
            )
        case .caverns, .house, .manor, .tavern, .temple, .shop, .library, .fortress, .crypt, .sewer:
            MapGeneratorRecipe(
                entrance: .caveMouth, boss: .greatCavern, treasure: .hoard,
                pool: entries([
                    (.cavern, 6, 12), (.grotto, 3, 4), (.gallery, 2, 3), (.floodedCavern, 2, 2), (.spring, 1, 1), (.den, 1, 1)
                ]),
                gap: 3...8
            )
        }
    }
}
