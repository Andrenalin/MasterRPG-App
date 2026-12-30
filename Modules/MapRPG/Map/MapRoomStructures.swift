// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

/// Which walls and doors belong to a room: those that run along its outline, also the ones it shares with the room next to it.
enum MapRoomStructures {
    /// How far from the outline the line of a wall may lie, in thicknesses of the wall: a drawn room is sloppy, and a scanned
    /// one lies on the middle of the wall or at its inner face.
    static let toleranceInThicknesses: CGFloat = 1.5

    /// The ids of the entries of `type` (walls, doors or windows) that run along `outline`. A wall belongs to the room when a
    /// stretch of its line, two thicknesses long (the whole of a shorter wall, half at least), lies within the tolerance of the
    /// outline: a wall that only ends at a corner of the room does not.
    /// - Parameters:
    ///   - fallbackThickness: The thickness to take for a shape that is not a straight rectangle, such as the rock of a cave.
    static func ids(of type: MapRoomType, along outline: [CGPoint], in entries: [MapEntryModel], fallbackThickness: CGFloat) -> [UUID] {
        guard outline.count >= 3 else { return [] }
        return entries.compactMap { entry -> UUID? in
            guard entry.roomType == type, entry.coordinates.count >= 3,
                  runsAlong(entry.coordinates, outline: outline, fallbackThickness: fallbackThickness) else { return nil }
            return entry.id
        }
    }

    private static func runsAlong(_ polygon: [CGPoint], outline: [CGPoint], fallbackThickness: CGFloat) -> Bool {
        let samples: [CGPoint]
        let tolerance: CGFloat
        let needed: Int
        if polygon.count == 4, let rectangle = MapWallGeometry.minimumRectangle(of: polygon), rectangle.width > 0 {
            // A straight wall, door or window: sampled along the line through its middle, every half thickness.
            let thickness = CGFloat(rectangle.width)
            let step = thickness / 2
            let count = max(2, Int((CGFloat(rectangle.length) / step).rounded(.up)) + 1)
            let half = CGFloat(rectangle.length) / 2
            samples = (0..<min(count, 600)).map { index in
                let along = -half + CGFloat(rectangle.length) * CGFloat(index) / CGFloat(max(min(count, 600) - 1, 1))
                return CGPoint(x: rectangle.center.x + rectangle.direction.x * along, y: rectangle.center.y + rectangle.direction.y * along)
            }
            tolerance = thickness * toleranceInThicknesses
            // Two thicknesses of line are four samples a half thickness apart, plus the first.
            needed = min(5, (samples.count + 1) / 2)
        } else {
            // The rock of a cave or any other shape: its corners, half of which lie along the outline.
            samples = polygon
            tolerance = fallbackThickness * toleranceInThicknesses
            needed = (samples.count + 1) / 2
        }
        guard !samples.isEmpty else { return false }
        var near = 0
        for point in samples where PolygonGeometry.distance(from: point, toEdgesOf: outline) <= tolerance {
            near += 1
            if near >= needed { return true }
        }
        return false
    }
}
