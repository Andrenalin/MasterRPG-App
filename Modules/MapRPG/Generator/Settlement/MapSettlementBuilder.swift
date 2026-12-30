// @copyright André Trettin

import CoreGraphics
import Foundation

/// Lays out a village or city from the answers: water, streets, the market square, the wall, the important places and the
/// houses along the streets, then parks, fields and trees. Pure and seeded: the same settings give the same place.
///
/// The steps live in extensions: `+Water`, `+Streets`, `+Buildings` and `+Outskirts`.
struct MapSettlementBuilder {
    /// An important place that has found its spot, before the places are numbered.
    struct Spot {
        var kind: MapSettlementPlaceKind
        /// The outline of its room.
        var outline: [CGPoint]
        /// Its building; `nil` for a place under the open sky.
        var building: Int?
    }

    let settings: MapSettlementSettings
    var random: MapGeneratorRandom
    var result: MapSettlement
    /// Everything that takes up ground, so that nothing else stands on it.
    var index: MapSettlementIndex
    var roads: MapSettlementSegmentIndex
    /// The river and the shore.
    var water: MapSettlementSegmentIndex
    var spots: [Spot] = []
    /// The ground of the parks and of the crowded quarter: lanes and houses keep off it.
    var parks: [[CGPoint]] = []
    var slum: [CGPoint] = []
    /// The streets of the crowded quarter, along which only shacks stand.
    var slumStreets: Set<Int> = []
    /// The side of the map the sea lies on: 0 north, 1 east, 2 south, 3 west.
    var seaSide = 0
    /// How far the shore lies from that side, at even steps along it.
    var shoreDepths: [Double] = []

    let center: CGPoint
    /// How far the built ground reaches from the middle, before its edge is bent.
    let radiusX: Double
    let radiusY: Double
    private let edgePhases: [Double]

    /// Whether a cancelled task may stop the build, for a preview that is thrown away.
    private var stopsWhenCancelled = false
    /// Whether nobody waits for this place any more. The steps and their long loops ask it.
    var isAbandoned: Bool { stopsWhenCancelled && Task.isCancelled }

    var meter: Double { settings.pixelsPerMeter }
    var isCity: Bool { settings.kind == .city }
    var isOld: Bool { settings.period == .fantasy }

    private init(settings: MapSettlementSettings) {
        self.settings = settings
        var random = MapGeneratorRandom(seed: settings.seed ^ 0x5E77_1E3E_4A57)
        let canvas = settings.canvasSize
        result = MapSettlement(settings: settings, canvas: canvas)
        index = MapSettlementIndex(cell: 30 * settings.pixelsPerMeter)
        roads = MapSettlementSegmentIndex(cell: 24 * settings.pixelsPerMeter)
        water = MapSettlementSegmentIndex(cell: 24 * settings.pixelsPerMeter)
        center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
        // Old places stand closer together, with more open land around them.
        let share = switch (settings.kind, settings.period) {
        case (.village, .fantasy): 0.37
        case (.city, .fantasy): 0.38
        case (.village, _): 0.40
        case (.city, _): 0.43
        }
        radiusX = canvas.width * share
        radiusY = canvas.height * share
        edgePhases = (0..<3).map { _ in random.double(0...(2 * .pi)) }
        self.random = random
    }

    /// - Parameter stopsWhenCancelled: whether a cancelled task stops between the steps and returns the half built place, for
    ///   a preview that is thrown away. A place that is saved is built to the end.
    static func build(_ settings: MapSettlementSettings, stopsWhenCancelled: Bool = false) -> MapSettlement {
        var builder = MapSettlementBuilder(settings: settings)
        builder.stopsWhenCancelled = stopsWhenCancelled
        let steps: [(inout MapSettlementBuilder) -> Void] = [
            { $0.layWater() }, { $0.laySquare() }, { $0.layStreets() }, { $0.layWall() }, { $0.layBridges() },
            { $0.placeLandmarks() }, { $0.layWaterfront() }, { $0.placeImportant() }, { $0.layGraveyard() },
            { $0.buildHouses() }, { $0.buildSlum() }, { $0.furnishParks() }, { $0.furnishSquare() },
            { $0.layOutskirts() }, { $0.plant() }, { $0.number() }
        ]
        for step in steps {
            if builder.isAbandoned { break }
            step(&builder)
        }
        return builder.result
    }

