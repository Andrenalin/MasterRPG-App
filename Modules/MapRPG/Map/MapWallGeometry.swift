// @copyright André Trettin

import CoreGraphics
import Foundation

// The shape operations of the door and window search (`MapWallSuggester.openings`).

/// A rectangle at any angle.
struct MapWallOrientedRectangle: Equatable, Sendable {
    var center: CGPoint
    /// The unit vector along the long side.
    var direction: CGPoint
    /// The long side. At least `width`.
    var length: Double
    var width: Double
}

enum MapWallGeometry {
    /// The rectangle of the least area that holds all of `points`, `nil` for no points. Its sides are measured between the
    /// points: a rectangle around a single point has no size.
    static func minimumRectangle(of points: [CGPoint]) -> MapWallOrientedRectangle? {
        guard !points.isEmpty, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        let hull = convexHull(of: points)
        guard hull.count >= 2 else {
            return MapWallOrientedRectangle(center: hull[0], direction: CGPoint(x: 1, y: 0), length: 0, width: 0)
        }
        var best: (rectangle: MapWallOrientedRectangle, area: Double)?
        for index in hull.indices {
            let a = hull[index], b = hull[(index + 1) % hull.count]
            let edge = hypot(b.x - a.x, b.y - a.y)
            guard edge > 0 else { continue }
            let direction = CGPoint(x: (b.x - a.x) / edge, y: (b.y - a.y) / edge)
            let normal = CGPoint(x: -direction.y, y: direction.x)
            var lowAlong = Double.infinity, highAlong = -Double.infinity
            var lowAcross = Double.infinity, highAcross = -Double.infinity
            for point in hull {
                let along = point.x * direction.x + point.y * direction.y
                let across = point.x * normal.x + point.y * normal.y
                lowAlong = min(lowAlong, along)
                highAlong = max(highAlong, along)
                lowAcross = min(lowAcross, across)
                highAcross = max(highAcross, across)
            }
            let alongSize = highAlong - lowAlong, acrossSize = highAcross - lowAcross
            let area = alongSize * acrossSize
            guard best == nil || area < best!.area else { continue }
            let middleAlong = (lowAlong + highAlong) / 2, middleAcross = (lowAcross + highAcross) / 2
            let center = CGPoint(
                x: direction.x * middleAlong + normal.x * middleAcross,
                y: direction.y * middleAlong + normal.y * middleAcross
            )
            let rectangle = alongSize >= acrossSize
                ? MapWallOrientedRectangle(center: center, direction: direction, length: alongSize, width: acrossSize)
                : MapWallOrientedRectangle(center: center, direction: normal, length: acrossSize, width: alongSize)
            best = (rectangle, area)
        }
        return best?.rectangle
    }

    /// The corners of the convex hull of `points`, without repeats (Andrew's monotone chain).
    static func convexHull(of points: [CGPoint]) -> [CGPoint] {
        let sorted = points.sorted { $0.x != $1.x ? $0.x < $1.x : $0.y < $1.y }
        var unique: [CGPoint] = []
        for point in sorted where unique.last != point { unique.append(point) }
        guard unique.count > 2 else { return unique }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> Double {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower: [CGPoint] = []
        for point in unique {
            while lower.count >= 2, cross(lower[lower.count - 2], lower[lower.count - 1], point) <= 0 { lower.removeLast() }
            lower.append(point)
        }
        var upper: [CGPoint] = []
        for point in unique.reversed() {
            while upper.count >= 2, cross(upper[upper.count - 2], upper[upper.count - 1], point) <= 0 { upper.removeLast() }
            upper.append(point)
        }
        return Array(lower.dropLast()) + Array(upper.dropLast())
    }

    /// The 8-connected groups of set pixels of `mask`, as pixel indices, in reading order of their first pixel.
    static func components(of mask: [Bool], width: Int, height: Int) -> [[Int]] {
        var visited = [Bool](repeating: false, count: mask.count)
        var groups: [[Int]] = []
        for start in mask.indices where mask[start] && !visited[start] {
            visited[start] = true
            var stack = [start]
            var group: [Int] = []
            while let index = stack.popLast() {
                group.append(index)
                let x = index % width, y = index / width
                for ny in max(0, y - 1)...min(height - 1, y + 1) {
                    for nx in max(0, x - 1)...min(width - 1, x + 1) {
                        let neighbor = ny * width + nx
                        if mask[neighbor], !visited[neighbor] {
                            visited[neighbor] = true
                            stack.append(neighbor)
                        }
                    }
                }
            }
            groups.append(group)
        }
        return groups
    }
}
