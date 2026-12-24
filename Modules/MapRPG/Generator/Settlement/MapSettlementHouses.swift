// @copyright André Trettin

import Foundation

// The houses of villages and cities: cottages, houses of two and three floors, wings, sheds, rows and blocks.

/// The shapes a house without a purpose of its own can have.
enum MapSettlementHouse: CaseIterable, Sendable {
    // Of the old time.
    case cottage, house, tallHouse, wingedHouse, crossHouse, shedHouse, longHouse, farm, jettied, turretHouse, hippedHouse, stable
    // Of the present day.
    case bungalow, familyHouse, garageHouse, angleHouse, townRow, flats, cornerShop, officeTower
    // Of the future.
    case pod, moduleStack, habitatTube, linkedModules, slabBlock, spireHome

    /// The shapes of a period and kind of place, with how often each comes.
    static func mix(kind: MapSettlementKind, period: MapPeriod) -> [(MapSettlementHouse, Double)] {
        switch (period, kind) {
        case (.fantasy, .village):
            [(.cottage, 3), (.house, 3), (.wingedHouse, 1.5), (.crossHouse, 0.6), (.shedHouse, 1.5), (.longHouse, 1.2), (.farm, 1.2),
             (.hippedHouse, 0.8), (.jettied, 0.5), (.turretHouse, 0.15), (.stable, 1)]
        case (.fantasy, .city):
            [(.house, 3), (.tallHouse, 3), (.jettied, 2), (.wingedHouse, 1.5), (.crossHouse, 0.8), (.cottage, 0.8), (.shedHouse, 0.6),
             (.hippedHouse, 1), (.turretHouse, 0.35), (.stable, 0.3)]
        case (.modern, .village):
            [(.bungalow, 3), (.familyHouse, 3), (.garageHouse, 2), (.angleHouse, 1.5), (.cornerShop, 0.4), (.townRow, 0.3)]
        case (.modern, .city):
            [(.familyHouse, 1), (.townRow, 2), (.flats, 3), (.cornerShop, 1.5), (.angleHouse, 1), (.garageHouse, 0.6), (.officeTower, 0.5)]
        case (.future, .village):
            [(.pod, 3), (.moduleStack, 2), (.habitatTube, 2), (.linkedModules, 2), (.slabBlock, 0.5)]
        case (.future, .city):
            [(.moduleStack, 2), (.slabBlock, 2.5), (.habitatTube, 1), (.linkedModules, 1.5), (.pod, 0.8), (.spireHome, 0.5)]
        }
    }

    static func pick(kind: MapSettlementKind, period: MapPeriod, random: inout MapGeneratorRandom) -> MapSettlementHouse {
        let mix = mix(kind: kind, period: period)
        return mix[random.weightedIndex(mix.map(\.1)) ?? 0].0
    }

    /// How much wider and deeper its lot is than that of a plain house.
    var lotFactor: (width: Double, depth: Double) {
        switch self {
        case .farm: (1.7, 1.5)
        case .townRow: (1.7, 1)
        case .longHouse: (1.4, 1)
        case .wingedHouse, .crossHouse, .angleHouse: (1.2, 1.25)
        case .flats, .slabBlock: (1.4, 1.2)
        case .officeTower: (1.5, 1.5)
        case .shedHouse, .garageHouse, .habitatTube, .linkedModules: (1.3, 1)
        case .stable, .cottage, .pod: (0.9, 0.95)
        default: (1, 1)
        }
    }

    /// One floor, in meters.
    static let floor = 2.8

