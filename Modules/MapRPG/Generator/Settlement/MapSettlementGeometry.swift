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
