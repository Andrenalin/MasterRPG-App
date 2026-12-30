// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import MapRPG
import simd

/// The trees, rocks and houses of a landscape map as low-poly solids, merged into one part per colour so that a forest is one
/// entity. The table has no lights (its materials are unlit), so the side toward the light is a part of a lighter colour.
/// Pure, so it is tested on iOS.
struct TableTerrainSceneryMesh: Equatable, Sendable {
    struct Color: Hashable, Comparable, Sendable {
        /// Red, green and blue as 0xRRGGBB.
        let rgb: UInt32
        /// Seen before in the flashlight mode and not lit now: drawn as dark as remembered ground.
        let isRemembered: Bool

        init(_ rgb: UInt32, isRemembered: Bool = false) {
            self.rgb = rgb
            self.isRemembered = isRemembered
        }

        static func < (lhs: Color, rhs: Color) -> Bool {
            (lhs.rgb, lhs.isRemembered ? 1 : 0) < (rhs.rgb, rhs.isRemembered ? 1 : 0)
        }

        /// The same colour on the side away from the light.
        var shaded: Color {
            let red = (rgb >> 16) & 0xFF
            let green = (rgb >> 8) & 0xFF
            let blue = rgb & 0xFF
            return Color((red * 3 / 4) << 16 | (green * 3 / 4) << 8 | (blue * 3 / 4))
        }

        var components: SIMD3<Float> {
            SIMD3<Float>(Float((rgb >> 16) & 0xFF), Float((rgb >> 8) & 0xFF), Float(rgb & 0xFF)) / 255
        }
    }

    var parts: [Color: TableStructureMesh.Part] = [:]
    /// The faces of the buildings that wear a texture of the app.
    var textured: [Surface: TableStructureMesh.Part] = [:]

    /// The corners of everything that stands on the ground.
    var positions: [SIMD3<Float>] {
        parts.values.flatMap(\.positions) + textured.values.flatMap(\.positions)
    }

    /// - Parameters:
    ///   - size: the image plane's extents (x and z, meters).
    ///   - metersPerPoint: the table's size of one map unit.
    static func make(terrain: TableTerrain, size: SIMD2<Float>, metersPerPoint: Float) -> TableTerrainSceneryMesh {
        var mesh = TableTerrainSceneryMesh()
        let canvas = terrain.canvas
        let longer = max(canvas.width, canvas.height)
        for item in terrain.terrain.scenery {
            guard let kind = MapTerrainScenery.Kind(rawValue: item.kind) else { continue }
            let point = CGPoint(x: item.x * canvas.width, y: item.y * canvas.height)
            // Nothing stands on ground the viewer cannot see.
            guard item.x >= 0, item.x <= 1, item.y >= 0, item.y <= 1, !terrain.isHidden(point) else { continue }
            let radius = Float(min(max(item.radius, 0), 0.05) * longer) * metersPerPoint
            guard radius > 0 else { continue }
            let base = SIMD3<Float>(
                Float(item.x - 0.5) * size.x,
                Float(terrain.relief(at: point)) * metersPerPoint,
                Float(item.y - 0.5) * size.y
            )
            let turn = Float((item.x * 977 + item.y * 613).truncatingRemainder(dividingBy: 1) * 2 * .pi)
            if kind.isPlace {
                mesh.addBase(of: kind) { offset in
                    var corner = base + SIMD3<Float>(offset.x, 0, offset.y) * radius
                    let spot = CGPoint(
                        x: Double(corner.x / size.x + 0.5) * canvas.width, y: Double(corner.z / size.y + 0.5) * canvas.height
                    )
                    guard CGRect(origin: .zero, size: canvas).contains(spot), !terrain.isHidden(spot) else { return nil }
                    // Just above the ground, so that the picture does not flicker through.
                    corner.y = Float(terrain.relief(at: spot)) * metersPerPoint + radius * 0.06
                    return corner
                }
            }
            mesh.add(kind, at: base, radius: radius, turn: turn)
        }
        for building in terrain.terrain.buildings ?? [] {
            let point = CGPoint(x: building.x * canvas.width, y: building.y * canvas.height)
            guard building.x >= 0, building.x <= 1, building.y >= 0, building.y <= 1, !terrain.isHidden(point) else { continue }
            mesh.add(building, at: point, terrain: terrain, size: size, metersPerPoint: metersPerPoint)
        }
        if let remembered = terrain.remembered {
            mesh.addRemembered(
                make(terrain: TableTerrain(terrain: remembered, canvas: canvas), size: size, metersPerPoint: metersPerPoint)
            )
        }
        return mesh
    }

