// @copyright André Trettin

import CoreGraphics
import Foundation

// Where a door or window can be: it closes a wall, so it lies between two walls, and it is never inside a room. The rules work
// on the outlines of the walls and rooms the user has entered, in canvas coordinates, not on the picture.

enum MapOpeningPlacement {
    /// How far from an opening's short end a wall may be, in opening widths, for the opening to close that wall.
    static let reachInWidths = 1.5

    /// The doors or windows of `openings` that close a wall at each end, between two different walls, and are not inside a room.
    static func closing(_ openings: [[CGPoint]], between walls: [[CGPoint]], notIn rooms: [[CGPoint]]) -> [[CGPoint]] {
        openings.filter { opening in
            !isInside(opening, rooms: rooms) && closesWalls(opening, walls: walls)
        }
    }

    /// Whether a wall of `walls` is at each end of `door`, a door or a window, and not the same one at both.
    static func closesWalls(_ door: [CGPoint], walls: [[CGPoint]]) -> Bool {
        guard let rectangle = MapWallGeometry.minimumRectangle(of: door), rectangle.length > 0, rectangle.width > 0 else {
            return false
        }
        let reach = rectangle.width * reachInWidths
        let touched = [-1.0, 1.0].map { side -> Int? in
            let end = endPoint(of: rectangle, side: side)
            var best: (index: Int, distance: Double)?
            for (index, wall) in walls.enumerated() {
                let distance = Self.distance(from: end, to: wall)
                guard distance <= reach, best == nil || distance < best!.distance else { continue }
                best = (index, distance)
            }
            return best?.index
        }
        guard let first = touched[0], let second = touched[1] else { return false }
        return first != second
    }

    /// Whether `door` lies inside one room: all its corners do.
    static func isInside(_ door: [CGPoint], rooms: [[CGPoint]]) -> Bool {
        guard !door.isEmpty else { return false }
        return rooms.contains { room in
            room.count >= 3 && door.allSatisfy { contains(room, $0) }
        }
    }

    /// The middle of the short end of `rectangle` on `side`: -1 at the start of its direction, 1 at the other.
    private static func endPoint(of rectangle: MapWallOrientedRectangle, side: Double) -> CGPoint {
        let half: Double = rectangle.length / 2 * side
        let x: Double = rectangle.center.x + rectangle.direction.x * half
        let y: Double = rectangle.center.y + rectangle.direction.y * half
        return CGPoint(x: x, y: y)
    }

    // MARK: - Points and polygons

    /// Whether `point` lies inside `polygon` (even-odd rule).
    static func contains(_ polygon: [CGPoint], _ point: CGPoint) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var previous = polygon[polygon.count - 1]
        for current in polygon {
            if (current.y > point.y) != (previous.y > point.y),
               point.x < (previous.x - current.x) * (point.y - current.y) / (previous.y - current.y) + current.x {
                inside.toggle()
            }
            previous = current
        }
        return inside
    }

    /// How far `point` is from `polygon`: 0 inside it.
    static func distance(from point: CGPoint, to polygon: [CGPoint]) -> Double {
        guard polygon.count >= 3 else { return .infinity }
        if contains(polygon, point) { return 0 }
        var best = Double.infinity
        var previous = polygon[polygon.count - 1]
        for current in polygon {
            let dx = current.x - previous.x, dy = current.y - previous.y
            let squared = dx * dx + dy * dy
            let along = squared > 0 ? min(max(((point.x - previous.x) * dx + (point.y - previous.y) * dy) / squared, 0), 1) : 0
            best = min(best, hypot(point.x - (previous.x + dx * along), point.y - (previous.y + dy * along)))
            previous = current
        }
        return best
    }
}
