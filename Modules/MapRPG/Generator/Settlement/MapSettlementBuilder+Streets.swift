// @copyright André Trettin

import CoreGraphics
import Foundation

// The streets: winding roads, lanes and alleys that bend and run into each other, rings bent out of shape, and for later
// times clean rings and a planned grid.
extension MapSettlementBuilder {
    var mainWidth: Double { (isCity ? (isOld ? 7 : 9) : (isOld ? 4.4 : 5)) * meter }
    var laneWidth: Double { (isCity ? (isOld ? 3.6 : 5) : (isOld ? 2.6 : 3)) * meter }
    var alleyWidth: Double { (isCity ? 2.2 : 1.8) * meter }

    /// How far a road turns from one step to the next, at most about.
    private var roadBend: Double { isOld ? 0.15 : 0.06 }
    private var laneBend: Double { isOld ? 0.27 : 0.09 }

    mutating func layStreets() {
        switch settings.streetLayout {
        case .grown: layGrownStreets()
        case .tangled: layTangledStreets()
        case .highStreet: layHighStreet()
        case .rings: isOld ? layBentRings() : layCleanRings()
        case .grid: layGrid()
        }
        laySlumAlleys()
    }

    // MARK: - Adding and walking

    /// Puts a street on the map and returns its index.
    @discardableResult
    mutating func addStreet(_ line: [CGPoint], width: Double, isMain: Bool) -> Int? {
        guard line.count > 1 else { return nil }
        var points = MapSettlementGeometry.smoothed(line)
        // Cutting a corner by the shore must not carry a road into the sea.
        if !result.sea.isEmpty, points.contains(where: { MapSettlementGeometry.contains(result.sea, $0) }) { points = line }
        var widths: [Double] = []
        if isOld {
            let phase = random.double(0...(2 * .pi))
            widths = points.indices.map { width * (1 + 0.2 * sin(Double($0) * 0.45 + phase) + random.double(-0.07...0.07)) }
        }
        let street = MapSettlement.Street(points: points, width: width, isMain: isMain, widths: widths)
        let number = result.streets.count
        for (at, (start, end)) in zip(points, points.dropFirst()).enumerated() {
            roads.insert(MapSettlementSegmentIndex.Segment(start: start, end: end, halfWidth: street.width(at: at) / 2, line: number))
        }
        result.streets.append(street)
        return number
    }

    /// Whether a main road goes on at a point: to the edge of the map, over a river but not into the sea.
    func carriesRoad(_ point: CGPoint) -> Bool {
        isOnCanvas(point) && (result.sea.isEmpty || !MapSettlementGeometry.contains(result.sea, point))
    }

    /// The point on the other bank of the river, seen from `point`.
    private func farBank(from point: CGPoint, width: Double) -> CGPoint? {
        let river = result.river
        guard river.count > 1, let nearest = river.indices.dropLast().min(by: { a, b in
            hypot(river[a].x - point.x, river[a].y - point.y) < hypot(river[b].x - point.x, river[b].y - point.y)
        }) else { return nil }
        let at = river[nearest]
        let next = river[nearest + 1]
        let length = max(hypot(next.x - at.x, next.y - at.y), 0.001)
        let normal = CGVector(dx: -(next.y - at.y) / length, dy: (next.x - at.x) / length)
        let side = (point.x - at.x) * normal.dx + (point.y - at.y) * normal.dy > 0 ? 1.0 : -1.0
        let away = result.riverWidths[nearest] / 2 + width / 2 + 5 * meter
        let far = CGPoint(x: at.x - normal.dx * side * away, y: at.y - normal.dy * side * away)
        // It may lie off the map: then the road leaves over the bridge.
        return result.sea.isEmpty || !MapSettlementGeometry.contains(result.sea, far) ? far : nil
    }

