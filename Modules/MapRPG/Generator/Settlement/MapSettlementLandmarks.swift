// @copyright André Trettin

import Foundation

// The important places of villages and cities: temples and churches, the manor, villa and fortress, the towers, stables and
// the houses of the trades.

extension MapSettlementPlaceKind {
    /// Puts the building of this place on its lot.
    func build(on lot: inout MapSettlementLot, period: MapPeriod, random: inout MapGeneratorRandom) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        let isFuture = period == .future
        let isOld = period == .fantasy
        /// The wall and roof of an ordinary building of the period.
        let wall: MapSettlementMaterial = isFuture ? .hull : (isOld ? .plaster : .brick)
        let roof: MapSettlementMaterial = isFuture ? .deck : (isOld ? .roofTiles : .slate)

        switch self {
        case .marketSquare:
            break
        case .temple:
            // Steps, the hall, a row of columns before it and a dome over the altar.
            lot.add(0, 0, w, d, height: 0.8, wall: .stone, top: .paving)
            lot.add(0, d * 0.08, d * 0.66, w * 0.72, height: 6, rise: w * 0.16, roof: .gable, base: 0.8, floors: 1, turned: true, wall: .marble, top: .copper)
            lot.columns(at: -d * 0.38, over: w * 0.66, count: 5, height: 6.2, material: .marble)
            // The pediment over the columns, its gable toward the street.
            lot.add(0, -d * 0.34, d * 0.14, w * 0.76, height: 0.6, rise: 1.4, roof: .gable, base: 6.8, turned: true, wall: .marble, top: .copper)
            lot.round(0, d * 0.22, min(w, d) * 0.34, height: 3, rise: min(w, d) * 0.2, roof: .dome, base: 6.8, wall: .marble, top: .gold)
        case .chapel:
            church(on: &lot, stone: .stone, roof: .slate, towerFloors: 3.6)
        case .church:
            church(on: &lot, stone: isOld ? .stone : .brick, roof: .slate, towerFloors: 6)
        case .manor:
            // A main house of three floors with a wing on each side around the court, and chimneys.
            lot.add(0, d * 0.24, w * 0.9, d * 0.42, height: floor * 3, rise: d * 0.16, roof: .hip, floors: 3, wall: isOld ? .stone : .brick, top: .slate)
            for side in [-1.0, 1.0] {
                lot.add(side * w * 0.33, -d * 0.18, d * 0.45, w * 0.22, height: floor * 2, rise: w * 0.08, roof: .hip, floors: 2, turned: true, wall: isOld ? .timber : .brick, top: .slate)
                lot.add(side * w * 0.2, d * 0.24, 1.2, 1.2, height: floor * 3 + d * 0.18, wall: .brick, top: .dark)
            }
            lot.add(0, -d * 0.02, w * 0.16, d * 0.12, height: floor * 1.2, rise: 2, roof: .hip, floors: 1, wall: .stone, top: .slate)
            lot.tower(w * 0.44, d * 0.4, min(w, d) * 0.16, height: floor * 4, wall: .stone, top: .slate)
        case .villa:
            if isOld {
                lot.add(-w * 0.14, d * 0.18, w * 0.66, d * 0.45, height: floor * 2, rise: d * 0.14, roof: .hip, floors: 2, wall: .plaster, top: .roofTiles)
                lot.add(w * 0.28, -d * 0.02, d * 0.66, w * 0.28, height: floor * 2, rise: w * 0.09, roof: .hip, floors: 2, turned: true, wall: .plaster, top: .roofTiles)
                lot.columns(at: -d * 0.12, over: w * 0.55, count: 5, height: floor, material: .marble)
                lot.add(-w * 0.14, -d * 0.08, w * 0.66, d * 0.12, height: 0.3, base: floor, wall: .marble, top: .roofTiles)
            } else {
                // Two flat boxes set against each other, and a pool.
                lot.add(-w * 0.16, d * 0.15, w * 0.62, d * 0.5, height: floor, floors: 1, wall: .plaster, top: .felt)
                lot.add(0, d * 0.22, w * 0.55, d * 0.36, height: floor, base: floor, floors: 1, wall: isFuture ? .hull : .glass, top: .felt)
                lot.add(w * 0.24, -d * 0.2, w * 0.36, d * 0.34, height: 0.15, wall: .paving, top: .water)
            }
            // The garden wall.
            for side in [-1.0, 1.0] {
                lot.add(side * w * 0.49, 0, 0.5, d, height: 1.2, wall: isOld ? .stone : .concrete, top: .paving)
            }
            lot.add(0, d * 0.49, w, 0.5, height: 1.2, wall: isOld ? .stone : .concrete, top: .paving)
        case .fortress:
            fortress(on: &lot)
        case .keep:
            let size = min(w, d)
            lot.add(0, 0, size * 0.7, size * 0.7, height: floor * 5, floors: 5, wall: .stone, top: .felt)
            for x in [-1.0, 1.0] {
                for y in [-1.0, 1.0] {
                    lot.tower(x * size * 0.35, y * size * 0.35, size * 0.22, height: floor * 6, wall: .stone, top: .slate)
                }
            }
        case .watchtower:
            let size = min(w, d) * 0.62
            lot.add(0, 0, size, size, height: floor * 5, floors: 5, wall: .stone, top: .planks)
            // The lookout stands out over the shaft.
            lot.add(0, 0, size * 1.35, size * 1.35, height: floor * 0.9, rise: size * 0.7, roof: .spire, base: floor * 5, floors: 1, wall: .planks, top: .shingles)
        case .wizardTower:
            let size = min(w, d) * 0.7
            lot.round(0, 0, size, height: floor * 7, floors: 7, wall: .stone, top: .felt)
            lot.round(0, 0, size * 1.45, height: 0.5, base: floor * 5, wall: .stone, top: .planks)
            lot.round(0, 0, size * 1.25, height: floor, rise: size * 1.5, roof: .spire, base: floor * 7, floors: 1, wall: .plaster, top: .slate)
            lot.tower(size * 0.6, size * 0.2, size * 0.4, height: floor * 5, wall: .stone, top: .copper)
        case .townHall:
            lot.add(0, d * 0.06, w, d * 0.66, height: floor * 2.4, rise: d * 0.2, roof: .hip, floors: 2, wall: isFuture ? .hull : .stone, top: roof)
            let size = min(w, d) * 0.24
            lot.add(0, -d * 0.3, size, size, height: floor * 5, floors: 4, wall: wall, top: roof)
            lot.add(0, -d * 0.3, size * 1.15, size * 1.15, height: 1.4, rise: size * 1.4, roof: .spire, base: floor * 5, wall: .marble, top: .copper)
        case .guildHall:
            lot.add(0, 0, w, d * 0.78, height: floor * 3, rise: d * 0.32, roof: .gable, floors: 3, wall: .timber, top: .roofTiles)
            lot.tower(w * 0.44, -d * 0.34, min(w, d) * 0.2, height: floor * 4, wall: .stone, top: .copper)
        case .library:
            lot.add(0, 0, w, d * 0.8, height: floor * 2, floors: 2, wall: isFuture ? .glass : .stone, top: roof)
            lot.columns(at: -d * 0.45, over: w * 0.6, count: 4, height: floor * 2, material: .marble)
            lot.round(0, 0, min(w, d) * 0.55, height: 1.5, rise: min(w, d) * 0.26, roof: .dome, base: floor * 2, wall: .marble, top: .copper)
        case .inn, .tavern:
            let floors = self == .inn ? 3.0 : 2.0
            lot.add(0, d * 0.18, w, d * 0.52, height: floor * floors, rise: d * 0.22, roof: .gable, floors: Int(floors), wall: .timber, top: .roofTiles)
            lot.add(-w * 0.3, -d * 0.2, d * 0.48, w * 0.36, height: floor * 2, rise: w * 0.14, roof: .gable, floors: 2, turned: true, wall: .timber, top: .roofTiles)
            // Barrels by the door.
            lot.round(w * 0.2, -d * 0.2, 1.2, height: 1.1, wall: .darkWood, top: .planks)
            lot.round(w * 0.3, -d * 0.16, 1.2, height: 1.1, wall: .darkWood, top: .planks)
        case .smithy:
            lot.add(-w * 0.18, 0, w * 0.62, d * 0.8, height: floor * 1.4, rise: d * 0.26, roof: .gable, floors: 1, wall: .stone, top: .slate)
            // The open forge under its roof, and the chimney.
            for x in [w * 0.18, w * 0.46] {
                for y in [-d * 0.32, d * 0.3] { lot.round(x, y, 0.35, height: floor, wall: .darkWood, top: .darkWood) }
            }
            lot.add(w * 0.32, 0, w * 0.34, d * 0.72, height: 0.2, rise: 1, roof: .lean, base: floor, wall: .darkWood, top: .shingles)
            lot.add(w * 0.38, d * 0.22, 1.4, 1.4, height: floor * 2.6, wall: .brick, top: .dark)
        case .mill:
            let size = min(w, d) * 0.6
            lot.round(0, 0, size, height: floor * 3, floors: 3, wall: .stone, top: .planks)
            lot.round(0, 0, size * 1.08, height: 0.4, rise: size * 0.6, roof: .spire, base: floor * 3, wall: .planks, top: .thatch)
            // The sails before the front.
            lot.add(0, -size * 0.56, size * 1.8, 0.25, height: 0.6, base: floor * 2.6, wall: .lightWood, top: .lightWood)
            lot.add(0, -size * 0.58, 0.6, 0.25, height: floor * 3.2, base: floor * 1.1, wall: .lightWood, top: .lightWood)
        case .stables:
            lot.add(0, d * 0.2, w, d * 0.45, height: floor * 0.9, rise: 1.4, roof: .lean, floors: 1, wall: .planks, top: .shingles)
            // The paddock before it.
            for x in stride(from: -w * 0.48, through: w * 0.48, by: max(1.6, w * 0.16)) {
                lot.add(x, -d * 0.44, 0.2, 0.2, height: 1.1, wall: .darkWood, top: .darkWood)
            }
            lot.add(0, -d * 0.44, w * 0.96, 0.12, height: 0.15, base: 0.8, wall: .darkWood, top: .darkWood)
            lot.round(w * 0.34, -d * 0.2, 2, height: 0.6, rise: 0.8, roof: .dome, wall: .thatch, top: .thatch)
        case .generalStore, .bakery, .herbalist:
            lot.add(0, d * 0.04, w * 0.92, d * 0.78, height: floor * 2, rise: d * 0.28, roof: .gable, floors: 2, wall: self == .herbalist ? .planks : .timber, top: self == .herbalist ? .thatch : .roofTiles)
            lot.add(0, -d * 0.42, w * 0.6, d * 0.16, height: 0.2, rise: 0.6, roof: .lean, base: floor * 0.85, wall: .red, top: .red)
            if self == .bakery { lot.round(w * 0.4, d * 0.34, min(w, d) * 0.26, height: 1.4, rise: 1, roof: .dome, wall: .brick, top: .brick) }
            if self == .herbalist { lot.add(-w * 0.42, -d * 0.2, w * 0.14, d * 0.4, height: 0.4, wall: .planks, top: .greenery) }
        case .elderHouse:
            lot.add(0, 0, w, d * 0.66, height: floor * 1.4, rise: d * 0.34, roof: .hip, floors: 1, wall: .timber, top: .thatch)
            lot.add(0, -d * 0.4, w * 0.28, d * 0.2, height: floor, rise: 1.6, roof: .gable, turned: true, wall: .planks, top: .thatch)
        case .guardHouse:
            lot.add(-w * 0.14, 0, w * 0.68, d * 0.78, height: floor * 2, floors: 2, wall: .stone, top: .felt)
            lot.tower(w * 0.34, -d * 0.16, min(w, d) * 0.42, height: floor * 3.6, wall: .stone, top: .slate)
        case .bathhouse:
            lot.add(0, 0, w, d * 0.8, height: floor * 1.2, floors: 1, wall: .plaster, top: .roofTiles)
            for x in [-w * 0.26, w * 0.26] {
                lot.round(x, 0, min(w, d) * 0.46, height: 1, rise: min(w, d) * 0.2, roof: .dome, base: floor * 1.2, wall: .marble, top: .copper)
            }
        case .harborOffice:
            lot.add(-w * 0.12, 0, w * 0.72, d * 0.74, height: floor * 2, rise: d * 0.22, roof: .hip, floors: 2, wall: wall, top: roof)
            lot.tower(w * 0.36, -d * 0.2, min(w, d) * 0.3, height: floor * 5, wall: isFuture ? .hull : .stone, top: roof)
        case .warehouse:
            lot.add(0, 0, w, d * 0.8, height: floor * 2.2, rise: d * 0.22, roof: .gable, floors: 1, wall: isOld ? .planks : .brick, top: isOld ? .shingles : .corrugated)
            lot.add(0, -d * 0.45, w * 0.3, d * 0.12, height: 0.2, base: floor * 1.2, wall: .darkWood, top: .planks)

        case .bar, .diner:
            lot.add(0, d * 0.05, w, d * 0.8, height: floor * 1.3, floors: 1, wall: self == .bar ? .brick : .plaster, top: .felt)
            lot.add(0, -d * 0.45, w * 0.8, d * 0.16, height: 0.15, base: floor * 0.9, wall: .red, top: self == .bar ? .dark : .red)
            lot.add(-w * 0.2, -d * 0.3, w * 0.35, 0.3, height: 1, base: floor * 1.3, wall: .red, top: .red)
        case .policeStation:
            lot.add(0, 0, w, d * 0.8, height: floor * 2, floors: 2, wall: .concrete, top: .felt)
            lot.add(0, -d * 0.45, w * 0.24, d * 0.14, height: floor, wall: .glass, top: .felt)
            lot.round(w * 0.3, d * 0.1, 0.4, height: floor * 2.4, base: floor * 2, wall: .dark, top: .red)
        case .hospital:
            lot.add(0, 0, w, d * 0.44, height: floor * 4, floors: 4, wall: .plaster, top: .felt)
            lot.add(0, 0, w * 0.34, d, height: floor * 3, floors: 3, wall: .plaster, top: .felt)
            // The red cross on the roof.
            lot.add(0, 0, w * 0.2, d * 0.07, height: 0.3, base: floor * 4, wall: .red, top: .red)
            lot.add(0, 0, d * 0.07, w * 0.2, height: 0.3, base: floor * 4, wall: .red, top: .red)
        case .school:
            lot.add(0, d * 0.3, w, d * 0.34, height: floor * 2, rise: d * 0.1, roof: .hip, floors: 2, wall: .brick, top: .slate)
            for side in [-1.0, 1.0] {
                lot.add(side * w * 0.36, -d * 0.1, w * 0.26, d * 0.48, height: floor * 2, floors: 2, wall: .brick, top: .felt)
            }
        case .supermarket:
            lot.add(0, d * 0.08, w, d * 0.82, height: floor * 1.8, floors: 1, wall: .concrete, top: .corrugated)
            lot.add(0, -d * 0.42, w * 0.5, d * 0.16, height: 0.2, base: floor * 1.1, wall: .red, top: .red)
        case .gasStation:
            lot.add(0, d * 0.28, w * 0.5, d * 0.38, height: floor * 1.2, floors: 1, wall: .plaster, top: .felt)
            for x in [-w * 0.3, w * 0.3] { lot.round(x, -d * 0.2, 0.5, height: floor * 1.5, wall: .concrete, top: .concrete) }
            lot.add(0, -d * 0.2, w * 0.82, d * 0.4, height: 0.6, base: floor * 1.5, wall: .red, top: .felt)
        case .hotel:
            lot.add(0, d * 0.04, w, d * 0.62, height: floor * 6, floors: 6, wall: .plaster, top: .felt)
            lot.add(0, -d * 0.36, w * 0.36, d * 0.2, height: floor, floors: 1, wall: .glass, top: .felt)
            lot.add(0, d * 0.04, w * 0.5, d * 0.3, height: floor, base: floor * 6, floors: 1, wall: .glass, top: .felt)
        case .bank:
            lot.add(0, d * 0.08, w, d * 0.72, height: floor * 2.6, floors: 3, wall: .marble, top: .felt)
            lot.columns(at: -d * 0.38, over: w * 0.8, count: 5, height: floor * 2.4, material: .marble)
            lot.add(0, -d * 0.34, d * 0.14, w * 0.9, height: 0.6, rise: 1.4, roof: .gable, base: floor * 2.4, turned: true, wall: .marble, top: .slate)
        case .fireStation:
            lot.add(-w * 0.12, 0, w * 0.72, d * 0.8, height: floor * 2, floors: 2, wall: .brick, top: .felt)
            lot.add(w * 0.36, d * 0.14, w * 0.2, w * 0.2, height: floor * 5, floors: 5, wall: .brick, top: .felt)
            lot.add(-w * 0.12, -d * 0.45, w * 0.56, d * 0.1, height: floor * 1.1, wall: .red, top: .red)
        case .apartmentBlock:
            lot.add(0, d * 0.2, w, d * 0.4, height: floor * 6, floors: 6, wall: isFuture ? .hull : .brick, top: .felt)
            for side in [-1.0, 1.0] {
                lot.add(side * w * 0.36, -d * 0.18, w * 0.28, d * 0.42, height: floor * 5, floors: 5, wall: isFuture ? .plastic : .plaster, top: .felt)
            }
            lot.add(0, d * 0.2, w * 0.2, d * 0.2, height: 2, base: floor * 6, wall: .concrete, top: .felt)
        case .officeTower:
            lot.add(0, 0, w, d, height: floor * 2, floors: 2, wall: .concrete, top: .felt)
            lot.add(0, 0, w * 0.7, d * 0.7, height: floor * 14, base: floor * 2, floors: 14, wall: .glass, top: .felt)
            lot.add(0, 0, w * 0.45, d * 0.45, height: floor * 3, base: floor * 16, floors: 3, wall: .glass, top: .felt)
            lot.round(0, 0, 0.6, height: floor * 3, base: floor * 19, wall: .dark, top: .red)

        case .cantina:
            let size = min(w, d)
            lot.round(0, 0, size * 0.9, height: floor * 1.3, rise: size * 0.24, roof: .dome, floors: 1, wall: .hull, top: .corrugated)
            lot.add(w * 0.34, d * 0.1, w * 0.32, d * 0.5, height: floor, floors: 1, wall: .deck, top: .deck)
            lot.add(0, -size * 0.5, size * 0.4, size * 0.14, height: 1, base: floor, wall: .screen, top: .screen)
        case .securityPost:
            lot.add(-w * 0.14, 0, w * 0.68, d * 0.76, height: floor * 1.4, floors: 1, wall: .deck, top: .deck)
            lot.round(w * 0.34, -d * 0.18, min(w, d) * 0.22, height: floor * 3.4, wall: .deck, top: .deck)
            lot.round(w * 0.34, -d * 0.18, min(w, d) * 0.4, height: floor, rise: 0.8, roof: .dome, base: floor * 3.4, floors: 1, wall: .glass, top: .hull)
        case .medCenter:
            lot.add(0, 0, w, d * 0.42, height: floor * 2, floors: 2, wall: .plastic, top: .hull)
            lot.add(0, 0, w * 0.36, d, height: floor * 2, floors: 2, wall: .plastic, top: .hull)
            lot.round(0, 0, min(w, d) * 0.32, height: 0.6, rise: min(w, d) * 0.12, roof: .dome, base: floor * 2, wall: .glass, top: .glass)
            lot.add(0, -d * 0.46, w * 0.18, d * 0.05, height: 0.6, base: floor, wall: .red, top: .red)
        case .commandCenter:
            let size = min(w, d)
            lot.round(0, 0, size, height: floor * 1.4, floors: 1, wall: .hull, top: .deck)
            lot.round(0, 0, size * 0.34, height: floor * 7, base: floor * 1.4, floors: 7, wall: .hull, top: .deck)
            lot.round(0, 0, size * 0.8, height: floor * 1.2, rise: size * 0.14, roof: .dome, base: floor * 8.4, floors: 1, wall: .glass, top: .hull)
        case .tradeDepot:
            lot.add(0, 0, w, d * 0.7, height: floor * 1.4, rise: d * 0.26, roof: .dome, floors: 1, wall: .hull, top: .corrugated)
            for index in 0..<3 {
                lot.add(-w * 0.3 + Double(index) * w * 0.26, -d * 0.44, w * 0.2, d * 0.12, height: 1.6, wall: .deck, top: .corrugated)
            }
        case .dockingBay:
            lot.round(0, 0, min(w, d), height: 0.8, wall: .deck, top: .deck)
            lot.round(0, 0, min(w, d) * 0.5, height: 0.1, base: 0.8, wall: .gold, top: .gold)
            lot.round(0, 0, min(w, d) * 0.4, height: 1.2, rise: 1, roof: .dome, base: 1.4, wall: .hull, top: .hull)
            lot.add(w * 0.42, d * 0.36, w * 0.12, w * 0.12, height: floor * 4, floors: 4, wall: .hull, top: .screen)
        case .powerPlant:
            for x in [-w * 0.24, w * 0.24] {
                lot.round(x, d * 0.14, min(w, d) * 0.42, height: floor * 3, wall: .concrete, top: .dark)
                lot.round(x, d * 0.14, min(w, d) * 0.34, height: floor, base: floor * 3, wall: .concrete, top: .dark)
            }
            lot.add(0, -d * 0.32, w * 0.8, d * 0.3, height: floor * 1.4, floors: 1, wall: .deck, top: .corrugated)
        case .hydroponicsDome:
            let size = min(w, d)
            lot.round(0, 0, size, height: 1.2, rise: size * 0.36, roof: .dome, wall: .hull, top: .glass)
            lot.add(0, -size * 0.52, size * 0.22, size * 0.16, height: floor, wall: .hull, top: .deck)
        case .repairShop:
            lot.add(-w * 0.1, 0, w * 0.76, d * 0.8, height: floor * 1.5, rise: d * 0.24, roof: .gable, floors: 1, wall: .corrugatedWall, top: .corrugated)
            lot.round(w * 0.4, d * 0.2, min(w, d) * 0.2, height: floor * 2, rise: 0.8, roof: .dome, wall: .deck, top: .hull)
        case .dataArchive:
            lot.add(0, 0, w, d * 0.8, height: floor * 3, wall: .deck, top: .felt)
            for index in 0..<4 {
                lot.add(-w * 0.36 + Double(index) * w * 0.24, -d * 0.41, w * 0.08, 0.3, height: floor * 2.4, base: 0.3, wall: .screen, top: .screen)
            }
        case .capsuleHotel:
            for level in 0..<5 {
                let shift = level.isMultiple(of: 2) ? -w * 0.04 : w * 0.04
                lot.add(shift, 0, w * 0.86, d * 0.66, height: floor * 0.85, base: floor * Double(level), floors: 1, wall: level.isMultiple(of: 2) ? .hull : .plastic, top: .deck)
            }
        case .researchLab:
            lot.add(-w * 0.22, 0, w * 0.5, d * 0.7, height: floor * 2, floors: 2, wall: .plastic, top: .hull)
            lot.round(w * 0.26, 0, min(w, d) * 0.6, height: floor, rise: min(w, d) * 0.26, roof: .dome, floors: 1, wall: .hull, top: .glass)
            lot.round(-w * 0.36, d * 0.2, 0.5, height: floor * 2, base: floor * 2, wall: .dark, top: .red)
        case .commsTower:
            let size = min(w, d)
            lot.add(0, 0, size * 0.7, size * 0.7, height: floor, floors: 1, wall: .deck, top: .deck)
            lot.round(0, 0, size * 0.14, height: floor * 9, base: floor, wall: .hull, top: .deck)
            for (level, share) in [(5.0, 0.55), (7.5, 0.42), (9.2, 0.3)] {
                lot.round(0, 0, size * share, height: 0.4, base: floor * level, wall: .deck, top: .screen)
            }
            lot.round(0, 0, 0.4, height: floor * 2, rise: 1.5, roof: .spire, base: floor * 10, wall: .dark, top: .red)
        }
    }

    /// A nave under a steep roof, a round choir at its end and a square tower with a spire before it.
    private func church(on lot: inout MapSettlementLot, stone: MapSettlementMaterial, roof: MapSettlementMaterial, towerFloors: Double) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        lot.add(0, d * 0.06, d * 0.6, w * 0.5, height: floor * 2, rise: w * 0.3, roof: .gable, floors: 1, turned: true, wall: stone, top: roof)
        lot.round(0, d * 0.34, w * 0.42, height: floor * 1.6, rise: w * 0.2, roof: .spire, floors: 1, wall: stone, top: roof)
        let size = w * 0.34
        lot.add(0, -d * 0.34, size, size, height: floor * towerFloors, floors: Int(towerFloors), wall: stone, top: roof)
        lot.add(0, -d * 0.34, size, size, height: 0.3, rise: size * 2, roof: .spire, base: floor * towerFloors, wall: stone, top: roof)
    }

    /// A curtain wall with a tower at each corner and a gate in front, the keep and a hall inside.
    private func fortress(on lot: inout MapSettlementLot) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        let thickness = 1.6
        let halfW = w / 2 - 3
        let halfD = d / 2 - 3
        lot.add(0, halfD, halfW * 2, thickness, height: 6, wall: .stone, top: .paving)
        for side in [-1.0, 1.0] {
            lot.add(side * halfW, 0, thickness, halfD * 2, height: 6, wall: .stone, top: .paving)
            // The front wall leaves the gate open.
            lot.add(side * (halfW / 2 + 2), -halfD, halfW - 4, thickness, height: 6, wall: .stone, top: .paving)
            lot.tower(side * 4, -halfD, 3.6, height: 8, wall: .stone, top: .slate)
            lot.tower(side * halfW, halfD, 6, height: 11, wall: .stone, top: .slate)
            lot.tower(side * halfW, -halfD, 6, height: 11, wall: .stone, top: .slate)
        }
        lot.add(0, -halfD, 6, thickness, height: 2, base: 4.5, wall: .stone, top: .paving)
        let keep = min(w, d) * 0.3
        lot.add(0, halfD * 0.35, keep, keep, height: floor * 5, rise: keep * 0.35, roof: .hip, floors: 5, wall: .stone, top: .slate)
        lot.tower(keep * 0.5, halfD * 0.35 - keep * 0.5, keep * 0.36, height: floor * 6.4, wall: .stone, top: .slate)
        lot.add(-halfW * 0.6, -halfD * 0.2, halfD * 0.9, halfW * 0.42, height: floor * 1.6, rise: 3, roof: .gable, floors: 1, turned: true, wall: .timber, top: .shingles)
        lot.add(halfW * 0.6, -halfD * 0.3, halfD * 0.7, halfW * 0.36, height: floor, rise: 2.4, roof: .gable, floors: 1, turned: true, wall: .planks, top: .thatch)
    }
}

extension MapSettlementMaterial {
    /// Sheet metal as a wall.
    static let corrugatedWall = MapSettlementMaterial(texture: .corrugated, rgb: 0x8F99A1)
}
