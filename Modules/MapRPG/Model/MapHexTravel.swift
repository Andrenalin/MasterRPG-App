// @copyright André Trettin

import CoreGraphics
import Foundation

/// What a party sees of a hex map when it travels on it.
public enum MapHexTravel {
    /// The hidden hex cells to reveal when the party reaches the room `destination`: those around it, and those along the
    /// straight way from the room it was in before. Empty for a map without hex cells.
    public static func cells(toReveal entries: [MapEntryModel], from start: UUID?, to destination: UUID) -> [UUID] {
        let hexes = entries.filter(\.isHexGrid)
        guard let width = hexes.first?.size.width, width > 0,
              let target = entries.first(where: { $0.id == destination })?.center else { return [] }
        let origin = entries.first { $0.id == start }?.center ?? target
        return hexes.filter { cell in
            guard !cell.isShown else { return false }
            let point = cell.center
            // Two cells around the place reached, one beside the way there.
            return distance(point, target, target) <= width * 2 || distance(point, origin, target) <= width
        }.map(\.id)
    }

    /// How far `point` lies from the segment from `start` to `end`.
    private static func distance(_ point: CGPoint, _ start: CGPoint, _ end: CGPoint) -> CGFloat {
        let way = CGPoint(x: end.x - start.x, y: end.y - start.y)
        let length = way.x * way.x + way.y * way.y
        let share = length > 0 ? min(max(((point.x - start.x) * way.x + (point.y - start.y) * way.y) / length, 0), 1) : 0
        return hypot(point.x - start.x - way.x * share, point.y - start.y - way.y * share)
    }
}
