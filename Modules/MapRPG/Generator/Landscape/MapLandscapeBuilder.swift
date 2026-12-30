// @copyright André Trettin

import CoreGraphics
import Foundation

/// What covers the ground at a sample.
enum MapLandscapeGround: UInt8, Sendable {
    case grass
    case forest
    case sand
    case mud
    case rock
    case snow
    case ash
    case steppe
    case jungle
}

/// A river, stream, lava flow or dry bed: points of the canvas from its head down, with its width at each.
struct MapLandscapeCourse: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case water
        case ice
        case lava
        case dry
    }

    var kind: Kind
    var points: [CGPoint]
    var widths: [Double]
}

/// A village, town or landmark of a landscape: it becomes a room of the map.
struct MapLandscapeSettlement: Equatable, Sendable {
    var center: CGPoint
    var isTown: Bool
    /// What it is when it is no settlement; `nil` for a village or town.
    var landmark: MapLandmarkKind?

    /// The outline of its room: around the houses.
    var outline: [CGPoint] {
        let radius = MapLandscapeSettings.hexWidth * (landmark != nil ? 0.8 : (isTown ? 1.35 : 1.05))
        return MapSettlementGeometry.ellipse(center: center, radiusX: radius, radiusY: radius, corners: 8)
    }
}

/// A generated landscape: the ground on a raster, and what runs over and stands on it.
struct MapLandscape: Equatable, Sendable {
    var settings: MapLandscapeSettings
    var raster: MapLandscapeRaster
    /// The height of each sample, 0 (sea level, or the lowest ground) to 1. Water is flat.
    var heights: [Float]
    /// How far each sample lies above (positive) or below (negative) the water; positive everywhere without water.
    var shore: [Float]
    var ground: [MapLandscapeGround]
    /// Samples filled with lava: a crater.
    var lava: [Bool]
    var courses: [MapLandscapeCourse]
    var roads: [[CGPoint]]
    var scenery: [MapTerrainScenery]
    var settlements: [MapLandscapeSettlement] = []
    /// How the noise became ground, for the maps around this one.
    var scaling: MapLandscapeScaling

    /// One bit per sample that lies under water, row by row.
    var water: Data {
        var bits = Data(count: (shore.count + 7) / 8)
        for index in shore.indices where shore[index] < 0 {
            bits[index / 8] |= 1 << (index % 8)
        }
        return bits
    }

    var terrain: MapTerrain {
        MapTerrain(
            columns: raster.columns,
            rows: raster.rows,
            heights: Data(heights.map { UInt8((min(max($0, 0), 1) * 255).rounded()) }),
            relief: settings.reliefShare,
            scenery: scenery,
            sceneryWash: settings.look == .painted ? 0 : (settings.look == .parchment ? 0.5 : 0.2)
        )
    }
}

/// Makes a landscape from the answers. Pure and seeded: the same settings give the same ground.
struct MapLandscapeBuilder {
    // Not private: `MapLandscapeBuilder+Inheritance.swift` works on them too.
    let settings: MapLandscapeSettings
    let raster: MapLandscapeRaster
    private let noise: MapLandscapeNoise
    var random: MapGeneratorRandom
    /// What the map takes over from the maps around or above it.
    let inheritance: MapLandscapeInheritance

    var heights: [Float] = []
    var shore: [Float] = []
    var ground: [MapLandscapeGround] = []
    var lava: [Bool] = []
    /// The sample each one drains into; -1 for an outlet (the edge or open water).
    private var downstream: [Int] = []
    var courses: [MapLandscapeCourse] = []
    var roads: [[CGPoint]] = []
    var scenery: [MapTerrainScenery] = []
    var settlements: [MapLandscapeSettlement] = []
    /// Samples a river or road runs over, which nothing stands on.
    var taken: [Bool] = []
    /// The middle of the volcano, in canvas points of the first map of the landscape.
    private var crater = CGPoint.zero
    private var scaling: MapLandscapeScaling

    private init(settings: MapLandscapeSettings, inheritance: MapLandscapeInheritance) {
        self.settings = settings
        self.inheritance = inheritance
        raster = MapLandscapeRaster(canvas: settings.canvasSize)
        noise = MapLandscapeNoise(seed: settings.seed)
        random = MapGeneratorRandom(seed: inheritance.randomSeed(for: settings))
        scaling = inheritance.scaling ?? MapLandscapeScaling(lowest: 0, span: 1, water: 0, coastAngle: 0, crater: .zero)
    }

    static func build(_ settings: MapLandscapeSettings, inheritance: MapLandscapeInheritance = .none) -> MapLandscape {
        var builder = MapLandscapeBuilder(settings: settings, inheritance: inheritance)
        builder.raiseGround()
        builder.drain()
        builder.takeOverGround()
        builder.takeOverCourses()
        builder.coverGround()
        builder.layRoads()
        builder.placeLandmarks()
        builder.plant()
        builder.takeOverScenery()
        return MapLandscape(
            settings: settings, raster: builder.raster, heights: builder.heights, shore: builder.shore,
            ground: builder.ground, lava: builder.lava, courses: builder.courses, roads: builder.roads,
            scenery: builder.scenery, settlements: builder.settlements, scaling: builder.scaling
        )
    }

