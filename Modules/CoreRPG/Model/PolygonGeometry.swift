// @copyright André Trettin

import CoreGraphics
import Foundation

/// The polygon and segment formulas of the maps and the 3D table. A polygon is closed: its last corner joins its first.
public enum PolygonGeometry {
    /// Whether `point` lies inside `polygon`, by the non-zero winding rule, which is how an outline is filled on screen: an
    /// outline that crosses itself, as a room drawn with the pencil can, is inside wherever it is filled. A point exactly on
    /// the border may answer either way.
    public static func contains(_ polygon: [CGPoint], _ point: CGPoint) -> Bool {
        guard polygon.count >= 3 else { return false }
        var winding = 0
        var start = polygon[polygon.count - 1]
        for end in polygon {
            let cross = (end.x - start.x) * (point.y - start.y) - (point.x - start.x) * (end.y - start.y)
            if start.y <= point.y {
                if end.y > point.y, cross > 0 { winding += 1 }
            } else if end.y <= point.y, cross < 0 {
                winding -= 1
            }
            start = end
        }
        return winding != 0
    }

    /// The point of the segment from `start` to `end` nearest to `point`.
    public static func nearest(to point: CGPoint, onSegment start: CGPoint, _ end: CGPoint) -> CGPoint {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let part = share(of: point, alongSegment: start, end)
        return CGPoint(x: start.x + dx * part, y: start.y + dy * part)
    }

    /// How far `point` lies from the segment from `start` to `end`.
    public static func distance(from point: CGPoint, toSegment start: CGPoint, _ end: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let part = share(of: point, alongSegment: start, end)
        return hypot(point.x - start.x - dx * part, point.y - start.y - dy * part)
    }

    /// How far `point` lies from the nearest edge, whether it is inside or not; infinity without a corner.
    public static func distance(from point: CGPoint, toEdgesOf polygon: [CGPoint]) -> CGFloat {
        var nearest = CGFloat.infinity
        for index in polygon.indices {
            nearest = min(nearest, distance(from: point, toSegment: polygon[index], polygon[(index + 1) % polygon.count]))
        }
        return nearest
    }

    /// 0 inside `polygon`, otherwise the distance to its nearest edge; infinity for fewer than three corners.
    public static func distance(from point: CGPoint, to polygon: [CGPoint]) -> CGFloat {
        guard polygon.count >= 3 else { return .infinity }
        return contains(polygon, point) ? 0 : distance(from: point, toEdgesOf: polygon)
    }

    /// The area, positive when the corners run counter-clockwise with y pointing up.
    public static func signedArea(of polygon: [CGPoint]) -> CGFloat {
        var sum: CGFloat = 0
        for index in polygon.indices {
            let a = polygon[index]
            let b = polygon[(index + 1) % polygon.count]
            sum += a.x * b.y - b.x * a.y
        }
        return sum / 2
    }

    public static func area(of polygon: [CGPoint]) -> CGFloat {
        abs(signedArea(of: polygon))
    }

    /// The mean of the corners; zero without any.
    public static func centroid(of points: [CGPoint]) -> CGPoint {
        let count = CGFloat(max(points.count, 1))
        let sum = points.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        return CGPoint(x: sum.x / count, y: sum.y / count)
    }

    /// How far along the segment, from 0 to 1, its point nearest to `point` lies.
    private static func share(of point: CGPoint, alongSegment start: CGPoint, _ end: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = dx * dx + dy * dy
        return length > 0 ? min(max(((point.x - start.x) * dx + (point.y - start.y) * dy) / length, 0), 1) : 0
    }
}
