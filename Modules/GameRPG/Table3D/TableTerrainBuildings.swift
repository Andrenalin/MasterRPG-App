// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import MapRPG
import simd

// The houses, towers and walls of a village or city as solids: blocks, square or round, under flat, pitched, pointed or
// domed roofs, with their windows and doors. A face wears a texture of the app or a plain colour.
extension TableTerrainSceneryMesh {
    /// The faces that wear one texture on one side of the light.
    struct Surface: Hashable, Sendable {
        let textureId: UUID
        let isShaded: Bool
        /// Seen before in the flashlight mode and not lit now.
        var isRemembered = false
    }

    /// The length of one repeat of a texture on a building, in meters of the map.
    private static let textureMeters: Float = 5
    /// How many sides a round block has.
    private static let sides = 16

    private struct Material {
        let textureId: UUID?
        let color: Color
    }

    /// What one building is drawn with.
    private struct Block {
        let wall: Material
        let roof: Material
        /// The repeat of a texture, in table meters.
        let tile: Float
        /// A meter of the map on the table; 0 when the terrain does not say, and then there are no windows.
        let meter: Float
    }

    mutating func add(
        _ building: MapTerrainBuilding, at point: CGPoint, terrain: TableTerrain, size: SIMD2<Float>, metersPerPoint: Float
    ) {
        let canvas = terrain.canvas
        let longer = Float(max(canvas.width, canvas.height)) * metersPerPoint
        let ground = Float(terrain.relief(at: point)) * metersPerPoint
        let bottom = ground + Float(min(max(building.base ?? 0, 0), 0.25)) * longer
        let height = Float(min(max(building.height, 0), 0.25)) * longer
        let rise = Float(min(max(building.roof, 0), 0.25)) * longer
        guard height > 0 else { return }
        let meter = Float(min(max(terrain.terrain.meter ?? 0, 0), 0.05)) * longer
        let block = Block(
            wall: Material(textureId: building.wallTextureId, color: Color(UInt32(clamping: building.wallColor))),
            roof: Material(textureId: building.roofTextureId, color: Color(UInt32(clamping: building.roofColor))),
            tile: meter > 0 ? meter * Self.textureMeters : longer / 60,
            meter: meter
        )
        func place(_ corner: CGPoint) -> SIMD3<Float> {
            SIMD3<Float>(Float(corner.x / canvas.width - 0.5) * size.x, bottom, Float(corner.y / canvas.height - 0.5) * size.y)
        }
        let corners = building.footprint(canvas: canvas).map(place)
        let center = corners.reduce(SIMD3<Float>.zero, +) / 4
        let isRound = building.isRound == true
        // A shape of a newer version is a plain block.
        let shape = building.shape.flatMap(MapTerrainBuilding.Shape.init(rawValue:)) ?? .block
        switch shape {
        case .sails, .rotor:
            addBlades(corners: corners, height: height, isRotor: shape == .rotor, block: block)
            return
        case .wheel:
            addWheel(corners: corners, height: height, block: block)
            return
        case .boat:
            addHull(corners: corners, height: height, center: center, block: block)
            return
        case .block:
            break
        }
        let ring: [SIMD3<Float>]
        if isRound {
            let along = (corners[1] - corners[0]) / 2
            let across = (corners[3] - corners[0]) / 2
            ring = (0..<Self.sides).map { index in
                let angle = Float(index) * 2 * .pi / Float(Self.sides)
                return center + along * cos(angle) + across * sin(angle)
            }
        } else {
            ring = corners
        }

        addWalls(ring, height: height, center: center, block: block)
        if let floors = building.floors, floors > 0, block.meter > 0 {
            addWindows(ring, height: height, center: center, floors: min(floors, 30), hasDoor: (building.base ?? 0) == 0, block: block)
        }
        let top = ring.map { $0 + [0, height, 0] }
        let middle = center + [0, height, 0]
        let style = MapTerrainBuilding.Roof(rawValue: building.roofStyle) ?? .flat
        if rise <= 0 || style == .flat {
            fan(top, apex: middle, block.roof, block: block)
        } else if style == .dome {
            if isRound {
                addDome(top, middle: middle, rise: rise, block: block)
            } else {
                addVault(top, rise: rise, block: block)
            }
        } else if isRound || style == .spire {
            fan(top, apex: middle + [0, rise, 0], block.roof, block: block)
        } else if style == .lean {
            addLean(top, rise: rise, block: block)
        } else {
            addPitched(top, rise: rise, isHipped: style == .hip, block: block)
        }
    }

    // MARK: - Standing shapes

