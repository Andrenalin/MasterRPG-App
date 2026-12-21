// @copyright André Trettin

import CoreGraphics
import Foundation

/// The geometry of a door on the map: the thin rectangle along its wall, and the leaf swung open on its hinge. Shared by the
/// 2D map and the 3D table, so that both show an open door the same way.
public struct MapDoorShape: Equatable, Sendable {
    /// The middle of the door in the wall.
    public let center: CGPoint
    /// The unit vector along the wall, from the hinge to the latch.
    public let along: CGVector
    /// The vector across the wall, a quarter turn from `along` unless the door is one of a pair: the way an open leaf points.
    public let across: CGVector
    /// The width of the opening, along the wall.
    public let length: CGFloat
    /// How thick the door entry is, across the wall.
    public let thickness: CGFloat

    /// Which end of the door its leaf turns on, and to which side.
    public struct Hinge: Equatable, Sendable {
        /// Whether the hinge is at the other end than the outline's own direction puts it.
        public var isMirrored: Bool
        /// The way the open leaf points; `nil` for a quarter turn from the door's own direction.
        public var swing: CGVector?

        public init(isMirrored: Bool = false, swing: CGVector? = nil) {
            self.isMirrored = isMirrored
            self.swing = swing
        }

        public static let natural = Hinge()
    }

    /// `nil` for an outline that is not a rectangle, or has no size.
    public init?(coordinates: [CGPoint], hinge: Hinge = .natural) {
        guard coordinates.count == 4 else { return nil }
        let first = CGVector(dx: coordinates[1].x - coordinates[0].x, dy: coordinates[1].y - coordinates[0].y)
        let second = CGVector(dx: coordinates[2].x - coordinates[1].x, dy: coordinates[2].y - coordinates[1].y)
        let firstLength = hypot(first.dx, first.dy)
        let secondLength = hypot(second.dx, second.dy)
        let longest = max(firstLength, secondLength)
        guard longest > 0 else { return nil }
        let direction = firstLength >= secondLength ? first : second
        length = longest
        thickness = min(firstLength, secondLength)
        let unit = CGVector(dx: direction.dx / longest, dy: direction.dy / longest)
        along = hinge.isMirrored ? CGVector(dx: -unit.dx, dy: -unit.dy) : unit
        across = hinge.swing ?? CGVector(dx: -unit.dy, dy: unit.dx)
        center = CGPoint(x: (coordinates[0].x + coordinates[2].x) / 2, y: (coordinates[0].y + coordinates[2].y) / 2)
    }

    /// The end of the door the leaf turns on.
    public var hinge: CGPoint {
        CGPoint(x: center.x - along.dx * length / 2, y: center.y - along.dy * length / 2)
    }

    /// The end of the closed door, which the open one leaves: the latch.
    public var latch: CGPoint {
        CGPoint(x: center.x + along.dx * length / 2, y: center.y + along.dy * length / 2)
    }

    /// The tip of the leaf when it stands open, a quarter turn around the hinge.
    public var openTip: CGPoint {
        CGPoint(x: hinge.x + across.dx * length, y: hinge.y + across.dy * length)
    }

    /// The outline of the closed door, `thickness` thick (at least the thickness of the entry).
    public func closedOutline(thickness requested: CGFloat? = nil) -> [CGPoint] {
        let half = max(requested ?? thickness, thickness) / 2
        return Self.rectangle(from: hinge, to: latch, halfThickness: half, across: across)
    }

    /// The outline of the leaf swung open on its hinge into the room on the side `across` points to.
    public func openOutline(thickness requested: CGFloat? = nil) -> [CGPoint] {
        let half = max(requested ?? thickness, thickness) / 2
        return Self.rectangle(from: hinge, to: openTip, halfThickness: half, across: CGVector(dx: along.dx, dy: along.dy))
    }

