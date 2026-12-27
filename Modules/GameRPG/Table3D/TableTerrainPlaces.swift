// @copyright André Trettin

#if !os(tvOS)

import MapRPG
import simd

/// The villages, cities and landmarks of a landscape as low-poly models. They stand where the map picture has their
/// drawing, so their footprints follow it.
extension TableTerrainSceneryMesh {
    private static let stone = (lit: Color(0xA8A5A0), dark: Color(0x757277))
    private static let plaster = (lit: Color(0xD8D2C0), dark: Color(0xAAA390))
    private static let thatch = (lit: Color(0x9C7646), dark: Color(0x725434))
    private static let tile = (lit: Color(0xB45A40), dark: Color(0x813C2C))
    private static let slate = (lit: Color(0x50688E), dark: Color(0x38496A))
    private static let sandstone = (lit: Color(0xCE9C50), dark: Color(0x966C38))
    private static let brick = (lit: Color(0x9C5840), dark: Color(0x6E3C2E))
    private static let rock = (lit: Color(0x7C706A), dark: Color(0x534A48))
    private static let shadow = Color(0x26201E)

    /// The drawing of a place lies on the map picture, which is the ground of the table, and is larger than the model that
    /// stands on it. A low base under the model covers it, like the base of a miniature, and follows the ground.
    ///
    /// - Parameter corner: where a spot given in radiuses toward the east and the south of the place lies on the ground;
    ///   `nil` where no base belongs, such as on ground the viewer cannot see.
    mutating func addBase(of kind: MapTerrainScenery.Kind, corner: (SIMD2<Float>) -> SIMD3<Float>?) {
        let (middle, half, color) = Self.base(of: kind)
        let rings = 4
        let segments = 24
        let corners = (0...rings).map { ring in
            (0..<segments).map { segment in
                let angle = Float(segment) * 2 * .pi / Float(segments)
                return corner(middle + SIMD2<Float>(cos(angle), sin(angle)) * half * (Float(ring) / Float(rings)))
            }
        }
        for ring in 0..<rings {
            let tint = ring == rings - 1 ? color.shaded : color
            for segment in 0..<segments {
                let next = (segment + 1) % segments
                if let a = corners[ring][segment], let b = corners[ring + 1][segment], let c = corners[ring + 1][next] {
                    triangle(a, b, c, color: tint)
                }
                // The innermost ring is the middle itself, so it has no second triangle.
                if ring > 0, let a = corners[ring][segment], let c = corners[ring + 1][next], let d = corners[ring][next] {
                    triangle(a, c, d, color: tint)
                }
            }
        }
    }

    /// The middle and half extents of the base under a place, in its radiuses toward the east and the south: what its
    /// drawing on the map covers.
    private static func base(of kind: MapTerrainScenery.Kind) -> (middle: SIMD2<Float>, half: SIMD2<Float>, color: Color) {
        switch kind {
        case .village: ([0, -0.2], [1.2, 1.1], Color(0x8E8A58))
        case .city: ([0, 0.08], [1.2, 1], Color(0x9C9668))
        case .ruins: ([0, -0.05], [1.15, 0.95], Color(0x85866A))
        case .watchtower: ([0, -0.35], [0.85, 1.35], Color(0x85866A))
        case .castle: ([0, -0.2], [1.35, 1.12], Color(0x958C70))
        case .temple: ([0, -0.2], [1.1, 1.1], Color(0x958C70))
        case .lair: ([0, 0], [1.15, 0.9], Color(0x716759))
        case .stoneCircle: ([0, 0.05], [1.15, 0.9], Color(0x85866A))
        case .pyramid: ([0, -0.05], [1.2, 0.95], Color(0xC2A56C))
        case .jungleTemple: ([0, -0.1], [1.2, 1], Color(0x66744A))
        case .conifer, .broadleaf, .palm, .cactus, .rock, .deadTree, .house, .snowConifer: ([0, 0], .zero, Color(0x000000))
        }
    }

