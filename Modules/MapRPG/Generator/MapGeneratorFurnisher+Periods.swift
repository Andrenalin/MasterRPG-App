// @copyright André Trettin

import Foundation

// What the rooms of the present day and the future hold, and the pieces that came later to the rooms of the old time.

extension MapGeneratorFurnisher {
    /// A piece that takes the squares its size asks for. A table stands in the room, everything else against a wall unless
    /// `mode` says otherwise.
    static func piece(_ kind: MapFurnitureKind, _ count: ClosedRange<Int> = 1...1, _ mode: Mode? = nil) -> Item {
        let size = kind.nominalSize
        func squares(_ meters: Double) -> Int { max(1, Int((meters / 0.5 - 0.2).rounded(.up))) }
        return Item(
            kind: kind, count: count, width: squares(size.width), depth: squares(size.depth),
            mode: mode ?? (kind.isFlat ? .carpet : (kind.isTable ? .center : .wall)), isTall: size.height > 1.2
        )
    }

    /// The rooms of the old time with the pieces that came later. A room without furniture stays without.
    static func withExtras(_ items: [Item], for kind: MapGeneratorKind) -> [Item] {
        guard !items.isEmpty else { return items }
        let extras: [Item] = switch kind {
        case .commonRoom: [piece(.candelabrum, 0...1), piece(.woodpile, 0...1)]
        case .kitchen: [piece(.woodpile, 0...1), piece(.trough, 0...1)]
        case .stable: [piece(.hayBale, 1...3), piece(.trough, 1...2)]
        case .workshop: [piece(.anvil, 0...1, .center), piece(.forge, 0...1), piece(.grindstone, 0...1), piece(.loom, 0...1)]
        case .servantsQuarters, .livingRoom: [piece(.spinningWheel, 0...1)]
        case .armory: [piece(.armorStand, 1...3), piece(.anvil, 0...1, .center), piece(.grindstone, 0...1)]
        case .guardRoom, .gatehouse: [piece(.brazier, 0...1), piece(.armorStand, 0...1)]
        case .greatHall: [piece(.pillar, 0...4, .center), piece(.statue, 0...2), piece(.brazier, 0...2), piece(.candelabrum, 0...2)]
        case .nave: [piece(.pillar, 2...4, .center), piece(.candelabrum, 0...2), piece(.lectern, 0...1)]
        case .sanctuary, .shrineChamber: [piece(.statue, 1...2), piece(.candelabrum, 1...2), piece(.brazier, 0...2)]
        case .chapel: [piece(.lectern, 0...1), piece(.candelabrum, 0...2)]
        case .readingHall, .scriptorium: [piece(.lectern, 0...2), piece(.candelabrum, 0...1)]
        case .interrogationRoom: [piece(.pillory, 0...1, .center), piece(.cage, 0...1), piece(.brazier, 0...1)]
        case .jailerOffice, .lair, .leaderChamber: [piece(.cage, 0...1)]
        case .toolStore: [piece(.grindstone, 0...1), piece(.woodpile, 0...1)]
        case .terrace: [piece(.well, 0...1, .center), piece(.statue, 0...2)]
        default: []
        }
        return items + extras
    }