    /// A point of the canvas counted in hexes, so that a larger map has more hills and not larger ones. A map beside the
    /// first one goes on where that one ends.
    private func hexPoint(_ point: CGPoint) -> (x: Double, y: Double) {
        let offset = inheritance.offset(for: settings)
        return ((point.x + offset.x) / MapLandscapeSettings.hexWidth, (point.y + offset.y) / MapLandscapeSettings.hexWidth)
    }

    // MARK: - Heights

    private mutating func raiseGround() {
        let canvas = raster.canvas
        // Drawn even when the angle and the crater are taken over, so that what follows is drawn the same.
        var coastAngle = random.double(0...(2 * .pi))
        crater = CGPoint(x: canvas.width * random.double(0.42...0.58), y: canvas.height * random.double(0.42...0.58))
        if let inherited = inheritance.scaling {
            coastAngle = inherited.coastAngle
            crater = inherited.crater
        }
        let offset = inheritance.offset(for: settings)
        let centers = settings.kind == .continents ? continentCenters() : []
        var elevation = [Double](repeating: 0, count: raster.count)
        for index in elevation.indices {
            let local = raster.point(index)
            // Where the sample lies on the first map of the landscape.
            let point = CGPoint(x: local.x + offset.x, y: local.y + offset.y)
            let (x, y) = hexPoint(local)
            let warpX = x + (noise.fractal(x / 6, y / 6, salt: 11, octaves: 3) - 0.5) * 4
            let warpY = y + (noise.fractal(x / 6, y / 6, salt: 12, octaves: 3) - 0.5) * 4
            switch settings.kind {
            case .hills:
                elevation[index] = noise.fractal(warpX / 9, warpY / 9, salt: 1)
            case .mountains:
                let range = noise.ridged(warpX / 8, warpY / 8, salt: 2)
                elevation[index] = noise.fractal(x / 12, y / 12, salt: 1) * 0.45 + pow(range, 1.6) * 0.75
            case .coast:
                let across = (point.x / canvas.width - 0.5) * cos(coastAngle) + (point.y / canvas.height - 0.5) * sin(coastAngle)
                // Held where the first map ends at most, so that the maps far off do not become all sea or all mountain.
                elevation[index] = noise.fractal(warpX / 7, warpY / 7, salt: 1) * 0.9 + min(max(across, -0.72), 0.72) * 0.55
            case .desert:
                let base = noise.fractal(x / 12, y / 12, salt: 1, octaves: 3) * 0.3
                let table = noise.fractal(warpX / 7, warpY / 7, salt: 3)
                let mesa = smoothstep(0.54, 0.575, table) * 0.4 + smoothstep(0.64, 0.665, table) * 0.3
                let along = warpX * cos(coastAngle) + warpY * sin(coastAngle)
                let dune = (1 - abs(sin(along * .pi / 1.7))) * 0.07 * (1 - smoothstep(0.5, 0.56, table))
                elevation[index] = base + mesa + dune
            case .swamp:
                elevation[index] = noise.fractal(warpX / 4.5, warpY / 4.5, salt: 1, octaves: 4)
            case .arctic:
                elevation[index] = noise.fractal(warpX / 10, warpY / 10, salt: 1) * 0.65
                    + pow(noise.ridged(warpX / 7, warpY / 7, salt: 2), 2.2) * 0.55
            case .continents:
                elevation[index] = continentHeight(at: point, hex: (x, y), warped: (warpX, warpY), centers: centers)
            case .volcanic:
                let dx = point.x - crater.x
                let dy = point.y - crater.y
                let distance = (dx * dx + dy * dy).squareRoot() / (min(canvas.width, canvas.height) * 0.55)
                    + (noise.fractal(x / 4, y / 4, salt: 4, octaves: 3) - 0.5) * 0.22
                let cone = pow(max(0, 1 - distance), 1.5)
                let pit = max(0, 0.13 - distance) * 2.6
                elevation[index] = cone - pit + noise.fractal(warpX / 5, warpY / 5, salt: 1) * 0.3
            }
        }

        let waterShare = inheritance.waterShare ?? settings.kind.waterShare
        let lowest = inheritance.scaling?.lowest ?? elevation.min() ?? 0
        let span = inheritance.scaling?.span ?? max((elevation.max() ?? 1) - lowest, 0.000_1)
        elevation = elevation.map { ($0 - lowest) / span }
        let water: Double
        if let inherited = inheritance.scaling {
            water = inherited.water
        } else if waterShare > 0 {
            let sorted = elevation.sorted()
            water = sorted[min(sorted.count - 1, Int(Double(sorted.count) * waterShare))]
        } else {
            water = 0
        }
        scaling = MapLandscapeScaling(lowest: lowest, span: span, water: water, coastAngle: coastAngle, crater: crater)
        shore = elevation.map { Float($0 - water) }
        if water == 0 { shore = shore.map { $0 + 0.05 } }
        // A map beside the first one may reach past its highest and lowest ground.
        heights = elevation.map { Float(min(max(0, $0 - water) / max(1 - water, 0.000_1), 1)) }
    }