    /// The four sails of a windmill, or the three blades of a turbine, upright across the block's width.
    private mutating func addBlades(corners: [SIMD3<Float>], height: Float, isRotor: Bool, block: Block) {
        let across = corners[1] - corners[0]
        let radius = height / 2
        guard simd_length(across) > 0, radius > 0 else { return }
        let along = simd_normalize(across)
        let hub = (corners[0] + corners[2]) / 2 + SIMD3<Float>(0, radius, 0)
        // Before the hub, so that the sails do not flicker on the cap behind them.
        let front = -simd_normalize(corners[3] - corners[0]) * radius * 0.02
        let count = isRotor ? 3 : 4
        for blade in 0..<count {
            let angle = (isRotor ? Float.pi / 2 : Float.pi / 4) + Float(blade) * 2 * .pi / Float(count)
            let out = along * cos(angle) + SIMD3<Float>(0, sin(angle), 0)
            let side = along * -sin(angle) + SIMD3<Float>(0, cos(angle), 0)
            func spot(_ distance: Float, _ offset: Float, _ before: Float = 0) -> SIMD3<Float> {
                hub + out * distance * radius + side * offset * radius + front * (1 + before)
            }
            if isRotor {
                face([spot(0, -0.05), spot(1, -0.015), spot(1, 0.015), spot(0.12, 0.1)], block.roof, isShaded: blade == 2, tile: block.tile)
            } else {
                face([spot(0, -0.035, 0.5), spot(1.0, -0.035, 0.5), spot(1.0, 0.035, 0.5), spot(0, 0.035, 0.5)], block.wall, isShaded: false, tile: block.tile)
                face([spot(0.18, 0.02), spot(0.98, 0.02), spot(0.98, 0.27), spot(0.18, 0.27)], block.roof, isShaded: blade > 1, tile: block.tile)
            }
        }
    }

    /// A water wheel: two rims joined by the paddles, with spokes to the hub.
    private mutating func addWheel(corners: [SIMD3<Float>], height: Float, block: Block) {
        let across = corners[1] - corners[0]
        let radius = height / 2
        guard simd_length(across) > 0, radius > 0 else { return }
        let along = simd_normalize(across)
        let thickness = corners[3] - corners[0]
        let hub = (corners[0] + corners[1]) / 2 + SIMD3<Float>(0, radius, 0)
        let count = 12
        func spot(_ step: Int, _ share: Float) -> SIMD3<Float> {
            let angle = Float(step) * 2 * .pi / Float(count)
            return hub + (along * cos(angle) + SIMD3<Float>(0, sin(angle), 0)) * radius * share
        }
        for step in 0..<count {
            for offset in [SIMD3<Float>.zero, thickness] {
                // The rim on each side, and a spoke at every other step.
                face(
                    [spot(step, 0.82) + offset, spot(step, 0.92) + offset, spot(step + 1, 0.92) + offset, spot(step + 1, 0.82) + offset],
                    block.wall, isShaded: offset != .zero, tile: block.tile
                )
                if step.isMultiple(of: 2) {
                    let side = simd_cross(spot(step, 1) - hub, thickness)
                    let narrow = simd_length_squared(side) > 0 ? simd_normalize(side) * radius * 0.04 : .zero
                    face(
                        [hub - narrow + offset, spot(step, 0.86) - narrow + offset, spot(step, 0.86) + narrow + offset, hub + narrow + offset],
                        block.wall, isShaded: false, tile: block.tile
                    )
                }
            }
            // The paddle across the wheel.
            face(
                [spot(step, 0.8), spot(step, 0.8) + thickness, spot(step, 1) + thickness, spot(step, 1)],
                block.roof, isShaded: step >= count / 2, tile: block.tile
            )
        }
    }

    /// The hull of a boat: a pointed bow, sides that lean in toward the keel, and the deck.
    private mutating func addHull(corners: [SIMD3<Float>], height: Float, center: SIMD3<Float>, block: Block) {
        let along = corners[1] - corners[0]
        let across = corners[3] - corners[0]
        let outline: [(Float, Float)] = [(-0.5, -0.34), (0.12, -0.5), (0.5, 0), (0.12, 0.5), (-0.5, 0.34)]
        let deck = outline.map { center + along * $0.0 + across * $0.1 + SIMD3<Float>(0, height, 0) }
        let keel = outline.map { center + along * $0.0 * 0.84 + across * $0.1 * 0.6 }
        for index in deck.indices {
            let next = (index + 1) % deck.count
            let outward = (deck[index] + deck[next]) / 2 - center
            face([keel[index], keel[next], deck[next], deck[index]], block.wall, isShaded: !isLit([outward.x, outward.z]), tile: block.tile)
        }
        fan(deck, apex: center + SIMD3<Float>(0, height, 0), block.roof, block: block)
    }