    /// Puts the house on its lot.
    func build(on lot: inout MapSettlementLot, random: inout MapGeneratorRandom) {
        let w = lot.width
        let d = lot.depth
        let floor = Self.floor
        let oldWall = random.pick([MapSettlementMaterial.plaster, .timber, .timber, .stone, .planks, .brick]) ?? .plaster
        let oldRoof = random.pick([MapSettlementMaterial.roofTiles, .roofTiles, .slate, .shingles]) ?? .roofTiles
        let newWall = random.pick([MapSettlementMaterial.plaster, .brick, .plaster, .concrete]) ?? .plaster
        let newRoof = random.pick([MapSettlementMaterial.roofTiles, .slate, .felt]) ?? .slate
        let hull = random.pick([MapSettlementMaterial.hull, .plastic, .concrete]) ?? .hull
        switch self {
        case .cottage:
            let thatched = random.chance(0.6)
            lot.add(0, 0, w * 0.9, d * 0.85, height: floor, rise: d * 0.38, roof: .gable, floors: 1, wall: oldWall, top: thatched ? .thatch : .shingles)
            lot.add(w * 0.25, d * 0.1, 0.8, 0.8, height: floor + d * 0.4, wall: .stone, top: .dark)
        case .house:
            lot.add(0, 0, w, d * 0.85, height: floor * 2, rise: d * 0.34, roof: .gable, floors: 2, wall: oldWall, top: oldRoof)
            lot.add(-w * 0.28, 0, 0.8, 0.8, height: floor * 2 + d * 0.38, wall: .brick, top: .dark)
        case .tallHouse:
            // Narrow toward the street, its gable showing.
            lot.add(0, 0, d, w * 0.7, height: floor * 3, rise: w * 0.3, roof: .gable, floors: 3, turned: true, wall: oldWall, top: oldRoof)
        case .wingedHouse:
            let floors = random.chance(0.6) ? 2 : 1
            lot.add(0, d * 0.2, w, d * 0.55, height: floor * Double(floors), rise: d * 0.22, roof: .gable, floors: floors, wall: oldWall, top: oldRoof)
            lot.add(-w * 0.27, -d * 0.16, d * 0.55, w * 0.42, height: floor * Double(floors), rise: w * 0.16, roof: .gable, floors: floors, turned: true, wall: oldWall, top: oldRoof)
        case .crossHouse:
            lot.add(0, 0, w, d * 0.5, height: floor * 2, rise: d * 0.22, roof: .gable, floors: 2, wall: oldWall, top: oldRoof)
            lot.add(0, 0, d * 0.95, w * 0.38, height: floor * 2, rise: w * 0.16, roof: .gable, floors: 2, turned: true, wall: oldWall, top: oldRoof)
        case .shedHouse:
            lot.add(-w * 0.14, 0, w * 0.7, d * 0.85, height: floor * 2, rise: d * 0.3, roof: .gable, floors: 2, wall: oldWall, top: oldRoof)
            lot.add(w * 0.35, d * 0.12, w * 0.28, d * 0.55, height: floor * 0.8, rise: 1, roof: .lean, floors: 0, wall: .planks, top: .shingles)
        case .longHouse:
            lot.add(0, 0, w, d * 0.62, height: floor, rise: d * 0.36, roof: .hip, floors: 1, wall: random.chance(0.5) ? .planks : oldWall, top: .thatch)
        case .farm:
            lot.add(-w * 0.22, -d * 0.12, w * 0.55, d * 0.6, height: floor * 2, rise: d * 0.22, roof: .gable, floors: 2, wall: oldWall, top: oldRoof)
            // A barn at the back and a haystack in the yard.
            lot.add(w * 0.26, d * 0.16, d * 0.68, w * 0.4, height: floor * 1.2, rise: w * 0.18, roof: .gable, turned: true, wall: .planks, top: .thatch)
            lot.round(-w * 0.25, d * 0.33, min(w, d) * 0.22, height: 1, rise: 1.6, roof: .dome, wall: .thatch, top: .thatch)
        case .jettied:
            // The upper floor stands out over the ground floor.
            lot.add(0, 0, w * 0.82, d * 0.7, height: floor, floors: 1, wall: .stone, top: .planks)
            lot.add(0, -d * 0.04, w * 0.96, d * 0.84, height: floor * 1.6, rise: d * 0.34, roof: .gable, base: floor, floors: 2, wall: .timber, top: oldRoof)
        case .turretHouse:
            lot.add(0.1 * w, 0, w * 0.75, d * 0.75, height: floor * 2, rise: d * 0.28, roof: .gable, floors: 2, wall: oldWall, top: oldRoof)
            lot.tower(-w * 0.32, -d * 0.2, min(w, d) * 0.4, height: floor * 3.2, wall: .stone, top: .slate)
        case .hippedHouse:
            lot.add(0, 0, w * 0.9, d * 0.85, height: floor * 2, rise: d * 0.3, roof: .hip, floors: 2, wall: oldWall, top: oldRoof)
        case .stable:
            // A small stable open to the front, with its fence and hay.
            lot.add(0, d * 0.2, w * 0.95, d * 0.5, height: floor * 0.85, rise: 1.2, roof: .lean, wall: .planks, top: random.chance(0.5) ? .thatch : .shingles)
            for x in [-0.45, -0.15, 0.15, 0.45] {
                lot.add(w * x, -d * 0.4, 0.2, 0.2, height: 1.1, wall: .darkWood, top: .darkWood)
            }
            lot.add(0, -d * 0.4, w * 0.9, 0.12, height: 0.15, base: 0.8, wall: .darkWood, top: .darkWood)
            lot.round(w * 0.3, -d * 0.18, min(w, d) * 0.22, height: 0.6, rise: 0.7, roof: .dome, wall: .thatch, top: .thatch)

        case .bungalow:
            lot.add(0, 0, w * 0.95, d * 0.8, height: floor, rise: d * 0.2, roof: .hip, floors: 1, wall: newWall, top: newRoof)
        case .familyHouse:
            lot.add(0, 0, w * 0.85, d * 0.8, height: floor * 2, rise: d * 0.28, roof: .gable, floors: 2, wall: newWall, top: newRoof)
            lot.add(0, -d * 0.45, w * 0.3, d * 0.12, height: 0.2, base: floor - 0.4, wall: .concrete, top: .felt)
        case .garageHouse:
            lot.add(-w * 0.18, 0, w * 0.62, d * 0.85, height: floor * 2, rise: d * 0.26, roof: .gable, floors: 2, wall: newWall, top: newRoof)
            lot.add(w * 0.31, -d * 0.1, w * 0.34, d * 0.62, height: floor * 0.9, wall: newWall, top: .felt)
        case .angleHouse:
            let floors = random.chance(0.5) ? 2 : 1
            lot.add(0, d * 0.22, w, d * 0.5, height: floor * Double(floors), rise: d * 0.18, roof: .hip, floors: floors, wall: newWall, top: newRoof)
            lot.add(w * 0.3, -d * 0.18, w * 0.4, d * 0.55, height: floor * Double(floors), rise: w * 0.12, roof: .hip, floors: floors, wall: newWall, top: newRoof)
        case .townRow:
            let floors = 2 + random.int(0...1)
            for slot in 0..<3 {
                let x = -w / 3 + Double(slot) * w / 3
                let wall = [MapSettlementMaterial.brick, .plaster, .concrete][(slot + floors) % 3]
                lot.add(x, 0, d * 0.82, w / 3 - 0.15, height: floor * Double(floors), rise: w * 0.1, roof: .gable, floors: floors, turned: true, wall: wall, top: newRoof)
            }
        case .flats:
            let floors = random.int(3...6)
            let wall = random.pick([MapSettlementMaterial.brick, .plaster, .concrete]) ?? .brick
            lot.add(0, 0, w, d, height: floor * Double(floors), floors: floors, wall: wall, top: .felt)
            lot.add(w * 0.2, d * 0.1, w * 0.3, d * 0.35, height: 1.8, base: floor * Double(floors), wall: .concrete, top: .felt)
        case .cornerShop:
            let floors = random.int(1...3)
            lot.add(0, 0, w, d * 0.9, height: floor * Double(floors) + 0.6, floors: floors, wall: newWall, top: .felt)
            // The awning over the shop window.
            lot.add(0, -d * 0.52, w * 0.85, 1.1, height: 0.15, base: floor - 0.3, wall: .red, top: .red)
        case .officeTower:
            let floors = random.int(8...14)
            lot.add(0, 0, w * 1.05, d * 1.05, height: floor * 2, floors: 2, wall: .concrete, top: .felt)
            lot.add(0, 0, w * 0.75, d * 0.75, height: floor * Double(floors - 2), base: floor * 2, floors: floors - 2, wall: .glass, top: .felt)
            lot.round(0, 0, 0.5, height: floor * 2, base: floor * Double(floors), wall: .dark, top: .red)

        case .pod:
            let size = min(w, d)
            lot.round(0, 0, size * 0.95, height: floor * 0.9, rise: size * 0.3, roof: .dome, floors: 1, wall: hull, top: random.chance(0.4) ? .glass : .hull)
            lot.add(0, -size * 0.52, size * 0.3, size * 0.22, height: floor * 0.8, wall: .deck, top: .deck)
        case .moduleStack:
            lot.add(0, 0, w, d * 0.85, height: floor, floors: 1, wall: hull, top: .deck)
            lot.add(-w * 0.12, d * 0.05, w * 0.7, d * 0.65, height: floor, base: floor, floors: 1, wall: .plastic, top: .deck)
            if random.chance(0.5) {
                lot.add(w * 0.08, 0, w * 0.42, d * 0.45, height: floor, base: floor * 2, floors: 1, wall: hull, top: .deck)
            }
        case .habitatTube:
            lot.add(w * 0.1, 0, w * 0.78, d * 0.6, height: floor * 0.8, rise: d * 0.3, roof: .gable, floors: 1, wall: hull, top: .corrugated)
            let cap = min(d * 0.55, w * 0.36)
            lot.round(-w * 0.5 + cap / 2, 0, cap, height: floor * 0.8, rise: d * 0.2, roof: .dome, wall: hull, top: .hull)
        case .linkedModules:
            let size = min(w * 0.45, d * 0.8)
            lot.round(-w * 0.26, d * 0.1, size, height: floor, rise: size * 0.25, roof: .dome, floors: 1, wall: hull, top: .hull)
            lot.add(w * 0.24, -d * 0.05, size, size, height: floor * 2, floors: 2, wall: .plastic, top: .deck)
            lot.add(0, 0.02 * d, w * 0.3, size * 0.3, height: floor * 0.6, wall: .deck, top: .deck)
        case .slabBlock:
            let floors = random.int(3...7)
            lot.add(0, 0, w, d * 0.7, height: floor * Double(floors), floors: floors, wall: random.chance(0.4) ? .glass : hull, top: .deck)
            lot.add(-w * 0.3, 0, w * 0.18, d * 0.35, height: 1.5, base: floor * Double(floors), wall: .deck, top: .screen)
        case .spireHome:
            let floors = random.int(7...12)
            let size = min(w, d)
            lot.round(0, 0, size * 0.7, height: floor * Double(floors), floors: floors, wall: .glass, top: .hull)
            lot.round(0, 0, size, height: floor * 0.7, base: floor * Double(floors), floors: 1, wall: hull, top: .deck)
            lot.round(0, 0, size * 0.25, height: 2, rise: 3, roof: .spire, base: floor * Double(floors) + floor * 0.7, wall: .deck, top: .red)
        }
    }
}
