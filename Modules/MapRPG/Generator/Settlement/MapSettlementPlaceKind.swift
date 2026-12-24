// @copyright André Trettin

import Foundation

/// What an important place of a village or city is. It becomes a room of the map.
enum MapSettlementPlaceKind: String, CaseIterable, Sendable {
    case marketSquare
    // Of the old time.
    case tavern, inn, smithy, temple, mill, generalStore, elderHouse, stables, herbalist, bakery, guardHouse, guildHall
    case townHall, library, keep, harborOffice, bathhouse
    // Of the present day.
    case bar, diner, policeStation, hospital, school, supermarket, church, gasStation, hotel, bank, fireStation
    // Of the future.
    case cantina, securityPost, medCenter, commandCenter, tradeDepot, dockingBay, powerPlant, hydroponicsDome, repairShop
    case dataArchive, capsuleHotel
    // Landmarks: big houses and towers.
    case chapel, manor, villa, fortress, watchtower, wizardTower, warehouse, apartmentBlock, officeTower, researchLab, commsTower
    // Trades, public houses and the places of the outskirts and the harbor.
    case windmill, lighthouse, graveyard, park, tannery, brewery, butcher, carpenter, granary, jail, barracks, monastery
    case theater, arena, thievesDen, fishMarket, shipyard, museum, cafe

    /// A place under the open sky: its room is the ground itself, with no building of its own.
    var isOpen: Bool {
        self == .marketSquare || self == .graveyard || self == .park
    }

    /// Where a place of this kind likes to stand.
    enum Site: Sendable {
        /// Near the middle, by the market.
        case center
        /// On the outskirts.
        case edge
        /// By the water.
        case water
    }

    var site: Site {
        switch self {
        case .smithy, .stables, .gasStation, .powerPlant, .dockingBay, .hydroponicsDome, .repairShop, .guardHouse, .fireStation, .school,
             .fortress, .manor, .villa, .watchtower, .wizardTower, .commsTower, .warehouse, .windmill, .granary, .barracks,
             .monastery, .arena:
            .edge
        case .mill, .harborOffice, .lighthouse, .tannery, .fishMarket, .shipyard:
            .water
        default:
            .center
        }
    }

    /// The lot of the building, in meters along the street and back from it.
    var lot: (width: Double, depth: Double) {
        switch self {
        case .fortress: (48, 42)
        case .manor: (30, 24)
        case .temple: (20, 24)
        case .church: (16, 30)
        case .chapel: (11, 20)
        case .keep, .townHall: (22, 20)
        case .commandCenter, .hospital, .supermarket, .dockingBay, .school, .apartmentBlock: (28, 22)
        case .villa, .guildHall, .library, .hotel, .powerPlant, .hydroponicsDome, .tradeDepot, .researchLab, .officeTower, .warehouse,
             .medCenter, .dataArchive: (20, 18)
        case .inn, .tavern, .stables, .bathhouse: (17, 15)
        case .wizardTower, .commsTower: (13, 13)
        case .watchtower, .lighthouse: (10, 10)
        case .windmill: (14, 14)
        case .monastery: (30, 28)
        case .arena: (36, 32)
        case .theater: (24, 24)
        case .barracks: (26, 18)
        case .shipyard: (24, 22)
        case .museum: (24, 18)
        case .fishMarket: (20, 14)
        case .brewery: (18, 15)
        case .tannery, .carpenter, .jail: (16, 14)
        case .granary: (14, 16)
        case .butcher, .cafe: (13, 11)
        case .thievesDen: (11, 9)
        case .mill: (12, 11)
        default: (14, 12)
        }
    }

