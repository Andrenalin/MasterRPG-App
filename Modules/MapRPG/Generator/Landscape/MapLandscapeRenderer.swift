// @copyright André Trettin

import CoreGraphics
import CoreRPG
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import simd

/// Paints a landscape into the picture of its map: the ground with its relief shaded into it, water, rivers, roads, what
/// stands on the ground and the hex grid. The 3D table lays this picture over the raised ground, so the shading is part of it.
struct MapLandscapeRenderer {
    private typealias Color = SIMD3<Float>

    private let landscape: MapLandscape
    /// Pixels per canvas point.
    private let scale: Double
    private let names: [String]

    private var look: MapLandscapeLook { landscape.settings.look }
    private var kind: MapLandscapeKind { landscape.settings.kind }

    private static func color(_ red: Float, _ green: Float, _ blue: Float) -> Color { Color(red, green, blue) }

    private static let paper = color(230, 213, 174)
    private static let ink = color(82, 58, 40)

    /// The picture at `scale` pixels per canvas point; `nil` when it could not be made or the task was cancelled.
    /// - Parameter names: the names written under the settlements, in the order of the landscape's settlements.
    static func image(of landscape: MapLandscape, scale: Double = 1, names: [String] = []) -> CGImage? {
        MapLandscapeRenderer(landscape: landscape, scale: scale, names: names).image()
    }

