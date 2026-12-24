// @copyright André Trettin

import CoreGraphics
import Foundation

/// A rectangle turned by `angle`: the footprint of a building or a field.
struct MapSettlementBox: Equatable, Sendable {
    var center: CGPoint
    /// Along the direction of `angle`, and across it.
    var width: Double
    var depth: Double
    var angle: Double

    var along: CGVector { CGVector(dx: cos(angle), dy: sin(angle)) }
    var across: CGVector { CGVector(dx: -sin(angle), dy: cos(angle)) }

    var corners: [CGPoint] {
        [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)].map { a, b in
            CGPoint(
                x: center.x + along.dx * a * width / 2 + across.dx * b * depth / 2,
                y: center.y + along.dy * a * width / 2 + across.dy * b * depth / 2
            )
        }
    }

    /// Half the diagonal: nothing of the box lies farther from its center.
    var reach: Double { hypot(width, depth) / 2 }

    /// The box grown by `margin` on every side.
    func grown(by margin: Double) -> MapSettlementBox {
        MapSettlementBox(center: center, width: width + margin * 2, depth: depth + margin * 2, angle: angle)
    }

    /// Whether two boxes share ground: no side of either separates them.
    func overlaps(_ other: MapSettlementBox) -> Bool {
        guard hypot(center.x - other.center.x, center.y - other.center.y) <= reach + other.reach else { return false }
        let mine = corners
        let theirs = other.corners
        for axis in [along, across, other.along, other.across] {
            let a = mine.map { $0.x * axis.dx + $0.y * axis.dy }
            let b = theirs.map { $0.x * axis.dx + $0.y * axis.dy }
            if a.max()! <= b.min()! || b.max()! <= a.min()! { return false }
        }
        return true
    }

    /// Whether the segment from `start` to `end` crosses the box grown by `margin`: a street of that half width runs into it.
    func isCrossed(by start: CGPoint, _ end: CGPoint, margin: Double) -> Bool {
        func local(_ point: CGPoint) -> CGPoint {
            let dx = point.x - center.x
            let dy = point.y - center.y
            return CGPoint(x: dx * along.dx + dy * along.dy, y: dx * across.dx + dy * across.dy)
        }
        let a = local(start)
        let b = local(end)
        let halfWidth = width / 2 + margin
        let halfDepth = depth / 2 + margin
        // Clipping the segment against the four sides: something is left of it when it crosses.
        var low = 0.0
        var high = 1.0
        for (from, step, half) in [(a.x, b.x - a.x, halfWidth), (a.y, b.y - a.y, halfDepth)] {
            if abs(step) < 1e-9 {
                if abs(from) >= half { return false }
                continue
            }
            let first = (-half - from) / step
            let second = (half - from) / step
            low = max(low, min(first, second))
            high = min(high, max(first, second))
            if low >= high { return false }
        }
        return true
    }
}

enum MapSettlementGeometry {
    static func distance(from point: CGPoint, toSegment start: CGPoint, _ end: CGPoint) -> Double {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = dx * dx + dy * dy
        let part = length > 0 ? min(max(((point.x - start.x) * dx + (point.y - start.y) * dy) / length, 0), 1) : 0
        return hypot(point.x - start.x - dx * part, point.y - start.y - dy * part)
    }

    /// Where two segments meet, as the share of the first; `nil` when they do not.
    static func crossing(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Double? {
        let first = CGVector(dx: b.x - a.x, dy: b.y - a.y)
        let second = CGVector(dx: d.x - c.x, dy: d.y - c.y)
        let cross = first.dx * second.dy - first.dy * second.dx
        guard abs(cross) > 1e-9 else { return nil }
        let t = ((c.x - a.x) * second.dy - (c.y - a.y) * second.dx) / cross
        let u = ((c.x - a.x) * first.dy - (c.y - a.y) * first.dx) / cross
        return t >= 0 && t <= 1 && u >= 0 && u <= 1 ? t : nil
    }

    static func contains(_ polygon: [CGPoint], _ point: CGPoint) -> Bool {
        var inside = false
        var previous = polygon.last ?? .zero
        for current in polygon {
            if (current.y > point.y) != (previous.y > point.y),
               point.x < (previous.x - current.x) * (point.y - current.y) / (previous.y - current.y) + current.x {
                inside.toggle()
            }
            previous = current
        }
        return inside
    }

    static func ellipse(center: CGPoint, radiusX: Double, radiusY: Double, corners: Int) -> [CGPoint] {
        (0..<corners).map { index in
            let angle = Double(index) / Double(corners) * 2 * .pi
            return CGPoint(x: center.x + cos(angle) * radiusX, y: center.y + sin(angle) * radiusY)
        }
    }

    /// An ellipse bent out of shape: its radius swells and shrinks by up to `wobble` around it, smoothly.
    static func blob(
        center: CGPoint, radiusX: Double, radiusY: Double, corners: Int, wobble: Double, random: inout MapGeneratorRandom
    ) -> [CGPoint] {
        let first = random.double(0...(2 * .pi))
        let second = random.double(0...(2 * .pi))
        let third = random.double(0...(2 * .pi))
        return (0..<corners).map { index in
            let angle = Double(index) / Double(corners) * 2 * .pi
            let swell = 1 + wobble * (0.55 * sin(2 * angle + first) + 0.3 * sin(3 * angle + second) + 0.15 * sin(5 * angle + third))
            return CGPoint(x: center.x + cos(angle) * radiusX * swell, y: center.y + sin(angle) * radiusY * swell)
        }
    }

    /// The line with its corners cut off, so that it bends instead of breaking. An open line keeps its two ends.
    static func smoothed(_ points: [CGPoint], passes: Int = 1, closed: Bool = false) -> [CGPoint] {
        guard points.count > 2 else { return points }
        var line = points
        for _ in 0..<passes {
            var next: [CGPoint] = closed ? [] : [line[0]]
            let count = closed ? line.count : line.count - 1
            for index in 0..<count {
                let start = line[index]
                let end = line[(index + 1) % line.count]
                next.append(CGPoint(x: start.x * 0.75 + end.x * 0.25, y: start.y * 0.75 + end.y * 0.25))
                next.append(CGPoint(x: start.x * 0.25 + end.x * 0.75, y: start.y * 0.25 + end.y * 0.75))
            }
            if !closed { next.append(line[line.count - 1]) }
            line = next
        }
        return line
    }

    /// The point of the segment nearest to `point`.
    static func nearest(to point: CGPoint, onSegment start: CGPoint, _ end: CGPoint) -> CGPoint {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = dx * dx + dy * dy
        let part = length > 0 ? min(max(((point.x - start.x) * dx + (point.y - start.y) * dy) / length, 0), 1) : 0
        return CGPoint(x: start.x + dx * part, y: start.y + dy * part)
    }

    static func centroid(_ points: [CGPoint]) -> CGPoint {
        let count = Double(max(points.count, 1))
        return CGPoint(x: points.reduce(0) { $0 + $1.x } / count, y: points.reduce(0) { $0 + $1.y } / count)
    }
}

/// Finds the pieces of streets and rivers near a spot without looking at all of them.
struct MapSettlementSegmentIndex {
    struct Segment {
        var start: CGPoint
        var end: CGPoint
        var halfWidth: Double
        /// Which street it belongs to.
        var line: Int
    }

