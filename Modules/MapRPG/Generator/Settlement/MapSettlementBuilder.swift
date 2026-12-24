// @copyright André Trettin

import CoreGraphics
import Foundation

/// Lays out a village or city from the answers: water, streets, the market square, the wall, the important places and the
/// houses along the streets, then fields and trees. Pure and seeded: the same settings give the same place.
struct MapSettlementBuilder {
    private let settings: MapSettlementSettings
    private var random: MapGeneratorRandom
    private var result: MapSettlement
    private var index: MapSettlementIndex

    private let center: CGPoint
    /// How far the built ground reaches from the middle.
    private let radiusX: Double
    private let radiusY: Double
    /// The side of the map the sea lies on: 0 north, 1 east, 2 south, 3 west.
    private var seaSide = 0

    private var meter: Double { settings.pixelsPerMeter }
    private var isCity: Bool { settings.kind == .city }

    private init(settings: MapSettlementSettings) {
        self.settings = settings
        random = MapGeneratorRandom(seed: settings.seed ^ 0x5E77_1E3E_4A57)
        let canvas = settings.canvasSize
        result = MapSettlement(settings: settings, canvas: canvas)
        index = MapSettlementIndex(cell: 30 * settings.pixelsPerMeter)
        center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
        radiusX = canvas.width * (settings.kind == .city ? 0.43 : 0.40)
        radiusY = canvas.height * (settings.kind == .city ? 0.43 : 0.40)
    }

    static func build(_ settings: MapSettlementSettings) -> MapSettlement {
        var builder = MapSettlementBuilder(settings: settings)
        builder.layWater()
        switch settings.layout {
        case .grown: builder.layGrownStreets()
        case .grid: builder.layGridStreets()
        case .rings: builder.layRingStreets()
        }
        builder.laySquare()
        builder.layWall()
        builder.build()
        if settings.hasFields { builder.layFields() }
        builder.plant()
        return builder.result
    }

    // MARK: - Water

