// @copyright André Trettin

import CoreGraphics
import Foundation

/// The name of a place, such as a village or a tavern, that stands over the map in 2D and over the 3D table.
public struct MapPlaceCallout: Identifiable, Equatable, Sendable {
    /// The entry of the place's room.
    public var id: UUID
    public var title: String
    /// The middle of the place, in map units.
    public var point: CGPoint
    /// Whether the players do not see the place yet; only the game master gets such a callout.
    public var isHidden: Bool
    /// Whether the game master can act on it: open or make the place's map, or show a hidden place.
    public var isActionable: Bool
    /// How high the drawing of the place reaches above `point`, in map units: the name stands above it.
    public var lift = 0.0
}

public extension MapModel {
    /// The named rooms of the map. The players get only the places they see: shown rooms whose hex has been revealed.
    func placeCallouts(isGameMaster: Bool) -> [MapPlaceCallout] {
        let drawings = (terrain?.scenery ?? []).filter { MapTerrainScenery.Kind(rawValue: $0.kind)?.isPlace == true }
        let longer = max(width, height)
        return entries.compactMap { entry in
            guard entry.isRoom, !entry.isHexGrid, !entry.isFill, let first = entry.coordinates.first else { return nil }
            let title = placeTitle(of: entry)
            guard !title.isEmpty else { return nil }
            let bounds = entry.coordinates.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
            let middle = CGPoint(x: bounds.midX, y: bounds.midY)
            let isHidden = !entry.isShown || isLocationHiddenForPlayers(middle)
            guard isGameMaster || !isHidden else { return nil }
            let drawing = drawings.first { hypot($0.x * width - middle.x, $0.y * height - middle.y) < $0.radius * longer * 0.5 }
            let reach = drawing.flatMap { MapTerrainScenery.Kind(rawValue: $0.kind)?.reach } ?? 0
            return MapPlaceCallout(
                id: entry.id, title: title, point: middle, isHidden: isHidden,
                isActionable: !entry.isShown || opensMap(from: entry.id), lift: reach * (drawing?.radius ?? 0) * longer
            )
        }
    }
}
