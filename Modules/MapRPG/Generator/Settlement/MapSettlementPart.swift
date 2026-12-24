// @copyright André Trettin

import CoreGraphics
import Foundation

/// What a wall or a roof is made of: a texture of the app, or only a colour.
struct MapSettlementMaterial: Equatable, Sendable {
    var texture: MapGeneratorFloorTexture?
    /// 0xRRGGBB, where the texture cannot be shown.
    var rgb: Int

    static let roofTiles = MapSettlementMaterial(texture: .roofTiles, rgb: 0xAF523B)
    static let slate = MapSettlementMaterial(texture: .slate, rgb: 0x5C6473)
    static let thatch = MapSettlementMaterial(texture: .thatch, rgb: 0xBA9C54)
    static let shingles = MapSettlementMaterial(texture: .shingles, rgb: 0x7D593B)
    static let corrugated = MapSettlementMaterial(texture: .corrugated, rgb: 0x8F99A1)
    static let felt = MapSettlementMaterial(texture: .roofFelt, rgb: 0x525459)
    static let copper = MapSettlementMaterial(texture: .copper, rgb: 0x4F8A7B)
    static let plaster = MapSettlementMaterial(texture: .plaster, rgb: 0xE3D6B8)
    static let timber = MapSettlementMaterial(texture: .timberFrame, rgb: 0xC9B795)
    static let stone = MapSettlementMaterial(texture: .stoneBlocks, rgb: 0x9D968C)
    static let brick = MapSettlementMaterial(texture: .brick, rgb: 0x9E5240)
    static let planks = MapSettlementMaterial(texture: .planks, rgb: 0xA57C4F)
    static let lightWood = MapSettlementMaterial(texture: .lightWood, rgb: 0xD6B47C)
    static let darkWood = MapSettlementMaterial(texture: .darkWood, rgb: 0x5C3821)
    static let marble = MapSettlementMaterial(texture: .marble, rgb: 0xE0DED6)
    static let concrete = MapSettlementMaterial(texture: .concrete, rgb: 0xA8A8A6)
    static let glass = MapSettlementMaterial(texture: .glass, rgb: 0xADD4DE)
    static let hull = MapSettlementMaterial(texture: .hullPanel, rgb: 0xC7CFD9)
    static let plastic = MapSettlementMaterial(texture: .plastic, rgb: 0xE6E8EB)
    static let deck = MapSettlementMaterial(texture: .deckPlate, rgb: 0x616B78)
    static let greenery = MapSettlementMaterial(texture: .greenery, rgb: 0x457338)
    static let paving = MapSettlementMaterial(texture: .paving, rgb: 0x99948F)
    static let earth = MapSettlementMaterial(texture: .earth, rgb: 0x806345)
    static let water = MapSettlementMaterial(texture: nil, rgb: 0x5E93B8)
    static let red = MapSettlementMaterial(texture: nil, rgb: 0xC0392B)
    static let gold = MapSettlementMaterial(texture: nil, rgb: 0xE0AC2B)
    static let dark = MapSettlementMaterial(texture: nil, rgb: 0x3A3F45)
    static let screen = MapSettlementMaterial(texture: .screen, rgb: 0x0F1F2E)
    static let blue = MapSettlementMaterial(texture: nil, rgb: 0x2E6FA8)
    static let green = MapSettlementMaterial(texture: nil, rgb: 0x3F7D4A)
}

/// One block of a building: a wing, a tower, a column, a dome.
struct MapSettlementPart: Equatable, Sendable {
    /// Its footprint on the canvas. The front is the side toward negative depth.
    var box: MapSettlementBox
    /// How high above the ground it starts, how high its walls are and how far its roof rises, in meters.
    var base = 0.0
    var height: Double
    var rise = 0.0
    var roof = MapTerrainBuilding.Roof.flat
    var isRound = false
    /// The rows of windows on its walls.
    var floors = 0
    var wall: MapSettlementMaterial
    var top: MapSettlementMaterial

    var reach: Double { base + height + rise }
}

/// Puts the parts of one building together on its lot: positions and sizes are in meters from the middle of the lot, with the
/// street toward negative `y`.
struct MapSettlementLot {
    let lot: MapSettlementBox
    let meter: Double
    private(set) var parts: [MapSettlementPart] = []

