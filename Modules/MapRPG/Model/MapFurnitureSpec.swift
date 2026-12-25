// @copyright André Trettin

import Foundation

/// Everything about one kind of furniture that came after the ladder, in one place: its name, how big it is and what it is made of.
struct MapFurnitureSpec {
    var title: LocalizedStringResource
    /// The name a writing model is told.
    var englishName: String
    var symbolName: String
    var size: MapFurnitureSize
    var parts: [MapFurniturePart]
    var isRound = false
    var isTable = false

    fileprivate init(
        _ title: LocalizedStringResource, _ englishName: String, _ symbolName: String, _ width: Double, _ depth: Double,
        _ height: Double, isRound: Bool = false, isTable: Bool = false, _ parts: (Solids) -> [MapFurniturePart]
    ) {
        self.title = title
        self.englishName = englishName
        self.symbolName = symbolName
        size = MapFurnitureSize(width: width, depth: depth, height: height)
        self.parts = parts(Solids(halfWidth: width / 2, halfDepth: depth / 2, height: height))
        self.isRound = isRound
        self.isTable = isTable
    }
}

/// The solids of a piece, measured from its middle. `w`, `d` and `h` are half the width, half the depth and the height.
private struct Solids {
    var halfWidth: Double
    var halfDepth: Double
    var height: Double

    var w: Double { halfWidth }
    var d: Double { halfDepth }
    var h: Double { height }

    func box(_ minX: Double, _ minY: Double, _ maxX: Double, _ maxY: Double, _ base: Double, _ top: Double) -> MapFurniturePart {
        MapFurniturePart(minX: minX, minY: minY, maxX: maxX, maxY: maxY, base: base, top: top)
    }

    /// The whole footprint, shrunk by `inset` on every side.
    func slab(_ base: Double, _ top: Double, inset: Double = 0) -> MapFurniturePart {
        box(-w + inset, -d + inset, w - inset, d - inset, base, top)
    }

    /// A cylinder of `radius` around a point.
    func post(_ x: Double, _ y: Double, radius: Double, _ base: Double, _ top: Double) -> MapFurniturePart {
        MapFurniturePart(minX: x - radius, minY: y - radius, maxX: x + radius, maxY: y + radius, base: base, top: top, isRound: true)
    }

    /// The whole footprint as an ellipse, shrunk by `inset`.
    func disc(_ base: Double, _ top: Double, inset: Double = 0) -> MapFurniturePart {
        MapFurniturePart(minX: -w + inset, minY: -d + inset, maxX: w - inset, maxY: d - inset, base: base, top: top, isRound: true)
    }

    /// Four legs in the corners.
    func legs(_ thickness: Double, inset: Double, _ base: Double, _ top: Double) -> [MapFurniturePart] {
        [-w + inset, w - inset - thickness].flatMap { x in
            [-d + inset, d - inset - thickness].map { y in box(x, y, x + thickness, y + thickness, base, top) }
        }
    }

    /// The wall at the back, `thickness` deep.
    func back(_ thickness: Double, _ base: Double, _ top: Double) -> MapFurniturePart {
        box(-w, -d, w, -d + thickness, base, top)
    }

    /// The two side walls.
    func sides(_ thickness: Double, _ base: Double, _ top: Double) -> [MapFurniturePart] {
        [box(-w, -d, -w + thickness, d, base, top), box(w - thickness, -d, w, d, base, top)]
    }
}

extension MapFurnitureKind {
    /// The spec of a kind added after the ladder; `nil` for the kinds before it, which are described in `MapFurnitureKind` itself.
    var spec: MapFurnitureSpec? {
        switch self {
        case .table, .roundTable, .chair, .bench, .bed, .chest, .bookcase, .counter, .altar, .barrel, .sarcophagus, .throne, .carpet,
             .cupboard, .shelf, .fireplace, .stove, .cauldron, .washstand, .toilet, .bathtub, .step, .strawSack, .childBed,
             .doubleBed, .bunkBed, .canopyBed, .hammock, .cradle, .smallTable, .longTable, .desk, .workbench, .smallRoundTable,
             .stool, .armchair, .wardrobe, .dresser, .wallShelf, .weaponRack, .roundCarpet, .runner, .furRug, .coffer, .largeChest,
             .crate, .keg, .largeBarrel, .ladder:
            nil
        case .anvil, .forge, .grindstone, .loom, .spinningWheel, .lectern, .candelabrum, .statue, .pillar, .well, .trough, .hayBale,
             .armorStand, .cage, .pillory, .woodpile, .brazier:
            fantasySpec
        case .sofa, .coffeeTable, .officeDesk, .officeChair, .filingCabinet, .conferenceTable, .whiteboard, .television,
             .refrigerator, .kitchenUnit, .cooker, .washingMachine, .shower, .sink, .hospitalBed, .operatingTable, .medicineCabinet,
             .locker, .vendingMachine, .poolTable, .barStool, .car, .palletRack, .pallet, .pottedPlant, .piano:
            modernSpec
        case .console, .holoTable, .commandChair, .cryoPod, .medPod, .sleepPod, .reactorCore, .fuelTank, .cargoContainer, .serverRack,
             .hydroponicTray, .foodDispenser, .robot, .teleporter, .holoDisplay, .engine, .turret, .energyCell, .escapePod:
            futureSpec
        case .candle, .wallTorch, .lantern, .floorLamp, .deskLamp, .lightPanel:
            lightSpec
        }
    }

