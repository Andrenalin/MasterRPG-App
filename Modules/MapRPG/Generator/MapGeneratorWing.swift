// @copyright André Trettin

import Foundation

/// What a part of a building is.
enum MapGeneratorWingRole: Equatable, Sendable {
    /// The main building: it has the way in from outside and the main room.
    case main
    /// A wing or a building beside the main one.
    case side
    /// A tower, round or square.
    case tower
}

/// Where along the wall of the building it is attached to a wing lies.
enum MapGeneratorWingAlignment: Equatable, Sendable {
    case start, center, end
}

/// A part of a building seen from above: the main building, a wing or a building beside it, or a tower. Every part is a
/// rectangle with its own number of floors; the floors of a part lie one above the other.
struct MapGeneratorWing: Equatable, Sendable {
    var id: Int
    var role: MapGeneratorWingRole
    /// The floors above the ground.
    var levels: Int
    /// The part it is attached to; `nil` for the main building.
    var parent: Int?
    /// The side of the part it is attached to that it touches.
    var side: MapGeneratorSide = .east
    var alignment: MapGeneratorWingAlignment = .start
    /// How many squares it reaches beyond the end of that side: a tower at the corner of a building.
    var overhang = 0
    /// Whether the part lies north to south instead of west to east.
    var isVertical = false
    /// A tower with its corners cut off.
    var isRound = false
    /// The length of a side of a tower, in squares.
    var size = 0

    var isTower: Bool { role == .tower }

    /// How many rooms a floor of the part holds at most. A tower holds one room, a big tower a few, and its top floor is one room.
    func capacity(ofLevel level: Int) -> Int {
        guard isTower else { return .max }
        if levels > 1, level == levels - 1 { return 1 }
        switch size {
        case ..<6: return 1
        case 6...7: return 2
        default: return 4
        }
    }

    /// Whether the floor `level` of the part has a staircase: a part with several floors has, and so has the ground floor of the
    /// main building above a cellar.
    func hasStair(onLevel level: Int, hasCellar: Bool) -> Bool {
        levels > 1 || (role == .main && level == 0 && hasCellar)
    }
}

/// Chooses the parts of a building: its shape, how many floors each part has, and where the towers stand.
enum MapGeneratorWingPlanner {
    /// How likely a tower is for what the building is for.
    private static func towerChance(_ purpose: MapGeneratorPurpose) -> Double {
        switch purpose {
        case .fortress: 0.9
        case .manor: 0.6
        case .temple, .library: 0.5
        case .hideout, .tavern: 0.2
        case .house: 0.12
        case .shop: 0.06
        default: 0
        }
    }

    /// The weights of the shapes for a purpose, in the order rectangle, L, T, U, courtyard, side buildings.
    private static func shapeWeights(_ purpose: MapGeneratorPurpose) -> [Double] {
        switch purpose {
        case .house: [5, 2, 1, 0, 0, 2]
        case .shop: [5, 1, 1, 0, 0, 2]
        case .tavern: [3, 3, 2, 1, 0, 3]
        case .manor: [1, 3, 2, 3, 2, 2]
        case .temple: [2, 2, 2, 2, 2, 1]
        case .library: [2, 3, 2, 2, 1, 2]
        case .fortress: [1, 2, 1, 3, 4, 1]
        case .hideout: [4, 2, 1, 0, 0, 2]
        case .apartment: [5, 2, 1, 0, 0, 1]
        case .office: [3, 2, 2, 1, 1, 1]
        case .bar, .cantina: [4, 2, 1, 0, 0, 2]
        case .hospital: [1, 2, 2, 2, 2, 1]
        case .policeStation: [3, 2, 2, 1, 0, 1]
        case .warehouse: [5, 1, 0, 0, 0, 2]
        case .colonyHabitat: [2, 2, 2, 1, 1, 3]
        case .researchLab: [2, 2, 2, 2, 1, 1]
        default: [1, 0, 0, 0, 0, 0]
        }
    }

    static func chooseShape(settings: MapGeneratorSettings, random: inout MapGeneratorRandom) -> MapGeneratorBuildingShape {
        guard settings.buildingShape == .automatic else { return settings.buildingShape }
        let shapes: [MapGeneratorBuildingShape] = [.rectangle, .lShape, .tShape, .uShape, .courtyard, .sideBuildings]
        var weights = shapeWeights(settings.purpose)
        for (index, shape) in shapes.enumerated() where settings.roomCount < shape.minimumRooms + 1 {
            weights[index] = shape == .rectangle ? weights[index] : 0
        }
        // A small place is mostly one block.
        if settings.roomCount < 8 { weights[0] *= 2 }
        return shapes[random.weightedIndex(weights) ?? 0]
    }

    /// The floors of a part next to a part with `parentLevels`: the same, one less or two less, fewer when it is a small building.
    private static func sideLevels(parentLevels: Int, random: inout MapGeneratorRandom) -> Int {
        guard parentLevels > 1 else { return 1 }
        let index = random.weightedIndex([0.3, 0.55, 0.15]) ?? 1
        return max(1, parentLevels - index)
    }

    /// The rooms the parts need at least: one for every floor of every part, two for a cellar. The main room counts as a room.
    static func requiredRooms(_ wings: [MapGeneratorWing], hasCellar: Bool, hubCounts: Bool) -> Int {
        var total = hasCellar ? 2 : 0
        for wing in wings {
            total += wing.levels
            if wing.role == .main, hubCounts { total -= 1 }
        }
        return total
    }