    mutating func addPlace(_ kind: MapTerrainScenery.Kind, at base: SIMD3<Float>, radius r: Float) {
        /// A spot on the ground given in radiuses from the middle, toward the east and the south.
        func spot(_ x: Float, _ z: Float) -> SIMD3<Float> {
            base + SIMD3<Float>(x, 0, z) * r
        }
        switch kind {
        case .village:
            home(at: spot(0, 0.2), along: r * 0.72, across: r * 0.45, wall: r * 0.5, rise: r * 0.55, roof: Self.thatch)
            box(at: spot(0.43, 0.2), width: r * 0.16, height: r * 1.15, lit: Self.stone.lit, dark: Self.stone.dark)
        case .city:
            addCity(at: base, radius: r)
        case .ruins:
            tower(at: spot(-0.55, 0.05), width: r * 0.36, height: r * 0.95)
            box(at: spot(-0.66, -0.02), width: r * 0.14, height: r * 1.2, lit: Self.stone.lit, dark: Self.stone.dark)
            wall(from: spot(-0.34, 0.2), to: spot(0.1, 0.05), height: r * 0.42, thickness: r * 0.12)
            wall(from: spot(0.1, 0.05), to: spot(0.45, 0.25), height: r * 0.26, thickness: r * 0.12)
            box(at: spot(0.72, 0.3), width: r * 0.16, height: r * 0.62, lit: Self.stone.lit, dark: Self.stone.dark)
            for (x, z, size) in [(-0.1, 0.45, 0.13), (0.22, 0.4, 0.09), (0.45, 0.52, 0.11)] as [(Float, Float, Float)] {
                cone(at: spot(x, z), radius: r * size, height: r * size, sides: 5, turn: x * 9, lit: Self.stone.lit, dark: Self.stone.dark)
            }
        case .watchtower:
            tower(at: spot(0, 0.2), width: r * 0.62, height: r * 1.5, battlements: true)
            box(at: spot(0, 0.2) + [0, r * 1.5, 0], width: r * 0.05, height: r * 0.6, lit: Self.thatch.dark, dark: Self.thatch.dark)
            let pole = spot(0, 0.2) + [0, r * 2.1, 0]
            triangle(pole, pole + [r * 0.45, -r * 0.1, 0], pole - [0, r * 0.22, 0], color: Self.tile.lit)
        case .castle:
            let corners = [spot(-0.75, -0.2), spot(0.75, -0.2), spot(0.75, 0.45), spot(-0.75, 0.45)]
            for index in corners.indices {
                wall(from: corners[index], to: corners[(index + 1) % 4], height: r * 0.45, thickness: r * 0.14)
                tower(at: corners[index], width: r * 0.3, height: r * 0.8, battlements: true)
            }
            tower(at: spot(0, -0.05), width: r * 0.55, height: r * 0.85, roof: Self.tile)
        case .temple:
            tower(at: spot(-0.26, 0.05), width: r * 0.34, height: r * 0.95, roof: Self.slate, stone: Self.sandstone)
            home(at: spot(0.3, 0.22), along: r * 0.34, across: r * 0.26, wall: r * 0.36, rise: r * 0.3, roof: Self.slate)
            home(at: spot(-0.4, 0.46), along: r * 0.24, across: r * 0.16, wall: r * 0.2, rise: r * 0.2, roof: Self.slate)
        case .lair:
            cone(at: spot(-0.08, 0), radius: r * 0.82, height: r * 1.1, sides: 7, turn: 0.4, lit: Self.rock.lit, dark: Self.rock.dark)
            cone(at: spot(0.45, 0.1), radius: r * 0.55, height: r * 0.8, sides: 6, turn: 1.1, lit: Self.rock.lit, dark: Self.rock.dark)
            // The mouth of the cave, just in front of the rock.
            triangle(spot(-0.36, 0.84), spot(-0.04, 0.5) + [0, r * 0.52, 0], spot(0.28, 0.84), color: Self.shadow)
        case .stoneCircle:
            for index in 0..<9 {
                let angle = Float(index) * 2 * .pi / 9 + 0.3
                box(
                    at: spot(cos(angle) * 0.8, sin(angle) * 0.6 + 0.15), width: r * 0.2, height: r * (index % 2 == 0 ? 0.5 : 0.38),
                    lit: Self.stone.lit, dark: Self.stone.dark
                )
            }
        case .pyramid:
            cone(at: spot(0, 0), radius: r * 1.1, height: r, sides: 4, turn: .pi / 4, lit: Self.sandstone.lit, dark: Self.sandstone.dark)
        case .jungleTemple:
            for step in 0..<4 {
                box(
                    at: spot(0, 0) + [0, Float(step) * r * 0.22, 0], width: r * (1.6 - Float(step) * 0.34), height: r * 0.22,
                    lit: Self.brick.lit, dark: Self.sandstone.dark
                )
            }
            home(at: spot(0, 0) + [0, r * 0.88, 0], along: r * 0.2, across: r * 0.16, wall: r * 0.22, rise: r * 0.14, roof: Self.brick)
        case .conifer, .broadleaf, .palm, .cactus, .rock, .deadTree, .house, .snowConifer:
            break
        }
    }

