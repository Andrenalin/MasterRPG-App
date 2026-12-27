// @copyright André Trettin

import CoreGraphics
import simd

extension MapLandscapeRenderer {
    /// The drawing of a village, city or landmark. A painted or parchment map shows it seen from the south and a little
    /// from above, as the drawn maps of old do; a topographic map has a plain sign.
    func drawPlace(_ kind: MapTerrainScenery.Kind, at center: CGPoint, radius: Double, in context: CGContext) {
        let brush = MapPlaceBrush(renderer: self, context: context, center: center, radius: radius)
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        guard look != .topographic else {
            brush.sign(kind)
            return
        }
        switch kind {
        case .village: brush.village()
        case .city: brush.city()
        case .ruins: brush.ruins()
        case .watchtower: brush.watchtower()
        case .castle: brush.castle()
        case .temple: brush.temple()
        case .lair: brush.lair()
        case .stoneCircle: brush.stoneCircle()
        case .pyramid: brush.pyramid()
        case .jungleTemple: brush.jungleTemple()
        case .conifer, .broadleaf, .palm, .cactus, .rock, .deadTree, .house, .snowConifer: break
        }
    }
}

/// Draws one place. Points are given in radiuses from its middle, with y downward.
private struct MapPlaceBrush {
    typealias Color = MapLandscapeRenderer.Color

    let renderer: MapLandscapeRenderer
    let context: CGContext
    let center: CGPoint
    let radius: Double

    private static let stone = Color(150, 148, 146)
    private static let stoneShade = Color(104, 102, 104)
    private static let plaster = Color(196, 190, 178)
    private static let thatch = Color(150, 112, 68)
    private static let thatchShade = Color(112, 82, 50)
    private static let tile = Color(172, 82, 58)
    private static let slate = Color(70, 92, 128)
    private static let sandstone = Color(196, 148, 76)
    private static let sandstoneShade = Color(146, 104, 54)
    private static let brick = Color(150, 82, 58)
    private static let dark = Color(38, 32, 30)