    /// The furniture of a room of the present day or the future. Empty for a room that holds nothing.
    static func periodRecipe(for kind: MapGeneratorKind, period: MapPeriod, squares: Int, random: inout MapGeneratorRandom) -> [Item] {
        let isFuture = period == .future
        func seats(_ kind: MapFurnitureKind, _ count: ClosedRange<Int>) -> Item { piece(kind, count, .aroundTable) }
        func rows(_ kind: MapFurnitureKind, _ count: ClosedRange<Int>) -> Item { piece(kind, count, .rows) }
        func middle(_ kind: MapFurnitureKind, _ count: ClosedRange<Int> = 1...1) -> Item { piece(kind, count, .center) }
        /// Bunks or pods for a room that sleeps several, as many as the floor takes.
        func sleepers(_ kind: MapFurnitureKind) -> Item { piece(kind, max(2, squares / 24)...max(3, squares / 14)) }
        let chair: MapFurnitureKind = isFuture ? .commandChair : .officeChair
        let desk: MapFurnitureKind = isFuture ? .console : .officeDesk

        switch kind {
        case .livingRoom:
            return isFuture
                ? [piece(.sofa, 1...2), middle(.coffeeTable), piece(.holoDisplay), piece(.foodDispenser, 0...1), piece(.pottedPlant, 0...2)]
                : [piece(.carpet), piece(.sofa, 1...2), middle(.coffeeTable), piece(.television), piece(.armchair, 0...1),
                   piece(.bookcase, 0...2), piece(.pottedPlant, 0...2), piece(.piano, 0...1)]
        case .kitchen:
            return isFuture
                ? [piece(.kitchenUnit, 1...2), piece(.foodDispenser), piece(.refrigerator), middle(.smallTable, 0...1), seats(.chair, 0...2)]
                : [piece(.kitchenUnit, 1...2), piece(.cooker), piece(.refrigerator), piece(.washingMachine, 0...1),
                   middle(.smallTable, 0...1), seats(.chair, 2...4), piece(.cupboard, 0...1)]
        case .pantry:
            return [piece(.shelf, 2...3), piece(.crate, 0...2), piece(.refrigerator, 0...1)]
        case .cellar:
            return [piece(.shelf, 1...3), piece(.crate, 1...3), piece(.barrel, 0...2), piece(.washingMachine, 0...1)]
        case .storeroom:
            return isFuture
                ? [piece(.cargoContainer, 1...3), piece(.crate, 1...3), piece(.shelf, 0...2), piece(.energyCell, 0...2)]
                : [piece(.palletRack, 0...1), piece(.shelf, 1...3), piece(.crate, 1...3), piece(.locker, 0...1)]
        case .washroom:
            return isFuture
                ? [piece(.shower, 1...2), piece(.sink, 1...2), piece(.toilet, 1...2)]
                : [piece(.shower, 0...1), piece(.bathtub, 0...1), piece(.sink, 1...2), piece(.toilet, 1...2), piece(.washingMachine, 0...1)]
        case .laundry:
            return [piece(.washingMachine, 2...3), piece(.shelf, 0...1), piece(.sink, 0...1)]
        case .bedroom:
            return [piece(.carpet), piece(random.chance(0.6) ? .doubleBed : .bed), piece(.wardrobe), piece(.dresser, 0...1),
                    piece(.television, 0...1), piece(.pottedPlant, 0...1)]
        case .masterBedroom:
            return [piece(.carpet), piece(.doubleBed), piece(.wardrobe, 1...2), piece(.dresser, 0...1), piece(.television),
                    piece(.armchair, 0...1)]
        case .guestRoom:
            return [piece(.bed), piece(.wardrobe, 0...1), piece(.crate, 0...2)]
        case .diningRoom:
            return [piece(.carpet), middle(.table), seats(.chair, 4...6), piece(.dresser, 0...1), piece(.pottedPlant, 0...1)]
        case .study:
            return [piece(.officeDesk), seats(.officeChair, 1...1), piece(.bookcase, 1...2), piece(.filingCabinet, 0...1),
                    piece(.pottedPlant, 0...1)]
        case .workshop:
            return [piece(.workbench, 1...2), piece(.shelf, 1...2), piece(.locker, 0...1), piece(.crate, 0...2),
                    piece(isFuture ? .robot : .filingCabinet, 0...1)]
        case .backRoom:
            return isFuture
                ? [middle(.roundTable), seats(.chair, 2...4), piece(.sofa, 0...1), piece(.holoDisplay, 0...1)]
                : [middle(.table), seats(.chair, 3...4), piece(.sofa, 0...1), piece(.television, 0...1)]
        case .laboratory:
            return isFuture
                ? [piece(.console, 1...3), middle(.holoTable, 0...1), piece(.workbench, 1...2), piece(.serverRack, 0...1),
                   piece(.medPod, 0...1), piece(.hydroponicTray, 0...1), piece(.robot, 0...1)]
                : [piece(.workbench, 2...3), piece(.officeDesk, 0...2), seats(.officeChair, 0...2), piece(.medicineCabinet, 1...2),
                   piece(.refrigerator, 0...1), piece(.sink, 0...1)]
        case .armory:
            return [piece(.weaponRack, 2...3), piece(.locker, 1...2), piece(.crate, 0...2), piece(.workbench, 0...1)]
        case .prisonCell:
            return [piece(.bed), piece(.toilet), piece(.sink, 0...1)]
        case .interrogationRoom:
            return [middle(.table), seats(.chair, 2...3)]
        case .barracks:
            return [sleepers(isFuture ? .sleepPod : .bunkBed), piece(.locker, 1...2), middle(.table, 0...1), seats(.chair, 0...3)]
        case .chamber:
            return [piece(.crate, 0...2), piece(.shelf, 0...1)]
        case .terrace:
            return [piece(.pottedPlant, 1...3), piece(.bench, 0...2)]

        // The present day.
        case .openOffice:
            return [rows(.officeDesk, 4...10), seats(.officeChair, 4...10), piece(.filingCabinet, 1...3), piece(.whiteboard, 0...1),
                    piece(.pottedPlant, 1...2)]
        case .meetingRoom:
            return isFuture
                ? [middle(.holoTable), seats(.chair, 4...8), piece(.holoDisplay)]
                : [middle(.conferenceTable), seats(.officeChair, 6...8), piece(.whiteboard), piece(.television, 0...1),
                   piece(.pottedPlant, 0...1)]
        case .executiveOffice:
            return [piece(.carpet), piece(desk), seats(chair, 1...1), piece(isFuture ? .holoDisplay : .bookcase, 0...2),
                    piece(isFuture ? .serverRack : .filingCabinet, 0...1), piece(.sofa, 0...1), piece(.pottedPlant, 0...1)]
        case .reception:
            return [piece(.counter), piece(.officeChair, 1...2), piece(.sofa, 0...1), piece(.bench, 0...2), piece(.pottedPlant, 1...2)]
        case .breakRoom:
            return [piece(.kitchenUnit), piece(.vendingMachine), piece(.refrigerator, 0...1), piece(.sofa, 0...1),
                    middle(.roundTable), seats(.chair, 2...4)]
        case .serverRoom:
            return [piece(.serverRack, 3...6), piece(desk, 0...1)]
        case .barRoom:
            return isFuture
                ? [piece(.counter, 1...2), piece(.barStool, 2...5), middle(.roundTable, 2...3), seats(.chair, 4...8),
                   piece(.sofa, 0...2), piece(.foodDispenser, 0...1), piece(.holoDisplay, 0...2), piece(.robot, 0...1)]
                : [piece(.counter, 1...2), piece(.barStool, 3...6), middle(.poolTable, 0...1), middle(.smallRoundTable, 2...4),
                   seats(.chair, 4...8), piece(.sofa, 0...2), piece(.vendingMachine, 0...1), piece(.television, 0...1),
                   piece(.piano, 0...1)]
        case .ward:
            return [piece(.hospitalBed, 3...6), piece(.medicineCabinet, 0...1), piece(.sink, 0...1), piece(.chair, 0...3)]
        case .operatingRoom:
            return [middle(.operatingTable), piece(.medicineCabinet, 1...2), piece(.sink)]
        case .examinationRoom:
            return [piece(.hospitalBed), piece(.officeDesk), seats(.officeChair, 1...2), piece(.medicineCabinet, 0...1),
                    piece(.sink, 0...1)]
        case .waitingRoom:
            return [rows(.bench, 2...4), piece(.vendingMachine, 0...1), piece(.pottedPlant, 0...2), piece(.television, 0...1)]
        case .pharmacy:
            return [piece(.medicineCabinet, 3...4), piece(.counter), piece(.refrigerator, 0...1)]
        case .morgue:
            return [middle(.operatingTable, 1...2), piece(.filingCabinet, 0...1), piece(.locker, 1...2), piece(.sink)]
        case .squadRoom:
            return [rows(.officeDesk, 3...8), seats(.officeChair, 3...8), piece(.filingCabinet, 2...3), piece(.whiteboard),
                    piece(.vendingMachine, 0...1)]
        case .evidenceRoom:
            return [piece(.shelf, 3...4), piece(.crate, 1...3), piece(.locker, 0...1)]
        case .securityRoom:
            return [piece(desk, 1...2), seats(chair, 1...2), piece(.locker, 0...1), piece(isFuture ? .holoDisplay : .television)]
        case .loadingBay:
            return [middle(.car, 0...1), piece(.pallet, 2...5), piece(.crate, 1...4)]
        case .storageHall:
            return [rows(.palletRack, 3...8), piece(.pallet, 1...4), piece(.crate, 1...4)]
        case .garage:
            return [middle(.car), piece(.workbench, 0...1), piece(.shelf, 1...2), piece(.locker, 0...1)]
        case .medbay:
            return isFuture
                ? [piece(.medPod, 2...3), middle(.operatingTable, 0...1), piece(.medicineCabinet, 1...2), piece(.console, 0...1),
                   piece(.robot, 0...1)]
                : [piece(.hospitalBed, 2...3), piece(.medicineCabinet, 1...2), piece(.sink)]
        case .engineRoom:
            return isFuture
                ? [middle(.engine, 1...3), piece(.fuelTank, 0...2), piece(.console, 1...2), piece(.energyCell, 0...3)]
                : [middle(.engine, 1...2), piece(.fuelTank, 1...3), piece(.workbench, 0...1), piece(.barrel, 0...2)]
        case .commandCenter:
            return isFuture
                ? [middle(.holoTable), piece(.console, 3...5), seats(.commandChair, 3...6), piece(.holoDisplay, 1...2)]
                : [middle(.conferenceTable), seats(.officeChair, 4...8), piece(.officeDesk, 2...4), piece(.serverRack, 0...2),
                   piece(.whiteboard), piece(.television, 1...2)]
        case .commsRoom:
            return isFuture
                ? [piece(.console, 2...3), seats(.commandChair, 1...2), piece(.serverRack, 0...2)]
                : [piece(.officeDesk, 2...3), seats(.officeChair, 1...2), piece(.serverRack, 1...2)]

        // The future.
        case .bridge:
            return [middle(.commandChair), piece(.console, 4...7), rows(.console, 0...2), piece(.holoDisplay, 1...3)]
        case .crewQuarters:
            return [sleepers(.sleepPod), piece(.locker, 1...2), middle(.smallTable, 0...1), seats(.chair, 0...2)]
        case .captainQuarters:
            return [piece(.carpet), piece(.doubleBed), piece(.console), seats(.commandChair, 1...1), piece(.sofa, 0...1),
                    piece(.locker, 0...1), piece(.holoDisplay, 0...1), piece(.pottedPlant, 0...1)]
        case .reactorChamber:
            return [middle(.reactorCore), piece(.console, 1...3), piece(.fuelTank, 0...2), piece(.energyCell, 0...4)]
        case .cargoHold:
            return [rows(.cargoContainer, 3...8), piece(.crate, 2...5), piece(.energyCell, 0...2), piece(.robot, 0...1)]
        case .airlock:
            return [piece(.locker, 1...2), piece(.bench, 0...1), piece(.console, 0...1)]
        case .hydroponics:
            return [rows(.hydroponicTray, 3...8), piece(.fuelTank, 0...1), piece(.robot, 0...1)]
        case .messHall:
            return [middle(.longTable, 2...3), seats(.bench, 4...8), piece(.foodDispenser, 2...3), piece(.holoDisplay, 0...1)]
        case .cryoChamber:
            return [piece(.cryoPod, max(2, squares / 24)...max(3, squares / 16)), piece(.console), piece(.energyCell, 0...2)]
        case .hangar:
            return [middle(.escapePod, 1...2), piece(.fuelTank, 1...2), piece(.cargoContainer, 1...3), piece(.workbench, 0...1),
                    piece(.turret, 0...1), piece(.robot, 0...2)]
        case .robotBay:
            return [piece(.robot, 2...5), piece(.workbench, 1...2), piece(.energyCell, 1...3)]
        case .trapRoom:
            return isFuture ? [piece(.turret, 1...2)] : []
        default:
            return []
        }
    }
}

