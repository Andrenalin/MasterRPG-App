// @copyright André Trettin

import CoreGraphics
import Foundation

// The buildings: the mills, the important places, the houses along the streets and behind them, and the shacks of the slum.
extension MapSettlementBuilder {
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

    private var wantedKinds: ArraySlice<MapSettlementPlaceKind> {
        MapSettlementPlaceKind.list(kind: settings.kind, period: settings.period, water: settings.water)
            .prefix(MapSettlementPlaceKind.count(kind: settings.kind, size: settings.size))
    }

    // MARK: - Mills

    /// The buildings that need a spot of their own: the watermill on the bank and the windmill out in the fields.
    mutating func placeLandmarks() {
        if wantedKinds.contains(.mill) { placeWatermill() }
        if isOld, settings.hasFields, let site = openSite(width: 17, depth: 17, around: 1.25) {
            settle(.windmill, on: site)
        }
    }

    /// Free ground outside the built part, as near `around` of its radius from the middle as there is.
    mutating func openSite(width: Double, depth: Double, around: Double) -> MapSettlementBox? {
        var best: (box: MapSettlementBox, score: Double)?
        for _ in 0..<700 {
            let point = CGPoint(x: random.double(0...result.canvas.width), y: random.double(0...result.canvas.height))
            let distance = reach(point)
            let score = abs(distance - around)
            guard distance > 1.1, score < best?.score ?? .infinity else { continue }
            let site = box(at: point, width: width, depth: depth, angle: angleFacingCenter(point))
            guard isFree(site, outside: true, gap: 3 * meter) else { continue }
            best = (site, score)
        }
        return best?.box
    }

    /// The watermill on the bank of the river, its wheel in the water.
    private mutating func placeWatermill() {
        let size = MapSettlementPlaceKind.mill.lot
        let depth = size.depth * meter
        let candidates = result.river.indices.dropLast().filter { reach(result.river[$0]) < 1.3 }
            .sorted { abs(reach(result.river[$0]) - 0.95) < abs(reach(result.river[$1]) - 0.95) }
        let first = random.chance(0.5) ? 1.0 : -1.0
        for at in candidates {
            let point = result.river[at]
            let next = result.river[at + 1]
            let flow = atan2(next.y - point.y, next.x - point.x)
            for side in [first, -first] {
                let normal = CGVector(dx: -sin(flow) * side, dy: cos(flow) * side)
                // The back of the house a little way from the water, its depth pointing into the river.
                let away = result.riverWidths[at] / 2 + depth / 2 + 2.4 * meter
                let middle = CGPoint(x: point.x + normal.dx * away, y: point.y + normal.dy * away)
                let angle = atan2(normal.dx, -normal.dy)
                let site = MapSettlementBox(center: middle, width: size.width * meter, depth: depth, angle: angle)
                guard isFree(site, outside: true), !result.bridges.contains(where: {
                    hypot($0.center.x - middle.x, $0.center.y - middle.y) < 24 * meter
                }) else { continue }
                settle(.mill, on: site)
                return
            }
        }
    }

    // MARK: - Important places

    mutating func placeImportant() {
        let plots = plots()
        var centers = spots.map { MapSettlementGeometry.centroid($0.outline) }
        var kinds = wantedKinds.filter { $0 != .mill }
        // What a harbor has besides.
        if !result.sea.isEmpty, settings.period != .future {
            kinds += isCity ? [.fishMarket, .shipyard] : [.fishMarket]
        }
        for kind in kinds where !isAbandoned {
            let preferred = plots.map { score($0, for: kind) + random.double(0...0.25) }
            let order = plots.indices.sorted { preferred[$0] < preferred[$1] }
            guard let found = lot(for: kind, among: plots.map { $0.isBehind ? nil : $0.box }, order: order, apartFrom: centers) else {
                continue
            }
            settle(kind, on: found)
            centers.append(found.center)
        }
    }

