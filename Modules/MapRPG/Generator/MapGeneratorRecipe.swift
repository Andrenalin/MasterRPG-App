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
        case .apartment:
            MapGeneratorRecipe(
                hub: .hall,
                required: [.livingRoom, .kitchen, .bedroom, .washroom],
                pool: entries([
                    (.bedroom, 2, 3), (.washroom, 1, 1), (.diningRoom, 1, 1), (.study, 1, 1), (.storeroom, 1, 1),
                    (.laundry, 1, 1), (.masterBedroom, 1.5, 1), (.guestRoom, 1, 2), (.garage, 0.6, 1)
                ])
            )
        case .office:
            MapGeneratorRecipe(
                hub: .openOffice,
                required: [.reception, .meetingRoom, .washroom],
                pool: entries([
                    (.openOffice, 1.5, 3), (.executiveOffice, 2, 4), (.meetingRoom, 1, 2), (.breakRoom, 1, 1),
                    (.serverRoom, 1, 1), (.storeroom, 1, 2), (.washroom, 1, 2), (.securityRoom, 0.6, 1), (.waitingRoom, 0.6, 1)
                ])
            )
        case .bar:
            MapGeneratorRecipe(
                hub: .barRoom,
                required: [.washroom, .storeroom, .kitchen],
                pool: entries([
                    (.backRoom, 2, 2), (.executiveOffice, 1, 1), (.cellar, 1.5, 1), (.washroom, 1, 2), (.breakRoom, 1, 1),
                    (.storeroom, 1, 2), (.garage, 0.5, 1), (.securityRoom, 0.6, 1)
                ])
            )
        case .hospital:
            MapGeneratorRecipe(
                hub: .hall,
                required: [.reception, .ward, .examinationRoom, .operatingRoom],
                pool: entries([
                    (.ward, 3, 5), (.examinationRoom, 2, 4), (.waitingRoom, 1.5, 2), (.pharmacy, 1, 1), (.operatingRoom, 1, 2),
                    (.morgue, 1, 1), (.washroom, 1, 3), (.breakRoom, 1, 1), (.storeroom, 1, 2), (.laboratory, 1, 1),
                    (.executiveOffice, 1, 2)
                ])
            )
        case .policeStation:
            MapGeneratorRecipe(
                hub: .squadRoom,
                required: [.reception, .prisonCell, .interrogationRoom, .armory],
                pool: entries([
                    (.prisonCell, 2, 4), (.interrogationRoom, 1, 2), (.evidenceRoom, 1.5, 1), (.executiveOffice, 1.5, 2),
                    (.breakRoom, 1, 1), (.washroom, 1, 2), (.garage, 1, 1), (.meetingRoom, 1, 1), (.securityRoom, 1, 1),
                    (.waitingRoom, 0.6, 1)
                ])
            )
        case .warehouse:
            MapGeneratorRecipe(
                hub: .storageHall,
                required: [.loadingBay, .executiveOffice, .storeroom],
                pool: entries([
                    (.storageHall, 2, 3), (.loadingBay, 1, 2), (.securityRoom, 1, 1), (.breakRoom, 1, 1), (.washroom, 1, 1),
                    (.workshop, 1, 1), (.garage, 1, 1), (.storeroom, 2, 4)
                ])
            )
        case .colonyHabitat:
            MapGeneratorRecipe(
                hub: .hall,
                required: [.crewQuarters, .messHall, .hydroponics],
                pool: entries([
                    (.crewQuarters, 3, 5), (.livingRoom, 1, 1), (.kitchen, 1, 1), (.washroom, 1.5, 2), (.medbay, 1, 1),
                    (.laboratory, 1, 1), (.workshop, 1, 1), (.storeroom, 1, 2), (.commsRoom, 1, 1), (.airlock, 1, 1)
                ])
            )
        case .researchLab:
            MapGeneratorRecipe(
                hub: .laboratory,
                required: [.securityRoom, .serverRoom, .cryoChamber],
                pool: entries([
                    (.laboratory, 2.5, 4), (.medbay, 1, 1), (.serverRoom, 1, 2), (.meetingRoom, 1, 1), (.crewQuarters, 1, 2),
                    (.washroom, 1, 2), (.storeroom, 1, 2), (.robotBay, 1, 1), (.reactorChamber, 0.6, 1), (.cryoChamber, 1, 1)
                ])
            )
        case .cantina:
            MapGeneratorRecipe(
                hub: .barRoom,
                required: [.kitchen, .storeroom, .washroom],
                pool: entries([
                    (.backRoom, 2, 3), (.crewQuarters, 1.5, 3), (.cargoHold, 0.8, 1), (.storeroom, 1, 2), (.washroom, 1, 2),
                    (.executiveOffice, 1, 1), (.securityRoom, 0.8, 1), (.engineRoom, 0.4, 1)
                ])
            )
        case .house, .caverns, .mine, .sewer, .crypt, .lair, .shrine, .bunker, .spaceStation, .starship, .asteroidMine:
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
        case .bunker:
            MapGeneratorRecipe(
                entrance: .securityRoom, boss: .commandCenter, treasure: .armory,
                pool: entries([
                    (.barracks, 2, 3), (.serverRoom, 1, 1), (.storeroom, 2, 3), (.breakRoom, 1, 1), (.washroom, 1, 2),
                    (.medbay, 1, 1), (.kitchen, 1, 1), (.laboratory, 1, 2), (.prisonCell, 0.6, 1), (.engineRoom, 1, 1),
                    (.commsRoom, 1, 1), (.chamber, 1, 2)
                ]),
                gap: 2...5
            )
        case .spaceStation:
            MapGeneratorRecipe(
                entrance: .airlock, boss: .commandCenter, treasure: .cargoHold,
                pool: entries([
                    (.crewQuarters, 3, 4), (.messHall, 1.5, 1), (.medbay, 1.5, 1), (.engineRoom, 1, 1), (.hydroponics, 1.5, 2),
                    (.laboratory, 1.5, 2), (.commsRoom, 1, 1), (.robotBay, 1, 1), (.armory, 1, 1), (.washroom, 1, 2),
                    (.hangar, 0.8, 1), (.reactorChamber, 1, 1), (.storeroom, 1, 2)
                ]),
                gap: 2...5
            )
        case .starship:
            MapGeneratorRecipe(
                entrance: .airlock, boss: .bridge, treasure: .cargoHold,
                pool: entries([
                    (.crewQuarters, 3, 4), (.captainQuarters, 1.5, 1), (.messHall, 1.5, 1), (.medbay, 1.5, 1),
                    (.engineRoom, 2, 2), (.reactorChamber, 1, 1), (.cryoChamber, 1, 1), (.armory, 1, 1), (.hangar, 1, 1),
                    (.prisonCell, 0.8, 2), (.washroom, 1, 2), (.commsRoom, 1, 1), (.storeroom, 1, 2)
                ]),
                gap: 1...3
            )
        case .house, .manor, .tavern, .shop, .caverns, .apartment, .office, .bar, .hospital, .policeStation, .warehouse,
             .colonyHabitat, .researchLab, .cantina, .asteroidMine:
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
        case .asteroidMine:
            MapGeneratorRecipe(
                entrance: .airlock, boss: .reactorChamber, treasure: .cargoHold,
                pool: entries([
                    (.mineShaft, 1.5, 2), (.oreChamber, 2.5, 4), (.crewQuarters, 1, 2), (.toolStore, 1, 1), (.robotBay, 1, 1),
                    (.cavern, 3, 5), (.grotto, 1.5, 2), (.engineRoom, 1, 1)
                ]),
                gap: 3...8
            )
        case .caverns, .house, .manor, .tavern, .temple, .shop, .library, .fortress, .crypt, .sewer, .apartment, .office, .bar,
             .hospital, .policeStation, .warehouse, .bunker, .colonyHabitat, .researchLab, .cantina, .spaceStation, .starship:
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
