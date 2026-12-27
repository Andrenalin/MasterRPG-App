// @copyright André Trettin

import Foundation

/// What is written about one place of a map: its name, who runs it and what it offers.
struct MapPlaceWords: Equatable, Sendable {
    var name: String
    var host: String
    var people: String
    var text: String

    /// The text of the room's entry: what it is, who runs it, what it offers.
    func content(kind: String) -> String {
        var lines = [kind]
        if !host.isEmpty {
            let who = people.isEmpty ? host : "\(host), \(people)"
            lines.append(MapGeneratorLanguage.text("Run by: \(who)"))
        }
        if !text.isEmpty { lines.append(text) }
        return lines.joined(separator: "\n\n")
    }
}

/// The words of a village or city when no model writes them, in the generator's language. Seeded, and no name is used twice.
struct MapSettlementTexts {
    private var random: MapGeneratorRandom
    private let period: MapPeriod
    private var used: Set<String> = []

    init(period: MapPeriod, seed: UInt64) {
        self.period = period
        random = MapGeneratorRandom(seed: seed ^ 0x7E57_0FAB_C0DE)
    }

    /// The name of a village, town or city.
    mutating func settlementName() -> String {
        let pool: [LocalizedStringResource] = switch period {
        case .fantasy:
            [
                LocalizedStringResource("Oakford", bundle: .module), LocalizedStringResource("Ravenbrook", bundle: .module),
                LocalizedStringResource("Stonebridge", bundle: .module), LocalizedStringResource("Millhaven", bundle: .module),
                LocalizedStringResource("Ashby", bundle: .module), LocalizedStringResource("Foxhollow", bundle: .module),
                LocalizedStringResource("Elmstead", bundle: .module), LocalizedStringResource("Wolfsgate", bundle: .module),
                LocalizedStringResource("Greenmarsh", bundle: .module), LocalizedStringResource("Highwater", bundle: .module)
            ]
        case .modern:
            [
                LocalizedStringResource("Fairview", bundle: .module), LocalizedStringResource("Riverside", bundle: .module),
                LocalizedStringResource("Cedar Falls", bundle: .module), LocalizedStringResource("Lakewood", bundle: .module),
                LocalizedStringResource("Brookfield", bundle: .module), LocalizedStringResource("Harbor Point", bundle: .module),
                LocalizedStringResource("Maple Ridge", bundle: .module), LocalizedStringResource("Silver Creek", bundle: .module)
            ]
        case .future:
            [
                LocalizedStringResource("New Horizon", bundle: .module), LocalizedStringResource("Outpost Kepler", bundle: .module),
                LocalizedStringResource("Ceres Landing", bundle: .module), LocalizedStringResource("Nova Reach", bundle: .module),
                LocalizedStringResource("Titan Gate", bundle: .module), LocalizedStringResource("Vega Colony", bundle: .module),
                LocalizedStringResource("Redrock Station", bundle: .module), LocalizedStringResource("Aurora Basin", bundle: .module)
            ]
        }
        return unused(pool)
    }

    /// Name, host and description of one important place.
    mutating func words(for kind: MapSettlementPlaceKind) -> MapPlaceWords {
        guard kind != .marketSquare else {
            return MapPlaceWords(
                name: MapGeneratorLanguage.string(kind.title), host: "", people: "",
                text: MapGeneratorLanguage.string(Self.offer(of: kind))
            )
        }
        let name = unused(Self.names(of: kind))
        // Nobody runs a park, but there are stories about it.
        guard kind != .park else {
            let text = [MapGeneratorLanguage.string(Self.offer(of: kind)), rumor()].joined(separator: " ")
            return MapPlaceWords(name: name, host: "", people: "", text: text)
        }
        let text = [MapGeneratorLanguage.string(Self.offer(of: kind)), rumor()].joined(separator: " ")
        return MapPlaceWords(name: name, host: hostName(), people: people(), text: text)
    }

