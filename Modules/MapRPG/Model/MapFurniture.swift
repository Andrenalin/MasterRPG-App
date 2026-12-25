// @copyright André Trettin

import CoreGraphics
import Foundation

/// What a piece of furniture is. The raw value is saved in the database (`RPGMapEntry.furnitureKind`), so never renumber a
/// case; 0 is no furniture.
public enum MapFurnitureKind: Int, CaseIterable, Identifiable, Codable, Sendable {
    case table = 1, roundTable, chair, bench, bed, chest, bookcase, counter, altar, barrel, sarcophagus, throne
    case carpet, cupboard, shelf, fireplace, stove, cauldron, washstand, toilet, bathtub
    /// One tread of a staircase: a slab as high as the step it makes, on the scale of its own entry.
    case step
    /// Variants of the first kinds. They were added later, so they follow the step.
    case strawSack, childBed, doubleBed, bunkBed, canopyBed, hammock, cradle
    case smallTable, longTable, desk, workbench, smallRoundTable
    case stool, armchair
    case wardrobe, dresser, wallShelf, weaponRack
    case roundCarpet, runner, furRug
    case coffer, largeChest, crate, keg, largeBarrel
    /// A ladder against a wall, as high as the room, for the generator's stairs that are a ladder.
    case ladder
    /// The pieces that came after the ladder are described in `MapFurnitureSpec`. More of the old time.
    case anvil, forge, grindstone, loom, spinningWheel, lectern, candelabrum, statue, pillar, well, trough, hayBale
    case armorStand, cage, pillory, woodpile, brazier
    /// Of the present day.
    case sofa, coffeeTable, officeDesk, officeChair, filingCabinet, conferenceTable, whiteboard, television
    case refrigerator, kitchenUnit, cooker, washingMachine, shower, sink, hospitalBed, operatingTable, medicineCabinet
    case locker, vendingMachine, poolTable, barStool, car, palletRack, pallet, pottedPlant, piano
    /// Of the future.
    case console, holoTable, commandChair, cryoPod, medPod, sleepPod, reactorCore, fuelTank, cargoContainer, serverRack
    case hydroponicTray, foodDispenser, robot, teleporter, holoDisplay, engine, turret, energyCell, escapePod
    /// Lights, which came after all of the above: what they shine is in `lightMeters`.
    case candle, wallTorch, lantern, floorLamp, deskLamp, lightPanel

    public var id: Int { rawValue }

    public var title: LocalizedStringResource {
        switch self {
        case .table: LocalizedStringResource("Table", bundle: .module)
        case .roundTable: LocalizedStringResource("Round Table", bundle: .module)
        case .chair: LocalizedStringResource("Chair", bundle: .module)
        case .bench: LocalizedStringResource("Bench", bundle: .module)
        case .bed: LocalizedStringResource("Bed", bundle: .module)
        case .chest: LocalizedStringResource("Chest", bundle: .module)
        case .bookcase: LocalizedStringResource("Bookcase", bundle: .module)
        case .counter: LocalizedStringResource("Counter", bundle: .module)
        case .altar: LocalizedStringResource("Altar", bundle: .module)
        case .barrel: LocalizedStringResource("Barrel", bundle: .module)
        case .sarcophagus: LocalizedStringResource("Sarcophagus", bundle: .module)
        case .throne: LocalizedStringResource("Throne", bundle: .module)
        case .carpet: LocalizedStringResource("Carpet", bundle: .module)
        case .cupboard: LocalizedStringResource("Cupboard", bundle: .module)
        case .shelf: LocalizedStringResource("Shelf", bundle: .module)
        case .fireplace: LocalizedStringResource("Fireplace", bundle: .module)
        case .stove: LocalizedStringResource("Stove", bundle: .module)
        case .cauldron: LocalizedStringResource("Cauldron", bundle: .module)
        case .washstand: LocalizedStringResource("Washstand", bundle: .module)
        case .toilet: LocalizedStringResource("Toilet", bundle: .module)
        case .bathtub: LocalizedStringResource("Bathtub", bundle: .module)
        case .step: LocalizedStringResource("Step", bundle: .module)
        case .strawSack: LocalizedStringResource("Straw Sack", bundle: .module)
        case .childBed: LocalizedStringResource("Child's Bed", bundle: .module)
        case .doubleBed: LocalizedStringResource("Double Bed", bundle: .module)
        case .bunkBed: LocalizedStringResource("Bunk Bed", bundle: .module)
        case .canopyBed: LocalizedStringResource("Canopy Bed", bundle: .module)
        case .hammock: LocalizedStringResource("Hammock", bundle: .module)
        case .cradle: LocalizedStringResource("Cradle", bundle: .module)
        case .smallTable: LocalizedStringResource("Small Table", bundle: .module)
        case .longTable: LocalizedStringResource("Long Table", bundle: .module)
        case .desk: LocalizedStringResource("Writing Desk", bundle: .module)
        case .workbench: LocalizedStringResource("Workbench", bundle: .module)
        case .smallRoundTable: LocalizedStringResource("Small Round Table", bundle: .module)
        case .stool: LocalizedStringResource("Stool", bundle: .module)
        case .armchair: LocalizedStringResource("Armchair", bundle: .module)
        case .wardrobe: LocalizedStringResource("Wardrobe", bundle: .module)
        case .dresser: LocalizedStringResource("Dresser", bundle: .module)
        case .wallShelf: LocalizedStringResource("Wall Shelf", bundle: .module)
        case .weaponRack: LocalizedStringResource("Weapon Rack", bundle: .module)
        case .roundCarpet: LocalizedStringResource("Round Carpet", bundle: .module)
        case .runner: LocalizedStringResource("Runner", bundle: .module)
        case .furRug: LocalizedStringResource("Fur Rug", bundle: .module)
        case .coffer: LocalizedStringResource("Small Chest", bundle: .module)
        case .largeChest: LocalizedStringResource("Large Chest", bundle: .module)
        case .crate: LocalizedStringResource("Crate", bundle: .module)
        case .keg: LocalizedStringResource("Keg", bundle: .module)
        case .largeBarrel: LocalizedStringResource("Large Barrel", bundle: .module)
        case .ladder: LocalizedStringResource("Ladder", bundle: .module)
        default: spec?.title ?? LocalizedStringResource("Furniture", bundle: .module)
        }
    }