    /// The ring of wall with its towers and gate, the keep at the back and the roofs inside.
    private mutating func addCity(at base: SIMD3<Float>, radius r: Float) {
        func spot(_ x: Float, _ z: Float) -> SIMD3<Float> {
            base + SIMD3<Float>(x, 0, z) * r
        }
        let corners = 12
        let ring = (0..<corners).map { index in
            let angle = Float(index) * 2 * .pi / Float(corners) + .pi / Float(corners)
            return spot(cos(angle) * 0.98, sin(angle) * 0.56 + 0.12)
        }
        for index in ring.indices {
            wall(from: ring[index], to: ring[(index + 1) % corners], height: r * 0.22, thickness: r * 0.08)
            if index % 2 == 1 { tower(at: ring[index], width: r * 0.17, height: r * 0.34, battlements: true) }
        }
        tower(at: spot(-0.42, -0.2), width: r * 0.24, height: r * 0.5, battlements: true)
        tower(at: spot(0.42, -0.2), width: r * 0.24, height: r * 0.5, battlements: true)
        home(at: spot(0, -0.2), along: r * 0.34, across: r * 0.14, wall: r * 0.34, rise: r * 0.24, roof: Self.tile)
        let roofs: [(Float, Float)] = [
            (-0.56, -0.08), (0.52, -0.1), (0.7, 0.1), (-0.72, 0.12), (-0.34, 0.08), (0.3, 0.1), (-0.02, 0.16),
            (-0.54, 0.3), (0.52, 0.32), (-0.2, 0.36), (0.18, 0.38), (0.0, 0.52)
        ]
        for roof in roofs {
            home(at: spot(roof.0, roof.1), along: r * 0.1, across: r * 0.07, wall: r * 0.08, rise: r * 0.11, roof: Self.thatch)
        }
    }

    /// A house whose ridge runs from west to east.
    private mutating func home(
        at base: SIMD3<Float>, along: Float, across: Float, wall: Float, rise: Float, roof: (lit: Color, dark: Color)
    ) {
        let up = SIMD3<Float>(0, wall, 0)
        let a = base + [-along, 0, -across]
        let b = base + [along, 0, -across]
        let c = base + [along, 0, across]
        let d = base + [-along, 0, across]
        quad(a, b, b + up, a + up, color: Self.plaster.lit)
        quad(b, c, c + up, b + up, color: Self.plaster.dark)
        quad(c, d, d + up, c + up, color: Self.plaster.dark)
        quad(d, a, a + up, d + up, color: Self.plaster.lit)
        let east = base + [along, wall + rise, 0]
        let west = base + [-along, wall + rise, 0]
        triangle(b + up, c + up, east, color: Self.plaster.dark)
        triangle(d + up, a + up, west, color: Self.plaster.lit)
        quad(a + up, b + up, east, west, color: roof.lit)
        quad(c + up, d + up, west, east, color: roof.dark)
    }

    /// A round tower, with a pointed roof, battlements or a broken top.
    private mutating func tower(
        at base: SIMD3<Float>, width: Float, height: Float, battlements: Bool = false, roof: (lit: Color, dark: Color)? = nil,
        stone: (lit: Color, dark: Color) = Self.stone
    ) {
        let radius = width / 2
        let sides = 8
        let ring = (0..<sides).map { index in
            let angle = Float(index) * 2 * .pi / Float(sides)
            return base + SIMD3<Float>(cos(angle) * radius, 0, sin(angle) * radius)
        }
        let up = SIMD3<Float>(0, height, 0)
        let middle = base + up
        for index in ring.indices {
            let next = ring[(index + 1) % sides]
            let outward = (ring[index] + next) / 2 - base
            quad(ring[index], next, next + up, ring[index] + up, color: isLit([outward.x, outward.z]) ? stone.lit : stone.dark)
            triangle(ring[index] + up, next + up, middle, color: stone.dark)
            if battlements, index % 2 == 0 {
                box(at: (ring[index] + next) / 2 + up, width: radius * 0.45, height: radius * 0.4, lit: stone.lit, dark: stone.dark)
            }
        }
        if let roof {
            cone(at: middle, radius: radius * 1.25, height: width * 1.2, sides: sides, turn: 0, lit: roof.lit, dark: roof.dark)
        }
    }

    private mutating func wall(from start: SIMD3<Float>, to end: SIMD3<Float>, height: Float, thickness: Float) {
        let line = end - start
        guard simd_length_squared(line) > 0 else { return }
        let side = simd_normalize(SIMD3<Float>(-line.z, 0, line.x)) * thickness / 2
        let up = SIMD3<Float>(0, height, 0)
        for offset in [side, -side] {
            let color = isLit([offset.x, offset.z]) ? Self.stone.lit : Self.stone.dark
            quad(start + offset, end + offset, end + offset + up, start + offset + up, color: color)
        }
        quad(start + side + up, end + side + up, end - side + up, start - side + up, color: Self.stone.lit)
    }
}

#endif
