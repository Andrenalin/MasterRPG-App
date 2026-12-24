// @copyright André Trettin

import Foundation

// The mills, the lighthouse, the trades, the public houses and the places of the outskirts and the harbor.

extension MapSettlementPlaceKind {
    /// The materials of an ordinary building of a period.
    private struct Style {
        let wall: MapSettlementMaterial
        let timber: MapSettlementMaterial
        let roof: MapSettlementMaterial
        let wood: MapSettlementMaterial

        init(_ period: MapPeriod) {
            switch period {
            case .fantasy: (wall, timber, roof, wood) = (.stone, .timber, .roofTiles, .planks)
            case .modern: (wall, timber, roof, wood) = (.brick, .plaster, .slate, .concrete)
            case .future: (wall, timber, roof, wood) = (.hull, .plastic, .deck, .deck)
            }
        }
    }

    /// The buildings of the places this file knows; the others are built in `build(on:period:random:)`.
    func buildTrade(on lot: inout MapSettlementLot, period: MapPeriod, random: inout MapGeneratorRandom) {
        let style = Style(period)
        switch self {
        case .mill: watermill(on: &lot, style: style)
        case .windmill: windmill(on: &lot)
        case .lighthouse: lighthouse(on: &lot)
        case .tannery: tannery(on: &lot, style: style, random: &random)
        case .brewery: brewery(on: &lot, style: style)
        case .butcher: butcher(on: &lot, style: style)
        case .carpenter: carpenter(on: &lot, style: style)
        case .granary: granary(on: &lot, style: style)
        case .jail: jail(on: &lot, style: style)
        case .barracks: barracks(on: &lot, style: style)
        case .monastery: monastery(on: &lot, style: style)
        case .theater: theater(on: &lot, style: style)
        case .arena: arena(on: &lot, style: style)
        case .thievesDen: thievesDen(on: &lot, style: style)
        case .fishMarket: fishMarket(on: &lot, style: style, random: &random)
        case .shipyard: shipyard(on: &lot, style: style)
        case .museum: museum(on: &lot, style: style)
        case .cafe: cafe(on: &lot, style: style)
        default: break
        }
    }

