// @copyright André Trettin

import CoreGraphics
import Foundation

// The water: a river that meanders and changes its width, or a coast with its harbor, breakwater and lighthouse; bridges,
// jetties, piers, cranes and boats.
extension MapSettlementBuilder {
    mutating func layWater() {
        switch settings.water {
        case .none: break
        case .river: layRiver()
        case .coast: layCoast()
        }
    }

    private mutating func layRiver() {
        let canvas = result.canvas
        let angle = random.double(0...(.pi))
        let along = CGVector(dx: cos(angle), dy: sin(angle))
        let across = CGVector(dx: -along.dy, dy: along.dx)
        let side = random.chance(0.5) ? 1.0 : -1.0
        let swing = (isCity ? random.double(34...55) : random.double(13...22)) * meter
        let wave = (isCity ? random.double(270...370) : random.double(135...190)) * meter
        let width = (isCity ? 22 : 8) * meter
        let phases = (0..<5).map { _ in random.double(0...(2 * .pi)) }
        let length = hypot(canvas.width, canvas.height) * 1.15
        let count = Int(length / (3.5 * meter))
        var offset = side * min(radiusX, radiusY) * random.double(0.3...0.45)
        /// Far enough from the middle that its bends leave the market square dry.
        let clearance = squareRadius * 1.35 + 8 * meter
        var points: [CGPoint] = []
        var widths: [Double] = []
        for _ in 0..<80 {
            points = []
            widths = []
            for step in 0...count {
                let s = (Double(step) / Double(count) - 0.5) * length
                let turn = 2 * .pi * s / wave
                let bend = swing * (sin(turn + phases[0]) + 0.3 * sin(turn * 2.13 + phases[1]) + 0.045 * sin(turn * 4.6 + phases[2]))
                points.append(CGPoint(
                    x: center.x + along.dx * s + across.dx * (offset + bend),
                    y: center.y + along.dy * s + across.dy * (offset + bend)
                ))
                widths.append(width * (1 + 0.24 * sin(turn * 1.66 + phases[3]) + 0.1 * sin(turn * 3.4 + phases[4])))
            }
            if zip(points, widths).allSatisfy({ hypot($0.x - center.x, $0.y - center.y) - $1 / 2 > clearance }) { break }
            offset += side * 4 * meter
        }
        result.river = points
        result.riverWidths = widths
        result.riverWidth = width
        for (at, (start, end)) in zip(points, points.dropFirst()).enumerated() {
            water.insert(MapSettlementSegmentIndex.Segment(start: start, end: end, halfWidth: (widths[at] + widths[at + 1]) / 4, line: 0))
        }
    }

    /// The length of the side the sea lies on, and of the side that runs into it.
    var seaLength: Double { seaSide % 2 == 0 ? result.canvas.width : result.canvas.height }
    private var seaExtent: Double { seaSide % 2 == 0 ? result.canvas.height : result.canvas.width }

    /// A point `along` the side the sea lies on and `depth` from it.
    func seaPoint(along: Double, depth: Double) -> CGPoint {
        let canvas = result.canvas
        return switch seaSide {
        case 0: CGPoint(x: along, y: depth)
        case 1: CGPoint(x: canvas.width - depth, y: along)
        case 2: CGPoint(x: along, y: canvas.height - depth)
        default: CGPoint(x: depth, y: along)
        }
    }

    /// How far the shore lies from the side of the sea, `along` it.
    func shoreDepth(at along: Double) -> Double {
        guard shoreDepths.count > 1 else { return 0 }
        let spot = min(max(along / seaLength, 0), 1) * Double(shoreDepths.count - 1)
        let left = min(Int(spot), shoreDepths.count - 2)
        return shoreDepths[left] + (shoreDepths[left + 1] - shoreDepths[left]) * (spot - Double(left))
    }

    private mutating func layCoast() {
        seaSide = random.int(0...3)
        let extent = seaExtent
        let length = seaLength
        let phases = (0..<3).map { _ in random.double(0...(2 * .pi)) }
        let count = 96
        shoreDepths = (0...count).map { step in
            let t = Double(step) / Double(count)
            let wild = 0.24 + 0.034 * sin(t * 9 + phases[0]) + 0.019 * sin(t * 23 + phases[1]) + 0.008 * sin(t * 57 + phases[2])
            // The harbor in the middle is walled up and runs straighter.
            let walled = min(max((0.23 - abs(t - 0.5)) / 0.07, 0), 1)
            return extent * (wild * (1 - walled) + 0.24 * walled)
        }
        let shore = shoreDepths.indices.map { seaPoint(along: Double($0) / Double(count) * length, depth: shoreDepths[$0]) }
        result.sea = [seaPoint(along: 0, depth: 0)] + shore + [seaPoint(along: length, depth: 0)]
        result.quay = shore.indices.filter { abs(Double($0) / Double(count) - 0.5) <= 0.19 }.map { shore[$0] }
        for (start, end) in zip(shore, shore.dropFirst()) {
            water.insert(MapSettlementSegmentIndex.Segment(start: start, end: end, halfWidth: 0, line: 0))
        }
    }