    /// Takes on the solids of `other` as seen before.
    private mutating func addRemembered(_ other: TableTerrainSceneryMesh) {
        for (color, part) in other.parts {
            parts[Color(color.rgb, isRemembered: true), default: .init()].add(part)
        }
        for (surface, part) in other.textured {
            textured[Surface(textureId: surface.textureId, isShaded: surface.isShaded, isRemembered: true), default: .init()]
                .add(part)
        }
    }

    private mutating func add(_ kind: MapTerrainScenery.Kind, at base: SIMD3<Float>, radius r: Float, turn: Float) {
        switch kind {
        case .conifer:
            cone(at: base + [0, r * 0.3, 0], radius: r * 0.9, height: r * 2.3, sides: 6, turn: turn, lit: Color(0x4F7A46), dark: Color(0x2E5234))
            box(at: base, width: r * 0.22, height: r * 0.5, lit: Color(0x6E5236), dark: Color(0x4C3824))
        case .snowConifer:
            cone(at: base + [0, r * 0.3, 0], radius: r * 0.9, height: r * 1.5, sides: 6, turn: turn, lit: Color(0x5E7D6C), dark: Color(0x3C5A50))
            cone(at: base + [0, r * 1.3, 0], radius: r * 0.55, height: r * 1.3, sides: 6, turn: turn, lit: Color(0xF2F6F8), dark: Color(0xBCCBD4))
        case .broadleaf:
            box(at: base, width: r * 0.26, height: r * 0.8, lit: Color(0x7A5B3C), dark: Color(0x523C28))
            blob(at: base + [0, r * 0.55, 0], radius: r * 0.95, height: r * 1.5, turn: turn, lit: Color(0x739A48), dark: Color(0x46702F))
        case .palm:
            box(at: base, width: r * 0.2, height: r * 2.2, lit: Color(0x99744A), dark: Color(0x6C5034))
            for frond in 0..<6 {
                let angle = turn + Float(frond) * .pi / 3
                let out = SIMD3<Float>(cos(angle), 0, sin(angle))
                let side = SIMD3<Float>(-out.z, 0, out.x) * r * 0.28
                let top = base + [0, r * 2.2, 0]
                let tip = top + out * r * 1.25 - [0, r * 0.5, 0]
                let middle = top + out * r * 0.65 + [0, r * 0.12, 0]
                triangle(top, middle - side, tip, color: Color(0x5E9444))
                triangle(top, tip, middle + side, color: Color(0x477A36))
            }
        case .cactus:
            box(at: base, width: r * 0.42, height: r * 1.9, lit: Color(0x6E9A58), dark: Color(0x48703C))
            let arm = SIMD3<Float>(cos(turn), 0, sin(turn)) * r * 0.5
            box(at: base + arm + [0, r * 0.7, 0], width: r * 0.26, height: r * 0.8, lit: Color(0x6E9A58), dark: Color(0x48703C))
        case .rock:
            cone(at: base - [0, r * 0.15, 0], radius: r, height: r * 0.9, sides: 5, turn: turn, lit: Color(0x9C948A), dark: Color(0x6A635B))
        case .deadTree:
            box(at: base, width: r * 0.18, height: r * 2, lit: Color(0x7C6450), dark: Color(0x54432F))
            for branch in 0..<3 {
                let angle = turn + Float(branch) * 2.1
                let fork = base + [0, r * (0.9 + 0.35 * Float(branch)), 0]
                let tip = fork + SIMD3<Float>(cos(angle), 0.7, sin(angle)) * r * 0.7
                triangle(fork - [0, r * 0.1, 0], fork + [0, r * 0.1, 0], tip, color: Color(0x6A5440))
            }
        case .house:
            house(at: base, radius: r, turn: (turn / (2 * .pi) - 0.5) * 0.7)
        case .village, .city, .ruins, .watchtower, .castle, .temple, .lair, .stoneCircle, .pyramid, .jungleTemple:
            addPlace(kind, at: base, radius: r)
        }
    }

    // MARK: - Solids

    mutating func triangle(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, color: Color) {
        let start = UInt32(parts[color]?.positions.count ?? 0)
        let cross = simd_cross(b - a, c - a)
        let normal = simd_length_squared(cross) > 0 ? simd_normalize(cross) : SIMD3<Float>(0, 1, 0)
        parts[color, default: .init()].positions.append(contentsOf: [a, b, c])
        parts[color, default: .init()].normals.append(contentsOf: [normal, normal, normal])
        parts[color, default: .init()].coordinates.append(contentsOf: [.zero, .zero, .zero])
        parts[color, default: .init()].indices.append(contentsOf: [start, start + 1, start + 2])
    }