    /// Where the large lands of a world lie, as fractions of the first map, and how far each reaches in widths of it. Seeded
    /// by the world, so that the maps beside the first one know them too.
    private func continentCenters() -> [(x: Double, y: Double, reach: Double)] {
        var random = MapGeneratorRandom(seed: settings.seed ^ 0x434F_4E54)
        return [
            (random.double(0.22...0.3), random.double(0.34...0.52), random.double(0.24...0.3)),
            (random.double(0.64...0.74), random.double(0.3...0.46), random.double(0.27...0.33)),
            (random.double(0.45...0.68), random.double(0.72...0.82), random.double(0.16...0.22)),
            (random.double(0.18...0.32), random.double(0.76...0.86), random.double(0.1...0.15)),
        ]
    }

    /// Continents around their centers with ragged coasts, islands where the fine noise rises out of the sea, mountain ranges
    /// where a second noise allows them, and open water along the edge of the first map.
    private func continentHeight(
        at point: CGPoint, hex: (x: Double, y: Double), warped: (x: Double, y: Double), centers: [(x: Double, y: Double, reach: Double)]
    ) -> Double {
        let canvas = raster.canvas
        let aspect = canvas.height / canvas.width
        // Bent in the large, so that the lands are no circles.
        let x = point.x / canvas.width + (noise.fractal(hex.x / 9, hex.y / 9, salt: 7, octaves: 4) - 0.5) * 0.3
        let y = point.y / canvas.height + (noise.fractal(hex.x / 9, hex.y / 9, salt: 8, octaves: 4) - 0.5) * 0.3
        let mass = centers.map { max(0, 1 - hypot(x - $0.x, (y - $0.y) * aspect) / $0.reach) }.max() ?? 0
        let detail = noise.fractal(warped.x / 6, warped.y / 6, salt: 1)
        let range = pow(noise.ridged(warped.x / 7, warped.y / 7, salt: 2), 1.8)
            * smoothstep(0.46, 0.62, noise.fractal(hex.x / 11, hex.y / 11, salt: 6, octaves: 3))
        var rim = 0.0
        if inheritance.patches.isEmpty, inheritance.tileX == 0, inheritance.tileY == 0 {
            let edge = max(abs(point.x / canvas.width - 0.5), abs(point.y / canvas.height - 0.5)) * 2
            rim = smoothstep(0.8, 1, edge) * 0.5
        }
        return min(mass * 1.6, 0.6) + detail * 0.75 + range * 0.45 * min(mass * 3, 1) - rim
    }

    private func smoothstep(_ low: Double, _ high: Double, _ value: Double) -> Double {
        let t = min(max((value - low) / (high - low), 0), 1)
        return t * t * (3 - 2 * t)
    }

    // MARK: - Water

    /// Finds where water runs: every sample gets the neighbour it drains into, hollows fill to lakes, and where enough
    /// ground drains through a sample a river runs.
    private mutating func drain() {
        let count = raster.count
        var level = heights.map(Double.init)
        // Roughness keeps water from running in straight lines; an even slope, a volcano's or a dune's, needs more of it.
        let roughness: Double = switch settings.kind {
        case .volcanic: 0.3
        case .desert: 0.16
        default: 0.08
        }
        for index in level.indices {
            let (x, y) = hexPoint(raster.point(index))
            level[index] += (noise.fractal(x / 1.6, y / 1.6, salt: 21, octaves: 3) - 0.5) * roughness
        }
        var filled = level
        downstream = [Int](repeating: -1, count: count)
        var seen = [Bool](repeating: false, count: count)
        var order: [Int] = []
        order.reserveCapacity(count)
        var queue = MapLandscapeQueue()
        for index in 0..<count where raster.isEdge(index) || shore[index] < 0 {
            seen[index] = true
            queue.insert(index, value: filled[index])
        }
        // Flooding from the outlets upward: every sample drains to the one it was reached from.
        while let (value, index) = queue.popLowest() {
            order.append(index)
            raster.forNeighbors(of: index) { neighbor, _ in
                guard !seen[neighbor] else { return }
                seen[neighbor] = true
                // On a filled flat the step up is uneven, so that the way across it winds.
                let step = 0.000_01 + 0.000_2 * noise.value(Double(neighbor % raster.columns) / 5, Double(neighbor / raster.columns) / 5, salt: 22)
                filled[neighbor] = max(level[neighbor], value + step)
                downstream[neighbor] = index
                queue.insert(neighbor, value: filled[neighbor])
            }
        }
        var flow = [Int](repeating: 1, count: count)
        for index in order.reversed() where downstream[index] >= 0 {
            flow[downstream[index]] += flow[index]
        }

        lava = [Bool](repeating: false, count: count)
        fillHollows(level: level, filled: filled)
        taken = [Bool](repeating: false, count: count)
        if settings.kind == .volcanic, inheritance.patches.isEmpty { pourLava() }
        if settings.hasRivers, inheritance.courses == nil { traceRivers(flow: flow) }
    }