    /// The direction from the middle to the nearest bend of the river, where the first road leads so that there is a
    /// bridge; any direction without a river.
    private mutating func firstRoadAngle() -> Double {
        let nearest = result.river.min { a, b in
            hypot(a.x - center.x, a.y - center.y) < hypot(b.x - center.x, b.y - center.y)
        }
        guard let nearest else { return random.double(0...(2 * .pi)) }
        return atan2(nearest.y - center.y, nearest.x - center.x)
    }

    /// A winding line from `start` in the direction `angle`, until `keepsGoing` says no or it is `length` long. The curve of
    /// one step carries into the next, so that it bends instead of trembling.
    /// - Parameters:
    ///   - pull: how strongly it turns back toward `angle`.
    ///   - join: within this distance of another street it runs into it and ends; 0 never joins.
    ///   - width: of a road that crosses the river on a bridge; `nil` never crosses.
    ///   - keepsGoing: asked with this builder, which is being changed while it walks.
    mutating func walk(
        from start: CGPoint, angle: Double, length: Double, bend: Double, pull: Double, join: Double = 0, crossing width: Double? = nil,
        keepsGoing: (MapSettlementBuilder, CGPoint) -> Bool
    ) -> [CGPoint] {
        let step = (isCity ? 10 : 8) * meter
        var draw = random
        var points = [start]
        var heading = angle
        var curve = draw.double(-bend...bend)
        var travelled = 0.0
        var crossings = 0
        var tries = 0
        while travelled < length, tries < 600, let last = points.last {
            tries += 1
            curve = min(max(curve * 0.62 + draw.double(-bend...bend) * 0.8, -bend * 1.6), bend * 1.6)
            heading += curve
            heading += atan2(sin(angle - heading), cos(angle - heading)) * pull
            let next = CGPoint(x: last.x + cos(heading) * step, y: last.y + sin(heading) * step)
            if let width, !result.river.isEmpty, water.covers(next, margin: width / 2 + meter) {
                // Straight over to the other side; a road that keeps meeting the river ends on its bank.
                guard crossings < 3, let far = farBank(from: last, width: width) else { break }
                crossings += 1
                points.append(far)
                travelled += hypot(far.x - last.x, far.y - last.y)
                heading = angle
                continue
            }
            let goes = keepsGoing(self, next)
            // The last point may lie outside, so that a road leaves the map, but never in the water.
            if !goes, isWet(next) { break }
            if join > 0, travelled > join * 1.3, let hit = roads.nearest(to: next, within: join) {
                points.append(hit.point)
                break
            }
            points.append(next)
            travelled += step
            if !goes { break }
        }
        random = draw
        return points
    }

    /// Lanes leaving the streets at more or less right angles, as far as `keeps` lets them.
    /// - Parameters:
    ///   - length: how long a lane may get, in meters.
    ///   - join: how near another street a lane runs into it, in meters.
    @discardableResult
    mutating func branch(
        off lines: [Int], every: Double, length: ClosedRange<Double>, width: Double, bend: Double, join: Double,
        keeps: ((CGPoint) -> Bool)? = nil
    ) -> [Int] {
        var added: [Int] = []
        let spacing = every * meter
        let joining = join * meter
        for line in lines {
            let street = result.streets[line]
            var since = spacing * random.double(0.4...0.9)
            for (from, to) in zip(street.points, street.points.dropFirst()) {
                since += hypot(to.x - from.x, to.y - from.y)
                guard since >= spacing, !isWet(to, margin: 4 * meter),
                      keeps?(to) ?? (isBuilt(to, share: 0.95) && !isSetApart(to)) else { continue }
                since = spacing * random.double(-0.25...0.25)
                let heading = atan2(to.y - from.y, to.x - from.x)
                let first = random.chance(0.5) ? 1.0 : -1.0
                for side in random.chance(0.35) ? [first, -first] : [first] {
                    let angle = heading + side * (.pi / 2 + random.double(-0.6...0.6))
                    let ahead = CGPoint(x: to.x + cos(angle) * joining * 1.4, y: to.y + sin(angle) * joining * 1.4)
                    // Where a lane already runs, there is no second one beside it.
                    guard roads.nearest(to: ahead, within: joining * 0.75, ignoring: line) == nil else { continue }
                    let reach = random.double(length) * meter
                    let ground = keeps
                    let points = walk(from: to, angle: angle, length: reach, bend: bend, pull: 0.07, join: joining) { builder, point in
                        if builder.isWet(point, margin: 3 * builder.meter) { return false }
                        return ground?(point) ?? (builder.isBuilt(point, share: 1.02) && !builder.isSetApart(point))
                    }
                    if points.count > 2, let number = addStreet(points, width: width, isMain: false) { added.append(number) }
                }
            }
        }
        return added
    }