    /// Whether a side facing `outward` (x, z) is toward the light from the north west.
    func isLit(_ outward: SIMD2<Float>) -> Bool {
        simd_dot(outward, SIMD2<Float>(-0.65, -0.75)) > 0
    }

    private func ring(at center: SIMD3<Float>, radius: Float, sides: Int, turn: Float) -> [SIMD3<Float>] {
        (0..<sides).map { index in
            let angle = turn + Float(index) * 2 * .pi / Float(sides)
            return center + SIMD3<Float>(cos(angle) * radius, 0, sin(angle) * radius)
        }
    }

    mutating func cone(at center: SIMD3<Float>, radius: Float, height: Float, sides: Int, turn: Float, lit: Color, dark: Color) {
        let corners = ring(at: center, radius: radius, sides: sides, turn: turn)
        let apex = center + [0, height, 0]
        for index in corners.indices {
            let next = corners[(index + 1) % corners.count]
            let outward = (corners[index] + next) / 2 - center
            triangle(corners[index], apex, next, color: isLit([outward.x, outward.z]) ? lit : dark)
        }
    }

    /// The crown of a tree: two cones, base to base.
    private mutating func blob(at bottom: SIMD3<Float>, radius: Float, height: Float, turn: Float, lit: Color, dark: Color) {
        let center = bottom + [0, height * 0.45, 0]
        let corners = ring(at: center, radius: radius, sides: 6, turn: turn)
        let top = bottom + [0, height, 0]
        for index in corners.indices {
            let next = corners[(index + 1) % corners.count]
            let outward = (corners[index] + next) / 2 - center
            let color = isLit([outward.x, outward.z]) ? lit : dark
            triangle(corners[index], top, next, color: color)
            triangle(corners[index], next, bottom, color: dark)
        }
    }

    mutating func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, color: Color) {
        triangle(a, b, c, color: color)
        triangle(a, c, d, color: color)
    }

    mutating func box(at base: SIMD3<Float>, width: Float, height: Float, lit: Color, dark: Color) {
        let half = width / 2
        let corners: [SIMD3<Float>] = [[-half, 0, -half], [half, 0, -half], [half, 0, half], [-half, 0, half]].map { base + $0 }
        let up = SIMD3<Float>(0, height, 0)
        for index in corners.indices {
            let next = corners[(index + 1) % 4]
            let outward = (corners[index] + next) / 2 - base
            quad(corners[index], next, next + up, corners[index] + up, color: isLit([outward.x, outward.z]) ? lit : dark)
        }
        quad(corners[0] + up, corners[1] + up, corners[2] + up, corners[3] + up, color: lit)
    }

    private mutating func house(at base: SIMD3<Float>, radius: Float, turn: Float) {
        let along = SIMD3<Float>(cos(turn), 0, sin(turn)) * radius * 1.25
        let across = SIMD3<Float>(-sin(turn), 0, cos(turn)) * radius * 0.85
        let wall = SIMD3<Float>(0, radius * 0.8, 0)
        let ridge = SIMD3<Float>(0, radius * 1.55, 0)
        let a = base - along - across
        let b = base + along - across
        let c = base + along + across
        let d = base - along + across
        quad(a, b, b + wall, a + wall, color: Color(0xE2D5B8))
        quad(b, c, c + wall, b + wall, color: Color(0xB8AA8C))
        quad(c, d, d + wall, c + wall, color: Color(0xB8AA8C))
        quad(d, a, a + wall, d + wall, color: Color(0xE2D5B8))
        let front = base + along + ridge
        let back = base - along + ridge
        triangle(b + wall, c + wall, front, color: Color(0xB8AA8C))
        triangle(d + wall, a + wall, back, color: Color(0xE2D5B8))
        quad(a + wall, b + wall, front, back, color: Color(0xBA6446))
        quad(c + wall, d + wall, back, front, color: Color(0x86412F))
    }
}

private extension TableStructureMesh.Part {
    /// Takes on the triangles of `other`.
    mutating func add(_ other: TableStructureMesh.Part) {
        let start = UInt32(positions.count)
        positions.append(contentsOf: other.positions)
        normals.append(contentsOf: other.normals)
        coordinates.append(contentsOf: other.coordinates)
        indices.append(contentsOf: other.indices.map { $0 + start })
    }
}

#endif