    /// The miller's house on the bank, its wheel in the water behind it.
    private func watermill(on lot: inout MapSettlementLot, style: Style) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        lot.add(0, -d * 0.04, w * 0.82, d * 0.72, height: floor * 2.2, rise: d * 0.26, roof: .gable, floors: 2, wall: style.wall, top: .slate)
        lot.add(-w * 0.36, -d * 0.3, w * 0.28, d * 0.34, height: floor, rise: 1.2, roof: .gable, floors: 1, turned: true, wall: style.timber, top: .thatch)
        // The axle to the wheel, and the wheel itself.
        lot.add(0, d * 0.42, 0.6, d * 0.36, height: 0.5, base: 2.7, wall: .darkWood, top: .darkWood)
        lot.add(0, d / 2 + 1.6, 6.4, 1.8, height: 6.4, shape: .wheel, wall: .darkWood, top: .planks)
        for index in 0..<3 {
            lot.round(w * 0.2 + Double(index) * 1.1, -d * 0.46, 1, height: 0.8, rise: 0.4, roof: .dome, wall: .cloth, top: .cloth)
        }
    }

    /// A round tower with a turning cap and four great sails before it.
    private func windmill(on lot: inout MapSettlementLot) {
        let size = min(lot.width, lot.depth) * 0.56
        let floor = MapSettlementHouse.floor
        lot.round(0, 0, size, height: floor * 3.4, floors: 3, wall: .plaster, top: .planks)
        lot.round(0, 0, size * 1.1, height: 0.3, rise: size * 0.55, roof: .spire, base: floor * 3.4, wall: .planks, top: .shingles)
        lot.add(0, size * 0.62, size * 0.55, size * 0.5, height: floor, rise: 1.2, roof: .gable, floors: 1, wall: .planks, top: .thatch)
        lot.sails(0, -size * 0.62, span: size * 2.1, hub: floor * 3.4)
        lot.round(size * 0.75, size * 0.2, 1.1, height: 0.8, rise: 0.4, roof: .dome, wall: .cloth, top: .cloth)
    }

    /// A tall round tower with red bands, a gallery and the lamp under a red cap.
    private func lighthouse(on lot: inout MapSettlementLot) {
        let size = min(lot.width, lot.depth) * 0.48
        lot.round(0, 0, size * 1.5, height: 2.4, wall: .stone, top: .paving)
        lot.round(0, 0, size, height: 15, floors: 4, wall: .white, top: .white)
        for base in [5.0, 10.5] {
            lot.round(0, 0, size * 1.04, height: 2.4, base: base, wall: .red, top: .red)
        }
        lot.round(0, 0, size * 1.35, height: 0.5, base: 15, wall: .stone, top: .paving)
        lot.round(0, 0, size * 0.66, height: 2.4, base: 15.5, wall: .lamp, top: .lamp)
        lot.round(0, 0, size * 0.8, height: 0.2, rise: 2.2, roof: .spire, base: 17.9, wall: .red, top: .red)
    }

    /// Vats in the yard, hides on their racks and a shed.
    private func tannery(on lot: inout MapSettlementLot, style: Style, random: inout MapGeneratorRandom) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        lot.add(-w * 0.24, d * 0.18, w * 0.48, d * 0.55, height: floor * 1.6, rise: d * 0.22, roof: .gable, floors: 1, wall: style.timber, top: .thatch)
        lot.add(w * 0.26, d * 0.26, w * 0.4, d * 0.36, height: floor * 0.9, rise: 1.2, roof: .lean, wall: style.wood, top: .shingles)
        for x in [-0.3, -0.04, 0.22] {
            lot.round(w * x, -d * 0.22, min(w, d) * 0.2, height: 0.8, wall: .planks, top: random.chance(0.5) ? .cattle : .darkWood)
        }
        for index in 0..<2 {
            let x = w * 0.4
            let y = -d * 0.36 + Double(index) * d * 0.24
            lot.fence(from: (x - w * 0.14, y), to: (x + w * 0.08, y))
            lot.add(x - w * 0.03, y, w * 0.13, 0.12, height: 1, base: 0.3, wall: .cattle, top: .cattle)
        }
    }

    private func brewery(on lot: inout MapSettlementLot, style: Style) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        lot.add(-w * 0.1, d * 0.16, w * 0.76, d * 0.56, height: floor * 2, rise: d * 0.24, roof: .gable, floors: 2, wall: style.timber, top: style.roof)
        lot.add(w * 0.34, d * 0.2, 1.8, 1.8, height: floor * 3.6, wall: .brick, top: .dark)
        lot.round(w * 0.3, -d * 0.2, min(w, d) * 0.28, height: 2.2, rise: 1.4, roof: .dome, wall: .copper, top: .copper)
        for index in 0..<6 {
            let x = -w * 0.4 + Double(index % 3) * 1.6
            lot.round(x, -d * 0.24 - Double(index / 3) * 1.6, 1.3, height: 1.2, wall: .darkWood, top: .planks)
        }
    }

    private func butcher(on lot: inout MapSettlementLot, style: Style) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        lot.add(-w * 0.16, d * 0.04, w * 0.6, d * 0.72, height: floor * 2, rise: d * 0.28, roof: .gable, floors: 2, wall: style.timber, top: style.roof)
        lot.add(-w * 0.16, -d * 0.39, w * 0.45, d * 0.16, height: 0.2, rise: 0.6, roof: .lean, base: floor * 0.85, wall: .red, top: .red)
        // The smoke house and the pen behind it.
        lot.add(w * 0.3, d * 0.24, w * 0.24, d * 0.3, height: floor, rise: 1.2, roof: .gable, wall: style.wood, top: .shingles)
        lot.add(w * 0.36, d * 0.3, 0.8, 0.8, height: floor * 1.9, wall: .brick, top: .dark)
        lot.fence(from: (w * 0.16, -d * 0.4), to: (w * 0.46, -d * 0.4))
        lot.fence(from: (w * 0.46, -d * 0.4), to: (w * 0.46, -d * 0.04))
        lot.add(w * 0.32, -d * 0.2, 1.5, 0.8, height: 0.9, base: 0.2, wall: .cattle, top: .cattle)
    }

    private func carpenter(on lot: inout MapSettlementLot, style: Style) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        lot.add(-w * 0.26, d * 0.1, w * 0.44, d * 0.6, height: floor * 2, rise: d * 0.24, roof: .gable, floors: 2, wall: style.timber, top: style.roof)
        // The open workshop.
        for x in [0.04, 0.44] {
            for y in [0.02, 0.42] { lot.round(w * x, d * y, 0.3, height: floor, wall: .darkWood, top: .darkWood) }
        }
        lot.add(w * 0.24, d * 0.22, w * 0.46, d * 0.46, height: 0.2, rise: 1.1, roof: .lean, base: floor, wall: .darkWood, top: .shingles)
        for index in 0..<4 {
            lot.add(w * 0.2, -d * 0.18 - Double(index) * 0.7, w * 0.42, 0.55, height: 0.5, wall: .darkWood, top: .darkWood)
        }
        lot.add(-w * 0.26, -d * 0.34, w * 0.3, d * 0.16, height: 0.7, wall: .lightWood, top: .lightWood)
    }

    /// A barn on short stilts, so that the mice stay out.
    private func granary(on lot: inout MapSettlementLot, style: Style) {
        let w = lot.width
        let d = lot.depth
        for x in [-0.34, 0.0, 0.34] {
            for y in [-0.28, 0.08, 0.42] { lot.round(w * x, d * y, 0.7, height: 1.1, wall: .stone, top: .stone) }
        }
        lot.add(0, d * 0.07, w * 0.86, d * 0.82, height: 5, rise: w * 0.3, roof: .hip, base: 1.1, floors: 2, wall: style.wood, top: .thatch)
        lot.add(0, -d * 0.4, w * 0.24, d * 0.14, height: 0.2, rise: 1, roof: .lean, wall: style.wood, top: style.wood)
        for x in [-0.3, -0.2, 0.28] {
            lot.round(w * x, -d * 0.42, 1, height: 0.7, rise: 0.4, roof: .dome, wall: .cloth, top: .cloth)
        }
    }

    /// A square stone house with turrets and bars, behind a wall.
    private func jail(on lot: inout MapSettlementLot, style: Style) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        lot.add(0, d * 0.1, w * 0.66, d * 0.62, height: floor * 2.4, floors: 2, wall: style.wall, top: .felt)
        for x in [-0.33, 0.33] { lot.round(w * x, -d * 0.2, 2.6, height: floor * 3, rise: 2, roof: .spire, wall: style.wall, top: .slate) }
        for x in [-0.16, 0, 0.16] { lot.add(w * x, -d * 0.22, 1.2, 0.2, height: 1.3, base: floor * 0.8, wall: .dark, top: .dark) }
        for side in [-1.0, 1.0] {
            lot.add(side * w * 0.47, 0, 0.6, d * 0.94, height: 2.6, wall: style.wall, top: .paving)
        }
        lot.add(0, d * 0.47, w * 0.94, 0.6, height: 2.6, wall: style.wall, top: .paving)
        // The stocks before the door.
        lot.add(w * 0.2, -d * 0.36, 1.8, 0.3, height: 0.5, base: 0.8, wall: .darkWood, top: .darkWood)
    }

    /// Long quarters and a drill yard with dummies.
    private func barracks(on lot: inout MapSettlementLot, style: Style) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        lot.add(0, d * 0.26, w, d * 0.36, height: floor * 2, rise: d * 0.16, roof: .hip, floors: 2, wall: style.wall, top: style.roof)
        lot.add(-w * 0.41, -d * 0.12, d * 0.4, w * 0.16, height: floor * 1.3, rise: w * 0.06, roof: .gable, floors: 1, turned: true, wall: style.timber, top: style.roof)
        lot.fence(from: (-w * 0.3, -d * 0.46), to: (w * 0.48, -d * 0.46))
        lot.fence(from: (w * 0.48, -d * 0.46), to: (w * 0.48, d * 0.04))
        for index in 0..<4 {
            let x = -w * 0.1 + Double(index) * w * 0.14
            lot.grave(x, -d * 0.22, isCross: true, height: 1.5, material: .darkWood)
        }
        lot.add(w * 0.32, d * 0.02, 3, 0.5, height: 1.4, wall: .darkWood, top: .corrugated)
    }

    /// A chapel with its bell tower, and a cloister around a garden.
    private func monastery(on lot: inout MapSettlementLot, style: Style) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        // The chapel along the right side.
        lot.add(w * 0.28, d * 0.06, d * 0.72, w * 0.26, height: floor * 2.4, rise: w * 0.14, roof: .gable, floors: 1, turned: true, wall: style.wall, top: .slate)
        lot.add(w * 0.28, -d * 0.36, w * 0.18, w * 0.18, height: floor * 4.5, rise: w * 0.2, roof: .spire, floors: 4, wall: style.wall, top: .slate)
        lot.round(w * 0.28, d * 0.42, w * 0.22, height: floor * 1.8, rise: w * 0.1, roof: .spire, floors: 1, wall: style.wall, top: .slate)
        // The cloister.
        lot.add(-w * 0.17, d * 0.38, w * 0.62, d * 0.18, height: floor * 1.6, rise: d * 0.09, roof: .gable, floors: 2, wall: style.wall, top: style.roof)
        lot.add(-w * 0.17, -d * 0.3, w * 0.62, d * 0.16, height: floor, rise: d * 0.07, roof: .gable, floors: 1, wall: style.wall, top: style.roof)
        lot.add(-w * 0.41, d * 0.04, d * 0.54, w * 0.15, height: floor, rise: w * 0.06, roof: .gable, floors: 1, turned: true, wall: style.wall, top: style.roof)
        lot.add(-w * 0.13, d * 0.04, w * 0.34, d * 0.4, height: 0.15, wall: .greenery, top: .greenery)
        lot.well(at: -w * 0.13, d * 0.04)
    }

    /// Galleries in a ring around the yard, with the stage at the back.
    private func theater(on lot: inout MapSettlementLot, style: Style) {
        let radius = min(lot.width, lot.depth) * 0.38
        let count = 12
        lot.round(0, 0, radius * 1.9, height: 0.15, wall: .sand, top: .sand)
        for index in 0..<count where index != 9 {
            let angle = Double(index) / Double(count) * 2 * .pi
            lot.add(
                cos(angle) * radius, sin(angle) * radius, radius * 0.56, radius * 0.4, height: 7, rise: 1.6, roof: .gable,
                floors: 3, skew: angle + .pi / 2, wall: style.timber, top: style.roof
            )
        }
        lot.add(0, radius * 0.45, radius * 0.9, radius * 0.5, height: 1.2, wall: style.wood, top: .planks)
        for x in [-0.4, 0.4] { lot.round(radius * x, radius * 0.24, 0.35, height: 4.4, wall: .red, top: .red) }
        lot.add(0, radius * 0.45, radius, radius * 0.5, height: 0.2, rise: 1.2, roof: .gable, base: 4.4, wall: .red, top: .red)
    }

    /// Tiers of seats around the sand, with the gate in front.
    private func arena(on lot: inout MapSettlementLot, style: Style) {
        let halfWidth = lot.width / 2 - 2.5
        let halfDepth = lot.depth / 2 - 2.5
        let count = 16
        lot.round(0, 0, min(lot.width, lot.depth) - 10, height: 0.15, wall: .sand, top: .sand)
        for (inset, height) in [(0.0, 7.0), (3.0, 3.6)] {
            let a = halfWidth - inset
            let b = halfDepth - inset
            for index in 0..<count where index != 12 {
                let angle = Double(index) / Double(count) * 2 * .pi
                // The stretch of the ring at this spot: its tangent and its length.
                let tangent = atan2(b * cos(angle), -a * sin(angle))
                let length = hypot(a * sin(angle), b * cos(angle)) * 2 * .pi / Double(count) * 1.05
                lot.add(
                    cos(angle) * a, sin(angle) * b, length, 3, height: height, floors: inset == 0 ? 2 : 0, skew: tangent,
                    wall: style.wall, top: inset == 0 ? .paving : .planks
                )
            }
        }
        for x in [-4.0, 4.0] { lot.round(x, -halfDepth, 3, height: 9, rise: 2.4, roof: .spire, wall: style.wall, top: .roofTiles) }
    }

    /// A crooked house nobody would look at twice, with a hatch to the cellar.
    private func thievesDen(on lot: inout MapSettlementLot, style: Style) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        lot.add(-w * 0.16, d * 0.08, w * 0.62, d * 0.66, height: floor * 1.5, rise: d * 0.22, roof: .gable, floors: 1, skew: 0.09, wall: style.wood, top: .shingles)
        lot.add(w * 0.26, -d * 0.02, w * 0.4, d * 0.5, height: floor, rise: 0.9, roof: .lean, floors: 1, skew: -0.16, wall: style.wood, top: .corrugated)
        lot.add(w * 0.16, -d * 0.38, 1.8, 1.4, height: 0.15, wall: .darkWood, top: .dark)
        for x in [-0.4, -0.28] { lot.add(w * x, -d * 0.36, 0.9, 0.9, height: 0.8, skew: x, wall: .planks, top: .lightWood) }
    }

    /// An open hall with stalls of fish.
    private func fishMarket(on lot: inout MapSettlementLot, style: Style, random: inout MapGeneratorRandom) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        for x in [-0.42, -0.14, 0.14, 0.42] {
            for y in [-0.04, 0.4] { lot.round(w * x, d * y, 0.35, height: floor * 1.2, wall: .darkWood, top: .darkWood) }
        }
        lot.add(0, d * 0.18, w * 0.94, d * 0.54, height: 0.25, rise: d * 0.18, roof: .gable, base: floor * 1.2, wall: style.wood, top: .shingles)
        for x in [-0.3, 0.0, 0.3] {
            lot.add(w * x, -d * 0.28, w * 0.2, d * 0.14, height: 0.9, wall: .planks, top: random.chance(0.5) ? .corrugated : .lightWood)
        }
        for index in 0..<5 {
            lot.round(-w * 0.44 + Double(index) * w * 0.22, -d * 0.44, 1, height: 0.9, wall: .darkWood, top: index.isMultiple(of: 2) ? .slate : .planks)
        }
    }

    /// The shed of the shipwrights, a hull on the slip before it, timber and a crane.
    private func shipyard(on lot: inout MapSettlementLot, style: Style) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        lot.add(-w * 0.08, d * 0.28, w * 0.78, d * 0.34, height: floor * 2, rise: d * 0.14, roof: .gable, floors: 1, wall: style.wood, top: .shingles)
        lot.add(-w * 0.1, -d * 0.14, w * 0.62, d * 0.24, height: 2, shape: .boat, wall: .darkWood, top: .lightWood)
        for x in [-0.3, -0.1, 0.1] { lot.add(w * x, -d * 0.3, 0.3, 0.6, height: 1, wall: .darkWood, top: .darkWood) }
        for index in 0..<3 {
            lot.add(-w * 0.14, -d * 0.4 - Double(index) * 0.7, w * 0.4, 0.5, height: 0.5, wall: .lightWood, top: .lightWood)
        }
        lot.crane(at: w * 0.36, -d * 0.14, reach: -w * 0.26, material: style.wood)
    }

    private func museum(on lot: inout MapSettlementLot, style: Style) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        lot.add(0, d * 0.1, w * 0.56, d * 0.7, height: floor * 2.6, floors: 2, wall: .marble, top: .felt)
        for side in [-1.0, 1.0] {
            lot.add(side * w * 0.39, d * 0.14, w * 0.22, d * 0.56, height: floor * 1.8, rise: d * 0.1, roof: .hip, floors: 2, wall: .marble, top: .slate)
        }
        lot.round(0, d * 0.12, min(w, d) * 0.4, height: 1.2, rise: min(w, d) * 0.18, roof: .dome, base: floor * 2.6, wall: .marble, top: .copper)
        lot.columns(at: -d * 0.32, over: w * 0.46, count: 6, height: floor * 2.3, material: .marble)
        lot.add(0, -d * 0.29, d * 0.1, w * 0.52, height: 0.5, rise: 1.6, roof: .gable, base: floor * 2.3, turned: true, wall: .marble, top: .copper)
    }

    private func cafe(on lot: inout MapSettlementLot, style: Style) {
        let w = lot.width
        let d = lot.depth
        let floor = MapSettlementHouse.floor
        lot.add(0, d * 0.2, w * 0.9, d * 0.52, height: floor * 2, rise: d * 0.2, roof: .hip, floors: 2, wall: style.timber, top: style.roof)
        lot.add(0, -d * 0.11, w * 0.8, d * 0.14, height: 0.2, rise: 0.5, roof: .lean, base: floor * 0.85, wall: .green, top: .green)
        for (index, x) in [-0.3, 0.0, 0.3].enumerated() {
            lot.round(w * x, -d * 0.34, 1.1, height: 0.75, wall: .darkWood, top: .lightWood)
            lot.round(w * x, -d * 0.34, 0.12, height: 2.3, wall: .dark, top: .dark)
            lot.round(w * x, -d * 0.34, 2.1, height: 0.1, rise: 0.5, roof: .spire, base: 2.1, wall: .cloth, top: index == 1 ? .red : .cloth)
        }
    }
}