    /// How wide the lot is along the street and how deep, in meters.
    var width: Double { lot.width / meter }
    var depth: Double { lot.depth / meter }

    init(lot: MapSettlementBox, meter: Double) {
        self.lot = lot
        self.meter = meter
    }

    /// A block of `width` by `depth` meters with its middle at `x`, `y`.
    mutating func add(
        _ x: Double, _ y: Double, _ width: Double, _ depth: Double, height: Double, rise: Double = 0,
        roof: MapTerrainBuilding.Roof = .flat, base: Double = 0, floors: Int = 0, isRound: Bool = false, turned: Bool = false,
        wall: MapSettlementMaterial, top: MapSettlementMaterial
    ) {
        let center = CGPoint(
            x: lot.center.x + (lot.along.dx * x + lot.across.dx * y) * meter,
            y: lot.center.y + (lot.along.dy * x + lot.across.dy * y) * meter
        )
        parts.append(MapSettlementPart(
            box: MapSettlementBox(center: center, width: width * meter, depth: depth * meter, angle: lot.angle + (turned ? .pi / 2 : 0)),
            base: base, height: height, rise: rise, roof: roof, isRound: isRound, floors: floors, wall: wall, top: top
        ))
    }

    /// A round block: a tower, a column, a silo.
    mutating func round(
        _ x: Double, _ y: Double, _ diameter: Double, height: Double, rise: Double = 0, roof: MapTerrainBuilding.Roof = .flat,
        base: Double = 0, floors: Int = 0, wall: MapSettlementMaterial, top: MapSettlementMaterial
    ) {
        add(x, y, diameter, diameter, height: height, rise: rise, roof: roof, base: base, floors: floors, isRound: true, wall: wall, top: top)
    }

    /// A round tower with a pointed roof.
    mutating func tower(_ x: Double, _ y: Double, _ diameter: Double, height: Double, wall: MapSettlementMaterial, top: MapSettlementMaterial) {
        round(x, y, diameter, height: height, rise: diameter * 0.9, roof: .spire, floors: Int(height / 3), wall: wall, top: top)
    }

    /// A well: a ring of stone with water, two posts and a little roof.
    mutating func well() {
        round(0, 0, 2.4, height: 0.9, wall: .stone, top: .stone)
        round(0, 0, 1.7, height: 0.05, base: 0.9, wall: .water, top: .water)
        for x in [-1.05, 1.05] { add(x, 0, 0.18, 0.18, height: 2.4, wall: .darkWood, top: .darkWood) }
        add(0, 0, 2.9, 1.8, height: 0.12, rise: 0.8, roof: .gable, base: 2.4, wall: .darkWood, top: .shingles)
    }

    /// A fountain: a round basin with a column in the middle.
    mutating func fountain(wall: MapSettlementMaterial, column: MapSettlementMaterial) {
        round(0, 0, 5, height: 0.6, wall: wall, top: wall)
        round(0, 0, 4.2, height: 0.05, base: 0.6, wall: .water, top: .water)
        round(0, 0, 0.8, height: 2.2, base: 0.6, wall: column, top: column)
        round(0, 0, 1.8, height: 0.25, base: 2.4, wall: column, top: column)
    }

    /// A market stall: four posts under a cloth roof, and the counter.
    mutating func stall(cloth: MapSettlementMaterial) {
        add(0, 0, 2.6, 1.2, height: 0.9, wall: .planks, top: .lightWood)
        for x in [-1.3, 1.3] {
            for y in [-0.9, 0.9] { add(x, y, 0.14, 0.14, height: 2.1, wall: .darkWood, top: .darkWood) }
        }
        add(0, 0, 3.2, 2.4, height: 0.08, rise: 0.6, roof: .gable, base: 2.1, wall: cloth, top: cloth)
    }

    /// A row of columns along the front at `y`.
    mutating func columns(at y: Double, over width: Double, count: Int, height: Double, material: MapSettlementMaterial) {
        for column in 0..<count {
            let x = count > 1 ? -width / 2 + width * Double(column) / Double(count - 1) : 0
            round(x, y, 0.8, height: height, wall: material, top: material)
        }
    }
}