    private var lightSpec: MapFurnitureSpec? {
        switch self {
        case .candle:
            MapFurnitureSpec(LocalizedStringResource("Candle", bundle: .module), "candle", "flame", 0.3, 0.3, 1.1, isRound: true) { s in
                [s.disc(0, 0.04), s.post(0, 0, radius: 0.025, 0.04, 0.95), s.post(0, 0, radius: 0.045, 0.95, s.h)]
            }
        case .wallTorch:
            MapFurnitureSpec(LocalizedStringResource("Wall Torch", bundle: .module), "wall torch", "flame", 0.3, 0.3, 1.9) { s in
                [s.back(0.05, 1.2, 1.5), s.box(-0.03, -s.d + 0.05, 0.03, 0, 1.3, 1.65), s.post(0, 0, radius: 0.07, 1.65, s.h)]
            }
        case .lantern:
            MapFurnitureSpec(LocalizedStringResource("Lantern", bundle: .module), "lantern", "lamp.table", 0.35, 0.35, 0.45, isRound: true) { s in
                [s.disc(0, 0.05), s.disc(0.05, 0.35, inset: 0.05), s.disc(0.35, 0.4), s.post(0, 0, radius: 0.03, 0.4, s.h)]
            }
        case .floorLamp:
            MapFurnitureSpec(LocalizedStringResource("Floor Lamp", bundle: .module), "floor lamp", "lamp.floor", 0.45, 0.45, 1.7, isRound: true) { s in
                [s.disc(0, 0.04, inset: 0.06), s.post(0, 0, radius: 0.02, 0.04, 1.4), s.disc(1.4, s.h)]
            }
        case .deskLamp:
            MapFurnitureSpec(LocalizedStringResource("Desk Lamp", bundle: .module), "desk lamp", "lamp.desk", 0.3, 0.3, 0.5, isRound: true) { s in
                [s.disc(0, 0.03, inset: 0.05), s.post(0, 0, radius: 0.015, 0.03, 0.38), s.disc(0.38, s.h)]
            }
        case .lightPanel:
            MapFurnitureSpec(LocalizedStringResource("Light Panel", bundle: .module), "light panel", "lightbulb", 1.0, 0.15, 2.2) { s in
                [s.slab(1.5, s.h)]
            }
        default:
            nil
        }
    }

