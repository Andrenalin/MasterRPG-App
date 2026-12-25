// @copyright André Trettin

import Foundation

/// What a piece of furniture is good for: the catalog of the editor is sorted by it.
public enum MapFurnitureCategory: Int, CaseIterable, Identifiable, Sendable {
    case seating, tables, beds, storage, fixtures, work, machines, decor

    public var id: Int { rawValue }

    public var title: LocalizedStringResource {
        switch self {
        case .seating: LocalizedStringResource("Seating", bundle: .module)
        case .tables: LocalizedStringResource("Tables", bundle: .module)
        case .beds: LocalizedStringResource("Beds", bundle: .module)
        case .storage: LocalizedStringResource("Storage", bundle: .module)
        case .fixtures: LocalizedStringResource("Kitchen and Bath", bundle: .module)
        case .work: LocalizedStringResource("Work", bundle: .module)
        case .machines: LocalizedStringResource("Machines", bundle: .module)
        case .decor: LocalizedStringResource("Decoration", bundle: .module)
        }
    }
}

extension MapFurnitureKind {
    /// The kinds a game master can place by hand in a period, in the order of the catalog. The treads of stairs are no piece of
    /// their own.
    public static func catalog(of period: MapPeriod) -> [MapFurnitureKind] {
        allCases.filter { $0 != .step && $0.periods.contains(period) }
    }

    /// The period a map with these pieces is from: the one that pieces of no other period speak for; the old one when nothing
    /// tells.
    static func period(of kinds: some Sequence<MapFurnitureKind>) -> MapPeriod {
        var votes: [MapPeriod: Int] = [:]
        for kind in kinds where !kind.periods.contains(.fantasy) {
            for period in kind.periods { votes[period, default: 0] += 1 }
        }
        let modern = votes[.modern, default: 0]
        let future = votes[.future, default: 0]
        guard modern > 0 || future > 0 else { return .fantasy }
        return future > modern ? .future : .modern
    }

    /// The periods the piece is found in: a chair in all of them, a cauldron only in the old one.
    public var periods: Set<MapPeriod> {
        let old: Set<MapPeriod> = [.fantasy]
        let now: Set<MapPeriod> = [.modern]
        let later: Set<MapPeriod> = [.future]
        let notLater: Set<MapPeriod> = [.fantasy, .modern]
        let notOld: Set<MapPeriod> = [.modern, .future]
        let all: Set<MapPeriod> = [.fantasy, .modern, .future]
        return switch self {
        case .table, .roundTable, .chair, .bench, .bed, .counter, .shelf, .wallShelf, .toilet, .step, .ladder, .doubleBed, .bunkBed,
             .smallTable, .smallRoundTable, .workbench, .crate, .weaponRack, .statue, .pillar, .cage, .longTable, .carpet:
            all
        case .chest, .bookcase, .barrel, .cupboard, .bathtub, .childBed, .cradle, .desk, .stool, .armchair, .wardrobe,
             .dresser, .roundCarpet, .runner, .largeBarrel, .stove, .fireplace, .hammock, .keg:
            notLater
        case .altar, .sarcophagus, .throne, .cauldron, .washstand, .strawSack, .canopyBed, .furRug, .coffer, .largeChest,
             .anvil, .forge, .grindstone, .loom, .spinningWheel, .lectern, .candelabrum, .well, .trough, .hayBale, .armorStand,
             .pillory, .woodpile, .brazier:
            old
        case .sofa, .officeChair, .locker, .vendingMachine, .shower, .sink, .pottedPlant, .serverRack, .officeDesk, .conferenceTable,
             .refrigerator, .kitchenUnit, .hospitalBed, .operatingTable, .coffeeTable, .television, .barStool, .palletRack, .pallet,
             .medicineCabinet, .washingMachine:
            notOld
        case .candle, .lantern:
            notLater
        case .wallTorch:
            old
        case .floorLamp:
            notOld
        case .lightPanel:
            later
        case .filingCabinet, .whiteboard, .cooker, .poolTable, .car, .piano, .deskLamp:
            now
        case .console, .holoTable, .commandChair, .cryoPod, .medPod, .sleepPod, .reactorCore, .fuelTank, .cargoContainer,
             .hydroponicTray, .foodDispenser, .robot, .teleporter, .holoDisplay, .engine, .turret, .energyCell, .escapePod:
            later
        }
    }

    /// What a piece placed by hand is made of.
    func texture(in period: MapPeriod) -> MapGeneratorFloorTexture {
        guard period == .fantasy else {
            return MapGeneratorFurnitureMaterials.periodTexture(of: self, isFuture: period == .future, wood: .lightWood)
        }
        return switch self {
        case .altar, .sarcophagus, .statue, .pillar, .well, .forge, .grindstone: .stoneBlocks
        case .carpet, .roundCarpet, .runner, .furRug, .hammock: .carpet
        case .strawSack, .hayBale: .sand
        case .fireplace: .brick
        case .anvil, .cage, .brazier, .stove, .cauldron: .ironPlate
        case .candelabrum, .candle, .lantern: .copper
        case .wallTorch: .ironPlate
        case .washstand, .toilet, .bathtub: .marble
        default: .planks
        }
    }

    public var category: MapFurnitureCategory {
        switch self {
        case .chair, .bench, .throne, .stool, .armchair, .sofa, .officeChair, .barStool, .commandChair:
            .seating
        case .table, .roundTable, .smallTable, .longTable, .desk, .smallRoundTable, .counter, .coffeeTable, .officeDesk,
             .conferenceTable, .poolTable, .holoTable:
            .tables
        case .bed, .strawSack, .childBed, .doubleBed, .bunkBed, .canopyBed, .hammock, .cradle, .sarcophagus, .hospitalBed, .sleepPod,
             .cryoPod, .medPod:
            .beds
        case .chest, .bookcase, .barrel, .cupboard, .shelf, .wardrobe, .dresser, .wallShelf, .weaponRack, .coffer, .largeChest, .crate,
             .keg, .largeBarrel, .filingCabinet, .locker, .palletRack, .pallet, .medicineCabinet, .cargoContainer:
            .storage
        case .fireplace, .stove, .cauldron, .washstand, .toilet, .bathtub, .refrigerator, .kitchenUnit, .cooker, .washingMachine,
             .shower, .sink, .foodDispenser:
            .fixtures
        case .workbench, .anvil, .forge, .grindstone, .loom, .spinningWheel, .lectern, .trough, .whiteboard, .operatingTable,
             .hydroponicTray, .well:
            .work
        case .vendingMachine, .car, .serverRack, .television, .console, .reactorCore, .fuelTank, .robot, .teleporter, .holoDisplay,
             .engine, .turret, .energyCell, .escapePod:
            .machines
        case .altar, .carpet, .step, .roundCarpet, .runner, .furRug, .ladder, .candelabrum, .statue, .pillar, .hayBale, .armorStand,
             .cage, .pillory, .woodpile, .brazier, .piano, .pottedPlant, .candle, .wallTorch, .lantern, .floorLamp, .deskLamp,
             .lightPanel:
            .decor
        }
    }
}
