// @copyright André Trettin

import Foundation

/// What a room is for. The kind decides its name, its size, how deep in the place it lies and what it wants to be next to.
enum MapGeneratorKind: String, CaseIterable, Hashable, Sendable {
    case hall, staircase, stairsUp, stairsDown, commonRoom, kitchen
    case pantry, cellar, storeroom, guestRoom, bedroom, masterBedroom
    case livingRoom, diningRoom, study, washroom, stable, workshop
    case shopFloor, backRoom, countingRoom, servantsQuarters, nave, sanctuary
    case sacristy, chapel, acolyteCell, reliquary, refectory, readingHall
    case archive, scriptorium, gatehouse, guardRoom, barracks, armory
    case greatHall, prisonCell, jailerOffice, interrogationRoom, warRoom, treasury
    case officerQuarters, antechamber, burialChamber, ossuary, embalmingRoom, sarcophagusChamber
    case vault, trapRoom, mineEntrance, mineShaft, oreChamber, minerQuarters
    case toolStore, floodedCavern, sewerEntrance, junction, cistern, pumpRoom
    case smugglersStash, verminNest, lookout, leaderChamber, laboratory, caveMouth
    case den, bonePit, hoard, lair, greatCavern, cavern
    case grotto, gallery, spring, shrineChamber, chamber
    /// The ways in from outside, which the entrance of a place adds: they are no rooms the game master asked for.
    case entryStairs, terrace, entranceTunnel, caveOpening
    /// A room in the ground between the rooms that has no door at all: found only by breaking a wall or by magic.
    case sealedChamber
    // Rooms of the present day. Their profiles are in `MapGeneratorKind+Periods.swift`.
    case openOffice, meetingRoom, executiveOffice, reception, breakRoom, serverRoom, barRoom, ward
    case operatingRoom, examinationRoom, waitingRoom, pharmacy, morgue, squadRoom, evidenceRoom, securityRoom
    case loadingBay, storageHall, garage, laundry
    // Rooms of the future.
    case bridge, crewQuarters, captainQuarters, medbay, engineRoom, reactorChamber, cargoHold, airlock
    case hydroponics, messHall, cryoChamber, commandCenter, hangar, commsRoom, robotBay

    /// The English words of the kind (`minerQuarters` is "miner quarters"): what the writing model is told.
    var englishName: String {
        var result = ""
        for character in rawValue {
            if character.isUppercase { result.append(" ") }
            result.append(character.lowercased())
        }
        return result
    }

    /// Whether people or animals sleep here.
    var isForSleeping: Bool {
        switch self {
        case .guestRoom, .bedroom, .masterBedroom, .servantsQuarters, .acolyteCell, .barracks, .officerQuarters, .minerQuarters,
             .den, .crewQuarters, .captainQuarters: true
        default: false
        }
    }