    private var fantasySpec: MapFurnitureSpec? {
        switch self {
        case .anvil:
            MapFurnitureSpec(LocalizedStringResource("Anvil", bundle: .module), "anvil", "hammer", 0.7, 0.3, 0.75) { s in
                [s.box(-0.22, -s.d, 0.22, s.d, 0, 0.3), s.box(-0.12, -0.08, 0.12, 0.08, 0.3, 0.55), s.slab(0.55, s.h)]
            }
        case .forge:
            MapFurnitureSpec(LocalizedStringResource("Forge", bundle: .module), "forge", "flame", 1.4, 1.0, 1.8) { s in
                [s.slab(0, 0.8), s.box(-s.w, -s.d, -s.w + 0.15, s.d, 0.8, 0.95), s.box(s.w - 0.15, -s.d, s.w, s.d, 0.8, 0.95),
                 s.back(0.25, 0.8, 1.3), s.box(-0.3, -s.d, 0.3, -s.d + 0.3, 1.3, s.h)]
            }
        case .grindstone:
            MapFurnitureSpec(LocalizedStringResource("Grindstone", bundle: .module), "grindstone", "gear", 0.8, 0.5, 0.95) { s in
                s.sides(0.08, 0, 0.6) + [s.box(-0.1, -0.22, 0.1, 0.22, 0.45, s.h), s.box(-s.w, -0.03, s.w, 0.03, 0.66, 0.72)]
            }
        case .loom:
            MapFurnitureSpec(LocalizedStringResource("Loom", bundle: .module), "loom", "square.grid.3x3", 1.4, 0.8, 1.7) { s in
                s.legs(0.1, inset: 0, 0, s.h) + [s.box(-s.w, -0.05, s.w, 0.05, s.h - 0.1, s.h), s.box(-s.w, -0.05, s.w, 0.05, 0.7, 0.8),
                 s.box(-s.w + 0.15, -0.02, s.w - 0.15, 0.02, 0.8, s.h - 0.1)]
            }
        case .spinningWheel:
            MapFurnitureSpec(LocalizedStringResource("Spinning Wheel", bundle: .module), "spinning wheel", "circle.dashed", 0.9, 0.4, 1.0) { s in
                [s.box(-s.w, -0.12, s.w, 0.12, 0.35, 0.42), s.box(-0.35, -0.03, 0.15, 0.03, 0.42, s.h),
                 s.box(0.28, -0.05, 0.38, 0.05, 0.42, 0.75)] + s.legs(0.05, inset: 0.05, 0, 0.35)
            }
        case .lectern:
            MapFurnitureSpec(LocalizedStringResource("Lectern", bundle: .module), "lectern", "book", 0.6, 0.5, 1.2) { s in
                [s.slab(0, 0.06, inset: 0.05), s.box(-0.07, -0.07, 0.07, 0.07, 0.06, 1.05), s.slab(1.05, 1.12), s.back(0.08, 1.12, s.h)]
            }
        case .candelabrum:
            MapFurnitureSpec(LocalizedStringResource("Candelabrum", bundle: .module), "candelabrum", "flame", 0.45, 0.45, 1.6, isRound: true) { s in
                [s.disc(0, 0.05), s.post(0, 0, radius: 0.03, 0.05, 1.35), s.box(-s.w, -0.02, s.w, 0.02, 1.32, 1.36),
                 s.post(-0.18, 0, radius: 0.03, 1.36, 1.52), s.post(0, 0, radius: 0.03, 1.36, s.h), s.post(0.18, 0, radius: 0.03, 1.36, 1.52)]
            }
        case .statue:
            MapFurnitureSpec(LocalizedStringResource("Statue", bundle: .module), "statue", "figure.stand", 0.8, 0.8, 2.2) { s in
                [s.slab(0, 0.5), s.box(-0.2, -0.13, 0.2, 0.13, 0.5, 1.2), s.box(-0.3, -0.16, 0.3, 0.16, 1.2, 1.85), s.post(0, 0, radius: 0.16, 1.85, s.h)]
            }
        case .pillar:
            MapFurnitureSpec(LocalizedStringResource("Pillar", bundle: .module), "pillar", "building.columns", 0.7, 0.7, 2.6, isRound: true) { s in
                [s.disc(0, 0.2), s.disc(0.2, s.h - 0.2, inset: 0.08), s.disc(s.h - 0.2, s.h)]
            }
        case .well:
            MapFurnitureSpec(LocalizedStringResource("Well", bundle: .module), "well", "drop.circle", 1.4, 1.4, 2.0, isRound: true) { s in
                // The wall of the well as a ring of blocks, and the beam over it.
                let ring = (0..<10).map { index in
                    let turn = Double(index) / 10 * 2 * .pi
                    return s.post(cos(turn) * 0.55, sin(turn) * 0.55, radius: 0.15, 0, 0.8)
                }
                return ring + [s.box(-0.68, -0.05, -0.58, 0.05, 0.8, 1.9), s.box(0.58, -0.05, 0.68, 0.05, 0.8, 1.9), s.box(-0.7, -0.06, 0.7, 0.06, 1.9, s.h)]
            }
        case .trough:
            MapFurnitureSpec(LocalizedStringResource("Trough", bundle: .module), "trough", "rectangle", 1.6, 0.5, 0.5) { s in
                [s.slab(0.1, 0.18), s.back(0.06, 0.18, s.h), s.box(-s.w, s.d - 0.06, s.w, s.d, 0.18, s.h)] + s.sides(0.06, 0, s.h)
            }
        case .hayBale:
            MapFurnitureSpec(LocalizedStringResource("Hay Bale", bundle: .module), "hay bale", "shippingbox", 1.1, 0.6, 0.55) { s in
                [s.slab(0, s.h)]
            }
        case .armorStand:
            MapFurnitureSpec(LocalizedStringResource("Armor Stand", bundle: .module), "armor stand", "figure.stand", 0.6, 0.5, 1.8) { s in
                [s.slab(0, 0.05, inset: 0.05), s.post(0, 0, radius: 0.04, 0.05, 1.0), s.box(-0.24, -0.14, 0.24, 0.14, 1.0, 1.45),
                 s.box(-s.w, -0.08, s.w, 0.08, 1.45, 1.55), s.post(0, 0, radius: 0.13, 1.55, s.h)]
            }
        case .cage:
            MapFurnitureSpec(LocalizedStringResource("Cage", bundle: .module), "cage", "squareshape.split.3x3", 1.2, 1.2, 1.6) { s in
                var parts = [s.slab(0, 0.1), s.slab(s.h - 0.08, s.h)]
                for step in 0...5 {
                    let place = -s.w + Double(step) * (1.2 - 0.05) / 5
                    parts.append(s.box(place, -s.d, place + 0.05, -s.d + 0.05, 0.1, s.h - 0.08))
                    parts.append(s.box(place, s.d - 0.05, place + 0.05, s.d, 0.1, s.h - 0.08))
                    if step > 0, step < 5 {
                        parts.append(s.box(-s.w, place, -s.w + 0.05, place + 0.05, 0.1, s.h - 0.08))
                        parts.append(s.box(s.w - 0.05, place, s.w, place + 0.05, 0.1, s.h - 0.08))
                    }
                }
                return parts
            }
        case .pillory:
            MapFurnitureSpec(LocalizedStringResource("Pillory", bundle: .module), "pillory", "lock", 1.4, 0.6, 1.5) { s in
                [s.box(-s.w, -0.08, -s.w + 0.12, 0.08, 0, s.h), s.box(s.w - 0.12, -0.08, s.w, 0.08, 0, s.h),
                 s.box(-s.w, -0.05, s.w, 0.05, 1.0, 1.35), s.slab(0, 0.08)]
            }
        case .woodpile:
            MapFurnitureSpec(LocalizedStringResource("Woodpile", bundle: .module), "woodpile", "square.stack.3d.up", 1.4, 0.5, 0.9) { s in
                [s.slab(0, 0.3), s.box(-s.w + 0.1, -s.d, s.w - 0.1, s.d, 0.3, 0.6), s.box(-s.w + 0.25, -s.d, s.w - 0.3, s.d, 0.6, s.h)]
            }
        case .brazier:
            MapFurnitureSpec(LocalizedStringResource("Brazier", bundle: .module), "brazier", "flame", 0.6, 0.6, 1.0, isRound: true) { s in
                [s.post(-0.15, -0.1, radius: 0.03, 0, 0.7), s.post(0.15, -0.1, radius: 0.03, 0, 0.7), s.post(0, 0.17, radius: 0.03, 0, 0.7),
                 s.disc(0.7, 0.9), s.disc(0.9, s.h, inset: 0.1)]
            }
        default:
            nil
        }
    }