    /// Name, leader and description of a village or town of a landscape.
    mutating func words(forSettlement isTown: Bool) -> MapPlaceWords {
        let name = settlementName()
        let offers: [LocalizedStringResource] = isTown
            ? [
                LocalizedStringResource("A walled market town where the roads of the land meet.", bundle: .module),
                LocalizedStringResource("A busy town with a market, several inns and a toll gate.", bundle: .module)
            ]
            : [
                LocalizedStringResource("A quiet farming village with a well and a few stubborn families.", bundle: .module),
                LocalizedStringResource("A small village of woodcutters and herders.", bundle: .module),
                LocalizedStringResource("A village that lives from what travelers leave behind.", bundle: .module)
            ]
        let offer = MapGeneratorLanguage.string(random.pick(offers) ?? offers[0])
        return MapPlaceWords(name: name, host: hostName(), people: people(), text: "\(offer) \(rumor())")
    }

    /// Name and description of a landmark of a landscape. Nobody in particular runs it.
    mutating func words(for landmark: MapLandmarkKind) -> MapPlaceWords {
        let name = unused(Self.names(of: landmark))
        let text = [MapGeneratorLanguage.string(Self.offer(of: landmark)), rumor()].joined(separator: " ")
        return MapPlaceWords(name: name, host: "", people: "", text: text)
    }

    private static func names(of landmark: MapLandmarkKind) -> [LocalizedStringResource] {
        switch landmark {
        case .ruins:
            [
                LocalizedStringResource("Ruins of Valmora", bundle: .module), LocalizedStringResource("The Broken Keep", bundle: .module),
                LocalizedStringResource("Old Harrowgate", bundle: .module)
            ]
        case .watchtower:
            [
                LocalizedStringResource("Raven Watch", bundle: .module), LocalizedStringResource("The Lone Tower", bundle: .module),
                LocalizedStringResource("Beacon Point", bundle: .module)
            ]
        case .castle:
            [
                LocalizedStringResource("Castle Grimwald", bundle: .module), LocalizedStringResource("Falconcrest", bundle: .module),
                LocalizedStringResource("Ironhold", bundle: .module)
            ]
        case .temple:
            [
                LocalizedStringResource("Temple of the Dawn", bundle: .module), LocalizedStringResource("The Silent Abbey", bundle: .module),
                LocalizedStringResource("Shrine of the Seven", bundle: .module)
            ]
        case .lair:
            [
                LocalizedStringResource("The Blood Caves", bundle: .module), LocalizedStringResource("Wyrm's Hollow", bundle: .module),
                LocalizedStringResource("The Gnawing Den", bundle: .module)
            ]
        case .stoneCircle:
            [
                LocalizedStringResource("The Standing Stones", bundle: .module), LocalizedStringResource("Moon Ring", bundle: .module),
                LocalizedStringResource("The Giants' Dance", bundle: .module)
            ]
        case .pyramid:
            [
                LocalizedStringResource("Tomb of the Sun King", bundle: .module), LocalizedStringResource("The Golden Pyramid", bundle: .module),
                LocalizedStringResource("Nekhara", bundle: .module)
            ]
        case .jungleTemple:
            [
                LocalizedStringResource("Temple of the Serpent", bundle: .module), LocalizedStringResource("The Green Stair", bundle: .module),
                LocalizedStringResource("Tikal'Zun", bundle: .module)
            ]
        }
    }

    private static func offer(of landmark: MapLandmarkKind) -> LocalizedStringResource {
        switch landmark {
        case .ruins: LocalizedStringResource("Broken walls of a place that nobody remembers, with cellars still unopened.", bundle: .module)
        case .watchtower: LocalizedStringResource("A tower that looks far over the land; its fire warns of danger.", bundle: .module)
        case .castle: LocalizedStringResource("A fortress that holds the land around it and takes toll from those who pass.", bundle: .module)
        case .temple: LocalizedStringResource("A house of prayer that shelters pilgrims and keeps old writings.", bundle: .module)
        case .lair: LocalizedStringResource("Something dangerous lives here, and bones lie at the entrance.", bundle: .module)
        case .stoneCircle: LocalizedStringResource("Weathered stones in a ring, older than any kingdom.", bundle: .module)
        case .pyramid: LocalizedStringResource("The tomb of a forgotten ruler, guarded by traps.", bundle: .module)
        case .jungleTemple: LocalizedStringResource("Stone steps overgrown with vines lead up to a sealed shrine.", bundle: .module)
        }
    }

    /// A name of the pool no other place has; when all are taken, one of them again.
    private mutating func unused(_ pool: [LocalizedStringResource]) -> String {
        let all = pool.map(MapGeneratorLanguage.string)
        let free = all.filter { !used.contains($0) }
        let name = random.pick(free.isEmpty ? all : free) ?? ""
        used.insert(name)
        return name
    }