extension MapGeneratorFurnitureMaterials {
    /// What a piece of the present day or the future is made of. A piece has one material.
    static func periodTexture(of kind: MapFurnitureKind, isFuture: Bool, wood: MapGeneratorFloorTexture) -> MapGeneratorFloorTexture {
        switch kind {
        case .sofa, .armchair, .commandChair, .bed, .doubleBed: .upholstery
        case .carpet, .roundCarpet, .runner, .furRug: .carpet
        case .officeChair, .barStool, .piano, .serverRack: .rubber
        // Painted metal, on which the wheels and the roof show.
        case .car: .steel
        case .table, .roundTable, .smallTable, .smallRoundTable, .coffeeTable, .conferenceTable, .officeDesk, .longTable, .chair,
             .bench, .bookcase, .dresser, .wardrobe, .cupboard, .counter:
            isFuture ? .hullPanel : wood
        case .shelf, .wallShelf, .locker, .filingCabinet, .palletRack, .workbench, .weaponRack, .engine, .fuelTank, .cage: .steel
        case .refrigerator, .kitchenUnit, .cooker, .washingMachine, .shower, .sink, .toilet, .bathtub, .medicineCabinet, .whiteboard,
             .hospitalBed, .medPod, .sleepPod, .robot, .foodDispenser:
            .plastic
        case .operatingTable, .bunkBed, .vendingMachine: .hullPanel
        case .television, .console, .holoDisplay, .holoTable, .reactorCore, .teleporter, .energyCell: .screen
        case .cryoPod: .glass
        case .cargoContainer, .escapePod: .deckPlate
        case .turret: .ironPlate
        case .pottedPlant, .hydroponicTray, .poolTable: .greenery
        case .crate, .barrel: isFuture ? .deckPlate : .planks
        case .pallet: .lightWood
        case .statue, .pillar: isFuture ? .hullPanel : .concrete
        default: isFuture ? .hullPanel : wood
        }
    }
}
