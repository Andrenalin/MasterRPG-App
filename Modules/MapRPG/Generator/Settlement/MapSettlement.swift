// @copyright André Trettin

import CoreGraphics
import Foundation

/// A generated village or city, in canvas points.
struct MapSettlement: Equatable, Sendable {
    struct Street: Equatable, Sendable {
        var points: [CGPoint]
        var width: Double
        var isMain: Bool
        /// The width at each point; an old street is wider here and narrower there.
        var widths: [Double] = []

        /// The width of the piece that starts at a point.
        func width(at index: Int) -> Double {
            guard index + 1 < widths.count else { return width }
            return (widths[index] + widths[index + 1]) / 2
        }
    }

    /// A patch of ground that is not built on.
    struct Area: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case park, pond, flowers, graveyard, slum, pen, garden, orchard
        }

        var kind: Kind
        var outline: [CGPoint]
    }

    struct Building: Equatable, Sendable {
        /// The lot it stands on.
        var box: MapSettlementBox
        /// The blocks it is made of.
        var parts: [MapSettlementPart]
        /// The number of the important place it is; `nil` for a house.
        var placeNumber: Int?
    }

    struct Place: Equatable, Sendable {
        var id: UUID
        var number: Int
        var kind: MapSettlementPlaceKind
        /// The outline of its room.
        var outline: [CGPoint]
    }

    struct Tree: Equatable, Sendable {
        var center: CGPoint
        var radius: Double
        var isConifer: Bool
    }

    var settings: MapSettlementSettings
    var canvas: CGSize
    var streets: [Street] = []
    /// The sea; empty without a coast.
    var sea: [CGPoint] = []
    var river: [CGPoint] = []
    /// The mean width of the river, and its width at each of its points.
    var riverWidth = 0.0
    var riverWidths: [Double] = []
    var bridges: [MapSettlementBox] = []
    /// The stretch of shore that is walled up as the harbor.
    var quay: [CGPoint] = []
    /// The stone breakwater with the lighthouse at its end.
    var mole: [CGPoint] = []
    /// The blocks of the breakwater and the rock of the lighthouse, which other things stand on.
    var shoreworks: [MapSettlementPart] = []
    var piers: [MapSettlementBox] = []
    /// Parks, ponds, graveyards, gardens and the like.
    var areas: [Area] = []
    /// The paths of the parks and graveyards.
    var paths: [[CGPoint]] = []
    /// The gatehouses over the roads through the wall.
    var gates: [MapSettlementBox] = []
    var square: [CGPoint] = []
    /// The stretches of the town wall, and its towers.
    var walls: [MapSettlementBox] = []
    var towers: [MapSettlementBox] = []
    var fields: [MapSettlementBox] = []
    var buildings: [Building] = []
    var places: [Place] = []
    var trees: [Tree] = []
    /// What stands in the open: wells, stalls, fences, graves, boats, cranes and the like.
    var props: [MapSettlementPart] = []

    /// Where the village is left: where a main road reaches the edge of the map, the southern one of several; in fractions of
    /// the canvas. `nil` when no main road gets there.
    var wayOut: CGPoint? {
        guard canvas.width > 0, canvas.height > 0 else { return nil }
        // Far enough in for a button to stand there.
        let margin = 0.06
        let points = streets.filter(\.isMain).flatMap(\.points)
        let fractions: [CGPoint] = points.map { CGPoint(x: $0.x / canvas.width, y: $0.y / canvas.height) }
        let ends = fractions.filter { point in
            let edgeDistance: CGFloat = min(min(point.x, 1 - point.x), min(point.y, 1 - point.y))
            return edgeDistance >= 0 && edgeDistance < margin
        }
        guard let end = ends.max(by: { $0.y < $1.y }) else { return nil }
        return CGPoint(x: min(max(end.x, margin), 1 - margin), y: min(max(end.y, margin), 1 - margin))
    }

    /// The blocks of the town wall: the stretches with their walk, and the round towers.
    var wallParts: [MapSettlementPart] {
        let isOld = settings.period == .fantasy
        let stone: MapSettlementMaterial = settings.period == .future ? .hull : (isOld ? .stone : .concrete)
        let walk: MapSettlementMaterial = settings.period == .future ? .deck : .paving
        var parts = walls.map { MapSettlementPart(box: $0, height: 4, wall: stone, top: walk) }
        parts += towers.map {
            MapSettlementPart(
                box: $0, height: 7, rise: isOld ? 3.5 : 0, roof: isOld ? .spire : .flat, isRound: true, floors: 2,
                wall: stone, top: isOld ? .slate : walk
            )
        }
        // The gatehouses stand high enough to walk under.
        parts += gates.map {
            MapSettlementPart(
                box: $0, base: 3.6, height: 2.2, rise: isOld ? 2 : 0, roof: isOld ? .hip : .flat, floors: 1,
                wall: stone, top: isOld ? .slate : walk
            )
        }
        return parts
    }

    /// The bridges over the river: their deck and the parapet on each side.
    var bridgeParts: [MapSettlementPart] {
        let isOld = settings.period == .fantasy
        let material: MapSettlementMaterial = settings.period == .future ? .deck : (isOld ? .stone : .concrete)
        let deck: MapSettlementMaterial = settings.period == .future ? .deck : .paving
        let meter = settings.pixelsPerMeter
        return bridges.flatMap { bridge -> [MapSettlementPart] in
            var parts = [MapSettlementPart(box: bridge, height: 0.5, wall: material, top: deck)]
            for side in [-1.0, 1.0] {
                let offset = side * (bridge.depth / 2 - 0.3 * meter)
                let rail = MapSettlementBox(
                    center: CGPoint(x: bridge.center.x + bridge.across.dx * offset, y: bridge.center.y + bridge.across.dy * offset),
                    width: bridge.width, depth: 0.5 * meter, angle: bridge.angle
                )
                parts.append(MapSettlementPart(box: rail, base: 0.5, height: 0.9, wall: material, top: material))
            }
            return parts
        }
    }

    /// The planks of the piers and landing stages, a little above the water.
    var pierParts: [MapSettlementPart] {
        piers.map { MapSettlementPart(box: $0, height: 0.6, wall: .darkWood, top: .planks) }
    }

    /// Every block that stands on the ground.
    var parts: [MapSettlementPart] {
        shoreworks + pierParts + buildings.flatMap(\.parts) + props + bridgeParts + wallParts
    }

    /// The relief of the map: level ground with the buildings, walls and trees standing on it.
    var terrain: MapTerrain {
        let longer = max(canvas.width, canvas.height)
        let pixelsPerMeter = settings.pixelsPerMeter
        // The blocks stand a little higher than they are wide on the table, so that a village reads from above.
        let lift = 1.2 * pixelsPerMeter / longer
        let blocks = parts.map { part in
            MapTerrainBuilding(
                x: part.box.center.x / canvas.width, y: part.box.center.y / canvas.height,
                width: part.box.width / longer, depth: part.box.depth / longer, angle: part.box.angle,
                height: part.height * lift, roof: part.rise * lift, wallColor: part.wall.rgb, roofColor: part.top.rgb,
                base: part.base * lift, roofStyle: part.roof, isRound: part.isRound, floors: part.floors,
                wallPattern: part.wall.texture?.rawValue, roofPattern: part.top.texture?.rawValue, shape: part.shape
            )
        }
        let scenery = trees.map { tree in
            MapTerrainScenery(
                kind: tree.isConifer ? .conifer : .broadleaf, x: tree.center.x / canvas.width, y: tree.center.y / canvas.height,
                radius: tree.radius / longer
            )
        }
        return .flat(
            buildings: blocks, scenery: scenery, sceneryWash: settings.look == .parchment ? 0.4 : 0, meter: pixelsPerMeter / longer
        )
    }
}