    /// Where an important place goes: beside a street when its lot fits there, otherwise on open ground, and smaller when
    /// even that is too narrow.
    private mutating func lot(
        for kind: MapSettlementPlaceKind, among fronts: [MapSettlementBox?], order: [Int], apartFrom centers: [CGPoint]
    ) -> MapSettlementBox? {
        // Important places keep apart, so that their numbers do not crowd; when that fails they may stand close.
        let distances = [(isCity ? 50.0 : 25.0) * meter, 0]
        func isApart(_ point: CGPoint, by distance: Double) -> Bool {
            centers.allSatisfy { hypot($0.x - point.x, $0.y - point.y) > distance }
        }
        let size = kind.lot
        for scale in [1.0, 0.8, 0.62] {
            let width = size.width * scale * meter
            let depth = size.depth * scale * meter
            for apart in distances {
                for spot in order {
                    guard let plot = fronts[spot] else { continue }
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
                let box = MapSettlementBox(center: point, width: width, depth: depth, angle: angleFacingCenter(point))
                let distance = reach(point)
                let score = kind.site == .center ? distance : abs(distance - 0.85)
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
            return abs(plot.reach - 0.78)
        case .water:
            let points = result.river.isEmpty ? result.quay : result.river
            guard !points.isEmpty else { return plot.reach }
            let distance = points.reduce(Double.infinity) { min($0, hypot($1.x - plot.box.center.x, $1.y - plot.box.center.y)) }
            return distance / min(radiusX, radiusY)
        }
    }

    // MARK: - Houses

    private mutating func plots() -> [Plot] {
        var plots: [Plot] = []
        for (number, street) in result.streets.enumerated() where !slumStreets.contains(number) {
            for side in [-1.0, 1.0] {
                var since = 0.0
                var next = random.double(1...6) * meter
                for (at, (from, to)) in zip(street.points, street.points.dropFirst()).enumerated() {
                    let length = hypot(to.x - from.x, to.y - from.y)
                    guard length > 0 else { continue }
                    let angle = atan2(to.y - from.y, to.x - from.x)
                    while next <= since + length {
                        let share = (next - since) / length
                        let house = MapSettlementHouse.pick(kind: settings.kind, period: settings.period, random: &random)
                        let grown = house.lotFactor
                        let width = random.double(isCity ? 7.5...11.5 : 7...11) * meter * (isOld ? 1 : 1.15) * grown.width
                        let depth = random.double(isCity ? 6.5...10 : 6...9) * meter * (isOld ? 1 : 1.1) * grown.depth
                        // Old houses stand right at the lane, one a step forward, the next a step back.
                        let setback = (isOld ? random.double(isCity ? 0.3...1.8 : 1...5) : (isCity ? 1.5 : 3)) * meter
                        let lean = isOld ? random.double(-0.11...0.11) : random.double(-0.03...0.03)
                        // The far side of the lot lies away from the street on either side of it.
                        let facing = side > 0 ? angle : angle + .pi
                        let point = CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share)
                        for row in 0..<(isCity || isOld ? 2 : 1) {
                            let away = street.width(at: at) / 2 + setback + depth / 2 + Double(row) * (depth + 2 * meter)
                            let middle = CGPoint(x: point.x - sin(angle) * away * side, y: point.y + cos(angle) * away * side)
                            plots.append(Plot(
                                box: MapSettlementBox(center: middle, width: width, depth: depth, angle: facing + lean),
                                house: house, reach: reach(middle), isBehind: row > 0
                            ))
                        }
                        let gap = isOld ? random.double(isCity ? 0.2...1.6 : 1.5...6) : random.double(isCity ? 0.6...2.5 : 2...7)
                        next += width + gap * meter
                    }
                    since += length
                }
            }
        }
        return plots
    }

    mutating func buildHouses() {
        let plots = plots()
        let behind = isCity ? 0.08 : 0.35
        let preferred = plots.map { $0.reach + random.double(0...0.22) + ($0.isBehind ? behind : 0) }
        // Where the planned house does not fit, a plain small one may.
        let plain: MapSettlementHouse = switch settings.period {
        case .fantasy: isCity ? .house : .cottage
        case .modern: .bungalow
        case .future: .pod
        }
        for spot in plots.indices.sorted(by: { preferred[$0] < preferred[$1] }) where result.buildings.count < settings.buildingCount {
            if isAbandoned { return }
            let planned = plots[spot]
            var small = planned.box
            small.width *= 0.82 / planned.house.lotFactor.width
            small.depth *= 0.82 / planned.house.lotFactor.depth
            guard let (box, house) = [(planned.box, planned.house), (small, plain)].first(where: { isFree($0.0) }) else { continue }
            build(house, on: box)
        }
        fillGaps(with: plain)
    }

    private mutating func build(_ house: MapSettlementHouse, on box: MapSettlementBox) {
        index.insert(box)
        var lot = lot(box)
        house.build(on: &lot, random: &random)
        result.buildings.append(MapSettlement.Building(box: box, parts: lot.parts, placeNumber: nil))
    }

    /// What the street fronts left over: small houses and sheds in the yards behind them, turned as the nearest street runs.
    private mutating func fillGaps(with plain: MapSettlementHouse) {
        for _ in 0..<(settings.buildingCount * 12) where result.buildings.count < settings.buildingCount {
            if isAbandoned { return }
            let angle = random.double(0...(2 * .pi))
            let share = random.double(0...1).squareRoot() * edge(angle)
            let point = CGPoint(x: center.x + cos(angle) * radiusX * share, y: center.y + sin(angle) * radiusY * share)
            guard let near = roads.nearest(to: point, within: 30 * meter) else { continue }
            let along = atan2(near.segment.end.y - near.segment.start.y, near.segment.end.x - near.segment.start.x)
            let toStreet = CGVector(dx: near.point.x - point.x, dy: near.point.y - point.y)
            // The front of the house toward the street.
            let facing = -sin(along) * toStreet.dx + cos(along) * toStreet.dy < 0 ? along : along + .pi
            let spot = box(
                at: point, width: random.double(5...8), depth: random.double(4.5...6.5),
                angle: facing + random.double(-0.15...0.15)
            )
            guard isFree(spot, gap: 0.5 * meter) else { continue }
            build(plain, on: spot)
        }
    }

    // MARK: - Slum

    /// The crowded quarter: a den of thieves among small crooked shacks, packed as close as they will go.
    mutating func buildSlum() {
        guard !slum.isEmpty else { return }
        let xs = slum.map(\.x)
        let ys = slum.map(\.y)
        guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max() else { return }
        func spot(width: Double, depth: Double) -> MapSettlementBox? {
            let point = CGPoint(x: random.double(left...right), y: random.double(top...bottom))
            guard MapSettlementGeometry.contains(slum, point) else { return nil }
            var angle = random.double(0...(2 * .pi))
            if let near = roads.nearest(to: point, within: 20 * meter) {
                angle = atan2(near.segment.end.y - near.segment.start.y, near.segment.end.x - near.segment.start.x)
                if random.chance(0.5) { angle += .pi / 2 }
            }
            return box(at: point, width: width, depth: depth, angle: angle + random.double(-0.3...0.3))
        }
        for _ in 0..<600 {
            let size = MapSettlementPlaceKind.thievesDen.lot
            guard let found = spot(width: size.width, depth: size.depth), isFree(found, inSlum: true) else { continue }
            settle(.thievesDen, on: found)
            break
        }
        let wanted = switch settings.size {
        case .small: 70
        case .medium: 120
        case .large: 180
        case .huge: 250
        }
        let mix = MapSettlementHouse.slumMix(period: settings.period)
        var count = 0
        for _ in 0..<(wanted * 40) where count < wanted {
            let house = mix[random.weightedIndex(mix.map(\.1)) ?? 0].0
            guard let found = spot(width: random.double(3.4...6.2), depth: random.double(2.8...4.6)),
                  isFree(found, inSlum: true, gap: 0.15 * meter) else { continue }
            build(house, on: found)
            count += 1
        }
    }
}