    /// The road behind the quay and, with `fromCenter`, the road that leads there from the middle.
    mutating func layHarborRoad(fromCenter: Bool = true) -> [Int] {
        guard !result.sea.isEmpty else { return [] }
        let behind = (isCity ? 11 : 8) * meter
        let points = stride(from: 0.29, through: 0.71, by: 0.035).map { t in
            seaPoint(along: t * seaLength, depth: shoreDepth(at: t * seaLength) + behind)
        }
        var streets: [Int] = []
        if let number = addStreet(points, width: laneWidth * 1.3, isMain: false) { streets.append(number) }
        guard fromCenter else { return streets }
        let goal = seaPoint(along: seaLength * 0.5, depth: shoreDepth(at: seaLength * 0.5) + behind)
        let angle = atan2(goal.y - center.y, goal.x - center.x)
        let length = hypot(goal.x - center.x, goal.y - center.y) - 6 * meter
        let way = walk(from: center, angle: angle, length: length, bend: isOld ? 0.12 : 0.04, pull: 0.3) { $0.carriesRoad($1) }
        if let number = addStreet(way + [goal], width: mainWidth, isMain: true) { streets.append(number) }
        return streets
    }

    /// Where a road crosses the river it gets a bridge.
    mutating func layBridges() {
        guard !result.river.isEmpty else { return }
        for street in result.streets {
            for (from, to) in zip(street.points, street.points.dropFirst()) {
                for (at, (left, right)) in zip(result.river, result.river.dropFirst()).enumerated() {
                    guard let share = MapSettlementGeometry.crossing(from, to, left, right) else { continue }
                    let point = CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share)
                    guard !result.bridges.contains(where: { hypot($0.center.x - point.x, $0.center.y - point.y) < 16 * meter }) else { continue }
                    let angle = atan2(to.y - from.y, to.x - from.x)
                    let flow = atan2(right.y - left.y, right.x - left.x)
                    let span = result.riverWidths[at] / max(abs(sin(angle - flow)), 0.55) + 6 * meter
                    let bridge = MapSettlementBox(center: point, width: span, depth: street.width + 1.6 * meter, angle: angle)
                    result.bridges.append(bridge)
                    index.insert(bridge)
                }
            }
        }
    }

    // MARK: - Waterfront

    mutating func layWaterfront() {
        if !result.river.isEmpty { layJetties() }
        guard !result.sea.isEmpty else { return }
        layBreakwater()
        layPiers()
        layQuayside()
    }

    /// A stone breakwater with the lighthouse on a rock at its end.
    private mutating func layBreakwater() {
        let isLeft = random.chance(0.5)
        let start = seaLength * (isLeft ? 0.25 : 0.75)
        let toward = isLeft ? 1.0 : -1.0
        let depth = shoreDepth(at: start)
        let out = min((isCity ? 62 : 34) * meter, depth - 9 * meter)
        guard out > 14 * meter else { return }
        let first = seaPoint(along: start, depth: depth + 2 * meter)
        let turn = seaPoint(along: start - toward * out * 0.12, depth: depth - out * 0.85)
        let end = seaPoint(along: start + toward * out * 0.55, depth: depth - out)
        result.mole = (0...12).map { step in
            let t = Double(step) / 12
            let a = (1 - t) * (1 - t)
            let b = 2 * (1 - t) * t
            return CGPoint(x: first.x * a + turn.x * b + end.x * t * t, y: first.y * a + turn.y * b + end.y * t * t)
        }
        let breadth = (isCity ? 6 : 4) * meter
        for (from, to) in zip(result.mole, result.mole.dropFirst()) {
            let stone = MapSettlementBox(
                center: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2),
                width: hypot(to.x - from.x, to.y - from.y) + meter, depth: breadth, angle: atan2(to.y - from.y, to.x - from.x)
            )
            result.shoreworks.append(MapSettlementPart(box: stone, height: 1.2, wall: .rock, top: .paving))
        }
        // A city's tower is larger, so that it shows around its number.
        let size = MapSettlementPlaceKind.lighthouse.lot.width * (isCity ? 1.45 : 1)
        let site = box(at: end, width: size, depth: size, angle: angleFacingCenter(end))
        result.shoreworks.append(MapSettlementPart(
            box: box(at: end, width: size + 3, depth: size + 3, angle: 0), height: 1.3, isRound: true, wall: .rock, top: .rock
        ))
        settle(.lighthouse, on: site)
    }

    private mutating func layPiers() {
        let count = isCity ? (settings.size == .small ? 5 : 7) : 3
        let breadth = (isCity ? 3.4 : 2.4) * meter
        var moored = MapSettlementIndex(cell: 30 * meter)
        for pier in 0..<count {
            let s = seaLength * (0.33 + 0.34 * (Double(pier) + 0.5) / Double(count) + random.double(-0.008...0.008))
            let depth = shoreDepth(at: s)
            let out = min(random.double(isCity ? 20...36 : 13...21) * meter, depth - 8 * meter)
            guard out > 8 * meter else { continue }
            let start = seaPoint(along: s, depth: depth + meter)
            let end = seaPoint(along: s + random.double(-3...3) * meter, depth: depth - out)
            let jetty = MapSettlementBox(
                center: CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2),
                width: hypot(end.x - start.x, end.y - start.y), depth: breadth, angle: atan2(end.y - start.y, end.x - start.x)
            )
            result.piers.append(jetty)
            moored.insert(jetty)
            if random.chance(0.4) {
                let head = MapSettlementBox(center: end, width: breadth, depth: breadth * 3, angle: jetty.angle)
                result.piers.append(head)
                moored.insert(head)
            }
            for side in [-1.0, 1.0] where random.chance(0.6) {
                let size = random.double(isCity ? 7...12 : 5.5...8) * meter
                let at = random.double(-0.1...0.32) * jetty.width
                let away = side * (breadth / 2 + size * 0.17 + 0.7 * meter)
                let spot = CGPoint(
                    x: jetty.center.x + jetty.along.dx * at + jetty.across.dx * away,
                    y: jetty.center.y + jetty.along.dy * at + jetty.across.dy * away
                )
                let boat = MapSettlementBox(
                    center: spot, width: size, depth: size * 0.34, angle: jetty.angle + (random.chance(0.5) ? .pi : 0)
                )
                guard !moored.overlaps(boat), boat.corners.allSatisfy({ MapSettlementGeometry.contains(result.sea, $0) }) else { continue }
                moored.insert(boat)
                addBoat(boat, isShip: false)
            }
        }
        // Ships that lie farther out.
        let ships = isCity ? random.int(2...3) : 1
        var placed = 0
        for _ in 0..<60 where placed < ships {
            let size = (isCity ? random.double(18...27) : random.double(11...15)) * meter
            let s = seaLength * random.double(0.12...0.88)
            let room = shoreDepth(at: s) - size * 0.6
            guard room > size * 0.4 else { continue }
            let ship = MapSettlementBox(
                center: seaPoint(along: s, depth: random.double((size * 0.3)...room)), width: size, depth: size * 0.3,
                angle: random.double(0...(2 * .pi))
            )
            guard !moored.overlaps(ship.grown(by: 3 * meter)),
                  ship.corners.allSatisfy({ MapSettlementGeometry.contains(result.sea, $0) && isOnCanvas($0, margin: 2 * meter) }),
                  !result.props.contains(where: { $0.box.overlaps(ship.grown(by: 3 * meter)) }),
                  !result.buildings.contains(where: { $0.box.overlaps(ship.grown(by: 3 * meter)) }) else { continue }
            moored.insert(ship)
            addBoat(ship, isShip: true)
            placed += 1
        }
    }

    /// A boat, or a ship with its masts and sails or its deck house.
    private mutating func addBoat(_ boat: MapSettlementBox, isShip: Bool) {
        let hull: MapSettlementMaterial = settings.period == .future ? .hull : (isOld ? .darkWood : (random.chance(0.5) ? .white : .red))
        let deck: MapSettlementMaterial = settings.period == .future ? .deck : (isOld ? .lightWood : .planks)
        result.props.append(MapSettlementPart(box: boat, height: isShip ? 2.2 : 0.9, wall: hull, top: deck, shape: .boat))
        var rig = lot(boat)
        let length = boat.width / meter
        let breadth = boat.depth / meter
        if isOld {
            if isShip {
                for x in [-0.2, 0.18] {
                    rig.add(length * x, 0, 0.45, 0.45, height: length * 0.62, base: 2.2, isRound: true, wall: .darkWood, top: .darkWood)
                    rig.add(length * x, 0, 0.3, breadth * 1.5, height: length * 0.3, base: 4.4, wall: .cloth, top: .cloth)
                }
            } else if random.chance(0.45) {
                rig.add(0, 0, 0.25, 0.25, height: length * 0.6, base: 0.9, wall: .darkWood, top: .darkWood)
                rig.add(0, 0, 0.18, breadth * 1.1, height: length * 0.34, base: 2.2, wall: .cloth, top: .cloth)
            }
        } else if isShip {
            rig.add(-length * 0.18, 0, length * 0.3, breadth * 0.6, height: 2.6, base: 2.2, floors: 1, wall: .white, top: .felt)
            rig.add(-length * 0.18, 0, 1.2, 1.2, height: 2, base: 4.8, isRound: true, wall: .red, top: .dark)
        } else {
            rig.add(-length * 0.1, 0, length * 0.3, breadth * 0.55, height: 0.9, base: 0.9, wall: .white, top: .felt)
        }
        result.props += rig.parts
    }

    /// Cranes, crates and barrels between the water and the harbor road.
    private mutating func layQuayside() {
        let toSea = atan2(seaPoint(along: 0, depth: 0).y - seaPoint(along: 0, depth: 1).y, seaPoint(along: 0, depth: 0).x - seaPoint(along: 0, depth: 1).x)
        let cranes = isCity ? [0.37, 0.52, 0.64] : [0.6]
        for t in cranes {
            let s = seaLength * t
            let point = seaPoint(along: s, depth: shoreDepth(at: s) + 2.4 * meter)
            let base = box(at: point, width: 2.4, depth: 2.4, angle: toSea)
            guard !index.overlaps(base) else { continue }
            index.insert(base)
            var crane = lot(base)
            crane.crane(at: 0, 0, reach: 6, material: settings.period == .future ? .deck : (isOld ? .darkWood : .yellow))
            result.props += crane.parts
        }
        let goods = isCity ? 34 : 12
        for _ in 0..<goods {
            let s = seaLength * random.double(0.32...0.68)
            let point = seaPoint(along: s, depth: shoreDepth(at: s) + random.double(1.4...4.4) * meter)
            let size = random.double(0.9...1.5)
            let spot = box(at: point, width: size, depth: size, angle: random.double(0...1.5))
            guard !index.overlaps(spot), !roads.crosses(spot) else { continue }
            index.insert(spot)
            let isBarrel = random.chance(0.4)
            result.props.append(MapSettlementPart(
                box: spot, height: isBarrel ? 1.2 : random.double(0.8...1.3), isRound: isBarrel,
                wall: isBarrel ? .darkWood : .planks, top: isBarrel ? .planks : .lightWood
            ))
        }
    }

    /// Small landing stages on the river, each with a rowing boat.
    private mutating func layJetties() {
        let wanted = isCity ? 5 : 2
        var placed = 0
        for _ in 0..<200 where placed < wanted {
            let at = random.int(1...(result.river.count - 2))
            let point = result.river[at]
            guard isOnCanvas(point, margin: 20 * meter), reach(point) < 1.25,
                  !result.bridges.contains(where: { hypot($0.center.x - point.x, $0.center.y - point.y) < 30 * meter }) else { continue }
            let next = result.river[at + 1]
            let flow = atan2(next.y - point.y, next.x - point.x)
            let side = random.chance(0.5) ? 1.0 : -1.0
            let half = result.riverWidths[at] / 2
            let normal = CGVector(dx: -sin(flow) * side, dy: cos(flow) * side)
            let reachOut = min(half * 0.7, 6 * meter)
            let middle = CGPoint(
                x: point.x + normal.dx * (half + 1.2 * meter - reachOut / 2), y: point.y + normal.dy * (half + 1.2 * meter - reachOut / 2)
            )
            let stage = MapSettlementBox(center: middle, width: reachOut + 2.4 * meter, depth: 1.8 * meter, angle: flow + .pi / 2)
            let size = min(half, 5.5 * meter)
            let boat = MapSettlementBox(
                center: CGPoint(
                    x: point.x + normal.dx * (half - size * 0.3) + cos(flow) * size * 0.75,
                    y: point.y + normal.dy * (half - size * 0.3) + sin(flow) * size * 0.75
                ),
                width: size, depth: size * 0.36, angle: flow + random.double(-0.15...0.15)
            )
            guard !index.overlaps(stage), !roads.crosses(stage) else { continue }
            index.insert(stage)
            result.piers.append(stage)
            result.props.append(MapSettlementPart(box: boat, height: 0.6, wall: .darkWood, top: .lightWood, shape: .boat))
            placed += 1
        }
    }
}