    static func plan(
        settings: MapGeneratorSettings, hubCounts: Bool, random: inout MapGeneratorRandom
    ) -> [MapGeneratorWing] {
        let floors = settings.floors
        let shape = chooseShape(settings: settings, random: &random)

        // Towers.
        var towers: [MapGeneratorWing] = []
        if settings.hasTowers, settings.roomCount >= 5, random.chance(towerChance(settings.purpose)) {
            var count = 1
            if settings.purpose == .fortress, settings.roomCount >= 14, random.chance(0.5) { count = 2 }
            if (settings.purpose == .manor || settings.purpose == .temple), settings.roomCount >= 18, random.chance(0.25) { count = 2 }
            let sizes: [Int] = switch settings.roomCount {
            case ..<10: [4, 5]
            case 10..<20: [4, 5, 6]
            case 20..<30: [5, 6, 7]
            default: [6, 7, 8, 9]
            }
            for index in 0..<count {
                let size = index == 0 ? (random.pick(sizes) ?? 4) : (sizes.first ?? 4)
                var tower = MapGeneratorWing(id: 0, role: .tower, levels: floors, parent: 0)
                tower.size = size
                tower.isRound = random.chance(0.5)
                // A second tower may be a floor lower.
                if index > 0, floors > 1, random.chance(0.5) { tower.levels = floors - 1 }
                towers.append(tower)
            }
        }
        // The main building is a floor lower than the tallest tower now and then.
        var mainLevels = floors
        if !towers.isEmpty, floors >= 2, random.chance(0.5) { mainLevels = floors - 1 }

        var wings = [MapGeneratorWing(id: 0, role: .main, levels: mainLevels, parent: nil)]
        func addSide(side: MapGeneratorSide, alignment: MapGeneratorWingAlignment, vertical: Bool, parent: Int, levels: Int) {
            var wing = MapGeneratorWing(id: wings.count, role: .side, levels: levels, parent: parent)
            wing.side = side
            wing.alignment = alignment
            wing.isVertical = vertical
            wings.append(wing)
        }
        func either<T>(_ first: T, _ second: T) -> T { random.chance(0.5) ? first : second }

        switch shape {
        case .automatic, .rectangle:
            break
        case .lShape:
            let side: MapGeneratorSide = either(.east, .south)
            addSide(side: side, alignment: either(.start, .end), vertical: true, parent: 0, levels: sideLevels(parentLevels: mainLevels, random: &random))
        case .tShape:
            let side: MapGeneratorSide = either(.east, .south)
            addSide(side: side, alignment: .center, vertical: true, parent: 0, levels: sideLevels(parentLevels: mainLevels, random: &random))
        case .uShape, .courtyard:
            let first = sideLevels(parentLevels: mainLevels, random: &random)
            let second = sideLevels(parentLevels: mainLevels, random: &random)
            addSide(side: .south, alignment: .start, vertical: true, parent: 0, levels: first)
            addSide(side: .south, alignment: .end, vertical: true, parent: 0, levels: second)
            if shape == .courtyard {
                // The fourth wing closes the yard; it joins the first arm and is no taller than either.
                addSide(side: .south, alignment: .start, vertical: false, parent: 1, levels: min(first, second))
            }
        case .sideBuildings:
            let alignment: MapGeneratorWingAlignment = random.pick([.start, .center, .end]) ?? .start
            addSide(side: .east, alignment: alignment, vertical: false, parent: 0, levels: sideLevels(parentLevels: mainLevels, random: &random))
            if settings.roomCount >= 11, random.chance(0.55) {
                addSide(side: .south, alignment: either(.start, .end), vertical: false, parent: 0, levels: sideLevels(parentLevels: mainLevels, random: &random))
            }
        }

        // Where the towers stand: at a part that is as tall as they are, the main building when none is.
        for var tower in towers {
            let carriers = wings.filter { $0.role != .tower && $0.levels >= tower.levels }
            let carrier = random.chance(0.7) ? wings[0] : (random.pick(carriers) ?? wings[0])
            tower.id = wings.count
            tower.parent = carrier.id
            let sides: [MapGeneratorSide] = carrier.role == .main ? [.north, .north, .north, .east, .east, .south] : MapGeneratorSide.allCases
            tower.side = random.pick(sides) ?? .north
            tower.alignment = either(.start, .end)
            tower.overhang = random.chance(tower.isRound ? 0.75 : 0.4) ? max(1, tower.size / 2) : 0
            // Nothing beyond the west end of the main building, where its way in is.
            if carrier.role == .main, tower.side.isHorizontal, tower.alignment == .start { tower.overhang = 0 }
            if carrier.role == .main, tower.side == .west { tower.side = .north }
            wings.append(tower)
        }

        // With too few rooms for every part: the towers go first, then the side buildings, the last first.
        // The room in the middle of the main floor is counted by the room count, but is not one to hand out to the parts.
        let available = settings.roomCount - (hubCounts ? 1 : 0)
        while requiredRooms(wings, hasCellar: settings.hasCellar, hubCounts: hubCounts) > available, wings.count > 1 {
            wings.removeLast()
        }
        // Part numbers follow the order again.
        for index in wings.indices { wings[index].id = index }
        for index in wings.indices {
            if let parent = wings[index].parent, parent >= wings.count { wings[index].parent = 0 }
        }
        return wings
    }
}