    /// The main roads from the middle to the edges of the map.
    private mutating func layMainRoads(count: Int, bend: Double, pull: Double) -> [Int] {
        var mains: [Int] = []
        let start = firstRoadAngle()
        for road in 0..<count {
            let angle = start + Double(road) * 2 * .pi / Double(count) + (road == 0 ? 0 : random.double(-0.3...0.3))
            let length = hypot(result.canvas.width, result.canvas.height)
            let points = walk(from: center, angle: angle, length: length, bend: bend, pull: pull, crossing: mainWidth) { $0.carriesRoad($1) }
            if let number = addStreet(points, width: mainWidth, isMain: true) { mains.append(number) }
        }
        return mains
    }

    /// The harbor road, then the parks and the crowded quarter, which the lanes go around.
    private mutating func layBeforeLanes() -> [Int] {
        let harbor = layHarborRoad()
        chooseQuarters()
        return harbor
    }

    // MARK: - Layouts

    private mutating func layGrownStreets() {
        let count = isCity ? (settings.size == .huge ? 6 : 5) : 3
        let mains = layMainRoads(count: count, bend: roadBend, pull: 0.13)
        let harbor = layBeforeLanes()
        let lanes = branch(off: mains + harbor, every: 30, length: 45...130, width: laneWidth, bend: laneBend, join: 12)
        guard isCity else { return }
        let second = branch(off: lanes, every: 34, length: 30...80, width: laneWidth, bend: laneBend, join: 11)
        if isOld { branch(off: lanes + second, every: 44, length: 20...45, width: alleyWidth, bend: 0.36, join: 9) }
    }

    /// A web of narrow crooked alleys.
    private mutating func layTangledStreets() {
        let bend = isOld ? 0.38 : 0.2
        let mains = layMainRoads(count: isCity ? 4 : 3, bend: roadBend * 1.7, pull: 0.09)
        let harbor = layBeforeLanes()
        let lanes = branch(off: mains + harbor, every: 24, length: 35...110, width: laneWidth * 0.85, bend: bend, join: 10)
        let second = branch(off: lanes, every: 24, length: 25...70, width: alleyWidth, bend: bend * 1.1, join: 9)
        if isCity { branch(off: second, every: 27, length: 18...40, width: alleyWidth, bend: bend * 1.2, join: 8) }
    }

