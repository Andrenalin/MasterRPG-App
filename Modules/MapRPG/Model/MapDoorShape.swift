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
    /// The width of the opening, along the wall.
    public let length: CGFloat
    /// How thick the door entry is, across the wall.
    public let thickness: CGFloat

    /// `nil` for an outline that is not a rectangle, or has no size.
    public init?(coordinates: [CGPoint]) {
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
        along = CGVector(dx: direction.dx / longest, dy: direction.dy / longest)
        center = CGPoint(x: (coordinates[0].x + coordinates[2].x) / 2, y: (coordinates[0].y + coordinates[2].y) / 2)
    }

    /// The vector across the wall, a quarter turn from `along`: the way an open leaf points.
    public var across: CGVector { CGVector(dx: -along.dy, dy: along.dx) }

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
    public static func outline(of entry: MapEntryModel) -> [CGPoint] {
        guard entry.roomType == .door, entry.isOpenDoor, let shape = MapDoorShape(coordinates: entry.coordinates) else {
            return entry.coordinates
        }
        return shape.openOutline()
    }
}
