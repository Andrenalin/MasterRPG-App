// @copyright André Trettin

import CoreGraphics
import Foundation

/// A generated village or city, in canvas points.
struct MapSettlement: Equatable, Sendable {
    struct Street: Equatable, Sendable {
        var points: [CGPoint]
        var width: Double
        var isMain: Bool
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
    var riverWidth = 0.0
    var piers: [MapSettlementBox] = []
    var square: [CGPoint] = []
    /// The stretches of the town wall, and its towers.
    var walls: [MapSettlementBox] = []
    var towers: [MapSettlementBox] = []
    var fields: [MapSettlementBox] = []
    var buildings: [Building] = []
    var places: [Place] = []
    var trees: [Tree] = []
    /// What stands in the open: wells, fountains and market stalls.
    var props: [MapSettlementPart] = []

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
        return parts
    }

    /// Every block that stands on the ground.
    var parts: [MapSettlementPart] {
        buildings.flatMap(\.parts) + props + wallParts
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
                wallPattern: part.wall.texture?.rawValue, roofPattern: part.top.texture?.rawValue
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