    /// One long road through the whole place, with short lanes off it.
    private mutating func layHighStreet() {
        // Along the longer side of the map, so that the road is long; across a river, so that it has its bridge.
        let angle = result.river.isEmpty ? random.double(-0.45...0.45) : firstRoadAngle()
        let width = mainWidth * 1.15
        let length = hypot(result.canvas.width, result.canvas.height)
        var halves: [[CGPoint]] = []
        var mains: [Int] = []
        for heading in [angle, angle + .pi] {
            let points = walk(
                from: center, angle: heading, length: length, bend: roadBend * 0.8, pull: 0.15, crossing: width
            ) { $0.carriesRoad($1) }
            halves.append(points)
            if let number = addStreet(points, width: width, isMain: true) { mains.append(number) }
        }
        let harbor = layBeforeLanes()
        var back: [Int] = []
        if isCity {
            // A back lane beside the road, on each side of it.
            let road = halves[1].reversed() + halves[0].dropFirst()
            for side in [-1.0, 1.0] {
                var run: [CGPoint] = []
                let phase = random.double(0...(2 * .pi))
                func close() {
                    if run.count > 3, let number = addStreet(run, width: laneWidth, isMain: false) { back.append(number) }
                    run = []
                }
                for (at, (from, to)) in zip(road, road.dropFirst()).enumerated() {
                    let size = max(hypot(to.x - from.x, to.y - from.y), 0.001)
                    let away = (52 + 10 * sin(Double(at) * 0.35 + phase)) * meter * side
                    let point = CGPoint(x: from.x - (to.y - from.y) / size * away, y: from.y + (to.x - from.x) / size * away)
                    if isBuilt(point), !isWet(point, margin: 3 * meter), !isSetApart(point) { run.append(point) } else { close() }
                }
                close()
            }
        }
        let lanes = branch(off: mains + harbor, every: isCity ? 30 : 28, length: isCity ? 50...140 : 25...60, width: laneWidth, bend: laneBend, join: 12)
        if isCity { branch(off: lanes + back, every: 34, length: 25...70, width: isOld ? alleyWidth : laneWidth, bend: laneBend, join: 10) }
    }

    /// Ring streets that swell, shrink and break off, with winding roads across them.
    private mutating func layBentRings() {
        let spokes = isCity ? 7 : 4
        let start = firstRoadAngle()
        let length = hypot(result.canvas.width, result.canvas.height)
        var roadsOut: [Int] = []
        for spoke in 0..<spokes {
            let angle = start + Double(spoke) * 2 * .pi / Double(spokes) + (spoke == 0 ? 0 : random.double(-0.25...0.25))
            let isMain = spoke.isMultiple(of: 2)
            let points = walk(
                from: center, angle: angle, length: length, bend: roadBend * 1.2, pull: 0.14, crossing: isMain ? mainWidth : nil
            ) { builder, point in
                isMain ? builder.carriesRoad(point) : builder.isBuilt(point, share: 1) && !builder.isWet(point, margin: 3 * builder.meter)
            }
            if let number = addStreet(points, width: isMain ? mainWidth : laneWidth, isMain: isMain) { roadsOut.append(number) }
        }
        let harbor = layBeforeLanes()
        let spacing = (isCity ? 44 : 34) * meter
        let outer = min(radiusX, radiusY)
        var ringRadius = spacing
        var rings: [Int] = []
        while ringRadius < outer * 0.98 {
            let share = ringRadius / outer
            let middle = CGPoint(x: center.x + random.double(-0.16...0.16) * spacing, y: center.y + random.double(-0.16...0.16) * spacing)
            var points = MapSettlementGeometry.blob(
                center: middle, radiusX: radiusX * share, radiusY: radiusY * share, corners: 56, wobble: 0.15, random: &random
            )
            // Most rings are broken somewhere.
            let gap = ringRadius > spacing * 1.5 && random.chance(0.7) ? random.int(6...14) : 0
            let turn = random.int(0...(points.count - 1))
            points = Array(points[turn...] + points[..<turn])
            var run: [CGPoint] = []
            func close() {
                if run.count > 2, let number = addStreet(run, width: laneWidth, isMain: false) { rings.append(number) }
                run = []
            }
            for point in (points + [points[0]]).dropLast(gap) {
                if isOnCanvas(point), !isWet(point, margin: 3 * meter), !isSetApart(point) { run.append(point) } else { close() }
            }
            close()
            ringRadius += spacing * random.double(0.88...1.12)
        }
        branch(off: rings + roadsOut + harbor, every: 46, length: 20...55, width: alleyWidth, bend: 0.34, join: 9)
    }