    private mutating func hostName() -> String {
        let first: [String]
        let last: [String]
        switch period {
        case .fantasy:
            first = ["Grim", "Elda", "Bram", "Mira", "Torin", "Hilda", "Osric", "Wenna", "Dagna", "Perrin", "Lyra", "Garrick"]
            last = ["Stonethrower", "Barleycorn", "Ironhand", "Thistledown", "Oakenshield", "Fairweather", "Copperkettle", "Ashford"]
        case .modern:
            first = ["Sam", "Rosa", "Marcus", "Nina", "David", "Aylin", "Jonas", "Priya", "Frank", "Elena", "Tom", "Mei"]
            last = ["Keller", "Ortiz", "Novak", "Brandt", "Okafor", "Lindgren", "Moreau", "Tanaka", "Reyes", "Hartmann"]
        case .future:
            first = ["Jax", "Nyla", "Orin", "Vesna", "Kael", "Sora", "Idris", "Zeph", "Mara", "Tek", "Lio", "Ansel"]
            last = ["Voss", "Arden", "Kade", "Ishikawa", "Sol", "Draven", "Quill", "Okonjo", "Vantar", "Reeve"]
        }
        for _ in 0..<8 {
            let name = "\(random.pick(first) ?? first[0]) \(random.pick(last) ?? last[0])"
            if used.insert(name).inserted { return name }
        }
        return first[0]
    }

    private mutating func people() -> String {
        let pool: [LocalizedStringResource] = switch period {
        case .fantasy:
            [
                LocalizedStringResource("a human", bundle: .module), LocalizedStringResource("a dwarf", bundle: .module),
                LocalizedStringResource("an elf", bundle: .module), LocalizedStringResource("a halfling", bundle: .module),
                LocalizedStringResource("a gnome", bundle: .module), LocalizedStringResource("a half-orc", bundle: .module)
            ]
        case .modern:
            [
                LocalizedStringResource("a former soldier", bundle: .module), LocalizedStringResource("born and raised here", bundle: .module),
                LocalizedStringResource("a newcomer from the city", bundle: .module), LocalizedStringResource("a retired teacher", bundle: .module),
                LocalizedStringResource("an ex-athlete", bundle: .module)
            ]
        case .future:
            [
                LocalizedStringResource("a human", bundle: .module), LocalizedStringResource("an android", bundle: .module),
                LocalizedStringResource("a cyborg", bundle: .module), LocalizedStringResource("a colonist of the second generation", bundle: .module),
                LocalizedStringResource("a trader from another world", bundle: .module)
            ]
        }
        return MapGeneratorLanguage.string(random.pick(pool) ?? pool[0])
    }

    private mutating func rumor() -> String {
        let pool: [LocalizedStringResource] = switch period {
        case .fantasy:
            [
                LocalizedStringResource("People whisper about lights in the old woods.", bundle: .module),
                LocalizedStringResource("A stranger paid here in coins nobody knows.", bundle: .module),
                LocalizedStringResource("Someone has not come back from the north road.", bundle: .module),
                LocalizedStringResource("There is said to be a door in the cellar that stays locked.", bundle: .module)
            ]
        case .modern:
            [
                LocalizedStringResource("Neighbors complain about deliveries in the middle of the night.", bundle: .module),
                LocalizedStringResource("A regular has been missing since last week.", bundle: .module),
                LocalizedStringResource("Someone is buying up the houses on this street.", bundle: .module),
                LocalizedStringResource("The cameras here stop working at odd hours.", bundle: .module)
            ]
        case .future:
            [
                LocalizedStringResource("The logs of this place have gaps nobody can explain.", bundle: .module),
                LocalizedStringResource("A sealed shipment arrived without a sender.", bundle: .module),
                LocalizedStringResource("The station AI avoids questions about last month.", bundle: .module),
                LocalizedStringResource("Strangers have been asking for a certain access code.", bundle: .module)
            ]
        }
        return MapGeneratorLanguage.string(random.pick(pool) ?? pool[0])
    }