    // MARK: - Ground

    /// How far the edge of the built ground reaches in a direction, as a share of its radius: old places are not round.
    func edge(_ angle: Double) -> Double {
        let wobble = isOld ? 0.17 : 0.04
        return 1 + wobble * (0.55 * sin(2 * angle + edgePhases[0]) + 0.3 * sin(3 * angle + edgePhases[1])
            + 0.15 * sin(5 * angle + edgePhases[2]))
    }

    /// How far a point lies from the middle: 1 at the edge of the built ground.
    func reach(_ point: CGPoint) -> Double {
        let x = (point.x - center.x) / radiusX
        let y = (point.y - center.y) / radiusY
        return (x * x + y * y).squareRoot() / edge(atan2(y, x))
    }

    /// Whether a point lies on the built ground, `share` of its radius from the middle.
    func isBuilt(_ point: CGPoint, share: Double = 1) -> Bool {
        reach(point) <= share
    }

    func isOnCanvas(_ point: CGPoint, margin: Double = 0) -> Bool {
        point.x >= margin && point.y >= margin && point.x <= result.canvas.width - margin && point.y <= result.canvas.height - margin
    }

    func isWet(_ point: CGPoint, margin: Double = 0) -> Bool {
        if !result.sea.isEmpty, MapSettlementGeometry.contains(result.sea, point) { return true }
        return water.covers(point, margin: margin)
    }

    /// Whether a point lies in a park or in the crowded quarter.
    func isSetApart(_ point: CGPoint) -> Bool {
        parks.contains { MapSettlementGeometry.contains($0, point) } || MapSettlementGeometry.contains(slum, point)
    }

    /// Whether a building can stand there: on the built ground, dry, and on no street, square, park, wall or other building.
    /// An `outside` one may also stand beyond the built ground, as a fortress outside its town.
    func isFree(_ box: MapSettlementBox, outside: Bool = false, inSlum: Bool = false, gap: Double? = nil) -> Bool {
        let corners = box.corners
        // A large lot could have water running through the middle of one of its sides.
        let middles = zip(corners, corners.dropFirst() + [corners[0]]).map { CGPoint(x: ($0.x + $1.x) / 2, y: ($0.y + $1.y) / 2) }
        let points = corners + middles + [box.center]
        guard corners.allSatisfy({ isOnCanvas($0, margin: 4 * meter) }),
              outside || isBuilt(box.center, share: settings.hasWall ? 0.97 : 1.04),
              !points.contains(where: { isWet($0, margin: 2 * meter) }),
              !water.crosses(box, margin: 2 * meter),
              !roads.crosses(box) else { return false }
        if !result.square.isEmpty {
            let sides = zip(result.square, result.square.dropFirst() + [result.square[0]])
            if points.contains(where: { MapSettlementGeometry.contains(result.square, $0) })
                || sides.contains(where: { box.isCrossed(by: $0, $1, margin: 0) }) { return false }
        }
        if points.contains(where: { point in parks.contains { MapSettlementGeometry.contains($0, point) } }) { return false }
        if !inSlum, points.contains(where: { MapSettlementGeometry.contains(slum, $0) }) { return false }
        return !index.overlaps(box.grown(by: gap ?? (isCity ? 0.25 : 0.8) * meter))
            && !result.walls.contains { $0.overlaps(box) } && !result.towers.contains { $0.overlaps(box) }
    }

    /// A lot turned so that its front, toward negative depth, looks at the middle of the place.
    func angleFacingCenter(_ point: CGPoint) -> Double {
        atan2(-(point.x - center.x), point.y - center.y)
    }

    /// The box of a lot with its sides in meters.
    func box(at point: CGPoint, width: Double, depth: Double, angle: Double) -> MapSettlementBox {
        MapSettlementBox(center: point, width: width * meter, depth: depth * meter, angle: angle)
    }

