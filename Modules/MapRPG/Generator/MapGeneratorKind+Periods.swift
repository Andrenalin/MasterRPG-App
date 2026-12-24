// @copyright André Trettin

import Foundation

// The rooms of the present day and the future, and how the rooms that exist in every period are called in them.

extension MapGeneratorKind {
    private static let modernKinds: Set<MapGeneratorKind> = [
        .openOffice, .meetingRoom, .executiveOffice, .reception, .breakRoom, .serverRoom, .barRoom, .ward, .operatingRoom,
        .examinationRoom, .waitingRoom, .pharmacy, .morgue, .squadRoom, .evidenceRoom, .securityRoom, .loadingBay, .storageHall,
        .garage, .laundry, .medbay, .engineRoom, .commandCenter, .commsRoom
    ]

    private static let futureKinds: Set<MapGeneratorKind> = [
        .bridge, .crewQuarters, .captainQuarters, .medbay, .engineRoom, .reactorChamber, .cargoHold, .airlock, .hydroponics,
        .messHall, .cryoChamber, .commandCenter, .hangar, .commsRoom, .robotBay, .barRoom, .serverRoom, .securityRoom,
        .meetingRoom, .executiveOffice
    ]

    /// The rooms of the old time that there still are today.
    private static let oldKindsToday: Set<MapGeneratorKind> = [
        .hall, .staircase, .stairsUp, .stairsDown, .kitchen, .pantry, .cellar, .storeroom, .guestRoom, .bedroom, .masterBedroom,
        .livingRoom, .diningRoom, .study, .washroom, .workshop, .backRoom, .laboratory, .armory, .prisonCell, .interrogationRoom,
        .barracks, .chamber, .entryStairs, .terrace
    ]

    /// The rooms of the old time that there will still be.
    private static let oldKindsLater: Set<MapGeneratorKind> = [
        .hall, .staircase, .stairsUp, .stairsDown, .kitchen, .storeroom, .livingRoom, .washroom, .workshop, .backRoom, .laboratory,
        .armory, .prisonCell, .interrogationRoom, .barracks, .chamber, .entryStairs, .terrace, .entranceTunnel, .caveOpening,
        .caveMouth, .cavern, .grotto, .gallery, .greatCavern, .oreChamber, .mineShaft, .toolStore
    ]

    /// Whether places of the period have rooms of this kind.
    func exists(in period: MapPeriod) -> Bool {
        switch period {
        case .fantasy: !Self.modernKinds.contains(self) && !Self.futureKinds.contains(self)
        case .modern: Self.modernKinds.contains(self) || Self.oldKindsToday.contains(self)
        case .future: Self.futureKinds.contains(self) || Self.oldKindsLater.contains(self)
        }
    }

    /// The profile with the name and the sentence the room has in the period: a washroom today is a bathroom.
    func profile(in period: MapPeriod) -> MapGeneratorKindProfile {
        var result = profile
        guard period != .fantasy, let words = words(in: period) else { return result }
        result.name = words.name
        result.blurb = words.blurb
        return result
    }

