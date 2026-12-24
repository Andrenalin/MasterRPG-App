// @copyright André Trettin

import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Draws the plan of a village or city as the picture of its map: ground, water, fields, streets, buildings with their roofs
/// seen from above, walls, trees and the numbers of the important places.
struct MapSettlementRenderer {
    private let place: MapSettlement
    /// Pixels per canvas point.
    private let scale: Double
    /// The textures of the roofs, each as large as one repeat is drawn.
    private let tiles: [MapGeneratorFloorTexture: CGImage]

    private var look: MapSettlementLook { place.settings.look }
    private var meter: Double { place.settings.pixelsPerMeter }
    /// Whether buildings, walls, piers and boats get their dark outlines and roofs their ridge lines.
    private var hasOutlines: Bool { place.settings.showsOutlines }

    /// The length of one repeat of a texture on the plan, in meters: larger than in the world, so that tiles can be seen.
    private static let tileMeters = 6.0

    private init(place: MapSettlement, scale: Double, tiles: [MapGeneratorFloorTexture: CGImage]) {
        self.place = place
        self.scale = scale
        let side = min(max(Int((Self.tileMeters * place.settings.pixelsPerMeter * scale).rounded()), 8), MapSystemTexture.tilePixels)
        self.tiles = tiles.compactMapValues { Self.resized($0, to: side) }
    }