    private static func names(of kind: MapSettlementPlaceKind) -> [LocalizedStringResource] {
        switch kind {
        case .marketSquare:
            [LocalizedStringResource("Market Square", bundle: .module)]
        case .tavern:
            [
                LocalizedStringResource("The Lucky Devil", bundle: .module), LocalizedStringResource("The Drunken Goat", bundle: .module),
                LocalizedStringResource("The Crooked Lantern", bundle: .module), LocalizedStringResource("The Laughing Boar", bundle: .module)
            ]
        case .inn:
            [
                LocalizedStringResource("The Traveler's Rest", bundle: .module), LocalizedStringResource("The Sleeping Giant", bundle: .module),
                LocalizedStringResource("The Silver Stag", bundle: .module)
            ]
        case .smithy:
            [LocalizedStringResource("The Glowing Anvil", bundle: .module), LocalizedStringResource("Hammer and Tongs", bundle: .module)]
        case .temple:
            [
                LocalizedStringResource("Shrine of the Morning Light", bundle: .module), LocalizedStringResource("House of the Quiet Mother", bundle: .module)
            ]
        case .mill:
            [LocalizedStringResource("The Old Mill", bundle: .module)]
        case .generalStore:
            [LocalizedStringResource("Odds and Ends", bundle: .module), LocalizedStringResource("The Full Sack", bundle: .module)]
        case .elderHouse:
            [LocalizedStringResource("The Elder's House", bundle: .module)]
        case .stables:
            [LocalizedStringResource("The Patient Mule", bundle: .module)]
        case .herbalist:
            [LocalizedStringResource("Root and Remedy", bundle: .module)]
        case .bakery:
            [LocalizedStringResource("The Warm Loaf", bundle: .module)]
        case .guardHouse:
            [LocalizedStringResource("The Watch House", bundle: .module), LocalizedStringResource("The Gate Watch", bundle: .module)]
        case .guildHall:
            [LocalizedStringResource("Hall of the Merchants' Guild", bundle: .module)]
        case .townHall:
            [LocalizedStringResource("The Council House", bundle: .module)]
        case .library:
            [LocalizedStringResource("The Hall of Records", bundle: .module)]
        case .keep:
            [LocalizedStringResource("The Old Keep", bundle: .module)]
        case .harborOffice:
            [LocalizedStringResource("The Harbor Master's House", bundle: .module)]
        case .bathhouse:
            [LocalizedStringResource("The Steaming Kettle", bundle: .module)]
        case .bar:
            [
                LocalizedStringResource("The Last Round", bundle: .module), LocalizedStringResource("The Blue Neon", bundle: .module),
                LocalizedStringResource("Corner Seven", bundle: .module)
            ]
        case .diner:
            [LocalizedStringResource("Rosie's Diner", bundle: .module), LocalizedStringResource("The Night Owl", bundle: .module)]
        case .policeStation:
            [LocalizedStringResource("First Precinct", bundle: .module), LocalizedStringResource("Harbor Precinct", bundle: .module)]
        case .hospital:
            [LocalizedStringResource("Saint Anne's Hospital", bundle: .module), LocalizedStringResource("City General", bundle: .module)]
        case .school:
            [LocalizedStringResource("Hillside School", bundle: .module), LocalizedStringResource("Lincoln High", bundle: .module)]
        case .supermarket:
            [LocalizedStringResource("FreshWay Market", bundle: .module), LocalizedStringResource("Save-a-Lot Corner", bundle: .module)]
        case .church:
            [LocalizedStringResource("Saint Michael's Church", bundle: .module)]
        case .gasStation:
            [LocalizedStringResource("Highway Stop", bundle: .module)]
        case .hotel:
            [LocalizedStringResource("Hotel Astoria", bundle: .module), LocalizedStringResource("The Grand Plaza", bundle: .module)]
        case .bank:
            [LocalizedStringResource("Union Savings Bank", bundle: .module), LocalizedStringResource("Northern Trust", bundle: .module)]
        case .fireStation:
            [LocalizedStringResource("Engine Company 9", bundle: .module)]
        case .cantina:
            [
                LocalizedStringResource("The Burnt Nebula", bundle: .module), LocalizedStringResource("Zero-G", bundle: .module),
                LocalizedStringResource("The Drifting Comet", bundle: .module)
            ]
        case .securityPost:
            [LocalizedStringResource("Security Post Alpha", bundle: .module), LocalizedStringResource("Security Post Delta", bundle: .module)]
        case .medCenter:
            [LocalizedStringResource("MedCore Clinic", bundle: .module), LocalizedStringResource("Lifeline Station", bundle: .module)]
        case .commandCenter:
            [LocalizedStringResource("Colony Control", bundle: .module)]
        case .tradeDepot:
            [LocalizedStringResource("The Exchange", bundle: .module), LocalizedStringResource("Deep Range Supply", bundle: .module)]
        case .dockingBay:
            [LocalizedStringResource("Bay Four", bundle: .module), LocalizedStringResource("Bay Nine", bundle: .module)]
        case .powerPlant:
            [LocalizedStringResource("Fusion Plant Helios", bundle: .module), LocalizedStringResource("Grid Station Two", bundle: .module)]
        case .hydroponicsDome:
            [LocalizedStringResource("The Green Dome", bundle: .module), LocalizedStringResource("Eden Ring", bundle: .module)]
        case .repairShop:
            [LocalizedStringResource("Patch and Weld", bundle: .module), LocalizedStringResource("Sparks Workshop", bundle: .module)]
        case .dataArchive:
            [LocalizedStringResource("The Memory Vault", bundle: .module)]
        case .capsuleHotel:
            [LocalizedStringResource("Sleep Stack 12", bundle: .module), LocalizedStringResource("The Hive", bundle: .module)]
        case .chapel:
            [LocalizedStringResource("Chapel of the Wayfarer", bundle: .module)]
        case .manor:
            [LocalizedStringResource("Blackwood Manor", bundle: .module)]
        case .villa:
            [LocalizedStringResource("Villa Rosewood", bundle: .module), LocalizedStringResource("The Amber House", bundle: .module)]
        case .fortress:
            [LocalizedStringResource("Ironhold", bundle: .module)]
        case .watchtower:
            [LocalizedStringResource("The Crow's Watch", bundle: .module), LocalizedStringResource("The Beacon Tower", bundle: .module)]
        case .wizardTower:
            [LocalizedStringResource("The Star Spire", bundle: .module)]
        case .warehouse:
            [LocalizedStringResource("The Salt Store", bundle: .module), LocalizedStringResource("Dockside Storage", bundle: .module)]
        case .apartmentBlock:
            [LocalizedStringResource("Linden Court", bundle: .module), LocalizedStringResource("Block 14", bundle: .module)]
        case .officeTower:
            [
                LocalizedStringResource("Meridian Tower", bundle: .module), LocalizedStringResource("Apex Building", bundle: .module),
                LocalizedStringResource("Northgate Center", bundle: .module)
            ]
        case .researchLab:
            [LocalizedStringResource("Helix Laboratory", bundle: .module)]
        case .commsTower:
            [LocalizedStringResource("Relay One", bundle: .module), LocalizedStringResource("The Long Ear", bundle: .module)]
        case .windmill:
            [LocalizedStringResource("The Turning Sails", bundle: .module), LocalizedStringResource("Old Grindwheel", bundle: .module)]
        case .lighthouse:
            [LocalizedStringResource("Stormwatch Light", bundle: .module), LocalizedStringResource("The Gull's Eye", bundle: .module)]
        case .graveyard:
            [LocalizedStringResource("Garden of Rest", bundle: .module), LocalizedStringResource("Yew Hill", bundle: .module)]
        case .park:
            [LocalizedStringResource("Willow Garden", bundle: .module), LocalizedStringResource("Founders' Green", bundle: .module)]
        case .tannery:
            [LocalizedStringResource("The Brown Vat", bundle: .module)]
        case .brewery:
            [LocalizedStringResource("The Golden Barrel", bundle: .module), LocalizedStringResource("Copper Kettle Brewery", bundle: .module)]
        case .butcher:
            [LocalizedStringResource("The Fat Sow", bundle: .module)]
        case .carpenter:
            [LocalizedStringResource("Sawdust and Sons", bundle: .module)]
        case .granary:
            [LocalizedStringResource("The Tithe Barn", bundle: .module)]
        case .jail:
            [LocalizedStringResource("The Iron Cellar", bundle: .module)]
        case .barracks:
            [LocalizedStringResource("Shield Barracks", bundle: .module)]
        case .monastery:
            [LocalizedStringResource("Abbey of the Silent Bell", bundle: .module)]
        case .theater:
            [LocalizedStringResource("The Painted Curtain", bundle: .module), LocalizedStringResource("The Round Stage", bundle: .module)]
        case .arena:
            [LocalizedStringResource("The Grand Ring", bundle: .module)]
        case .thievesDen:
            [LocalizedStringResource("The Rat Hole", bundle: .module), LocalizedStringResource("The Back Room", bundle: .module)]
        case .fishMarket:
            [LocalizedStringResource("The Silver Net", bundle: .module)]
        case .shipyard:
            [LocalizedStringResource("Tarred Keel Yard", bundle: .module)]
        case .museum:
            [LocalizedStringResource("The Founders' Museum", bundle: .module)]
        case .cafe:
            [LocalizedStringResource("The Morning Cup", bundle: .module), LocalizedStringResource("Little Fern", bundle: .module)]
        }
    }