    private var modernSpec: MapFurnitureSpec? {
        switch self {
        case .sofa:
            MapFurnitureSpec(LocalizedStringResource("Sofa", bundle: .module), "sofa", "sofa", 2.0, 0.9, 0.85) { s in
                [s.slab(0.05, 0.42, inset: 0.02), s.back(0.22, 0.42, s.h), s.box(-s.w, -s.d + 0.22, -s.w + 0.2, s.d, 0.42, 0.62),
                 s.box(s.w - 0.2, -s.d + 0.22, s.w, s.d, 0.42, 0.62)]
            }
        case .coffeeTable:
            MapFurnitureSpec(LocalizedStringResource("Coffee Table", bundle: .module), "coffee table", "table.furniture", 1.1, 0.6, 0.45, isTable: true) { s in
                [s.slab(0.4, s.h)] + s.legs(0.05, inset: 0.05, 0, 0.4)
            }
        case .officeDesk:
            MapFurnitureSpec(LocalizedStringResource("Office Desk", bundle: .module), "office desk", "desktopcomputer", 1.6, 0.8, 1.2, isTable: true) { s in
                s.sides(0.05, 0, 0.72) + [s.slab(0.72, 0.76), s.box(-0.1, -s.d + 0.15, 0.1, -s.d + 0.25, 0.76, 0.85),
                 s.box(-0.32, -s.d + 0.17, 0.32, -s.d + 0.22, 0.85, s.h), s.box(-0.25, 0.05, 0.25, 0.25, 0.76, 0.78)]
            }
        case .officeChair:
            MapFurnitureSpec(LocalizedStringResource("Office Chair", bundle: .module), "office chair", "chair", 0.6, 0.6, 1.1) { s in
                [s.disc(0, 0.06, inset: 0.05), s.post(0, 0, radius: 0.04, 0.06, 0.45), s.slab(0.45, 0.53, inset: 0.07),
                 s.box(-0.22, -s.d + 0.04, 0.22, -s.d + 0.12, 0.53, s.h)]
            }
        case .filingCabinet:
            MapFurnitureSpec(LocalizedStringResource("Filing Cabinet", bundle: .module), "filing cabinet", "cabinet", 0.5, 0.6, 1.35) { s in
                [s.slab(0, 0.44), s.slab(0.45, 0.89), s.slab(0.9, s.h)]
            }
        case .conferenceTable:
            MapFurnitureSpec(LocalizedStringResource("Conference Table", bundle: .module), "conference table", "table.furniture", 3.2, 1.3, 0.75, isTable: true) { s in
                [s.slab(0.68, s.h), s.box(-s.w + 0.4, -0.2, -s.w + 0.7, 0.2, 0, 0.68), s.box(s.w - 0.7, -0.2, s.w - 0.4, 0.2, 0, 0.68)]
            }
        case .whiteboard:
            MapFurnitureSpec(LocalizedStringResource("Whiteboard", bundle: .module), "whiteboard", "rectangle.inset.filled", 1.8, 0.5, 1.9) { s in
                [s.box(-s.w, -0.03, -s.w + 0.05, 0.03, 0, s.h), s.box(s.w - 0.05, -0.03, s.w, 0.03, 0, s.h),
                 s.box(-s.w + 0.05, -0.02, s.w - 0.05, 0.02, 0.85, s.h), s.box(-s.w, -s.d, -s.w + 0.05, s.d, 0, 0.05),
                 s.box(s.w - 0.05, -s.d, s.w, s.d, 0, 0.05)]
            }
        case .television:
            MapFurnitureSpec(LocalizedStringResource("Television", bundle: .module), "television", "tv", 1.4, 0.4, 1.3) { s in
                [s.slab(0, 0.45), s.box(-0.15, -0.08, 0.15, 0.08, 0.45, 0.55), s.box(-s.w + 0.1, -0.03, s.w - 0.1, 0.03, 0.55, s.h)]
            }
        case .refrigerator:
            MapFurnitureSpec(LocalizedStringResource("Refrigerator", bundle: .module), "refrigerator", "refrigerator", 0.7, 0.7, 1.85) { s in
                [s.box(-s.w, -s.d, s.w, s.d - 0.04, 0, 1.15), s.box(-s.w, -s.d, s.w, s.d - 0.04, 1.17, s.h),
                 s.box(s.w - 0.1, s.d - 0.04, s.w - 0.06, s.d, 0.6, 1.1)]
            }
        case .kitchenUnit:
            MapFurnitureSpec(LocalizedStringResource("Kitchen Unit", bundle: .module), "kitchen unit with a sink", "sink", 2.0, 0.6, 1.2) { s in
                [s.slab(0.1, 0.86, inset: 0.02), s.slab(0, 0.1, inset: 0.05), s.slab(0.86, 0.9),
                 s.box(-0.04, -s.d + 0.05, 0.04, -s.d + 0.1, 0.9, s.h), s.box(-0.04, -s.d + 0.1, 0.04, -s.d + 0.25, s.h - 0.05, s.h)]
            }
        case .cooker:
            MapFurnitureSpec(LocalizedStringResource("Cooker", bundle: .module), "cooker", "stove", 0.6, 0.6, 0.95) { s in
                [s.slab(0, 0.9), s.post(-0.14, -0.13, radius: 0.09, 0.9, 0.93), s.post(0.14, -0.13, radius: 0.09, 0.9, 0.93),
                 s.post(-0.14, 0.14, radius: 0.09, 0.9, 0.93), s.post(0.14, 0.14, radius: 0.09, 0.9, 0.93), s.back(0.04, 0.9, s.h)]
            }
        case .washingMachine:
            MapFurnitureSpec(LocalizedStringResource("Washing Machine", bundle: .module), "washing machine", "washer", 0.6, 0.6, 0.9) { s in
                [s.slab(0, s.h - 0.05), s.slab(s.h - 0.05, s.h, inset: 0.01)]
            }
        case .shower:
            MapFurnitureSpec(LocalizedStringResource("Shower", bundle: .module), "shower", "shower", 0.9, 0.9, 2.1) { s in
                [s.slab(0, 0.08), s.back(0.04, 0.08, s.h), s.box(-s.w, -s.d + 0.04, -s.w + 0.04, s.d, 0.08, s.h),
                 s.box(-0.03, -s.d + 0.04, 0.03, -s.d + 0.25, s.h - 0.12, s.h - 0.08), s.post(0, -s.d + 0.25, radius: 0.09, s.h - 0.16, s.h - 0.12)]
            }
        case .sink:
            MapFurnitureSpec(LocalizedStringResource("Sink", bundle: .module), "sink", "sink", 0.6, 0.45, 1.05) { s in
                [s.box(-0.08, -s.d, 0.08, -s.d + 0.15, 0, 0.78), s.disc(0.78, 0.9), s.box(-0.02, -s.d, 0.02, -s.d + 0.12, 0.9, s.h)]
            }
        case .hospitalBed:
            MapFurnitureSpec(LocalizedStringResource("Hospital Bed", bundle: .module), "hospital bed", "bed.double", 1.0, 2.1, 1.1) { s in
                s.legs(0.06, inset: 0.03, 0, 0.45) + [s.slab(0.45, 0.55, inset: 0.02), s.slab(0.55, 0.68, inset: 0.08),
                 s.box(-s.w + 0.18, -s.d + 0.12, s.w - 0.18, -s.d + 0.5, 0.68, 0.76), s.back(0.05, 0.55, s.h),
                 s.box(-s.w, s.d - 0.05, s.w, s.d, 0.55, 0.85)]
            }
        case .operatingTable:
            MapFurnitureSpec(LocalizedStringResource("Operating Table", bundle: .module), "operating table", "cross.case", 0.8, 2.0, 0.95) { s in
                [s.box(-0.3, -0.4, 0.3, 0.4, 0, 0.1), s.box(-0.13, -0.13, 0.13, 0.13, 0.1, 0.8), s.slab(0.8, s.h)]
            }
        case .medicineCabinet:
            MapFurnitureSpec(LocalizedStringResource("Medicine Cabinet", bundle: .module), "medicine cabinet", "cross.case", 0.9, 0.45, 1.8) { s in
                [s.slab(0, 0.85), s.slab(0.9, s.h, inset: 0.02)]
            }
        case .locker:
            MapFurnitureSpec(LocalizedStringResource("Locker", bundle: .module), "row of lockers", "lock.rectangle.stack", 1.2, 0.5, 1.9) { s in
                (0..<3).map { index in
                    let low = -s.w + Double(index) * 0.4
                    return s.box(low + 0.01, -s.d, low + 0.39, s.d, 0.05, s.h)
                }
            }
        case .vendingMachine:
            MapFurnitureSpec(LocalizedStringResource("Vending Machine", bundle: .module), "vending machine", "takeoutbag.and.cup.and.straw", 0.9, 0.8, 1.85) { s in
                [s.slab(0, 0.5), s.box(-s.w, -s.d, s.w, s.d - 0.08, 0.5, s.h - 0.15), s.box(s.w - 0.25, s.d - 0.08, s.w, s.d, 0.5, s.h - 0.15),
                 s.slab(s.h - 0.15, s.h)]
            }
        case .poolTable:
            MapFurnitureSpec(LocalizedStringResource("Pool Table", bundle: .module), "pool table", "circle.grid.3x3", 1.5, 2.6, 0.85) { s in
                s.legs(0.18, inset: 0.05, 0, 0.6) + [s.slab(0.6, 0.78), s.back(0.12, 0.78, s.h), s.box(-s.w, s.d - 0.12, s.w, s.d, 0.78, s.h)]
                    + s.sides(0.12, 0.78, s.h)
            }
        case .barStool:
            MapFurnitureSpec(LocalizedStringResource("Bar Stool", bundle: .module), "bar stool", "chair", 0.4, 0.4, 0.8, isRound: true) { s in
                [s.disc(0, 0.04, inset: 0.02), s.post(0, 0, radius: 0.03, 0.04, 0.72), s.disc(0.72, s.h, inset: 0.02)]
            }
        case .car:
            MapFurnitureSpec(LocalizedStringResource("Car", bundle: .module), "car", "car", 1.8, 4.4, 1.5) { s in
                let wheels = [-s.w, s.w - 0.25].flatMap { x in
                    [-s.d + 0.5, s.d - 1.2].map { y in s.box(x, y, x + 0.25, y + 0.7, 0, 0.6) }
                }
                return wheels + [s.slab(0.3, 0.85, inset: 0.05), s.box(-s.w + 0.15, -0.8, s.w - 0.15, 1.2, 0.85, s.h)]
            }
        case .palletRack:
            MapFurnitureSpec(LocalizedStringResource("Pallet Rack", bundle: .module), "pallet rack", "square.stack.3d.up", 2.7, 1.1, 2.6) { s in
                s.legs(0.1, inset: 0, 0, s.h) + [s.slab(0.15, 0.22), s.slab(1.2, 1.28), s.slab(2.25, 2.33),
                 s.box(-s.w + 0.2, -0.35, -0.2, 0.35, 0.22, 0.9), s.box(0.15, -0.4, s.w - 0.25, 0.4, 1.28, 1.95)]
            }
        case .pallet:
            MapFurnitureSpec(LocalizedStringResource("Loaded Pallet", bundle: .module), "loaded pallet", "shippingbox", 1.2, 1.0, 1.1) { s in
                [s.slab(0, 0.14), s.box(-s.w + 0.05, -s.d + 0.05, -0.02, s.d - 0.05, 0.14, 0.75), s.box(0.02, -s.d + 0.05, s.w - 0.05, s.d - 0.05, 0.14, 0.65),
                 s.box(-0.4, -0.3, 0.3, 0.3, 0.75, s.h)]
            }
        case .pottedPlant:
            MapFurnitureSpec(LocalizedStringResource("Potted Plant", bundle: .module), "potted plant", "leaf", 0.6, 0.6, 1.3, isRound: true) { s in
                [s.disc(0, 0.4, inset: 0.12), s.post(0, 0, radius: 0.03, 0.4, 0.7), s.disc(0.7, 1.1), s.disc(1.1, s.h, inset: 0.12)]
            }
        case .piano:
            MapFurnitureSpec(LocalizedStringResource("Piano", bundle: .module), "piano", "pianokeys", 1.5, 0.7, 1.25) { s in
                [s.box(-s.w, -s.d, s.w, 0, 0, s.h), s.box(-s.w, 0, s.w, s.d, 0.62, 0.75), s.box(-s.w, 0, -s.w + 0.08, s.d, 0, 0.62),
                 s.box(s.w - 0.08, 0, s.w, s.d, 0, 0.62)]
            }
        default:
            nil
        }
    }