    private static func rectangle(from start: CGPoint, to end: CGPoint, halfThickness: CGFloat, across: CGVector) -> [CGPoint] {
        [
            CGPoint(x: start.x - across.dx * halfThickness, y: start.y - across.dy * halfThickness),
            CGPoint(x: end.x - across.dx * halfThickness, y: end.y - across.dy * halfThickness),
            CGPoint(x: end.x + across.dx * halfThickness, y: end.y + across.dy * halfThickness),
            CGPoint(x: start.x + across.dx * halfThickness, y: start.y + across.dy * halfThickness)
        ]
    }

    /// The outline a door entry has now: the leaf where its state puts it. An entry that is no door, or has no rectangle for an
    /// outline, keeps its own.
    public static func outline(of entry: MapEntryModel, hinge: Hinge = .natural) -> [CGPoint] {
        guard entry.roomType == .door, entry.isOpenDoor, let shape = MapDoorShape(coordinates: entry.coordinates, hinge: hinge) else {
            return entry.coordinates
        }
        return shape.openOutline()
    }

    /// The hinges of the doors that are half of a double door: two doors side by side in the same wall. Each leaf turns on the
    /// outer end of its door, never in the middle where the two meet, and both swing to the same side. A door that is on its own
    /// is not in the result (it keeps its natural hinge).
    public static func hinges(of entries: [MapEntryModel]) -> [UUID: Hinge] {
        let doors = entries.filter { $0.roomType == .door }.compactMap { entry in
            MapDoorShape(coordinates: entry.coordinates).map { (id: entry.id, shape: $0) }
        }
        // Every pair of neighbours, the closest first, so a door is paired once.
        var candidates: [(gap: CGFloat, first: Int, second: Int)] = []
        for first in doors.indices {
            for second in doors.indices where second > first {
                if let gap = Self.gap(between: doors[first].shape, and: doors[second].shape) { candidates.append((gap, first, second)) }
            }
        }
        var result: [UUID: Hinge] = [:]
        for pair in candidates.sorted(by: { $0.gap < $1.gap }) {
            guard result[doors[pair.first].id] == nil, result[doors[pair.second].id] == nil else { continue }
            var lower = doors[pair.first]
            var upper = doors[pair.second]
            // `axis` runs from the lower door to the upper one.
            var axis = lower.shape.along
            let offset = CGVector(dx: upper.shape.center.x - lower.shape.center.x, dy: upper.shape.center.y - lower.shape.center.y)
            if offset.dx * axis.dx + offset.dy * axis.dy < 0 {
                swap(&lower, &upper)
                axis = CGVector(dx: -axis.dx, dy: -axis.dy)
            }
            let swing = lower.shape.across
            // A door's own hinge is at the end opposite its direction; it must be the end away from the other door.
            result[lower.id] = Hinge(isMirrored: lower.shape.along.dx * axis.dx + lower.shape.along.dy * axis.dy < 0, swing: swing)
            result[upper.id] = Hinge(isMirrored: upper.shape.along.dx * axis.dx + upper.shape.along.dy * axis.dy > 0, swing: swing)
        }
        return result
    }

    /// How far apart two doors are along their wall, when they are two halves of a double door: parallel, in one line, of the
    /// same thickness and next to each other. `nil` for any other two doors.
    private static func gap(between first: MapDoorShape, and second: MapDoorShape) -> CGFloat? {
        let a = first.along
        let b = second.along
        guard abs(a.dx * b.dy - a.dy * b.dx) < 0.05 else { return nil }
        let thickest = max(first.thickness, second.thickness)
        guard min(first.thickness, second.thickness) * 2 >= thickest else { return nil }
        let offset = CGVector(dx: second.center.x - first.center.x, dy: second.center.y - first.center.y)
        let sideways = abs(offset.dx * -a.dy + offset.dy * a.dx)
        guard sideways <= thickest else { return nil }
        let gap = abs(offset.dx * a.dx + offset.dy * a.dy) - (first.length + second.length) / 2
        let shortest = min(first.length, second.length)
        guard gap <= max(thickest, shortest * 0.15), gap >= -shortest * 0.25 else { return nil }
        return gap
    }
}
