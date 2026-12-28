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

    /// Where the party gets to when it is moved from `start` to `target`. An open cell and a cell next to the party's are
    /// reached directly. Otherwise the party follows the straight way while the cells on it are open or next to its own, so
    /// it never gets more than one cell into the unknown. `target` for a map without hex cells and a start off them.
    static func destination(_ entries: [MapEntryModel], from start: CGPoint, toward target: CGPoint) -> CGPoint {
        let cells = entries.filter(\.isHexGrid)
        guard let home = cells.first(where: { $0.contains(start) }) else { return target }
        let near = Set(MapLighting.ring(around: [start], cells: cells).map(\.id))
        func isReachable(_ cell: MapEntryModel) -> Bool { cell.isShown || near.contains(cell.id) }
        if let goal = cells.first(where: { $0.contains(target) }), isReachable(goal) { return target }
        let way = CGPoint(x: target.x - start.x, y: target.y - start.y)
        // Small enough steps to meet every cell the way crosses.
        let steps = max(1, Int((hypot(way.x, way.y) / (home.size.width / 8)).rounded(.up)))
        var reached = home
        for step in 1...steps {
            let share = CGFloat(step) / CGFloat(steps)
            let point = CGPoint(x: start.x + way.x * share, y: start.y + way.y * share)
            guard !reached.contains(point) else { continue }
            guard let cell = cells.first(where: { $0.contains(point) }), isReachable(cell) else { break }
            reached = cell
        }
        return reached.id == home.id ? start : reached.center
    }

    /// How far `point` lies from the segment from `start` to `end`.
    private static func distance(_ point: CGPoint, _ start: CGPoint, _ end: CGPoint) -> CGFloat {
        let way = CGPoint(x: end.x - start.x, y: end.y - start.y)
        let length = way.x * way.x + way.y * way.y
        let share = length > 0 ? min(max(((point.x - start.x) * way.x + (point.y - start.y) * way.y) / length, 0), 1) : 0
        return hypot(point.x - start.x - way.x * share, point.y - start.y - way.y * share)
    }
}