    private var futureSpec: MapFurnitureSpec? {
        switch self {
        case .console:
            MapFurnitureSpec(LocalizedStringResource("Console", bundle: .module), "control console", "slider.horizontal.3", 1.6, 0.8, 1.25) { s in
                [s.box(-s.w + 0.1, -s.d, s.w - 0.1, -s.d + 0.4, 0, 0.8), s.slab(0.8, 0.9), s.back(0.12, 0.9, s.h)] + s.sides(0.08, 0.9, 1.0)
            }
        case .holoTable:
            MapFurnitureSpec(LocalizedStringResource("Holo Table", bundle: .module), "holographic table", "circle.hexagongrid", 2.0, 2.0, 1.0, isRound: true, isTable: true) { s in
                [s.disc(0, 0.12, inset: 0.3), s.disc(0.12, 0.75, inset: 0.6), s.disc(0.75, 0.9), s.disc(0.9, s.h, inset: 0.35)]
            }
        case .commandChair:
            MapFurnitureSpec(LocalizedStringResource("Command Chair", bundle: .module), "command chair", "chair.lounge", 0.9, 0.9, 1.4) { s in
                [s.disc(0, 0.12, inset: 0.1), s.post(0, 0, radius: 0.1, 0.12, 0.45), s.slab(0.45, 0.6, inset: 0.12),
                 s.box(-0.3, -s.d + 0.05, 0.3, -s.d + 0.2, 0.6, s.h)] + s.sides(0.12, 0.6, 0.75)
            }
        case .cryoPod:
            MapFurnitureSpec(LocalizedStringResource("Cryo Pod", bundle: .module), "cryo pod", "snowflake", 1.0, 2.3, 1.1) { s in
                [s.slab(0, 0.55), s.disc(0.55, 0.9, inset: 0.08), s.disc(0.9, s.h, inset: 0.22), s.back(0.3, 0.55, s.h)]
            }
        case .medPod:
            MapFurnitureSpec(LocalizedStringResource("Med Pod", bundle: .module), "medical pod", "cross.case", 1.1, 2.2, 1.6) { s in
                [s.slab(0, 0.65), s.slab(0.65, 0.78, inset: 0.12), s.back(0.3, 0.65, s.h),
                 s.box(-s.w, -s.d + 0.3, -s.w + 0.08, -0.2, 0.65, 1.3), s.box(s.w - 0.08, -s.d + 0.3, s.w, -0.2, 0.65, 1.3),
                 s.box(-s.w, -s.d + 0.3, s.w, -0.2, 1.3, 1.4)]
            }
        case .sleepPod:
            MapFurnitureSpec(LocalizedStringResource("Sleep Pod", bundle: .module), "sleep pod", "bed.double", 1.1, 2.2, 1.5) { s in
                [s.slab(0, 0.35), s.slab(0.35, 0.48, inset: 0.1), s.back(0.12, 0.35, s.h), s.box(-s.w, s.d - 0.12, s.w, s.d, 0.35, s.h),
                 s.box(-s.w, -s.d, -s.w + 0.1, s.d, 0.35, s.h), s.slab(s.h - 0.15, s.h)]
            }
        case .reactorCore:
            MapFurnitureSpec(LocalizedStringResource("Reactor Core", bundle: .module), "reactor core", "atom", 2.4, 2.4, 2.8, isRound: true) { s in
                [s.disc(0, 0.35), s.disc(0.35, 0.9, inset: 0.45), s.disc(0.9, 1.15, inset: 0.25), s.disc(1.15, 1.8, inset: 0.45),
                 s.disc(1.8, 2.05, inset: 0.25), s.disc(2.05, 2.5, inset: 0.45), s.disc(2.5, s.h, inset: 0.15)]
            }
        case .fuelTank:
            MapFurnitureSpec(LocalizedStringResource("Fuel Tank", bundle: .module), "fuel tank", "cylinder", 1.2, 1.2, 2.0, isRound: true) { s in
                [s.disc(0, 0.15, inset: 0.15), s.disc(0.15, 1.75), s.disc(1.75, 1.9, inset: 0.15), s.disc(1.9, s.h, inset: 0.45)]
            }
        case .cargoContainer:
            MapFurnitureSpec(LocalizedStringResource("Cargo Container", bundle: .module), "cargo container", "shippingbox", 1.2, 2.4, 1.3) { s in
                [s.slab(0.08, s.h - 0.08, inset: 0.04), s.slab(0, 0.08), s.slab(s.h - 0.08, s.h)]
            }
        case .serverRack:
            MapFurnitureSpec(LocalizedStringResource("Server Rack", bundle: .module), "server rack", "server.rack", 0.6, 1.0, 2.0) { s in
                [s.slab(0, 0.05)] + (0..<6).map { index in
                    let base = 0.07 + Double(index) * 0.32
                    return s.slab(base, base + 0.29, inset: 0.02)
                }
            }
        case .hydroponicTray:
            MapFurnitureSpec(LocalizedStringResource("Hydroponic Tray", bundle: .module), "hydroponic tray", "leaf", 2.0, 0.8, 1.2) { s in
                s.legs(0.07, inset: 0, 0, 0.7) + [s.slab(0.7, 0.85)] + (0..<5).map { index in
                    s.post(-s.w + 0.25 + Double(index) * 0.375, 0, radius: 0.15, 0.85, index.isMultiple(of: 2) ? s.h : 1.05)
                }
            }
        case .foodDispenser:
            MapFurnitureSpec(LocalizedStringResource("Food Dispenser", bundle: .module), "food dispenser", "fork.knife", 1.0, 0.5, 1.7) { s in
                [s.slab(0, 0.9), s.back(0.25, 0.9, 1.3), s.slab(1.3, s.h)]
            }
        case .robot:
            MapFurnitureSpec(LocalizedStringResource("Robot", bundle: .module), "service robot", "figure.stand", 0.7, 0.6, 1.6) { s in
                [s.box(-0.25, -0.2, -0.07, 0.2, 0, 0.6), s.box(0.07, -0.2, 0.25, 0.2, 0, 0.6), s.box(-0.28, -0.2, 0.28, 0.2, 0.6, 1.25),
                 s.box(-s.w, -0.08, -0.28, 0.08, 0.7, 1.2), s.box(0.28, -0.08, s.w, 0.08, 0.7, 1.2), s.post(0, 0, radius: 0.16, 1.28, s.h)]
            }
        case .teleporter:
            MapFurnitureSpec(LocalizedStringResource("Teleporter Pad", bundle: .module), "teleporter pad", "circle.circle", 2.0, 2.0, 0.25, isRound: true) { s in
                [s.disc(0, 0.15), s.disc(0.15, 0.2, inset: 0.25), s.disc(0.2, s.h, inset: 0.55)]
            }
        case .holoDisplay:
            MapFurnitureSpec(LocalizedStringResource("Wall Display", bundle: .module), "wall display", "display", 2.0, 0.15, 2.0) { s in
                [s.slab(0.9, s.h), s.box(-0.3, -s.d, 0.3, s.d, 0.82, 0.9)]
            }
        case .engine:
            MapFurnitureSpec(LocalizedStringResource("Engine", bundle: .module), "engine block", "engine.combustion", 1.6, 2.8, 1.7) { s in
                [s.slab(0, 0.3), s.slab(0.3, 1.0, inset: 0.2), s.post(0, -0.7, radius: 0.55, 1.0, s.h), s.post(0, 0.7, radius: 0.55, 1.0, s.h),
                 s.box(-0.12, -0.7, 0.12, 0.7, 1.15, 1.45)]
            }
        case .turret:
            MapFurnitureSpec(LocalizedStringResource("Defence Turret", bundle: .module), "defence turret", "scope", 1.0, 1.4, 1.2) { s in
                [s.post(0, -0.2, radius: 0.45, 0, 0.35), s.post(0, -0.2, radius: 0.2, 0.35, 0.75), s.box(-0.3, -s.d + 0.15, 0.3, 0.15, 0.75, s.h),
                 s.box(-0.2, 0.15, -0.1, s.d, 0.9, 1.0), s.box(0.1, 0.15, 0.2, s.d, 0.9, 1.0)]
            }
        case .energyCell:
            MapFurnitureSpec(LocalizedStringResource("Energy Cell", bundle: .module), "energy cell", "battery.100percent", 0.5, 0.5, 0.9, isRound: true) { s in
                [s.disc(0, 0.12), s.disc(0.12, 0.72, inset: 0.06), s.disc(0.72, 0.84), s.disc(0.84, s.h, inset: 0.15)]
            }
        case .escapePod:
            MapFurnitureSpec(LocalizedStringResource("Escape Pod", bundle: .module), "escape pod", "arrow.up.forward.circle", 1.8, 2.4, 1.9) { s in
                [s.disc(0, 0.5), s.disc(0.5, 1.3, inset: 0.08), s.disc(1.3, 1.65, inset: 0.28), s.disc(1.65, s.h, inset: 0.55),
                 s.box(-0.45, s.d - 0.2, 0.45, s.d, 0.2, 1.2)]
            }
        default:
            nil
        }
    }
}
