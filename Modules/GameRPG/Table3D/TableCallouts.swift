// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation
import MapRPG

/// The name of a place, such as a village or a tavern, standing over it on the 3D table.
struct TableCallout: Identifiable, Equatable, Sendable {
    /// The place's room on the map.
    var id: UUID
    var title: String
    /// The middle of the place, in map units.
    var point: CGPoint
    /// Whether the players do not see the place yet; only the game master gets such a callout.
    var isHidden: Bool
    /// Whether a tap does something: opens or makes the place's map, or shows a hidden place.
    var isTappable: Bool
}

/// The callouts of a map. Pure, so it is tested on iOS.
@MainActor
enum TableCallouts {
    /// The named places of a landscape, village or city; a building's floor plan has none. The players get only the places
    /// they see.
    /// - Parameter canAct: whether this viewer opens maps and shows places.
    static func make(of mapModel: MapModel, isGameMaster: Bool, canAct: Bool) -> [TableCallout] {
        guard mapModel.category == .landscape || mapModel.terrain?.buildings?.isEmpty == false else { return [] }
        return mapModel.entries.compactMap { entry in
            guard entry.isRoom, !entry.isHexGrid, !entry.isFill, let first = entry.coordinates.first else { return nil }
            let title = mapModel.placeTitle(of: entry)
            guard !title.isEmpty else { return nil }
            let bounds = entry.coordinates.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
            let middle = CGPoint(x: bounds.midX, y: bounds.midY)
            let isHidden = !entry.isShown || mapModel.isLocationHiddenForPlayers(middle)
            guard isGameMaster || !isHidden else { return nil }
            return TableCallout(
                id: entry.id, title: title, point: middle, isHidden: isHidden,
                isTappable: canAct && (!entry.isShown || mapModel.opensMap(from: entry.id))
            )
        }
    }
}

#endif