    /// Lakes in the hollows, and the lava lake of a crater.
    private mutating func fillHollows(level: [Double], filled: [Double]) {
        switch settings.kind {
        case .hills, .mountains, .swamp, .arctic, .continents:
            // Only hollows deeper than the roughness makes them; mountains keep fewer of them.
            let depth = settings.kind == .mountains ? 0.07 : 0.05
            for index in heights.indices where filled[index] - level[index] > depth && shore[index] >= 0 {
                heights[index] = Float(min(max(filled[index], 0), 1))
                shore[index] = -Float(min(filled[index] - level[index], 0.2))
            }
        case .volcanic:
            let reach = min(raster.canvas.width, raster.canvas.height) * 0.12
            for index in heights.indices {
                let point = raster.point(index)
                guard hypot(point.x - crater.x, point.y - crater.y) < reach, filled[index] - level[index] > 0.01 else { continue }
                lava[index] = true
                heights[index] = Float(min(max(filled[index] - 0.02, 0), 1))
            }
        case .coast, .desert:
            break
        }
    }

    private mutating func pourLava() {
        let rim = min(raster.canvas.width, raster.canvas.height) * 0.11
        let start = random.double(0...(2 * .pi))
        for flowIndex in 0..<3 {
            let angle = start + Double(flowIndex) * 2.1 + random.double(-0.4...0.4)
            let head = CGPoint(x: crater.x + cos(angle) * rim, y: crater.y + sin(angle) * rim)
            var path: [Int] = []
            var current = raster.index(at: head)
            let length = random.int(30...70)
            while current >= 0, path.count < length, shore[current] >= 0 {
                path.append(current)
                current = downstream[current]
            }
            guard path.count > 3 else { continue }
            addCourse(.lava, path: path) { step in
                MapLandscapeSettings.hexWidth * (0.3 - 0.22 * Double(step) / Double(path.count))
            }
        }
    }

    private mutating func traceRivers(flow: [Int]) {
        let share: Double = switch (settings.scale, settings.kind) {
        case (.battlefield, _): 0.07
        case (_, .swamp): 0.02
        case (_, .desert): 0.06
        default: 0.012
        }
        let threshold = max(12, Int(Double(raster.count) * share))
        let isRiver = (0..<raster.count).map { flow[$0] >= threshold && shore[$0] >= 0 && !lava[$0] }
        var hasUpstream = [Bool](repeating: false, count: raster.count)
        for index in isRiver.indices where isRiver[index] && downstream[index] >= 0 {
            hasUpstream[downstream[index]] = true
        }
        var visited = [Bool](repeating: false, count: raster.count)
        let kind: MapLandscapeCourse.Kind = switch settings.kind {
        case .desert: .dry
        case .arctic: .ice
        case .volcanic: .water
        default: .water
        }
        // The closer the look, the wider a river is against a hex.
        let shares: (widest: Double, narrowest: Double) = switch settings.scale {
        case .world: (0.18, 0.05)
        case .region: (0.26, 0.08)
        case .local: (0.45, 0.16)
        case .battlefield: (0.75, 0.32)
        }
        let widest = MapLandscapeSettings.hexWidth * shares.widest
        let narrowest = MapLandscapeSettings.hexWidth * shares.narrowest
        for head in isRiver.indices where isRiver[head] && !hasUpstream[head] {
            var path: [Int] = []
            var current = head
            while current >= 0 {
                path.append(current)
                if visited[current] || shore[current] < 0 { break }
                visited[current] = true
                current = downstream[current]
            }
            // A river of its own that would run onto ground taken over is not painted: that ground has its rivers.
            guard path.count > 2, !path.contains(where: { isTakenOver(raster.point($0)) }) else { continue }
            addCourse(kind, path: path) { step in
                let amount = Double(flow[path[step]]) / Double(threshold)
                return min(widest, narrowest * max(1, amount.squareRoot()))
            }
        }
        // The bed lies a little below the ground around it; in the desert it cuts a canyon.
        let depth: Float = settings.kind == .desert ? 0.16 : 0.025
        let reach = settings.kind == .desert ? 3 : 1
        var cut = [Float](repeating: 0, count: raster.count)
        for index in visited.indices where visited[index] {
            let column = index % raster.columns
            let row = index / raster.columns
            for dy in -reach...reach {
                for dx in -reach...reach {
                    let x = column + dx
                    let y = row + dy
                    guard x >= 0, y >= 0, x < raster.columns, y < raster.rows else { continue }
                    let falloff = 1 - Float(max(abs(dx), abs(dy))) / Float(reach + 1)
                    cut[y * raster.columns + x] = max(cut[y * raster.columns + x], depth * falloff)
                }
            }
        }
        for index in heights.indices where shore[index] >= 0 {
            heights[index] = max(0, heights[index] - cut[index])
        }
    }