    private static func resized(_ image: CGImage, to side: Int) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return context.makeImage()
    }

    /// The pictures of the textures a painted plan of the place shows; the other looks draw plain colours.
    @MainActor
    static func tiles(for place: MapSettlement) -> [MapGeneratorFloorTexture: CGImage] {
        guard place.settings.look == .painted else { return [:] }
        var tiles: [MapGeneratorFloorTexture: CGImage] = [:]
        for texture in Set(place.parts.compactMap(\.top.texture)) {
            tiles[texture] = MapSystemTexture.image(of: texture)
        }
        return tiles
    }

    /// The picture at `scale` pixels per canvas point; `nil` when it could not be made. Without `tiles` the roofs are plain.
    static func image(of place: MapSettlement, scale: Double = 1, tiles: [MapGeneratorFloorTexture: CGImage] = [:]) -> CGImage? {
        MapSettlementRenderer(place: place, scale: scale, tiles: tiles).image()
    }

    /// The picture as a PNG, painted and encoded off the main actor.
    @concurrent
    static func png(of place: MapSettlement) async -> Data? {
        let tiles = await tiles(for: place)
        guard let image = image(of: place, tiles: tiles) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    // MARK: - Colors

    private struct Palette {
        var ground: Int
        var street: Int
        var square: Int
        var water: Int
        var field: Int
        var furrow: Int
        var tree: Int
        var pier: Int
        var wall: Int
        var ink: Int
        var park: Int
        var garden: Int
        var mud: Int
        var graveyard: Int
        var sand: Int
        var path: Int
        var quay: Int
    }

    private var palette: Palette {
        let isFuture = place.settings.period == .future
        let isModern = place.settings.period == .modern
        switch look {
        case .painted:
            return Palette(
                ground: isFuture ? 0xB7A58C : 0x93AE68, street: isFuture ? 0x9AA3AD : (isModern ? 0x6F7276 : 0xC9B48B),
                square: isFuture ? 0xAEB6C0 : (isModern ? 0x9B9C98 : 0xD3C3A0), water: 0x5E93B8, field: isFuture ? 0x7FA5A0 : 0xC9BB6B,
                furrow: isFuture ? 0x5E827E : 0xA89A4E, tree: 0x4F7A3C, pier: 0x8A6B45, wall: 0x7D776C, ink: 0x2A2118,
                park: isFuture ? 0x8FA77A : 0x86AF58, garden: isFuture ? 0x8D8478 : 0x8E7551, mud: isFuture ? 0x8F8576 : 0x9C8767,
                graveyard: 0x7F966A, sand: 0xD9C590, path: isFuture ? 0xC3C9D0 : 0xD9C9A0, quay: isFuture ? 0x8B95A1 : 0xA39C90
            )
        case .parchment:
            return Palette(
                ground: 0xE6D5AE, street: 0xF3E9CC, square: 0xF0E2BD, water: 0xA9B9AE, field: 0xDCC892, furrow: 0xB8A26C,
                tree: 0x8B8A55, pier: 0x8C7350, wall: 0x6B5640, ink: 0x523A28,
                park: 0xD3CC97, garden: 0xD5BE8E, mud: 0xD3BB8E, graveyard: 0xCFC497, sand: 0xEBDBB0, path: 0xF3E9CC,
                quay: 0xBCA57C
            )
        case .plan:
            return Palette(
                ground: 0xEFEDE6, street: 0xFFFFFF, square: 0xE2DFD4, water: 0xA9D2EC, field: 0xDCE8C4, furrow: 0xC3D4A2,
                tree: 0x9CC48A, pier: 0xC2B6A0, wall: 0x6E6A64, ink: 0x3A3F45,
                park: 0xCFE3B6, garden: 0xDFE3C8, mud: 0xDCD3C2, graveyard: 0xD3DEC6, sand: 0xEFE5C9, path: 0xFFFFFF,
                quay: 0xCBC6BA
            )
        }
    }

    private static func color(_ rgb: Int, alpha: Double = 1) -> CGColor {
        CGColor(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255,
            alpha: alpha
        )
    }

    /// The top of a part seen from above, in the manner of the look.
    private func topColor(of part: MapSettlementPart, isPlace: Bool) -> CGColor {
        if part.top == .water { return Self.color(palette.water) }
        if part.top == .greenery, look != .painted { return Self.color(palette.park) }
        return switch look {
        case .painted: Self.color(part.top.rgb)
        case .parchment: Self.color(isPlace ? 0xB5523B : 0xCDA97A)
        case .plan: Self.color(isPlace ? 0xE0A93B : 0xC9C4BA)
        }
    }

    // MARK: - Drawing

    private func image() -> CGImage? {
        let width = Int((place.canvas.width * scale).rounded())
        let height = Int((place.canvas.height * scale).rounded())
        guard width > 0, height > 0,
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        // Canvas points with the origin at the top left, like the rooms and the terrain.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        context.setLineCap(.round)
        context.setLineJoin(.round)
        let palette = palette
        fill(context, CGRect(origin: .zero, size: place.canvas), palette.ground)
        drawGround(context, palette)
        drawAreas(context, palette)
        drawWater(context, palette)
        for field in place.fields { drawField(field, context, palette) }
        drawStreets(context, palette)
        drawParkDetails(context, palette)
        for bridge in place.bridges { drawBridge(bridge, context, palette) }
        drawParts(place.shoreworks, isPlace: false, context, palette)
        for pier in place.piers { drawBox(pier, context, fill: Self.color(palette.pier), ink: palette.ink) }
        for tree in place.trees { drawTree(tree, context, palette) }
        for building in place.buildings { drawParts(building.parts, isPlace: building.placeNumber != nil, context, palette) }
        drawParts(place.props, isPlace: false, context, palette)
        for wall in place.walls { drawBox(wall, context, fill: Self.color(palette.wall), ink: palette.ink) }
        for tower in place.towers {
            context.setFillColor(Self.color(palette.wall))
            context.addPath(footprint(of: tower, isRound: true))
            context.fillPath()
            context.setFillColor(Self.color(palette.ink, alpha: 0.35))
            context.addPath(footprint(of: tower.grown(by: -tower.width * 0.22), isRound: true))
            context.fillPath()
            guard hasOutlines else { continue }
            context.setStrokeColor(Self.color(palette.ink, alpha: 0.8))
            context.setLineWidth(max(1, 0.25 * meter))
            context.addPath(footprint(of: tower, isRound: true))
            context.strokePath()
        }
        let gates = place.wallParts.suffix(place.gates.count)
        drawParts(Array(gates), isPlace: false, context, palette)
        drawLamps(context)
        if place.settings.showsNumbers { drawNumbers(context, palette) }
        return context.makeImage()
    }

    /// A bridge from above: its shadow on the water, the roadway and a parapet with end posts on each side.
    private func drawBridge(_ bridge: MapSettlementBox, _ context: CGContext, _ palette: Palette) {
        if look != .plan {
            let shadow = bridge.corners.map { CGPoint(x: $0.x + 2 * meter, y: $0.y + 2 * meter) }
            fillPolygon(context, shadow, Self.color(palette.ink, alpha: 0.22))
        }
        fillPolygon(context, bridge.corners, Self.color(palette.street))
        for side in [-1.0, 1.0] {
            let across = side * (bridge.depth / 2 - 0.35 * meter)
            let parapet = MapSettlementBox(
                center: point(of: bridge, 0, across), width: bridge.width, depth: 0.8 * meter, angle: bridge.angle
            )
            drawBox(parapet, context, fill: Self.color(palette.quay), ink: palette.ink)
            for end in [-1.0, 0, 1.0] {
                let post = MapSettlementBox(
                    center: point(of: bridge, end * (bridge.width / 2 - 0.6 * meter), across),
                    width: 1.3 * meter, depth: 1.3 * meter, angle: bridge.angle
                )
                drawBox(post, context, fill: Self.color(palette.wall), ink: palette.ink)
            }
        }
    }

    /// Parks, the slum's mud, graveyards, pens, orchards and gardens, under everything else.
    private func drawAreas(_ context: CGContext, _ palette: Palette) {
        var random = MapGeneratorRandom(seed: place.settings.seed ^ 0x0A2E_A500)
        for area in place.areas {
            switch area.kind {
            case .park:
                fillPolygon(context, area.outline, Self.color(palette.park))
                speckle(context, area.outline, count: 260, size: 0.5...1.6, rgb: palette.tree, alpha: 0.28, random: &random)
            case .slum:
                fillPolygon(context, area.outline, Self.color(palette.mud, alpha: 0.85))
                speckle(context, area.outline, count: 700, size: 0.3...1.2, rgb: palette.ink, alpha: 0.16, random: &random)
            case .graveyard:
                fillPolygon(context, area.outline, Self.color(palette.graveyard))
                speckle(context, area.outline, count: 80, size: 0.4...1.2, rgb: palette.ink, alpha: 0.1, random: &random)
            case .pen:
                fillPolygon(context, area.outline, Self.color(palette.mud))
                speckle(context, area.outline, count: 90, size: 0.3...0.9, rgb: palette.ink, alpha: 0.18, random: &random)
            case .orchard:
                fillPolygon(context, area.outline, Self.color(palette.park, alpha: 0.55))
            case .garden:
                drawGarden(area.outline, context, palette)
            case .pond, .flowers:
                // Over the paths.
                break
            }
        }
    }

    /// The paths of the parks, then the ponds and the flower beds.
    private func drawParkDetails(_ context: CGContext, _ palette: Palette) {
        for path in place.paths {
            stroke(context, path, width: 2.2 * meter, Self.color(palette.path))
        }
        var random = MapGeneratorRandom(seed: place.settings.seed ^ 0x0F10_3E25)
        let blossoms = [0xD8454B, 0xF2C14E, 0xF4F1E8, 0xD77FB5]
        for area in place.areas {
            switch area.kind {
            case .pond:
                stroke(context, area.outline, width: 1.6 * meter, Self.color(palette.quay, alpha: 0.9), closed: true)
                fillPolygon(context, area.outline, Self.color(palette.water))
                speckle(context, area.outline, count: 14, size: 0.5...1.1, rgb: look == .plan ? palette.tree : 0x6E9C4A, alpha: 0.95, random: &random)
            case .flowers:
                fillPolygon(context, area.outline, Self.color(palette.tree, alpha: 0.6))
                speckle(context, area.outline, count: 30, size: 0.45...0.8, rgb: blossoms[random.int(0...3)], alpha: 1, random: &random)
            default:
                break
            }
        }
    }

    /// Dots scattered inside an outline.
    private func speckle(
        _ context: CGContext, _ outline: [CGPoint], count: Int, size: ClosedRange<Double>, rgb: Int, alpha: Double,
        random: inout MapGeneratorRandom
    ) {
        let xs = outline.map(\.x)
        let ys = outline.map(\.y)
        guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max() else { return }
        context.setFillColor(Self.color(rgb, alpha: alpha))
        for _ in 0..<count {
            let point = CGPoint(x: random.double(left...right), y: random.double(top...bottom))
            let side = random.double(size) * meter
            guard MapSettlementGeometry.contains(outline, point) else { continue }
            context.fillEllipse(in: CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side))
        }
    }

    /// A vegetable bed with its rows.
    private func drawGarden(_ outline: [CGPoint], _ context: CGContext, _ palette: Palette) {
        guard outline.count == 4 else { return }
        fillPolygon(context, outline, Self.color(palette.garden))
        for row in 1..<5 {
            let share = Double(row) / 5
            func between(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
                CGPoint(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share)
            }
            context.setLineDash(phase: 0, lengths: [0.2 * meter, 1.1 * meter])
            stroke(context, [between(outline[0], outline[3]), between(outline[1], outline[2])], width: 0.7 * meter, Self.color(palette.tree))
        }
        context.setLineDash(phase: 0, lengths: [])
    }

    /// The glow of the lighthouse.
    private func drawLamps(_ context: CGContext) {
        guard look != .plan else { return }
        for building in place.buildings {
            for part in building.parts where part.top == .lamp {
                let colors = [Self.color(0xFFE88A, alpha: 0.55), Self.color(0xFFE88A, alpha: 0)]
                guard let gradient = CGGradient(
                    colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 1]
                ) else { continue }
                context.drawRadialGradient(
                    gradient, startCenter: part.box.center, startRadius: 0, endCenter: part.box.center, endRadius: 15 * meter, options: []
                )
            }
        }
    }

    private func fill(_ context: CGContext, _ rect: CGRect, _ rgb: Int) {
        context.setFillColor(Self.color(rgb))
        context.fill(rect)
    }

    private func fillPolygon(_ context: CGContext, _ points: [CGPoint], _ color: CGColor) {
        guard points.count > 2 else { return }
        context.setFillColor(color)
        context.beginPath()
        context.addLines(between: points)
        context.closePath()
        context.fillPath()
    }

    private func stroke(_ context: CGContext, _ points: [CGPoint], width: Double, _ color: CGColor, closed: Bool = false) {
        guard points.count > 1 else { return }
        context.setStrokeColor(color)
        context.setLineWidth(width)
        context.beginPath()
        context.addLines(between: points)
        if closed { context.closePath() }
        context.strokePath()
    }

    /// Soft patches, so that the ground is not one flat colour.
    private func drawGround(_ context: CGContext, _ palette: Palette) {
        guard look != .plan else { return }
        var random = MapGeneratorRandom(seed: place.settings.seed ^ 0x0611_0D55)
        for _ in 0..<260 {
            let size = random.double(6...26) * meter
            let spot = CGRect(
                x: random.double(0...place.canvas.width) - size / 2, y: random.double(0...place.canvas.height) - size / 2,
                width: size, height: size * random.double(0.5...0.9)
            )
            context.setFillColor(Self.color(random.chance(0.5) ? 0xFFFFFF : palette.ink, alpha: 0.05))
            context.fillEllipse(in: spot)
        }
    }

    private func drawWater(_ context: CGContext, _ palette: Palette) {
        let water = Self.color(palette.water)
        if !place.sea.isEmpty {
            let shore = Array(place.sea.dropFirst().dropLast())
            stroke(context, shore, width: 9 * meter, Self.color(palette.sand))
            fillPolygon(context, place.sea, water)
            stroke(context, shore, width: 2.5 * meter, Self.color(0xFFFFFF, alpha: 0.45))
            stroke(context, place.quay, width: 4.4 * meter, Self.color(palette.quay))
        }
        if !place.river.isEmpty, place.river.count == place.riverWidths.count {
            fillPolygon(context, riverOutline(grown: 2.6 * meter), Self.color(palette.sand, alpha: 0.75))
            fillPolygon(context, riverOutline(grown: 0.8 * meter), Self.color(palette.ink, alpha: 0.25))
            fillPolygon(context, riverOutline(grown: 0), water)
            // Light ripples along the middle.
            context.setLineDash(phase: 0, lengths: [5 * meter, 13 * meter])
            stroke(context, place.river, width: 0.45 * meter, Self.color(0xFFFFFF, alpha: 0.35))
            context.setLineDash(phase: 0, lengths: [])
        }
    }

    /// The two banks of the river as one outline, `grown` beyond the water on each side.
    private func riverOutline(grown: Double) -> [CGPoint] {
        let river = place.river
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        for index in river.indices {
            let before = river[max(index - 1, 0)]
            let after = river[min(index + 1, river.count - 1)]
            let length = max(hypot(after.x - before.x, after.y - before.y), 0.001)
            let normal = CGVector(dx: -(after.y - before.y) / length, dy: (after.x - before.x) / length)
            let half = place.riverWidths[index] / 2 + grown
            left.append(CGPoint(x: river[index].x + normal.dx * half, y: river[index].y + normal.dy * half))
            right.append(CGPoint(x: river[index].x - normal.dx * half, y: river[index].y - normal.dy * half))
        }
        return left + right.reversed()
    }

    private func drawField(_ field: MapSettlementBox, _ context: CGContext, _ palette: Palette) {
        fillPolygon(context, field.corners, Self.color(palette.field))
        context.saveGState()
        context.beginPath()
        context.addLines(between: field.corners)
        context.closePath()
        context.clip()
        var across = -field.depth / 2
        while across < field.depth / 2 {
            let middle = CGPoint(x: field.center.x + field.across.dx * across, y: field.center.y + field.across.dy * across)
            stroke(
                context,
                [CGPoint(x: middle.x - field.along.dx * field.width / 2, y: middle.y - field.along.dy * field.width / 2),
                 CGPoint(x: middle.x + field.along.dx * field.width / 2, y: middle.y + field.along.dy * field.width / 2)],
                width: 0.6 * meter, Self.color(palette.furrow)
            )
            across += 2.2 * meter
        }
        context.restoreGState()
    }

    private func drawStreets(_ context: CGContext, _ palette: Palette) {
        let edge = Self.color(palette.ink, alpha: 0.35)
        /// A street piece by piece when its width changes on the way.
        func lay(_ street: MapSettlement.Street, more: Double, _ color: CGColor) {
            guard !street.widths.isEmpty else {
                stroke(context, street.points, width: street.width + more, color)
                return
            }
            for (at, (from, to)) in zip(street.points, street.points.dropFirst()).enumerated() {
                stroke(context, [from, to], width: street.width(at: at) + more, color)
            }
        }
        // All edges first, so that streets that meet run into each other. The edges are solid: see-through ones would show
        // every piece of a street.
        context.saveGState()
        context.setAlpha(0.35)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        for street in place.streets { lay(street, more: 1.2 * meter, Self.color(palette.ink)) }
        context.endTransparencyLayer()
        context.restoreGState()
        if !place.square.isEmpty { stroke(context, place.square, width: 1.2 * meter, edge, closed: true) }
        for street in place.streets { lay(street, more: 0, Self.color(palette.street)) }
        // Under the square, so that the lines of a road stop at its edge.
        if place.settings.period == .modern, look == .painted {
            context.setLineDash(phase: 0, lengths: [3 * meter, 3 * meter])
            for street in place.streets where street.isMain { stroke(context, street.points, width: 0.3 * meter, Self.color(0xF2E8C8)) }
            context.setLineDash(phase: 0, lengths: [])
        }
        if !place.square.isEmpty {
            fillPolygon(context, place.square, Self.color(palette.square))
            if place.settings.period == .fantasy, look == .painted {
                var random = MapGeneratorRandom(seed: place.settings.seed ^ 0x00C0_BB1E)
                speckle(context, place.square, count: 500, size: 0.5...1.1, rgb: palette.ink, alpha: 0.1, random: &random)
            }
        }
    }

    private func drawBox(_ box: MapSettlementBox, _ context: CGContext, fill: CGColor, ink: Int) {
        fillPolygon(context, box.corners, fill)
        guard hasOutlines else { return }
        stroke(context, box.corners, width: max(1, 0.25 * meter), Self.color(ink, alpha: 0.8), closed: true)
    }

    /// The blocks of one building from the ground up, each over what is lower.
    private func drawParts(_ parts: [MapSettlementPart], isPlace: Bool, _ context: CGContext, _ palette: Palette) {
        if look != .plan {
            // The shadows fall to the lower right, under the whole building.
            for part in parts where part.base == 0 && (part.shape == .block || part.shape == .boat) {
                let shift = min(part.reach * 0.3, 6) * meter
                var move = CGAffineTransform(translationX: shift, y: shift)
                let path = footprint(of: part)
                guard let shadow = path.copy(using: &move) else { continue }
                context.setFillColor(Self.color(palette.ink, alpha: 0.2))
                context.addPath(shadow)
                context.fillPath()
            }
        }
        for part in parts.sorted(by: { $0.reach < $1.reach }) {
            drawTop(of: part, isPlace: isPlace, context, palette)
        }
    }

    private func footprint(of box: MapSettlementBox, isRound: Bool) -> CGPath {
        let path = CGMutablePath()
        if isRound {
            let turn = CGAffineTransform(translationX: box.center.x, y: box.center.y).rotated(by: box.angle)
            path.addEllipse(in: CGRect(x: -box.width / 2, y: -box.depth / 2, width: box.width, height: box.depth), transform: turn)
        } else {
            path.addLines(between: box.corners)
            path.closeSubpath()
        }
        return path
    }

    private func footprint(of part: MapSettlementPart) -> CGPath {
        guard part.shape == .boat else { return footprint(of: part.box, isRound: part.isRound) }
        let path = CGMutablePath()
        path.addLines(between: part.outline)
        path.closeSubpath()
        return path
    }

    /// A point of a box, `along` and `across` from its middle.
    private func point(of box: MapSettlementBox, _ along: Double, _ across: Double) -> CGPoint {
        CGPoint(
            x: box.center.x + box.along.dx * along + box.across.dx * across,
            y: box.center.y + box.along.dy * along + box.across.dy * across
        )
    }

    /// The sails of a windmill or the blades of a turbine, laid flat as maps draw them.
    private func drawBlades(of part: MapSettlementPart, _ context: CGContext, _ palette: Palette) {
        let box = part.box
        let radius = box.width / 2
        let isRotor = part.shape == .rotor
        let count = isRotor ? 3 : 4
        let cloth = look == .painted ? Self.color(part.top.rgb) : Self.color(look == .parchment ? 0xF3E9CC : 0xFFFFFF)
        let ink = Self.color(palette.ink, alpha: 0.85)
        for blade in 0..<count {
            let angle = box.angle + (isRotor ? .pi / 2 : .pi / 4) + Double(blade) * 2 * .pi / Double(count)
            let out = CGVector(dx: cos(angle), dy: sin(angle))
            let side = CGVector(dx: -out.dy, dy: out.dx)
            func spot(_ along: Double, _ across: Double) -> CGPoint {
                CGPoint(
                    x: box.center.x + out.dx * along * radius + side.dx * across * radius,
                    y: box.center.y + out.dy * along * radius + side.dy * across * radius
                )
            }
            let sail = isRotor
                ? [spot(0.05, -0.04), spot(0.12, 0.11), spot(1, 0.015), spot(1, -0.015)]
                : [spot(0.18, 0.02), spot(1, 0.02), spot(1, 0.27), spot(0.18, 0.27)]
            fillPolygon(context, sail, cloth)
            if hasOutlines { stroke(context, sail, width: max(0.75, 0.16 * meter), ink, closed: true) }
            guard !isRotor else { continue }
            stroke(context, [spot(0, 0), spot(1.02, 0)], width: 0.5 * meter, Self.color(part.wall.rgb))
            for bar in stride(from: 0.34, through: 0.9, by: 0.18) {
                stroke(context, [spot(bar, 0), spot(bar, 0.27)], width: 0.16 * meter, Self.color(part.wall.rgb, alpha: 0.8))
            }
        }
        context.setFillColor(Self.color(part.wall.rgb))
        context.fillEllipse(in: CGRect(x: box.center.x - 0.7 * meter, y: box.center.y - 0.7 * meter, width: 1.4 * meter, height: 1.4 * meter))
    }

    /// A water wheel from above: its paddles across the rim.
    private func drawWheel(of part: MapSettlementPart, _ context: CGContext, _ palette: Palette) {
        let box = part.box
        fillPolygon(context, box.corners, Self.color(palette.ink, alpha: 0.55))
        for paddle in 0..<7 {
            let along = (Double(paddle) / 6 - 0.5) * box.width * 0.94
            stroke(
                context, [point(of: box, along, -box.depth / 2), point(of: box, along, box.depth / 2)],
                width: 0.45 * meter, Self.color(look == .painted ? part.top.rgb : palette.pier)
            )
        }
    }

    private func drawTop(of part: MapSettlementPart, isPlace: Bool, _ context: CGContext, _ palette: Palette) {
        switch part.shape {
        case .sails, .rotor:
            drawBlades(of: part, context, palette)
            return
        case .wheel:
            drawWheel(of: part, context, palette)
            return
        case .block, .boat:
            break
        }
        let box = part.box
        let path = footprint(of: part)
        context.saveGState()
        context.addPath(path)
        context.clip()
        if look == .painted, let texture = part.top.texture, let tile = tiles[texture] {
            // The pattern turns with the building.
            context.translateBy(x: box.center.x, y: box.center.y)
            context.rotate(by: box.angle)
            let side = Self.tileMeters * meter
            context.draw(tile, in: CGRect(x: 0, y: 0, width: side, height: side), byTiling: true)
        } else {
            context.setFillColor(topColor(of: part, isPlace: isPlace))
            context.fill(path.boundingBoxOfPath)
        }
        context.restoreGState()
        if part.shape == .boat {
            // The gunwale around the deck.
            let inner = part.outline.map {
                CGPoint(x: box.center.x + ($0.x - box.center.x) * 0.78, y: box.center.y + ($0.y - box.center.y) * 0.66)
            }
            stroke(context, inner, width: max(0.75, 0.3 * meter), Self.color(part.wall.rgb), closed: true)
        }
        if part.rise > 0, look != .plan { shade(part, context, palette) }
        guard hasOutlines else { return }
        context.setStrokeColor(Self.color(palette.ink, alpha: 0.75))
        context.setLineWidth(max(0.75, (isPlace ? 0.4 : 0.18) * meter))
        context.addPath(path)
        context.strokePath()
    }

    /// Light from the upper left on a pitched, pointed or round roof: the slopes away from it lie in the shade.
    private func shade(_ part: MapSettlementPart, _ context: CGContext, _ palette: Palette) {
        let box = part.box
        /// A slope that faces `direction` (away from the middle).
        func slope(_ points: [CGPoint], facing direction: CGVector) {
            let length = max(hypot(direction.dx, direction.dy), 0.000_1)
            let turned = (direction.dx + direction.dy) / length / 1.4142
            guard abs(turned) > 0.05 else { return }
            fillPolygon(context, points, turned > 0 ? Self.color(palette.ink, alpha: turned * 0.34) : Self.color(0xFFFFFF, alpha: -turned * 0.16))
        }
        func spot(_ along: Double, _ across: Double) -> CGPoint {
            CGPoint(
                x: box.center.x + box.along.dx * along + box.across.dx * across,
                y: box.center.y + box.along.dy * along + box.across.dy * across
            )
        }
        switch part.roof {
        case .flat:
            break
        case .dome:
            context.saveGState()
            context.addPath(footprint(of: box, isRound: part.isRound))
            context.clip()
            let colors = [Self.color(0xFFFFFF, alpha: 0.4), Self.color(0xFFFFFF, alpha: 0), Self.color(palette.ink, alpha: 0.4)]
            if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 0.45, 1]) {
                let radius = max(box.width, box.depth) / 2
                let light = CGPoint(x: box.center.x - radius * 0.35, y: box.center.y - radius * 0.35)
                context.drawRadialGradient(gradient, startCenter: light, startRadius: 0, endCenter: box.center, endRadius: radius * 1.1, options: [.drawsAfterEndLocation])
            }
            context.restoreGState()
        case .lean:
            let toFront = CGVector(dx: -box.across.dx, dy: -box.across.dy)
            slope(box.corners, facing: toFront)
        case .spire where part.isRound:
            let points = (0..<16).map { index in
                let angle = Double(index) / 16 * 2 * .pi
                return spot(cos(angle) * box.width / 2, sin(angle) * box.depth / 2)
            }
            for (from, to) in zip(points, points.dropFirst() + [points[0]]) {
                slope(
                    [from, to, box.center],
                    facing: CGVector(dx: (from.x + to.x) / 2 - box.center.x, dy: (from.y + to.y) / 2 - box.center.y)
                )
            }
        case .gable, .hip, .spire:
            // A gable's ridge runs the whole width; a hipped one along the longer side, shorter; a spire has a point.
            let halfWidth = box.width / 2
            let halfDepth = box.depth / 2
            let isDeep = part.roof == .hip && halfDepth > halfWidth
            let ridge = switch part.roof {
            case .gable: halfWidth
            case .hip: abs(halfWidth - halfDepth)
            default: 0.0
            }
            let first = isDeep ? spot(0, -ridge) : spot(-ridge, 0)
            let second = isDeep ? spot(0, ridge) : spot(ridge, 0)
            let corners = box.corners
            // Across at the front, the two ends and across at the back; each with the ridge points next to it.
            slope([corners[0], corners[1], second, first], facing: CGVector(dx: -box.across.dx, dy: -box.across.dy))
            slope([corners[2], corners[3], first, second], facing: box.across)
            if part.roof != .gable {
                slope([corners[1], corners[2], second], facing: box.along)
                slope([corners[3], corners[0], first], facing: CGVector(dx: -box.along.dx, dy: -box.along.dy))
            }
            if ridge > 0, hasOutlines { stroke(context, [first, second], width: 0.22 * meter, Self.color(palette.ink, alpha: 0.55)) }
        }
    }

    private func drawTree(_ tree: MapSettlement.Tree, _ context: CGContext, _ palette: Palette) {
        let box = CGRect(x: tree.center.x - tree.radius, y: tree.center.y - tree.radius, width: tree.radius * 2, height: tree.radius * 2)
        if look != .plan {
            context.setFillColor(Self.color(palette.ink, alpha: 0.18))
            context.fillEllipse(in: box.offsetBy(dx: tree.radius * 0.35, dy: tree.radius * 0.35))
        }
        context.setFillColor(Self.color(palette.tree, alpha: look == .plan ? 0.8 : 1))
        context.fillEllipse(in: box)
        if tree.isConifer, look != .plan {
            context.setFillColor(Self.color(palette.ink, alpha: 0.28))
            context.fillEllipse(in: box.insetBy(dx: tree.radius * 0.45, dy: tree.radius * 0.45))
        } else if look == .painted {
            context.setFillColor(Self.color(0xFFFFFF, alpha: 0.14))
            context.fillEllipse(in: CGRect(
                x: box.minX + tree.radius * 0.3, y: box.minY + tree.radius * 0.3, width: tree.radius * 0.85, height: tree.radius * 0.85
            ))
        }
        context.setStrokeColor(Self.color(palette.ink, alpha: 0.4))
        context.setLineWidth(max(1, 0.2 * meter))
        context.strokeEllipse(in: box)
    }

    /// The number of each place in a white disk in its middle.
    private func drawNumbers(_ context: CGContext, _ palette: Palette) {
        let size = max(26, place.canvas.width / 85)
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, size * 0.62, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size * 0.62, nil)
        for item in place.places {
            guard !item.outline.isEmpty else { continue }
            let center = MapSettlementGeometry.centroid(item.outline)
            let disk = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
            context.setFillColor(Self.color(0xFFFFFF, alpha: 0.95))
            context.fillEllipse(in: disk)
            context.setStrokeColor(Self.color(palette.ink))
            context.setLineWidth(max(1, size * 0.07))
            context.strokeEllipse(in: disk)
            let text = NSAttributedString(
                string: item.number.formatted(),
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): Self.color(palette.ink)
                ]
            )
            let line = CTLineCreateWithAttributedString(text)
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            context.saveGState()
            // Text is drawn with y up: flip it back around its own middle.
            context.translateBy(x: center.x, y: center.y)
            context.scaleBy(x: 1, y: -1)
            context.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
            CTLineDraw(line, context)
            context.restoreGState()
        }
    }
}
