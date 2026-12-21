// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import MapRPG

/// Which walls, doors and windows stand in ground the players cannot see, where the table leaves them out for the players: a wall
/// that stands alone in the dark would show where the rooms are. A wall that touches a shown room is shown.
enum TableHiddenStructures {
    /// Whether the outline stands in hidden ground: its middle is in, or within `tolerance` of, a room that is not shown yet or a
    /// fill, and not in or near a shown room. A wall between a hidden and a shown room belongs to the shown one, which is
    /// seen into.
    /// - Parameters:
    ///   - coordinates: the outline of the structure, in map units.
    ///   - hidden: the rooms that are not shown and the fills.
    ///   - shown: the rooms that are shown.
    ///   - tolerance: how far from a room's outline still counts as at it, in map units: a wall stands on its edge.
    static func isInHiddenGround(_ coordinates: [CGPoint], hidden: [MapEntryModel], shown: [MapEntryModel], tolerance: CGFloat) -> Bool {
        guard let first = coordinates.first else { return false }
        let xs = coordinates.map(\.x)
        let ys = coordinates.map(\.y)
        let middle = CGPoint(
            x: ((xs.min() ?? first.x) + (xs.max() ?? first.x)) / 2,
            y: ((ys.min() ?? first.y) + (ys.max() ?? first.y)) / 2
        )
        func isAt(_ entry: MapEntryModel) -> Bool {
            entry.coordinates.count >= 3 && MapStructureHitTest.distance(from: middle, to: entry.coordinates) <= tolerance
        }
        // A wall of a shown room touches it with some of its points, however long, thick or crooked it is: a cave wall is a ring
        // whose middle can lie far from the room's edge.
        func touchesShownRoom(_ room: MapEntryModel) -> Bool {
            room.coordinates.count >= 3
                && coordinates.contains { MapStructureHitTest.distance(from: $0, to: room.coordinates) <= tolerance }
        }
        return hidden.contains(where: isAt) && !shown.contains(where: isAt) && !shown.contains(where: touchesShownRoom)
    }
}