    private mutating func addCourse(_ kind: MapLandscapeCourse.Kind, path: [Int], width: (Int) -> Double) {
        let points = path.map { raster.point($0) }
        let widths = path.indices.map(width)
        for (step, index) in path.enumerated() {
            markTaken(around: raster.point(index), radius: widths[step] / 2)
        }
        courses.append(MapLandscapeCourse(kind: kind, points: smoothed(points), widths: widths))
    }

    /// Each inner point moved toward its neighbours, which takes the corners of the raster out of a line.
    func smoothed(_ points: [CGPoint]) -> [CGPoint] {
        guard points.count > 2 else { return points }
        var result = points
        for _ in 0..<3 {
            var next = result
            for index in 1..<(result.count - 1) {
                next[index] = CGPoint(
                    x: (result[index - 1].x + result[index].x * 2 + result[index + 1].x) / 4,
                    y: (result[index - 1].y + result[index].y * 2 + result[index + 1].y) / 4
                )
            }
            result = next
        }
        return result
    }

    mutating func markTaken(around point: CGPoint, radius: Double) {
        let spacing = raster.spacing
        // A river of a stored record can be of any width.
        guard radius.isFinite, radius >= 0 else { return }
        let reach = Int(min((radius / spacing).rounded(.up), Double(max(raster.columns, raster.rows))))
        let center = raster.index(at: point)
        for dy in -reach...reach {
            for dx in -reach...reach {
                let x = center % raster.columns + dx
                let y = center / raster.columns + dy
                guard x >= 0, y >= 0, x < raster.columns, y < raster.rows else { continue }
                taken[y * raster.columns + x] = true
            }
        }
    }

    // MARK: - Ground

    /// How steep the ground is at a sample: the height gained over the distance, at the map's own proportions.
    func slope(_ index: Int) -> Double {
        let column = index % raster.columns
        let row = index / raster.columns
        let left = heights[row * raster.columns + max(column - 1, 0)]
        let right = heights[row * raster.columns + min(column + 1, raster.columns - 1)]
        let up = heights[max(row - 1, 0) * raster.columns + column]
        let down = heights[min(row + 1, raster.rows - 1) * raster.columns + column]
        let rise = settings.reliefShare * max(raster.canvas.width, raster.canvas.height)
        let dx = Double(right - left) * rise / (2 * raster.spacing)
        let dy = Double(down - up) * rise / (2 * raster.spacing)
        return (dx * dx + dy * dy).squareRoot()
    }

    private mutating func coverGround() {
        ground = heights.indices.map { index in
            let (x, y) = hexPoint(raster.point(index))
            let height = Double(heights[index])
            let steep = slope(index)
            let patch = noise.fractal(x / 3.5, y / 3.5, salt: 31, octaves: 4)
            let ragged = height + (patch - 0.5) * 0.18
            if let climate = climate(at: index) {
                return Self.cover(climate, height: height, steep: steep, patch: patch)
            }
            switch settings.kind {
            case .hills:
                if steep > 1.1 || ragged > 0.86 { return .rock }
                return patch > 0.56 ? .forest : .grass
            case .mountains:
                if ragged > 0.68 { return steep > 1.7 ? .rock : .snow }
                if ragged > 0.44 || steep > 1.2 { return .rock }
                return patch > 0.5 ? .forest : .grass
            case .coast:
                if height < 0.05 { return .sand }
                if steep > 1.1 || ragged > 0.8 { return .rock }
                return patch > 0.55 ? .forest : .grass
            case .desert:
                return steep > 0.9 ? .rock : .sand
            case .swamp:
                if patch > 0.58 { return .forest }
                return height < 0.18 || patch < 0.42 ? .mud : .grass
            case .arctic:
                return steep > 1.2 ? .rock : .snow
            case .volcanic:
                if height < 0.04 { return .sand }
                if ragged > 0.38 { return steep > 1 ? .rock : .ash }
                return patch > 0.52 ? .forest : .grass
            case .continents:
                return .grass
            }
        }
    }

    /// The climate a sample is covered by; `nil` where the kind of land says it all.
    func climate(at index: Int) -> MapLandscapeClimate? {
        if let climate = settings.climate { return climate }
        guard settings.kind == .continents else { return nil }
        let local = raster.point(index)
        let offset = inheritance.offset(for: settings)
        return Self.climate(
            at: CGPoint(x: local.x + offset.x, y: local.y + offset.y), canvas: raster.canvas, seed: settings.seed
        )
    }

    // MARK: - Roads and settlements