    /// Whether the footprint is the ellipse in its rectangle: seen from above, the piece is round.
    public var isRound: Bool {
        switch self {
        case .roundTable, .smallRoundTable, .barrel, .keg, .largeBarrel, .cauldron, .roundCarpet: true
        default: spec?.isRound ?? false
        }
    }

    /// Whether the piece lies on the floor and can be walked on and stood on: a carpet, a runner or a rug.
    public var isFlat: Bool {
        switch self {
        case .carpet, .roundCarpet, .runner, .furRug: true
        default: false
        }
    }

    /// Whether chairs and stools are put around the piece: a table of any size, or a desk.
    public var isTable: Bool {
        switch self {
        case .table, .roundTable, .smallTable, .longTable, .desk, .smallRoundTable: true
        default: spec?.isTable ?? false
        }
    }

    /// How big the piece is when it is made, in meters: across (x), along (y) and high (z). Its back is on the side of the
    /// negative y.
    public var nominalSize: MapFurnitureSize {
        switch self {
        case .table: MapFurnitureSize(width: 1.6, depth: 0.9, height: 0.75)
        case .roundTable: MapFurnitureSize(width: 1.2, depth: 1.2, height: 0.75)
        case .chair: MapFurnitureSize(width: 0.45, depth: 0.45, height: 0.9)
        case .bench: MapFurnitureSize(width: 1.6, depth: 0.4, height: 0.45)
        case .bed: MapFurnitureSize(width: 1.0, depth: 2.0, height: 0.8)
        case .chest: MapFurnitureSize(width: 0.9, depth: 0.5, height: 0.55)
        case .bookcase: MapFurnitureSize(width: 1.2, depth: 0.4, height: 1.9)
        case .counter: MapFurnitureSize(width: 2.0, depth: 0.6, height: 1.0)
        case .altar: MapFurnitureSize(width: 1.2, depth: 0.7, height: 1.0)
        case .barrel: MapFurnitureSize(width: 0.6, depth: 0.6, height: 0.9)
        case .sarcophagus: MapFurnitureSize(width: 0.9, depth: 2.1, height: 0.8)
        case .throne: MapFurnitureSize(width: 0.7, depth: 0.7, height: 1.3)
        case .carpet: MapFurnitureSize(width: 2.0, depth: 1.5, height: 0.02)
        case .cupboard: MapFurnitureSize(width: 1.0, depth: 0.5, height: 1.8)
        case .shelf: MapFurnitureSize(width: 1.2, depth: 0.3, height: 1.3)
        case .fireplace: MapFurnitureSize(width: 1.8, depth: 0.8, height: 1.7)
        case .stove: MapFurnitureSize(width: 1.0, depth: 0.7, height: 1.6)
        case .cauldron: MapFurnitureSize(width: 0.7, depth: 0.7, height: 0.6)
        case .washstand: MapFurnitureSize(width: 0.6, depth: 0.45, height: 0.95)
        case .toilet: MapFurnitureSize(width: 0.4, depth: 0.65, height: 0.8)
        case .bathtub: MapFurnitureSize(width: 1.7, depth: 0.8, height: 0.6)
        case .step: MapFurnitureSize(width: 1.0, depth: 1.0, height: 1.0)
        case .strawSack: MapFurnitureSize(width: 0.9, depth: 1.9, height: 0.25)
        case .childBed: MapFurnitureSize(width: 0.7, depth: 1.4, height: 0.6)
        case .doubleBed: MapFurnitureSize(width: 1.6, depth: 2.0, height: 0.9)
        case .bunkBed: MapFurnitureSize(width: 1.0, depth: 2.0, height: 1.7)
        case .canopyBed: MapFurnitureSize(width: 1.6, depth: 2.1, height: 2.0)
        case .hammock: MapFurnitureSize(width: 0.8, depth: 2.0, height: 1.3)
        case .cradle: MapFurnitureSize(width: 0.5, depth: 0.9, height: 0.55)
        case .smallTable: MapFurnitureSize(width: 0.8, depth: 0.8, height: 0.7)
        case .longTable: MapFurnitureSize(width: 3.2, depth: 0.9, height: 0.78)
        case .desk: MapFurnitureSize(width: 1.3, depth: 0.7, height: 0.78)
        case .workbench: MapFurnitureSize(width: 1.8, depth: 0.7, height: 0.9)
        case .smallRoundTable: MapFurnitureSize(width: 0.7, depth: 0.7, height: 0.65)
        case .stool: MapFurnitureSize(width: 0.35, depth: 0.35, height: 0.45)
        case .armchair: MapFurnitureSize(width: 0.8, depth: 0.8, height: 1.0)
        case .wardrobe: MapFurnitureSize(width: 1.2, depth: 0.6, height: 2.0)
        case .dresser: MapFurnitureSize(width: 1.0, depth: 0.5, height: 0.9)
        case .wallShelf: MapFurnitureSize(width: 1.2, depth: 0.25, height: 1.5)
        case .weaponRack: MapFurnitureSize(width: 1.4, depth: 0.4, height: 1.5)
        case .roundCarpet: MapFurnitureSize(width: 1.6, depth: 1.6, height: 0.02)
        case .runner: MapFurnitureSize(width: 3.0, depth: 0.9, height: 0.02)
        case .furRug: MapFurnitureSize(width: 1.5, depth: 1.1, height: 0.03)
        case .coffer: MapFurnitureSize(width: 0.5, depth: 0.35, height: 0.35)
        case .largeChest: MapFurnitureSize(width: 1.3, depth: 0.65, height: 0.7)
        case .crate: MapFurnitureSize(width: 0.6, depth: 0.6, height: 0.6)
        case .keg: MapFurnitureSize(width: 0.4, depth: 0.4, height: 0.5)
        case .largeBarrel: MapFurnitureSize(width: 1.0, depth: 1.0, height: 1.2)
        case .ladder: MapFurnitureSize(width: 0.5, depth: 0.12, height: 2.4)
        default: spec?.size ?? MapFurnitureSize(width: 1, depth: 1, height: 1)
        }
    }

