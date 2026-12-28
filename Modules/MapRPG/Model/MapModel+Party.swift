// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

// The party pin: every player pin of a map stands at the same spot and is drawn as one standard. The pins themselves stay, so
// lights, the next map of a landscape and the messages of a move work as for single pins.

public extension MapModel {
    /// Whether the player pins stand together as one party pin: the game master's choice, else only on a landscape.
    var isPartyGrouped: Bool { groupsPlayerPins ?? (category == .landscape) }

    /// Where a drag of the party pin from `start` to `target` ends. On a landscape the party crosses open ground in one move,
    /// but gets only one hex cell into ground it has never seen.
    func partyDestination(from start: CGPoint, toward target: CGPoint) -> CGPoint {
        guard category == .landscape, isPartyGrouped else { return target }
        return MapHexTravel.destination(entries, from: start, toward: target)
    }
}

public extension MapPinModel {
    /// The pin among `pins` the party pin is drawn and moved by: one `deviceId` controls, else any player pin. Always the same
    /// one for the same pins, so the 3D table keeps its token. `nil` without a player pin.
    /// - Parameter includesHidden: whether pins hidden from the players count, which only the game master sees.
    static func partyPin(of pins: [MapPinModel], controlledBy deviceId: UUID?, includesHidden: Bool) -> MapPinModel? {
        let players = pins.filter { $0.isPlayer && (includesHidden || $0.isShown) }
        let controlled = players.filter { $0.isControlled(by: deviceId) }
        return (controlled.isEmpty ? players : controlled).min { $0.id.uuidString < $1.id.uuidString }
    }
}

extension MapModel {
    /// Brings every player pin to where `leader` stands, when the party is grouped.
    func gatherParty(at leader: MapPinModel) {
        guard isPartyGrouped, leader.isPlayer else { return }
        var pins = mapPins
        Self.gather(&pins, at: leader, mapId: id)
        if pins != mapPins { mapPins = pins }
    }

    /// Moves the player pins of `pins` to `leader`'s spot. Their timestamp never goes back, so a move wins over the older
    /// state of each of them on every device.
    static func gather(_ pins: inout [MapPinModel], at leader: MapPinModel, mapId: UUID) {
        guard leader.location != .zero else { return }
        for index in pins.indices where pins[index].isPlayer && pins[index].location != leader.location {
            pins[index].location = leader.location
            pins[index].mapId = mapId
            pins[index].timeInterval = max(pins[index].timeInterval, leader.timeInterval)
        }
    }

    /// The spot the party gathers at when the game master groups it: where the player pin nearest to the middle of all of
    /// them stands, so the party never lands on a spot nobody stood on, such as inside a wall.
    static func gatheringPin(of pins: [MapPinModel]) -> MapPinModel? {
        let players = pins.filter { $0.isPlayer && $0.location != .zero }
        guard !players.isEmpty else { return nil }
        let count = CGFloat(players.count)
        let middle = CGPoint(
            x: players.reduce(0) { $0 + $1.location.x } / count,
            y: players.reduce(0) { $0 + $1.location.y } / count
        )
        func distance(_ pin: MapPinModel) -> CGFloat { hypot(pin.location.x - middle.x, pin.location.y - middle.y) }
        return players.min { (distance($0), $0.id.uuidString) < (distance($1), $1.id.uuidString) }
    }
}