    private mutating func layRoads() {
        guard settings.hasRoads else { return }
        if inheritance.isDetail, settings.scale.hasSettlements {
            layDetailRoads()
            return
        }
        if settings.scale == .battlefield {
            if let inherited = inheritance.roads {
                takeOverRoads(inherited)
                return
            }
            // The path of a map beside stored ones goes on from them.
            guard inheritance.patches.isEmpty else {
                layRoadsBeside([])
                return
            }
            let start = CGPoint(x: 0, y: raster.canvas.height * random.double(0.25...0.75))
            let end = CGPoint(x: raster.canvas.width, y: raster.canvas.height * random.double(0.25...0.75))
            addRoad(from: start, to: end)
            return
        }
        let settlements = settle()
        if !inheritance.patches.isEmpty {
            layRoadsBeside(settlements)
            return
        }
        var connected = Array(settlements.prefix(1))
        for place in settlements.dropFirst() {
            guard let nearest = connected.min(by: { hypot($0.x - place.x, $0.y - place.y) < hypot($1.x - place.x, $1.y - place.y) }) else { continue }
            addRoad(from: nearest, to: place)
            connected.append(place)
        }
        // A road out of the map, from the first settlement. A world ends in the sea.
        if let first = settlements.first, settings.kind != .continents {
            let edge = first.x < raster.canvas.width / 2 ? 0 : raster.canvas.width
            addRoad(from: first, to: CGPoint(x: edge, y: first.y))
        }
        // The first settlement is the town the road out of the map starts at; the others are villages. A world has more cities.
        let cities = cityCount(of: settlements.count)
        self.settlements = settlements.enumerated().map {
            MapLandscapeSettlement(center: $0.element, isTown: $0.offset < cities)
        }
        for place in self.settlements { build(place) }
    }

    /// How many of `count` settlements are towns or cities: the first ones.
    private func cityCount(of count: Int) -> Int {
        settings.scale == .world ? max(1, (count + 2) / 3) : 1
    }

    /// The roads and settlements of the map of a hex: the roads that cross the hex, the settlement that lies on it, and
    /// where the map is large enough for them, settlements of its own.
    private mutating func layDetailRoads() {
        takeOverRoads(inheritance.roads ?? [])
        let inherited = inheritance.detailSettlements
        let own = inheritance.addsOwnSettlements ? settle() : []
        var connected = roads.flatMap { $0 }.filter { CGRect(origin: .zero, size: raster.canvas).contains($0) }
        // No road leads to a landmark.
        for place in inherited.filter({ $0.landmark == nil }).map(\.center) + own {
            if let nearest = connected.min(by: { hypot($0.x - place.x, $0.y - place.y) < hypot($1.x - place.x, $1.y - place.y) }) {
                if hypot(nearest.x - place.x, nearest.y - place.y) > MapLandscapeSettings.hexWidth * 0.5 { addRoad(from: nearest, to: place) }
            }
            connected.append(place)
        }
        // Those taken over come first: they have their names already.
        settlements = inherited + own.map { MapLandscapeSettlement(center: $0, isTown: false) }
        for place in settlements { build(place) }
    }

    /// Flat, dry places away from each other and from the edge.
    private mutating func settle() -> [CGPoint] {
        var usual: Int = switch settings.size {
        case .small: 2
        case .medium: 3
        case .large: 4
        case .huge: 5
        }
        if settings.scale == .world { usual *= 2 }
        // Country around a place is mostly empty.
        if settings.scale == .local { usual = 1 }
        let inherited = inheritance.detailSettlements.count { $0.landmark == nil }
        let wanted = max(0, (settings.wantedSettlements ?? usual) - inherited)
        // A map with inherited ground has its city already, or gets villages only.
        let cities = inheritance.isDetail || !inheritance.patches.isEmpty ? 0 : cityCount(of: wanted)
        let canvas = raster.canvas
        // More of them than the size holds stand closer.
        let apart = min(canvas.width, canvas.height) * (wanted > usual ? 0.2 : 0.3)
        var places: [CGPoint] = []
        for _ in 0..<600 where places.count < wanted {
            let point = CGPoint(x: canvas.width * random.double(0.08...0.92), y: canvas.height * random.double(0.08...0.92))
            let index = raster.index(at: point)
            guard shore[index] > 0.01, !taken[index], !lava[index], heights[index] < 0.5, slope(index) < 0.45,
                  // The walls of a city do not stand in the water.
                  places.count >= cities || isDry(around: point, radius: MapLandscapeSettings.hexWidth * 0.8),
                  places.allSatisfy({ hypot($0.x - point.x, $0.y - point.y) > apart }),
                  // Away from the ground taken over, which has its villages already.
                  (inheritance.settlements + inheritance.detailSettlements)
                      .allSatisfy({ hypot($0.center.x - point.x, $0.center.y - point.y) > apart }),
                  !isTakenOver(point, margin: MapLandscapeSettings.hexWidth * 1.5) else { continue }
            places.append(point)
        }
        return places
    }

