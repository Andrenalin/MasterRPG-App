// @copyright André Trettin

import CoreGraphics
import Foundation

// What walls and roofs are made of, the blocks of a building, and the helper that puts blocks together on a lot.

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
    static let cloth = MapSettlementMaterial(texture: nil, rgb: 0xEDE6D2)
    static let white = MapSettlementMaterial(texture: nil, rgb: 0xF2F2EE)
    /// The lamp of a lighthouse: the picture draws a glow around it.
    static let lamp = MapSettlementMaterial(texture: nil, rgb: 0xFFE27A)
    static let sand = MapSettlementMaterial(texture: nil, rgb: 0xD8C38A)
    static let cattle = MapSettlementMaterial(texture: nil, rgb: 0x7A5238)
    static let wool = MapSettlementMaterial(texture: nil, rgb: 0xECE8DE)
    static let yellow = MapSettlementMaterial(texture: nil, rgb: 0xD9A220)
    static let rock = MapSettlementMaterial(texture: .rock, rgb: 0x8B857C)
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
    /// Sails, a water wheel or the hull of a boat instead of a plain block.
    var shape = MapTerrainBuilding.Shape.block

    var reach: Double { base + height + rise }

    /// The outline seen from above: the hull of a boat, otherwise the box.
    var outline: [CGPoint] {
        guard shape == .boat else { return box.corners }
        return [(-0.5, -0.34), (0.12, -0.5), (0.5, 0.0), (0.12, 0.5), (-0.5, 0.34)].map { along, across in
            CGPoint(
                x: box.center.x + box.along.dx * along * box.width + box.across.dx * across * box.depth,
                y: box.center.y + box.along.dy * along * box.width + box.across.dy * across * box.depth
            )
        }
    }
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

    /// A block of `width` by `depth` meters with its middle at `x`, `y`; `skew` turns it a little against the lot.
    mutating func add(
        _ x: Double, _ y: Double, _ width: Double, _ depth: Double, height: Double, rise: Double = 0,
        roof: MapTerrainBuilding.Roof = .flat, base: Double = 0, floors: Int = 0, isRound: Bool = false, turned: Bool = false,
        skew: Double = 0, shape: MapTerrainBuilding.Shape = .block, wall: MapSettlementMaterial, top: MapSettlementMaterial
    ) {
        let center = CGPoint(
            x: lot.center.x + (lot.along.dx * x + lot.across.dx * y) * meter,
            y: lot.center.y + (lot.along.dy * x + lot.across.dy * y) * meter
        )
        parts.append(MapSettlementPart(
            box: MapSettlementBox(
                center: center, width: width * meter, depth: depth * meter, angle: lot.angle + (turned ? .pi / 2 : 0) + skew
            ),
            base: base, height: height, rise: rise, roof: roof, isRound: isRound, floors: floors, wall: wall, top: top, shape: shape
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
    mutating func well(at x: Double = 0, _ y: Double = 0) {
        round(x, y, 2.4, height: 0.9, wall: .stone, top: .stone)
        round(x, y, 1.7, height: 0.05, base: 0.9, wall: .water, top: .water)
        for side in [-1.05, 1.05] { add(x + side, y, 0.18, 0.18, height: 2.4, wall: .darkWood, top: .darkWood) }
        add(x, y, 2.9, 1.8, height: 0.12, rise: 0.8, roof: .gable, base: 2.4, wall: .darkWood, top: .shingles)
    }

    /// A crane: a post with an arm reaching `reach` meters along `x`, and a load on its rope.
    mutating func crane(at x: Double, _ y: Double, reach: Double, material: MapSettlementMaterial) {
        add(x, y, 1.6, 1.6, height: 0.8, wall: .stone, top: .paving)
        add(x, y, 0.55, 0.55, height: 6.6, wall: material, top: material)
        add(x + reach / 2, y, abs(reach) + 0.6, 0.4, height: 0.45, base: 6.4, wall: material, top: material)
        add(x + reach, y, 0.12, 0.12, height: 3.4, base: 3, wall: .dark, top: .dark)
        add(x + reach, y, 1.3, 1.3, height: 1.1, base: 2, wall: .planks, top: .lightWood)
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

    /// A fence along a straight line: posts with a rail.
    mutating func fence(from start: (x: Double, y: Double), to end: (x: Double, y: Double), wall: MapSettlementMaterial = .darkWood) {
        let length = hypot(end.x - start.x, end.y - start.y)
        guard length > 0.5 else { return }
        let count = max(Int(length / 2.4), 1)
        let turn = atan2(end.y - start.y, end.x - start.x)
        for post in 0...count {
            let share = Double(post) / Double(count)
            add(start.x + (end.x - start.x) * share, start.y + (end.y - start.y) * share, 0.22, 0.22, height: 1.1, wall: wall, top: wall)
        }
        add((start.x + end.x) / 2, (start.y + end.y) / 2, length, 0.14, height: 0.14, base: 0.75, skew: turn, wall: wall, top: wall)
    }

    /// A grave: a standing stone or a cross.
    mutating func grave(_ x: Double, _ y: Double, isCross: Bool, height: Double, material: MapSettlementMaterial) {
        if isCross {
            add(x, y, 0.35, 0.35, height: height + 0.25, wall: material, top: material)
            add(x, y, 1.15, 0.32, height: 0.25, base: height * 0.65, wall: material, top: material)
        } else {
            add(x, y, 1, 0.45, height: height, rise: 0.25, roof: .gable, wall: material, top: material)
        }
    }

    /// The four sails of a windmill (or the three blades of a turbine), their hub `hub` meters above the ground.
    mutating func sails(
        _ x: Double, _ y: Double, span: Double, hub: Double, shape: MapTerrainBuilding.Shape = .sails,
        wall: MapSettlementMaterial = .darkWood, top: MapSettlementMaterial = .cloth
    ) {
        add(x, y, span, 0.3, height: span, base: max(hub - span / 2, 0), shape: shape, wall: wall, top: top)
    }

    /// A figure on its plinth.
    mutating func statue() {
        add(0, 0, 3.2, 3.2, height: 0.5, wall: .stone, top: .paving)
        add(0, 0, 1.5, 1.5, height: 1.6, base: 0.5, wall: .marble, top: .marble)
        round(0, 0, 0.8, height: 1.9, base: 2.1, wall: .copper, top: .copper)
        round(0, 0, 0.55, height: 0.3, rise: 0.3, roof: .dome, base: 4, wall: .copper, top: .copper)
    }

    /// A row of columns along the front at `y`.
    mutating func columns(at y: Double, over width: Double, count: Int, height: Double, material: MapSettlementMaterial) {
        for column in 0..<count {
            let x = count > 1 ? -width / 2 + width * Double(column) / Double(count - 1) : 0
            round(x, y, 0.8, height: height, wall: material, top: material)
        }
    }
}