    private func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: center.x + x * radius, y: center.y + y * radius)
    }

    /// A colour as the look of the map wears it.
    private func tinted(_ color: Color) -> Color {
        renderer.look == .parchment ? simd_mix(color, MapLandscapeRenderer.paper, Color(repeating: 0.4)) : color
    }

    private var outline: Color {
        renderer.look == .parchment ? MapLandscapeRenderer.ink : Color(34, 28, 24)
    }

    /// A filled shape with its ink outline.
    private func shape(_ points: [CGPoint], _ color: Color) {
        renderer.fill(points, color: tinted(color), in: context)
        context.setStrokeColor(renderer.cgColor(outline, alpha: 0.85))
        context.setLineWidth(max(0.9, radius * 0.022))
        context.addLines(between: points)
        context.closePath()
        context.strokePath()
    }

    private func rect(_ left: Double, _ top: Double, _ right: Double, _ bottom: Double, _ color: Color) {
        shape([point(left, top), point(right, top), point(right, bottom), point(left, bottom)], color)
    }

    private func oval(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ color: Color, alpha: CGFloat = 1) {
        context.setFillColor(renderer.cgColor(tinted(color), alpha: alpha))
        context.fillEllipse(in: CGRect(
            x: center.x + (x - width) * radius, y: center.y + (y - height) * radius, width: width * 2 * radius, height: height * 2 * radius
        ))
    }

    /// The trodden ground and grass a place stands on, and its shadow.
    private func ground(_ width: Double = 1, at y: Double = 0.45) {
        oval(0, y, width, width * 0.34, Color(128, 152, 84), alpha: 0.55)
        oval(width * 0.18, y + 0.03, width * 0.72, width * 0.2, Color(30, 30, 22), alpha: 0.25)
    }

    /// A house seen from the front: a wall, a door and a roof with its ridge.
    private func house(_ x: Double, _ base: Double, width: Double, wall: Double, roof: Double, color: Color) {
        rect(x - width, base - wall, x + width, base, Self.plaster)
        rect(x - width * 0.16, base - wall * 0.66, x + width * 0.16, base, Self.dark)
        shape([
            point(x - width * 1.2, base - wall), point(x - width * 0.72, base - wall - roof),
            point(x + width * 0.72, base - wall - roof), point(x + width * 1.2, base - wall)
        ], color)
    }

    private func crenels(_ left: Double, _ right: Double, _ top: Double, size: Double, _ color: Color) {
        let count = max(2, Int(((right - left) / (size * 2)).rounded()))
        let step = (right - left) / Double(count * 2 - 1)
        for index in 0..<count {
            let x = left + Double(index * 2) * step
            rect(x, top - size, x + step, top, color)
        }
    }

    /// A square tower: its lit front, its side in the shade and either battlements or a pointed roof.
    private func tower(_ x: Double, _ base: Double, width: Double, height: Double, roof: Color? = nil, stone: Color = stone) {
        let top = base - height
        rect(x - width, top, x + width * 0.45, base, stone)
        rect(x + width * 0.45, top, x + width, base, Self.stoneShade)
        rect(x - width * 0.16, base - height * 0.62, x + width * 0.04, base - height * 0.44, Self.dark)
        if let roof {
            shape([point(x - width * 1.25, top), point(x, top - width * 2), point(x + width * 1.25, top)], roof)
        } else {
            crenels(x - width * 1.1, x + width * 1.1, top, size: width * 0.42, stone)
        }
    }

    // MARK: - Settlements

    /// One house under a thatched roof, with smoke from its chimney.
    func village() {
        ground(1.25)
        rect(0.34, -0.72, 0.52, -0.2, Self.stoneShade)
        house(0, 0.48, width: 0.72, wall: 0.5, roof: 0.62, color: Self.thatch)
        context.setStrokeColor(renderer.cgColor(Color(230, 228, 222), alpha: 0.8))
        context.setLineWidth(radius * 0.09)
        context.move(to: point(0.43, -0.82))
        context.addCurve(to: point(0.6, -1.12), control1: point(0.32, -0.96), control2: point(0.62, -0.98))
        context.strokePath()
    }

    /// A walled town: a ring of wall with towers, roofs inside it and a keep with a red roof at the back.
    func city() {
        let corners = 12
        let ring = (0...corners).map { index in
            let angle = Double(index) * 2 * .pi / Double(corners) + .pi / Double(corners)
            return (x: cos(angle) * 0.98, y: sin(angle) * 0.56 + 0.12)
        }
        oval(0.06, 0.2, 1.14, 0.7, Color(30, 30, 22), alpha: 0.25)
        renderer.fill(ring.map { point($0.x, $0.y) }, color: tinted(Color(156, 150, 104)), in: context)
        func wall(_ isFront: Bool) {
            for (first, second) in zip(ring, ring.dropFirst()) where ((first.y + second.y) / 2 > 0.12) == isFront {
                shape([
                    point(first.x, first.y), point(second.x, second.y), point(second.x, second.y - 0.2), point(first.x, first.y - 0.2)
                ], isFront ? Self.stone : Self.stoneShade)
            }
            for index in stride(from: 1, to: corners, by: 2) where (ring[index].y > 0.12) == isFront {
                tower(ring[index].x, ring[index].y + 0.03, width: 0.085, height: 0.32)
            }
        }
        wall(false)
        // The roofs, from the back to the front, so that the nearer ones cover the farther.
        let roofs: [(Double, Double)] = [
            (-0.56, -0.08), (0.52, -0.1), (0.7, 0.1), (-0.72, 0.12), (-0.34, 0.08), (0.3, 0.1), (-0.02, 0.16),
            (-0.54, 0.3), (0.52, 0.32), (-0.2, 0.36), (0.18, 0.38), (0.0, 0.52)
        ]
        // The keep behind them.
        tower(-0.42, -0.12, width: 0.12, height: 0.46)
        tower(0.42, -0.12, width: 0.12, height: 0.46)
        rect(-0.32, -0.46, 0.32, -0.12, Self.stone)
        shape([point(-0.36, -0.46), point(-0.24, -0.72), point(0.24, -0.72), point(0.36, -0.46)], Self.tile)
        rect(-0.07, -0.29, 0.07, -0.12, Self.dark)
        for (index, roof) in roofs.enumerated() {
            house(roof.0, roof.1, width: 0.1, wall: 0.08, roof: 0.12, color: index % 3 == 0 ? Self.thatchShade : Self.thatch)
        }
        wall(true)
        // The gate.
        tower(-0.16, 0.7, width: 0.09, height: 0.36)
        tower(0.16, 0.7, width: 0.09, height: 0.36)
        rect(-0.07, 0.52, 0.07, 0.68, Self.dark)
    }

    // MARK: - Landmarks

    func ruins() {
        ground(1.15)
        // The stump of a tower and what is left of the walls.
        shape([
            point(-0.78, 0.42), point(-0.78, -0.72), point(-0.66, -0.58), point(-0.58, -0.8), point(-0.44, -0.56),
            point(-0.38, -0.66), point(-0.34, 0.42)
        ], Self.stone)
        rect(-0.62, -0.34, -0.5, -0.12, Self.dark)
        shape([
            point(-0.34, 0.3), point(-0.34, -0.18), point(-0.14, -0.3), point(-0.04, -0.02), point(0.14, -0.1), point(0.22, 0.14),
            point(0.4, 0.06), point(0.44, 0.34)
        ], Self.stoneShade)
        shape([point(0.62, 0.48), point(0.66, -0.12), point(0.78, -0.24), point(0.86, 0.48)], Self.stone)
        for (x, y, size) in [(-0.1, 0.5, 0.11), (0.2, 0.46, 0.08), (0.44, 0.58, 0.1), (-0.52, 0.6, 0.07)] {
            shape([point(x - size, y), point(x - size * 0.4, y - size), point(x + size * 0.7, y - size * 0.7), point(x + size, y)], Self.stone)
        }
    }

    func watchtower() {
        ground(0.9)
        tower(0, 0.48, width: 0.34, height: 1.45)
        rect(-0.12, 0.2, 0.06, 0.48, Self.dark)
        context.setStrokeColor(renderer.cgColor(outline))
        context.setLineWidth(max(1, radius * 0.04))
        context.move(to: point(0, -1.1))
        context.addLine(to: point(0, -1.55))
        context.strokePath()
        shape([point(0, -1.55), point(0.42, -1.46), point(0, -1.34)], Self.tile)
    }

    func castle() {
        ground(1.2)
        // The keep, the curtain wall before it and the towers at its corners.
        tower(0, 0, width: 0.3, height: 0.66, roof: Self.tile)
        rect(-0.72, -0.14, 0.72, 0.46, Self.stone)
        crenels(-0.66, 0.66, -0.14, size: 0.1, Self.stone)
        rect(-0.13, 0.14, 0.13, 0.46, Self.dark)
        tower(-0.78, 0.52, width: 0.17, height: 0.84)
        tower(0.78, 0.52, width: 0.17, height: 0.84)
    }

    func temple() {
        ground(1.1)
        tower(-0.26, 0.3, width: 0.19, height: 0.92, roof: Self.slate, stone: Self.sandstone)
        house(0.3, 0.42, width: 0.34, wall: 0.36, roof: 0.34, color: Self.slate)
        house(-0.4, 0.58, width: 0.24, wall: 0.2, roof: 0.22, color: Self.slate)
    }

    /// A rock with the mouth of a cave, and what is left of those who went in.
    func lair() {
        ground(1.15)
        shape([
            point(-0.98, 0.46), point(-0.7, -0.22), point(-0.42, -0.14), point(-0.12, -0.72), point(0.18, -0.36),
            point(0.46, -0.5), point(0.98, 0.46)
        ], Color(110, 100, 94))
        shape([point(-0.12, -0.72), point(0.18, -0.36), point(0.46, -0.5), point(0.98, 0.46), point(0.34, 0.46)], Color(80, 72, 72))
        shape([
            point(-0.34, 0.46), point(-0.3, 0.06), point(-0.14, -0.1), point(0.08, -0.1), point(0.24, 0.08), point(0.28, 0.46)
        ], Self.dark)
        oval(-0.12, 0.14, 0.05, 0.04, Color(232, 74, 40))
        oval(0.08, 0.14, 0.05, 0.04, Color(232, 74, 40))
        for (x, y) in [(-0.56, 0.58), (0.46, 0.6)] {
            oval(x, y, 0.09, 0.07, Color(226, 220, 204))
            oval(x - 0.03, y, 0.02, 0.02, Self.dark)
            oval(x + 0.03, y, 0.02, 0.02, Self.dark)
        }
    }

    func stoneCircle() {
        oval(0, 0.18, 1.1, 0.66, Color(128, 152, 84), alpha: 0.55)
        let stones = (0..<9).map { index in
            let angle = Double(index) * 2 * .pi / 9 + 0.3
            return (x: cos(angle) * 0.8, y: sin(angle) * 0.44 + 0.2)
        }.sorted { $0.y < $1.y }
        for (index, stone) in stones.enumerated() {
            let height = index % 2 == 0 ? 0.46 : 0.36
            oval(stone.x + 0.12, stone.y, 0.17, 0.06, Color(30, 30, 22), alpha: 0.3)
            shape([
                point(stone.x - 0.11, stone.y), point(stone.x - 0.09, stone.y - height), point(stone.x + 0.02, stone.y - height - 0.07),
                point(stone.x + 0.11, stone.y - height + 0.03), point(stone.x + 0.12, stone.y)
            ], stone.y < 0.2 ? Self.stoneShade : Self.stone)
        }
        rect(-0.17, 0.12, 0.17, 0.26, Self.stoneShade)
    }

    func pyramid() {
        oval(0.3, 0.45, 1.05, 0.26, Color(30, 30, 22), alpha: 0.25)
        let apex = point(-0.06, -0.78)
        shape([point(-1, 0.42), apex, point(0.26, 0.6)], Self.sandstone)
        shape([point(0.26, 0.6), apex, point(0.98, 0.3)], Self.sandstoneShade)
        shape([point(-0.42, 0.49), point(-0.3, 0.2), point(-0.12, 0.54)], Self.dark)
    }

    /// Steps of stone with a shrine on top.
    func jungleTemple() {
        ground(1.15)
        for step in 0..<4 {
            let width = 0.92 - Double(step) * 0.2
            let base = 0.48 - Double(step) * 0.24
            rect(-width, base - 0.24, width * 0.5, base, Self.brick)
            rect(width * 0.5, base - 0.24, width, base, Self.sandstoneShade)
        }
        rect(-0.13, -0.46, 0.08, 0.48, Self.sandstone)
        rect(-0.2, -0.74, 0.16, -0.48, Self.brick)
        rect(-0.08, -0.66, 0.04, -0.48, Self.dark)
    }

    // MARK: - Signs

    /// The sign of a topographic map.
    func sign(_ kind: MapTerrainScenery.Kind) {
        let ink = Color(40, 36, 34)
        let paper = Color(244, 240, 226)
        context.setStrokeColor(renderer.cgColor(ink))
        context.setLineWidth(max(1.4, radius * 0.11))
        func circle(_ size: Double, filled: Bool) {
            let area = CGRect(x: center.x - size * radius, y: center.y - size * radius, width: size * 2 * radius, height: size * 2 * radius)
            context.setFillColor(renderer.cgColor(filled ? ink : paper))
            context.fillEllipse(in: area)
            context.strokeEllipse(in: area)
        }
        func polygon(_ points: [CGPoint], filled: Bool) {
            renderer.fill(points, color: filled ? ink : paper, in: context)
            context.addLines(between: points)
            context.closePath()
            context.strokePath()
        }
        func square(_ x: Double, _ y: Double, _ size: Double, filled: Bool) {
            polygon([point(x - size, y - size), point(x + size, y - size), point(x + size, y + size), point(x - size, y + size)], filled: filled)
        }
        let triangle = [point(0, -0.8), point(0.75, 0.55), point(-0.75, 0.55)]
        switch kind {
        case .village:
            square(0, 0, 0.55, filled: true)
        case .city:
            circle(0.62, filled: false)
            circle(0.3, filled: true)
        case .ruins:
            context.setLineDash(phase: 0, lengths: [radius * 0.3, radius * 0.22])
            square(0, 0, 0.6, filled: false)
        case .watchtower:
            polygon(triangle, filled: false)
            circle(0.18, filled: true)
        case .castle:
            square(0, 0, 0.45, filled: true)
            for (x, y) in [(-0.55, -0.55), (0.55, -0.55), (0.55, 0.55), (-0.55, 0.55)] { square(x, y, 0.2, filled: true) }
        case .temple:
            circle(0.6, filled: false)
            context.addLines(between: [point(0, -0.42), point(0, 0.42)])
            context.addLines(between: [point(-0.3, -0.12), point(0.3, -0.12)])
            context.strokePath()
        case .lair:
            polygon((0...8).map { point(cos(.pi + Double($0) * .pi / 8) * 0.7, sin(.pi + Double($0) * .pi / 8) * 0.8 + 0.4) }, filled: true)
        case .stoneCircle:
            for index in 0..<7 {
                let angle = Double(index) * 2 * .pi / 7
                square(cos(angle) * 0.6, sin(angle) * 0.6, 0.1, filled: true)
            }
        case .pyramid:
            polygon(triangle, filled: true)
        case .jungleTemple:
            polygon([
                point(-0.8, 0.55), point(-0.8, 0.15), point(-0.5, 0.15), point(-0.5, -0.25), point(-0.22, -0.25), point(-0.22, -0.65),
                point(0.22, -0.65), point(0.22, -0.25), point(0.5, -0.25), point(0.5, 0.15), point(0.8, 0.15), point(0.8, 0.55)
            ], filled: true)
        case .conifer, .broadleaf, .palm, .cactus, .rock, .deadTree, .house, .snowConifer:
            break
        }
    }
}