    /// The places of a settlement in the order they are taken when there is only room for a few. What a place gets besides
    /// these (a park, a graveyard, a windmill, a lighthouse…) depends on what else it has and is not counted.
    static func list(kind: MapSettlementKind, period: MapPeriod, water: MapSettlementWater) -> [MapSettlementPlaceKind] {
        var list: [MapSettlementPlaceKind] = switch (period, kind) {
        case (.fantasy, .village):
            [.tavern, .temple, .smithy, .manor, .watchtower, .mill, .fortress, .villa, .generalStore, .brewery, .stables, .chapel,
             .tannery, .wizardTower, .carpenter, .inn, .butcher, .granary, .monastery, .elderHouse]
        case (.fantasy, .city):
            [.tavern, .temple, .fortress, .manor, .townHall, .wizardTower, .smithy, .watchtower, .villa, .theater, .inn, .chapel,
             .brewery, .stables, .jail, .guildHall, .tannery, .warehouse, .barracks, .library, .arena, .butcher, .guardHouse,
             .monastery, .carpenter, .generalStore, .keep, .granary, .bathhouse, .herbalist, .bakery, .villa, .watchtower, .tavern]
        case (.modern, .village):
            [.bar, .church, .villa, .supermarket, .gasStation, .policeStation, .cafe, .school, .warehouse, .diner, .townHall,
             .museum, .fireStation, .hotel, .carpenter, .theater]
        case (.modern, .city):
            [.bar, .officeTower, .policeStation, .church, .hospital, .apartmentBlock, .supermarket, .townHall, .cafe, .theater,
             .villa, .school, .museum, .hotel, .fireStation, .bank, .arena, .jail, .warehouse, .officeTower, .diner,
             .apartmentBlock, .library, .gasStation, .brewery, .officeTower, .bar, .barracks, .villa, .cafe]
        case (.future, .village):
            [.cantina, .commsTower, .medCenter, .hydroponicsDome, .securityPost, .tradeDepot, .researchLab, .repairShop, .powerPlant,
             .dockingBay, .capsuleHotel, .villa, .cafe, .barracks]
        case (.future, .city):
            [.cantina, .commandCenter, .commsTower, .securityPost, .medCenter, .apartmentBlock, .dockingBay, .researchLab, .tradeDepot,
             .theater, .powerPlant, .hydroponicsDome, .villa, .arena, .repairShop, .dataArchive, .capsuleHotel, .officeTower,
             .museum, .cantina, .apartmentBlock, .jail, .securityPost, .medCenter, .barracks, .officeTower, .warehouse, .commsTower,
             .cafe, .officeTower]
        }
        // A watermill needs a river, a harbor office water.
        if water != .river { list.removeAll { $0 == .mill } }
        // At the sea the harbor matters early; on a river it comes after the mill.
        if water != .none, period != .future { list.insert(.harborOffice, at: min(water == .coast ? 3 : 7, list.count)) }
        return list
    }