    /// The name of the symbol that stands for the piece.
    public var symbolName: String {
        switch self {
        case .table, .roundTable, .counter, .altar, .smallTable, .longTable, .desk, .workbench, .smallRoundTable: "table.furniture"
        case .chair, .throne, .stool: "chair"
        case .bench, .armchair: "chair.lounge"
        case .bed, .sarcophagus, .strawSack, .childBed, .doubleBed, .bunkBed, .canopyBed, .hammock, .cradle: "bed.double"
        case .chest, .coffer, .largeChest, .crate: "shippingbox"
        case .bookcase, .wallShelf: "books.vertical"
        case .barrel, .cauldron, .keg, .largeBarrel: "cylinder"
        case .carpet, .roundCarpet, .runner, .furRug: "rectangle.pattern.checkered"
        case .cupboard, .shelf, .wardrobe, .dresser, .weaponRack: "cabinet"
        case .fireplace, .stove: "flame"
        case .washstand, .toilet: "toilet"
        case .bathtub: "bathtub"
        case .step, .ladder: "stairs"
        default: spec?.symbolName ?? "cube"
        }
    }

    /// The simple solids the piece is made of, in meters from its middle: the top of a table on four legs, the seat and back of a
    /// chair.
    public var parts: [MapFurniturePart] {
        let size = nominalSize
        let halfWidth = size.width / 2
        let halfDepth = size.depth / 2
        switch self {
        case .table:
            // The top on two trestles.
            let top = size.height
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: top - 0.07, top: top),
                MapFurniturePart(minX: -halfWidth + 0.1, minY: -halfDepth + 0.08, maxX: -halfWidth + 0.17, maxY: halfDepth - 0.08, base: 0, top: top - 0.07),
                MapFurniturePart(minX: halfWidth - 0.17, minY: -halfDepth + 0.08, maxX: halfWidth - 0.1, maxY: halfDepth - 0.08, base: 0, top: top - 0.07)
            ]
        case .roundTable:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: size.height - 0.07, top: size.height, isRound: true),
                MapFurniturePart(minX: -0.12, minY: -0.12, maxX: 0.12, maxY: 0.12, base: 0.04, top: size.height - 0.07, isRound: true),
                MapFurniturePart(minX: -0.35, minY: -0.35, maxX: 0.35, maxY: 0.35, base: 0, top: 0.04, isRound: true)
            ]
        case .chair:
            // The seat, the back, and a panel on each side.
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.42, top: 0.46),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.04, base: 0.46, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: -halfWidth + 0.04, maxY: halfDepth, base: 0, top: 0.42),
                MapFurniturePart(minX: halfWidth - 0.04, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.42)
            ]
        case .bench:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.40, top: size.height),
                MapFurniturePart(minX: -halfWidth + 0.08, minY: -halfDepth, maxX: -halfWidth + 0.14, maxY: halfDepth, base: 0, top: 0.40),
                MapFurniturePart(minX: halfWidth - 0.14, minY: -halfDepth, maxX: halfWidth - 0.08, maxY: halfDepth, base: 0, top: 0.40)
            ]
        case .bed:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.1, top: 0.3),
                MapFurniturePart(minX: -halfWidth + 0.04, minY: -halfDepth + 0.06, maxX: halfWidth - 0.04, maxY: halfDepth - 0.02, base: 0.3, top: 0.44),
                MapFurniturePart(minX: -halfWidth + 0.15, minY: -halfDepth + 0.12, maxX: halfWidth - 0.15, maxY: -halfDepth + 0.45, base: 0.44, top: 0.52),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.06, base: 0, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: halfDepth - 0.05, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.4)
            ]
        case .chest:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.42),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.42, top: size.height)
            ]
        case .bookcase:
            // Two sides, a back, and four shelves with the top.
            var result = [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: -halfWidth + 0.04, maxY: halfDepth, base: 0, top: size.height),
                MapFurniturePart(minX: halfWidth - 0.04, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.03, base: 0, top: size.height)
            ]
            for level in 0..<3 {
                let base = 0.05 + Double(level) * 0.6
                result.append(MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: base, top: base + 0.04))
            }
            result.append(MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: size.height - 0.04, top: size.height))
            return result
        case .counter:
            return [
                MapFurniturePart(minX: -halfWidth + 0.03, minY: -halfDepth + 0.03, maxX: halfWidth - 0.03, maxY: halfDepth - 0.03, base: 0, top: size.height - 0.05),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: size.height - 0.05, top: size.height)
            ]
        case .altar:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.12),
                MapFurniturePart(minX: -halfWidth + 0.12, minY: -halfDepth + 0.1, maxX: halfWidth - 0.12, maxY: halfDepth - 0.1, base: 0.12, top: 0.9),
                MapFurniturePart(minX: -halfWidth + 0.03, minY: -halfDepth + 0.03, maxX: halfWidth - 0.03, maxY: halfDepth - 0.03, base: 0.9, top: size.height)
            ]
        case .barrel:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: size.height, isRound: true)
            ]
        case .sarcophagus:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.5),
                MapFurniturePart(minX: -halfWidth + 0.06, minY: -halfDepth + 0.06, maxX: halfWidth - 0.06, maxY: halfDepth - 0.06, base: 0.5, top: size.height)
            ]
        case .throne:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.5),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.1, base: 0.5, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth + 0.1, maxX: -halfWidth + 0.07, maxY: halfDepth - 0.05, base: 0.5, top: 0.7),
                MapFurniturePart(minX: halfWidth - 0.07, minY: -halfDepth + 0.1, maxX: halfWidth, maxY: halfDepth - 0.05, base: 0.5, top: 0.7)
            ]
        case .step:
            return [MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: size.height)]
        case .carpet:
            return [MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: size.height)]
        case .cupboard:
            return [
                MapFurniturePart(minX: -halfWidth + 0.02, minY: -halfDepth + 0.02, maxX: halfWidth - 0.02, maxY: halfDepth - 0.02, base: 0.06, top: size.height - 0.05),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: size.height - 0.05, top: size.height),
                MapFurniturePart(minX: -halfWidth + 0.04, minY: -halfDepth + 0.04, maxX: halfWidth - 0.04, maxY: halfDepth - 0.04, base: 0, top: 0.06)
            ]
        case .shelf:
            var result = [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: -halfWidth + 0.04, maxY: halfDepth, base: 0, top: size.height),
                MapFurniturePart(minX: halfWidth - 0.04, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.02, base: 0, top: size.height)
            ]
            for level in 0..<3 {
                let base = 0.15 + Double(level) * 0.4
                result.append(MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: base, top: base + 0.03))
            }
            return result
        case .fireplace:
            // Two pillars, the back, a mantel, and the hood above it.
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: -halfWidth + 0.35, maxY: halfDepth, base: 0, top: 1.25),
                MapFurniturePart(minX: halfWidth - 0.35, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 1.25),
                MapFurniturePart(minX: -halfWidth + 0.35, minY: -halfDepth, maxX: halfWidth - 0.35, maxY: -halfDepth + 0.25, base: 0, top: 1.25),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 1.25, top: 1.4),
                MapFurniturePart(minX: -halfWidth + 0.25, minY: -halfDepth, maxX: halfWidth - 0.25, maxY: -halfDepth + 0.45, base: 1.4, top: size.height)
            ]
        case .stove:
            return [
                MapFurniturePart(minX: -halfWidth + 0.02, minY: -halfDepth + 0.02, maxX: halfWidth - 0.02, maxY: halfDepth - 0.02, base: 0, top: 0.85),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.85, top: 0.9),
                MapFurniturePart(minX: halfWidth - 0.3, minY: -halfDepth + 0.05, maxX: halfWidth - 0.1, maxY: -halfDepth + 0.25, base: 0.9, top: size.height, isRound: true)
            ]
        case .cauldron:
            return [
                MapFurniturePart(minX: -0.25, minY: -0.25, maxX: 0.25, maxY: 0.25, base: 0, top: 0.12, isRound: true),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.12, top: size.height, isRound: true)
            ]
        case .washstand:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.8),
                MapFurniturePart(minX: -halfWidth + 0.04, minY: -halfDepth + 0.05, maxX: halfWidth - 0.04, maxY: halfDepth - 0.04, base: 0.8, top: 0.88, isRound: true),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.03, base: 0.8, top: size.height)
            ]
        case .toilet:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.18, base: 0.3, top: size.height),
                MapFurniturePart(minX: -halfWidth + 0.03, minY: -halfDepth + 0.1, maxX: halfWidth - 0.03, maxY: halfDepth, base: 0, top: 0.42, isRound: true)
            ]
        case .bathtub:
            let wall = 0.08
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.2),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + wall, base: 0.2, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: halfDepth - wall, maxX: halfWidth, maxY: halfDepth, base: 0.2, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth + wall, maxX: -halfWidth + wall, maxY: halfDepth - wall, base: 0.2, top: size.height),
                MapFurniturePart(minX: halfWidth - wall, minY: -halfDepth + wall, maxX: halfWidth, maxY: halfDepth - wall, base: 0.2, top: size.height)
            ]
        case .strawSack:
            // A sack of straw on the floor, with a roll for the head.
            return [
                MapFurniturePart(minX: -halfWidth + 0.02, minY: -halfDepth + 0.02, maxX: halfWidth - 0.02, maxY: halfDepth - 0.02, base: 0, top: 0.18),
                MapFurniturePart(minX: -halfWidth + 0.15, minY: -halfDepth + 0.08, maxX: halfWidth - 0.15, maxY: -halfDepth + 0.4, base: 0.18, top: size.height)
            ]
        case .childBed:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.12, top: 0.3),
                MapFurniturePart(minX: -halfWidth + 0.12, minY: -halfDepth + 0.08, maxX: halfWidth - 0.12, maxY: -halfDepth + 0.3, base: 0.3, top: 0.36),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.05, base: 0, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: halfDepth - 0.04, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.4)
            ]
        case .doubleBed:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.1, top: 0.3),
                MapFurniturePart(minX: -halfWidth + 0.04, minY: -halfDepth + 0.06, maxX: halfWidth - 0.04, maxY: halfDepth - 0.02, base: 0.3, top: 0.46),
                MapFurniturePart(minX: -halfWidth + 0.12, minY: -halfDepth + 0.12, maxX: -0.04, maxY: -halfDepth + 0.45, base: 0.46, top: 0.54),
                MapFurniturePart(minX: 0.04, minY: -halfDepth + 0.12, maxX: halfWidth - 0.12, maxY: -halfDepth + 0.45, base: 0.46, top: 0.54),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.07, base: 0, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: halfDepth - 0.05, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.45)
            ]
        case .bunkBed:
            // Four posts, a berth on the floor side and one up high with a rail along its open side.
            let post = 0.06
            var result = [
                MapFurniturePart(minX: -halfWidth + 0.05, minY: -halfDepth + 0.05, maxX: halfWidth - 0.05, maxY: halfDepth - 0.05, base: 0.25, top: 0.4),
                MapFurniturePart(minX: -halfWidth + 0.05, minY: -halfDepth + 0.05, maxX: halfWidth - 0.05, maxY: halfDepth - 0.05, base: 1.0, top: 1.15),
                MapFurniturePart(minX: halfWidth - 0.03, minY: -halfDepth + 0.3, maxX: halfWidth, maxY: halfDepth - 0.3, base: 1.15, top: 1.4)
            ]
            for x in [-halfWidth, halfWidth - post] {
                for y in [-halfDepth, halfDepth - post] {
                    result.append(MapFurniturePart(minX: x, minY: y, maxX: x + post, maxY: y + post, base: 0, top: size.height))
                }
            }
            return result
        case .canopyBed:
            // A bed with four tall posts that carry the canopy.
            let post = 0.08
            var result = [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.15, top: 0.35),
                MapFurniturePart(minX: -halfWidth + 0.06, minY: -halfDepth + 0.08, maxX: halfWidth - 0.06, maxY: halfDepth - 0.04, base: 0.35, top: 0.5),
                MapFurniturePart(minX: -halfWidth + 0.15, minY: -halfDepth + 0.15, maxX: -0.04, maxY: -halfDepth + 0.5, base: 0.5, top: 0.58),
                MapFurniturePart(minX: 0.04, minY: -halfDepth + 0.15, maxX: halfWidth - 0.15, maxY: -halfDepth + 0.5, base: 0.5, top: 0.58),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.06, base: 0, top: 1.2),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: size.height - 0.08, top: size.height)
            ]
            for x in [-halfWidth, halfWidth - post] {
                for y in [-halfDepth, halfDepth - post] {
                    result.append(MapFurniturePart(minX: x, minY: y, maxX: x + post, maxY: y + post, base: 0, top: size.height - 0.08))
                }
            }
            return result
        case .hammock:
            // A post at each end, a rope up to each end of the sling, and the sling hanging between them.
            return [
                MapFurniturePart(minX: -0.05, minY: -halfDepth, maxX: 0.05, maxY: -halfDepth + 0.1, base: 0, top: size.height),
                MapFurniturePart(minX: -0.05, minY: halfDepth - 0.1, maxX: 0.05, maxY: halfDepth, base: 0, top: size.height),
                MapFurniturePart(minX: -0.04, minY: -halfDepth + 0.1, maxX: 0.04, maxY: -halfDepth + 0.3, base: 0.62, top: 0.7),
                MapFurniturePart(minX: -0.04, minY: halfDepth - 0.3, maxX: 0.04, maxY: halfDepth - 0.1, base: 0.62, top: 0.7),
                MapFurniturePart(minX: -halfWidth + 0.05, minY: -halfDepth + 0.3, maxX: halfWidth - 0.05, maxY: halfDepth - 0.3, base: 0.48, top: 0.58)
            ]
        case .cradle:
            // Two rockers, the basket on them, and a hood over the head end.
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: -halfWidth + 0.04, maxY: halfDepth, base: 0, top: 0.08),
                MapFurniturePart(minX: halfWidth - 0.04, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.08),
                MapFurniturePart(minX: -halfWidth + 0.02, minY: -halfDepth + 0.02, maxX: halfWidth - 0.02, maxY: halfDepth - 0.02, base: 0.08, top: 0.4),
                MapFurniturePart(minX: -halfWidth + 0.02, minY: -halfDepth + 0.02, maxX: halfWidth - 0.02, maxY: -halfDepth + 0.3, base: 0.4, top: size.height)
            ]
        case .smallTable:
            let leg = 0.06
            let top = size.height
            var result = [MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: top - 0.06, top: top)]
            for x in [-halfWidth + 0.04, halfWidth - 0.04 - leg] {
                for y in [-halfDepth + 0.04, halfDepth - 0.04 - leg] {
                    result.append(MapFurniturePart(minX: x, minY: y, maxX: x + leg, maxY: y + leg, base: 0, top: top - 0.06))
                }
            }
            return result
        case .longTable:
            // The top on two trestles that are tied together.
            let top = size.height
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: top - 0.07, top: top),
                MapFurniturePart(minX: -halfWidth + 0.25, minY: -halfDepth + 0.08, maxX: -halfWidth + 0.33, maxY: halfDepth - 0.08, base: 0, top: top - 0.07),
                MapFurniturePart(minX: halfWidth - 0.33, minY: -halfDepth + 0.08, maxX: halfWidth - 0.25, maxY: halfDepth - 0.08, base: 0, top: top - 0.07),
                MapFurniturePart(minX: -halfWidth + 0.33, minY: -0.03, maxX: halfWidth - 0.33, maxY: 0.03, base: 0.25, top: 0.31)
            ]
        case .desk:
            // The top, a block of drawers under one end and a panel under the other.
            let top = size.height
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: top - 0.05, top: top),
                MapFurniturePart(minX: -halfWidth + 0.03, minY: -halfDepth + 0.03, maxX: -halfWidth + 0.45, maxY: halfDepth - 0.03, base: 0, top: top - 0.05),
                MapFurniturePart(minX: halfWidth - 0.08, minY: -halfDepth + 0.03, maxX: halfWidth - 0.03, maxY: halfDepth - 0.03, base: 0, top: top - 0.05)
            ]
        case .workbench:
            // A thick top on two frames with a board low between them.
            let top = size.height
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: top - 0.08, top: top),
                MapFurniturePart(minX: -halfWidth + 0.06, minY: -halfDepth + 0.05, maxX: -halfWidth + 0.14, maxY: halfDepth - 0.05, base: 0, top: top - 0.08),
                MapFurniturePart(minX: halfWidth - 0.14, minY: -halfDepth + 0.05, maxX: halfWidth - 0.06, maxY: halfDepth - 0.05, base: 0, top: top - 0.08),
                MapFurniturePart(minX: -halfWidth + 0.14, minY: -halfDepth + 0.05, maxX: halfWidth - 0.14, maxY: halfDepth - 0.05, base: 0.2, top: 0.25)
            ]
        case .smallRoundTable:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: size.height - 0.05, top: size.height, isRound: true),
                MapFurniturePart(minX: -0.05, minY: -0.05, maxX: 0.05, maxY: 0.05, base: 0.03, top: size.height - 0.05, isRound: true),
                MapFurniturePart(minX: -0.22, minY: -0.22, maxX: 0.22, maxY: 0.22, base: 0, top: 0.03, isRound: true)
            ]
        case .stool:
            let leg = 0.04
            var result = [MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.4, top: size.height)]
            for x in [-halfWidth + 0.02, halfWidth - 0.02 - leg] {
                for y in [-halfDepth + 0.02, halfDepth - 0.02 - leg] {
                    result.append(MapFurniturePart(minX: x, minY: y, maxX: x + leg, maxY: y + leg, base: 0, top: 0.4))
                }
            }
            return result
        case .armchair:
            // A low frame, the seat, the back and an arm on each side.
            return [
                MapFurniturePart(minX: -halfWidth + 0.05, minY: -halfDepth + 0.05, maxX: halfWidth - 0.05, maxY: halfDepth - 0.05, base: 0, top: 0.15),
                MapFurniturePart(minX: -halfWidth + 0.12, minY: -halfDepth + 0.12, maxX: halfWidth - 0.12, maxY: halfDepth, base: 0.15, top: 0.45),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.14, base: 0.15, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth + 0.14, maxX: -halfWidth + 0.12, maxY: halfDepth, base: 0.15, top: 0.62),
                MapFurniturePart(minX: halfWidth - 0.12, minY: -halfDepth + 0.14, maxX: halfWidth, maxY: halfDepth, base: 0.15, top: 0.62)
            ]
        case .wardrobe:
            return [
                MapFurniturePart(minX: -halfWidth + 0.02, minY: -halfDepth + 0.02, maxX: halfWidth - 0.02, maxY: halfDepth - 0.02, base: 0.08, top: size.height - 0.06),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: size.height - 0.06, top: size.height),
                MapFurniturePart(minX: -halfWidth + 0.05, minY: -halfDepth + 0.05, maxX: halfWidth - 0.05, maxY: halfDepth - 0.05, base: 0, top: 0.08)
            ]
        case .dresser:
            return [
                MapFurniturePart(minX: -halfWidth + 0.02, minY: -halfDepth + 0.02, maxX: halfWidth - 0.02, maxY: halfDepth - 0.02, base: 0.08, top: size.height - 0.04),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: size.height - 0.04, top: size.height),
                MapFurniturePart(minX: -halfWidth + 0.04, minY: -halfDepth + 0.04, maxX: halfWidth - 0.04, maxY: halfDepth - 0.04, base: 0, top: 0.08)
            ]
        case .wallShelf:
            // Two boards on the wall, held by a bracket at each end.
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 1.2, top: 1.24),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: size.height - 0.04, top: size.height),
                MapFurniturePart(minX: -halfWidth + 0.04, minY: -halfDepth, maxX: -halfWidth + 0.08, maxY: -halfDepth + 0.03, base: 1.24, top: size.height - 0.04),
                MapFurniturePart(minX: halfWidth - 0.08, minY: -halfDepth, maxX: halfWidth - 0.04, maxY: -halfDepth + 0.03, base: 1.24, top: size.height - 0.04)
            ]
        case .weaponRack:
            // A back board on two feet, with a bar low and a bar high to lean the weapons on.
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: -halfDepth + 0.04, base: 0.2, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: -halfWidth + 0.06, maxY: halfDepth, base: 0, top: 0.1),
                MapFurniturePart(minX: halfWidth - 0.06, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.1),
                MapFurniturePart(minX: -halfWidth + 0.04, minY: -halfDepth, maxX: halfWidth - 0.04, maxY: halfDepth - 0.1, base: 0.45, top: 0.5),
                MapFurniturePart(minX: -halfWidth + 0.04, minY: -halfDepth, maxX: halfWidth - 0.04, maxY: halfDepth - 0.1, base: 1.1, top: 1.15)
            ]
        case .roundCarpet:
            return [MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: size.height, isRound: true)]
        case .runner, .furRug:
            return [MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: size.height)]
        case .coffer:
            return [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.22),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.22, top: size.height)
            ]
        case .largeChest:
            // The body on two runners, and the lid with an iron band around it.
            return [
                MapFurniturePart(minX: -halfWidth + 0.03, minY: -halfDepth + 0.03, maxX: halfWidth - 0.03, maxY: halfDepth - 0.03, base: 0.05, top: 0.5),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.5, top: size.height),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: -halfWidth + 0.08, maxY: halfDepth, base: 0, top: 0.05),
                MapFurniturePart(minX: halfWidth - 0.08, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: 0.05)
            ]
        case .crate:
            return [
                MapFurniturePart(minX: -halfWidth + 0.02, minY: -halfDepth + 0.02, maxX: halfWidth - 0.02, maxY: halfDepth - 0.02, base: 0, top: size.height - 0.05),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: size.height - 0.05, top: size.height)
            ]
        case .keg:
            return [MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: size.height, isRound: true)]
        case .largeBarrel:
            return [
                MapFurniturePart(minX: -halfWidth + 0.08, minY: -halfDepth + 0.08, maxX: halfWidth - 0.08, maxY: halfDepth - 0.08, base: 0, top: 0.1, isRound: true),
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0.1, top: size.height, isRound: true)
            ]
        case .ladder:
            // Two rails and a rung every 0.32 m between them.
            var result = [
                MapFurniturePart(minX: -halfWidth, minY: -halfDepth, maxX: -halfWidth + 0.05, maxY: halfDepth, base: 0, top: size.height),
                MapFurniturePart(minX: halfWidth - 0.05, minY: -halfDepth, maxX: halfWidth, maxY: halfDepth, base: 0, top: size.height)
            ]
            for level in 0..<7 {
                let base = 0.2 + Double(level) * 0.32
                result.append(MapFurniturePart(minX: -halfWidth + 0.05, minY: -halfDepth + 0.03, maxX: halfWidth - 0.05, maxY: halfDepth - 0.03, base: base, top: base + 0.04))
            }
            return result
        default:
            return spec?.parts ?? []
        }
    }
}