    private static func offer(of kind: MapSettlementPlaceKind) -> LocalizedStringResource {
        switch kind {
        case .marketSquare: LocalizedStringResource("Stalls, a well and the news of the day.", bundle: .module)
        case .tavern: LocalizedStringResource("Good dark beer, a hearty stew and a table by the fire.", bundle: .module)
        case .inn: LocalizedStringResource("Clean beds, a hot supper and a stable for the horses.", bundle: .module)
        case .smithy: LocalizedStringResource("Horseshoes, tools and now and then a fine blade.", bundle: .module)
        case .temple: LocalizedStringResource("Blessings, healing for a donation and a place to rest.", bundle: .module)
        case .mill: LocalizedStringResource("Flour for the whole area and sacks stacked to the roof.", bundle: .module)
        case .generalStore: LocalizedStringResource("Rope, lamp oil, salt and almost anything else.", bundle: .module)
        case .elderHouse: LocalizedStringResource("Disputes are settled and old stories told here.", bundle: .module)
        case .stables: LocalizedStringResource("Mounts to hire and fodder for sale.", bundle: .module)
        case .herbalist: LocalizedStringResource("Salves, teas and remedies for most ills.", bundle: .module)
        case .bakery: LocalizedStringResource("Fresh bread at dawn and honey cakes on rest days.", bundle: .module)
        case .guardHouse: LocalizedStringResource("The watch keeps order and posts its bounties here.", bundle: .module)
        case .guildHall: LocalizedStringResource("Contracts, permits and the weights every trader must use.", bundle: .module)
        case .townHall: LocalizedStringResource("Petitions are heard and the records of the town are kept.", bundle: .module)
        case .library: LocalizedStringResource("Maps, chronicles and a scribe who copies for coin.", bundle: .module)
        case .keep: LocalizedStringResource("The lord's seat, with thick walls and a cold hall.", bundle: .module)
        case .harborOffice: LocalizedStringResource("Berths, tolls and word of every ship.", bundle: .module)
        case .bathhouse: LocalizedStringResource("Hot water, fresh towels and loose tongues.", bundle: .module)
        case .bar: LocalizedStringResource("Cold drinks, a pool table and music until late.", bundle: .module)
        case .diner: LocalizedStringResource("Coffee at any hour and pie worth the drive.", bundle: .module)
        case .policeStation: LocalizedStringResource("A front desk, two cells and too many open cases.", bundle: .module)
        case .hospital: LocalizedStringResource("An emergency room that never closes.", bundle: .module)
        case .school: LocalizedStringResource("Classrooms, a gym and a caretaker who sees everything.", bundle: .module)
        case .supermarket: LocalizedStringResource("Everything from batteries to frozen food.", bundle: .module)
        case .church: LocalizedStringResource("Services, a parish hall and old records in the vestry.", bundle: .module)
        case .gasStation: LocalizedStringResource("Fuel, snacks and a clerk who remembers faces.", bundle: .module)
        case .hotel: LocalizedStringResource("Rooms by the night and a bar in the lobby.", bundle: .module)
        case .bank: LocalizedStringResource("Accounts, safe deposit boxes and a strong vault.", bundle: .module)
        case .fireStation: LocalizedStringResource("Two engines and a crew on call day and night.", bundle: .module)
        case .cantina: LocalizedStringResource("Strong drinks from six worlds and no questions asked.", bundle: .module)
        case .securityPost: LocalizedStringResource("Armed guards, camera feeds and a holding cell.", bundle: .module)
        case .medCenter: LocalizedStringResource("Treatment pods, implants and stims on prescription.", bundle: .module)
        case .commandCenter: LocalizedStringResource("The settlement is run from here, with every sensor on screen.", bundle: .module)
        case .tradeDepot: LocalizedStringResource("Ore, spare parts and rations for credits or barter.", bundle: .module)
        case .dockingBay: LocalizedStringResource("Shuttles land here and cargo changes hands.", bundle: .module)
        case .powerPlant: LocalizedStringResource("A humming reactor that keeps the lights and air on.", bundle: .module)
        case .hydroponicsDome: LocalizedStringResource("Fresh greens under lamps, guarded more closely than money.", bundle: .module)
        case .repairShop: LocalizedStringResource("Anything from a suit seal to a drive core gets fixed.", bundle: .module)
        case .dataArchive: LocalizedStringResource("Records, star charts and locked files.", bundle: .module)
        case .capsuleHotel: LocalizedStringResource("A bunk, a locker and a shower by the minute.", bundle: .module)
        case .chapel: LocalizedStringResource("A quiet place for travelers, with a bell that warns of danger.", bundle: .module)
        case .manor: LocalizedStringResource("The seat of the local family, with more windows than money.", bundle: .module)
        case .villa: LocalizedStringResource("A wealthy household that receives few visitors.", bundle: .module)
        case .fortress: LocalizedStringResource("Walls, towers and a garrison that guards the land around.", bundle: .module)
        case .watchtower: LocalizedStringResource("A lookout who sees trouble long before it arrives.", bundle: .module)
        case .wizardTower: LocalizedStringResource("Spells, strange instruments and a door that opens when it pleases.", bundle: .module)
        case .warehouse: LocalizedStringResource("Goods from everywhere, and some that are not on any list.", bundle: .module)
        case .apartmentBlock: LocalizedStringResource("Dozens of flats and neighbors who hear everything.", bundle: .module)
        case .officeTower: LocalizedStringResource("Many floors of companies and a guard at the desk.", bundle: .module)
        case .researchLab: LocalizedStringResource("Experiments behind sealed doors and strict access rules.", bundle: .module)
        case .commsTower: LocalizedStringResource("Every message in and out passes through here.", bundle: .module)
        case .windmill: LocalizedStringResource("Grain is ground whenever the wind allows, and the miller sees far.", bundle: .module)
        case .lighthouse: LocalizedStringResource("A lamp that guides ships past the rocks, kept by someone who sees every sail.", bundle: .module)
        case .graveyard: LocalizedStringResource("Old stones, fresh flowers and a keeper who hears things at night.", bundle: .module)
        case .park: LocalizedStringResource("Old trees, winding paths and a pond where people meet.", bundle: .module)
        case .tannery: LocalizedStringResource("Hides, leather and belts, at a price the nose pays too.", bundle: .module)
        case .brewery: LocalizedStringResource("Ale by the barrel for every table around.", bundle: .module)
        case .butcher: LocalizedStringResource("Fresh cuts, smoked sausage and gossip over the counter.", bundle: .module)
        case .carpenter: LocalizedStringResource("Carts, doors and coffins, made to measure.", bundle: .module)
        case .granary: LocalizedStringResource("The winter's grain, counted twice and guarded closely.", bundle: .module)
        case .jail: LocalizedStringResource("Cold cells, a bored jailer and a few prisoners with stories.", bundle: .module)
        case .barracks: LocalizedStringResource("Soldiers drill in the yard and hire out when the pay is late.", bundle: .module)
        case .monastery: LocalizedStringResource("Quiet cloisters, healing herbs and books few may read.", bundle: .module)
        case .theater: LocalizedStringResource("Plays, songs and performers who travel far and hear much.", bundle: .module)
        case .arena: LocalizedStringResource("Contests before a roaring crowd, with bets taken at the gate.", bundle: .module)
        case .thievesDen: LocalizedStringResource("Stolen goods change hands here, if the right words are said.", bundle: .module)
        case .fishMarket: LocalizedStringResource("The morning's catch, loud haggling and news from the sea.", bundle: .module)
        case .shipyard: LocalizedStringResource("Hulls are built and patched, and crews are looking for work.", bundle: .module)
        case .museum: LocalizedStringResource("Old finds in glass cases, and a few that are not on display.", bundle: .module)
        case .cafe: LocalizedStringResource("Coffee, cake and a corner table where deals are made.", bundle: .module)
        }
    }
}