    /// The picture as a PNG, painted and encoded off the main actor.
    @concurrent
    static func png(of landscape: MapLandscape, names: [String] = []) async -> Data? {
        guard let image = image(of: landscape, names: names) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    private func image() -> CGImage? {
        let canvas = landscape.raster.canvas
        let width = Int((canvas.width * scale).rounded())
        let height = Int((canvas.height * scale).rounded())
        guard width > 0, height > 0,
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              paintGround(into: context) else { return nil }
        // From here on in canvas points with the origin at the top left, like the hexes and the terrain.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        context.setLineCap(.round)
        context.setLineJoin(.round)
        drawCourses(in: context)
        drawRoads(in: context)
        if look == .parchment { drawPeaks(in: context) }
        drawScenery(in: context)
        if landscape.settings.showsGrid { drawHexGrid(in: context) }
        drawNames(in: context)
        return context.makeImage()
    }

    /// The name of each village and town below its houses, with a light edge so that it reads over woods and hills.
    private func drawNames(in context: CGContext) {
        for (settlement, name) in zip(landscape.settlements, names) where !name.isEmpty {
            let size = MapLandscapeSettings.hexWidth * (settlement.isTown ? 0.55 : 0.42)
            let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: name, attributes: attributes))
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            let below = settlement.center.y + MapLandscapeSettings.hexWidth * (settlement.isTown ? 1.5 : 1.15)
            context.saveGState()
            // Text is drawn with y up: flip it back around its own middle.
            context.translateBy(x: settlement.center.x, y: min(below, landscape.raster.canvas.height - size))
            context.scaleBy(x: 1, y: -1)
            let position = CGPoint(x: -bounds.midX, y: -bounds.midY)
            context.setStrokeColor(CGColor(srgbRed: 0.98, green: 0.95, blue: 0.86, alpha: 0.95))
            context.setLineWidth(size * 0.22)
            context.setTextDrawingMode(.stroke)
            context.textPosition = position
            CTLineDraw(line, context)
            context.setFillColor(CGColor(srgbRed: 0.18, green: 0.12, blue: 0.07, alpha: 1))
            context.setTextDrawingMode(.fill)
            context.textPosition = position
            CTLineDraw(line, context)
            context.restoreGState()
        }
    }

    // MARK: - Ground

    /// The colour of the land at each sample, with the light falling on it from the north west.
    private func landColors() -> [Color] {
        let raster = landscape.raster
        let rise = landscape.settings.reliefShare * max(raster.canvas.width, raster.canvas.height)
        let light = simd_normalize(SIMD3<Double>(-0.55, -0.65, 0.55))
        // The shading is a little stronger than the true relief, so that gentle hills can be read on the flat map.
        let strength: Double = switch look {
        case .painted: 0.95
        case .parchment: 0.7
        case .topographic: 0.45
        }
        return landscape.heights.indices.map { index in
            let column = index % raster.columns
            let row = index / raster.columns
            let left = landscape.heights[row * raster.columns + max(column - 1, 0)]
            let right = landscape.heights[row * raster.columns + min(column + 1, raster.columns - 1)]
            let up = landscape.heights[max(row - 1, 0) * raster.columns + column]
            let down = landscape.heights[min(row + 1, raster.rows - 1) * raster.columns + column]
            let exaggeration = 1.25 * rise / (2 * raster.spacing)
            let normal = simd_normalize(SIMD3<Double>(-Double(right - left) * exaggeration, -Double(down - up) * exaggeration, 1))
            let factor = min(max(1 + (simd_dot(normal, light) - light.z) * strength, 0.5), 1.35)
            if landscape.lava[index] {
                return Self.color(228, 92, 30)
            }
            return baseColor(landscape.ground[index], height: landscape.heights[index]) * Float(factor)
        }
    }

    private func baseColor(_ ground: MapLandscapeGround, height: Float) -> Color {
        let painted: Color = switch ground {
        case .grass: Self.color(118, 148, 76)
        case .forest: Self.color(78, 112, 58)
        case .sand: kind == .desert ? Self.color(211, 168, 108) : Self.color(214, 194, 142)
        case .mud: Self.color(112, 108, 78)
        case .rock: kind == .desert ? Self.color(170, 108, 74) : Self.color(136, 128, 116)
        case .snow: Self.color(232, 238, 244)
        case .ash: Self.color(96, 88, 84)
        case .steppe: Self.color(178, 168, 106)
        case .jungle: Self.color(58, 98, 46)
        }
        switch look {
        case .painted:
            // Higher ground is a little paler.
            return simd_mix(painted, Self.color(222, 214, 196), Color(repeating: height * height * 0.22))
        case .parchment:
            return simd_mix(Self.paper, painted, Color(repeating: 0.26))
        case .topographic:
            if ground == .snow { return Self.color(240, 243, 246) }
            let stops: [Color] = kind == .desert
                ? [Self.color(232, 210, 160), Self.color(224, 188, 134), Self.color(206, 156, 108), Self.color(178, 122, 88), Self.color(150, 108, 90)]
                : [Self.color(158, 190, 132), Self.color(200, 210, 142), Self.color(228, 206, 140), Self.color(192, 152, 108), Self.color(168, 140, 120)]
            let position = min(max(height, 0), 1) * Float(stops.count - 1)
            let lower = min(Int(position), stops.count - 2)
            let tint = simd_mix(stops[lower], stops[lower + 1], Color(repeating: position - Float(lower)))
            return ground == .forest ? simd_mix(tint, Self.color(110, 160, 100), Color(repeating: 0.4)) : tint
        }
    }

    /// The colour of water `depth` below the surface (0 at the shore).
    private func waterColor(depth: Float) -> Color {
        let deep = min(max(depth * 6, 0), 1)
        let shallow: Color
        let dark: Color
        switch (look, kind) {
        case (.parchment, _):
            shallow = Self.color(178, 188, 172)
            dark = Self.color(146, 166, 162)
        case (.topographic, _):
            shallow = Self.color(172, 210, 234)
            dark = Self.color(122, 172, 214)
        case (_, .swamp):
            shallow = Self.color(96, 112, 80)
            dark = Self.color(54, 74, 62)
        case (_, .arctic):
            // Frozen near the shore, open further out.
            if depth < 0.09 { return Self.color(198, 222, 232) }
            shallow = Self.color(76, 120, 154)
            dark = Self.color(40, 76, 116)
        default:
            shallow = Self.color(94, 156, 170)
            dark = Self.color(36, 80, 118)
        }
        return simd_mix(shallow, dark, Color(repeating: deep))
    }

    private func paintGround(into context: CGContext) -> Bool {
        guard let data = context.data else { return false }
        let width = context.width
        let height = context.height
        let bytes = data.bindMemory(to: UInt8.self, capacity: context.bytesPerRow * height)
        let raster = landscape.raster
        let colors = landColors()
        let noise = MapLandscapeNoise(seed: landscape.settings.seed)

        // Which two samples each pixel column lies between, and how far from the first.
        let columns: [(Int, Float)] = (0..<width).map { x in
            let position = min(Double(x) / scale / raster.canvas.width, 1) * Double(raster.columns - 1)
            let left = min(Int(position), raster.columns - 2)
            return (left, Float(position - Double(left)))
        }
        var previousLevels = [Int](repeating: -1, count: width)
        var previousWater = [Bool](repeating: false, count: width)
        for y in 0..<height {
            if y % 64 == 0, Task.isCancelled { return false }
            let position = min(Double(y) / scale / raster.canvas.height, 1) * Double(raster.rows - 1)
            let top = min(Int(position), raster.rows - 2)
            let ty = Float(position - Double(top))
            let upperRow = top * raster.columns
            let lowerRow = upperRow + raster.columns
            var lastLevel = -1
            var lastWater = false
            for x in 0..<width {
                let (left, tx) = columns[x]
                let weights = SIMD4<Float>((1 - tx) * (1 - ty), tx * (1 - ty), (1 - tx) * ty, tx * ty)
                let a = upperRow + left
                let c = lowerRow + left
                let shore = simd_dot(weights, SIMD4(landscape.shore[a], landscape.shore[a + 1], landscape.shore[c], landscape.shore[c + 1]))
                let isWater = shore < 0
                var pixel: Color
                var level = -1
                if isWater {
                    pixel = waterColor(depth: -shore)
                    if look == .painted, shore > -0.012 {
                        pixel = simd_mix(pixel, Self.color(214, 230, 224), Color(repeating: 0.45))
                    }
                    // The wave lines along the coast of a drawn map.
                    if look == .parchment, -shore < 0.06, Int(-shore / 0.018) % 2 == 1 {
                        pixel = simd_mix(pixel, Self.ink, Color(repeating: 0.16))
                    }
                } else {
                    let upper = colors[a] * weights.x + colors[a + 1] * weights.y
                    pixel = upper + colors[c] * weights.z + colors[c + 1] * weights.w
                    if look == .topographic {
                        let value = simd_dot(weights, SIMD4(landscape.heights[a], landscape.heights[a + 1], landscape.heights[c], landscape.heights[c + 1]))
                        level = Int(value * 16)
                        let other = lastLevel >= 0 && lastLevel != level ? lastLevel : previousLevels[x]
                        if other >= 0, other != level {
                            // Every fourth line is heavier.
                            let isIndex = max(other, level) % 4 == 0
                            pixel = simd_mix(pixel, Self.color(120, 82, 52), Color(repeating: isIndex ? 0.75 : 0.42))
                        }
                    }
                }
                if look != .painted, x > 0, y > 0, lastWater != isWater || previousWater[x] != isWater {
                    pixel = look == .parchment ? Self.ink : Self.color(58, 112, 168)
                }
                lastLevel = level
                lastWater = isWater
                previousLevels[x] = level
                previousWater[x] = isWater

                let canvasX = Double(x) / scale
                let canvasY = Double(y) / scale
                var grain = Float(noise.value(canvasX / 3, canvasY / 3, salt: 71) - 0.5) * (look == .topographic ? 4 : 12)
                if look == .parchment {
                    grain += Float(noise.value(canvasX / 90, canvasY / 90, salt: 72) - 0.5) * 24
                }
                pixel = simd_clamp(pixel + Color(repeating: grain), Color(repeating: 0), Color(repeating: 255))
                let offset = y * context.bytesPerRow + x * 4
                bytes[offset] = UInt8(pixel.x)
                bytes[offset + 1] = UInt8(pixel.y)
                bytes[offset + 2] = UInt8(pixel.z)
                bytes[offset + 3] = 255
            }
        }
        return true
    }

    // MARK: - Lines

    private func cgColor(_ color: Color, alpha: CGFloat = 1) -> CGColor {
        CGColor(red: CGFloat(color.x) / 255, green: CGFloat(color.y) / 255, blue: CGFloat(color.z) / 255, alpha: alpha)
    }

    private func stroke(_ course: MapLandscapeCourse, color: Color, share: Double, extra: Double, in context: CGContext) {
        context.setStrokeColor(cgColor(color))
        for index in course.points.indices.dropLast() {
            context.setLineWidth(CGFloat(course.widths[index] * share + extra))
            context.move(to: course.points[index])
            context.addLine(to: course.points[index + 1])
            context.strokePath()
        }
    }

    private func drawCourses(in context: CGContext) {
        for course in landscape.courses {
            let casing: Color
            let fill: Color
            switch course.kind {
            case .water:
                casing = look == .parchment ? Self.ink : Self.color(52, 92, 112)
                fill = waterColor(depth: 0.02)
            case .ice:
                casing = Self.color(120, 160, 186)
                fill = Self.color(200, 224, 236)
            case .lava:
                casing = Self.color(96, 30, 18)
                fill = Self.color(236, 108, 28)
            case .dry:
                casing = Self.color(130, 86, 56)
                fill = Self.color(184, 142, 94)
            }
            stroke(course, color: casing, share: 1, extra: 2.5, in: context)
            stroke(course, color: fill, share: 1, extra: 0, in: context)
            if course.kind == .lava {
                stroke(course, color: Self.color(250, 196, 62), share: 0.35, extra: 0, in: context)
            }
        }
    }

    private func drawRoads(in context: CGContext) {
        let width = MapLandscapeSettings.hexWidth * (landscape.settings.scale == .battlefield ? 0.55 : 0.09)
        for road in landscape.roads {
            guard let first = road.first else { continue }
            let path = CGMutablePath()
            path.move(to: first)
            for point in road.dropFirst() { path.addLine(to: point) }
            context.saveGState()
            switch look {
            case .painted:
                context.addPath(path)
                context.setStrokeColor(cgColor(Self.color(112, 86, 56), alpha: 0.85))
                context.setLineWidth(width + 3)
                context.strokePath()
                context.addPath(path)
                context.setStrokeColor(cgColor(Self.color(186, 156, 108)))
                context.setLineWidth(width)
                context.strokePath()
            case .parchment, .topographic:
                context.addPath(path)
                context.setStrokeColor(cgColor(look == .parchment ? Self.ink : Self.color(168, 70, 48)))
                context.setLineWidth(min(width, 5))
                context.setLineDash(phase: 0, lengths: [14, 10])
                context.strokePath()
            }
            context.restoreGState()
        }
    }

    // MARK: - Symbols

    /// The mountain signs of a drawn map.
    private func drawPeaks(in context: CGContext) {
        var random = MapGeneratorRandom(seed: landscape.settings.seed ^ 0x5045_414B)
        let raster = landscape.raster
        let step = MapLandscapeSettings.hexWidth * 0.8
        var y = step / 2
        while y < raster.canvas.height {
            var x = step / 2
            while x < raster.canvas.width {
                let point = CGPoint(x: x + random.double(-0.25...0.25) * step, y: y + random.double(-0.25...0.25) * step)
                x += step
                let height = Double(raster.value(of: landscape.heights, at: point))
                guard height > 0.45, raster.value(of: landscape.shore, at: point) > 0 else { continue }
                let size = step * (0.3 + 0.3 * min(height, 1))
                let top = CGPoint(x: point.x, y: point.y - size * 0.75)
                let left = CGPoint(x: point.x - size * 0.65, y: point.y + size * 0.3)
                let right = CGPoint(x: point.x + size * 0.65, y: point.y + size * 0.3)
                fill([top, right, CGPoint(x: point.x + size * 0.05, y: point.y + size * 0.3)], color: Self.ink, alpha: 0.35, in: context)
                context.setStrokeColor(cgColor(Self.ink))
                context.setLineWidth(2)
                context.addLines(between: [left, top, right])
                context.strokePath()
            }
            y += step
        }
    }

    private func fill(_ points: [CGPoint], color: Color, alpha: CGFloat = 1, in context: CGContext) {
        context.setFillColor(cgColor(color, alpha: alpha))
        context.addLines(between: points)
        context.closePath()
        context.fillPath()
    }

    private func disc(_ center: CGPoint, _ radius: Double, color: Color, alpha: CGFloat = 1, in context: CGContext) {
        context.setFillColor(cgColor(color, alpha: alpha))
        context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    /// A star as seen from above: the branches of a conifer, the leaves of a palm.
    private func star(_ center: CGPoint, outer: Double, inner: Double, points: Int, turn: Double) -> [CGPoint] {
        (0..<(points * 2)).map { index in
            let angle = turn + Double(index) * .pi / Double(points)
            let radius = index % 2 == 0 ? outer : inner
            return CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
        }
    }

    private func drawScenery(in context: CGContext) {
        let canvas = landscape.raster.canvas
        let longer = max(canvas.width, canvas.height)
        // From the north down, so that a symbol covers the one behind it.
        for item in landscape.scenery.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
            guard let kind = MapTerrainScenery.Kind(rawValue: item.kind) else { continue }
            let center = CGPoint(x: item.x * canvas.width, y: item.y * canvas.height)
            let radius = item.radius * longer
            let turn = (item.x * 977 + item.y * 613).truncatingRemainder(dividingBy: 1) * 2 * .pi
            switch look {
            case .painted: drawPainted(kind, at: center, radius: radius, turn: turn, in: context)
            case .parchment: drawInked(kind, at: center, radius: radius, in: context)
            case .topographic: drawSign(kind, at: center, radius: radius, turn: turn, in: context)
            }
        }
    }

    private func drawPainted(_ kind: MapTerrainScenery.Kind, at center: CGPoint, radius: Double, turn: Double, in context: CGContext) {
        let shadow = Self.color(20, 24, 16)
        let lit = CGPoint(x: center.x - radius * 0.2, y: center.y - radius * 0.22)
        disc(CGPoint(x: center.x + radius * 0.35, y: center.y + radius * 0.4), radius * 0.95, color: shadow, alpha: 0.28, in: context)
        switch kind {
        case .conifer, .snowConifer:
            let isSnowy = kind == .snowConifer
            fill(star(center, outer: radius, inner: radius * 0.68, points: 9, turn: turn), color: Self.color(42, 76, 50), in: context)
            fill(star(lit, outer: radius * 0.66, inner: radius * 0.4, points: 7, turn: turn + 0.4), color: isSnowy ? Self.color(196, 212, 214) : Self.color(66, 108, 62), in: context)
            disc(lit, radius * 0.18, color: isSnowy ? Self.color(246, 250, 252) : Self.color(104, 142, 80), in: context)
        case .broadleaf:
            for step in 0..<5 {
                let angle = turn + Double(step) * 2 * .pi / 5
                disc(CGPoint(x: center.x + cos(angle) * radius * 0.45, y: center.y + sin(angle) * radius * 0.45), radius * 0.56, color: Self.color(58, 96, 44), in: context)
            }
            disc(lit, radius * 0.55, color: Self.color(92, 132, 58), in: context)
            disc(CGPoint(x: lit.x - radius * 0.12, y: lit.y - radius * 0.12), radius * 0.22, color: Self.color(130, 164, 76), in: context)
        case .palm:
            fill(star(center, outer: radius * 1.15, inner: radius * 0.24, points: 6, turn: turn), color: Self.color(62, 122, 56), in: context)
            fill(star(center, outer: radius * 0.75, inner: radius * 0.18, points: 6, turn: turn), color: Self.color(108, 156, 68), in: context)
            disc(center, radius * 0.18, color: Self.color(128, 92, 54), in: context)
        case .cactus:
            disc(center, radius * 0.5, color: Self.color(74, 114, 62), in: context)
            disc(CGPoint(x: center.x + radius * 0.5, y: center.y - radius * 0.1), radius * 0.26, color: Self.color(84, 126, 66), in: context)
            disc(lit, radius * 0.22, color: Self.color(128, 160, 88), in: context)
        case .rock:
            fill(star(center, outer: radius, inner: radius * 0.84, points: 4, turn: turn), color: Self.color(104, 98, 90), in: context)
            fill(star(lit, outer: radius * 0.55, inner: radius * 0.42, points: 3, turn: turn + 0.7), color: Self.color(158, 150, 138), in: context)
        case .deadTree:
            context.setStrokeColor(cgColor(Self.color(74, 56, 40)))
            context.setLineWidth(max(1.5, radius * 0.16))
            for step in 0..<4 {
                let angle = turn + Double(step) * .pi / 2 + (step % 2 == 0 ? 0.3 : -0.2)
                context.move(to: center)
                context.addLine(to: CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius))
            }
            context.strokePath()
        case .house:
            let angle = (turn / (2 * .pi) - 0.5) * 0.7
            func corner(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: center.x + x * cos(angle) - y * sin(angle), y: center.y + x * sin(angle) + y * cos(angle))
            }
            let w = radius * 1.25
            let h = radius * 0.85
            fill([corner(-w, -h), corner(w, -h), corner(w, 0), corner(-w, 0)], color: Self.color(186, 100, 70), in: context)
            fill([corner(-w, 0), corner(w, 0), corner(w, h), corner(-w, h)], color: Self.color(128, 62, 46), in: context)
        }
    }

    /// The signs of a drawn map, seen from the side.
    private func drawInked(_ kind: MapTerrainScenery.Kind, at center: CGPoint, radius: Double, in context: CGContext) {
        let green = simd_mix(Self.paper, Self.color(92, 112, 64), Color(repeating: 0.75))
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: center.x + x * radius, y: center.y + y * radius)
        }
        func line(_ points: [CGPoint]) {
            context.addLines(between: points)
            context.strokePath()
        }
        context.setStrokeColor(cgColor(Self.ink))
        context.setLineWidth(max(1.2, radius * 0.12))
        switch kind {
        case .conifer, .snowConifer:
            let outline = [point(0, -1.3), point(0.75, 0.5), point(-0.75, 0.5)]
            fill(outline, color: kind == .snowConifer ? Self.paper : green, in: context)
            context.setStrokeColor(cgColor(Self.ink))
            line(outline + [outline[0]])
            line([point(0, 0.5), point(0, 1)])
        case .broadleaf:
            line([point(0, 0.2), point(0, 1)])
            disc(point(0, -0.35), radius * 0.75, color: green, in: context)
            context.strokeEllipse(in: CGRect(x: center.x - radius * 0.75, y: center.y - radius * 1.1, width: radius * 1.5, height: radius * 1.5))
        case .palm:
            line([point(0.1, 1), point(-0.05, -0.4)])
            for end in [point(-1, -0.4), point(-0.6, -1.1), point(0.5, -1.15), point(0.95, -0.45)] {
                line([point(-0.05, -0.4), end])
            }
        case .cactus:
            line([point(0, 1), point(0, -1)])
            line([point(0, 0.2), point(-0.55, 0.2), point(-0.55, -0.5)])
            line([point(0, -0.05), point(0.55, -0.05), point(0.55, -0.7)])
        case .rock:
            let outline = [point(-1, 0.45), point(-0.55, -0.35), point(0.15, -0.6), point(0.9, 0.45)]
            fill(outline, color: simd_mix(Self.paper, Self.color(130, 122, 110), Color(repeating: 0.5)), in: context)
            context.setStrokeColor(cgColor(Self.ink))
            line(outline + [outline[0]])
        case .deadTree:
            line([point(0, 1), point(0, -1)])
            line([point(0, 0), point(-0.6, -0.7)])
            line([point(0, -0.3), point(0.55, -0.9)])
        case .house:
            let outline = [point(-1, 0.7), point(-1, -0.1), point(0, -1), point(1, -0.1), point(1, 0.7)]
            fill(outline, color: simd_mix(Self.paper, Self.color(160, 80, 52), Color(repeating: 0.6)), in: context)
            context.setStrokeColor(cgColor(Self.ink))
            line(outline + [outline[0]])
        }
    }

    /// The plain signs of a topographic map.
    private func drawSign(_ kind: MapTerrainScenery.Kind, at center: CGPoint, radius: Double, turn: Double, in context: CGContext) {
        switch kind {
        case .conifer, .snowConifer:
            fill(star(center, outer: radius * 0.8, inner: radius * 0.4, points: 3, turn: -.pi / 2), color: Self.color(52, 112, 64), in: context)
        case .broadleaf:
            disc(center, radius * 0.55, color: Self.color(64, 132, 68), in: context)
        case .palm:
            fill(star(center, outer: radius * 0.85, inner: radius * 0.2, points: 5, turn: turn), color: Self.color(58, 130, 70), in: context)
        case .cactus:
            fill(star(center, outer: radius * 0.6, inner: radius * 0.18, points: 4, turn: 0), color: Self.color(72, 124, 66), in: context)
        case .rock:
            fill(star(center, outer: radius * 0.8, inner: radius * 0.66, points: 3, turn: turn), color: Self.color(110, 104, 98), in: context)
        case .deadTree:
            fill(star(center, outer: radius * 0.75, inner: radius * 0.12, points: 3, turn: turn), color: Self.color(104, 80, 60), in: context)
        case .house:
            context.setFillColor(cgColor(Self.color(40, 36, 34)))
            context.fill(CGRect(x: center.x - radius * 0.8, y: center.y - radius * 0.8, width: radius * 1.6, height: radius * 1.6))
        }
    }

    // MARK: - Grid

    /// The hex lines, from the same grid the map's cells are made of.
    private func drawHexGrid(in context: CGContext) {
        let cells = MapHexGridGeometry.grid(for: MapLandscapeSettings.hexRadius, in: CGRect(origin: .zero, size: landscape.raster.canvas))
        for cell in cells {
            context.addLines(between: cell.coordinates)
            context.closePath()
        }
        let color: Color = look == .parchment ? Self.ink : Self.color(30, 28, 24)
        context.setStrokeColor(cgColor(color, alpha: look == .painted ? 0.35 : 0.28))
        context.setLineWidth(1.6)
        context.strokePath()
    }
}