    private mutating func layCleanRings() {
        _ = layHarborRoad()
        let spacing = (isCity ? 44 : 34) * meter
        let outer = min(radiusX, radiusY)
        let spokes = isCity ? 10 : 6
        let start = random.double(0...(2 * .pi))
        for spoke in 0..<spokes {
            let angle = start + Double(spoke) * 2 * .pi / Double(spokes)
            let isMain = spoke.isMultiple(of: 2)
            var points: [CGPoint] = []
            for step in stride(from: 0.0, through: hypot(result.canvas.width, result.canvas.height), by: 10 * meter) {
                let point = CGPoint(x: center.x + cos(angle) * step, y: center.y + sin(angle) * step)
                if isMain ? !carriesRoad(point) : !isBuilt(point, share: 1.02) || isWet(point, margin: 3 * meter) { break }
                points.append(point)
            }
            if points.count > 2 { addStreet(points, width: isMain ? mainWidth : laneWidth, isMain: isMain) }
        }
        chooseQuarters()
        var ringRadius = spacing
        while ringRadius < outer {
            let share = ringRadius / outer
            let points = MapSettlementGeometry.ellipse(center: center, radiusX: radiusX * share, radiusY: radiusY * share, corners: 48)
            var run: [CGPoint] = []
            func close() {
                if run.count > 2 { addStreet(run, width: laneWidth, isMain: false) }
                run = []
            }
            for point in points + [points[0]] {
                if !isWet(point, margin: 3 * meter), !isSetApart(point) { run.append(point) } else { close() }
            }
            close()
            ringRadius += spacing
        }
    }

    private mutating func layGrid() {
        // The grid's own streets lead to the harbor.
        _ = layHarborRoad(fromCenter: false)
        chooseQuarters()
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
                    if run.count > 2 { addStreet(run, width: isMain ? mainWidth : laneWidth, isMain: isMain) }
                    run = []
                }
                for step in stride(from: -reach, through: reach, by: 10 * meter) {
                    let point = CGPoint(
                        x: center.x + across.dx * Double(line) * spacing + along.dx * step,
                        y: center.y + across.dy * Double(line) * spacing + along.dy * step
                    )
                    // The two middle streets lead out of the map; the others stop at the edge of the built ground.
                    let keeps = isMain
                        ? carriesRoad(point)
                        : isBuilt(point, share: 1.02) && !isWet(point, margin: 3 * meter) && !isSetApart(point)
                    if keeps { run.append(point) } else { close() }
                }
                close()
            }
        }
    }

    // MARK: - The crowded quarter

    /// A tangle of very narrow alleys in the slum.
    private mutating func laySlumAlleys() {
        guard !slum.isEmpty else { return }
        let middle = MapSettlementGeometry.centroid(slum)
        let radius = slum.reduce(0) { $0 + hypot($1.x - middle.x, $1.y - middle.y) } / Double(slum.count)
        let quarter = slum
        var alleys: [Int] = []
        // The way in from the nearest street.
        if let near = roads.nearest(to: middle, within: radius * 3) {
            let angle = atan2(middle.y - near.point.y, middle.x - near.point.x)
            let length = hypot(middle.x - near.point.x, middle.y - near.point.y)
            let points = walk(from: near.point, angle: angle, length: length, bend: 0.3, pull: 0.3) { !$0.isWet($1, margin: 2 * $0.meter) }
            if let number = addStreet(points, width: alleyWidth * 1.25, isMain: false) { alleys.append(number) }
        }
        let count = 4
        let start = random.double(0...(2 * .pi))
        for spoke in 0..<count {
            let angle = start + Double(spoke) * 2 * .pi / Double(count) + random.double(-0.4...0.4)
            let points = walk(
                from: middle, angle: angle, length: radius * random.double(0.8...1.1), bend: 0.45, pull: 0.1, join: 7 * meter
            ) { MapSettlementGeometry.contains(quarter, $1) && !$0.isWet($1, margin: 2 * $0.meter) }
            if let number = addStreet(points, width: alleyWidth, isMain: false) { alleys.append(number) }
        }
        let size = radius / meter
        alleys += branch(
            off: alleys, every: 16, length: (size * 0.3)...(size * 0.7), width: alleyWidth * 0.85, bend: 0.45, join: 7
        ) { MapSettlementGeometry.contains(quarter, $0) }
        slumStreets = Set(alleys)
    }
}