    // MARK: - Walls

    private mutating func addWalls(_ ring: [SIMD3<Float>], height: Float, center: SIMD3<Float>, block: Block) {
        let up = SIMD3<Float>(0, height, 0)
        for index in ring.indices {
            let next = ring[(index + 1) % ring.count]
            let outward = (ring[index] + next) / 2 - center
            face([ring[index], next, next + up, ring[index] + up], block.wall, isShaded: !isLit([outward.x, outward.z]), tile: block.tile)
        }
    }

    /// Rows of windows, one per floor, and a door in the front of a block that stands on the ground.
    private mutating func addWindows(
        _ ring: [SIMD3<Float>], height: Float, center: SIMD3<Float>, floors: Int, hasDoor: Bool, block: Block
    ) {
        let meter = block.meter
        let storey = height / Float(floors)
        let isRound = ring.count > 4
        for index in ring.indices {
            // A round block has a window on every fourth side.
            if isRound, index % 4 != 1 { continue }
            let start = ring[index]
            let end = ring[(index + 1) % ring.count]
            let length = simd_distance(start, end)
            guard length > 0 else { continue }
            let direction = (end - start) / length
            var outward = SIMD3<Float>(-direction.z, 0, direction.x)
            if simd_dot(outward, (start + end) / 2 - center) < 0 { outward = -outward }
            let isLit = isLit([outward.x, outward.z])
            // A hand's width before the wall, so that the two do not flicker.
            let off = outward * meter * 0.08
            // Compared before it is converted: a crafted map can make a meter so small that the quotient fits no Int.
            let fitting = length / (meter * 2.6)
            let count = isRound ? 1 : fitting < 12 ? Int(fitting) : 12
            guard count > 0 else { continue }
            let width = isRound ? min(length * 0.6, meter) : meter
            for window in 0..<count {
                let middle = start + direction * length * (Float(window) + 0.5) / Float(count) + off
                let left = middle - direction * width / 2
                let right = middle + direction * width / 2
                for level in 0..<floors {
                    let isDoor = hasDoor && !isRound && index == 0 && level == 0 && window == count / 2
                    let low = SIMD3<Float>(0, Float(level) * storey + (isDoor ? 0 : storey * 0.3), 0)
                    let high = SIMD3<Float>(0, Float(level) * storey + storey * 0.75, 0)
                    let color = isDoor ? Color(0x4A2E1A) : (isLit ? Color(0x3C4E63) : Color(0x2A3848))
                    face([left + low, right + low, right + high, left + high], Material(textureId: nil, color: color), isShaded: false, tile: block.tile)
                }
            }
        }
    }

    // MARK: - Roofs

    /// A flat top, a pyramid or a cone: a triangle from every side to one point.
    private mutating func fan(_ ring: [SIMD3<Float>], apex: SIMD3<Float>, _ material: Material, block: Block) {
        for index in ring.indices {
            let next = ring[(index + 1) % ring.count]
            let outward = (ring[index] + next) / 2 - apex
            let isFlat = abs(ring[index].y - apex.y) < 0.000_001
            face([ring[index], next, apex], material, isShaded: !isFlat && !isLit([outward.x, outward.z]), tile: block.tile)
        }
    }

    /// Two slopes with gables, or with `isHipped` four slopes under a ridge along the longer side.
    private mutating func addPitched(_ top: [SIMD3<Float>], rise: Float, isHipped: Bool, block: Block) {
        let lift = SIMD3<Float>(0, rise, 0)
        let width = simd_distance(top[0], top[1])
        let depth = simd_distance(top[1], top[2])
        // A hipped ridge runs along the longer side; a gabled one along the width, from end to end.
        let isDeep = isHipped && depth > width
        let ring = isDeep ? [top[1], top[2], top[3], top[0]] : top
        let along = ring[1] - ring[0]
        // A hipped end slopes in as far as half the shorter side.
        let shorten = isHipped && simd_length(along) > 0 ? simd_normalize(along) * (min(width, depth) / 2) : SIMD3<Float>.zero
        let first = (ring[0] + ring[3]) / 2 + lift + shorten
        let second = (ring[1] + ring[2]) / 2 + lift - shorten
        let center = (top[0] + top[2]) / 2
        func slope(_ points: [SIMD3<Float>]) {
            let outward = (points[0] + points[1]) / 2 - center
            face(points, block.roof, isShaded: !isLit([outward.x, outward.z]), tile: block.tile)
        }
        slope([ring[0], ring[1], second, first])
        slope([ring[2], ring[3], first, second])
        for end in [[ring[1], ring[2], second], [ring[3], ring[0], first]] {
            if isHipped {
                slope(end)
            } else {
                let outward = (end[0] + end[1]) / 2 - center
                face(end, block.wall, isShaded: !isLit([outward.x, outward.z]), tile: block.tile)
            }
        }
    }