    private func words(in period: MapPeriod) -> (name: LocalizedStringResource, blurb: LocalizedStringResource)? {
        let isFuture = period == .future
        return switch self {
        case .kitchen:
            isFuture
                ? (LocalizedStringResource("Galley", bundle: .module), LocalizedStringResource("A compact galley with sealed cupboards and a heating unit.", bundle: .module))
                : (LocalizedStringResource("Kitchen", bundle: .module), LocalizedStringResource("A cooker, a sink and cupboards full of dishes.", bundle: .module))
        case .pantry:
            (LocalizedStringResource("Pantry", bundle: .module), LocalizedStringResource("Shelves of tins, jars and packets.", bundle: .module))
        case .cellar:
            (LocalizedStringResource("Cellar", bundle: .module), LocalizedStringResource("Pipes run along the low ceiling over stacked boxes.", bundle: .module))
        case .storeroom:
            isFuture
                ? (LocalizedStringResource("Storeroom", bundle: .module), LocalizedStringResource("Sealed containers are strapped down in rows.", bundle: .module))
                : (LocalizedStringResource("Storeroom", bundle: .module), LocalizedStringResource("Shelves and cardboard boxes reach to the ceiling.", bundle: .module))
        case .washroom:
            isFuture
                ? (LocalizedStringResource("Hygiene Cell", bundle: .module), LocalizedStringResource("A sealed cell with a shower stall and a steel basin.", bundle: .module))
                : (LocalizedStringResource("Bathroom", bundle: .module), LocalizedStringResource("Tiled walls, a sink and a shower.", bundle: .module))
        case .bedroom:
            (LocalizedStringResource("Bedroom", bundle: .module), LocalizedStringResource("A bed, a wardrobe and clothes over a chair.", bundle: .module))
        case .masterBedroom:
            (LocalizedStringResource("Master Bedroom", bundle: .module), LocalizedStringResource("A wide bed faces a television and a long wardrobe.", bundle: .module))
        case .guestRoom:
            (LocalizedStringResource("Guest Room", bundle: .module), LocalizedStringResource("A spare bed and a few boxes that found no other place.", bundle: .module))
        case .livingRoom:
            isFuture
                ? (LocalizedStringResource("Lounge", bundle: .module), LocalizedStringResource("Soft seats face a large wall display.", bundle: .module))
                : (LocalizedStringResource("Living Room", bundle: .module), LocalizedStringResource("A sofa and a low table stand in front of the television.", bundle: .module))
        case .diningRoom:
            (LocalizedStringResource("Dining Room", bundle: .module), LocalizedStringResource("A large table with chairs around it under a hanging lamp.", bundle: .module))
        case .study:
            (LocalizedStringResource("Home Office", bundle: .module), LocalizedStringResource("A desk with a computer, buried under paper.", bundle: .module))
        case .workshop:
            isFuture
                ? (LocalizedStringResource("Repair Bay", bundle: .module), LocalizedStringResource("Workbenches with dismantled modules and hanging cables.", bundle: .module))
                : (LocalizedStringResource("Workshop", bundle: .module), LocalizedStringResource("A workbench, power tools and jars of screws.", bundle: .module))
        case .backRoom:
            (LocalizedStringResource("Back Room", bundle: .module), LocalizedStringResource("A private table away from curious eyes.", bundle: .module))
        case .laboratory:
            (LocalizedStringResource("Laboratory", bundle: .module), LocalizedStringResource("Benches with instruments under cold, bright light.", bundle: .module))
        case .armory:
            (LocalizedStringResource("Armory", bundle: .module), LocalizedStringResource("Weapons and protective gear are locked in racks.", bundle: .module))
        case .prisonCell:
            isFuture
                ? (LocalizedStringResource("Brig", bundle: .module), LocalizedStringResource("A bare holding cell with a bunk and a sealed hatch.", bundle: .module))
                : (LocalizedStringResource("Holding Cell", bundle: .module), LocalizedStringResource("A bunk, a steel toilet and scratched walls.", bundle: .module))
        case .interrogationRoom:
            (LocalizedStringResource("Interview Room", bundle: .module), LocalizedStringResource("A bolted table, two chairs and a dark observation window.", bundle: .module))
        case .barracks:
            (LocalizedStringResource("Dormitory", bundle: .module), LocalizedStringResource("Bunks and lockers stand in tight rows.", bundle: .module))
        case .chamber:
            (LocalizedStringResource("Side Room", bundle: .module), LocalizedStringResource("A bare room whose purpose is no longer clear.", bundle: .module))
        case .staircase:
            (LocalizedStringResource("Staircase", bundle: .module), LocalizedStringResource("A narrow stairwell leads to the other floors.", bundle: .module))
        case .stairsUp:
            (LocalizedStringResource("Stairs Up", bundle: .module), LocalizedStringResource("A steel stair climbs to the level above.", bundle: .module))
        case .stairsDown:
            (LocalizedStringResource("Stairs Down", bundle: .module), LocalizedStringResource("A steel stair leads down to the level below.", bundle: .module))
        case .entryStairs:
            (LocalizedStringResource("Access Shaft", bundle: .module), LocalizedStringResource("A steep steel stair is the way in from outside.", bundle: .module))
        case .terrace:
            (LocalizedStringResource("Forecourt", bundle: .module), LocalizedStringResource("A paved area lies in front of the entrance.", bundle: .module))
        case .barRoom:
            isFuture
                ? (LocalizedStringResource("Cantina Floor", bundle: .module), LocalizedStringResource("A long counter, crowded booths and a haze of strange smoke.", bundle: .module))
                : (LocalizedStringResource("Bar Room", bundle: .module), LocalizedStringResource("A long counter with stools, a pool table and neon signs.", bundle: .module))
        case .engineRoom where !isFuture:
            (LocalizedStringResource("Generator Room", bundle: .module), LocalizedStringResource("Humming generators and fuel tanks fill the room.", bundle: .module))
        case .medbay where !isFuture:
            (LocalizedStringResource("Infirmary", bundle: .module), LocalizedStringResource("Two hospital beds and a locked medicine cabinet.", bundle: .module))
        case .commandCenter where !isFuture:
            (LocalizedStringResource("Operations Room", bundle: .module), LocalizedStringResource("Maps, screens and telephones cover every surface.", bundle: .module))
        case .executiveOffice where isFuture:
            (LocalizedStringResource("Director's Office", bundle: .module), LocalizedStringResource("A wide desk and a wall display showing the outside.", bundle: .module))
        default:
            nil
        }
    }