    /// How many important places a settlement of a size has, the market square not counted.
    static func count(kind: MapSettlementKind, size: MapLandscapeSize) -> Int {
        switch (kind, size) {
        case (.village, .small): 3
        case (.village, .medium): 6
        case (.village, .large): 10
        case (.village, .huge): 14
        case (.city, .small): 10
        case (.city, .medium): 15
        case (.city, .large): 21
        case (.city, .huge): 28
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .marketSquare: LocalizedStringResource("Market Square", bundle: .module)
        case .tavern: LocalizedStringResource("Tavern", bundle: .module)
        case .inn: LocalizedStringResource("Inn", bundle: .module)
        case .smithy: LocalizedStringResource("Smithy", bundle: .module)
        case .temple: LocalizedStringResource("Temple", bundle: .module)
        case .mill: LocalizedStringResource("Watermill", bundle: .module)
        case .windmill: LocalizedStringResource("Windmill", bundle: .module)
        case .lighthouse: LocalizedStringResource("Lighthouse", bundle: .module)
        case .graveyard: LocalizedStringResource("Graveyard", bundle: .module)
        case .park: LocalizedStringResource("Park", bundle: .module)
        case .tannery: LocalizedStringResource("Tannery", bundle: .module)
        case .brewery: LocalizedStringResource("Brewery", bundle: .module)
        case .butcher: LocalizedStringResource("Butcher", bundle: .module)
        case .carpenter: LocalizedStringResource("Carpenter", bundle: .module)
        case .granary: LocalizedStringResource("Granary", bundle: .module)
        case .jail: LocalizedStringResource("Jail", bundle: .module)
        case .barracks: LocalizedStringResource("Barracks", bundle: .module)
        case .monastery: LocalizedStringResource("Monastery", bundle: .module)
        case .theater: LocalizedStringResource("Theater", bundle: .module)
        case .arena: LocalizedStringResource("Arena", bundle: .module)
        case .thievesDen: LocalizedStringResource("Thieves' Den", bundle: .module)
        case .fishMarket: LocalizedStringResource("Fish Market", bundle: .module)
        case .shipyard: LocalizedStringResource("Shipyard", bundle: .module)
        case .museum: LocalizedStringResource("Museum", bundle: .module)
        case .cafe: LocalizedStringResource("Café", bundle: .module)
        case .generalStore: LocalizedStringResource("General Store", bundle: .module)
        case .elderHouse: LocalizedStringResource("Elder's House", bundle: .module)
        case .stables: LocalizedStringResource("Stables", bundle: .module)
        case .herbalist: LocalizedStringResource("Herbalist", bundle: .module)
        case .bakery: LocalizedStringResource("Bakery", bundle: .module)
        case .guardHouse: LocalizedStringResource("Guard House", bundle: .module)
        case .guildHall: LocalizedStringResource("Guild Hall", bundle: .module)
        case .townHall: LocalizedStringResource("Town Hall", bundle: .module)
        case .library: LocalizedStringResource("Library", bundle: .module)
        case .keep: LocalizedStringResource("Keep", bundle: .module)
        case .harborOffice: LocalizedStringResource("Harbor Office", bundle: .module)
        case .bathhouse: LocalizedStringResource("Bathhouse", bundle: .module)
        case .bar: LocalizedStringResource("Bar", bundle: .module)
        case .diner: LocalizedStringResource("Diner", bundle: .module)
        case .policeStation: LocalizedStringResource("Police Station", bundle: .module)
        case .hospital: LocalizedStringResource("Hospital", bundle: .module)
        case .school: LocalizedStringResource("School", bundle: .module)
        case .supermarket: LocalizedStringResource("Supermarket", bundle: .module)
        case .church: LocalizedStringResource("Church", bundle: .module)
        case .gasStation: LocalizedStringResource("Gas Station", bundle: .module)
        case .hotel: LocalizedStringResource("Hotel", bundle: .module)
        case .bank: LocalizedStringResource("Bank", bundle: .module)
        case .fireStation: LocalizedStringResource("Fire Station", bundle: .module)
        case .cantina: LocalizedStringResource("Cantina", bundle: .module)
        case .securityPost: LocalizedStringResource("Security Post", bundle: .module)
        case .medCenter: LocalizedStringResource("Med Center", bundle: .module)
        case .commandCenter: LocalizedStringResource("Command Center", bundle: .module)
        case .tradeDepot: LocalizedStringResource("Trade Depot", bundle: .module)
        case .dockingBay: LocalizedStringResource("Docking Bay", bundle: .module)
        case .powerPlant: LocalizedStringResource("Power Plant", bundle: .module)
        case .hydroponicsDome: LocalizedStringResource("Hydroponics Dome", bundle: .module)
        case .repairShop: LocalizedStringResource("Repair Shop", bundle: .module)
        case .dataArchive: LocalizedStringResource("Data Archive", bundle: .module)
        case .capsuleHotel: LocalizedStringResource("Capsule Hotel", bundle: .module)
        case .chapel: LocalizedStringResource("Chapel", bundle: .module)
        case .manor: LocalizedStringResource("Manor", bundle: .module)
        case .villa: LocalizedStringResource("Villa", bundle: .module)
        case .fortress: LocalizedStringResource("Fortress", bundle: .module)
        case .watchtower: LocalizedStringResource("Watchtower", bundle: .module)
        case .wizardTower: LocalizedStringResource("Wizard's Tower", bundle: .module)
        case .warehouse: LocalizedStringResource("Warehouse", bundle: .module)
        case .apartmentBlock: LocalizedStringResource("Apartment Block", bundle: .module)
        case .officeTower: LocalizedStringResource("Office Tower", bundle: .module)
        case .researchLab: LocalizedStringResource("Research Lab", bundle: .module)
        case .commsTower: LocalizedStringResource("Comms Tower", bundle: .module)
        }
    }

    /// The English words of the kind (`generalStore` is "general store"): what the writing model is told.
    var englishName: String {
        if self == .mill { return "watermill" }
        var result = ""
        for character in rawValue {
            if character.isUppercase { result.append(" ") }
            result.append(character.lowercased())
        }
        return result
    }
}
