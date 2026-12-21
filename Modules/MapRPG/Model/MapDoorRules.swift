// @copyright André Trettin

import CoreGraphics
import Foundation

/// The rules of a door in a guided (Co-Master) game: which rooms it leads into, and when it stays shut because a room next to
/// it still holds living creatures. Pure, so the rules can be tested without a game.
public enum MapDoorRules {
    /// The rooms a door touches: a room is next to the door when a corner of the door lies in it or within `tolerance` of its
    /// outline. Fills, walls, furniture and hex cells are no rooms.
    /// - Parameter tolerance: in map units; the door's own thickness when `nil`, because a door stands on the wall between two rooms.
    public static func rooms(touching door: MapEntryModel, in entries: [MapEntryModel], tolerance: CGFloat? = nil) -> [MapEntryModel] {
        guard door.roomType == .door, door.coordinates.count >= 3 else { return [] }
        let reach = tolerance ?? MapDoorShape(coordinates: door.coordinates)?.thickness ?? 1
        let corners = door.coordinates + [door.center]
        return entries.filter { entry in
            guard entry.isRoom, !entry.isHexGrid, entry.coordinates.count >= 3 else { return false }
            return corners.contains { MapStructureHitTest.distance(from: $0, to: entry.coordinates) <= reach }
        }
    }

    /// The rooms that opening the door shows: the ones next to it that are still hidden.
    public static func roomsBehind(_ door: MapEntryModel, in entries: [MapEntryModel], tolerance: CGFloat? = nil) -> [MapEntryModel] {
        rooms(touching: door, in: entries, tolerance: tolerance).filter { !$0.isShown }
    }

    /// The creatures standing in `room` that are still alive: pins of a Character that are not players and not dead, shown to the
    /// players or not.
    public static func livingCreatures(in room: MapEntryModel, pins: [MapPinModel]) -> [MapPinModel] {
        pins.filter { isLivingCreature($0) && room.contains($0.location) }
    }

    /// A pin of a Character that is not a player and not dead.
    public static func isLivingCreature(_ pin: MapPinModel) -> Bool {
        !pin.isPlayer && !pin.isDead && pin.characterId != nil
    }

    /// The shown room next to the door that still holds living creatures, `nil` when the door may be passed. A hidden room does
    /// not lock its doors: the party has not met what is in it. A room is cleared when its last creature is dead.
    public static func lockingRoom(of door: MapEntryModel, in entries: [MapEntryModel], pins: [MapPinModel], tolerance: CGFloat? = nil) -> MapEntryModel? {
        rooms(touching: door, in: entries, tolerance: tolerance)
            .first { $0.isShown && !livingCreatures(in: $0, pins: pins).isEmpty }
    }
}