    var profile: MapGeneratorKindProfile {
        switch self {
        case .hall:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Hall", bundle: .module),
                blurb: LocalizedStringResource("A narrow passage with doors on both sides.", bundle: .module),
                width: 8...14, depth: 1...2, progress: 0.0, traits: [.circulation], near: []
            )
        case .staircase:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Staircase", bundle: .module),
                blurb: LocalizedStringResource("A steep stair leads to the other floors.", bundle: .module),
                width: 1...2, depth: 3...4, progress: 0.3, traits: [.circulation, .stairs, .noWindows], near: []
            )
        case .stairsUp:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Stairs Up", bundle: .module),
                blurb: LocalizedStringResource("Worn steps climb to the level above.", bundle: .module),
                width: 1...2, depth: 3...4, progress: 0.0, traits: [.circulation, .stairs, .noWindows], near: []
            )
        case .stairsDown:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Stairs Down", bundle: .module),
                blurb: LocalizedStringResource("Worn steps lead down into the dark.", bundle: .module),
                width: 1...2, depth: 3...4, progress: 0.9, traits: [.circulation, .stairs, .noWindows], near: []
            )
        case .commonRoom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Common Room", bundle: .module),
                blurb: LocalizedStringResource("Long tables and benches stand around a big hearth.", bundle: .module),
                width: 9...12, depth: 5...6, progress: 0.05, traits: [], near: [.kitchen]
            )
        case .kitchen:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Kitchen", bundle: .module),
                blurb: LocalizedStringResource("A hearth, a work table and hanging pots.", bundle: .module),
                width: 4...6, depth: 4...5, progress: 0.2, traits: [], near: [.commonRoom, .diningRoom, .pantry]
            )
        case .pantry:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Pantry", bundle: .module),
                blurb: LocalizedStringResource("Shelves of preserves, sacks of flour and dried meat.", bundle: .module),
                width: 3...4, depth: 3...4, progress: 0.25, traits: [.annex, .noWindows], near: [.kitchen]
            )
        case .cellar:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Cellar", bundle: .module),
                blurb: LocalizedStringResource("Barrels and crates stand in the cool dark.", bundle: .module),
                width: 5...7, depth: 4...6, progress: 0.5, traits: [.below, .noWindows], near: [.kitchen, .storeroom]
            )
        case .storeroom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Storeroom", bundle: .module),
                blurb: LocalizedStringResource("Crates, sacks and tools are stacked along the walls.", bundle: .module),
                width: 4...5, depth: 3...4, progress: 0.4, traits: [.noWindows], near: [.kitchen, .shopFloor]
            )
        case .guestRoom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Guest Room", bundle: .module),
                blurb: LocalizedStringResource("A bed, a chest and a washstand.", bundle: .module),
                width: 4...5, depth: 4...5, progress: 0.6, traits: [.upper], near: []
            )
        case .bedroom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Bedroom", bundle: .module),
                blurb: LocalizedStringResource("A bed, a chest and a small table.", bundle: .module),
                width: 4...5, depth: 4...5, progress: 0.6, traits: [.upper], near: [.washroom]
            )
        case .masterBedroom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Master Bedroom", bundle: .module),
                blurb: LocalizedStringResource("A large bed with curtains, a wardrobe and a desk.", bundle: .module),
                width: 5...6, depth: 5...6, progress: 0.8, traits: [.upper], near: [.study, .washroom]
            )
        case .livingRoom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Living Room", bundle: .module),
                blurb: LocalizedStringResource("Chairs around a hearth, a table and a rug.", bundle: .module),
                width: 5...7, depth: 5...6, progress: 0.15, traits: [], near: [.diningRoom]
            )
        case .diningRoom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Dining Room", bundle: .module),
                blurb: LocalizedStringResource("A long table with chairs and a sideboard.", bundle: .module),
                width: 5...7, depth: 4...5, progress: 0.25, traits: [], near: [.kitchen, .livingRoom]
            )
        case .study:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Study", bundle: .module),
                blurb: LocalizedStringResource("A desk covered in papers, shelves and a lamp.", bundle: .module),
                width: 4...5, depth: 4...4, progress: 0.6, traits: [], near: [.masterBedroom, .readingHall]
            )
        case .washroom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Washroom", bundle: .module),
                blurb: LocalizedStringResource("A tub, a basin and a bucket.", bundle: .module),
                width: 3...3, depth: 3...4, progress: 0.7, traits: [.annex], near: [.bedroom, .masterBedroom, .guestRoom]
            )
        case .stable:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Stable", bundle: .module),
                blurb: LocalizedStringResource("Stalls with straw and tack on the walls.", bundle: .module),
                width: 6...8, depth: 4...5, progress: 0.3, traits: [], near: []
            )
        case .workshop:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Workshop", bundle: .module),
                blurb: LocalizedStringResource("A workbench with tools and half-finished work.", bundle: .module),
                width: 5...6, depth: 5...5, progress: 0.35, traits: [], near: [.storeroom]
            )
        case .shopFloor:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Shop Floor", bundle: .module),
                blurb: LocalizedStringResource("Counters and shelves full of wares, a bell above the door.", bundle: .module),
                width: 8...11, depth: 5...6, progress: 0.05, traits: [], near: [.storeroom, .backRoom]
            )
        case .backRoom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Back Room", bundle: .module),
                blurb: LocalizedStringResource("A cramped room for bookkeeping and spare stock.", bundle: .module),
                width: 4...4, depth: 4...4, progress: 0.4, traits: [], near: [.shopFloor, .storeroom]
            )
        case .countingRoom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Counting Room", bundle: .module),
                blurb: LocalizedStringResource("A strongbox, ledgers and a heavy desk.", bundle: .module),
                width: 4...5, depth: 4...4, progress: 0.6, traits: [], near: [.backRoom]
            )
        case .servantsQuarters:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Servants' Quarters", bundle: .module),
                blurb: LocalizedStringResource("Narrow bunks and a few hooks for clothes.", bundle: .module),
                width: 5...6, depth: 4...4, progress: 0.5, traits: [.upper], near: [.kitchen]
            )
        case .nave:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Nave", bundle: .module),
                blurb: LocalizedStringResource("Rows of pews lead to an altar under high windows.", bundle: .module),
                width: 12...16, depth: 5...6, progress: 0.05, traits: [], near: [.sanctuary]
            )
        case .sanctuary:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Sanctuary", bundle: .module),
                blurb: LocalizedStringResource("An altar with candles and holy symbols.", bundle: .module),
                width: 5...6, depth: 5...6, progress: 0.6, traits: [], near: [.nave, .sacristy]
            )
        case .sacristy:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Sacristy", bundle: .module),
                blurb: LocalizedStringResource("Vestments, candles and sacred vessels in cupboards.", bundle: .module),
                width: 4...4, depth: 4...4, progress: 0.7, traits: [.annex], near: [.sanctuary]
            )
        case .chapel:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Side Chapel", bundle: .module),
                blurb: LocalizedStringResource("A small altar and a few kneeling benches.", bundle: .module),
                width: 4...5, depth: 4...5, progress: 0.4, traits: [], near: [.nave]
            )
        case .acolyteCell:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Acolyte's Cell", bundle: .module),
                blurb: LocalizedStringResource("A plain cot, a stool and a prayer book.", bundle: .module),
                width: 3...3, depth: 3...4, progress: 0.5, traits: [.upper], near: []
            )
        case .reliquary:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Reliquary", bundle: .module),
                blurb: LocalizedStringResource("A locked case holds the holy relics of the place.", bundle: .module),
                width: 3...4, depth: 3...4, progress: 0.95, traits: [.deadEnd, .noWindows], near: [.sanctuary]
            )
        case .refectory:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Refectory", bundle: .module),
                blurb: LocalizedStringResource("Long plain tables where the faithful take their meals.", bundle: .module),
                width: 6...7, depth: 5...5, progress: 0.35, traits: [], near: [.kitchen]
            )
        case .readingHall:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Reading Hall", bundle: .module),
                blurb: LocalizedStringResource("Shelves up to the ceiling and tables under lamps.", bundle: .module),
                width: 10...14, depth: 4...5, progress: 0.05, traits: [], near: [.archive]
            )
        case .archive:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Archive", bundle: .module),
                blurb: LocalizedStringResource("Rolled scrolls and ledgers on tall shelves.", bundle: .module),
                width: 5...6, depth: 4...5, progress: 0.4, traits: [.noWindows], near: [.readingHall, .scriptorium]
            )
        case .scriptorium:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Scriptorium", bundle: .module),
                blurb: LocalizedStringResource("Slanted desks, ink pots and quills.", bundle: .module),
                width: 5...6, depth: 4...5, progress: 0.5, traits: [], near: [.archive]
            )
        case .gatehouse:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Gatehouse", bundle: .module),
                blurb: LocalizedStringResource("A heavy gate with a winch and arrow slits.", bundle: .module),
                width: 5...6, depth: 4...5, progress: 0.02, traits: [], near: [.guardRoom]
            )
        case .guardRoom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Guard Room", bundle: .module),
                blurb: LocalizedStringResource("A table with dice, a rack of spears and a bench.", bundle: .module),
                width: 5...6, depth: 4...5, progress: 0.15, traits: [], near: [.gatehouse, .barracks]
            )
        case .barracks:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Barracks", bundle: .module),
                blurb: LocalizedStringResource("Rows of bunks and footlockers.", bundle: .module),
                width: 7...9, depth: 5...6, progress: 0.35, traits: [], near: [.guardRoom, .armory]
            )
        case .armory:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Armory", bundle: .module),
                blurb: LocalizedStringResource("Racks of weapons and armor.", bundle: .module),
                width: 5...6, depth: 4...5, progress: 0.4, traits: [.noWindows], near: [.guardRoom, .barracks]
            )
        case .greatHall:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Great Hall", bundle: .module),
                blurb: LocalizedStringResource("A high hall with banners, a hearth and long tables.", bundle: .module),
                width: 10...12, depth: 6...7, progress: 0.1, traits: [], near: [.kitchen]
            )
        case .prisonCell:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Prison Cell", bundle: .module),
                blurb: LocalizedStringResource("A bare cell with straw and a rusty ring in the wall.", bundle: .module),
                width: 3...3, depth: 3...4, progress: 0.6, traits: [.noWindows], near: [.jailerOffice, .interrogationRoom]
            )
        case .jailerOffice:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Jailer's Office", bundle: .module),
                blurb: LocalizedStringResource("A desk with keys on hooks and a stool.", bundle: .module),
                width: 4...4, depth: 4...4, progress: 0.45, traits: [], near: [.prisonCell]
            )
        case .interrogationRoom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Interrogation Room", bundle: .module),
                blurb: LocalizedStringResource("A chair with straps, a table and a brazier.", bundle: .module),
                width: 4...5, depth: 4...4, progress: 0.65, traits: [.noWindows], near: [.prisonCell]
            )
        case .warRoom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("War Room", bundle: .module),
                blurb: LocalizedStringResource("A big table with maps and markers.", bundle: .module),
                width: 5...6, depth: 5...5, progress: 0.7, traits: [], near: [.greatHall]
            )
        case .treasury:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Treasury", bundle: .module),
                blurb: LocalizedStringResource("Iron-bound chests behind a heavy door.", bundle: .module),
                width: 4...4, depth: 4...4, progress: 1.0, traits: [.deadEnd, .noWindows], near: [.warRoom, .greatHall, .leaderChamber]
            )
        case .officerQuarters:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Officers' Quarters", bundle: .module),
                blurb: LocalizedStringResource("A bed, a locked chest and a map case.", bundle: .module),
                width: 4...5, depth: 4...5, progress: 0.6, traits: [.upper], near: [.warRoom]
            )
        case .antechamber:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Antechamber", bundle: .module),
                blurb: LocalizedStringResource("A dim room with carved walls and a worn floor.", bundle: .module),
                width: 5...6, depth: 4...5, progress: 0.0, traits: [], near: []
            )
        case .burialChamber:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Burial Chamber", bundle: .module),
                blurb: LocalizedStringResource("Stone shelves hold wrapped bodies and grave goods.", bundle: .module),
                width: 5...7, depth: 4...6, progress: 0.5, traits: [], near: [.ossuary]
            )
        case .ossuary:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Ossuary", bundle: .module),
                blurb: LocalizedStringResource("Bones are stacked in neat walls and heaps.", bundle: .module),
                width: 5...6, depth: 5...6, progress: 0.55, traits: [], near: [.burialChamber]
            )
        case .embalmingRoom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Embalming Room", bundle: .module),
                blurb: LocalizedStringResource("A stone slab, stoppered jars and rusty tools.", bundle: .module),
                width: 5...5, depth: 4...5, progress: 0.6, traits: [], near: [.burialChamber]
            )
        case .sarcophagusChamber:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Sarcophagus Chamber", bundle: .module),
                blurb: LocalizedStringResource("A great stone sarcophagus stands in the middle.", bundle: .module),
                width: 7...8, depth: 6...7, progress: 0.95, traits: [], near: [.vault]
            )
        case .vault:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Vault", bundle: .module),
                blurb: LocalizedStringResource("A sealed room of stone with a heavy chest.", bundle: .module),
                width: 4...5, depth: 4...5, progress: 1.0, traits: [.deadEnd, .noWindows], near: [.sarcophagusChamber]
            )
        case .trapRoom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Trapped Room", bundle: .module),
                blurb: LocalizedStringResource("The floor, the ceiling or the walls hide a trap.", bundle: .module),
                width: 4...5, depth: 4...5, progress: 0.4, traits: [], near: []
            )
        case .mineEntrance:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Mine Entrance", bundle: .module),
                blurb: LocalizedStringResource("Timber props frame a tunnel mouth with rails.", bundle: .module),
                width: 5...6, depth: 4...4, progress: 0.0, traits: [], near: []
            )
        case .mineShaft:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Shaft Chamber", bundle: .module),
                blurb: LocalizedStringResource("A deep shaft with a winch and a rickety lift.", bundle: .module),
                width: 4...4, depth: 4...5, progress: 0.3, traits: [], near: []
            )
        case .oreChamber:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Ore Chamber", bundle: .module),
                blurb: LocalizedStringResource("Glittering veins in the rock and heaps of rubble.", bundle: .module),
                width: 6...8, depth: 5...7, progress: 0.5, traits: [], near: [.mineShaft]
            )
        case .minerQuarters:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Miners' Quarters", bundle: .module),
                blurb: LocalizedStringResource("Bunks, a stove and old lamps.", bundle: .module),
                width: 6...7, depth: 5...6, progress: 0.35, traits: [], near: [.toolStore]
            )
        case .toolStore:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Tool Store", bundle: .module),
                blurb: LocalizedStringResource("Picks, shovels and coils of rope.", bundle: .module),
                width: 4...5, depth: 4...4, progress: 0.25, traits: [.noWindows], near: [.minerQuarters]
            )
        case .floodedCavern:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Flooded Cavern", bundle: .module),
                blurb: LocalizedStringResource("Black water fills the floor knee deep.", bundle: .module),
                width: 7...9, depth: 6...8, progress: 0.7, traits: [.wet], near: []
            )
        case .sewerEntrance:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Sewer Entrance", bundle: .module),
                blurb: LocalizedStringResource("An iron grate over a stinking channel.", bundle: .module),
                width: 4...5, depth: 4...4, progress: 0.0, traits: [.wet], near: []
            )
        case .junction:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Junction", bundle: .module),
                blurb: LocalizedStringResource("Several tunnels meet around a channel.", bundle: .module),
                width: 5...6, depth: 5...6, progress: 0.35, traits: [.wet], near: []
            )
        case .cistern:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Cistern", bundle: .module),
                blurb: LocalizedStringResource("A wide basin of dark water under a vaulted roof.", bundle: .module),
                width: 8...10, depth: 7...9, progress: 0.6, traits: [.wet], near: [.pumpRoom]
            )
        case .pumpRoom:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Pump Room", bundle: .module),
                blurb: LocalizedStringResource("Rusty valves and pipes around a big pump.", bundle: .module),
                width: 5...6, depth: 5...6, progress: 0.5, traits: [], near: [.cistern]
            )
        case .smugglersStash:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Smugglers' Stash", bundle: .module),
                blurb: LocalizedStringResource("Hidden crates behind a loose wall.", bundle: .module),
                width: 4...4, depth: 4...4, progress: 1.0, traits: [.deadEnd], near: [.junction, .cistern]
            )
        case .verminNest:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Vermin Nest", bundle: .module),
                blurb: LocalizedStringResource("A heap of rags, bones and filth.", bundle: .module),
                width: 7...8, depth: 6...7, progress: 0.95, traits: [], near: []
            )
        case .lookout:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Lookout", bundle: .module),
                blurb: LocalizedStringResource("A narrow spot with a view of the approach.", bundle: .module),
                width: 3...4, depth: 3...4, progress: 0.0, traits: [], near: []
            )
        case .leaderChamber:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Leader's Chamber", bundle: .module),
                blurb: LocalizedStringResource("A comfortable room with a heavy chair and a map table.", bundle: .module),
                width: 6...7, depth: 5...6, progress: 0.95, traits: [], near: [.treasury]
            )
        case .laboratory:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Laboratory", bundle: .module),
                blurb: LocalizedStringResource("Tables with glassware, jars and strange stains.", bundle: .module),
                width: 5...6, depth: 5...6, progress: 0.6, traits: [], near: []
            )
        case .caveMouth:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Cave Mouth", bundle: .module),
                blurb: LocalizedStringResource("A wide opening in the rock with cold air coming from the dark.", bundle: .module),
                width: 5...6, depth: 4...5, progress: 0.0, traits: [], near: []
            )
        case .den:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Den", bundle: .module),
                blurb: LocalizedStringResource("Matted bedding, gnawed bones and a strong smell.", bundle: .module),
                width: 6...8, depth: 6...8, progress: 0.5, traits: [], near: [.bonePit]
            )
        case .bonePit:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Bone Pit", bundle: .module),
                blurb: LocalizedStringResource("A pit full of bones, some of them fresh.", bundle: .module),
                width: 5...7, depth: 5...7, progress: 0.6, traits: [], near: [.den, .lair]
            )
        case .hoard:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Hoard Chamber", bundle: .module),
                blurb: LocalizedStringResource("A pile of coins, goblets and stolen goods.", bundle: .module),
                width: 5...6, depth: 5...6, progress: 1.0, traits: [.deadEnd], near: [.lair]
            )
        case .lair:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Lair", bundle: .module),
                blurb: LocalizedStringResource("A huge cavern with a heap of bedding in the middle.", bundle: .module),
                width: 9...11, depth: 8...10, progress: 0.95, traits: [], near: [.hoard]
            )
        case .greatCavern:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Great Cavern", bundle: .module),
                blurb: LocalizedStringResource("A vast cavern with a ceiling lost in the dark.", bundle: .module),
                width: 10...12, depth: 9...11, progress: 0.9, traits: [], near: []
            )
        case .cavern:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Cavern", bundle: .module),
                blurb: LocalizedStringResource("A rough cavern with a low, uneven ceiling.", bundle: .module),
                width: 6...9, depth: 6...9, progress: 0.4, traits: [], near: []
            )
        case .grotto:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Grotto", bundle: .module),
                blurb: LocalizedStringResource("A small hollow with glittering walls.", bundle: .module),
                width: 4...5, depth: 4...5, progress: 0.5, traits: [], near: []
            )
        case .gallery:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Gallery", bundle: .module),
                blurb: LocalizedStringResource("A long, winding hall of rock.", bundle: .module),
                width: 4...6, depth: 8...11, progress: 0.3, traits: [], near: []
            )
        case .spring:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Spring Chamber", bundle: .module),
                blurb: LocalizedStringResource("A clear spring wells up in a shallow pool.", bundle: .module),
                width: 5...6, depth: 5...6, progress: 0.55, traits: [.wet], near: []
            )
        case .shrineChamber:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Shrine", bundle: .module),
                blurb: LocalizedStringResource("An old altar with fresh offerings.", bundle: .module),
                width: 5...6, depth: 5...6, progress: 0.95, traits: [], near: []
            )
        case .chamber:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Chamber", bundle: .module),
                blurb: LocalizedStringResource("A bare room of rough stone.", bundle: .module),
                width: 5...7, depth: 4...6, progress: 0.45, traits: [], near: []
            )
        case .entryStairs:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Entry Stairs", bundle: .module),
                blurb: LocalizedStringResource("Worn steps climb up to the surface.", bundle: .module),
                width: 1...2, depth: 3...3, progress: 0.0, traits: [.circulation, .stairs, .noWindows, .deadEnd], near: []
            )
        case .terrace:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Terrace", bundle: .module),
                blurb: LocalizedStringResource("An open paved terrace lies in front of the entrance.", bundle: .module),
                width: 3...3, depth: 3...3, progress: 0.0, traits: [.circulation, .noWindows, .deadEnd, .open], near: []
            )
        case .entranceTunnel:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Entrance Tunnel", bundle: .module),
                blurb: LocalizedStringResource("A narrow tunnel leads out into the open air.", bundle: .module),
                width: 1...1, depth: 5...5, progress: 0.0, traits: [.circulation, .noWindows, .deadEnd], near: []
            )
        case .caveOpening:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Cave Opening", bundle: .module),
                blurb: LocalizedStringResource("A wide opening in the rock lets in daylight.", bundle: .module),
                width: 3...3, depth: 2...2, progress: 0.0, traits: [.circulation, .noWindows, .deadEnd], near: []
            )
        case .sealedChamber:
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Sealed Chamber", bundle: .module),
                blurb: LocalizedStringResource("A walled-up chamber without a door. What was shut in here has waited a long time.", bundle: .module),
                width: 2...3, depth: 2...3, progress: 1.0, traits: [.noWindows, .deadEnd], near: []
            )
        case .openOffice, .meetingRoom, .executiveOffice, .reception, .breakRoom, .serverRoom, .barRoom, .ward, .operatingRoom,
             .examinationRoom, .waitingRoom, .pharmacy, .morgue, .squadRoom, .evidenceRoom, .securityRoom, .loadingBay,
             .storageHall, .garage, .laundry, .bridge, .crewQuarters, .captainQuarters, .medbay, .engineRoom, .reactorChamber,
             .cargoHold, .airlock, .hydroponics, .messHall, .cryoChamber, .commandCenter, .hangar, .commsRoom, .robotBay:
            periodProfile
        }
    }
}