    /// One slope rising toward the back, and the wall under it.
    private mutating func addLean(_ top: [SIMD3<Float>], rise: Float, block: Block) {
        let lift = SIMD3<Float>(0, rise, 0)
        let back = [top[2] + lift, top[3] + lift]
        face([top[0], top[1], back[0], back[1]], block.roof, isShaded: false, tile: block.tile)
        face([top[2], top[3], back[1], back[0]], block.wall, isShaded: true, tile: block.tile)
        face([top[1], top[2], back[0]], block.wall, isShaded: true, tile: block.tile)
        face([top[3], top[0], back[1]], block.wall, isShaded: false, tile: block.tile)
    }

    private mutating func addDome(_ ring: [SIMD3<Float>], middle: SIMD3<Float>, rise: Float, block: Block) {
        let steps = 4
        func circle(_ step: Int) -> [SIMD3<Float>] {
            let angle = Float(step) / Float(steps) * .pi / 2
            return ring.map { middle + ($0 - middle) * cos(angle) + [0, rise * sin(angle), 0] }
        }
        for step in 0..<steps {
            let low = circle(step)
            let high = circle(step + 1)
            for index in low.indices {
                let next = (index + 1) % low.count
                let outward = (low[index] + low[next]) / 2 - middle
                let isShaded = step < steps - 1 && !isLit([outward.x, outward.z])
                if step == steps - 1 {
                    face([low[index], low[next], high[index]], block.roof, isShaded: isShaded, tile: block.tile)
                } else {
                    face([low[index], low[next], high[next], high[index]], block.roof, isShaded: isShaded, tile: block.tile)
                }
            }
        }
    }

    /// A round roof over a square block: a vault along the width.
    private mutating func addVault(_ top: [SIMD3<Float>], rise: Float, block: Block) {
        let steps = 6
        let across = top[3] - top[0]
        let along = top[1] - top[0]
        func point(_ step: Int) -> SIMD3<Float> {
            let angle = Float(step) / Float(steps) * .pi
            return top[0] + across * (1 - cos(angle)) / 2 + [0, rise * sin(angle), 0]
        }
        let center = (top[0] + top[2]) / 2
        for step in 0..<steps {
            let low = point(step)
            let high = point(step + 1)
            let outward = (low + high) / 2 + along / 2 - center
            face([low, low + along, high + along, high], block.roof, isShaded: !isLit([outward.x, outward.z]), tile: block.tile)
        }
        // The two ends.
        for (offset, isFar) in [(SIMD3<Float>.zero, false), (along, true)] {
            let outward = isFar ? along : -along
            for step in 1..<steps {
                face(
                    [top[0] + offset, point(step) + offset, point(step + 1) + offset], block.wall,
                    isShaded: !isLit([outward.x, outward.z]), tile: block.tile
                )
            }
        }
    }

    // MARK: - Faces

    /// A flat polygon. A texture lies on it in repeats of `tile`, its rows along the first side.
    private mutating func face(_ points: [SIMD3<Float>], _ material: Material, isShaded: Bool, tile: Float) {
        guard points.count >= 3 else { return }
        let first = points[1] - points[0]
        let cross = simd_cross(first, points[points.count - 1] - points[0])
        let normal = simd_length_squared(cross) > 0 ? simd_normalize(cross) : SIMD3<Float>(0, 1, 0)
        let across = simd_length_squared(first) > 0 ? simd_normalize(first) : SIMD3<Float>(1, 0, 0)
        var upward = simd_cross(normal, across)
        if upward.y < 0 { upward = -upward }
        let coordinates = points.map { point in
            SIMD2<Float>(simd_dot(point - points[0], across), simd_dot(point - points[0], upward)) / max(tile, 0.000_001)
        }
        func append(to part: inout TableStructureMesh.Part) {
            let start = UInt32(part.positions.count)
            part.positions.append(contentsOf: points)
            part.normals.append(contentsOf: repeatElement(normal, count: points.count))
            part.coordinates.append(contentsOf: coordinates)
            for index in 1..<(points.count - 1) {
                part.indices.append(contentsOf: [start, start + UInt32(index), start + UInt32(index + 1)])
            }
        }
        if let textureId = material.textureId {
            append(to: &textured[Surface(textureId: textureId, isShaded: isShaded), default: .init()])
        } else {
            append(to: &parts[isShaded ? material.color.shaded : material.color, default: .init()])
        }
    }
}

#endif