    private let cell: Double
    private var segments: [Segment] = []
    private var buckets: [Int: [Int]] = [:]

    init(cell: Double) {
        self.cell = max(cell, 1)
    }

    private func keys(minX: Double, minY: Double, maxX: Double, maxY: Double, _ body: (Int) -> Bool) -> Bool {
        let columns = Int((minX / cell).rounded(.down))...Int((maxX / cell).rounded(.down))
        let rows = Int((minY / cell).rounded(.down))...Int((maxY / cell).rounded(.down))
        for row in rows {
            for column in columns where body(row &* 100_003 &+ column) { return true }
        }
        return false
    }

    mutating func insert(_ segment: Segment) {
        let index = segments.count
        segments.append(segment)
        let half = segment.halfWidth
        var found: [Int] = []
        _ = keys(
            minX: min(segment.start.x, segment.end.x) - half, minY: min(segment.start.y, segment.end.y) - half,
            maxX: max(segment.start.x, segment.end.x) + half, maxY: max(segment.start.y, segment.end.y) + half
        ) { key in
            found.append(key)
            return false
        }
        for key in found { buckets[key, default: []].append(index) }
    }

    /// Whether `test` holds for a segment whose band comes within `reach` of the point. A segment may be asked about twice.
    func contains(near point: CGPoint, reach: Double, where test: (Segment) -> Bool) -> Bool {
        keys(minX: point.x - reach, minY: point.y - reach, maxX: point.x + reach, maxY: point.y + reach) { key in
            buckets[key]?.contains { test(segments[$0]) } == true
        }
    }

    /// Whether the point lies on a band, or within `margin` of it.
    func covers(_ point: CGPoint, margin: Double = 0) -> Bool {
        contains(near: point, reach: max(margin, 0)) {
            MapSettlementGeometry.distance(from: point, toSegment: $0.start, $0.end) < $0.halfWidth + margin
        }
    }

    /// Whether a band grown by `margin` runs into the box.
    func crosses(_ box: MapSettlementBox, margin: Double = 0) -> Bool {
        contains(near: box.center, reach: box.reach + margin) {
            MapSettlementGeometry.distance(from: box.center, toSegment: $0.start, $0.end) < box.reach + $0.halfWidth + margin
                && box.isCrossed(by: $0.start, $0.end, margin: $0.halfWidth + margin)
        }
    }

    /// The nearest point of a line within `reach`, and the segment it lies on; `line` names a line to leave out.
    func nearest(to point: CGPoint, within reach: Double, ignoring line: Int? = nil) -> (point: CGPoint, segment: Segment)? {
        var best: (point: CGPoint, segment: Segment)?
        var distance = reach
        _ = contains(near: point, reach: reach) { segment in
            guard segment.line != line else { return false }
            let spot = MapSettlementGeometry.nearest(to: point, onSegment: segment.start, segment.end)
            let away = hypot(spot.x - point.x, spot.y - point.y)
            if away < distance {
                distance = away
                best = (spot, segment)
            }
            return false
        }
        return best
    }
}

/// Finds the boxes near a spot without looking at all of them.
struct MapSettlementIndex {
    private let cell: Double
    private var buckets: [Int: [MapSettlementBox]] = [:]

    init(cell: Double) {
        self.cell = max(cell, 1)
    }

    private func keys(of box: MapSettlementBox) -> [Int] {
        let reach = box.reach
        let columns = Int(((box.center.x - reach) / cell).rounded(.down))...Int(((box.center.x + reach) / cell).rounded(.down))
        let rows = Int(((box.center.y - reach) / cell).rounded(.down))...Int(((box.center.y + reach) / cell).rounded(.down))
        return rows.flatMap { row in columns.map { row &* 100_003 &+ $0 } }
    }

    mutating func insert(_ box: MapSettlementBox) {
        for key in keys(of: box) { buckets[key, default: []].append(box) }
    }

    func overlaps(_ box: MapSettlementBox) -> Bool {
        keys(of: box).contains { key in buckets[key]?.contains { $0.overlaps(box) } == true }
    }
}