    /// The cheapest way over the ground: around steep slopes, and over water only where it is short.
    mutating func addRoad(from start: CGPoint, to end: CGPoint) {
        let first = raster.index(at: start)
        let last = raster.index(at: end)
        guard first != last else { return }
        var cost = [Double](repeating: .infinity, count: raster.count)
        var previous = [Int](repeating: -1, count: raster.count)
        var queue = MapLandscapeQueue()
        cost[first] = 0
        queue.insert(first, value: 0)
        let target = raster.point(last)
        while let (_, index) = queue.popLowest(), index != last {
            let reached = cost[index]
            raster.forNeighbors(of: index) { neighbor, distance in
                let climb = Double(abs(heights[neighbor] - heights[index]))
                var step = distance * (1 + climb * 220)
                if shore[neighbor] < 0 || lava[neighbor] { step += 25 }
                // A new road stays off the ground taken over, which shows only the roads it had.
                if !inheritance.patches.isEmpty, isTakenOver(raster.point(neighbor)) { step += 40 }
                let total = reached + step
                guard total < cost[neighbor] else { return }
                cost[neighbor] = total
                previous[neighbor] = index
                let point = raster.point(neighbor)
                queue.insert(neighbor, value: total + hypot(point.x - target.x, point.y - target.y) / raster.spacing)
            }
        }
        var path: [Int] = []
        var current = last
        while current >= 0 {
            path.append(current)
            current = previous[current]
        }
        guard path.count > 2 else { return }
        for index in path { markTaken(around: raster.point(index), radius: MapLandscapeSettings.hexWidth * 0.15) }
        roads.append(smoothed(smoothed(smoothed(smoothed(path.reversed().map { raster.point($0) })))))
    }

    /// Puts what a village, town or landmark is seen by on the ground: one drawing on a world or region, houses on a closer map.
    mutating func build(_ place: MapLandscapeSettlement) {
        let width = MapLandscapeSettings.hexWidth
        if let landmark = place.landmark {
            stamp(landmark.sceneryKind, at: place.center, radius: width * landmark.symbolRadius)
        } else if settings.scale == .world || settings.scale == .region {
            stamp(place.isTown ? .city : .village, at: place.center, radius: width * (place.isTown ? 1.05 : 0.45))
        } else {
            buildHouses(at: place.center, isTown: place.isTown)
        }
    }

    /// One drawing of a place, with the ground under it kept free.
    private mutating func stamp(_ kind: MapTerrainScenery.Kind, at point: CGPoint, radius: Double) {
        add(kind, at: point, radius: radius)
        markTaken(around: point, radius: radius * 1.1)
    }

    private func isDry(around point: CGPoint, radius: Double) -> Bool {
        (0..<8).allSatisfy { step in
            let angle = Double(step) * .pi / 4
            return shore[raster.index(at: CGPoint(x: point.x + cos(angle) * radius, y: point.y + sin(angle) * radius))] > 0
        }
    }

    private mutating func buildHouses(at place: CGPoint, isTown: Bool) {
        let width = MapLandscapeSettings.hexWidth
        let count = isTown ? random.int(12...16) : random.int(5...9)
        let spread = isTown ? 1.0 : 0.75
        var houses: [CGPoint] = []
        for _ in 0..<200 where houses.count < count {
            let point = CGPoint(x: place.x + random.double(-spread...spread) * width, y: place.y + random.double(-spread...spread) * width)
            guard point.x > 0, point.y > 0, point.x < raster.canvas.width, point.y < raster.canvas.height,
                  shore[raster.index(at: point)] > 0, houses.allSatisfy({ hypot($0.x - point.x, $0.y - point.y) > width * 0.3 }) else { continue }
            houses.append(point)
        }
        for point in houses {
            add(.house, at: point, radius: width * random.double(0.12...0.17))
            markTaken(around: point, radius: width * 0.25)
        }
    }

    // MARK: - Trees and rocks

    private mutating func add(_ kind: MapTerrainScenery.Kind, at point: CGPoint, radius: Double) {
        let longer = max(raster.canvas.width, raster.canvas.height)
        scenery.append(MapTerrainScenery(
            kind: kind,
            x: (point.x / raster.canvas.width * 10_000).rounded() / 10_000,
            y: (point.y / raster.canvas.height * 10_000).rounded() / 10_000,
            radius: (radius / longer * 100_000).rounded() / 100_000
        ))
    }

    private mutating func plant() {
        let width = MapLandscapeSettings.hexWidth
        // How large a tree and a rock are drawn, and how far apart they stand.
        let look: (step: Double, rock: ClosedRange<Double>, tree: ClosedRange<Double>) = switch settings.scale {
        case .world: (0.34, 0.05...0.09, 0.09...0.13)
        case .region: (0.4, 0.07...0.13, 0.14...0.2)
        case .local: (0.55, 0.1...0.2, 0.2...0.3)
        case .battlefield: (0.8, 0.14...0.34, 0.3...0.46)
        }
        let step = width * look.step
        let houses = scenery
        scenery = []
        var y = step / 2
        while y < raster.canvas.height {
            var x = step / 2
            while x < raster.canvas.width {
                let point = CGPoint(x: x + random.double(-0.4...0.4) * step, y: y + random.double(-0.4...0.4) * step)
                x += step
                guard point.x > 0, point.y > 0, point.x < raster.canvas.width, point.y < raster.canvas.height else { continue }
                let index = raster.index(at: point)
                guard shore[index] > 0.005, !taken[index], !lava[index], let kind = growth(at: index) else { continue }
                let radius = width * random.double(kind == .rock ? look.rock : look.tree)
                add(kind, at: point, radius: radius)
            }
            y += step
        }
        // Thinned evenly when there is more than the map keeps; houses always stay.
        let room = MapTerrain.maximumScenery - houses.count
        if scenery.count > room {
            let keep = Double(room) / Double(scenery.count)
            var carried = 0.0
            scenery = scenery.filter { _ in
                carried += keep
                guard carried >= 1 else { return false }
                carried -= 1
                return true
            }
        }
        scenery += houses
    }