/// How big a piece of furniture is, in meters.
public struct MapFurnitureSize: Equatable, Sendable {
    /// Across: the side the entry's first edge runs along.
    public var width: Double
    /// Along: front to back. The back is on the side of the entry's first corner.
    public var depth: Double
    public var height: Double
}

/// One solid of a piece of furniture: a box (or its ellipse) from `minX`, `minY` to `maxX`, `maxY`, standing from `base` up to
/// `top`. The position is in meters from the middle of the piece.
public struct MapFurniturePart: Equatable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double
    public var base: Double
    public var top: Double
    public var isRound = false
}

/// A solid of a piece of furniture on the map: its outline, and how high above the floor it starts and ends, in the map's
/// own unit.
public struct MapFurniturePlacedPart: Equatable, Sendable {
    public var coordinates: [CGPoint]
    public var base: Double
    public var top: Double
}

/// The geometry of a piece of furniture on a map.
public enum MapFurnitureShape {
    /// How many corners the outline of a round solid has.
    static let roundCornerCount = 12

    /// The footprint of a piece: the rectangle around it, turned by `angle` (radians) around `center`. The first corner is at the
    /// back on the side of the negative x, so the other corners follow from it.
    public static func footprint(center: CGPoint, width: CGFloat, depth: CGFloat, angle: CGFloat) -> [CGPoint] {
        let cosine = cos(angle)
        let sine = sin(angle)
        return [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)].map { corner in
            let x = corner.0 * width
            let y = corner.1 * depth
            return CGPoint(x: center.x + x * cosine - y * sine, y: center.y + x * sine + y * cosine)
        }
    }

    /// The solids of the entry's piece, in the map's own unit; empty for an entry that is no piece of furniture. An entry whose
    /// footprint is not a rectangle, or that has no kind, is one box over its outline.
    public static func parts(of entry: MapEntryModel, forCanvas size: CGSize) -> [MapFurniturePlacedPart] {
        guard entry.roomType == .furniture else { return [] }
        let height = MapStructureShape.height(of: entry, forCanvas: size)
        guard let kind = entry.furnitureKind, entry.coordinates.count == 4 else {
            return entry.coordinates.count >= 3 ? [MapFurniturePlacedPart(coordinates: entry.coordinates, base: 0, top: height)] : []
        }
        let corners = entry.coordinates
        let across = CGPoint(x: corners[1].x - corners[0].x, y: corners[1].y - corners[0].y)
        let along = CGPoint(x: corners[3].x - corners[0].x, y: corners[3].y - corners[0].y)
        let width = hypot(across.x, across.y)
        let depth = hypot(along.x, along.y)
        guard width > 0, depth > 0 else { return [] }
        let center = CGPoint(x: (corners[0].x + corners[2].x) / 2, y: (corners[0].y + corners[2].y) / 2)
        let nominal = kind.nominalSize
        let scaleX = width / nominal.width
        let scaleY = depth / nominal.depth
        let scaleZ = height / nominal.height
        let unitX = CGPoint(x: across.x / width, y: across.y / width)
        let unitY = CGPoint(x: along.x / depth, y: along.y / depth)

        func point(_ x: Double, _ y: Double) -> CGPoint {
            let acrossLength = CGFloat(x) * scaleX
            let alongLength = CGFloat(y) * scaleY
            let pointX: CGFloat = center.x + unitX.x * acrossLength + unitY.x * alongLength
            let pointY: CGFloat = center.y + unitX.y * acrossLength + unitY.y * alongLength
            return CGPoint(x: pointX, y: pointY)
        }
        return kind.parts.map { part in
            let outline: [CGPoint]
            if part.isRound {
                let middleX = (part.minX + part.maxX) / 2
                let middleY = (part.minY + part.maxY) / 2
                let radiusX = (part.maxX - part.minX) / 2
                let radiusY = (part.maxY - part.minY) / 2
                outline = (0..<roundCornerCount).map { index in
                    let turn = Double(index) / Double(roundCornerCount) * 2 * .pi
                    return point(middleX + cos(turn) * radiusX, middleY + sin(turn) * radiusY)
                }
            } else {
                outline = [point(part.minX, part.minY), point(part.maxX, part.minY), point(part.maxX, part.maxY), point(part.minX, part.maxY)]
            }
            return MapFurniturePlacedPart(coordinates: outline, base: part.base * scaleZ, top: part.top * scaleZ)
        }
    }

    /// The points turned by `angle` (radians) around `center`.
    public static func turned(_ points: [CGPoint], by angle: CGFloat, around center: CGPoint) -> [CGPoint] {
        let cosine = cos(angle)
        let sine = sin(angle)
        return points.map { point in
            let x = point.x - center.x
            let y = point.y - center.y
            return CGPoint(x: center.x + x * cosine - y * sine, y: center.y + x * sine + y * cosine)
        }
    }

    /// The middle of the box around the entry's outline; `nil` for an entry without one.
    public static func center(of entry: MapEntryModel) -> CGPoint? {
        entry.coordinates.bounds.map { CGPoint(x: $0.midX, y: $0.midY) }
    }

    /// How high a piece of furniture stands when the entry has no height of its own: its nominal height, on the scale of its width.
    static func defaultHeight(of entry: MapEntryModel) -> Double? {
        guard let kind = entry.furnitureKind, entry.coordinates.count == 4 else { return nil }
        let corners = entry.coordinates
        let width = hypot(corners[1].x - corners[0].x, corners[1].y - corners[0].y)
        guard width > 0 else { return nil }
        return kind.nominalSize.height * width / kind.nominalSize.width
    }
}