    /// The profile of a room of the present day or the future.
    var periodProfile: MapGeneratorKindProfile {
        func profile(
            _ name: LocalizedStringResource, _ blurb: LocalizedStringResource, _ width: ClosedRange<Int>, _ depth: ClosedRange<Int>,
            _ progress: Double, _ traits: MapGeneratorKindTraits = [], near: [MapGeneratorKind] = []
        ) -> MapGeneratorKindProfile {
            MapGeneratorKindProfile(name: name, blurb: blurb, width: width, depth: depth, progress: progress, traits: traits, near: near)
        }
        return switch self {
        case .openOffice:
            profile(LocalizedStringResource("Open Office", bundle: .module), LocalizedStringResource("Rows of desks with screens under humming lights.", bundle: .module), 8...12, 5...7, 0.2, near: [.meetingRoom])
        case .meetingRoom:
            profile(LocalizedStringResource("Meeting Room", bundle: .module), LocalizedStringResource("A long table, office chairs and a full whiteboard.", bundle: .module), 5...7, 4...5, 0.35)
        case .executiveOffice:
            profile(LocalizedStringResource("Manager's Office", bundle: .module), LocalizedStringResource("A large desk, a shelf of binders and two visitor chairs.", bundle: .module), 4...5, 4...5, 0.7)
        case .reception:
            profile(LocalizedStringResource("Reception", bundle: .module), LocalizedStringResource("A counter and a few chairs greet visitors.", bundle: .module), 5...7, 4...5, 0.05)
        case .breakRoom:
            profile(LocalizedStringResource("Break Room", bundle: .module), LocalizedStringResource("A coffee machine, a sofa and a humming vending machine.", bundle: .module), 4...5, 3...5, 0.35)
        case .serverRoom:
            profile(LocalizedStringResource("Server Room", bundle: .module), LocalizedStringResource("Racks of blinking servers in cold, dry air.", bundle: .module), 4...5, 3...4, 0.7, [.noWindows])
        case .barRoom:
            profile(LocalizedStringResource("Bar Room", bundle: .module), LocalizedStringResource("A long counter with stools, a pool table and neon signs.", bundle: .module), 9...12, 5...6, 0.05, near: [.kitchen])
        case .ward:
            profile(LocalizedStringResource("Ward", bundle: .module), LocalizedStringResource("Hospital beds stand in a row behind thin curtains.", bundle: .module), 8...11, 4...6, 0.4)
        case .operatingRoom:
            profile(LocalizedStringResource("Operating Room", bundle: .module), LocalizedStringResource("A steel table under a great lamp, everything scrubbed clean.", bundle: .module), 5...6, 5...6, 0.75, [.noWindows])
        case .examinationRoom:
            profile(LocalizedStringResource("Examination Room", bundle: .module), LocalizedStringResource("A couch, a desk and a cabinet of instruments.", bundle: .module), 4...5, 3...4, 0.3)
        case .waitingRoom:
            profile(LocalizedStringResource("Waiting Room", bundle: .module), LocalizedStringResource("Rows of plastic chairs and old magazines.", bundle: .module), 5...7, 4...5, 0.1, near: [.reception])
        case .pharmacy:
            profile(LocalizedStringResource("Pharmacy", bundle: .module), LocalizedStringResource("Locked cabinets full of labelled boxes and bottles.", bundle: .module), 4...5, 3...4, 0.55, [.noWindows])
        case .morgue:
            profile(LocalizedStringResource("Morgue", bundle: .module), LocalizedStringResource("Steel tables and cold drawers in a smell of disinfectant.", bundle: .module), 5...6, 4...5, 0.9, [.below, .noWindows])
        case .squadRoom:
            profile(LocalizedStringResource("Squad Room", bundle: .module), LocalizedStringResource("Desks full of case files and ringing telephones.", bundle: .module), 8...11, 5...7, 0.2)
        case .evidenceRoom:
            profile(LocalizedStringResource("Evidence Room", bundle: .module), LocalizedStringResource("Tagged bags and boxes behind a wire door.", bundle: .module), 4...5, 3...5, 0.8, [.noWindows, .deadEnd])
        case .securityRoom:
            profile(LocalizedStringResource("Security Room", bundle: .module), LocalizedStringResource("A desk faces a wall of camera screens.", bundle: .module), 4...5, 3...4, 0.05, near: [.reception])
        case .loadingBay:
            profile(LocalizedStringResource("Loading Bay", bundle: .module), LocalizedStringResource("Pallets wait in front of a wide rolling door.", bundle: .module), 8...10, 5...7, 0.05)
        case .storageHall:
            profile(LocalizedStringResource("Storage Hall", bundle: .module), LocalizedStringResource("Tall racks of goods stand in long rows.", bundle: .module), 10...12, 6...8, 0.4)
        case .garage:
            profile(LocalizedStringResource("Garage", bundle: .module), LocalizedStringResource("A parked car, tool boards and oil stains.", bundle: .module), 6...8, 6...7, 0.15)
        case .laundry:
            profile(LocalizedStringResource("Laundry Room", bundle: .module), LocalizedStringResource("Washing machines and lines of drying clothes.", bundle: .module), 3...4, 3...4, 0.4, [.noWindows])
        case .bridge:
            profile(LocalizedStringResource("Bridge", bundle: .module), LocalizedStringResource("Consoles surround the captain's chair before a wide viewport.", bundle: .module), 9...11, 6...8, 0.95)
        case .crewQuarters:
            profile(LocalizedStringResource("Crew Quarters", bundle: .module), LocalizedStringResource("Sleep pods, lockers and a few personal things.", bundle: .module), 5...7, 4...5, 0.35)
        case .captainQuarters:
            profile(LocalizedStringResource("Captain's Quarters", bundle: .module), LocalizedStringResource("A real bed, a desk and souvenirs from distant worlds.", bundle: .module), 5...6, 4...6, 0.75)
        case .medbay:
            profile(LocalizedStringResource("Med Bay", bundle: .module), LocalizedStringResource("Medical pods glow softly beside a diagnostic table.", bundle: .module), 6...8, 4...6, 0.4)
        case .engineRoom:
            profile(LocalizedStringResource("Engine Room", bundle: .module), LocalizedStringResource("Great engine blocks throb and the deck shakes.", bundle: .module), 8...10, 6...7, 0.65, [.noWindows])
        case .reactorChamber:
            profile(LocalizedStringResource("Reactor Chamber", bundle: .module), LocalizedStringResource("A towering core hums with barely held power.", bundle: .module), 7...9, 6...8, 0.9, [.noWindows])
        case .cargoHold:
            profile(LocalizedStringResource("Cargo Hold", bundle: .module), LocalizedStringResource("Containers are stacked and lashed to the deck.", bundle: .module), 9...12, 6...8, 0.8, [.noWindows])
        case .airlock:
            profile(LocalizedStringResource("Airlock", bundle: .module), LocalizedStringResource("Two heavy hatches and pressure suits on hooks.", bundle: .module), 3...4, 3...4, 0.0, [.noWindows])
        case .hydroponics:
            profile(LocalizedStringResource("Hydroponics", bundle: .module), LocalizedStringResource("Trays of green plants under violet lamps.", bundle: .module), 7...9, 5...6, 0.45)
        case .messHall:
            profile(LocalizedStringResource("Mess Hall", bundle: .module), LocalizedStringResource("Long tables beside a row of food dispensers.", bundle: .module), 8...10, 5...7, 0.3, near: [.kitchen])
        case .cryoChamber:
            profile(LocalizedStringResource("Cryo Chamber", bundle: .module), LocalizedStringResource("Frosted pods stand in a row, some of them occupied.", bundle: .module), 6...8, 4...5, 0.6, [.noWindows])
        case .commandCenter:
            profile(LocalizedStringResource("Command Center", bundle: .module), LocalizedStringResource("A holographic table stands among manned consoles.", bundle: .module), 7...9, 6...7, 0.95)
        case .hangar:
            profile(LocalizedStringResource("Hangar", bundle: .module), LocalizedStringResource("A wide deck with an escape pod, fuel lines and crates.", bundle: .module), 9...12, 7...8, 0.2, [.noWindows])
        case .commsRoom:
            profile(LocalizedStringResource("Comms Room", bundle: .module), LocalizedStringResource("Headsets, consoles and the hiss of an open channel.", bundle: .module), 4...5, 3...4, 0.55)
        case .robotBay:
            profile(LocalizedStringResource("Robot Bay", bundle: .module), LocalizedStringResource("Service robots wait in their charging cradles.", bundle: .module), 5...7, 4...6, 0.5, [.noWindows])
        default:
            // Every kind of the old time has its profile in `profile`.
            MapGeneratorKindProfile(
                name: LocalizedStringResource("Chamber", bundle: .module), blurb: LocalizedStringResource("A bare room of rough stone.", bundle: .module),
                width: 5...7, depth: 4...6, progress: 0.45
            )
        }
    }
}
