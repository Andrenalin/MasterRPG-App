// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation
import MapRPG

/// What stands over the 3D table: the name of a place, such as a village or a tavern, or of a map tile, or the button of a
/// door or light.
struct TableCallout: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case place
        /// The name of a map tile, which opens its map.
        case tile(hasMap: Bool)
        case door(isOpen: Bool)
        case light(isBurning: Bool, furniture: MapFurnitureKind?)
        /// The buttons of stairs and of the way out of a house or village, for the game master.
        case ways(MapWayStop)
    }

    /// The place's room, the map tile, the door or the light on the map.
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
    /// How high above the floor the button of a door or light stands, or a name over the drawing of its place, in map units.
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

    /// The buttons over stairs and at the way out.
    static func ways(_ stops: [MapWayStop]) -> [TableCallout] {
        stops.map { stop in
            TableCallout(
                id: stop.id, title: "", point: stop.point, isHidden: stop.isHidden, isTappable: true, kind: .ways(stop)
            )
        }
    }

    /// The names of the map tiles.
    static func tiles(_ labels: [MapTileLabel]) -> [TableCallout] {
        labels.map { label in
            TableCallout(
                id: label.id, title: label.title, point: label.point, isHidden: false, isTappable: true,
                kind: .tile(hasMap: label.hasMap)
            )
        }
    }

    /// The named places of a landscape, village or city; a building's floor plan has none. The players get only the places
    /// they see.
    /// - Parameter canAct: whether this viewer opens maps and shows places.
    static func make(of mapModel: MapModel, isGameMaster: Bool, canAct: Bool) -> [TableCallout] {
        guard mapModel.category == .landscape || mapModel.terrain?.buildings?.isEmpty == false else { return [] }
        return mapModel.placeCallouts(isGameMaster: isGameMaster).map { place in
            TableCallout(
                id: place.id, title: place.title, point: place.point, isHidden: place.isHidden,
                isTappable: canAct && place.isActionable, height: place.lift
            )
        }
    }
}

#endif