    func lot(_ box: MapSettlementBox) -> MapSettlementLot {
        MapSettlementLot(lot: box, meter: meter)
    }

    /// Takes a box for an important place and puts its building there.
    mutating func settle(_ kind: MapSettlementPlaceKind, on found: MapSettlementBox) {
        index.insert(found)
        var lot = lot(found)
        kind.build(on: &lot, period: settings.period, random: &random)
        spots.append(Spot(kind: kind, outline: found.grown(by: 1.5 * meter).corners, building: result.buildings.count))
        result.buildings.append(MapSettlement.Building(box: found, parts: lot.parts, placeNumber: nil))
    }

    // MARK: - Square and wall

    var squareRadius: Double { (isCity ? 26 : 14) * meter }

    mutating func laySquare() {
        guard settings.hasMarket else { return }
        let radius = squareRadius
        result.square = if isOld {
            // Old squares are what was left over between the houses.
            MapSettlementGeometry.blob(center: center, radiusX: radius * 1.2, radiusY: radius * 0.95, corners: 11, wobble: 0.24, random: &random)
        } else {
            MapSettlementGeometry.ellipse(
                center: center, radiusX: radius * 1.25, radiusY: radius, corners: settings.streetLayout == .rings ? 16 : 8
            )
        }
    }

    /// The town wall around the built ground, with a gatehouse and two towers wherever a road passes.
    mutating func layWall() {
        guard settings.hasWall else { return }
        let sides = 48
        let points = (0..<sides).map { corner in
            let angle = Double(corner) / Double(sides) * 2 * .pi
            let share = 1.09 * edge(angle)
            return CGPoint(
                x: center.x + cos(angle) * radiusX * share + random.double(-2...2) * meter,
                y: center.y + sin(angle) * radiusY * share + random.double(-2...2) * meter
            )
        }
        let thickness = (isCity ? 4 : 2.5) * meter
        func tower(_ point: CGPoint) {
            guard isOnCanvas(point, margin: thickness), !isWet(point, margin: thickness) else { return }
            guard !result.towers.contains(where: { hypot($0.center.x - point.x, $0.center.y - point.y) < thickness * 1.6 }) else { return }
            result.towers.append(MapSettlementBox(center: point, width: thickness * 1.9, depth: thickness * 1.9, angle: 0))
        }
        // The wall as one ring: how long each side is and where it starts along the ring.
        let lengths = points.indices.map { corner in
            let next = points[(corner + 1) % sides]
            return hypot(next.x - points[corner].x, next.y - points[corner].y)
        }
        var starts: [Double] = []
        var total = 0.0
        for length in lengths {
            starts.append(total)
            total += length
        }
        let openings = wallOpenings(through: points, starts: starts, total: total, touching: thickness)

        /// The place at a distance along the ring, and which way the wall runs there.
        func place(_ distance: Double) -> (point: CGPoint, angle: Double) {
            let within = (distance.truncatingRemainder(dividingBy: total) + total).truncatingRemainder(dividingBy: total)
            let corner = starts.lastIndex { $0 <= within } ?? 0
            let start = points[corner]
            let end = points[(corner + 1) % sides]
            let share = (within - starts[corner]) / max(lengths[corner], 1)
            return (
                CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share),
                atan2(end.y - start.y, end.x - start.x)
            )
        }
        for opening in openings {
            tower(place(opening.lowerBound).point)
            tower(place(opening.upperBound).point)
            let middle = place((opening.lowerBound + opening.upperBound) / 2)
            if !isWet(middle.point, margin: thickness), isOnCanvas(middle.point, margin: thickness) {
                result.gates.append(MapSettlementBox(
                    center: middle.point, width: opening.upperBound - opening.lowerBound, depth: thickness * 1.3, angle: middle.angle
                ))
            }
        }
        for corner in 0..<sides {
            let start = points[corner]
            let end = points[(corner + 1) % sides]
            let length = lengths[corner]
            guard length > 1 else { continue }
            let angle = atan2(end.y - start.y, end.x - start.x)
            func along(_ share: Double) -> CGPoint {
                CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share)
            }
            /// The dry parts of a stretch: the wall runs right up to the water and goes on behind it.
            func stretch(from: Double, to: Double) {
                guard to - from > 0.05 else { return }
                let pieces = max(Int(((to - from) * length / (4 * meter)).rounded(.up)), 1)
                func wall(_ from: Double, _ to: Double) {
                    guard (to - from) * length > thickness else { return }
                    result.walls.append(MapSettlementBox(
                        center: along((from + to) / 2), width: (to - from) * length, depth: thickness, angle: angle
                    ))
                }
                var open: Double?
                for piece in 0..<pieces {
                    let a = from + (to - from) * Double(piece) / Double(pieces)
                    let b = from + (to - from) * Double(piece + 1) / Double(pieces)
                    let isDry = isOnCanvas(along((a + b) / 2), margin: thickness) && !isWet(along(a)) && !isWet(along(b))
                    if isDry {
                        open = open ?? a
                    } else if let start = open {
                        wall(start, a)
                        open = nil
                    }
                }
                if let start = open { wall(start, to) }
            }
            // The openings that reach into this side, from whichever side their road crosses, as shares of its length.
            var cuts: [(from: Double, to: Double)] = []
            for opening in openings {
                // Also a turn of the ring back and ahead: an opening at the first corner reaches into the last side.
                for turn in [-total, 0, total] {
                    let from = opening.lowerBound + turn - starts[corner]
                    let to = opening.upperBound + turn - starts[corner]
                    if to > 0, from < length { cuts.append((from / length, to / length)) }
                }
            }
            cuts.sort { $0.from < $1.from }
            var built = 0.0
            for cut in cuts {
                stretch(from: built, to: cut.from)
                built = max(built, cut.to)
            }
            stretch(from: built, to: 1)
            if cuts.isEmpty, corner % 6 == 0 { tower(start) }
        }
    }

    /// Where roads pass through the wall, as stretches of its length from the first corner, merged where they touch. The
    /// wall is a ring: an opening beside a corner reaches into the next side, also across the first corner. See
    /// CODE_AUDIT_32 §5.7.
    private func wallOpenings(through points: [CGPoint], starts: [Double], total: Double, touching: Double) -> [ClosedRange<Double>] {
        var found: [ClosedRange<Double>] = []
        for corner in points.indices {
            let start = points[corner]
            let end = points[(corner + 1) % points.count]
            let length = hypot(end.x - start.x, end.y - start.y)
            for road in result.streets {
                for (from, to) in zip(road.points, road.points.dropFirst()) {
                    guard let share = MapSettlementGeometry.crossing(start, end, from, to) else { continue }
                    let middle = starts[corner] + share * length
                    let half = road.width / 2 + 1.5 * meter
                    found.append((middle - half)...(middle + half))
                }
            }
        }
        var merged: [ClosedRange<Double>] = []
        for opening in found.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = merged.last, opening.lowerBound <= last.upperBound + touching {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, opening.upperBound)
            } else {
                merged.append(opening)
            }
        }
        // The last opening may reach over the first corner into the first ones: they are one gate.
        while merged.count > 1, let last = merged.last, last.upperBound + touching >= merged[0].lowerBound + total {
            let first = merged.removeFirst()
            merged[merged.count - 1] = last.lowerBound...max(last.upperBound, first.upperBound + total)
        }
        return merged
    }

    // MARK: - Numbers

    /// Numbers the places from the top left, the market square first.
    mutating func number() {
        var number = 0
        if !result.square.isEmpty {
            number += 1
            result.places.append(MapSettlement.Place(id: random.uuid(), number: number, kind: .marketSquare, outline: result.square))
        }
        let band = result.canvas.height / 4
        let ordered = spots.sorted { a, b in
            let first = MapSettlementGeometry.centroid(a.outline)
            let second = MapSettlementGeometry.centroid(b.outline)
            return ((first.y / band).rounded(.down), first.x) < ((second.y / band).rounded(.down), second.x)
        }
        for spot in ordered {
            number += 1
            if let building = spot.building { result.buildings[building].placeNumber = number }
            result.places.append(MapSettlement.Place(id: random.uuid(), number: number, kind: spot.kind, outline: spot.outline))
        }
    }
}