    /// What grows at a sample, if anything.
    private mutating func growth(at index: Int) -> MapTerrainScenery.Kind? {
        let height = Double(heights[index])
        let battlefield = settings.scale == .battlefield
        // In a forest of a battlefield there is still room to move.
        let forest = battlefield ? 0.55 : 0.85
        if let climate = climate(at: index) {
            return growth(in: climate, on: ground[index], at: index, forest: forest)
        }
        switch (settings.kind, ground[index]) {
        case (.hills, .forest): return random.chance(forest) ? (random.chance(0.7) ? .broadleaf : .conifer) : nil
        case (.hills, .rock), (.coast, .rock): return random.chance(0.18) ? .rock : nil
        case (.hills, .grass): return random.chance(0.02) ? .broadleaf : (random.chance(battlefield ? 0.02 : 0.005) ? .rock : nil)
        case (.mountains, .forest): return random.chance(forest) ? .conifer : nil
        case (.mountains, .rock): return random.chance(battlefield ? 0.14 : 0.07) ? .rock : nil
        case (.mountains, .grass): return random.chance(0.03) ? .conifer : (random.chance(0.02) ? .rock : nil)
        case (.coast, .sand): return random.chance(0.12) ? .palm : nil
        case (.coast, .forest): return random.chance(forest) ? (random.chance(0.4) ? .palm : .broadleaf) : nil
        case (.coast, .grass): return random.chance(0.02) ? .palm : nil
        case (.desert, .sand): return random.chance(battlefield ? 0.025 : 0.012) ? .cactus : (random.chance(0.008) ? .rock : nil)
        case (.desert, .rock): return random.chance(0.08) ? .rock : nil
        case (.swamp, .forest): return random.chance(forest) ? (random.chance(0.55) ? .broadleaf : .deadTree) : nil
        case (.swamp, .mud): return random.chance(0.08) ? .deadTree : nil
        case (.swamp, .grass): return random.chance(0.05) ? .broadleaf : nil
        case (.arctic, .snow):
            let (x, y) = hexPoint(raster.point(index))
            if height < 0.35, noise.fractal(x / 4, y / 4, salt: 41, octaves: 3) > 0.6 { return random.chance(forest) ? .snowConifer : nil }
            return random.chance(0.006) ? .rock : nil
        case (.arctic, .rock): return random.chance(0.1) ? .rock : nil
        case (.volcanic, .ash): return random.chance(0.04) ? .deadTree : (random.chance(0.05) ? .rock : nil)
        case (.volcanic, .rock): return random.chance(0.12) ? .rock : nil
        case (.volcanic, .forest): return random.chance(forest) ? (random.chance(0.6) ? .palm : .broadleaf) : nil
        default: return nil
        }
    }

    /// What grows on the ground of a land with a climate.
    private mutating func growth(
        in climate: MapLandscapeClimate, on ground: MapLandscapeGround, at index: Int, forest: Double
    ) -> MapTerrainScenery.Kind? {
        switch ground {
        case .forest:
            guard random.chance(forest) else { return nil }
            return climate == .temperate && random.chance(0.7) ? .broadleaf : .conifer
        case .jungle:
            guard random.chance(forest) else { return nil }
            return random.chance(0.35) ? .palm : .broadleaf
        case .snow:
            let (x, y) = hexPoint(raster.point(index))
            if Double(heights[index]) < 0.35, noise.fractal(x / 4, y / 4, salt: 41, octaves: 3) > 0.62 {
                return random.chance(forest) ? .snowConifer : nil
            }
            return random.chance(0.006) ? .rock : nil
        case .rock: return random.chance(0.09) ? .rock : nil
        case .grass: return random.chance(0.02) ? (climate == .cold ? .conifer : .broadleaf) : nil
        case .steppe: return random.chance(0.004) ? .broadleaf : (random.chance(0.006) ? .rock : nil)
        case .sand:
            if climate == .desert { return random.chance(0.012) ? .cactus : (random.chance(0.008) ? .rock : nil) }
            return climate == .jungle && random.chance(0.08) ? .palm : nil
        case .mud: return random.chance(0.08) ? .deadTree : nil
        case .ash: return random.chance(0.04) ? .deadTree : (random.chance(0.04) ? .rock : nil)
        }
    }
}