    private mutating func layWater() {
        let canvas = result.canvas
        switch settings.water {
        case .none:
            break
        case .river:
            let angle = random.double(0...(.pi))
            let along = CGVector(dx: cos(angle), dy: sin(angle))
            let across = CGVector(dx: -along.dy, dy: along.dx)
            let side = random.chance(0.5) ? 1.0 : -1.0
            let drawn = min(radiusX, radiusY) * random.double(0.3...0.5)
            let length = hypot(canvas.width, canvas.height)
            let phase = random.double(0...(2 * .pi))
            let wave = min(canvas.width, canvas.height) * random.double(0.03...0.05)
            let width = (isCity ? 28 : 9) * meter
            // Far enough from the middle that its bends leave the market square dry.
            let offset = side * max(drawn, squareRadius * 1.25 + width / 2 + wave * 1.3 + 4 * meter)
            result.river = (0...60).map { step in
                let s = (Double(step) / 60 - 0.5) * length
                let bend = sin(s / length * 9 + phase) * wave + sin(s / length * 23 + phase * 2) * wave * 0.3
                return CGPoint(
                    x: center.x + along.dx * s + across.dx * (offset + bend),
                    y: center.y + along.dy * s + across.dy * (offset + bend)
                )
            }
            result.riverWidth = width
        case .coast:
            seaSide = random.int(0...3)
            let isAcross = seaSide % 2 == 0
            let extent = isAcross ? canvas.height : canvas.width
            let length = isAcross ? canvas.width : canvas.height
            let phase = random.double(0...(2 * .pi))
            // The shore as points along the side, at a depth from that side.
            let shore = (0...40).map { step -> CGPoint in
                let s = Double(step) / 40 * length
                let depth = extent * (0.22 + 0.025 * sin(s / length * 11 + phase) + 0.012 * sin(s / length * 31 + phase))
                return seaPoint(along: s, depth: depth)
            }
            result.sea = [seaPoint(along: 0, depth: 0)] + shore + [seaPoint(along: length, depth: 0)]
            let pierCount = isCity ? 6 : 2
            for pier in 0..<pierCount {
                let s = length * (0.3 + 0.4 * (Double(pier) + 0.5) / Double(pierCount))
                let depth = extent * 0.22
                let reach = (isCity ? 30 : 18) * meter
                let start = seaPoint(along: s, depth: depth + 4 * meter)
                let end = seaPoint(along: s, depth: depth - reach)
                result.piers.append(MapSettlementBox(
                    center: CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2),
                    width: hypot(end.x - start.x, end.y - start.y), depth: (isCity ? 6 : 4) * meter,
                    angle: atan2(end.y - start.y, end.x - start.x)
                ))
            }
        }
    }

    /// A point `along` the side the sea lies on and `depth` from it.
    private func seaPoint(along: Double, depth: Double) -> CGPoint {
        let canvas = result.canvas
        return switch seaSide {
        case 0: CGPoint(x: along, y: depth)
        case 1: CGPoint(x: canvas.width - depth, y: along)
        case 2: CGPoint(x: along, y: canvas.height - depth)
        default: CGPoint(x: depth, y: along)
        }
    }

    private func isWet(_ point: CGPoint, margin: Double = 0) -> Bool {
        if !result.sea.isEmpty {
            if MapSettlementGeometry.contains(result.sea, point) { return true }
            if margin > 0, zip(result.sea, result.sea.dropFirst()).contains(where: {
                MapSettlementGeometry.distance(from: point, toSegment: $0, $1) < margin
            }) { return true }
        }
        let half = result.riverWidth / 2 + margin
        return zip(result.river, result.river.dropFirst()).contains {
            MapSettlementGeometry.distance(from: point, toSegment: $0, $1) < half
        }
    }

    /// Whether a main road goes on at a point: to the edge of the map, over a river but not into the sea.
    private func carriesRoad(_ point: CGPoint) -> Bool {
        isOnCanvas(point) && (result.sea.isEmpty || !MapSettlementGeometry.contains(result.sea, point))
    }

    /// Whether a point lies on the built ground, `share` of its radius from the middle.
    private func isBuilt(_ point: CGPoint, share: Double = 1) -> Bool {
        let x = (point.x - center.x) / (radiusX * share)
        let y = (point.y - center.y) / (radiusY * share)
        return x * x + y * y <= 1
    }

    private func isOnCanvas(_ point: CGPoint, margin: Double = 0) -> Bool {
        point.x >= margin && point.y >= margin && point.x <= result.canvas.width - margin && point.y <= result.canvas.height - margin
    }

    // MARK: - Streets

    private var mainWidth: Double { (isCity ? 9 : 5) * meter }
    private var laneWidth: Double { (isCity ? 5 : 3) * meter }

    /// A winding line from `start` in the direction `angle`, until `keepsGoing` says no or it is `length` long.
    private func walk(
        from start: CGPoint, angle: Double, length: Double, turn: Double, random: inout MapGeneratorRandom,
        keepsGoing: (CGPoint) -> Bool
    ) -> [CGPoint] {
        let step = 14 * meter
        var points = [start]
        var heading = angle
        var travelled = 0.0
        while travelled < length, let last = points.last {
            heading += random.double(-turn...turn)
            // A road that wandered off keeps roughly to where it was going.
            heading += (angle - heading) * 0.2
            let next = CGPoint(x: last.x + cos(heading) * step, y: last.y + sin(heading) * step)
            let ends = !keepsGoing(next)
            // The last point may lie outside, so that a road leaves the map, but never in the water.
            if ends, isWet(next) { break }
            points.append(next)
            travelled += step
            if ends { break }
        }
        return points
    }

    private mutating func layGrownStreets() {
        let count = isCity ? (settings.size == .huge ? 6 : 5) : 3
        let start = random.double(0...(2 * .pi))
        var mains: [MapSettlement.Street] = []
        // The walk draws from a copy, so that it can also ask about the ground.
        var draw = random
        for road in 0..<count {
            let angle = start + Double(road) * 2 * .pi / Double(count) + draw.double(-0.3...0.3)
            let length = hypot(result.canvas.width, result.canvas.height)
            // A main road goes to the edge of the map, over a river but not into the sea.
            let points = walk(from: center, angle: angle, length: length, turn: 0.22, random: &draw) { carriesRoad($0) }
            mains.append(MapSettlement.Street(points: points, width: mainWidth, isMain: true))
        }
        random = draw
        result.streets = mains
        var lanes = branch(off: mains, every: (isCity ? 36 : 30) * meter, length: 0.25...0.65)
        if isCity {
            lanes += branch(off: lanes, every: 40 * meter, length: 0.12...0.3)
        }
        result.streets += lanes
    }

    /// Lanes leaving the streets at right angles, as far as the built ground and the water let them.
    private mutating func branch(off streets: [MapSettlement.Street], every: Double, length: ClosedRange<Double>) -> [MapSettlement.Street] {
        var lanes: [MapSettlement.Street] = []
        var draw = random
        for street in streets {
            var since = every * draw.double(0.4...0.9)
            for (from, to) in zip(street.points, street.points.dropFirst()) {
                since += hypot(to.x - from.x, to.y - from.y)
                guard since >= every, isBuilt(to, share: 0.95), !isWet(to, margin: 4 * meter) else { continue }
                since = 0
                let heading = atan2(to.y - from.y, to.x - from.x)
                let side = draw.chance(0.5) ? 1.0 : -1.0
                let reach = max(radiusX, radiusY) * draw.double(length)
                let angle = heading + side * (.pi / 2 + draw.double(-0.4...0.4))
                let points = walk(from: to, angle: angle, length: reach, turn: 0.18, random: &draw) {
                    isBuilt($0, share: 1.02) && !isWet($0, margin: 3 * meter)
                }
                if points.count > 2 { lanes.append(MapSettlement.Street(points: points, width: laneWidth, isMain: false)) }
            }
        }
        random = draw
        return lanes
    }

    private mutating func layGridStreets() {
        let angle = random.double(-0.3...0.3)
        let spacing = (isCity ? 40 : 38) * meter
        let reach = hypot(result.canvas.width, result.canvas.height) / 2
        let count = Int(reach / spacing)
        for turned in [angle, angle + .pi / 2] {
            let along = CGVector(dx: cos(turned), dy: sin(turned))
            let across = CGVector(dx: -along.dy, dy: along.dx)
            for line in -count...count {
                let isMain = line == 0
                var run: [CGPoint] = []
                func close() {
                    if run.count > 2 {
                        result.streets.append(MapSettlement.Street(points: run, width: isMain ? mainWidth : laneWidth, isMain: isMain))
                    }
                    run = []
                }
                for step in stride(from: -reach, through: reach, by: 10 * meter) {
                    let point = CGPoint(
                        x: center.x + across.dx * Double(line) * spacing + along.dx * step,
                        y: center.y + across.dy * Double(line) * spacing + along.dy * step
                    )
                    // The two middle streets lead out of the map; the others stop at the edge of the built ground.
                    let keeps = isMain ? carriesRoad(point) : isBuilt(point, share: 1.02) && !isWet(point, margin: 3 * meter)
                    if keeps { run.append(point) } else { close() }
                }
                close()
            }
        }
    }

    private mutating func layRingStreets() {
        let spacing = (isCity ? 44 : 34) * meter
        let outer = min(radiusX, radiusY)
        var ringRadius = spacing
        var ring = 0
        while ringRadius < outer {
            let share = ringRadius / outer
            let points = MapSettlementGeometry.ellipse(center: center, radiusX: radiusX * share, radiusY: radiusY * share, corners: 48)
            var run: [CGPoint] = []
            for point in points + [points[0]] {
                if !isWet(point, margin: 3 * meter) {
                    run.append(point)
                } else {
                    if run.count > 2 { result.streets.append(MapSettlement.Street(points: run, width: laneWidth, isMain: false)) }
                    run = []
                }
            }
            if run.count > 2 { result.streets.append(MapSettlement.Street(points: run, width: laneWidth, isMain: false)) }
            ringRadius += spacing
            ring += 1
        }
        let spokes = isCity ? 10 : 6
        let start = random.double(0...(2 * .pi))
        for spoke in 0..<spokes {
            let angle = start + Double(spoke) * 2 * .pi / Double(spokes)
            let isMain = spoke % 2 == 0
            var points: [CGPoint] = []
            for step in stride(from: 0.0, through: hypot(result.canvas.width, result.canvas.height), by: 10 * meter) {
                let point = CGPoint(x: center.x + cos(angle) * step, y: center.y + sin(angle) * step)
                if isMain ? !carriesRoad(point) : !isBuilt(point, share: 1.02) || isWet(point, margin: 3 * meter) { break }
                points.append(point)
            }
            if points.count > 2 {
                result.streets.append(MapSettlement.Street(points: points, width: isMain ? mainWidth : laneWidth, isMain: isMain))
            }
        }
    }

    // MARK: - Square and wall

    private var squareRadius: Double { (isCity ? 26 : 14) * meter }

    private mutating func laySquare() {
        guard settings.hasMarket else { return }
        let radius = squareRadius
        result.square = MapSettlementGeometry.ellipse(
            center: center, radiusX: radius * 1.25, radiusY: radius, corners: settings.layout == .rings ? 16 : 8
        )
    }

    private mutating func layWall() {
        guard settings.hasWall else { return }
        let sides = 44
        let points = MapSettlementGeometry.ellipse(center: center, radiusX: radiusX * 1.07, radiusY: radiusY * 1.07, corners: sides)
            .map { point in
                CGPoint(x: point.x + random.double(-3...3) * meter, y: point.y + random.double(-3...3) * meter)
            }
        let thickness = (isCity ? 4 : 2.5) * meter
        let mains = result.streets.filter(\.isMain)
        func tower(_ point: CGPoint) {
            guard isOnCanvas(point, margin: thickness), !isWet(point, margin: thickness) else { return }
            result.towers.append(MapSettlementBox(center: point, width: thickness * 1.9, depth: thickness * 1.9, angle: 0))
        }
        for corner in 0..<sides {
            let start = points[corner]
            let end = points[(corner + 1) % sides]
            let length = hypot(end.x - start.x, end.y - start.y)
            guard length > 1 else { continue }
            func along(_ share: Double) -> CGPoint {
                CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share)
            }
            func stretch(from: Double, to: Double) {
                let a = along(from)
                let b = along(to)
                let middle = along((from + to) / 2)
                guard to - from > 0.05, isOnCanvas(middle, margin: thickness), !isWet(a), !isWet(b), !isWet(middle) else { return }
                result.walls.append(MapSettlementBox(
                    center: middle, width: (to - from) * length, depth: thickness, angle: atan2(end.y - start.y, end.x - start.x)
                ))
            }
            // A main road leaves a gate: a gap with a tower on each side.
            var gate: (share: Double, width: Double)?
            for road in mains {
                for (from, to) in zip(road.points, road.points.dropFirst()) {
                    if let share = MapSettlementGeometry.crossing(start, end, from, to) { gate = (share, road.width) }
                }
            }
            if let gate {
                let half = (gate.width / 2 + 2 * meter) / length
                stretch(from: 0, to: gate.share - half)
                stretch(from: gate.share + half, to: 1)
                tower(along(max(0, gate.share - half)))
                tower(along(min(1, gate.share + half)))
            } else {
                stretch(from: 0, to: 1)
                if corner % 5 == 0 { tower(start) }
            }
        }
    }

    // MARK: - Buildings

    /// A spot beside a street where a building could stand.
    private struct Plot {
        /// The lot, its front toward the street.
        var box: MapSettlementBox
        /// The shape of the house that would stand there.
        var house: MapSettlementHouse
        /// How far from the middle, 0 to 1 on the built ground.
        var reach: Double
        /// A spot in the second row, behind the street front.
        var isBehind: Bool
    }

    private mutating func plots() -> [Plot] {
        var plots: [Plot] = []
        for street in result.streets {
            for side in [-1.0, 1.0] {
                var since = 0.0
                var next = random.double(2...8) * meter
                for (from, to) in zip(street.points, street.points.dropFirst()) {
                    let length = hypot(to.x - from.x, to.y - from.y)
                    guard length > 0 else { continue }
                    let angle = atan2(to.y - from.y, to.x - from.x)
                    while next <= since + length {
                        let share = (next - since) / length
                        let house = MapSettlementHouse.pick(kind: settings.kind, period: settings.period, random: &random)
                        let grown = house.lotFactor
                        let width = random.double(isCity ? 8...13 : 7...11) * meter * (settings.period == .fantasy ? 1 : 1.15) * grown.width
                        let depth = random.double(isCity ? 7...11 : 6...9) * meter * (settings.period == .fantasy ? 1 : 1.1) * grown.depth
                        // The far side of the lot lies away from the street on either side of it.
                        let facing = side > 0 ? angle : angle + .pi
                        let point = CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share)
                        for row in 0..<(isCity ? 2 : 1) {
                            let away = street.width / 2 + (isCity ? 1.5 : 3) * meter + depth / 2 + Double(row) * (depth + 2.5 * meter)
                            let center = CGPoint(x: point.x - sin(angle) * away * side, y: point.y + cos(angle) * away * side)
                            let x = (center.x - self.center.x) / radiusX
                            let y = (center.y - self.center.y) / radiusY
                            plots.append(Plot(
                                box: MapSettlementBox(center: center, width: width, depth: depth, angle: facing + random.double(-0.04...0.04)),
                                house: house, reach: (x * x + y * y).squareRoot(), isBehind: row > 0
                            ))
                        }
                        next += width + random.double(isCity ? 0.6...2.5 : 2...7) * meter
                    }
                    since += length
                }
            }
        }
        return plots
    }

    /// Whether a building can stand there: on the built ground, dry, and on no street, square, wall or other building. An
    /// `outside` one may also stand beyond the built ground, as a fortress outside its town.
    private func isFree(_ box: MapSettlementBox, outside: Bool = false) -> Bool {
        let corners = box.corners
        // A large lot could have water running through the middle of one of its sides.
        let middles = zip(corners, corners.dropFirst() + [corners[0]]).map { CGPoint(x: ($0.x + $1.x) / 2, y: ($0.y + $1.y) / 2) }
        let spots = corners + middles + [box.center]
        guard corners.allSatisfy({ isOnCanvas($0, margin: 4 * meter) }),
              outside || isBuilt(box.center, share: settings.hasWall ? 0.97 : 1.02),
              !spots.contains(where: { isWet($0, margin: 2 * meter) }),
              !zip(result.river, result.river.dropFirst()).contains(where: {
                  box.isCrossed(by: $0, $1, margin: result.riverWidth / 2 + 2 * meter)
              }) else { return false }
        if !result.square.isEmpty {
            let sides = zip(result.square, result.square.dropFirst() + [result.square[0]])
            if spots.contains(where: { MapSettlementGeometry.contains(result.square, $0) })
                || sides.contains(where: { box.isCrossed(by: $0, $1, margin: 0) }) { return false }
        }
        for street in result.streets {
            for (from, to) in zip(street.points, street.points.dropFirst())
            where MapSettlementGeometry.distance(from: box.center, toSegment: from, to) < box.reach + street.width / 2 {
                if box.isCrossed(by: from, to, margin: street.width / 2) { return false }
            }
        }
        return !index.overlaps(box.grown(by: (isCity ? 0.3 : 0.8) * meter))
            && !result.walls.contains { $0.overlaps(box) } && !result.towers.contains { $0.overlaps(box) }
    }

    private mutating func build() {
        var plots = plots()
        // The important places first, so that they get the spots they like; then the houses from the middle outward.
        let kinds = MapSettlementPlaceKind.list(kind: settings.kind, period: settings.period, water: settings.water)
        let wanted = MapSettlementPlaceKind.count(kind: settings.kind, size: settings.size)
        var placeCenters: [CGPoint] = []
        var placed: [(MapSettlementPlaceKind, Int)] = []
        for kind in kinds.prefix(wanted) {
            let jitter = plots.map { _ in random.double(0...0.25) }
            let order = plots.indices.sorted { a, b in
                score(plots[a], for: kind) + jitter[a] < score(plots[b], for: kind) + jitter[b]
            }
            guard let found = lot(for: kind, among: plots, order: order, apartFrom: placeCenters) else { continue }
            index.insert(found)
            placeCenters.append(found.center)
            placed.append((kind, result.buildings.count))
            var lot = MapSettlementLot(lot: found, meter: meter)
            kind.build(on: &lot, period: settings.period, random: &random)
            result.buildings.append(MapSettlement.Building(box: found, parts: lot.parts, placeNumber: nil))
        }

        let jitter = plots.map { _ in random.double(0...0.22) }
        let order = plots.indices.sorted { a, b in
            plots[a].reach + jitter[a] + (plots[a].isBehind ? 0.08 : 0) < plots[b].reach + jitter[b] + (plots[b].isBehind ? 0.08 : 0)
        }
        // Where the planned house does not fit, a plain small one may.
        let plain: MapSettlementHouse = switch settings.period {
        case .fantasy: isCity ? .house : .cottage
        case .modern: .bungalow
        case .future: .pod
        }
        for spot in order where result.buildings.count < settings.buildingCount {
            let planned = plots[spot]
            var small = planned.box
            small.width *= 0.85 / planned.house.lotFactor.width
            small.depth *= 0.85 / planned.house.lotFactor.depth
            guard let (box, house) = [(planned.box, planned.house), (small, plain)].first(where: { isFree($0.0) }) else { continue }
            index.insert(box)
            var lot = MapSettlementLot(lot: box, meter: meter)
            house.build(on: &lot, random: &random)
            result.buildings.append(MapSettlement.Building(box: box, parts: lot.parts, placeNumber: nil))
        }
        plots = []
        number(placed)
        furnish()
    }

    /// Where an important place goes: beside a street when its lot fits there, otherwise on open ground, and smaller when
    /// even that is too narrow.
    private mutating func lot(
        for kind: MapSettlementPlaceKind, among plots: [Plot], order: [Int], apartFrom centers: [CGPoint]
    ) -> MapSettlementBox? {
        // Important places keep apart, so that their numbers do not crowd; when that fails they may stand close.
        let distances = [(isCity ? 55.0 : 25.0) * meter, 0]
        func isApart(_ point: CGPoint, by distance: Double) -> Bool {
            centers.allSatisfy { hypot($0.x - point.x, $0.y - point.y) > distance }
        }
        let size = kind.lot
        for scale in [1.0, 0.8, 0.62] {
            let width = size.width * scale * meter
            let depth = size.depth * scale * meter
            for apart in distances {
                for spot in order where !plots[spot].isBehind {
                    let plot = plots[spot].box
                    // A larger lot grows away from the street.
                    let grown = (depth - plot.depth) / 2
                    let center = CGPoint(x: plot.center.x + plot.across.dx * grown, y: plot.center.y + plot.across.dy * grown)
                    guard isApart(center, by: apart) else { continue }
                    let box = MapSettlementBox(center: center, width: width, depth: depth, angle: plot.angle)
                    if isFree(box) { return box }
                }
            }
            // Open ground, facing the middle of the place. Great houses, towers and a fortress may stand outside the town.
            var best: (box: MapSettlementBox, score: Double)?
            for _ in 0..<500 {
                let point = CGPoint(x: random.double(0...result.canvas.width), y: random.double(0...result.canvas.height))
                let angle = atan2(-(point.x - center.x), point.y - center.y)
                let box = MapSettlementBox(center: point, width: width, depth: depth, angle: angle)
                let x = (point.x - center.x) / radiusX
                let y = (point.y - center.y) / radiusY
                let reach = (x * x + y * y).squareRoot()
                let score = kind.site == .center ? reach : abs(reach - 0.8)
                guard score < best?.score ?? .infinity, isApart(point, by: distances[0]),
                      isFree(box, outside: kind.site == .edge) else { continue }
                best = (box, score)
            }
            if let best { return best.box }
        }
        return nil
    }

    /// How well a spot suits a kind of place; lower is better.
    private func score(_ plot: Plot, for kind: MapSettlementPlaceKind) -> Double {
        switch kind.site {
        case .center:
            return plot.reach
        case .edge:
            return abs(plot.reach - 0.75)
        case .water:
            let points = result.river.isEmpty ? result.sea : result.river
            guard !points.isEmpty else { return plot.reach }
            let distance = points.reduce(Double.infinity) { min($0, hypot($1.x - plot.box.center.x, $1.y - plot.box.center.y)) }
            return distance / min(radiusX, radiusY)
        }
    }

    // MARK: - Wells and stalls

    /// The well of an old market square with its stalls, a fountain in later times; a well of its own without a square.
    private mutating func furnish() {
        let hasSquare = !result.square.isEmpty
        // Beside the middle, where the number of the square sits.
        let spot = hasSquare
            ? CGPoint(x: center.x + squareRadius * 0.6, y: center.y + squareRadius * 0.3)
            : center
        func lot(at point: CGPoint, size: Double, angle: Double) -> MapSettlementLot {
            MapSettlementLot(lot: MapSettlementBox(center: point, width: size * meter, depth: size * meter, angle: angle), meter: meter)
        }
        var fixture = lot(at: spot, size: 5, angle: 0)
        switch settings.period {
        case .fantasy: fixture.well()
        case .modern: fixture.fountain(wall: .stone, column: .marble)
        case .future: fixture.fountain(wall: .hull, column: .screen)
        }
        if !hasSquare {
            // Only where nothing stands and no street runs.
            guard settings.period == .fantasy, isFree(fixture.lot) else { return }
            index.insert(fixture.lot)
        }
        result.props += fixture.parts
        guard hasSquare, settings.period == .fantasy else { return }
        let cloths: [MapSettlementMaterial] = [.red, .blue, .green, .gold]
        for stall in 0..<(isCity ? 9 : 4) {
            // On the left half of the square and along its lower side, away from the well and the number.
            let angle = .pi * 0.35 + Double(stall) / Double(isCity ? 9 : 4) * .pi * 1.3
            let point = CGPoint(x: center.x + cos(angle) * squareRadius * 0.72, y: center.y + sin(angle) * squareRadius * 0.62)
            var booth = lot(at: point, size: 3, angle: angle + .pi / 2)
            booth.stall(cloth: cloths[random.int(0...(cloths.count - 1))])
            result.props += booth.parts
        }
    }

    /// Numbers the places from the top left, the market square first.
    private mutating func number(_ placed: [(MapSettlementPlaceKind, Int)]) {
        var number = 0
        if !result.square.isEmpty {
            number += 1
            result.places.append(MapSettlement.Place(id: random.uuid(), number: number, kind: .marketSquare, outline: result.square))
        }
        let band = result.canvas.height / 4
        let ordered = placed.sorted { a, b in
            let first = result.buildings[a.1].box.center
            let second = result.buildings[b.1].box.center
            return ((first.y / band).rounded(.down), first.x) < ((second.y / band).rounded(.down), second.x)
        }
        for (kind, at) in ordered {
            number += 1
            result.buildings[at].placeNumber = number
            result.places.append(MapSettlement.Place(
                id: random.uuid(), number: number, kind: kind, outline: result.buildings[at].box.grown(by: 1.5 * meter).corners
            ))
        }
    }

    // MARK: - Fields and trees

    private mutating func layFields() {
        let wanted = isCity ? 16 : 14
        var fields = MapSettlementIndex(cell: 60 * meter)
        for _ in 0..<600 where result.fields.count < wanted {
            let point = CGPoint(x: random.double(0...result.canvas.width), y: random.double(0...result.canvas.height))
            let box = MapSettlementBox(
                center: point, width: random.double(22...45) * meter, depth: random.double(14...30) * meter,
                angle: random.double(-0.5...0.5)
            )
            let corners = box.corners
            // Outside the built ground and the wall.
            guard corners.allSatisfy({ isOnCanvas($0) && !isBuilt($0, share: settings.hasWall ? 1.14 : 1) && !isWet($0, margin: 3 * meter) }),
                  !fields.overlaps(box.grown(by: 2 * meter)), !index.overlaps(box.grown(by: 3 * meter)), !isOnStreet(box) else { continue }
            fields.insert(box)
            result.fields.append(box)
        }
    }

    private func isOnStreet(_ box: MapSettlementBox) -> Bool {
        result.streets.contains { street in
            zip(street.points, street.points.dropFirst()).contains { box.isCrossed(by: $0, $1, margin: street.width / 2) }
        }
    }

    private mutating func plant() {
        // Ships and domes have few trees; a village stands among more of them than a city.
        let wanted = settings.period == .future ? 40 : (isCity ? 220 : 180)
        for _ in 0..<(wanted * 5) where result.trees.count < wanted {
            let point = CGPoint(x: random.double(0...result.canvas.width), y: random.double(0...result.canvas.height))
            let radius = random.double(1.4...2.8) * meter
            let box = MapSettlementBox(center: point, width: radius * 2, depth: radius * 2, angle: 0)
            // Most trees grow outside, a few in gardens between the houses.
            guard !isBuilt(point) || random.chance(0.2),
                  isOnCanvas(point, margin: radius), !isWet(point, margin: radius), !isOnStreet(box), !index.overlaps(box),
                  !result.walls.contains(where: { $0.overlaps(box) }), !result.fields.contains(where: { $0.overlaps(box) }),
                  result.square.isEmpty || !MapSettlementGeometry.contains(result.square, point) else { continue }
            result.trees.append(MapSettlement.Tree(center: point, radius: radius, isConifer: random.chance(0.35)))
        }
    }
}
