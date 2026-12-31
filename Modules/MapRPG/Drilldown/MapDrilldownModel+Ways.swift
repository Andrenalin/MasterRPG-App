// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

extension MapRootModel {
    /// The stairs and the way out of `map`, as the buttons over it offer them to the game master of a running game.
    public func wayStops(of map: MapModel) -> [MapWayStop] {
        func name(_ mapId: UUID) -> String? {
            guard let item = itemController.itemSync(for: mapId, noGame: true), !item.isHidden else { return nil }
            return item.name
        }
        // The way out leads back where the way came from, where that is not a floor or a house of this place; else to the
        // map this one was made from.
        let floors = Set(map.entries.flatMap { MapStairLink.destinations(of: $0, leaving: map.id).map(\.mapId) })
        let came = wayBack[map.id].flatMap { mapId in
            floors.contains(mapId) || itemController.itemSync(for: mapId, noGame: true)?.generation?.parentMapId == map.id
                ? nil : mapId
        }
        let back = [came, map.generation?.parentMapId].compactMap { $0 }.first { name($0) != nil }
        return map.wayStops(back: back, name: name)
    }
}

extension MapDrilldownModel {
    /// Takes the party along a way: stairs to the room they end in, the way out to the place that was left.
    public func take(_ way: MapWay, from map: MapModel) {
        switch way.kind {
        case let .stairs(roomId):
            request = Request(mapId: way.mapId, roomId: roomId)
        case .back:
            request = Request(mapId: way.mapId, isBack: true, leaving: map.id)
        }
    }

    /// The room or village of `map` that `childId` is opened from; `nil` when no spot of it leads there.
    func room(leadingTo childId: UUID, on map: MapModel) -> UUID? {
        let links = links(of: map)
        return map.entries.first { entry in
            // Hexes open the closer look at them, which is no place one walks out of.
            !entry.isHexGrid && MapDrilldown.targets(for: entry.id, on: map).contains { target in
                MapDrilldown.mapId(of: target, on: map) == childId || links[target.spot(on: map)] == childId
            }
        }?.id
    }

    /// Reveals the room the party arrives in and gathers the player pins in it. Nothing happens for a room that is gone.
    func arrive(in roomId: UUID, of mapId: UUID) {
        guard let game = root?.gameController else { return }
        _ = game.synchronizePlayerPins(for: mapId)
        let map = game.gameItem(for: mapId)
        guard let room = map.entries.first(where: { $0.id == roomId }), let bounds = room.coordinates.bounds else { return }
        if !room.isShown {
            _ = game.toggleRoom(itemId: mapId, roomId: roomId)
        }
        let players = game.gameItem(for: mapId).mapPins.filter(\.isPlayer)
        // A party pin moves as one, so it gets one spot.
        let spots = map.isPartyGrouped
            ? players.map { _ in CGPoint(x: bounds.midX, y: bounds.midY) }
            : MapPinPlacement.gathered(players, in: bounds, pinScale: map.pinScale)
        for (pin, spot) in zip(players, spots) {
            _ = game.movePin(itemId: mapId, pinId: pin.id, location: spot)
        }
    }
}
