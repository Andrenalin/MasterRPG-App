// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation
import MapRPG

/// What stands over the 3D table: the name of a place, such as a village or a tavern, or the button of a door or light.
struct TableCallout: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case place
        case door(isOpen: Bool)
        case light(isBurning: Bool, furniture: MapFurnitureKind?)
    }

    /// The place's room, the door or the light on the map.
    var id: UUID
    /// The place's name; empty for the button of a door or light.
    var title: String
    /// The middle of what it stands over, in map units.
    var point: CGPoint
    /// Whether the players do not see the place yet; only the game master gets such a callout.
    var isHidden: Bool
    /// Whether a tap does something: opens or makes the place's map, or shows a hidden place.
    var isTappable: Bool
    var kind: Kind = .place
    /// How high above the floor the button of a door or light stands, in map units.
    var height: Double = 0
}

/// The callouts of a map. Pure, so it is tested on iOS.
@MainActor
enum TableCallouts {
    /// A button over every door and light that takes a tap, so that the viewer sees which do and finds them at any zoom
    /// and angle. The volume of the fixture takes taps too.
    static func buttons(for fixtures: [TableFixture]) -> [TableCallout] {
        fixtures.compactMap { fixture in
            let kind: TableCallout.Kind
            let point: CGPoint
            switch fixture.kind {
            case let .door(isOpen):
                // The doorway, not the leaf of an open door, so that the button stays where it is.
                guard let doorway = fixture.outlines.first, !doorway.isEmpty else { return nil }
                let count = Double(doorway.count)
                point = CGPoint(x: doorway.reduce(0) { $0 + $1.x } / count, y: doorway.reduce(0) { $0 + $1.y } / count)
                kind = .door(isOpen: isOpen)
            case let .light(isBurning, isSwitchable, furniture):
                guard isSwitchable else { return nil }
                point = fixture.flame
                kind = .light(isBurning: isBurning, furniture: furniture)
            }
            return TableCallout(
                id: fixture.id, title: "", point: point, isHidden: false, isTappable: true, kind: kind, height: fixture.top
            )
        }
    }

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
